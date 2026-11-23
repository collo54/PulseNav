package com.pulsenav.app.ai

/** Builds the English extraction prompt (requirements 6.16, 6.17, 6.18, 6.24). */
object PromptBuilder {
    /** Total prompt budget in characters, keeping requests well under 4000 tokens. */
    const val MAX_PROMPT_CHARS = 6000

    private const val OCR_MARKER_OPEN = "OCR TEXT:\n\"\"\"\n"
    private const val OCR_MARKER_CLOSE = "\n\"\"\""

    fun build(ocrText: String, maxWords: Int): String {
        val words = maxWords.coerceIn(1, 3)
        val instructions = buildString {
            append("You read text from a printed label for a Deafblind user who feels it as Morse code.\n")
            append("Distill the OCR text into 1 to 2 uppercase Morse-friendly words, never more than ")
            append(words)
            append(if (words == 1) " word.\n" else " words.\n")
            append("Expand ambiguous symbols into plain words, for example \"mg\" becomes \"MG\", ")
            append("\"$\" becomes \"USD\" and \"1/2\" becomes \"HALF\".\n")
            append("Reply only with JSON: {\"")
            append(ExtractionSchema.FIELD_DISTILLED_TEXT).append("\": string, \"")
            append(ExtractionSchema.FIELD_CATEGORY).append("\": one of ")
            append(ExtractionSchema.CATEGORIES.joinToString("|")).append(", \"")
            append(ExtractionSchema.FIELD_CONFIDENCE).append("\": number from 0.0 to 1.0}.\n")
            append("Example: {\"distilledText\": \"TAKE 2 PILLS\", \"category\": \"dosage\", \"confidence\": 0.94}\n")
        }
        val fixed = instructions.length + OCR_MARKER_OPEN.length + OCR_MARKER_CLOSE.length
        val budget = (MAX_PROMPT_CHARS - fixed).coerceAtLeast(0)
        val text = if (ocrText.length > budget) ocrText.substring(0, budget) else ocrText
        return instructions + OCR_MARKER_OPEN + text + OCR_MARKER_CLOSE
    }
}
