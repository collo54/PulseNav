package com.pulsenav.app.ai

/** Builds the `PulseNavHybrid` logcat line. Carries no prompt text, OCR text or tokens. */
object RouteLogFormatter {
    const val TAG = "PulseNavHybrid"
    const val MAX_MESSAGE = 120
    const val REDACTED = "[redacted]"

    private val apiKey = Regex("AIza[0-9A-Za-z_-]{20,}")
    private val bearer = Regex("(?i)bearer\\s+[^\\s\"',;]+")
    private val keyParam = Regex("(?i)\\b(key|token|api[_-]?key|access[_-]?token)\\s*[=:]\\s*[^\\s&\"',;]+")
    private val uuid = Regex("\\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\b")
    private val longToken = Regex("[0-9A-Za-z+/_=-]{32,}")

    fun format(event: RouteEvent): String =
        "route requestedMode=${event.requestedMode.name}" +
            " onDeviceStatus=${event.onDeviceStatus.name}" +
            " actualRoute=${event.actualRoute.wire}" +
            " cloudModel=${event.cloudModel}" +
            " escalationReason=${event.escalationReason.wire}" +
            " latencyMs=${event.latencyMs}" +
            " appCheck=${event.appCheckProvider}" +
            " aiBackend=${event.aiBackend}" +
            (event.purpose?.let { " purpose=$it" } ?: "")

    /**
     * Failure line (requirement 6.43). Secrets are redacted before the message is cut to
     * [MAX_MESSAGE] characters, so a key can never survive as a partial prefix.
     */
    fun formatFailure(kind: String, className: String, message: String?, elapsedMs: Long, phase: String): String {
        val safe = redact(message.orEmpty())
            .replace('\n', ' ').replace('\r', ' ').replace('"', '\'')
            .take(MAX_MESSAGE)
        return "failure kind=$kind class=$className message=\"$safe\" elapsedMs=$elapsedMs phase=$phase"
    }

    /** Line written once when a call is retried without a thinking config (requirement 6.59). */
    fun formatThinkingRetry(modelName: String): String =
        "thinkingRetry model=${modelName.replace('\n', ' ').replace('\r', ' ').take(100)} reason=invalidArgument"

    /** Cause chain as simple class names, at most [maxDepth] levels, starting with [error] itself. */
    fun causeChain(error: Throwable, maxDepth: Int = 5): String {
        val names = ArrayList<String>()
        var t: Throwable? = error
        while (t != null && names.size < maxDepth) {
            names.add(t.javaClass.simpleName.ifEmpty { "Anonymous" })
            t = t.cause?.takeIf { it !== t }
        }
        return "failureCauses chain=" + names.joinToString(">")
    }

    internal fun redact(text: String): String =
        text.replace(apiKey, REDACTED)
            .replace(bearer, REDACTED)
            .replace(keyParam, REDACTED)
            .replace(uuid, REDACTED)
            .replace(longToken, REDACTED)
}
