package com.pulsenav.app.notifications

import android.content.ContentResolver
import android.provider.ContactsContract
import java.util.UUID

/** A contact with the number chosen for it. [number] is an optional '+' followed by digits. Kotlin memory only. */
data class ContactRecord(val raw: RawContact, val number: String)

/** One phone row of a contact, in provider order. */
data class PhoneCandidate(val number: String, val type: Int, val superPrimary: Boolean)

/** Reads contacts that have a phone number. Throws [SecurityException] when READ_CONTACTS is missing. */
fun interface ContactSource {
    fun query(): List<ContactRecord>
}

/** One page of the directory. [entries] never holds a phone number. */
data class ContactPageResult(val total: Int, val pageCount: Int, val entries: List<ContactEntry>)

/** Pure number rules of requirement 12.3. */
object ContactNumbers {
    /** `ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE`. */
    const val TYPE_MOBILE = 2

    /** Optional leading '+', then digits only. Null when no digit remains. */
    fun normalize(raw: String): String? {
        val trimmed = raw.trim()
        val digits = trimmed.filter { it in '0'..'9' }
        if (digits.isEmpty()) return null
        return if (trimmed.startsWith("+")) "+$digits" else digits
    }

    /** IS_SUPER_PRIMARY first, else the first mobile number, else the first number, in provider order. */
    fun choose(candidates: List<PhoneCandidate>): String? {
        val usable = candidates.mapNotNull { c -> normalize(c.number)?.let { c to it } }
        return (usable.firstOrNull { it.first.superPrimary }
            ?: usable.firstOrNull { it.first.type == TYPE_MOBILE }
            ?: usable.firstOrNull())?.second
    }
}

/** [ContactSource] over the contacts provider. Needs READ_CONTACTS. Run off the main thread. */
class ContentResolverContactSource(private val resolver: ContentResolver) : ContactSource {
    override fun query(): List<ContactRecord> {
        val phone = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val projection = arrayOf(
            ContactsContract.CommonDataKinds.Phone.CONTACT_ID,
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            ContactsContract.CommonDataKinds.Phone.STARRED,
            ContactsContract.CommonDataKinds.Phone.NUMBER,
            ContactsContract.CommonDataKinds.Phone.TYPE,
            ContactsContract.CommonDataKinds.Phone.IS_SUPER_PRIMARY,
        )
        val names = LinkedHashMap<Long, Pair<String, Boolean>>()
        val numbers = LinkedHashMap<Long, MutableList<PhoneCandidate>>()
        val cursor = resolver.query(
            phone, projection, null, null,
            "${ContactsContract.CommonDataKinds.Phone.CONTACT_ID} ASC, ${ContactsContract.CommonDataKinds.Phone._ID} ASC",
        ) ?: throw IllegalStateException("contacts provider unavailable")
        cursor.use {
            while (it.moveToNext()) {
                val id = it.getLong(0)
                if (!names.containsKey(id)) names[id] = (it.getString(1) ?: "") to (it.getInt(2) != 0)
                numbers.getOrPut(id) { ArrayList() }
                    .add(PhoneCandidate(it.getString(3) ?: "", it.getInt(4), it.getInt(5) != 0))
            }
        }
        val out = ArrayList<ContactRecord>(names.size)
        for ((id, info) in names) {
            val number = ContactNumbers.choose(numbers[id].orEmpty()) ?: continue
            val name = info.first.trim().take(ContactDirectory.MAX_NAME_CHARS)
            out.add(ContactRecord(RawContact(id, name, info.second, number.filter { c -> c in '0'..'9' }), number))
        }
        return out
    }
}

/**
 * Requirements 12.2 to 12.7, 12.25, 12.26. Builds the ordered, capped list once per list lifetime
 * (until [clear] or the idle drop), pages it by 4, and hands out opaque Contact_Tokens. Names and
 * numbers stay in memory here. Thread-safe. Never logs a name, label or number.
 */
class ContactDirectory(
    private val source: ContactSource,
    private val recentSenders: () -> List<Pair<String, Long>> = { emptyList() },
    private val clock: () -> Long = { System.currentTimeMillis() },
    private val tokenFactory: () -> String = { UUID.randomUUID().toString() },
    private val idleDropMs: Long = IDLE_DROP_MS,
) {
    private var entries: List<ContactEntry>? = null
    private var numbersByToken: Map<String, String> = emptyMap()
    private var lastTouchMs = 0L

    /** Number of times the source was queried (test aid for "built once per list lifetime"). */
    @get:Synchronized
    var buildCount: Int = 0
        private set

    /** Returns page [pageNumber] (1-based), building the list first when none is held. */
    @Synchronized
    fun page(pageNumber: Int): ContactPageResult {
        val list = ensureBuilt()
        touch()
        val pages = ContactPaging.pages(list)
        return ContactPageResult(list.size, pages.size, pages.getOrElse(pageNumber - 1) { emptyList() })
    }

    /** The number behind a Contact_Token of the current list, or null when it is not in the list. */
    @Synchronized
    fun numberForToken(token: String): String? {
        dropIfIdle()
        if (entries == null) return null
        touch()
        return numbersByToken[token]
    }

    /** Drops the list and every token. True when a list was held. */
    @Synchronized
    fun clear(): Boolean {
        val had = entries != null
        entries = null
        numbersByToken = emptyMap()
        return had
    }

    private fun ensureBuilt(): List<ContactEntry> {
        dropIfIdle()
        entries?.let { return it }
        val records = source.query()
        buildCount++
        val byId = records.associateBy { it.raw.id }
        val ordered = ContactOrdering.order(records.map { it.raw }, recentSenders())
        val built = ArrayList<ContactEntry>(ordered.size)
        val numbers = HashMap<String, String>(ordered.size)
        for (raw in ordered) {
            val record = byId[raw.id] ?: continue
            val token = tokenFactory()
            built.add(ContactEntry(token, raw.displayName, ContactLabel.labelFor(raw.displayName, raw.phoneDigits)))
            numbers[token] = record.number
        }
        entries = built
        numbersByToken = numbers
        return built
    }

    private fun touch() {
        lastTouchMs = clock()
    }

    private fun dropIfIdle() {
        if (entries != null && clock() - lastTouchMs >= idleDropMs) clear()
    }

    companion object {
        const val MAX_NAME_CHARS = 64
        const val IDLE_DROP_MS = 10 * 60 * 1000L
    }
}
