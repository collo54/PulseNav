package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.arbitrary.map
import io.kotest.property.arbitrary.string
import io.kotest.property.arbitrary.element
import io.kotest.property.arbitrary.orNull
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 20: Sender number derivation shape.
 *
 * For all notification inputs, derive returns null or an optional leading '+' followed only by
 * digits, and returns non-null only when the tel: URI is well-formed or the title consists only of
 * '+', digits, spaces, dashes and parentheses with 5 to 20 digits.
 *
 * **Validates: Requirements 11.2**
 */
class SenderNumberDeriverPropertyTest : FunSpec({
    val shape = Regex("^\\+?[0-9]+$")
    val titleAlphabet = "+0123456789 -()"

    /** Independent oracle for the title rule. */
    fun titleIsValid(title: String): Boolean {
        val t = title.trim()
        if (t.isEmpty() || !t.all { it in titleAlphabet }) return false
        val plus = t.count { it == '+' }
        if (plus > 1 || (plus == 1 && t[0] != '+')) return false
        return t.count { it in '0'..'9' } in 5..20
    }

    val titleChar = Arb.element(titleAlphabet.toList() + listOf('a', 'x', '#', '*', '.', '/', '\t'))
    val titles = Arb.list(titleChar, 0..28).map { it.joinToString("") }
    val noise = Arb.string(0..30)
    val digitStrings = Arb.list(Arb.int(0..9), 5..20).map { l -> l.joinToString("") }

    test("any title with no URI yields null or a well-shaped number, non-null only for valid titles") {
        checkAll(500, titles) { title ->
            val result = SenderNumberDeriver.derive(null, title)
            if (result != null) {
                shape.matches(result) shouldBe true
                (result.count { it in '0'..'9' } in 5..20) shouldBe true
            }
            (result != null) shouldBe titleIsValid(title)
        }
    }

    test("arbitrary URI and title strings never throw and always produce null or a well-shaped number") {
        checkAll(500, noise.orNull(), noise.orNull()) { uri, title ->
            val result = SenderNumberDeriver.derive(uri, title)
            if (result != null) {
                shape.matches(result) shouldBe true
                (result.count { it in '0'..'9' } in 5..20) shouldBe true
            }
        }
    }

    test("well-formed tel: URIs derive the digits, keeping a leading plus") {
        checkAll(300, digitStrings, Arb.element(listOf("", "+")), Arb.element(listOf("", ";phone-context=example.com"))) { digits, plus, params ->
            SenderNumberDeriver.derive("tel:$plus$digits$params", null) shouldBe "$plus$digits"
        }
    }

    test("a tel: URI takes precedence over the title") {
        checkAll(200, digitStrings, titles) { digits, title ->
            SenderNumberDeriver.derive("tel:$digits", title) shouldBe digits
        }
    }

    test("titles with the wrong digit count are rejected") {
        val tooFew = Arb.list(Arb.int(0..9), 0..4).map { it.joinToString("") }
        val tooMany = Arb.list(Arb.int(0..9), 21..30).map { it.joinToString("") }
        checkAll(200, tooFew) { SenderNumberDeriver.derive(null, it) shouldBe null }
        checkAll(200, tooMany) { SenderNumberDeriver.derive(null, it) shouldBe null }
    }

    test("a title with a stray character is rejected") {
        val stray = Arb.element(listOf('a', 'Z', '#', '*', '.', '/', '_'))
        checkAll(200, digitStrings, stray, Arb.int(0..20)) { digits, c, pos ->
            val i = pos.coerceAtMost(digits.length)
            SenderNumberDeriver.derive(null, digits.substring(0, i) + c + digits.substring(i)) shouldBe null
        }
    }
})
