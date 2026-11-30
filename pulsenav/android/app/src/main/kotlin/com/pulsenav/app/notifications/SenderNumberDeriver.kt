package com.pulsenav.app.notifications

/** Derives a dialable sender number from a notification. Pure; no Android types. */
object SenderNumberDeriver {
    private const val MIN_DIGITS = 5
    private const val MAX_DIGITS = 20
    private val TITLE_CHARS = Regex("^[+0-9 \\-()]+$")

    /**
     * Requirement 11.2. A `tel:` URI is tried first, else a title made only of '+', digits, spaces,
     * dashes and parentheses with 5 to 20 digits. Normalizes to an optional leading '+' followed by
     * digits only. Returns null otherwise.
     */
    fun derive(senderUri: String?, notificationTitle: String?): String? {
        fromTelUri(senderUri)?.let { return it }
        return fromTitle(notificationTitle)
    }

    private fun fromTelUri(uri: String?): String? {
        val trimmed = uri?.trim() ?: return null
        if (!trimmed.startsWith("tel:", ignoreCase = true)) return null
        var body = trimmed.substring(4)
        // Drop URI parameters such as ";phone-context=..." and any fragment or query.
        body = body.substringBefore(';').substringBefore('?').substringBefore('#')
        body = body.replace("%2B", "+", ignoreCase = true)
        if (body.isEmpty() || !TITLE_CHARS.matches(body)) return null
        return normalize(body)
    }

    private fun fromTitle(title: String?): String? {
        val trimmed = title?.trim() ?: return null
        if (trimmed.isEmpty() || !TITLE_CHARS.matches(trimmed)) return null
        return normalize(trimmed)
    }

    private fun normalize(raw: String): String? {
        // '+' is only meaningful as the first character.
        val plusCount = raw.count { it == '+' }
        if (plusCount > 1 || (plusCount == 1 && !raw.startsWith("+"))) return null
        val digits = raw.filter { it in '0'..'9' }
        if (digits.length !in MIN_DIGITS..MAX_DIGITS) return null
        return if (plusCount == 1) "+$digits" else digits
    }
}
