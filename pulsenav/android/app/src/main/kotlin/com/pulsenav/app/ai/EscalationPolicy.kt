package com.pulsenav.app.ai

object EscalationPolicy {
    const val CONFIDENCE_THRESHOLD = 0.65

    /** Returns the reason to resend with ONLY_IN_CLOUD, or null when no resend should happen. */
    fun decide(
        actualRoute: Route,
        confidence: Double,
        handwriting: Boolean,
        cloudAllowed: Boolean,
        online: Boolean,
        tokenOk: Boolean,
        deepVerify: Boolean = false,
    ): EscalationReason? {
        if (deepVerify || actualRoute != Route.OnDevice) return null
        if (!cloudAllowed || !online || !tokenOk) return null
        return when {
            handwriting -> EscalationReason.Handwriting
            confidence < CONFIDENCE_THRESHOLD -> EscalationReason.LowConfidence
            else -> null
        }
    }
}
