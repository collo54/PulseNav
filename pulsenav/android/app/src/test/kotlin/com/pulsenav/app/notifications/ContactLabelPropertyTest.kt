package com.pulsenav.app.notifications

import com.pulsenav.app.ai.KeyboardCharacterSet
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.choice
import io.kotest.property.arbitrary.constant
import io.kotest.property.arbitrary.filter
import io.kotest.property.arbitrary.list
import io.kotest.property.arbitrary.map
import io.kotest.property.arbitrary.string
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 12: Contact label idempotence and determinism.
 *
 * **Validates: Requirements 12.14, 12.31**
 */
class ContactLabelPropertyTest : FunSpec({
    val cjk = "\u4F60\u597D\u4E16\u754C\u3053\u3093\u306B\u3061\u306F\uD55C\uAD6D"
    val arabic = "\u0645\u0631\u062D\u0628\u0627 \u0639\u0644\u064A"
    val emoji = "\uD83D\uDE00\uD83D\uDE80\uD83C\uDF89\u2764\uFE0F"

    val scriptNames: Arb<String> = Arb.list(
        Arb.choice(
            Arb.constant(cjk),
            Arb.constant(arabic),
            Arb.constant(emoji),
            Arb.constant(" "),
            Arb.constant("e\u0301"),
        ),
        0..6,
    ).map { it.joinToString("") }

    val names: Arb<String> = Arb.choice(Arb.string(0..60), scriptNames, Arb.string(0..60).map { "  $it   " })
    val digits: Arb<String> = Arb.string(0..30).map { s -> s.filter { it in '0'..'9' || it == '+' } }

    test("label is 0..20 supported chars, single spaces, no edge spaces, and reduction is idempotent") {
        checkAll(200, names, digits) { name, phone ->
            val label = ContactLabel.labelFor(name, phone)
            (label.length <= 20) shouldBe true
            label.all { it == ' ' || it in KeyboardCharacterSet.CHARS || it in '0'..'9' } shouldBe true
            label.contains("  ") shouldBe false
            label.startsWith(" ") shouldBe false
            label.endsWith(" ") shouldBe false

            val reduced = ContactLabel.reduce(name)
            ContactLabel.reduce(reduced) shouldBe reduced
        }
    }

    test("names that reduce to empty fall back to the same phone digits on every call") {
        val emptyNames = scriptNames.filter { ContactLabel.reduce(it).isEmpty() }
        checkAll(200, emptyNames, digits) { name, phone ->
            val expected = phone.filter { it in '0'..'9' }.take(20)
            val first = ContactLabel.labelFor(name, phone)
            first shouldBe expected
            ContactLabel.labelFor(name, phone) shouldBe first
            first.contains('+') shouldBe false
        }
    }

    test("CJK, Arabic and emoji-only names fall back to digits") {
        ContactLabel.labelFor(cjk, "+1234567890") shouldBe "1234567890"
        ContactLabel.labelFor(arabic, "+1234567890") shouldBe "1234567890"
        ContactLabel.labelFor(emoji, "+1234567890") shouldBe "1234567890"
    }
})
