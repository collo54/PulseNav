package com.pulsenav.app.ai

/** The 41 characters the Tactile Keyboard can produce (same set and order as Dart's KeyboardCharacterList). */
object KeyboardCharacterSet {
    const val CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,?/-"

    val chars: List<Char> = CHARS.toList()
}

/** Text-only prompt for the `FormatMessage` purpose. Lives in Kotlin only; no Remote Config key. */
object KeyboardPrompt {
    const val MAX_INPUT_CHARS = 100
    const val MAX_OUTPUT_CHARS = 120

    fun build(rawText: String): String = buildString {
        append("You restore spaces and punctuation to a spaceless message a ")
        append("Deafblind user typed letter by letter on a Morse keyboard.\n")
        append("Rules:\n")
        append("1. Add spaces and punctuation where they clearly belong, and fix small typos.\n")
        append("2. Never add a new word or change the meaning.\n")
        append("3. Output plain uppercase text using only these characters: ")
        append("A-Z, 0-9, period, comma, question mark, slash, hyphen, and space.\n")
        append("4. Output at most $MAX_OUTPUT_CHARS characters, with no quotes and no explanation.\n")
        append("Spaceless text:\n\"\"\"\n")
        append(rawText.take(MAX_INPUT_CHARS))
        append("\n\"\"\"\n")
        append("Reply with the restored text only.")
    }
}
