package com.pulsenav.app.ai

import io.kotest.core.spec.style.FunSpec

class FailureReasonTest : FunSpec({
    // Property 33: Failure reason mapping. The input space is small, so it is enumerated exhaustively.
    // **Validates: Requirements 6.55**
    test("Property 33: no on-device run never records onDeviceError, and a quota clamp is kept") {
        for (mode in InferenceModeName.values()) for (status in OnDeviceStatus.values()) for (clamp in EscalationReason.values()) {
            val r = FailureReason.forCloudFailure(mode, status, clamp)
            val noOnDeviceRun = status != OnDeviceStatus.AVAILABLE || mode == InferenceModeName.ONLY_IN_CLOUD
            if (clamp == EscalationReason.QuotaExceeded) {
                check(r == EscalationReason.QuotaExceeded) { "$mode $status $clamp -> $r" }
            } else if (noOnDeviceRun) {
                check(r == EscalationReason.None) { "$mode $status $clamp -> $r" }
            } else {
                check(r == EscalationReason.OnDeviceError) { "$mode $status $clamp -> $r" }
            }
        }
    }

    test("ONLY_ON_DEVICE with an available model records onDeviceError") {
        check(
            FailureReason.forCloudFailure(InferenceModeName.ONLY_ON_DEVICE, OnDeviceStatus.AVAILABLE, EscalationReason.None) ==
                EscalationReason.OnDeviceError,
        )
    }
})
