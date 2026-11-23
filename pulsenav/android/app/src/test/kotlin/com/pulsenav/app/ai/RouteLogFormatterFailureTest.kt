package com.pulsenav.app.ai

import io.kotest.core.spec.style.FunSpec

class RouteLogFormatterFailureTest : FunSpec({
    val key = "AIza" + "A".repeat(35)

    fun line(message: String?, kind: String = "other") =
        RouteLogFormatter.formatFailure(kind, "SomeException", message, 5010L, "firstCall")

    test("builds the documented line") {
        val l = line("Timed out waiting for 5000 ms", "timeout")
        check(l == "failure kind=timeout class=SomeException message=\"Timed out waiting for 5000 ms\" elapsedMs=5010 phase=firstCall") { l }
    }

    test("message is cut to 120 characters") {
        val l = line("x ".repeat(200))
        val msg = l.substringAfter("message=\"").substringBefore("\" elapsedMs")
        check(msg.length == 120) { "length ${msg.length}" }
    }

    test("api keys, bearer values, key and token params and long tokens are redacted") {
        val inputs = listOf(
            "bad $key here",
            "Authorization: Bearer abc.def-123",
            "https://x.googleapis.com/v1?key=abcd1234&alt=json",
            "token=secretvalue",
            "blob " + "Qm9v".repeat(12) + "== end",
            "id 123e4567-e89b-12d3-a456-426614174000 end",
        )
        for (i in inputs) {
            val l = line(i)
            check(l.contains(RouteLogFormatter.REDACTED)) { "not redacted: $l" }
            for (secret in listOf(key, "abc.def-123", "abcd1234", "secretvalue", "Qm9v".repeat(12), "123e4567")) {
                check(!l.contains(secret)) { "leaked $secret in $l" }
            }
        }
    }

    test("a key that straddles the 120 character cut is still removed") {
        val l = line("a".repeat(5) + " " + key)
        check(!l.contains("AIza")) { l }
    }

    test("null message and newlines produce a single line") {
        check(!line(null).contains('\n'))
        check(!line("a\nb").contains('\n'))
    }

    test("line contains only the given fields, no OCR or prompt text") {
        val l = line(null)
        check(l == "failure kind=other class=SomeException message=\"\" elapsedMs=5010 phase=firstCall") { l }
    }

    test("cause chain lists simple class names up to 5 levels") {
        var e: Throwable = IllegalStateException("root")
        repeat(7) { e = RuntimeException("w$it", e) }
        val chain = RouteLogFormatter.causeChain(e).substringAfter("chain=").split(">")
        check(chain.size == 5) { chain.toString() }
        check(chain.all { it == "RuntimeException" }) { chain.toString() }
        check(RouteLogFormatter.causeChain(IllegalStateException("m")) == "failureCauses chain=IllegalStateException")
        check(!RouteLogFormatter.causeChain(IllegalStateException("secret")).contains("secret"))
    }
})
