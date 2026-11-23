package com.pulsenav.app.vision

/** Fingertip position in image pixels (y grows downward). Pure stand-in for android.graphics.PointF. */
data class FingerPoint(val x: Float, val y: Float)

/** Axis-aligned text box in image pixels. Pure stand-in for android.graphics.RectF. */
data class TextBox(val left: Float, val top: Float, val right: Float, val bottom: Float)

sealed interface AlignmentEvent {
    object Tick : AlignmentEvent
    object Snap : AlignmentEvent
    object TrackingLost : AlignmentEvent
}

/**
 * Turns per-frame (finger, nearest text box) observations into alignment haptic events.
 * The haptics layer plays the tick (20 ms, amplitude 60) and snap (50 ms, amplitude 160).
 *
 * - No Tick/Snap when disabled or when no text is within [NEAR_PX] of the fingertip (7.3, 7.6).
 * - Tick every >= tickIntervalMs while text is near and the finger is not locked (7.4).
 * - Snap once when the finger locks directly beneath text (7.5).
 * - TrackingLost once when the finger is missing for more than [TRACKING_LOST_MS] (7.7).
 */
class AlignmentStateMachine(
    private val tickIntervalMs: Long,
    private val enabled: () -> Boolean,
) {
    private var lastTickMs: Long? = null
    private var lastSeenMs: Long? = null
    private var locked = false
    private var lostEmitted = false

    fun onObservation(nowMs: Long, finger: FingerPoint?, textBox: TextBox?): List<AlignmentEvent> {
        if (finger == null) {
            locked = false
            val seen = lastSeenMs ?: return emptyList()
            if (!lostEmitted && nowMs - seen > TRACKING_LOST_MS) {
                lostEmitted = true
                lastTickMs = null
                return listOf(AlignmentEvent.TrackingLost)
            }
            return emptyList()
        }

        lastSeenMs = nowMs
        lostEmitted = false

        if (!enabled() || textBox == null || distance(finger, textBox) > NEAR_PX) {
            locked = false
            return emptyList()
        }

        if (isLocked(finger, textBox)) {
            val wasLocked = locked
            locked = true
            return if (wasLocked) emptyList() else listOf(AlignmentEvent.Snap)
        }

        locked = false
        val last = lastTickMs
        if (last == null || nowMs - last >= tickIntervalMs) {
            lastTickMs = nowMs
            return listOf(AlignmentEvent.Tick)
        }
        return emptyList()
    }

    private fun distance(f: FingerPoint, b: TextBox): Float {
        val dx = maxOf(b.left - f.x, 0f, f.x - b.right)
        val dy = maxOf(b.top - f.y, 0f, f.y - b.bottom)
        return Math.sqrt((dx * dx + dy * dy).toDouble()).toFloat()
    }

    /** Locked: finger horizontally within the box and at most [LOCK_BAND_PX] below its bottom edge (or inside it). */
    private fun isLocked(f: FingerPoint, b: TextBox): Boolean =
        f.x >= b.left && f.x <= b.right && f.y >= b.top && f.y <= b.bottom + LOCK_BAND_PX

    companion object {
        const val NEAR_PX = 40f
        const val LOCK_BAND_PX = 10f
        const val TRACKING_LOST_MS = 500L
    }
}
