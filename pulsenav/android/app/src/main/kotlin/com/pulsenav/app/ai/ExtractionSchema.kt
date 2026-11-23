package com.pulsenav.app.ai

/**
 * Plain description of the structured JSON the model must return (requirement 6.15).
 * Pure Kotlin: the Firebase `Schema` object is built from these constants in the gateway.
 */
object ExtractionSchema {
    const val FIELD_DISTILLED_TEXT = "distilledText"
    const val FIELD_CATEGORY = "category"
    const val FIELD_CONFIDENCE = "confidence"

    const val CATEGORY_GENERAL = "general"

    /** Allowed category values, lower case. */
    val CATEGORIES: List<String> = listOf("label", "price", "dosage", "room", "hazard", "general")

    /** Field names in the order they appear in the schema. All are required. */
    val REQUIRED_FIELDS: List<String> = listOf(FIELD_DISTILLED_TEXT, FIELD_CATEGORY, FIELD_CONFIDENCE)

    const val MIN_CONFIDENCE = 0.0
    const val MAX_CONFIDENCE = 1.0

    /** JSON-schema text describing the response object. */
    val JSON_SCHEMA: String = """
        {
          "type": "object",
          "properties": {
            "$FIELD_DISTILLED_TEXT": {"type": "string"},
            "$FIELD_CATEGORY": {"type": "string", "enum": [${CATEGORIES.joinToString(",") { "\"$it\"" }}]},
            "$FIELD_CONFIDENCE": {"type": "number", "minimum": 0.0, "maximum": 1.0}
          },
          "required": [${REQUIRED_FIELDS.joinToString(",") { "\"$it\"" }}]
        }
    """.trimIndent()
}
