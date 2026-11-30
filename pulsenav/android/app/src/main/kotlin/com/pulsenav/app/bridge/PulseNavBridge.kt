package com.pulsenav.app.bridge

import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import com.pulsenav.app.ai.FormatResult
import com.pulsenav.app.notifications.ConfirmationLedger
import com.pulsenav.app.notifications.ContactPageResult
import com.pulsenav.app.notifications.PickOutcome
import com.pulsenav.app.notifications.HandOffLauncher
import com.pulsenav.app.notifications.HandOffResult
import com.pulsenav.app.notifications.MessageEvents
import com.pulsenav.app.notifications.MessageStore
import com.pulsenav.app.notifications.ReplyResult
import com.pulsenav.app.notifications.ReplySender
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

const val COMMANDS_CHANNEL = "com.pulsenav.app/commands"
const val TELEMETRY_CHANNEL = "com.pulsenav.app/telemetry"

private const val CAMERA_START_TIMEOUT_MS = 5000L
private const val SUMMARY_TIMEOUT_MS = 12000L
private const val SEND_TIMEOUT_MS = 2000L

/** Fields each message event may carry (requirement 14.2). Anything else is dropped before emitting. */
private val MESSAGE_EVENT_FIELDS: Map<String, Set<String>> = mapOf(
    BridgeContract.EVENT_MESSAGE_POSTED to setOf("type", "id", "appPackage", "canReply", "arrivedAtMs"),
    BridgeContract.EVENT_MESSAGE_REMOVED to setOf("type", "id"),
    BridgeContract.EVENT_LISTENER_STATE to setOf("type", "connected"),
)

