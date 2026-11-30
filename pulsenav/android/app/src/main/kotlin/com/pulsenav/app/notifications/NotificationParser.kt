package com.pulsenav.app.notifications

/** One MessagingStyle message, already extracted from the framework type. */
data class StyleMessageInput(
    val text: CharSequence?,
    val timestampMs: Long,
    /** Sender Person name, or null when absent. */
    val senderName: CharSequence?,
)

/** One notification action, already extracted from the framework type. */
data class ActionInput(
    val hasRemoteInput: Boolean,
    /** True when the action's semantic action is SEMANTIC_ACTION_REPLY. */
    val isSemanticReply: Boolean,
    /** Opaque handle to the framework Notification.Action; the parser never inspects it. */
    val handle: Any?,
)

/**
 * Immutable view of a StatusBarNotification, built by a thin adapter in MessageListenerService.
 * Holds only the fields of requirement 4.15. No Android types, so the parser is plain JVM.
 */
data class ParsedNotificationInput(
    val packageName: String,
    val key: String,
    val postTimeMs: Long,
    val flags: Int,
    val category: String?,
    /** True when the notification style is MessagingStyle. */
    val isMessagingStyle: Boolean,
    val styleMessages: List<StyleMessageInput>,
    /** MessagingStyle conversation title, or null. */
    val conversationTitle: CharSequence?,
    val title: CharSequence?,
    val text: CharSequence?,
    val bigText: CharSequence?,
    /** `tel:` URI of the chosen sender Person, or null. */
    val senderUri: String?,
    val actions: List<ActionInput>,
)

/** Result of a successful parse; becomes an Incoming_Message in MessageStore. */
data class ParsedNotification(
    val key: String,
    val appPackage: String,
    val senderName: String,
    val body: String,
    val timestampMs: Long,
    /** Normalized dialable number derived by SenderNumberDeriver, kept in Kotlin memory only. */
    val senderNumber: String?,
    val canReply: Boolean,
    /** Opaque handle of the chosen Reply_Action, or null. Kotlin memory only. */
    val replyActionHandle: Any?,
)

object NotificationParser {
    const val MAX_BODY_CHARS = 500
    const val MAX_SENDER_CHARS = 64
    const val UNKNOWN_SENDER = "Unknown"
    const val CATEGORY_MESSAGE = "msg"

    // Notification.FLAG_* values, inlined so this object has no Android dependency.
    const val FLAG_ONGOING_EVENT = 0x00000002
    const val FLAG_FOREGROUND_SERVICE = 0x00000040
    const val FLAG_GROUP_SUMMARY = 0x00000200
    private const val REJECTED_FLAGS = FLAG_ONGOING_EVENT or FLAG_FOREGROUND_SERVICE or FLAG_GROUP_SUMMARY

    /** Requirement 4.4 to 4.10, 4.15, 4.18. Returns null for anything that creates no Incoming_Message. */
    fun parse(
        input: ParsedNotificationInput,
        allowListEnabled: Boolean,
        ownPackage: String,
    ): ParsedNotification? = try {
        parseUnsafe(input, allowListEnabled, ownPackage)
    } catch (_: Exception) {
        null
    }

    private fun parseUnsafe(
        input: ParsedNotificationInput,
        allowListEnabled: Boolean,
        ownPackage: String,
    ): ParsedNotification? {
        if (!allowListEnabled) return null
        if (input.packageName == ownPackage) return null
        if (input.flags and REJECTED_FLAGS != 0) return null

        val hasStyleMessages = input.isMessagingStyle && input.styleMessages.isNotEmpty()
        if (!hasStyleMessages && input.category != CATEGORY_MESSAGE) return null

        val rawBody: CharSequence?
        val rawSender: String
        val timestamp: Long
        val titleForNumber: CharSequence?
        if (hasStyleMessages) {
            val latest = latestMessage(input.styleMessages)
            rawBody = latest.text
            rawSender = firstNonBlank(latest.senderName, input.conversationTitle)
            timestamp = latest.timestampMs
            titleForNumber = latest.senderName ?: input.conversationTitle
        } else {
            rawBody = input.bigText?.takeIf { it.isNotEmpty() } ?: input.text
            rawSender = firstNonBlank(input.title)
            timestamp = input.postTimeMs
            titleForNumber = input.title
        }

        val body = truncate(rawBody?.toString()?.trim().orEmpty(), MAX_BODY_CHARS)
        if (body.isBlank()) return null
        val sender = truncate(rawSender, MAX_SENDER_CHARS).trim().ifEmpty { UNKNOWN_SENDER }

        val reply = chooseReplyAction(input.actions)
        return ParsedNotification(
            key = input.key,
            appPackage = input.packageName,
            senderName = sender,
            body = body,
            timestampMs = timestamp,
            senderNumber = SenderNumberDeriver.derive(input.senderUri, titleForNumber?.toString()),
            canReply = reply != null,
            replyActionHandle = reply?.handle,
        )
    }

    /** Greatest timestamp; the last one in list order when timestamps are equal. */
    private fun latestMessage(messages: List<StyleMessageInput>): StyleMessageInput {
        var best = messages[0]
        for (m in messages) if (m.timestampMs >= best.timestampMs) best = m
        return best
    }

    /** First SEMANTIC_ACTION_REPLY action with a RemoteInput, else the first action with a RemoteInput. */
    private fun chooseReplyAction(actions: List<ActionInput>): ActionInput? {
        val withInput = actions.filter { it.hasRemoteInput }
        return withInput.firstOrNull { it.isSemanticReply } ?: withInput.firstOrNull()
    }

    private fun firstNonBlank(vararg candidates: CharSequence?): String {
        for (c in candidates) {
            val s = c?.toString()?.trim()
            if (!s.isNullOrEmpty()) return s
        }
        return ""
    }

    /** Cuts to at most [max] chars without splitting a surrogate pair. */
    private fun truncate(s: String, max: Int): String {
        if (s.length <= max) return s
        var end = max
        if (Character.isHighSurrogate(s[end - 1])) end -= 1
        return s.substring(0, end)
    }
}
