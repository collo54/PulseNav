package com.pulsenav.app.haptics

/** Pure haptic pattern assembly (no Android imports). Mirrors lib/ui/morse_haptic_signatures.dart. */
object HapticPatterns {
    const val PREFIX_AMPLITUDE = 200
    const val TICK_MS = 20L
    const val TICK_AMPLITUDE = 60
    const val SNAP_MS = 50L
    const val SNAP_AMPLITUDE = 160

    /** messageReady cue; identical to MessageHapticSignatures.messageReady() in Dart (requirement 8.1). */
    val MESSAGE_READY_TIMINGS: LongArray = longArrayOf(60, 50, 60, 50, 350)
    val MESSAGE_READY_AMPLITUDES: IntArray = intArrayOf(255, 0, 255, 0, 160)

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

    /**
     * Timings for the legacy `createWaveform(timings, repeat)` form used when the vibrator has no
     * amplitude control. That form ignores amplitudes and alternates off/on starting with off, so a
     * waveform whose first entry is a pulse would play inverted. Entries with amplitude above 0 become
     * "on", entries of 0 ms are dropped, and neighbouring entries in the same state are merged. The
     * result always starts with an "off" entry (0 ms when the waveform starts with a pulse). Returns
     * null when the sizes differ or nothing would vibrate.
     */
    fun toLegacyPattern(timings: LongArray, amplitudes: IntArray): LongArray? {
        if (timings.size != amplitudes.size) return null
        val out = ArrayList<Long>()
        out.add(0L)
        var lastOn = false
        var anyOn = false
        for (i in timings.indices) {
            val t = timings[i]
            if (t <= 0L) continue
            val on = amplitudes[i] > 0
            if (on) anyOn = true
            if (on == lastOn) {
                out[out.size - 1] = out[out.size - 1] + t
            } else {
                out.add(t)
                lastOn = on
            }
        }
        return if (anyOn) out.toLongArray() else null
    }

    /** Converts amplitudes to on/off: any amplitude above 0 becomes 255. */
    fun toOnOff(amplitudes: IntArray): IntArray = IntArray(amplitudes.size) { if (amplitudes[it] > 0) 255 else 0 }
}
