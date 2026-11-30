package com.pulsenav.app.notifications

import android.app.Notification
import android.app.Person
import android.os.Build
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import com.pulsenav.app.bridge.BridgeContract
import com.pulsenav.app.haptics.HapticPatterns
import com.pulsenav.app.haptics.TactileReaderHaptics

/**
 * Receives notifications of allow-listed messaging apps (requirements 4, 5, 8.11). Fills the
 * process-wide [MessageStore] whether or not a Flutter engine is attached. Reads only the fields of
 * requirement 4.15 and logs no body or sender (4.18).
 */
class MessageListenerService : NotificationListenerService() {

    override fun onListenerConnected() {
        MessageStore.setConnected(true)
        MessageEvents.emit(mapOf("type" to BridgeContract.EVENT_LISTENER_STATE, "connected" to true))
    }

    override fun onListenerDisconnected() {
        MessageStore.setConnected(false)
        MessageEvents.emit(mapOf("type" to BridgeContract.EVENT_LISTENER_STATE, "connected" to false))
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        try {
            handlePosted(sbn ?: return)
        } catch (_: Throwable) {
            // Requirement 4.18: drop the notification and keep listening.
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        try {
            val key = sbn?.key ?: return
            for (id in MessageStore.dropReplyActionsForKey(key)) {
                MessageEvents.emit(mapOf("type" to BridgeContract.EVENT_MESSAGE_REMOVED, "id" to id))
            }
        } catch (_: Throwable) {
        }
    }

    private fun handlePosted(sbn: StatusBarNotification) {
        val allowList = AllowListStore.from(applicationContext)
        val enabled = allowList.isEnabled(sbn.packageName)
        if (!enabled) return
        val input = toInput(sbn) ?: return
        val parsed = NotificationParser.parse(input, enabled, packageName) ?: return
        val added = MessageStore.addOrDedupe(parsed, allowList.labelFor(parsed.appPackage)) ?: return
        bestEffortMessageReadyCue()
        MessageEvents.emit(
            mapOf(
                "type" to BridgeContract.EVENT_MESSAGE_POSTED,
                "id" to added.id,
                "appPackage" to added.appPackage,
                "canReply" to added.canReply,
                "arrivedAtMs" to added.arrivedAtMs,
            ),
        )
    }

    /** Plays messageReady() directly; needs no bridge. Silent when the system ignores it (8.11). */
    private fun bestEffortMessageReadyCue() {
        try {
            TactileReaderHaptics(applicationContext).playRaw(
                HapticPatterns.MESSAGE_READY_TIMINGS.toList(),
                HapticPatterns.MESSAGE_READY_AMPLITUDES.toList(),
            )
        } catch (_: Throwable) {
        }
    }

    /** Thin adapter from the framework type to the pure parser input. Null when unreadable. */
    @Suppress("DEPRECATION")
    private fun toInput(sbn: StatusBarNotification): ParsedNotificationInput? {
        val n = sbn.notification ?: return null
        val extras = n.extras ?: return null
        val isMessagingStyle = extras.getString(Notification.EXTRA_TEMPLATE) == MESSAGING_STYLE_TEMPLATE

        val styleMessages = ArrayList<StyleMessageInput>()
        var latestPersonUri: String? = null
        var latestTime = Long.MIN_VALUE
        if (isMessagingStyle) {
            val raw = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
            raw?.forEach { item ->
                val b = item as? Bundle ?: return@forEach
                val person = personOf(b)
                val time = b.getLong("time")
                styleMessages.add(
                    StyleMessageInput(
                        text = b.getCharSequence("text"),
                        timestampMs = time,
                        senderName = person?.name ?: b.getCharSequence("sender"),
                    ),
                )
                if (time >= latestTime) {
                    latestTime = time
                    latestPersonUri = person?.uri
                }
            }
        }

        val actions = n.actions?.map { a ->
            ActionInput(
                hasRemoteInput = !a.remoteInputs.isNullOrEmpty(),
                isSemanticReply = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                    a.semanticAction == Notification.Action.SEMANTIC_ACTION_REPLY,
                handle = a,
            )
        }.orEmpty()

        return ParsedNotificationInput(
            packageName = sbn.packageName,
            key = sbn.key,
            postTimeMs = sbn.postTime,
            flags = n.flags,
            category = n.category,
            isMessagingStyle = isMessagingStyle,
            styleMessages = styleMessages,
            conversationTitle = extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE),
            title = extras.getCharSequence(Notification.EXTRA_TITLE),
            text = extras.getCharSequence(Notification.EXTRA_TEXT),
            bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT),
            senderUri = latestPersonUri,
            actions = actions,
        )
    }

    @Suppress("DEPRECATION")
    private fun personOf(b: Bundle): Person? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return null
        return b.getParcelable("sender_person") as? Person
    }

    private companion object {
        const val MESSAGING_STYLE_TEMPLATE = "android.app.Notification\$MessagingStyle"
    }
}