class PulseNavBridge(
    messenger: BinaryMessenger,
    private val camera: CameraDelegate = NoCameraDelegate(),
    private val haptics: HapticsDelegate = NoOpHapticsDelegate(),
    private val ai: AiDelegate = NoOpAiDelegate(),
    private val permissions: PermissionDelegate = NoOpPermissionDelegate(),
    private val screen: ScreenDelegate = NoOpScreenDelegate(),
    private val messageSystem: MessageSystemDelegate = NoOpMessageSystemDelegate(),
    /** Null (default) makes every send reply `failed`. */
    private val replySender: ReplySender? = null,
    private val handOff: HandOffLauncher? = null,
    /** Shared by sendReply, launchSmsCompose and shareText (at-most-once per Confirmation_Id). */
    private val ledger: ConfirmationLedger = ConfirmationLedger(),
    /** Resolves a `contactToken` or `contactEntry` recipient value to a number. Wired by the contact commands. */
    private val contactNumber: (kind: String, value: String) -> String? = { _, _ -> null },
    private val contacts: ContactsDelegate = NoOpContactsDelegate(),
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

    /** Installed in [MessageEvents] so the listener service can reach this bridge's sink. */
    private val messageEmitter: (Map<String, Any?>) -> Unit = { event ->
        val allowed = MESSAGE_EVENT_FIELDS[event["type"]]
        if (allowed != null) emit(event.filterKeys { it in allowed })
    }

    init {
        commands.setMethodCallHandler(this)
        telemetry.setStreamHandler(this)
        MessageEvents.emitter = messageEmitter
    }

    /** Unregisters both channels and releases hardware. Call on engine detach. */
    fun dispose() {
        shutdownHardware()
        if (MessageEvents.emitter === messageEmitter) MessageEvents.emitter = null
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

            // ---- Incoming message reader commands (requirement 14) ----

            // Revoked access empties the store (requirement 5.7).
            BridgeContract.CMD_GET_NOTIFICATION_ACCESS_STATE -> withNoArgs(raw, reply) {
                offMain(reply, mapOf("granted" to false, "connected" to false)) {
                    val granted = messageSystem.isAccessGranted()
                    if (!granted) MessageStore.onNotificationAccessRevoked()
                    reply.success(mapOf("granted" to granted, "connected" to (granted && MessageStore.connected)))
                }
            }

            BridgeContract.CMD_OPEN_NOTIFICATION_ACCESS_SETTINGS -> withNoArgs(raw, reply) {
                reply.success(try { messageSystem.openNotificationAccessSettings() } catch (e: Exception) { false })
            }

            BridgeContract.CMD_OPEN_APP_INFO_SETTINGS -> withNoArgs(raw, reply) {
                reply.success(try { messageSystem.openAppInfoSettings() } catch (e: Exception) { false })
            }

            BridgeContract.CMD_REBIND_LISTENER -> withNoArgs(raw, reply) {
                offMain(reply, false) { reply.success(messageSystem.rebindListener()) }
            }

            BridgeContract.CMD_GET_ALLOWED_APPS -> withNoArgs(raw, reply) {
                offMain(reply, emptyList<Any>()) { reply.success(messageSystem.allowedApps()) }
            }

            BridgeContract.CMD_SET_ALLOWED_APPS -> withValid(ArgValidator.setAllowedApps(raw), reply) { args ->
                @Suppress("UNCHECKED_CAST")
                val entries = args["entries"] as List<Map<String, Any>>
                offMain(reply, false) { reply.success(messageSystem.setAllowedApps(entries)) }
            }

            // Maps carry no body, sender number or Reply_Action (MessageStore.toDartMap).
            BridgeContract.CMD_LIST_MESSAGES -> withNoArgs(raw, reply) {
                offMain(reply, emptyList<Any>()) { reply.success(MessageStore.list().map { it.toDartMap() }) }
            }

            BridgeContract.CMD_GET_MESSAGE_TEXT -> withValid(ArgValidator.getMessageText(raw), reply) { args ->
                val id = args["id"] as String
                offMain(reply, null) { reply.success(MessageStore.getText(id)) }
            }

            BridgeContract.CMD_MARK_READ -> withValid(ArgValidator.markRead(raw), reply) { args ->
                val id = args["id"] as String
                offMain(reply, false) { reply.success(MessageStore.markRead(id)) }
            }

            BridgeContract.CMD_CLEAR_MESSAGES -> withNoArgs(raw, reply) {
                offMain(reply, false) {
                    MessageStore.clear()
                    reply.success(true)
                }
            }

            // Reads the body from the store, so it never crosses the channel inbound. Replies within
            // SUMMARY_TIMEOUT_MS with {summary, route}; unknown id, timeout and failure give summary null.
            BridgeContract.CMD_SUMMARIZE_MESSAGE -> withValid(ArgValidator.summarizeMessage(raw), reply) { args ->
                val id = args["id"] as String
                val cloudModel = args["cloudModel"] as String
                val mode = args["inferenceMode"] as String
                // The extractor does not report which route answered, so the route follows the requested mode.
                val route = if (mode == "ONLY_ON_DEVICE") BridgeContract.ROUTE_ON_DEVICE else BridgeContract.ROUTE_CLOUD
                val none = mapOf("summary" to null, "route" to BridgeContract.ROUTE_ON_DEVICE)
                offMain(reply, none) {
                    val body = MessageStore.getText(id)
                    if (body == null) {
                        reply.success(none)
                    } else {
                        val out = withTimeoutOrNull(SUMMARY_TIMEOUT_MS) { ai.summarizeMessage(body, cloudModel, mode) }
                        reply.success(
                            when (out) {
                                is FormatResult.Ok -> mapOf("summary" to out.text, "route" to route)
                                else -> none
                            }
                        )
                    }
                }
            }

            // Send commands (requirements 10 and 11). Each replies {result} once, within SEND_TIMEOUT_MS.
            // No text, number or name is logged or emitted. A repeated Confirmation_Id replies duplicate
            // with no side effect.
            BridgeContract.CMD_SEND_REPLY -> withValid(ArgValidator.sendReply(raw), reply) { args ->
                val id = args["id"] as String
                val text = args["text"] as String
                val confirmationId = args["confirmationId"] as Int
                sendCommand(reply) {
                    if (!ledger.tryAccept(confirmationId)) return@sendCommand BridgeContract.RESULT_DUPLICATE
                    val message = MessageStore.get(id)
                    val sender = replySender
                    if (message == null) {
                        BridgeContract.RESULT_NO_REPLY_ACTION
                    } else if (sender == null) {
                        BridgeContract.RESULT_FAILED
                    } else {
                        when (sender.send(message, text)) {
                            ReplyResult.Handed -> BridgeContract.RESULT_HANDED
                            ReplyResult.NoReplyAction -> BridgeContract.RESULT_NO_REPLY_ACTION
                            ReplyResult.Expired -> BridgeContract.RESULT_EXPIRED
                            ReplyResult.Failed -> BridgeContract.RESULT_FAILED
                        }
                    }
                }
            }

            BridgeContract.CMD_LAUNCH_SMS_COMPOSE -> withValid(ArgValidator.launchSmsCompose(raw), reply) { args ->
                @Suppress("UNCHECKED_CAST")
                val recipient = args["recipient"] as Map<String, String>
                val text = args["text"] as String
                val confirmationId = args["confirmationId"] as Int
                sendCommand(reply) {
                    if (!ledger.tryAccept(confirmationId)) return@sendCommand BridgeContract.RESULT_DUPLICATE
                    val kind = recipient.getValue("kind")
                    val value = recipient.getValue("value")
                    val number = if (kind == BridgeContract.RECIPIENT_KIND_MESSAGE_ID) {
                        MessageStore.getSenderNumber(value)
                    } else {
                        contactNumber(kind, value)
                    }
                    if (number.isNullOrEmpty()) {
                        BridgeContract.RESULT_NO_NUMBER
                    } else {
                        handOffResult(handOff?.launchSmsCompose(number, text))
                    }
                }
            }

            BridgeContract.CMD_SHARE_TEXT -> withValid(ArgValidator.shareText(raw), reply) { args ->
                val text = args["text"] as String
                val confirmationId = args["confirmationId"] as Int
                sendCommand(reply) {
                    if (!ledger.tryAccept(confirmationId)) return@sendCommand BridgeContract.RESULT_DUPLICATE
                    handOffResult(handOff?.shareText(text))
                }
            }

            // ---- Contact commands (requirements 11 and 12). No name, label or number is logged. ----

            BridgeContract.CMD_GET_CONTACT_PERMISSION_STATE -> withNoArgs(raw, reply) {
                offMain(reply, mapOf("granted" to false, "blocked" to false)) {
                    val granted = contacts.isGranted()
                    reply.success(mapOf("granted" to granted, "blocked" to (!granted && contacts.isBlocked())))
                }
            }

            // Waits for the user, so there is no timeout. Not run in `scope`: the system dialog pauses
            // the activity, and shutdownHardware must not cancel the pending reply.
            BridgeContract.CMD_REQUEST_CONTACT_PERMISSION -> withNoArgs(raw, reply) {
                try {
                    contacts.requestPermission { status -> reply.success(mapOf("result" to status)) }
                } catch (e: Exception) {
                    reply.success(mapOf("result" to BridgeContract.RESULT_DENIED))
                }
            }

            // Waits for the user, so there is no timeout. Same scope rule as requestContactPermission.
            BridgeContract.CMD_PICK_CONTACT -> withNoArgs(raw, reply) {
                try {
                    contacts.pick { outcome -> reply.success(pickResult(outcome)) }
                } catch (e: Exception) {
                    reply.success(mapOf("result" to BridgeContract.RESULT_FAILED))
                }
            }

            BridgeContract.CMD_LIST_CONTACT_PAGE -> withValid(ArgValidator.listContactPage(raw), reply) { args ->
                val page = args["page"] as Int
                val failed = contactPageMap(BridgeContract.STATUS_FAILED)
                scope.launch {
                    try {
                        reply.success(withTimeoutOrNull(SEND_TIMEOUT_MS) { listContactPage(page) } ?: failed)
                    } catch (e: kotlinx.coroutines.CancellationException) {
                        reply.success(failed)
                        throw e
                    } catch (e: Exception) {
                        reply.success(failed)
                    }
                }
            }

            BridgeContract.CMD_CLEAR_CONTACT_LIST -> withNoArgs(raw, reply) {
                offMain(reply, false) { reply.success(contacts.clearList()) }
            }

            else -> reply.notImplemented()
        }
    }

    private fun pickResult(outcome: PickOutcome): Map<String, Any?> = when (outcome) {
        is PickOutcome.Picked -> mapOf(
            "result" to BridgeContract.RESULT_PICKED,
            "token" to outcome.token,
            "displayName" to outcome.displayName,
        )
        PickOutcome.Cancelled -> mapOf("result" to BridgeContract.RESULT_CANCELLED)
        PickOutcome.Failed -> mapOf("result" to BridgeContract.RESULT_FAILED)
    }

    private fun contactPageMap(status: String, page: ContactPageResult? = null): Map<String, Any?> = mapOf(
        "status" to status,
        "total" to (page?.total ?: 0),
        "pageCount" to (page?.pageCount ?: 0),
        "entries" to (page?.entries.orEmpty().map {
            mapOf("token" to it.token, "displayName" to it.displayName, "label" to it.label)
        }),
    )

    /** Blocking read: callers run it off the main thread. */
    private fun listContactPage(page: Int): Map<String, Any?> {
        if (!contacts.isGranted()) return contactPageMap(BridgeContract.STATUS_NO_PERMISSION)
        return try {
            contactPageMap(BridgeContract.STATUS_OK, contacts.page(page))
        } catch (e: SecurityException) {
            contactPageMap(BridgeContract.STATUS_NO_PERMISSION)
        }
    }

    @Volatile
    private var handOffPending = false

    /**
     * Called from MainActivity.onResume. True once when the app returns to the foreground after a
     * launched hand-off. Dart observes the same return through the Flutter lifecycle (resumed) and plays
     * handoffReturned(), so no new event type is added to the contract.
     */
    fun onActivityResumed(): Boolean {
        val pending = handOffPending
        handOffPending = false
        return pending
    }

    private fun handOffResult(result: HandOffResult?): String = when (result) {
        HandOffResult.Launched -> {
            handOffPending = true
            BridgeContract.RESULT_LAUNCHED
        }
        HandOffResult.NoApp -> BridgeContract.RESULT_NO_APP
        HandOffResult.Failed, null -> BridgeContract.RESULT_FAILED
    }

    /** Runs a send off the main thread and replies `{result}`; timeout, error or cancel reply `failed`. */
    private fun sendCommand(reply: OnceReply, block: suspend () -> String) {
        val failed = mapOf("result" to BridgeContract.RESULT_FAILED)
        scope.launch {
            try {
                val result = withTimeoutOrNull(SEND_TIMEOUT_MS) { block() } ?: BridgeContract.RESULT_FAILED
                reply.success(mapOf("result" to result))
            } catch (e: kotlinx.coroutines.CancellationException) {
                reply.success(failed)
                throw e
            } catch (e: Exception) {
                reply.success(failed)
            }
        }
    }

    private inline fun withNoArgs(raw: Map<*, *>?, reply: OnceReply, block: () -> Unit) {
        if (!noArgs(raw)) reply.error("invalid_arguments", "no arguments expected", null) else block()
    }

    /**
     * Runs [block] on the background scope. An exception replies [fallback] (or an internal error when
     * null), and cancellation by [shutdownHardware] still sends the one reply.
     */
    private fun offMain(reply: OnceReply, fallback: Any?, block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
            } catch (e: kotlinx.coroutines.CancellationException) {
                reply.success(fallback)
                throw e
            } catch (e: Exception) {
                if (fallback == null) reply.error("internal_error", e.message, null) else reply.success(fallback)
            }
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
