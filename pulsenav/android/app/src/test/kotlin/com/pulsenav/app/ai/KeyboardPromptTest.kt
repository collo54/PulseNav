package com.pulsenav.app.ai

import com.pulsenav.app.haptics.MorseWaveform
import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.string
import io.kotest.property.checkAll
import java.io.File

class KeyboardPromptTest : FunSpec({
    // Feature: tactile-keyboard, FormatMessage thinking parity with SmartGlance
    // **Validates: Requirements 8.4**
    test("FormatMessage and SmartGlance resolve to the same ThinkingSpec for arbitrary model names") {
        checkAll(200, Arb.string(0..40)) { name ->
            check(
                ThinkingPolicy.forRequest(RequestPurpose.FormatMessage, name) ==
                    ThinkingPolicy.forRequest(RequestPurpose.SmartGlance, name),
            ) { name }
        }
    }

    test("FormatMessage on gemini-3.5-flash-lite uses level MINIMAL with 256 tokens and never budget 0") {
        val spec = ThinkingPolicy.forRequest(RequestPurpose.FormatMessage, "gemini-3.5-flash-lite")
        check(spec == ThinkingSpec(ThinkingSetting.Level(ThinkingLevelName.MINIMAL), 256)) { spec.toString() }
        check(spec.thinking != ThinkingSetting.Budget(0))
    }

    test("FormatMessage on a non flash-lite model uses budget 0 with 256 tokens") {
        val spec = ThinkingPolicy.forRequest(RequestPurpose.FormatMessage, "gemini-3.8-flash")
        check(spec == ThinkingSpec(ThinkingSetting.Budget(0), 256)) { spec.toString() }
    }

    // **Validates: Requirements 8.7**
    test("KeyboardPrompt.build contains the four rules") {
        val p = KeyboardPrompt.build("HELLOWORLD")
        check(p.contains("1. Add spaces and punctuation")) { p }
        check(p.contains("2. Never add a new word or change the meaning")) { p }
        check(p.contains("3. Output plain uppercase text using only these characters")) { p }
        check(p.contains("4. Output at most ${KeyboardPrompt.MAX_OUTPUT_CHARS} characters")) { p }
        check(p.contains("HELLOWORLD"))
    }

    test("KeyboardPrompt.build truncates the input to 100 characters") {
        val p = KeyboardPrompt.build("A".repeat(100) + "B".repeat(20))
        check(p.contains("A".repeat(100))) { p }
        check(!p.contains("B")) { p }
    }

    test("KeyboardCharacterSet.chars matches the Dart list literal") {
        val dart = generateSequence(File("").absoluteFile) { it.parentFile }
            .map { File(it, "lib/core/keyboard_character_list.dart") }
            .firstOrNull { it.isFile }
        check(dart != null) { "keyboard_character_list.dart not found" }
        val body = dart.readText().substringAfter("_order = [").substringBefore("];")
        val dartChars = Regex("'(.)'").findAll(body).map { it.groupValues[1][0] }.toList()
        check(dartChars == KeyboardCharacterSet.chars) { "$dartChars vs ${KeyboardCharacterSet.chars}" }
        check(KeyboardCharacterSet.chars.size == 41)
    }

    test("KeyboardCharacterSet.chars equals the MorseWaveform table keys") {
        val accepted = (0..127).map { it.toChar() }
            .filter { !it.isLowerCase() && MorseWaveform.normalizeToWords(it.toString()).isNotEmpty() }
        check(accepted.toSet() == KeyboardCharacterSet.chars.toSet()) { accepted.toString() }
    }
})
