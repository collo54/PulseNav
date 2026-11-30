package com.pulsenav.app.bridge

import com.pulsenav.app.ai.KeyboardCharacterSet
import com.pulsenav.app.ai.KeyboardPrompt

/**
 * Pure validation of MethodChannel arguments. Returns Ok with normalized args (ints as Int,
 * doubles as Double, lists as List<Int>) or Invalid with a reason. No side effects.
 */
object ArgValidator {
    sealed interface Result {
        data class Ok(val args: Map<String, Any?>) : Result
        data class Invalid(val reason: String) : Result
    }

    private val INFERENCE_MODES = setOf("PREFER_ON_DEVICE", "ONLY_ON_DEVICE", "PREFER_IN_CLOUD", "ONLY_IN_CLOUD")
    /** Matches Dart's kMaxGestureExclusionRects. */
    const val MAX_GESTURE_EXCLUSION_RECTS = 8
    private val READING_MODES = setOf("spell", "glance")

    private fun invalid(reason: String): Result = Result.Invalid(reason)

    private fun asInt(v: Any?): Int? = when (v) {
        is Int -> v
        is Long -> if (v in Int.MIN_VALUE.toLong()..Int.MAX_VALUE.toLong()) v.toInt() else null
        is Short -> v.toInt()
        is Byte -> v.toInt()
        else -> null
    }

    private fun asLong(v: Any?): Long? = when (v) {
        is Int -> v.toLong()
        is Long -> v
        is Short -> v.toLong()
        is Byte -> v.toLong()
        else -> null
    }

    private fun asFiniteDouble(v: Any?): Double? = when (v) {
        is Double -> if (v.isFinite()) v else null
        is Float -> if (v.isFinite()) v.toDouble() else null
        is Int -> v.toDouble()
        is Long -> v.toDouble()
        else -> null
    }

    fun pulseMorse(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val text = raw["text"] as? String ?: return invalid("text must be a String")
        val unitMs = asInt(raw["unitMs"]) ?: return invalid("unitMs must be an int")
        val charGap = asFiniteDouble(raw["charGapMultiplier"])
            ?: return invalid("charGapMultiplier must be a finite number")
        val wordGap = asFiniteDouble(raw["wordGapMultiplier"])
            ?: return invalid("wordGapMultiplier must be a finite number")
        val dotAmp = asInt(raw["dotAmplitude"]) ?: return invalid("dotAmplitude must be an int")
        val dashAmp = asInt(raw["dashAmplitude"]) ?: return invalid("dashAmplitude must be an int")
        val prefixRaw = raw["categoryPrefix"]
        if (prefixRaw != null && prefixRaw !is String) return invalid("categoryPrefix must be a String or null")
        return Result.Ok(
            mapOf(
                "text" to text,
                "unitMs" to unitMs,
                "charGapMultiplier" to charGap,
                "wordGapMultiplier" to wordGap,
                "dotAmplitude" to dotAmp,
                "dashAmplitude" to dashAmp,
                "categoryPrefix" to (prefixRaw as String?),
            )
        )
    }

    fun pulseRawWaveform(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val timingsRaw = raw["timings"] as? List<*> ?: return invalid("timings must be a List")
        val ampsRaw = raw["amplitudes"] as? List<*> ?: return invalid("amplitudes must be a List")
        if (timingsRaw.size != ampsRaw.size) return invalid("timings and amplitudes must have equal length")
        val timings = ArrayList<Long>(timingsRaw.size)
        for (t in timingsRaw) {
            val v = asLong(t) ?: return invalid("timings must contain only ints")
            if (v < 0) return invalid("timings must be non-negative")
            timings.add(v)
        }
        val amps = ArrayList<Int>(ampsRaw.size)
        for (a in ampsRaw) {
            val v = asInt(a) ?: return invalid("amplitudes must contain only ints")
            if (v !in 0..255) return invalid("amplitudes must be within 0..255")
            amps.add(v)
        }
        return Result.Ok(mapOf("timings" to timings.toList(), "amplitudes" to amps.toList()))
    }

    fun setReadingMode(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val mode = raw["mode"] as? String ?: return invalid("mode must be a String")
        if (mode !in READING_MODES) return invalid("mode must be spell or glance")
        return Result.Ok(mapOf("mode" to mode))
    }

