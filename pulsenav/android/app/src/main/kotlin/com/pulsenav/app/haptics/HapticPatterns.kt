package com.pulsenav.app.haptics

/** Pure haptic pattern assembly (no Android imports). Mirrors lib/ui/morse_haptic_signatures.dart. */
object HapticPatterns {
    const val PREFIX_AMPLITUDE = 200
    const val TICK_MS = 20L
    const val TICK_AMPLITUDE = 60
    const val SNAP_MS = 50L
    const val SNAP_AMPLITUDE = 160

    /** Prefix as alternating vibrate/pause durations with a matching amplitude per entry. */
    fun prefix(category: String?): Waveform? = when (category) {
        "dosage" -> flat(longArrayOf(45, 70, 45))
        "hazard" -> flat(longArrayOf(50, 50, 50, 50, 50))
        "price" -> Waveform(longArrayOf(60, 60, 60), intArrayOf(120, 0, 220))
        "room" -> flat(longArrayOf(70))
        else -> null
    }

    private fun flat(t: LongArray): Waveform =
        Waveform(t, IntArray(t.size) { if (it % 2 == 0) PREFIX_AMPLITUDE else 0 })

    /**
     * Builds the waveform for createWaveform: leading 0 off entry, optional prefix, a pause of
     * [gapMs], then the Morse part. Returns null when there is nothing to vibrate.
     */
    fun assemble(prefix: Waveform?, morse: Waveform, gapMs: Long): Waveform? {
        val timings = ArrayList<Long>()
        val amps = ArrayList<Int>()
        timings.add(0L)
        amps.add(0)
        val morseHasContent = morse.timings.size > 1
        if (prefix != null && prefix.timings.isNotEmpty()) {
            for (i in prefix.timings.indices) {
                timings.add(prefix.timings[i])
                amps.add(prefix.amplitudes[i])
            }
            if (morseHasContent && gapMs > 0) {
                val last = timings.size - 1
                if (amps[last] == 0) {
                    timings[last] = timings[last] + gapMs
                } else {
                    timings.add(gapMs)
                    amps.add(0)
                }
            }
        }
        for (i in 1 until morse.timings.size) {
            timings.add(morse.timings[i])
            amps.add(morse.amplitudes[i])
        }
        if (timings.size <= 1) return null
        return Waveform(timings.toLongArray(), amps.toIntArray())
    }

    /** Converts amplitudes to on/off: any amplitude above 0 becomes 255. */
    fun toOnOff(amplitudes: IntArray): IntArray = IntArray(amplitudes.size) { if (amplitudes[it] > 0) 255 else 0 }
}
