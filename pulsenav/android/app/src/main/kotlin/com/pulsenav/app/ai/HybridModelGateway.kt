package com.pulsenav.app.ai

import android.graphics.Bitmap
import android.util.Log
import com.google.firebase.Firebase
import com.google.firebase.ai.InferenceMode
import com.google.firebase.ai.InferenceSource
import com.google.firebase.ai.OnDeviceConfig
import com.google.firebase.ai.OnDeviceExtension
import com.google.firebase.ai.ai
import com.google.firebase.ai.type.GenerativeBackend
import com.google.firebase.ai.type.PublicPreviewAPI
import com.google.firebase.ai.type.Schema
import com.google.firebase.ai.type.content
import com.google.firebase.ai.type.ThinkingLevel
import com.google.firebase.ai.type.thinkingConfig
import com.google.firebase.ai.type.generationConfig
import com.pulsenav.app.BuildConfig

/** Thin wrapper over the SDK. The only class that touches GenerativeModel and reads the route from the response. */
interface HybridModelGateway {
    suspend fun generate(
        modelName: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        prompt: String,
        image: Bitmap?,
        thinking: ThinkingVariant = ThinkingVariant.Configured,
    ): GatewayResponse
}

/** Explicit request purpose (requirement 6.53). The gateway never infers it from the mode. */
enum class RequestPurpose { SmartGlance, DeepVerify, FormatMessage, SummarizeMessage }

/**
 * Model cache key (requirements 6.54, 6.60): a Smart Glance and a Deep Verify request never share a model, and the
 * no-thinking retry model never replaces the configured one.
 */
data class ModelCacheKey(val modelName: String, val mode: InferenceModeName, val purpose: RequestPurpose, val thinking: ThinkingVariant = ThinkingVariant.Configured)

/**
 * Cache of built models keyed by [ModelCacheKey]. Each purpose keeps one configured model name; when a
 * purpose is used with a new name, the entries of its old name (for that purpose) are dropped.
 */
class ModelCache<T> {
    private val lock = Any()
    private val models = HashMap<ModelCacheKey, T>()
    private val lastNameByPurpose = HashMap<RequestPurpose, String>()

    fun getOrBuild(key: ModelCacheKey, build: () -> T): T = synchronized(lock) {
        val previous = lastNameByPurpose.put(key.purpose, key.modelName)
        if (previous != null && previous != key.modelName) {
            models.keys.removeAll { it.modelName == previous && it.purpose == key.purpose }
        }
        models.getOrPut(key, build)
    }

    val size: Int get() = synchronized(lock) { models.size }
}

/** [route] is read from the SDK response, never inferred from the requested mode. */
data class GatewayResponse(val json: String?, val route: Route)

/**
 * Real gateway over Firebase AI Logic hybrid inference (firebase-ai 18.2.0).
 * Single-shot `generateContent` only: no chat, tools, Live API, templates or `countTokens`.
 *
 * Models are cached by `(modelName, mode, purpose, thinkingVariant)` in a [ModelCache]. The caller passes the purpose,
 * which selects the thinking budget and output cap through [ThinkingPolicy]; it is never inferred from the mode.
 */