    fun runSmartGlance(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val useCloud = raw["useCloudFallback"] as? Boolean ?: return invalid("useCloudFallback must be a bool")
        val maxWords = asInt(raw["maxWords"]) ?: return invalid("maxWords must be an int")

        val deepRaw = raw["deepVerify"]
        if (deepRaw != null && deepRaw !is Boolean) return invalid("deepVerify must be a bool")
        val cloudModel = raw["cloudModel"]
        if (cloudModel != null && cloudModel !is String) return invalid("cloudModel must be a String")

        val mode = raw["inferenceMode"]
        if (mode != null && (mode !is String || mode !in INFERENCE_MODES)) {
            return invalid("inferenceMode must be one of $INFERENCE_MODES")
        }
        val override = raw["inferenceModeOverride"]
        if (override != null && (override !is String || override !in INFERENCE_MODES)) {
            return invalid("inferenceModeOverride must be one of $INFERENCE_MODES")
        }
        return Result.Ok(
            mapOf(
                "useCloudFallback" to useCloud,
                "maxWords" to maxWords,
                "deepVerify" to ((deepRaw as Boolean?) ?: false),
                "cloudModel" to (cloudModel as String?),
                "inferenceMode" to (mode as String?),
                "inferenceModeOverride" to (override as String?),
            )
        )
    }

    fun setVolumeKeysActive(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val active = raw["active"] as? Boolean ?: return invalid("active must be a bool")
        return Result.Ok(mapOf("active" to active))
    }

    fun formatMessage(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val text = raw["text"] as? String ?: return invalid("text must be a String")
        if (text.isEmpty() || text.length > KeyboardPrompt.MAX_INPUT_CHARS) {
            return invalid("text must be 1 to ${KeyboardPrompt.MAX_INPUT_CHARS} characters")
        }
        if (!text.all { it in KeyboardCharacterSet.CHARS }) return invalid("text has unsupported characters")
        val cloudModel = raw["cloudModel"] as? String ?: return invalid("cloudModel must be a String")
        val mode = raw["inferenceMode"] as? String ?: return invalid("inferenceMode must be a String")
        if (mode !in INFERENCE_MODES) return invalid("inferenceMode must be one of $INFERENCE_MODES")
        return Result.Ok(mapOf("text" to text, "cloudModel" to cloudModel, "inferenceMode" to mode))
    }

    /** Returns Ok with `rects` as List<IntArray> of [left, top, right, bottom]. */
    fun setGestureExclusionRects(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val list = raw["rects"] as? List<*> ?: return invalid("rects must be a List")
        if (list.size > MAX_GESTURE_EXCLUSION_RECTS) {
            return invalid("rects must hold at most $MAX_GESTURE_EXCLUSION_RECTS entries")
        }
        val rects = ArrayList<IntArray>(list.size)
        for (item in list) {
            val m = item as? Map<*, *> ?: return invalid("each rect must be a Map")
            val left = asInt(m["left"]) ?: return invalid("left must be an int")
            val top = asInt(m["top"]) ?: return invalid("top must be an int")
            val right = asInt(m["right"]) ?: return invalid("right must be an int")
            val bottom = asInt(m["bottom"]) ?: return invalid("bottom must be an int")
            if (left < 0 || top < 0) return invalid("rect coordinates must be non-negative")
            if (right <= left || bottom <= top) return invalid("rect must have right > left and bottom > top")
            rects.add(intArrayOf(left, top, right, bottom))
        }
        return Result.Ok(mapOf("rects" to rects.toList()))
    }

    // ---- Incoming message reader commands (requirement 14) ----

    const val MAX_ID_CHARS = 64
    const val MAX_REPLY_TEXT_CHARS = 120
    const val MAX_ALLOWED_APP_ENTRIES = 30
    const val MAX_PACKAGE_NAME_CHARS = 255
    const val MIN_CONTACT_PAGE = 1

    private val RECIPIENT_KINDS = setOf(
        BridgeContract.RECIPIENT_KIND_MESSAGE_ID,
        BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN,
        BridgeContract.RECIPIENT_KIND_CONTACT_ENTRY,
    )

    /** Letters, digits, dots and underscores with at least one dot (requirement 4 criterion 3). */
    private val PACKAGE_NAME_REGEX = Regex("^[A-Za-z0-9_.]{1,$MAX_PACKAGE_NAME_CHARS}$")

    /** Returns the string when it is 1..[MAX_ID_CHARS] characters, else null. */
    private fun idString(v: Any?): String? =
        (v as? String)?.takeIf { it.length in 1..MAX_ID_CHARS }

    private fun replyText(v: Any?): String? {
        val s = v as? String ?: return null
        if (s.isEmpty() || s.length > MAX_REPLY_TEXT_CHARS) return null
        return if (s.all { it in KeyboardCharacterSet.CHARS }) s else null
    }

    private fun confirmationId(v: Any?): Int? = asInt(v)?.takeIf { it >= 0 }

