package com.pulsenav.app.ai

/** Last-resort result built from raw OCR tokens (requirement 6.30). Never throws. */
object DeterministicFallback {
    fun from(tokens: List<OcrToken>): ExtractionResult {
        var bestText = ""
        var bestConf = 0.0
        var found = false
        try {
            for (t in tokens) {
                val cleaned = clean(t.text)
                if (cleaned.isEmpty()) continue
                val c = t.confidence.toDouble().let { if (it.isNaN()) 0.0 else it.coerceIn(0.0, 1.0) }
                if (!found || c > bestConf) {
                    found = true
                    bestText = cleaned
                    bestConf = c
                }
            }
        } catch (_: Throwable) {
            // fall through with whatever was found
        }
        return ExtractionResult(
            distilledText = bestText,
            category = ExtractionSchema.CATEGORY_GENERAL,
            confidence = if (found) bestConf else 0.0,
            inferenceSource = Route.DeterministicFallback,
            modelId = "",
            latencyMs = 0L,
            inferenceMode = InferenceModeName.PREFER_ON_DEVICE,
            onDeviceStatus = OnDeviceStatus.UNAVAILABLE,
            escalationReason = EscalationReason.None,
        )
    }

    /** Keeps ASCII letters and digits, upper-cased. */
    private fun clean(s: String): String {
        val sb = StringBuilder(s.length)
        for (ch in s) {
            when (ch) {
                in 'A'..'Z', in '0'..'9' -> sb.append(ch)
                in 'a'..'z' -> sb.append(ch - 32)
            }
        }
        return sb.toString()
    }
}
