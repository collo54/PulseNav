package com.pulsenav.app.bridge

/** Pure volume-key unit stepping for the Morse unit (milliseconds). */
object MorseUnit {
    const val MIN_MS = 60
    const val MAX_MS = 250

    /**
     * Returns `current + delta` when that stays within [MIN_MS]..[MAX_MS], otherwise `current`.
     * A `current` outside the range is clamped into it first, so the result is always in range.
     */
    fun step(current: Int, delta: Int): Int {
        val base = current.coerceIn(MIN_MS, MAX_MS)
        val next = base.toLong() + delta.toLong()
        return if (next in MIN_MS.toLong()..MAX_MS.toLong()) next.toInt() else base
    }
}
