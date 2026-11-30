package com.pulsenav.app.bridge

import com.pulsenav.app.ai.KeyboardCharacterSet
import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.arbitrary
import io.kotest.property.arbitrary.element
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 14: ArgValidator error-condition property.
 *
 * **Validates: Requirements 14.10**
 */
class ArgValidatorMessageCommandsPropertyTest : FunSpec({
    val modes = listOf("PREFER_ON_DEVICE", "ONLY_ON_DEVICE", "PREFER_IN_CLOUD", "ONLY_IN_CLOUD")
    val kinds = listOf("messageId", "contactToken", "contactEntry")
    val idChars = ('a'..'z') + ('A'..'Z') + ('0'..'9') + listOf('-', '_', ':')
    val pkgChars = ('a'..'z') + ('0'..'9') + listOf('_')

    fun stringOf(chars: List<Char>, len: IntRange): Arb<String> =
        Arb.list(Arb.element(chars), len).let { a -> arbitrary { rs -> a.sample(rs).value.joinToString("") } }

    val idArb = stringOf(idChars, 1..ArgValidator.MAX_ID_CHARS)
    val textArb = stringOf(KeyboardCharacterSet.chars.toList(), 1..ArgValidator.MAX_REPLY_TEXT_CHARS)
    val confArb = Arb.int(0..Int.MAX_VALUE)
    val modelArb = stringOf(idChars, 1..64)
    val pkgArb = Arb.list(stringOf(pkgChars, 1..8), 2..4).let { a ->
        arbitrary { rs -> a.sample(rs).value.joinToString(".") }
    }

    // Values that are never a String / Int / Map / List / Boolean as appropriate.
    val badScalars = listOf<Any?>(null, 1.5, true, listOf("x"), mapOf("a" to 1), "")

    fun ok(r: ArgValidator.Result) = r is ArgValidator.Result.Ok
    fun invalid(r: ArgValidator.Result) = r is ArgValidator.Result.Invalid

    /**
     * For each required key of a valid map: missing, or replaced by any wrong-typed value, is Invalid.
     * [typed] lists keys where [badScalars] are all wrong; keys in [skipBad] are only checked for absence.
     */
    fun checkMutations(
        name: String,
        validate: (Map<*, *>?) -> ArgValidator.Result,
        valid: Map<String, Any?>,
        wrongFor: Map<String, List<Any?>>,
    ) {
        check(invalid(validate(null))) { "$name accepted null" }
        for (k in valid.keys) {
            check(invalid(validate(valid - k))) { "$name accepted without $k" }
            for (bad in wrongFor[k].orEmpty()) {
                check(invalid(validate(valid + (k to bad)))) { "$name accepted $k=$bad" }
            }
        }
    }

    test("getMessageText and markRead: valid ids Ok, missing or wrong type or out-of-range Invalid") {
        checkAll(idArb) { id ->
            for (f in listOf(ArgValidator::getMessageText, ArgValidator::markRead)) {
                check(ok(f(mapOf("id" to id))))
                checkMutations("idCmd", f, mapOf("id" to id), mapOf("id" to badScalars + 5))
                check(invalid(f(mapOf("id" to id + "x".repeat(ArgValidator.MAX_ID_CHARS)))))
            }
        }
    }

    test("summarizeMessage") {
        checkAll(idArb, modelArb, Arb.element(modes)) { id, model, mode ->
            val v = mapOf("id" to id, "cloudModel" to model, "inferenceMode" to mode)
            check(ok(ArgValidator.summarizeMessage(v)))
            checkMutations(
                "summarizeMessage", ArgValidator::summarizeMessage, v,
                mapOf(
                    "id" to badScalars + 5,
                    "cloudModel" to badScalars + 5 + "x".repeat(65),
                    "inferenceMode" to badScalars + listOf("only_on_device", "SPELL", 3),
                ),
            )
        }
    }

    test("sendReply") {
        checkAll(idArb, textArb, confArb) { id, text, c ->
            val v = mapOf("id" to id, "text" to text, "confirmationId" to c)
            check(ok(ArgValidator.sendReply(v)))
            checkMutations(
                "sendReply", ArgValidator::sendReply, v,
                mapOf(
                    "id" to badScalars + 5,
                    "text" to badScalars + listOf("hello", "A B!", "A".repeat(121), 7),
                    "confirmationId" to badScalars + listOf(-1, "1", 1.5),
                ),
            )
        }
    }

    test("shareText") {
        checkAll(textArb, confArb) { text, c ->
            val v = mapOf("text" to text, "confirmationId" to c)
            check(ok(ArgValidator.shareText(v)))
            checkMutations(
                "shareText", ArgValidator::shareText, v,
                mapOf(
                    "text" to badScalars + listOf("hello", "A".repeat(121), 7),
                    "confirmationId" to badScalars + listOf(-1, "1", 1.5),
                ),
            )
        }
    }

    test("launchSmsCompose") {
        checkAll(Arb.element(kinds), idArb, textArb, confArb) { kind, value, text, c ->
            val recipient = mapOf("kind" to kind, "value" to value)
            val v = mapOf("recipient" to recipient, "text" to text, "confirmationId" to c)
            check(ok(ArgValidator.launchSmsCompose(v)))
            checkMutations(
                "launchSmsCompose", ArgValidator::launchSmsCompose, v,
                mapOf(
                    "recipient" to listOf(null, "x", 5, listOf(1), true),
                    "text" to badScalars + listOf("hello", "A".repeat(121), 7),
                    "confirmationId" to badScalars + listOf(-1, "1", 1.5),
                ),
            )
            // Nested recipient fields.
            check(invalid(ArgValidator.launchSmsCompose(v + ("recipient" to (recipient - "kind")))))
            check(invalid(ArgValidator.launchSmsCompose(v + ("recipient" to (recipient - "value")))))
            for (bad in listOf<Any?>(null, 1, true, "phone", "MESSAGEID", ""))
                check(invalid(ArgValidator.launchSmsCompose(v + ("recipient" to (recipient + ("kind" to bad))))))
            for (bad in listOf<Any?>(null, 1, true, "", "x".repeat(65)))
                check(invalid(ArgValidator.launchSmsCompose(v + ("recipient" to (recipient + ("value" to bad))))))
        }
    }

    test("listContactPage") {
        checkAll(Arb.int(1..Int.MAX_VALUE)) { page ->
            val v = mapOf("page" to page)
            check(ok(ArgValidator.listContactPage(v)))
            checkMutations(
                "listContactPage", ArgValidator::listContactPage, v,
                mapOf("page" to badScalars + listOf("1", 0, -page)),
            )
        }
    }

    test("setAllowedApps") {
        checkAll(Arb.list(pkgArb, 0..ArgValidator.MAX_ALLOWED_APP_ENTRIES), Arb.element(listOf(true, false))) { pkgs, en ->
            val entries = pkgs.map { mapOf("package" to it, "enabled" to en) }
            val v = mapOf("entries" to entries)
            check(ok(ArgValidator.setAllowedApps(v)))
            check(invalid(ArgValidator.setAllowedApps(null)))
            check(invalid(ArgValidator.setAllowedApps(emptyMap<String, Any?>())))
            for (bad in listOf<Any?>(null, "x", 1, true, mapOf("a" to 1)))
                check(invalid(ArgValidator.setAllowedApps(mapOf("entries" to bad))))
            // Too many entries.
            val tooMany = List(ArgValidator.MAX_ALLOWED_APP_ENTRIES + 1) { mapOf("package" to "com.a", "enabled" to en) }
            check(invalid(ArgValidator.setAllowedApps(mapOf("entries" to tooMany))))
            // One bad entry among valid ones.
            val good = mapOf("package" to "com.a", "enabled" to en)
            val badEntries = listOf<Any?>(
                null, "x", 5,
                good - "package", good - "enabled",
                good + ("package" to 5), good + ("package" to "nodot"), good + ("package" to "com.bad name"),
                good + ("package" to ""), good + ("enabled" to "true"), good + ("enabled" to null),
            )
            for (b in badEntries) {
                check(invalid(ArgValidator.setAllowedApps(mapOf("entries" to entries.take(3) + listOf(b))))) {
                    "accepted entry $b"
                }
            }
        }
    }
})
