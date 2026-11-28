package com.pulsenav.app.bridge

import com.pulsenav.app.ai.KeyboardCharacterSet
import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.element
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.arbitrary.string
import io.kotest.property.checkAll

/** Validates: Requirements 8.3 */
class ArgValidatorFormatMessageTest : FunSpec({
    val modes = listOf("PREFER_ON_DEVICE", "ONLY_ON_DEVICE", "PREFER_IN_CLOUD", "ONLY_IN_CLOUD")
    val textArb = Arb.list(Arb.element(KeyboardCharacterSet.chars), 1..100).let { a ->
        io.kotest.property.arbitrary.arbitrary { rs -> a.sample(rs).value.joinToString("") }
    }

    fun valid(text: String = "HELLO-WORLD", model: Any? = "gemini", mode: Any? = "ONLY_ON_DEVICE") =
        mapOf("text" to text, "cloudModel" to model, "inferenceMode" to mode)

    fun isInvalid(m: Map<String, Any?>?) = ArgValidator.formatMessage(m) is ArgValidator.Result.Invalid

    test("valid examples are Ok and normalized") {
        val r = ArgValidator.formatMessage(valid())
        check(r is ArgValidator.Result.Ok && r.args == valid())
        check(ArgValidator.formatMessage(valid(text = "A")) is ArgValidator.Result.Ok)
        check(ArgValidator.formatMessage(valid(text = "A".repeat(100))) is ArgValidator.Result.Ok)
        check(ArgValidator.formatMessage(valid(text = "A1.,?/-Z")) is ArgValidator.Result.Ok)
        check(isInvalid(valid(text = "A B")))
    }

    test("any in-set text of 1..100 chars with any mode is Ok") {
        checkAll(textArb, Arb.element(modes)) { t, m ->
            check(ArgValidator.formatMessage(valid(text = t, mode = m)) is ArgValidator.Result.Ok)
        }
    }

    test("null arguments are invalid") {
        check(isInvalid(null))
    }

    test("each missing field is invalid") {
        for (k in listOf("text", "cloudModel", "inferenceMode")) {
            check(isInvalid(valid() - k)) { "accepted without $k" }
        }
    }

    test("each wrong type is invalid") {
        for (bad in listOf<Any?>(1, true, null, listOf("A"))) {
            check(isInvalid(valid(text = "X").plus("text" to bad))) { "text $bad" }
            check(isInvalid(valid().plus("cloudModel" to bad))) { "cloudModel $bad" }
            check(isInvalid(valid().plus("inferenceMode" to bad))) { "mode $bad" }
        }
    }

    test("empty text is invalid") {
        check(isInvalid(valid(text = "")))
    }

    test("text over 100 chars is invalid") {
        checkAll(Arb.int(101..300)) { n -> check(isInvalid(valid(text = "A".repeat(n)))) }
    }

    test("any unsupported character is invalid") {
        checkAll(Arb.string(1..20), Arb.int(0..10)) { s, pos ->
            val bad = s.filter { it !in KeyboardCharacterSet.CHARS }
            if (bad.isNotEmpty()) {
                val base = "ABCDEFGHIJK"
                val text = base.substring(0, pos) + bad.take(1) + base.substring(pos)
                check(isInvalid(valid(text = text))) { "accepted $text" }
            }
        }
        for (t in listOf("hello", "A!B", "A\nB", "A\u00C9")) check(isInvalid(valid(text = t))) { t }
    }

    test("bad inference mode is invalid") {
        for (m in listOf("", "only_on_device", "SPELL", "ON_DEVICE", " ONLY_ON_DEVICE")) {
            check(isInvalid(valid(mode = m))) { "accepted $m" }
        }
    }

    // setGestureExclusionRects
    fun rect(l: Any? = 0, t: Any? = 0, r: Any? = 10, b: Any? = 10) =
        mapOf("left" to l, "top" to t, "right" to r, "bottom" to b)

    fun rectsInvalid(raw: Map<String, Any?>?) =
        ArgValidator.setGestureExclusionRects(raw) is ArgValidator.Result.Invalid

    test("empty rect list is Ok") {
        val r = ArgValidator.setGestureExclusionRects(mapOf("rects" to emptyList<Any>()))
        check(r is ArgValidator.Result.Ok && (r.args["rects"] as List<*>).isEmpty())
    }

    test("valid rects up to 8 are Ok and normalized") {
        val r = ArgValidator.setGestureExclusionRects(mapOf("rects" to listOf(rect(1, 2, 3, 4), rect(5L, 6, 7, 8))))
        check(r is ArgValidator.Result.Ok)
        val rects = (r as ArgValidator.Result.Ok).args["rects"] as List<*>
        check((rects[0] as IntArray).toList() == listOf(1, 2, 3, 4))
        check((rects[1] as IntArray).toList() == listOf(5, 6, 7, 8))
        check(ArgValidator.setGestureExclusionRects(mapOf("rects" to List(8) { rect() })) is ArgValidator.Result.Ok)
    }

    test("more than 8 rects is invalid") {
        checkAll(Arb.int(9..20)) { n ->
            check(rectsInvalid(mapOf("rects" to List(n) { rect() })))
        }
    }

    test("negative coordinates are invalid") {
        check(rectsInvalid(mapOf("rects" to listOf(rect(l = -1)))))
        check(rectsInvalid(mapOf("rects" to listOf(rect(t = -1)))))
    }

    test("right <= left or bottom <= top is invalid") {
        checkAll(Arb.int(0..1000), Arb.int(0..1000)) { a, d ->
            check(rectsInvalid(mapOf("rects" to listOf(rect(l = a + d, r = a)))))
            check(rectsInvalid(mapOf("rects" to listOf(rect(t = a + d, b = a)))))
        }
    }

    test("wrong types are invalid") {
        check(rectsInvalid(null))
        check(rectsInvalid(emptyMap()))
        check(rectsInvalid(mapOf("rects" to "x")))
        check(rectsInvalid(mapOf("rects" to listOf("x"))))
        check(rectsInvalid(mapOf("rects" to listOf(rect(l = "0")))))
        check(rectsInvalid(mapOf("rects" to listOf(rect(r = 1.5)))))
        check(rectsInvalid(mapOf("rects" to listOf(rect(b = null)))))
        check(rectsInvalid(mapOf("rects" to listOf(mapOf("left" to 0)))))
    }
})
