package com.pulsenav.app.bridge

import com.pulsenav.app.ai.FormatResult

/** Camera pipeline hooks. The real CameraX implementation is wired in phase 3. */
interface CameraDelegate {
    /** Returns true when the pipeline is running, false when permission is denied or no camera exists. */
    suspend fun start(): Boolean

    /** Unbinds every use case. Must be idempotent and return quickly. */
    fun stop()

    /** Flutter texture id of the camera preview, or null when there is no preview. */
    fun previewTextureId(): Int? = null

    /**
     * Last known upright preview geometry `{type:"preview", width, height, rotationDegrees}`,
     * or null when no preview geometry is known.
     */
    fun previewInfo(): Map<String, Any?>? = null
}

/** Vibration hooks. The real [android.os.Vibrator] implementation is wired in phase 3. */
interface HapticsDelegate {
    fun playMorse(args: Map<String, Any?>)
    fun playRaw(timings: List<Long>, amplitudes: List<Int>)
    fun alignmentTick(locked: Boolean)
    fun cancel()
}

/** Hybrid AI hooks. The real Firebase AI Logic implementation is wired in phase 3. */
interface AiDelegate {
    suspend fun runSmartGlance(args: Map<String, Any?>): Map<String, Any?>
    fun setReadingMode(mode: String)
    fun cancelAll()

    /** Text-only Format_Request. [inferenceMode] is an `InferenceModeName` name (validated by [ArgValidator]). */
    suspend fun formatMessage(text: String, cloudModel: String, inferenceMode: String): FormatResult

    /** Text-only summary request over a stored message body. Returns the raw model text or NoResult. */
    suspend fun summarizeMessage(body: String, cloudModel: String, inferenceMode: String): FormatResult
}

/** Runtime permission hooks. Both calls happen on the main thread. */
interface PermissionDelegate {
    /** Calls [onResult] exactly once with "granted", "denied" or "permanentlyDenied". */
    fun requestCameraPermission(onResult: (String) -> Unit)

    /** Opens the app details settings page. Returns false when no activity could handle it. */
    fun openAppSettings(): Boolean
}

/** Window hooks. Called on the main thread. */
interface ScreenDelegate {
    /** Adds or clears `FLAG_KEEP_SCREEN_ON` on the activity window. */
    fun setKeepScreenOn(on: Boolean)

    /** Sets system gesture exclusion rects (`[left, top, right, bottom]` px). No-op below API 29. */
    fun setGestureExclusionRects(rects: List<IntArray>) {}
}

class NoOpScreenDelegate : ScreenDelegate {
    override fun setKeepScreenOn(on: Boolean) {}
}

/** Default: nothing can be asked, so the answer is always "denied". */
class NoOpPermissionDelegate : PermissionDelegate {
    override fun requestCameraPermission(onResult: (String) -> Unit) = onResult("denied")
    override fun openAppSettings(): Boolean = false
}

/**
 * Shares one system dialog between concurrent requests and answers each waiting callback exactly once.
 * All members must be called on the main thread. Pure Kotlin so it can be unit tested.
 */
class CameraPermissionCoordinator(
    private val isGranted: () -> Boolean,
    private val shouldShowRationale: () -> Boolean,
    private val isReady: () -> Boolean,
    private val launch: () -> Unit,
) {
    private val pending = ArrayList<(String) -> Unit>()

    fun request(onResult: (String) -> Unit) {
        if (isGranted()) {
            onResult(GRANTED)
            return
        }
        if (pending.isNotEmpty()) {
            pending.add(onResult)
            return
        }
        if (!isReady()) {
            onResult(DENIED)
            return
        }
        pending.add(onResult)
        try {
            launch()
        } catch (e: Exception) {
            drain(DENIED)
        }
    }

    /** Called by the launcher callback. A denial with no rationale left means the system will not ask again. */
    fun onResult(granted: Boolean) {
        drain(
            when {
                granted -> GRANTED
                shouldShowRationale() -> DENIED
                else -> PERMANENTLY_DENIED
            }
        )
    }

    fun drain(status: String) {
        val waiting = ArrayList(pending)
        pending.clear()
        for (cb in waiting) {
            try { cb(status) } catch (_: Exception) {}
        }
    }

    companion object {
        const val GRANTED = "granted"
        const val DENIED = "denied"
        const val PERMANENTLY_DENIED = "permanentlyDenied"
    }
}

/** Stub that reports no camera available. */
class NoCameraDelegate : CameraDelegate {
    override suspend fun start(): Boolean = false
    override fun stop() {}
}

class NoOpHapticsDelegate : HapticsDelegate {
    override fun playMorse(args: Map<String, Any?>) {}
    override fun playRaw(timings: List<Long>, amplitudes: List<Int>) {}
    override fun alignmentTick(locked: Boolean) {}
    override fun cancel() {}
}

class NoOpAiDelegate : AiDelegate {
    override suspend fun runSmartGlance(args: Map<String, Any?>): Map<String, Any?> = emptyMap()
    override fun setReadingMode(mode: String) {}
    override fun cancelAll() {}
    override suspend fun formatMessage(text: String, cloudModel: String, inferenceMode: String): FormatResult =
        FormatResult.NoResult
    override suspend fun summarizeMessage(body: String, cloudModel: String, inferenceMode: String): FormatResult =
        FormatResult.NoResult
}
