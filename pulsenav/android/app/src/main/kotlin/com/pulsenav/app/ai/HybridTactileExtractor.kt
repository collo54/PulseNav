package com.pulsenav.app.ai

import android.graphics.Bitmap
import android.util.Log
import com.pulsenav.app.BuildConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Receives one [RouteEvent] per request. The implementation sends `event.toMap()` to the EventChannel.
 * The extractor writes the Logcat line itself (via [RouteLogFormatter]), so implementations must not
 * log it again.
 */
fun interface RouteReporter {
    fun report(event: RouteEvent)
}

/** Outcome of [HybridTactileExtractor.formatMessage]. */
sealed interface FormatResult {
    data class Ok(val text: String) : FormatResult
    object NoResult : FormatResult
}

/**
 * Smart Glance and Deep Verify extraction over Firebase AI Logic hybrid inference.
 *
 * The SDK picks the route. The extractor only skips calls that cannot succeed (offline pre-flight),
 * clamps the mode (quota, background), and resends to the cloud after a weak or failed on-device
 * result. Every request ends in exactly one route event and one `PulseNavHybrid` log line.
 */
class HybridTactileExtractor(
    private val gateway: HybridModelGateway,
    private val onDeviceAdmin: OnDeviceAdmin,
    private val reporter: RouteReporter,
    private val connectivity: ConnectivityProbe,
    private val foreground: ForegroundProbe,
    private val appCheck: AppCheckProbe,
    private val aiBackend: String = AiBackendSelector.wireName(AiBackendSelector.resolve(BuildConfig.AI_BACKEND)),
    private val debugBuild: Boolean = BuildConfig.DEBUG,
    private val clock: () -> Long = { System.nanoTime() / 1_000_000L },
    private val logLine: (String) -> Unit = { line -> Log.i(RouteLogFormatter.TAG, line) },
    private val warnLine: (String) -> Unit = { line -> Log.w(RouteLogFormatter.TAG, line) },
    traceSink: (String) -> Unit = { line -> Log.i(RouteLogFormatter.TAG, line) },
) {
    /** Diagnostics only; a failing logger must never affect a request. */
    private val traceLine: (String) -> Unit = { line ->
        try { traceSink(line) } catch (_: Exception) { }
    }

    /** Foreground start: download when DOWNLOADABLE, warm up when AVAILABLE. Never throws except on cancellation. */
    suspend fun initialize(opts: ExtractorOptions) {
        try {
            var status = onDeviceAdmin.checkStatus()
            if (status == OnDeviceStatus.DOWNLOADABLE) status = onDeviceAdmin.download()
            if (status == OnDeviceStatus.AVAILABLE) onDeviceAdmin.warmUp(opts.cloudModel)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.d(RouteLogFormatter.TAG, "initialize failed: ${e.javaClass.simpleName}")
        }
    }

    /**
     * [image] is the ROI Bitmap, or the full-frame Bitmap when [ExtractorOptions.deepVerify] is true.
     * Always returns a result; failures become the deterministic fallback.
     */
    suspend fun extract(
        image: Bitmap?,
        ocr: List<OcrToken>,
        opts: ExtractorOptions,
        handwriting: Boolean = false,
    ): ExtractionResult {
        val start = clock()
        val deep = opts.deepVerify
        val online = try { connectivity.isOnline() } catch (_: Exception) { false }

        // 1. Status for reporting, then the debug override (never for Deep Verify).
        val status = readStatus()
        val requested = when {
            deep -> InferenceModeName.PREFER_IN_CLOUD
            debugBuild && opts.inferenceModeOverride != null -> opts.inferenceModeOverride
            else -> opts.inferenceMode
        }
        // 2. Quota or background never starts an on-device run.
        val clamp = RoutePolicy.clampMode(requested, quotaBlocked, foreground.isForeground())
        val mode = clamp.mode

        val ctx = Request(opts, ocr, image, handwriting, mode, status, online, clamp.reason, start)
        val result = try {
            process(ctx)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.d(RouteLogFormatter.TAG, "extract failed: ${e.javaClass.simpleName}")
            ctx.fallback(if (deep) EscalationReason.None else EscalationReason.OnDeviceError)
        }

        val event = RouteEvent(
            requestedMode = mode,
            onDeviceStatus = status,
            actualRoute = result.inferenceSource,
            cloudModel = opts.cloudModel.take(MAX_MODEL_NAME),
            escalationReason = result.escalationReason,
            latencyMs = result.latencyMs,
            appCheckProvider = appCheck.providerName,
            aiBackend = aiBackend,
        )
        try {
            reporter.report(event)
        } catch (e: Exception) {
            Log.d(RouteLogFormatter.TAG, "route report failed: ${e.javaClass.simpleName}")
        }
        try {
            logLine(RouteLogFormatter.format(event))
        } catch (_: Exception) {
            // logging must never fail a request
        }
        return result
    }

    /**
     * Text-only Format_Request (no image, no [ResponseParser]). [mode] is already resolved by the caller:
     * `ONLY_ON_DEVICE` when cloud fallback is disabled. Returns [FormatResult.NoResult] on any failure.
     * Emits exactly one route event and one log line with `purpose=formatMessage`; neither carries message text.
     */
    suspend fun formatMessage(rawText: String, cloudModel: String, mode: InferenceModeName): FormatResult =
        runTextRequest(RequestPurpose.FormatMessage, PURPOSE_FORMAT_MESSAGE, "formatMessage", cloudModel, mode) {
            KeyboardPrompt.build(rawText)
        }

    /**
     * Text-only summary request over the stored message body. Same route handling as [formatMessage]; returns the
     * raw model text (sanitizing happens in Dart) or [FormatResult.NoResult]. Emits exactly one route event and one
     * log line with `purpose=summarizeMessage`; neither carries the body, sender or number.
     */
    suspend fun summarizeMessage(rawBody: String, cloudModel: String, mode: InferenceModeName): FormatResult =
        runTextRequest(RequestPurpose.SummarizeMessage, PURPOSE_SUMMARIZE_MESSAGE, "summarizeMessage", cloudModel, mode) {
            SummaryPrompt.build(rawBody)
        }

    private suspend fun runTextRequest(
        purpose: RequestPurpose,
        purposeName: String,
        debugName: String,
        cloudModel: String,
        mode: InferenceModeName,
        buildPrompt: () -> String,
    ): FormatResult {
        val start = clock()
        fun elapsed() = (clock() - start).coerceAtLeast(0L)
        val online = try { connectivity.isOnline() } catch (_: Exception) { false }
        val status = readStatus()
        val clamp = RoutePolicy.clampMode(mode, quotaBlocked, foreground.isForeground())
        val effective = clamp.mode

        var route = Route.DeterministicFallback
        var reason = clamp.reason
        var out: FormatResult = FormatResult.NoResult
        try {
            val blocked = effective == InferenceModeName.ONLY_ON_DEVICE && (quotaBlocked || !foreground.isForeground())
            val pre = RoutePolicy.preflight(effective, status, online)
            if (blocked) {
                reason = if (quotaBlocked) EscalationReason.QuotaExceeded else EscalationReason.OnDeviceError
            } else if (pre is Preflight.Skip) {
                reason = pre.reason
            } else {
                val prompt = buildPrompt()
                val limit = if (effective == InferenceModeName.ONLY_ON_DEVICE) ON_DEVICE_LIMIT_MS else CLOUD_LIMIT_MS
                val cloudAllowed = effective != InferenceModeName.ONLY_ON_DEVICE
                var a = attempt(cloudModel, effective, purpose, prompt, null, limit)
                var text = ((a as? Attempt.Ok)?.response?.json)?.trim()?.takeIf { it.isNotEmpty() }
                var okRoute = (a as? Attempt.Ok)?.response?.route

                if (text == null) {
                    val kind = (a as? Attempt.Failed)?.kind
                    val quota = kind == OnDeviceError.QuotaExceeded || clamp.reason == EscalationReason.QuotaExceeded
                    reason = if (quota) EscalationReason.QuotaExceeded
                    else FailureReason.forCloudFailure(effective, status, clamp.reason)
                    val canUseOnDevice = status == OnDeviceStatus.AVAILABLE && !quotaBlocked && foreground.isForeground()
                    if (effective == InferenceModeName.PREFER_IN_CLOUD && canUseOnDevice) {
                        // Cloud failed or timed out: return the on-device result when one exists.
                        a = attempt(cloudModel, InferenceModeName.ONLY_ON_DEVICE, purpose, prompt, null, ON_DEVICE_LIMIT_MS, PHASE_RESEND)
                        text = ((a as? Attempt.Ok)?.response?.json)?.trim()?.takeIf { it.isNotEmpty() }
                        okRoute = (a as? Attempt.Ok)?.response?.route
                    } else if (a is Attempt.Failed && kind != OnDeviceError.Busy &&
                        effective == InferenceModeName.PREFER_ON_DEVICE && status == OnDeviceStatus.AVAILABLE &&
                        cloudAllowed && online && tokenOk()
                    ) {
                        a = attempt(cloudModel, InferenceModeName.ONLY_IN_CLOUD, purpose, prompt, null, CLOUD_LIMIT_MS, PHASE_RESEND)
                        text = ((a as? Attempt.Ok)?.response?.json)?.trim()?.takeIf { it.isNotEmpty() }
                        okRoute = (a as? Attempt.Ok)?.response?.route
                    }
                }
                if (text != null) {
                    out = FormatResult.Ok(text)
                    route = if (okRoute == Route.OnDevice) Route.OnDevice else Route.InCloud
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.d(RouteLogFormatter.TAG, "$debugName failed: ${e.javaClass.simpleName}")
            out = FormatResult.NoResult
            route = Route.DeterministicFallback
            reason = EscalationReason.OnDeviceError
        }

        val event = RouteEvent(
            requestedMode = effective,
            onDeviceStatus = status,
            actualRoute = route,
            cloudModel = cloudModel.take(MAX_MODEL_NAME),
            escalationReason = reason,
            latencyMs = elapsed(),
            appCheckProvider = appCheck.providerName,
            aiBackend = aiBackend,
            purpose = purposeName,
        )
        try {
            reporter.report(event)
        } catch (e: Exception) {
            Log.d(RouteLogFormatter.TAG, "route report failed: ${e.javaClass.simpleName}")
        }
        try {
            logLine(RouteLogFormatter.format(event))
        } catch (_: Exception) {
            // logging must never fail a request
        }
        return out
    }

    private inner class Request(
        val opts: ExtractorOptions,
        val ocr: List<OcrToken>,
        val image: Bitmap?,
        val handwriting: Boolean,
        val mode: InferenceModeName,
        val status: OnDeviceStatus,
        val online: Boolean,
        val clampReason: EscalationReason,
        val startMs: Long,
    ) {
        val deep: Boolean get() = opts.deepVerify
        val cloudAllowed: Boolean get() = opts.cloudFallbackEnabled && mode != InferenceModeName.ONLY_ON_DEVICE
        fun elapsed(): Long = (clock() - startMs).coerceAtLeast(0L)

        fun fallback(reason: EscalationReason): ExtractionResult =
            DeterministicFallback.from(ocr).copy(
                latencyMs = elapsed(),
                inferenceMode = mode,
                onDeviceStatus = status,
                escalationReason = reason,
                wasOffline = !online,
            )

        fun success(parsed: ParsedResponse, sdkRoute: Route, reason: EscalationReason, asDeep: Boolean): ExtractionResult {
            val source = when {
                sdkRoute == Route.OnDevice -> Route.OnDevice
                asDeep -> Route.DeepVerifyCloud
                else -> Route.InCloud
            }
            return ExtractionResult(
                distilledText = parsed.distilledText,
                category = parsed.category,
                confidence = parsed.confidence,
                inferenceSource = source,
                modelId = if (source == Route.OnDevice) ON_DEVICE_MODEL_ID else opts.cloudModel.take(MAX_MODEL_NAME),
                latencyMs = elapsed(),
                inferenceMode = mode,
                onDeviceStatus = status,
                escalationReason = reason,
                wasOffline = !online,
            )
        }
    }

    private sealed interface Attempt {
        data class Ok(val response: GatewayResponse) : Attempt
        object TimedOut : Attempt
        data class Failed(val error: Throwable, val kind: OnDeviceError) : Attempt
    }

    private suspend fun process(r: Request): ExtractionResult {
        val deep = r.deep

        // No on-device run while blocked by quota or in the background.
        if (r.mode == InferenceModeName.ONLY_ON_DEVICE && (quotaBlocked || !foreground.isForeground())) {
            return r.fallback(if (quotaBlocked) EscalationReason.QuotaExceeded else EscalationReason.OnDeviceError)
        }
        // 3. Pre-flight: offline with no usable on-device model.
        val pre = RoutePolicy.preflight(r.mode, r.status, r.online)
        if (pre is Preflight.Skip) return r.fallback(pre.reason)

        // 4. SDK call with BUSY retries and the mode's time limit.
        val prompt = PromptBuilder.build(r.ocr.joinToString(" ") { it.text }, r.opts.maxWords)
        val limit = when {
            deep -> DEEP_VERIFY_LIMIT_MS
            r.mode == InferenceModeName.ONLY_ON_DEVICE -> ON_DEVICE_LIMIT_MS
            else -> CLOUD_LIMIT_MS
        }
        val purpose = if (deep) RequestPurpose.DeepVerify else RequestPurpose.SmartGlance
        val first = attempt(r.opts.cloudModel, r.mode, purpose, prompt, r.image, limit)

        // 5. Parse.
        val parsed = (first as? Attempt.Ok)?.let { ResponseParser.parse(it.response.json, r.opts.maxWords) }
        if (first is Attempt.Ok && parsed != null) {
            val route = first.response.route
            val baseReason = if (deep) EscalationReason.DeepVerify else r.clampReason
            val base = r.success(parsed, route, baseReason, asDeep = deep)

            // 6. Escalation (never for Deep Verify).
            if (deep || route != Route.OnDevice) return base
            val weak = parsed.confidence < EscalationPolicy.CONFIDENCE_THRESHOLD || r.handwriting
            val token = weak && r.cloudAllowed && r.online && tokenOk()
            val reason = EscalationPolicy.decide(
                actualRoute = route,
                confidence = parsed.confidence,
                handwriting = r.handwriting,
                cloudAllowed = r.cloudAllowed,
                online = r.online,
                tokenOk = token,
                deepVerify = false,
            ) ?: return base
            val resent = resend(r, prompt)
            return if (resent != null) r.success(resent.first, resent.second, reason, asDeep = false)
            else base.copy(escalationReason = EscalationReason.None, latencyMs = r.elapsed())
        }

        // 7. Failure paths.
        if (deep) return r.fallback(EscalationReason.None)
        val kind = (first as? Attempt.Failed)?.kind
        val quota = kind == OnDeviceError.QuotaExceeded || r.clampReason == EscalationReason.QuotaExceeded
        val reason = if (quota) EscalationReason.QuotaExceeded
        else FailureReason.forCloudFailure(r.mode, r.status, r.clampReason)
        // On-device error other than BUSY with the model available: resend once to the cloud.
        val canResend = first is Attempt.Failed &&
            kind != OnDeviceError.Busy &&
            r.mode == InferenceModeName.PREFER_ON_DEVICE &&
            r.status == OnDeviceStatus.AVAILABLE &&
            r.cloudAllowed && r.online && tokenOk()
        if (canResend) {
            val resent = resend(r, prompt)
            if (resent != null) return r.success(resent.first, resent.second, reason, asDeep = false)
        }
        return r.fallback(reason)
    }

    /** Resend with `ONLY_IN_CLOUD` (ROI Bitmap and OCR text). Null when it fails, times out or does not parse. */
    private suspend fun resend(r: Request, prompt: String): Pair<ParsedResponse, Route>? {
        val a = attempt(r.opts.cloudModel, InferenceModeName.ONLY_IN_CLOUD, RequestPurpose.SmartGlance, prompt, r.image, CLOUD_LIMIT_MS, PHASE_RESEND)
        val ok = a as? Attempt.Ok ?: return null
        val parsed = ResponseParser.parse(ok.response.json, r.opts.maxWords) ?: return null
        return parsed to ok.response.route
    }

    private suspend fun attempt(
        model: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        prompt: String,
        image: Bitmap?,
        limitMs: Long,
        phase: String = PHASE_FIRST,
    ): Attempt {
        val t0 = clock()
        fun spent() = (clock() - t0).coerceAtLeast(0L)
        return try {
            withTimeout(limitMs) { Attempt.Ok(generateWithThinkingRetry(model, mode, purpose, prompt, image)) }
        } catch (e: TimeoutCancellationException) {
            logFailure("timeout", e, spent(), phase)
            Attempt.TimedOut
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val kind = OnDeviceErrorClassifier.classify(e)
            if (kind == OnDeviceError.QuotaExceeded) quotaBlocked = true
            val kindName = when (kind) {
                OnDeviceError.Busy -> "busy"
                OnDeviceError.QuotaExceeded -> "quotaExceeded"
                OnDeviceError.Other -> "other"
            }
            logFailure(kindName, e, spent(), phase)
            Attempt.Failed(e, kind)
        }
    }

    /** Writes the failure line (WARN) and, for kind `other`, the cause chain. Never throws. */
    private fun logFailure(kind: String, e: Throwable, elapsedMs: Long, phase: String) {
        try {
            warnLine(RouteLogFormatter.formatFailure(kind, e.javaClass.simpleName, e.message, elapsedMs, phase))
            if (kind == "other") warnLine(RouteLogFormatter.causeChain(e))
        } catch (_: Exception) {
            // logging must never fail a request
        }
    }

    /**
     * When a call that carried a thinking config fails with an invalid-argument error, calls once more with no
     * thinking config (requirements 6.59, 6.60). Runs inside the caller's time limit; never retries twice.
     */
    private suspend fun generateWithThinkingRetry(
        model: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        prompt: String,
        image: Bitmap?,
    ): GatewayResponse {
        try {
            return generateWithBusyRetry(model, mode, purpose, prompt, image, ThinkingVariant.Configured)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val carriedThinking = mode != InferenceModeName.ONLY_ON_DEVICE &&
                ThinkingPolicy.forRequest(purpose, model).thinking != null
            if (!carriedThinking || !ThinkingPolicy.isInvalidArgument(e)) throw e
            try {
                logLine(RouteLogFormatter.formatThinkingRetry(model))
            } catch (_: Exception) {
                // logging must never fail a request
            }
            return generateWithBusyRetry(model, mode, purpose, prompt, image, ThinkingVariant.None)
        }
    }

    /** BUSY retries at 200/400/800 ms, stopping when the 1500 ms budget would be exceeded. */
    private suspend fun generateWithBusyRetry(
        model: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        prompt: String,
        image: Bitmap?,
        thinking: ThinkingVariant,
    ): GatewayResponse {
        val delays = BackoffSchedule.withinBudget(BackoffSchedule.delaysMs())
        val t0 = clock()
        var retry = 0
        while (true) {
            val g0 = clock()
            traceLine("gateway.generate enter model=${model.take(MAX_MODEL_NAME)} mode=${mode.name} purpose=${purpose.name} thinking=${thinking.wire} retry=$retry")
            try {
                val response = gateway.generate(model, mode, purpose, prompt, image, thinking)
                traceLine("gateway.generate returned elapsedMs=${(clock() - g0).coerceAtLeast(0L)} route=${response.route}")
                return response
            } catch (e: CancellationException) {
                traceLine("gateway.generate cancelled elapsedMs=${(clock() - g0).coerceAtLeast(0L)}")
                throw e
            } catch (e: Exception) {
                traceLine("gateway.generate threw class=${e.javaClass.simpleName} elapsedMs=${(clock() - g0).coerceAtLeast(0L)}")
                if (OnDeviceErrorClassifier.classify(e) != OnDeviceError.Busy || retry >= delays.size) throw e
                val wait = delays[retry]
                if (clock() - t0 + wait > BackoffSchedule.BUDGET_MS) throw e
                retry++
                delay(wait)
            }
        }
    }

    private suspend fun readStatus(): OnDeviceStatus = try {
        onDeviceAdmin.checkStatus()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        OnDeviceStatus.UNAVAILABLE
    }

    private suspend fun tokenOk(): Boolean = try {
        withTimeoutOrNull(TOKEN_LIMIT_MS) { appCheck.tokenOk() } ?: false
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        false
    }

    companion object {
        const val ON_DEVICE_MODEL_ID = "on-device"
        const val CLOUD_LIMIT_MS = 10000L
        const val DEEP_VERIFY_LIMIT_MS = 15000L
        const val ON_DEVICE_LIMIT_MS = 1500L
        const val PURPOSE_FORMAT_MESSAGE = "formatMessage"
        const val PURPOSE_SUMMARIZE_MESSAGE = "summarizeMessage"
        private const val PHASE_FIRST = "firstCall"
        private const val PHASE_RESEND = "resend"
        private const val TOKEN_LIMIT_MS = 2000L
        private const val MAX_MODEL_NAME = 100

        /** Set when AICore reports the per-app battery quota; stays set until the process restarts. */
        @Volatile
        var quotaBlocked: Boolean = false
            internal set
    }
}
