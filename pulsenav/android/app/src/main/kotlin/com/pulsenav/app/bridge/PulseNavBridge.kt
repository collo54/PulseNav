package com.pulsenav.app.bridge

import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import com.pulsenav.app.ai.FormatResult
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

const val COMMANDS_CHANNEL = "com.pulsenav.app/commands"
const val TELEMETRY_CHANNEL = "com.pulsenav.app/telemetry"

private const val CAMERA_START_TIMEOUT_MS = 5000L

class PulseNavBridge(
    messenger: BinaryMessenger,
    private val camera: CameraDelegate = NoCameraDelegate(),
    private val haptics: HapticsDelegate = NoOpHapticsDelegate(),
    private val ai: AiDelegate = NoOpAiDelegate(),
    private val permissions: PermissionDelegate = NoOpPermissionDelegate(),
    private val screen: ScreenDelegate = NoOpScreenDelegate(),
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val commands = MethodChannel(messenger, COMMANDS_CHANNEL)
    private val telemetry = EventChannel(messenger, TELEMETRY_CHANNEL)

    @Volatile
    private var sink: EventChannel.EventSink? = null

    @Volatile
    var volumeKeysActive: Boolean = false
        private set

    @Volatile
    private var readingMode: String = "glance"

    init {
        commands.setMethodCallHandler(this)
        telemetry.setStreamHandler(this)
    }

    /** Unregisters both channels and releases hardware. Call on engine detach. */
    fun dispose() {
        shutdownHardware()
        commands.setMethodCallHandler(null)
        telemetry.setStreamHandler(null)
        sink = null
    }

    // ---- EventChannel ----

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    /** Posts an event to the main thread. No-op when nobody listens. */
    fun emit(event: Map<String, Any?>) {
        if (sink == null) return
        mainHandler.post { sink?.success(event) }
    }

    // ---- MethodChannel ----

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val reply = OnceReply(result)
        try {
            dispatch(call, reply)
        } catch (t: Throwable) {
            reply.error("internal_error", t.message, null)
        }
    }

    private fun dispatch(call: MethodCall, reply: OnceReply) {
        val raw = call.arguments as? Map<*, *>
        when (call.method) {
            "startCameraPipeline" -> scope.launch {
                val ok = try {
                    withTimeoutOrNull(CAMERA_START_TIMEOUT_MS) { camera.start() } ?: false
                } catch (e: Exception) {
                    false
                }
                if (!ok) camera.stop()
                reply.success(ok)
            }

            // Texture id (Int) of the CameraX preview for Flutter's `Texture` widget, or null when no
            // preview exists. Kept separate from startCameraPipeline so that command stays a bool.
            // Takes no arguments. The preview has a fixed 4:3 default size.
            "getPreviewTextureId" -> reply.success(camera.previewTextureId())

            // Last upright preview geometry map (same shape as the "preview" telemetry event) or
            // null. Takes no arguments.
            "getPreviewInfo" -> reply.success(camera.previewInfo())

            // No arguments. Replies "granted", "denied" or "permanentlyDenied" once, after the dialog.
            "requestCameraPermission" -> if (!noArgs(raw)) {
                reply.error("invalid_arguments", "no arguments expected", null)
            } else {
                try {
                    permissions.requestCameraPermission { status -> reply.success(status) }
                } catch (e: Exception) {
                    reply.success("denied")
                }
            }

            // No arguments. Replies true when the settings page was started, false otherwise.
            "openAppSettings" -> if (!noArgs(raw)) {
                reply.error("invalid_arguments", "no arguments expected", null)
            } else {
                reply.success(
                    try { permissions.openAppSettings() } catch (e: Exception) { false }
                )
            }

            "stopCameraPipeline" -> {
                camera.stop()
                reply.success(null)
            }

            "pulseMorse" -> withValid(ArgValidator.pulseMorse(raw), reply) { args ->
                haptics.playMorse(args)
                reply.success(null)
            }

            "pulseRawWaveform" -> withValid(ArgValidator.pulseRawWaveform(raw), reply) { args ->
                @Suppress("UNCHECKED_CAST")
                haptics.playRaw(args["timings"] as List<Long>, args["amplitudes"] as List<Int>)
                reply.success(null)
            }

            "pulseAlignmentTick" -> {
                val locked = raw?.get("locked") as? Boolean
                if (locked == null) {
                    reply.error("invalid_arguments", "locked must be a bool", null)
                } else {
                    haptics.alignmentTick(locked)
                    reply.success(null)
                }
            }

            "stopHaptics" -> {
                haptics.cancel()
                reply.success(null)
            }

            "runSmartGlance" -> withValid(ArgValidator.runSmartGlance(raw), reply) { args ->
                scope.launch {
                    try {
                        reply.success(ai.runSmartGlance(args))
                    } catch (e: kotlinx.coroutines.CancellationException) {
                        reply.error("internal_error", "cancelled", null) // still exactly one reply
                        throw e
                    } catch (e: Exception) {
                        reply.error("internal_error", e.message, null)
                    }
                }
            }

            // Text-only Format_Request. Runs off the main thread (scope is Dispatchers.Default; the
            // cancelChildren in shutdownHardware stops it). Replies {status:"ok", text} or {status:"noResult"}.
            "formatMessage" -> withValid(ArgValidator.formatMessage(raw), reply) { args ->
                scope.launch {
                    try {
                        val out = ai.formatMessage(
                            args["text"] as String,
                            args["cloudModel"] as String,
                            args["inferenceMode"] as String,
                        )
                        reply.success(
                            when (out) {
                                is FormatResult.Ok -> mapOf("status" to "ok", "text" to out.text)
                                FormatResult.NoResult -> mapOf("status" to "noResult")
                            }
                        )
                    } catch (e: kotlinx.coroutines.CancellationException) {
                        reply.success(mapOf("status" to "noResult")) // still exactly one reply
                        throw e
                    } catch (e: Exception) {
                        reply.success(mapOf("status" to "noResult"))
                    }
                }
            }

            // Runs on the main thread (method channel calls arrive there). No-op below API 29.
            "setGestureExclusionRects" -> withValid(ArgValidator.setGestureExclusionRects(raw), reply) { args ->
                @Suppress("UNCHECKED_CAST")
                val rects = args["rects"] as List<IntArray>
                try {
                    screen.setGestureExclusionRects(rects)
                } catch (e: Exception) {
                    // Best effort: exclusion is a convenience, never fail the call.
                }
                reply.success(null)
            }

            "setReadingMode" -> withValid(ArgValidator.setReadingMode(raw), reply) { args ->
                readingMode = args["mode"] as String
                ai.setReadingMode(readingMode)
                reply.success(null)
            }

            "setVolumeKeysActive" -> withValid(ArgValidator.setVolumeKeysActive(raw), reply) { args ->
                volumeKeysActive = args["active"] as Boolean
                if (!volumeKeysActive) keysDown.clear()
                reply.success(null)
            }

            // Sets or clears FLAG_KEEP_SCREEN_ON. The method channel calls this on the main thread.
            "setKeepScreenOn" -> withValid(ArgValidator.setKeepScreenOn(raw), reply) { args ->
                screen.setKeepScreenOn(args["on"] as Boolean)
                reply.success(null)
            }

            else -> reply.notImplemented()
        }
    }

    private fun noArgs(raw: Map<*, *>?): Boolean = raw == null || raw.isEmpty()

    private inline fun withValid(
        validated: ArgValidator.Result,
        reply: OnceReply,
        block: (Map<String, Any?>) -> Unit,
    ) {
        when (validated) {
            is ArgValidator.Result.Ok -> block(validated.args)
            is ArgValidator.Result.Invalid -> reply.error("invalid_arguments", validated.reason, null)
        }
    }

    // ---- Volume keys and lifecycle ----

    /** Volume keys currently held. Touched only on the main thread (Activity key callbacks). */
    private val keysDown = HashSet<Int>()

    /**
     * Returns false when the system should handle the key (volume keys inactive, or not a volume key).
     * Otherwise consumes key-down and key-up (no volume popup) and, on key-down, emits the event.
     * Dart decides what the press means.
     */
    fun handleVolumeKey(keyCode: Int, event: KeyEvent): Boolean {
        if (!VolumeKeyMapper.shouldConsume(volumeKeysActive, keyCode)) return false
        when (event.action) {
            KeyEvent.ACTION_DOWN -> {
                val other = VolumeKeyMapper.otherKey(keyCode)
                val otherDown = other != null && other in keysDown
                keysDown.add(keyCode)
                VolumeKeyMapper.event(keyCode, event.repeatCount, otherDown)?.let { emit(it) }
            }
            KeyEvent.ACTION_UP -> keysDown.remove(keyCode)
        }
        return true
    }

    /** Cancels vibration, unbinds the camera and cancels in-flight inference. Synchronous and fast. */
    fun shutdownHardware() {
        keysDown.clear()
        try { haptics.cancel() } catch (_: Exception) {}
        try { camera.stop() } catch (_: Exception) {}
        try { ai.cancelAll() } catch (_: Exception) {}
        scope.coroutineContext.cancelChildren()
    }

    /** Guarantees one reply per call and posts it on the main thread. */
    private inner class OnceReply(private val result: MethodChannel.Result) {
        private val done = java.util.concurrent.atomic.AtomicBoolean(false)

        private fun post(block: () -> Unit) {
            if (!done.compareAndSet(false, true)) return
            if (Looper.myLooper() == Looper.getMainLooper()) block() else mainHandler.post(block)
        }

        fun success(value: Any?) = post { result.success(value) }
        fun error(code: String, message: String?, details: Any?) = post { result.error(code, message, details) }
        fun notImplemented() = post { result.notImplemented() }
    }
}
