package com.pulsenav.app.ai

/** Wire names match the Dart `InferenceModeName` enum exactly. */
enum class InferenceModeName { PREFER_ON_DEVICE, ONLY_ON_DEVICE, PREFER_IN_CLOUD, ONLY_IN_CLOUD }

/** Wire names match the Dart `OnDeviceStatus` enum exactly. */
enum class OnDeviceStatus { AVAILABLE, DOWNLOADABLE, DOWNLOADING, UNAVAILABLE }

/** [wire] matches the Dart `RouteKind` enum names. */
enum class Route(val wire: String) {
    OnDevice("onDevice"),
    InCloud("inCloud"),
    DeepVerifyCloud("deepVerifyCloud"),
    DeterministicFallback("deterministicFallback"),
}

/** [wire] matches the Dart `EscalationReason` enum names. */
enum class EscalationReason(val wire: String) {
    None("none"),
    LowConfidence("lowConfidence"),
    Handwriting("handwriting"),
    DeepVerify("deepVerify"),
    OnDeviceError("onDeviceError"),
    QuotaExceeded("quotaExceeded"),
    Offline("offline"),
}

sealed interface Preflight {
    object Proceed : Preflight

    /** Always [EscalationReason.Offline] today. */
    data class Skip(val reason: EscalationReason) : Preflight
}

data class ModeClamp(val mode: InferenceModeName, val reason: EscalationReason)

/**
 * One route event per completed request. [appCheckProvider] is "debug" or
 * "playIntegrity"; [aiBackend] is "googleAI" or "vertexAI".
 */
data class RouteEvent(
    val requestedMode: InferenceModeName,
    val onDeviceStatus: OnDeviceStatus,
    val actualRoute: Route,
    val cloudModel: String,
    val escalationReason: EscalationReason,
    val latencyMs: Long,
    val appCheckProvider: String,
    val aiBackend: String = "googleAI",
    /** Set only for requests other than Smart Glance and Deep Verify (for example "formatMessage"). */
    val purpose: String? = null,
) {
    /** EventChannel payload; matches Dart `RouteEvent.toJson`. */
    fun toMap(): Map<String, Any> = baseMap() + (purpose?.let { mapOf("purpose" to it) } ?: emptyMap())

    private fun baseMap(): Map<String, Any> = mapOf(
        "type" to "route",
        "requestedMode" to requestedMode.name,
        "onDeviceStatus" to onDeviceStatus.name,
        "actualRoute" to actualRoute.wire,
        "cloudModel" to cloudModel,
        "escalationReason" to escalationReason.wire,
        "latencyMs" to latencyMs,
        "appCheckProvider" to appCheckProvider,
        "aiBackend" to aiBackend,
    )
}
