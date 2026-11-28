package com.pulsenav.app.haptics

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.pulsenav.app.bridge.HapticsDelegate

/** Thin Android wrapper around [HapticPatterns] and [MorseWaveform]. Never throws. */
class TactileReaderHaptics(context: Context) : HapticsDelegate {
    private val vibrator: Vibrator? = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    } catch (_: Throwable) {
        null
    }

    private fun usable(): Vibrator? = try {
        vibrator?.takeIf { it.hasVibrator() }
    } catch (_: Throwable) {
        null
    }

    override fun playMorse(args: Map<String, Any?>) {
        try {
            val v = usable() ?: return
            val text = args["text"] as? String ?: return
            val unitMs = (args["unitMs"] as? Number)?.toInt() ?: return
            val charGap = (args["charGapMultiplier"] as? Number)?.toDouble() ?: return
            val wordGap = (args["wordGapMultiplier"] as? Number)?.toDouble() ?: return
            val dotAmp = (args["dotAmplitude"] as? Number)?.toInt() ?: return
            val dashAmp = (args["dashAmplitude"] as? Number)?.toInt() ?: return
            val params = MorseParams(
                unitMs = unitMs,
                intraGap = 1.0,
                interLetterGap = charGap,
                wordGap = wordGap,
                dotAmp = dotAmp.coerceIn(1, 255),
                dashAmp = dashAmp.coerceIn(1, 255),
                thudEnabled = true,
            )
            val morse = MorseWaveform.build(text, params)
            val prefix = HapticPatterns.prefix(args["categoryPrefix"] as? String)
            val gapMs = Math.round(wordGap * unitMs).toLong()
            val wf = HapticPatterns.assemble(prefix, morse, gapMs) ?: return
            vibrate(v, wf.timings, wf.amplitudes)
        } catch (_: Throwable) {
        }
    }

    override fun playRaw(timings: List<Long>, amplitudes: List<Int>) {
        try {
            val v = usable() ?: return
            if (timings.isEmpty() || timings.size != amplitudes.size) return
            vibrate(v, timings.toLongArray(), amplitudes.toIntArray())
        } catch (_: Throwable) {
        }
    }

    override fun alignmentTick(locked: Boolean) {
        try {
            val v = usable() ?: return
            if (locked) {
                oneShot(v, HapticPatterns.SNAP_MS, HapticPatterns.SNAP_AMPLITUDE)
            } else {
                oneShot(v, HapticPatterns.TICK_MS, HapticPatterns.TICK_AMPLITUDE)
            }
        } catch (_: Throwable) {
        }
    }

    override fun cancel() {
        try {
            vibrator?.cancel()
        } catch (_: Throwable) {
        }
    }

    private fun hasAmplitude(v: Vibrator): Boolean =
        try {
            v.hasAmplitudeControl()
        } catch (_: Throwable) {
            false
        }

    private fun oneShot(v: Vibrator, ms: Long, amplitude: Int) {
        val amp = if (hasAmplitude(v)) amplitude else VibrationEffect.DEFAULT_AMPLITUDE
        v.vibrate(VibrationEffect.createOneShot(ms, amp))
    }

    private fun vibrate(v: Vibrator, timings: LongArray, amplitudes: IntArray) {
        if (timings.isEmpty() || timings.size != amplitudes.size) return
        val effect = if (hasAmplitude(v)) {
            VibrationEffect.createWaveform(timings, amplitudes, -1)
        } else {
            // No amplitude control: the legacy form reads timings as off/on starting with off.
            val pattern = HapticPatterns.toLegacyPattern(timings, amplitudes) ?: return
            VibrationEffect.createWaveform(pattern, -1)
        }
        v.cancel()
        v.vibrate(effect)
    }
}
