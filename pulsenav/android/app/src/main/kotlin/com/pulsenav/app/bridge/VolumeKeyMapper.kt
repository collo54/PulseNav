package com.pulsenav.app.bridge

/**
 * Pure mapping for the volume keys. No Android imports, so a JVM test covers it.
 * What a press means is decided in Dart (`VolumeKeyAction.decide`), not here.
 */
object VolumeKeyMapper {
    // android.view.KeyEvent.KEYCODE_VOLUME_UP and KEYCODE_VOLUME_DOWN.
    const val KEYCODE_VOLUME_UP = 24
    const val KEYCODE_VOLUME_DOWN = 25

    /** `"up"`, `"down"` or null for any other key. */
    fun direction(keyCode: Int): String? = when (keyCode) {
        KEYCODE_VOLUME_UP -> "up"
        KEYCODE_VOLUME_DOWN -> "down"
        else -> null
    }

    /** True for the two keys the app consumes while volume keys are active. */
    fun isVolumeKey(keyCode: Int): Boolean = direction(keyCode) != null

    /** The other volume key, or null when [keyCode] is not a volume key. */
    fun otherKey(keyCode: Int): Int? = when (keyCode) {
        KEYCODE_VOLUME_UP -> KEYCODE_VOLUME_DOWN
        KEYCODE_VOLUME_DOWN -> KEYCODE_VOLUME_UP
        else -> null
    }

    /**
     * Consume or pass through. Both key-down and key-up of a volume key are
     * consumed while [active]; everything else goes to the system.
     */
    fun shouldConsume(active: Boolean, keyCode: Int): Boolean = active && isVolumeKey(keyCode)

    /** The channel event for one key-down: no `morseUnitMs`. Null for a non-volume key. */
    fun event(keyCode: Int, repeatCount: Int, otherKeyDown: Boolean): Map<String, Any?>? {
        val dir = direction(keyCode) ?: return null
        return mapOf(
            "type" to "volumeKey",
            "direction" to dir,
            "repeatCount" to repeatCount.coerceAtLeast(0),
            "otherKeyDown" to otherKeyDown,
        )
    }
}
