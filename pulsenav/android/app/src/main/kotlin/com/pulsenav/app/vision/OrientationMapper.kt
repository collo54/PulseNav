package com.pulsenav.app.vision

/**
 * Pure orientation helpers (no Android imports so they run in JVM unit tests).
 *
 * Surface rotation constants use the numeric values of `android.view.Surface`:
 * ROTATION_0 = 0, ROTATION_90 = 1, ROTATION_180 = 2, ROTATION_270 = 3.
 */
object OrientationMapper {
    const val ORIENTATION_UNKNOWN = -1 // OrientationEventListener.ORIENTATION_UNKNOWN
    const val ROTATION_0 = 0
    const val ROTATION_90 = 1
    const val ROTATION_180 = 2
    const val ROTATION_270 = 3

    /** Extra degrees beyond the 45 degree bucket edge before the rotation changes. */
    const val HYSTERESIS_DEGREES = 5

    /**
     * Maps the device angle (clockwise from natural upright, as reported by
     * `OrientationEventListener`) to a Surface rotation, following the CameraX documentation:
     * 315..44 -> ROTATION_0, 45..134 -> ROTATION_270, 135..224 -> ROTATION_180,
     * 225..314 -> ROTATION_90.
     *
     * Unknown or out-of-range angles keep [previous]. A new bucket is only taken once the angle is
     * at least 45 + [HYSTERESIS_DEGREES] degrees from the center of the previous bucket, so a phone
     * held near a bucket edge does not flip back and forth. An invalid [previous] uses the plain bucket.
     */
    fun surfaceRotation(degrees: Int, previous: Int): Int {
        if (degrees < 0 || degrees > 359) return previous
        val target = bucket(degrees)
        if (previous !in ROTATION_0..ROTATION_270) return target
        if (target == previous) return previous
        val distance = circularDistance(degrees, centerOf(previous))
        return if (distance >= 45 + HYSTERESIS_DEGREES) target else previous
    }

    /** Clockwise quarter turns (0..3) to apply to the preview for a transformation rotation in degrees. */
    fun quarterTurns(rotationDegrees: Int): Int {
        val normalized = ((rotationDegrees % 360) + 360) % 360
        return if (normalized % 90 == 0) normalized / 90 else 0
    }

    /** Transformation rotation normalized to 0, 90, 180 or 270 (other values give 0). */
    fun normalizedRotation(rotationDegrees: Int): Int = quarterTurns(rotationDegrees) * 90

    private fun bucket(degrees: Int): Int = when (degrees) {
        in 45..134 -> ROTATION_270
        in 135..224 -> ROTATION_180
        in 225..314 -> ROTATION_90
        else -> ROTATION_0
    }

    private fun centerOf(rotation: Int): Int = when (rotation) {
        ROTATION_270 -> 90
        ROTATION_180 -> 180
        ROTATION_90 -> 270
        else -> 0
    }

    private fun circularDistance(a: Int, b: Int): Int {
        val d = Math.abs(a - b) % 360
        return if (d > 180) 360 - d else d
    }
}
