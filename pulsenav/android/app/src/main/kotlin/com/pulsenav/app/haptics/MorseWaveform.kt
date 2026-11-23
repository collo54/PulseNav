package com.pulsenav.app.haptics

import kotlin.math.roundToInt

/** Morse timing parameters. Mirrors the Dart MorseTiming. Durations are multiples of [unitMs]. */
data class MorseParams(
    val unitMs: Int,
    val intraGap: Double,
    val interLetterGap: Double,
    val wordGap: Double,
    val dotAmp: Int,
    val dashAmp: Int,
    val thudEnabled: Boolean,
)

/** Flat arrays for VibrationEffect.createWaveform. timings[0] is the initial off interval (0). */
data class Waveform(val timings: LongArray, val amplitudes: IntArray) {
    override fun equals(other: Any?): Boolean =
        other is Waveform &&
            timings.contentEquals(other.timings) &&
            amplitudes.contentEquals(other.amplitudes)

    override fun hashCode(): Int = 31 * timings.contentHashCode() + amplitudes.contentHashCode()
}

/** Pure Morse waveform builder. Must stay identical to the Dart MorseCodec.toWaveform. */
object MorseWaveform {
    const val THUD_MS = 30
    const val THUD_AMPLITUDE = 70

    private val TABLE: Map<Char, String> = mapOf(
        'A' to ".-", 'B' to "-...", 'C' to "-.-.", 'D' to "-..", 'E' to ".",
        'F' to "..-.", 'G' to "--.", 'H' to "....", 'I' to "..", 'J' to ".---",
        'K' to "-.-", 'L' to ".-..", 'M' to "--", 'N' to "-.", 'O' to "---",
        'P' to ".--.", 'Q' to "--.-", 'R' to ".-.", 'S' to "...", 'T' to "-",
        'U' to "..-", 'V' to "...-", 'W' to ".--", 'X' to "-..-", 'Y' to "-.--",
        'Z' to "--..",
        '0' to "-----", '1' to ".----", '2' to "..---", '3' to "...--", '4' to "....-",
        '5' to ".....", '6' to "-....", '7' to "--...", '8' to "---..", '9' to "----.",
        '.' to ".-.-.-", ',' to "--..--", '?' to "..--..", '/' to "-..-.", '-' to "-....-",
    )

    /**
     * Uppercases [text], turns every unsupported character into a word boundary and returns the
     * non-empty words. "ab#cd" -> ["AB", "CD"].
     */
    fun normalizeToWords(text: String): List<String> {
        val words = ArrayList<String>()
        val current = StringBuilder()
        for (ch in text.uppercase(java.util.Locale.ROOT)) {
            if (TABLE.containsKey(ch)) {
                current.append(ch)
            } else if (current.isNotEmpty()) {
                words.add(current.toString())
                current.setLength(0)
            }
        }
        if (current.isNotEmpty()) words.add(current.toString())
        return words
    }

    fun build(text: String, p: MorseParams): Waveform {
        val timings = ArrayList<Long>()
        val amplitudes = ArrayList<Int>()
        timings.add(0L)
        amplitudes.add(0)

        fun on(ms: Int, amp: Int) {
            timings.add(ms.toLong())
            amplitudes.add(amp)
        }

        fun off(ms: Int) {
            if (ms <= 0) return // parity with Dart buildSegments
            val last = timings.size - 1
            if (last >= 1 && amplitudes[last] == 0) {
                timings[last] = timings[last] + ms
            } else if (last == 0) {
                // Leading off interval: fold into the initial 0 entry.
                timings[0] = timings[0] + ms
            } else {
                timings.add(ms.toLong())
                amplitudes.add(0)
            }
        }

        fun scaled(multiplier: Double): Int = (multiplier * p.unitMs).roundToInt()

        val words = normalizeToWords(text)
        for ((wi, word) in words.withIndex()) {
            if (wi > 0) {
                if (p.thudEnabled) on(THUD_MS, THUD_AMPLITUDE)
                off(scaled(p.wordGap))
            }
            for ((li, letter) in word.withIndex()) {
                if (li > 0) off(scaled(p.interLetterGap))
                val code = TABLE.getValue(letter)
                for ((si, symbol) in code.withIndex()) {
                    if (si > 0) off(scaled(p.intraGap))
                    if (symbol == '.') on(p.unitMs, p.dotAmp) else on(3 * p.unitMs, p.dashAmp)
                }
            }
        }
        return Waveform(timings.toLongArray(), amplitudes.toIntArray())
    }
}
