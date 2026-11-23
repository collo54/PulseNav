package com.pulsenav.app.ai

/** Pure mapping of a failed or timed-out request to the recorded escalation reason (requirement 6.55). */
object FailureReason {
    /**
     * A quota clamp keeps [EscalationReason.QuotaExceeded]. With no on-device run (status not AVAILABLE,
     * or mode ONLY_IN_CLOUD) the reason is [EscalationReason.None]. Otherwise it is [EscalationReason.OnDeviceError].
     */
    fun forCloudFailure(mode: InferenceModeName, status: OnDeviceStatus, clampReason: EscalationReason): EscalationReason = when {
        clampReason == EscalationReason.QuotaExceeded -> EscalationReason.QuotaExceeded
        status != OnDeviceStatus.AVAILABLE || mode == InferenceModeName.ONLY_IN_CLOUD -> EscalationReason.None
        else -> EscalationReason.OnDeviceError
    }
}
