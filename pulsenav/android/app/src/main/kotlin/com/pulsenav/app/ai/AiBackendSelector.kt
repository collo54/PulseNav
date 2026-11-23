package com.pulsenav.app.ai

/** Which Firebase AI Logic API provider the app talks to (requirements 6.35 to 6.41). */
enum class AiBackend { GoogleAI, VertexAI }

/** Pure mapping between the build-time `aiBackend` value and [AiBackend]. */
object AiBackendSelector {
    const val GOOGLE_AI = "googleAI"
    const val VERTEX_AI = "vertexAI"

    /** Exact, case-sensitive match. Anything else (including empty) gives [AiBackend.GoogleAI]. */
    fun resolve(value: String): AiBackend = when (value) {
        VERTEX_AI -> AiBackend.VertexAI
        else -> AiBackend.GoogleAI
    }

    /** True when [value] is exactly one of the two accepted names. */
    fun isRecognized(value: String): Boolean = value == GOOGLE_AI || value == VERTEX_AI

    /** The string written to route events and log lines. */
    fun wireName(b: AiBackend): String = when (b) {
        AiBackend.GoogleAI -> GOOGLE_AI
        AiBackend.VertexAI -> VERTEX_AI
    }
}
