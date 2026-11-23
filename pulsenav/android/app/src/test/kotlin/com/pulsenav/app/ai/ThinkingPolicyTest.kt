package com.pulsenav.app.ai

import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.string
import io.kotest.property.checkAll

class ThinkingPolicyTest : FunSpec({
    test("Smart Glance on a non flash-lite model uses budget 0 and caps output at 256") {
        val spec = ThinkingPolicy.forRequest(RequestPurpose.SmartGlance, "gemini-3.8-flash")
        check(spec == ThinkingSpec(ThinkingSetting.Budget(0), 256)) { spec.toString() }
    }

    test("Smart Glance on flash-lite uses level MINIMAL and caps output at 256") {
        val spec = ThinkingPolicy.forRequest(RequestPurpose.SmartGlance, "gemini-3.5-flash-lite")
        check(spec == ThinkingSpec(ThinkingSetting.Level(ThinkingLevelName.MINIMAL), 256)) { spec.toString() }
    }

    test("Deep Verify uses a thinking budget of 1024 and an output cap of 1280") {
        val spec = ThinkingPolicy.forRequest(RequestPurpose.DeepVerify, "gemini-3.5-flash-lite")
        check(spec == ThinkingSpec(ThinkingSetting.Budget(1024), 1280)) { spec.toString() }
    }

    test("isInvalidArgument matches the server and on-device messages only") {
        check(ThinkingPolicy.isInvalidArgument(IllegalStateException("Request contains an invalid argument.")))
        check(ThinkingPolicy.isInvalidArgument(RuntimeException("wrapper", IllegalStateException("HTTP 400 INVALID_ARGUMENT"))))
        check(!ThinkingPolicy.isInvalidArgument(IllegalStateException("boom")))
    }

    // Feature: pulsenav-tactile-reader, Property 34: Thinking policy mapping
    // **Validates: Requirements 6.56, 6.57, 6.58**
    test("Property 34: thinking policy mapping over arbitrary model names and both purposes") {
        checkAll(200, Arb.string(0..40), Arb.string(0..10), Arb.string(0..10)) { base, pre, post ->
            for (name in listOf(base, "$pre${ThinkingPolicy.FLASH_LITE_MARKER}$post")) {
                val deep = ThinkingPolicy.forRequest(RequestPurpose.DeepVerify, name)
                check(deep == ThinkingSpec(ThinkingSetting.Budget(1024), 1280)) { "deep $name: $deep" }
                val smart = ThinkingPolicy.forRequest(RequestPurpose.SmartGlance, name)
                val expected =
                    if (name.contains("flash-lite")) ThinkingSetting.Level(ThinkingLevelName.MINIMAL)
                    else ThinkingSetting.Budget(0)
                check(smart == ThinkingSpec(expected, 256)) { "smart $name: $smart" }
            }
        }
    }
})
