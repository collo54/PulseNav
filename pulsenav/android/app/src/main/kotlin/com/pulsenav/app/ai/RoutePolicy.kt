package com.pulsenav.app.ai

/** Pure routing rules. Never reads the on-device model status itself. */
object RoutePolicy {
    /** Skip when the SDK call can only fail: offline and the on-device model is not usable. */
    fun preflight(mode: InferenceModeName, status: OnDeviceStatus, online: Boolean): Preflight =
        if (!online && (status != OnDeviceStatus.AVAILABLE || mode == InferenceModeName.ONLY_IN_CLOUD)) {
            Preflight.Skip(EscalationReason.Offline)
        } else {
            Preflight.Proceed
        }

    /** Quota or background: never start an on-device run. ONLY_ON_DEVICE stays as is. */
    fun clampMode(mode: InferenceModeName, quotaBlocked: Boolean, foreground: Boolean): ModeClamp {
        if (mode == InferenceModeName.ONLY_ON_DEVICE || mode == InferenceModeName.ONLY_IN_CLOUD) {
            return ModeClamp(mode, EscalationReason.None)
        }
        return when {
            quotaBlocked -> ModeClamp(InferenceModeName.ONLY_IN_CLOUD, EscalationReason.QuotaExceeded)
            !foreground -> ModeClamp(InferenceModeName.ONLY_IN_CLOUD, EscalationReason.None)
            else -> ModeClamp(mode, EscalationReason.None)
        }
    }
}