@OptIn(PublicPreviewAPI::class)
class RealHybridModelGateway(
    private val backendValue: String = BuildConfig.AI_BACKEND,
) : HybridModelGateway {

    private val models = ModelCache<com.google.firebase.ai.GenerativeModel>()
    private var backendLogged = false

    /** Wire name of the backend in use ("googleAI" or "vertexAI"), for route events. */
    val backendWireName: String
        get() = AiBackendSelector.wireName(AiBackendSelector.resolve(backendValue))

    override suspend fun generate(
        modelName: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        prompt: String,
        image: Bitmap?,
        thinking: ThinkingVariant,
    ): GatewayResponse {
        val model = modelFor(modelName, mode, purpose, thinking)
        val spec = specFor(purpose, modelName, thinking)
        Log.i(
            TAG,
            "gateway model path used model=${modelName.take(100)} mode=${mode.name} purpose=${purpose.name} backend=$backendWireName " +
                "thinking=${ThinkingPolicy.describe(spec.thinking)} variant=${thinking.wire} maxOutputTokens=${spec.maxOutputTokens}",
        )
        val request = content {
            if (image != null) image(image)
            text(prompt)
        }
        val response = model.generateContent(request)
        val route = when (response.inferenceSource) {
            InferenceSource.ON_DEVICE -> Route.OnDevice
            else -> Route.InCloud
        }
        return GatewayResponse(json = response.text, route = route)
    }

    /** Runs the on-device warm-up on the cached model for [modelName] with `PREFER_ON_DEVICE`. */
    suspend fun warmUp(modelName: String) {
        onDeviceExtension(modelName).warmUp()
    }

    /** The SDK's on-device admin handle (status, download, warm-up) for the PREFER_ON_DEVICE model of [modelName]. */
    fun onDeviceExtension(modelName: String): OnDeviceExtension =
        checkNotNull(modelFor(modelName, InferenceModeName.PREFER_ON_DEVICE, RequestPurpose.SmartGlance).onDeviceExtension) { "on-device extension unavailable" }

    private fun specFor(purpose: RequestPurpose, modelName: String, thinking: ThinkingVariant): ThinkingSpec {
        val spec = ThinkingPolicy.forRequest(purpose, modelName)
        return if (thinking == ThinkingVariant.None) spec.withoutThinking() else spec
    }

    private fun modelFor(
        modelName: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        thinking: ThinkingVariant = ThinkingVariant.Configured,
    ): com.google.firebase.ai.GenerativeModel =
        models.getOrBuild(ModelCacheKey(modelName, mode, purpose, thinking)) { build(modelName, mode, purpose, thinking) }

    private fun build(
        modelName: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        thinking: ThinkingVariant,
    ): com.google.firebase.ai.GenerativeModel {
        if (!backendLogged) {
            backendLogged = true
            if (!AiBackendSelector.isRecognized(backendValue)) {
                Log.d(TAG, "aiBackend value rejected: \"$backendValue\", using googleAI")
            }
        }
        val backend = when (AiBackendSelector.resolve(backendValue)) {
            AiBackend.GoogleAI -> GenerativeBackend.googleAI()
            // firebase-ai 18.2.0 renamed the Vertex AI Gemini API backend factory to agentPlatform().
            AiBackend.VertexAI -> GenerativeBackend.agentPlatform()
        }
        return Firebase.ai(backend = backend).generativeModel(
            modelName = modelName,
            generationConfig = generationConfig {
                temperature = 0.1f
                val spec = specFor(purpose, modelName, thinking)
                maxOutputTokens = if (purpose == RequestPurpose.SummarizeMessage) {
                    minOf(spec.maxOutputTokens, SummaryPrompt.MAX_OUTPUT_TOKENS)
                } else {
                    spec.maxOutputTokens
                }
                if (purpose != RequestPurpose.FormatMessage && purpose != RequestPurpose.SummarizeMessage) {
                    responseMimeType = "application/json"
                    responseSchema = extractionSchema()
                }
                spec.thinking?.let { t ->
                    thinkingConfig = thinkingConfig {
                        when (t) {
                            is ThinkingSetting.Budget -> thinkingBudget = t.tokens
                            is ThinkingSetting.Level -> thinkingLevel = when (t.name) {
                                ThinkingLevelName.MINIMAL -> ThinkingLevel.MINIMAL
                            }
                        }
                    }
                }
            },
            onDeviceConfig = OnDeviceConfig(mode = sdkMode(mode)),
        )
    }

    private fun sdkMode(mode: InferenceModeName): InferenceMode = when (mode) {
        InferenceModeName.PREFER_ON_DEVICE -> InferenceMode.PREFER_ON_DEVICE
        InferenceModeName.ONLY_ON_DEVICE -> InferenceMode.ONLY_ON_DEVICE
        InferenceModeName.PREFER_IN_CLOUD -> InferenceMode.PREFER_IN_CLOUD
        InferenceModeName.ONLY_IN_CLOUD -> InferenceMode.ONLY_IN_CLOUD
    }

    private fun extractionSchema(): Schema = Schema.obj(
        properties = mapOf(
            ExtractionSchema.FIELD_DISTILLED_TEXT to Schema.string(),
            ExtractionSchema.FIELD_CATEGORY to Schema.enumeration(ExtractionSchema.CATEGORIES),
            ExtractionSchema.FIELD_CONFIDENCE to Schema.double(
                minimum = ExtractionSchema.MIN_CONFIDENCE,
                maximum = ExtractionSchema.MAX_CONFIDENCE,
            ),
        ),
    )

    private companion object {
        const val TAG = "PulseNavHybrid"
    }
}
