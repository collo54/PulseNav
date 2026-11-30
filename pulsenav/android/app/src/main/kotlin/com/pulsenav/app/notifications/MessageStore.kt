package com.pulsenav.app.notifications

/**
 * One stored Incoming_Message. The reply action handle and sender number stay in Kotlin memory only;
 * [toDartMap] is the only Dart-facing view and carries neither, nor the body (requirement 5.10).
 */
data class IncomingMessage(
    val id: String,
    val key: String,
    val appPackage: String,
    val appLabel: String,
    val sender: String,
    val body: String,
    val arrivedAtMs: Long,
    val unread: Boolean,
    val senderNumber: String?,
    val replyActionHandle: Any?,
    /** Notification timestamp, used only for de-duplication. */
    val sourceTimestampMs: Long = 0L,
) {
    val canReply: Boolean get() = replyActionHandle != null

    fun toDartMap(): Map<String, Any> = mapOf(
        "id" to id,
        "appPackage" to appPackage,
        "appLabel" to appLabel,
        "sender" to sender,
        "arrivedAtMs" to arrivedAtMs,
        "unread" to unread,
        "canReply" to canReply,
    )
}

/** A cached Summary for one message; dropped with its message. */
data class SummaryCacheEntry(val summary: String, val route: String)

/**
 * Requirements 4.11, 4.12, 5.1 to 5.12. Process-lifetime, in-memory only. Not owned by PulseNavBridge,
 * so the listener can fill it while no Flutter engine is attached.
 */
object MessageStore {
    const val CAPACITY = 20
    private const val MAX_BODY_CHARS = 500

    private val lock = Any()
    private val entries = ArrayList<IncomingMessage>() // newest first
    private val summaryCache = HashMap<String, SummaryCacheEntry>()
    private var nextId = 1L // never reused, so ids stay unique after removal (5.3)

    @Volatile var connected: Boolean = false
        private set

    /** Replaceable for tests. */
    @Volatile var clock: () -> Long = { System.currentTimeMillis() }

    fun setConnected(value: Boolean) {
        connected = value
    }

    /**
     * Adds [candidate] as an unread message at the front. Returns null when an entry with the same
     * (key, timestamp, body) is already held. Evicts the oldest entry beyond [CAPACITY].
     * Arrival time is the device clock, never earlier than the newest held entry, so the list stays
     * ordered newest first even if the clock steps backwards (5.1, 5.12).
     */
    fun addOrDedupe(
        candidate: ParsedNotification,
        appLabel: String = candidate.appPackage,
    ): IncomingMessage? = synchronized(lock) {
        val body = candidate.body.take(MAX_BODY_CHARS)
        if (entries.any { it.key == candidate.key && it.sourceTimestampMs == candidate.timestampMs && it.body == body }) {
            return@synchronized null
        }
        val newest = entries.firstOrNull()?.arrivedAtMs ?: Long.MIN_VALUE
        val message = IncomingMessage(
            id = "m${nextId++}",
            key = candidate.key,
            appPackage = candidate.appPackage,
            appLabel = appLabel,
            sender = candidate.senderName,
            body = body,
            arrivedAtMs = maxOf(clock(), newest),
            unread = true,
            senderNumber = candidate.senderNumber,
            replyActionHandle = candidate.replyActionHandle,
            sourceTimestampMs = candidate.timestampMs,
        )
        entries.add(0, message)
        while (entries.size > CAPACITY) {
            val evicted = entries.removeAt(entries.size - 1)
            summaryCache.remove(evicted.id)
        }
        message
    }

    fun list(): List<IncomingMessage> = synchronized(lock) { entries.toList() }

    fun get(id: String): IncomingMessage? = synchronized(lock) { entries.find { it.id == id } }

    fun getText(id: String): String? = synchronized(lock) { entries.find { it.id == id }?.body }

    /** Sets unread to false. False for an unknown id, with no change. Repeating keeps it false. */
    fun markRead(id: String): Boolean = synchronized(lock) {
        val i = entries.indexOfFirst { it.id == id }
        if (i < 0) return@synchronized false
        if (entries[i].unread) entries[i] = entries[i].copy(unread = false)
        true
    }

    fun clear() = synchronized(lock) {
        entries.clear()
        summaryCache.clear()
    }

    /**
     * Drops the Reply_Action (and so can-reply) of entries from notification [key]. The entries stay
     * (requirement 4.14). Returns the ids that had a Reply_Action, for messageRemoved events.
     */
    fun dropReplyActionsForKey(key: String): List<String> = synchronized(lock) {
        val affected = ArrayList<String>()
        for (i in entries.indices) {
            val m = entries[i]
            if (m.key == key && m.replyActionHandle != null) {
                entries[i] = m.copy(replyActionHandle = null)
                affected.add(m.id)
            }
        }
        affected
    }

    fun getReplyActionHandle(id: String): Any? = synchronized(lock) { entries.find { it.id == id }?.replyActionHandle }

    fun getSenderNumber(id: String): String? = synchronized(lock) { entries.find { it.id == id }?.senderNumber }

    /** Requirement 5.7: removes every message and Reply_Action. */
    fun onNotificationAccessRevoked() = clear()

    fun cachedSummary(id: String): SummaryCacheEntry? = synchronized(lock) { summaryCache[id] }

    /** Ignored for an id that is not held, so the cache never outlives its message. */
    fun cacheSummary(id: String, entry: SummaryCacheEntry) = synchronized(lock) {
        if (entries.any { it.id == id }) summaryCache[id] = entry
    }

    /** Test seam: empties the store and resets the connected flag. Id numbering continues. */
    internal fun resetForTest() {
        clear()
        connected = false
        clock = { System.currentTimeMillis() }
    }
}
