package com.pulsenav.app.ai

import android.graphics.Bitmap
import io.kotest.core.spec.style.FunSpec
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.test.runTest

private class FakeForegroundProbe(var foreground: Boolean = true) : ForegroundProbe {
    override fun isForeground(): Boolean = foreground
}

private class FakeHybridModelGateway(
    val handler: suspend (InferenceModeName, RequestPurpose) -> GatewayResponse,
) : HybridModelGateway {
    val calls = mutableListOf<Pair<InferenceModeName, RequestPurpose>>()
    val thinkingCalls = mutableListOf<ThinkingVariant>()

    override suspend fun generate(
        modelName: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        prompt: String,
        image: Bitmap?,
        thinking: ThinkingVariant,
    ): GatewayResponse {
        thinkingCalls += thinking
        calls += mode to purpose
        return handler(mode, purpose)
    }
}

private class FakeAdmin(val status: OnDeviceStatus) : OnDeviceAdmin {
    override suspend fun checkStatus() = status
    override suspend fun download() = status
    override suspend fun warmUp(modelName: String) {}
}

private fun json(conf: Double) = """{"distilledText":"EXIT","category":"general","confidence":$conf}"""

class HybridTactileExtractorPurposeTest : FunSpec({
    fun extractor(gateway: HybridModelGateway, status: OnDeviceStatus, foreground: Boolean = true, lines: MutableList<String> = mutableListOf()) = HybridTactileExtractor(
        gateway = gateway,
        onDeviceAdmin = FakeAdmin(status),
        reporter = RouteReporter { },
        connectivity = object : ConnectivityProbe { override fun isOnline() = true },
        foreground = FakeForegroundProbe(foreground),
        appCheck = object : AppCheckProbe {
            override val providerName = "debug"
            override suspend fun tokenOk() = true
        },
        aiBackend = "googleAI",
        debugBuild = false,
        logLine = { lines += it },
        warnLine = { },
        traceSink = { },
    )

    fun opts(mode: InferenceModeName, deep: Boolean = false) = ExtractorOptions(
        maxWords = 3,
        cloudFallbackEnabled = true,
        cloudModel = "cloud-model",
        inferenceMode = mode,
        deepVerify = deep,
    )

    val ocr = listOf(OcrToken("EXIT", 0.9f))

    test("Deep Verify passes DeepVerify with PREFER_IN_CLOUD in the foreground") {
        runTest {
            val gw = FakeHybridModelGateway { _, _ -> GatewayResponse(json(0.9), Route.InCloud) }
            val r = extractor(gw, OnDeviceStatus.AVAILABLE).extract(null, ocr, opts(InferenceModeName.PREFER_IN_CLOUD, deep = true))
            check(gw.calls == listOf(InferenceModeName.PREFER_IN_CLOUD to RequestPurpose.DeepVerify)) { gw.calls.toString() }
            check(r.inferenceSource == Route.DeepVerifyCloud) { r.inferenceSource.toString() }
        }
    }

    test("Smart Glance passes SmartGlance, also for a PREFER_IN_CLOUD mode") {
        runTest {
            val gw = FakeHybridModelGateway { _, _ -> GatewayResponse(json(0.9), Route.InCloud) }
            extractor(gw, OnDeviceStatus.AVAILABLE).extract(null, ocr, opts(InferenceModeName.PREFER_IN_CLOUD))
            check(gw.calls == listOf(InferenceModeName.PREFER_IN_CLOUD to RequestPurpose.SmartGlance)) { gw.calls.toString() }
        }
    }

    test("the ONLY_IN_CLOUD resend passes SmartGlance") {
        runTest {
            val gw = FakeHybridModelGateway { mode, _ ->
                if (mode == InferenceModeName.ONLY_IN_CLOUD) GatewayResponse(json(0.9), Route.InCloud)
                else GatewayResponse(json(0.1), Route.OnDevice)
            }
            extractor(gw, OnDeviceStatus.AVAILABLE).extract(null, ocr, opts(InferenceModeName.PREFER_ON_DEVICE))
            check(
                gw.calls == listOf(
                    InferenceModeName.PREFER_ON_DEVICE to RequestPurpose.SmartGlance,
                    InferenceModeName.ONLY_IN_CLOUD to RequestPurpose.SmartGlance,
                ),
            ) { gw.calls.toString() }
        }
    }

    test("a timeout with status UNAVAILABLE records reason none") {
        runTest {
            val gw = FakeHybridModelGateway { _, _ -> CompletableDeferred<GatewayResponse>().await() }
            val r = extractor(gw, OnDeviceStatus.UNAVAILABLE).extract(null, ocr, opts(InferenceModeName.PREFER_ON_DEVICE))
            check(r.inferenceSource == Route.DeterministicFallback) { r.inferenceSource.toString() }
            check(r.escalationReason == EscalationReason.None) { r.escalationReason.toString() }
        }
    }

    test("a timeout in ONLY_IN_CLOUD with an available model records reason none") {
        runTest {
            val gw = FakeHybridModelGateway { _, _ -> CompletableDeferred<GatewayResponse>().await() }
            val r = extractor(gw, OnDeviceStatus.AVAILABLE).extract(null, ocr, opts(InferenceModeName.ONLY_IN_CLOUD))
            check(r.escalationReason == EscalationReason.None) { r.escalationReason.toString() }
        }
    }

    test("an ONLY_ON_DEVICE exception records onDeviceError") {
        runTest {
            val gw = FakeHybridModelGateway { _, _ -> throw IllegalStateException("boom") }
            val r = extractor(gw, OnDeviceStatus.AVAILABLE).extract(null, ocr, opts(InferenceModeName.ONLY_ON_DEVICE))
            check(r.escalationReason == EscalationReason.OnDeviceError) { r.escalationReason.toString() }
        }
    }

    test("an invalid-argument error is retried once with no thinking config and logs thinkingRetry once") {
        runTest {
            var n = 0
            val gw = FakeHybridModelGateway { _, _ ->
                if (n++ == 0) throw IllegalStateException("Request contains an invalid argument.")
                GatewayResponse(json(0.9), Route.InCloud)
            }
            val lines = mutableListOf<String>()
            val r = extractor(gw, OnDeviceStatus.AVAILABLE, lines = lines).extract(null, ocr, opts(InferenceModeName.PREFER_IN_CLOUD))
            check(gw.thinkingCalls == listOf(ThinkingVariant.Configured, ThinkingVariant.None)) { gw.thinkingCalls.toString() }
            check(r.inferenceSource == Route.InCloud) { r.inferenceSource.toString() }
            val retries = lines.filter { it == "thinkingRetry model=cloud-model reason=invalidArgument" }
            check(retries.size == 1) { lines.toString() }
        }
    }

    test("only one thinking retry happens when the retry also fails") {
        runTest {
            val gw = FakeHybridModelGateway { _, _ -> throw IllegalStateException("Request contains an invalid argument.") }
            val lines = mutableListOf<String>()
            val r = extractor(gw, OnDeviceStatus.AVAILABLE, lines = lines).extract(null, ocr, opts(InferenceModeName.ONLY_IN_CLOUD))
            check(gw.thinkingCalls == listOf(ThinkingVariant.Configured, ThinkingVariant.None)) { gw.thinkingCalls.toString() }
            check(lines.count { it.startsWith("thinkingRetry") } == 1) { lines.toString() }
            check(r.inferenceSource == Route.DeterministicFallback) { r.inferenceSource.toString() }
        }
    }

    test("a non invalid-argument error is not retried with the none variant") {
        runTest {
            val gw = FakeHybridModelGateway { _, _ -> throw IllegalStateException("boom") }
            extractor(gw, OnDeviceStatus.AVAILABLE).extract(null, ocr, opts(InferenceModeName.ONLY_IN_CLOUD))
            check(gw.thinkingCalls == listOf(ThinkingVariant.Configured)) { gw.thinkingCalls.toString() }
        }
    }
})