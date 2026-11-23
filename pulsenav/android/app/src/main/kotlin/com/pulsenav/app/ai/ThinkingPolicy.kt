package com.pulsenav.app.ai

/** SDK-free thinking setting: a token budget (0 disables thinking) or a named level. */
sealed interface ThinkingSetting {
    data class Budget(val tokens: Int) : ThinkingSetting
    data class Level(val name: ThinkingLevelName) : ThinkingSetting
}

/** The levels the app uses. Mapped to the SDK `ThinkingLevel` in the gateway. */
enum class ThinkingLevelName { MINIMAL }

/**
 * SDK-free generation configuration: the thinking setting (null sends no thinking config) and the output token cap.
 */
data class ThinkingSpec(val thinking: ThinkingSetting?, val maxOutputTokens: Int) {
    /** The same output cap with no thinking config (the retry variant). */
    fun withoutThinking(): ThinkingSpec = copy(thinking = null)
}

/** Whether a model is built with the policy's thinking config or with none (the invalid-argument retry). */
enum class ThinkingVariant(val wire: String) {
    Configured("configured"),
    None("none"),
}

/**
 * Chooses the thinking config and output cap per purpose and model name (requirements 6.44, 6.56 to 6.58).
 * Thinking tokens count against the cap.
 *
 * SDK check (task 9.16, javap on firebase-ai 18.2.0): `ThinkingConfig.Builder` has `setThinkingLevel(ThinkingLevel)`
 * and `ThinkingLevel.MINIMAL`, so the `flash-lite` case uses level MINIMAL (not "no thinking config").
 */
object ThinkingPolicy {
    const val SMART_GLANCE_BUDGET = 0
    const val DEEP_VERIFY_BUDGET = 1024
    const val SMART_GLANCE_MAX_OUTPUT_TOKENS = 256
    const val DEEP_VERIFY_MAX_OUTPUT_TOKENS = 1280
    const val FLASH_LITE_MARKER = "flash-lite"

    fun forRequest(purpose: RequestPurpose, modelName: String): ThinkingSpec = when {
        purpose == RequestPurpose.DeepVerify ->
            ThinkingSpec(ThinkingSetting.Budget(DEEP_VERIFY_BUDGET), DEEP_VERIFY_MAX_OUTPUT_TOKENS)
        modelName.contains(FLASH_LITE_MARKER) ->
            ThinkingSpec(ThinkingSetting.Level(ThinkingLevelName.MINIMAL), SMART_GLANCE_MAX_OUTPUT_TOKENS)
        else ->
            ThinkingSpec(ThinkingSetting.Budget(SMART_GLANCE_BUDGET), SMART_GLANCE_MAX_OUTPUT_TOKENS)
    }

    /** Short text for the gateway log line, for example `budget=0`, `level=MINIMAL` or `none`. */
    fun describe(thinking: ThinkingSetting?): String = when (thinking) {
        is ThinkingSetting.Budget -> "budget=${thinking.tokens}"
        is ThinkingSetting.Level -> "level=${thinking.name.name}"
        null -> "none"
    }

    private const val MAX_CAUSE_DEPTH = 10

    /**
     * True for the server's HTTP 400 INVALID_ARGUMENT error (`ServerException`) and for the on-device message
     * "Request contains an invalid argument." (requirement 6.59). Checks the cause chain by message text.
     */
    fun isInvalidArgument(t: Throwable): Boolean {
        var current: Throwable? = t
        var depth = 0
        while (current != null && depth < MAX_CAUSE_DEPTH) {
            val text = current.message.orEmpty()
            if (text.contains("invalid argument", ignoreCase = true) || text.contains("INVALID_ARGUMENT")) return true
            current = current.cause?.takeIf { it !== current }
            depth++
        }
        return false
    }
}
