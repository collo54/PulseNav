package com.pulsenav.app.ai

enum class OnDeviceError { Busy, QuotaExceeded, Other }

/**
 * Classifies on-device failures. `ErrorCode.BUSY` and `PER_APP_BATTERY_USE_QUOTA_EXCEEDED` are not in
 * the Firebase AI SDK; on-device failures arrive as `FirebaseAIOnDevice*Exception` wrapping an ML Kit
 * `com.google.mlkit.genai.common.GenAiException`. That class has `getErrorCode()` with
 * `BUSY = 9` and `PER_APP_BATTERY_USE_QUOTA_EXCEEDED = 27` (genai-common 1.0.0-beta5, checked with javap).
 *
 * Pure function over the cause chain, with no Android or ML Kit imports. Adjust the constants here if
 * a later SDK version changes them.
 */
object OnDeviceErrorClassifier {
    const val GEN_AI_EXCEPTION_CLASS = "com.google.mlkit.genai.common.GenAiException"
    const val CODE_BUSY = 9
    const val CODE_QUOTA_EXCEEDED = 27

    private const val MAX_CAUSE_DEPTH = 10

    fun classify(t: Throwable): OnDeviceError {
        var quota = false
        var busy = false
        var current: Throwable? = t
        var depth = 0
        while (current != null && depth < MAX_CAUSE_DEPTH) {
            when (errorCodeOf(current)) {
                CODE_QUOTA_EXCEEDED -> quota = true
                CODE_BUSY -> busy = true
            }
            val text = (current.message ?: "")
            if (text.contains("PER_APP_BATTERY_USE_QUOTA_EXCEEDED", ignoreCase = true)) quota = true
            if (Regex("\\bBUSY\\b").containsMatchIn(text) || text.contains("ErrorCode.BUSY")) busy = true
            current = current.cause?.takeIf { it !== current }
            depth++
        }
        return when {
            quota -> OnDeviceError.QuotaExceeded
            busy -> OnDeviceError.Busy
            else -> OnDeviceError.Other
        }
    }

    /** Reads `getErrorCode()` by reflection from an ML Kit GenAI exception, or null for any other class. */
    private fun errorCodeOf(t: Throwable): Int? {
        var cls: Class<*>? = t.javaClass
        while (cls != null) {
            if (cls.name == GEN_AI_EXCEPTION_CLASS) {
                return try {
                    cls.getMethod("getErrorCode").invoke(t) as? Int
                } catch (_: Throwable) {
                    null
                }
            }
            cls = cls.superclass
        }
        return null
    }
}
