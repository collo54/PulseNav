package com.pulsenav.app.ai

/** Same values as [Route]. */
typealias InferenceSource = Route

data class OcrToken(val text: String, val confidence: Float)

/** deepVerify == true: cloudModel holds deep_verify_model and inferenceMode is PREFER_IN_CLOUD. */
data class ExtractorOptions(
    val maxWords: Int,
    val cloudFallbackEnabled: Boolean,
    val cloudModel: String,
    val inferenceMode: InferenceModeName,
    val deepVerify: Boolean = false,
    /** Debug-only override for the next Smart Glance request; ignored in release builds and for Deep Verify. */
    val inferenceModeOverride: InferenceModeName? = null,
)

data class ExtractionResult(
    val distilledText: String,
    val category: String,
    val confidence: Double,
    val inferenceSource: InferenceSource,
    val modelId: String,
    val latencyMs: Long,
    val inferenceMode: InferenceModeName,
    val onDeviceStatus: OnDeviceStatus,
    val escalationReason: EscalationReason,
    val wasOffline: Boolean = false,
) {
    /** Reply map for `runSmartGlance`; field names match `lib/datamodels/tactile_read_result.dart`. */
    fun toMap(aiBackend: String = AiBackendSelector.GOOGLE_AI): Map<String, Any> = mapOf(
        "text" to distilledText,
        "distilledText" to distilledText,
        "category" to category,
        "confidence" to confidence,
        "inferenceSource" to inferenceSource.wire,
        "modelId" to modelId,
        "inferenceMode" to inferenceMode.name,
        "onDeviceStatus" to onDeviceStatus.name,
        "escalationReason" to escalationReason.wire,
        "latencyMs" to latencyMs,
        "wasOffline" to wasOffline,
        "aiBackend" to aiBackend,
    )
}
