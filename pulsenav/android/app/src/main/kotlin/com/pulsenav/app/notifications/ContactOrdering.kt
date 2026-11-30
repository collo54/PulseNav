package com.pulsenav.app.notifications

import com.pulsenav.app.ai.KeyboardCharacterSet
import java.text.Normalizer
import java.util.Locale

/** One contact as read from the provider. [phoneDigits] holds digits only (no '+'). */
data class RawContact(
    val id: Long,
    val displayName: String,
    val starred: Boolean,
    val phoneDigits: String,
)

/** One page entry. The phone number is never part of it. */
data class ContactEntry(
    val token: String,
    val displayName: String,
    val label: String,
)

/** Pure: no Android imports. Requirements 12.5, 12.6, 12.29. */
object ContactOrdering {
    const val MAX_ENTRIES = 200
    private const val SUFFIX_MATCH_DIGITS = 9

    /**
     * Orders starred contacts first, then unstarred contacts whose number matches a recent sender
     * number, then all others. Starred and other groups sort by display name (case-insensitive,
     * locale independent) then id. The recent group sorts by newest matching arrival time, newest
     * first (ties by name, then id). No contact id appears twice; at most [MAX_ENTRIES] are returned.
     *
     * [recentSenderNumbers] holds (derived sender number, arrival time in ms).
     */
    fun order(
        contacts: List<RawContact>,
        recentSenderNumbers: List<Pair<String, Long>>,
    ): List<RawContact> {
        val unique = LinkedHashMap<Long, RawContact>()
        for (c in contacts) if (!unique.containsKey(c.id)) unique[c.id] = c

        val senders = recentSenderNumbers.map { (number, at) -> digitsOf(number) to at }
        val nameThenId = compareBy<RawContact>({ nameKey(it.displayName) }, { it.id })

        val starred = ArrayList<RawContact>()
        val recent = ArrayList<Pair<RawContact, Long>>()
        val others = ArrayList<RawContact>()
        for (c in unique.values) {
            if (c.starred) {
                starred.add(c)
                continue
            }
            val digits = digitsOf(c.phoneDigits)
            val newest = senders.filter { (s, _) -> numbersMatch(digits, s) }.maxOfOrNull { it.second }
            if (newest != null) recent.add(c to newest) else others.add(c)
        }

        val result = ArrayList<RawContact>(unique.size)
        result.addAll(starred.sortedWith(nameThenId))
        result.addAll(
            recent.sortedWith(
                compareByDescending<Pair<RawContact, Long>> { it.second }
                    .thenBy { nameKey(it.first.displayName) }
                    .thenBy { it.first.id },
            ).map { it.first },
        )
        result.addAll(others.sortedWith(nameThenId))
        return if (result.size > MAX_ENTRIES) result.subList(0, MAX_ENTRIES).toList() else result
    }

    /** Requirement 12.6: equal digits, or both at least 9 digits with equal last 9 digits. */
    fun numbersMatch(a: String, b: String): Boolean {
        if (a.isEmpty() || b.isEmpty()) return false
        if (a == b) return true
        return a.length >= SUFFIX_MATCH_DIGITS && b.length >= SUFFIX_MATCH_DIGITS &&
            a.takeLast(SUFFIX_MATCH_DIGITS) == b.takeLast(SUFFIX_MATCH_DIGITS)
    }

    private fun digitsOf(s: String): String = s.filter { it in '0'..'9' }

    private fun nameKey(name: String): String = name.lowercase(Locale.ROOT)
}

/** Pure. Requirements 12.7, 12.28. */
object ContactPaging {
    const val PAGE_SIZE = 4

    fun pages(entries: List<ContactEntry>, pageSize: Int = PAGE_SIZE): List<List<ContactEntry>> {
        require(pageSize > 0) { "pageSize must be positive" }
        return entries.chunked(pageSize)
    }
}

/** Pure. Requirements 12.14, 12.31. */
object ContactLabel {
    const val MAX_LABEL_CHARS = 20

    /**
     * The display name reduced to supported characters and single spaces, cut to 20 characters,
     * trailing space trimmed. When that is empty, the phone digits without '+', cut to 20.
     */
    fun labelFor(displayName: String, phoneNumberDigits: String): String {
        val reduced = reduce(displayName)
        if (reduced.isNotEmpty()) return reduced
        return phoneNumberDigits.filter { it in '0'..'9' }.take(MAX_LABEL_CHARS)
    }

    /** Name reduction alone; idempotent. */
    fun reduce(displayName: String): String {
        val decomposed = Normalizer.normalize(displayName, Normalizer.Form.NFD)
        val sb = StringBuilder()
        for (ch in decomposed) {
            if (Character.getType(ch) == Character.NON_SPACING_MARK.toInt()) continue
            if (Character.getType(ch) == Character.ENCLOSING_MARK.toInt()) continue
            if (Character.getType(ch) == Character.COMBINING_SPACING_MARK.toInt()) continue
            sb.append(ch)
        }
        val upper = sb.toString().uppercase(Locale.ROOT)
        val kept = StringBuilder()
        for (ch in upper) {
            if (ch == ' ' || ch in KeyboardCharacterSet.CHARS) kept.append(ch)
        }
        val collapsed = kept.toString().replace(Regex(" +"), " ").trim()
        return collapsed.take(MAX_LABEL_CHARS).trimEnd()
    }
}