    fun getMessageText(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val id = idString(raw["id"]) ?: return invalid("id must be a String of 1 to $MAX_ID_CHARS characters")
        return Result.Ok(mapOf("id" to id))
    }

    fun markRead(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val id = idString(raw["id"]) ?: return invalid("id must be a String of 1 to $MAX_ID_CHARS characters")
        return Result.Ok(mapOf("id" to id))
    }

    fun summarizeMessage(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val id = idString(raw["id"]) ?: return invalid("id must be a String of 1 to $MAX_ID_CHARS characters")
        val cloudModel = (raw["cloudModel"] as? String)?.takeIf { it.length in 1..64 }
            ?: return invalid("cloudModel must be a String of 1 to 64 characters")
        val mode = raw["inferenceMode"] as? String ?: return invalid("inferenceMode must be a String")
        if (mode !in INFERENCE_MODES) return invalid("inferenceMode must be one of $INFERENCE_MODES")
        return Result.Ok(mapOf("id" to id, "cloudModel" to cloudModel, "inferenceMode" to mode))
    }

    fun sendReply(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val id = idString(raw["id"]) ?: return invalid("id must be a String of 1 to $MAX_ID_CHARS characters")
        val text = replyText(raw["text"])
            ?: return invalid("text must be 1 to $MAX_REPLY_TEXT_CHARS supported characters")
        val confirmation = confirmationId(raw["confirmationId"])
            ?: return invalid("confirmationId must be an int from 0 to ${Int.MAX_VALUE}")
        return Result.Ok(mapOf("id" to id, "text" to text, "confirmationId" to confirmation))
    }

    fun launchSmsCompose(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val recipient = raw["recipient"] as? Map<*, *> ?: return invalid("recipient must be a Map")
        val kind = recipient["kind"] as? String ?: return invalid("recipient.kind must be a String")
        if (kind !in RECIPIENT_KINDS) return invalid("recipient.kind must be one of $RECIPIENT_KINDS")
        val value = idString(recipient["value"])
            ?: return invalid("recipient.value must be a String of 1 to $MAX_ID_CHARS characters")
        val text = replyText(raw["text"])
            ?: return invalid("text must be 1 to $MAX_REPLY_TEXT_CHARS supported characters")
        val confirmation = confirmationId(raw["confirmationId"])
            ?: return invalid("confirmationId must be an int from 0 to ${Int.MAX_VALUE}")
        return Result.Ok(
            mapOf(
                "recipient" to mapOf("kind" to kind, "value" to value),
                "text" to text,
                "confirmationId" to confirmation,
            )
        )
    }

    fun shareText(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val text = replyText(raw["text"])
            ?: return invalid("text must be 1 to $MAX_REPLY_TEXT_CHARS supported characters")
        val confirmation = confirmationId(raw["confirmationId"])
            ?: return invalid("confirmationId must be an int from 0 to ${Int.MAX_VALUE}")
        return Result.Ok(mapOf("text" to text, "confirmationId" to confirmation))
    }

    fun listContactPage(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val page = asInt(raw["page"]) ?: return invalid("page must be an int")
        if (page < MIN_CONTACT_PAGE) return invalid("page must be $MIN_CONTACT_PAGE or greater")
        return Result.Ok(mapOf("page" to page))
    }

    /** Returns Ok with `entries` as List<Map<String, Any>> of `package` (String) and `enabled` (Boolean). */
    fun setAllowedApps(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val list = raw["entries"] as? List<*> ?: return invalid("entries must be a List")
        if (list.size > MAX_ALLOWED_APP_ENTRIES) {
            return invalid("entries must hold at most $MAX_ALLOWED_APP_ENTRIES items")
        }
        val entries = ArrayList<Map<String, Any>>(list.size)
        for (item in list) {
            val m = item as? Map<*, *> ?: return invalid("each entry must be a Map")
            val pkg = m["package"] as? String ?: return invalid("package must be a String")
            if (!PACKAGE_NAME_REGEX.matches(pkg) || '.' !in pkg) return invalid("package is not a valid package name")
            val enabled = m["enabled"] as? Boolean ?: return invalid("enabled must be a bool")
            entries.add(mapOf("package" to pkg, "enabled" to enabled))
        }
        return Result.Ok(mapOf("entries" to entries.toList()))
    }

    fun setKeepScreenOn(raw: Map<*, *>?): Result {
        if (raw == null) return invalid("arguments missing")
        val on = raw["on"] as? Boolean ?: return invalid("on must be a bool")
        return Result.Ok(mapOf("on" to on))
    }
}