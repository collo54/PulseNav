package com.pulsenav.app.bridge

import io.kotest.core.spec.style.FunSpec

class ArgValidatorKeepScreenOnTest : FunSpec({
    test("missing arguments are invalid") {
        check(ArgValidator.setKeepScreenOn(null) is ArgValidator.Result.Invalid)
        check(ArgValidator.setKeepScreenOn(emptyMap<String, Any?>()) is ArgValidator.Result.Invalid)
    }

    test("non-bool on is invalid") {
        for (bad in listOf<Any?>("true", 1, 0, null, listOf(true))) {
            check(ArgValidator.setKeepScreenOn(mapOf("on" to bad)) is ArgValidator.Result.Invalid) { "accepted $bad" }
        }
    }

    test("bool on is valid and normalized") {
        for (v in listOf(true, false)) {
            val r = ArgValidator.setKeepScreenOn(mapOf("on" to v))
            check(r is ArgValidator.Result.Ok && r.args == mapOf("on" to v)) { "rejected $v" }
        }
    }
})
