package com.pulsenav.app.ai

import java.util.Locale

/** A validated and normalized model response. */
data class ParsedResponse(
    val distilledText: String,
    val category: String,
    val confidence: Double,
)

/**
 * Parses model JSON into a [ParsedResponse] (requirements 6.15, 6.16). Pure Kotlin with its own
 * small JSON reader so JVM unit tests need no Android stubs. Returns null on any violation and
 * never throws.
 */
object ResponseParser {
    private const val MAX_DEPTH = 32

    fun parse(json: String?, maxWords: Int): ParsedResponse? {
        return try {
            if (json == null) return null
            val root = Reader(json).readDocument() as? Map<*, *> ?: return null
            val text = root[ExtractionSchema.FIELD_DISTILLED_TEXT] as? String ?: return null
            val rawConfidence = root[ExtractionSchema.FIELD_CONFIDENCE] as? Double ?: return null
            if (rawConfidence.isNaN()) return null

            val limit = maxWords.coerceIn(1, 3)
            val words = text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
                .take(limit)
                .map { it.uppercase(Locale.ROOT) }
            if (words.isEmpty()) return null

            val category = (root[ExtractionSchema.FIELD_CATEGORY] as? String)
                ?.trim()?.lowercase(Locale.ROOT)
                ?.takeIf { it in ExtractionSchema.CATEGORIES }
                ?: ExtractionSchema.CATEGORY_GENERAL

            ParsedResponse(
                distilledText = words.joinToString(" "),
                category = category,
                confidence = rawConfidence.coerceIn(ExtractionSchema.MIN_CONFIDENCE, ExtractionSchema.MAX_CONFIDENCE),
            )
        } catch (_: Throwable) {
            null
        }
    }

    private class ParseError : RuntimeException()

    /** Minimal strict JSON reader. Objects become Map, strings String, numbers Double. */
    private class Reader(private val s: String) {
        private var i = 0

        fun readDocument(): Any? {
            skipWs()
            val v = readValue(0)
            skipWs()
            if (i != s.length) fail()
            return v
        }

        private fun fail(): Nothing = throw ParseError()

        private fun skipWs() {
            while (i < s.length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r')) i++
        }

        private fun readValue(depth: Int): Any? {
            if (depth > MAX_DEPTH || i >= s.length) fail()
            return when (s[i]) {
                '{' -> readObject(depth)
                '[' -> readArray(depth)
                '"' -> readString()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", null)
                else -> readNumber()
            }
        }

        private fun literal(word: String, value: Any?): Any? {
            if (!s.startsWith(word, i)) fail()
            i += word.length
            return value
        }

        private fun readObject(depth: Int): Map<String, Any?> {
            i++ // {
            val map = LinkedHashMap<String, Any?>()
            skipWs()
            if (i < s.length && s[i] == '}') { i++; return map }
            while (true) {
                skipWs()
                if (i >= s.length || s[i] != '"') fail()
                val key = readString()
                skipWs()
                if (i >= s.length || s[i] != ':') fail()
                i++
                skipWs()
                map[key] = readValue(depth + 1)
                skipWs()
                if (i >= s.length) fail()
                when (s[i++]) {
                    ',' -> continue
                    '}' -> return map
                    else -> fail()
                }
            }
        }

        private fun readArray(depth: Int): List<Any?> {
            i++ // [
            val list = ArrayList<Any?>()
            skipWs()
            if (i < s.length && s[i] == ']') { i++; return list }
            while (true) {
                skipWs()
                list.add(readValue(depth + 1))
                skipWs()
                if (i >= s.length) fail()
                when (s[i++]) {
                    ',' -> continue
                    ']' -> return list
                    else -> fail()
                }
            }
        }

        private fun readString(): String {
            i++ // opening quote
            val sb = StringBuilder()
            while (true) {
                if (i >= s.length) fail()
                val c = s[i++]
                when {
                    c == '"' -> return sb.toString()
                    c == '\\' -> {
                        if (i >= s.length) fail()
                        when (s[i++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (i + 4 > s.length) fail()
                                val code = s.substring(i, i + 4).toIntOrNull(16) ?: fail()
                                sb.append(code.toChar())
                                i += 4
                            }
                            else -> fail()
                        }
                    }
                    c < ' ' -> fail()
                    else -> sb.append(c)
                }
            }
        }

        private fun readNumber(): Double {
            val start = i
            if (i < s.length && s[i] == '-') i++
            val digitsStart = i
            while (i < s.length && s[i].isAsciiDigit()) i++
            if (i == digitsStart) fail()
            if (i < s.length && s[i] == '.') {
                i++
                val fracStart = i
                while (i < s.length && s[i].isAsciiDigit()) i++
                if (i == fracStart) fail()
            }
            if (i < s.length && (s[i] == 'e' || s[i] == 'E')) {
                i++
                if (i < s.length && (s[i] == '+' || s[i] == '-')) i++
                val expStart = i
                while (i < s.length && s[i].isAsciiDigit()) i++
                if (i == expStart) fail()
            }
            return s.substring(start, i).toDoubleOrNull() ?: fail()
        }

        private fun Char.isAsciiDigit(): Boolean = this in '0'..'9'
    }
}
