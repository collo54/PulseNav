package com.pulsenav.app.ai

import android.graphics.Bitmap
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.pulsenav.app.bridge.AiDelegate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import java.util.concurrent.TimeUnit

/** Full text and word tokens that ML Kit found in one Bitmap. */
data class RecognizedText(val text: String, val tokens: List<OcrToken>)

/**
 * [AiDelegate] over [HybridTactileExtractor]. Inference runs in an own scope on `Dispatchers.Default`
 * so [cancelAll] can stop it. At most one Bitmap is held per request: the Context_Crop for Smart Glance
 * (ML Kit runs over that same Bitmap at request time), the full frame for Deep Verify. The Spell ROI
 * Bitmap is only the fallback when no Context_Crop exists yet.
 */
class HybridAiDelegate(
    private val extractor: HybridTactileExtractor,
    private val roiBitmap: () -> Bitmap?,
    private val fullFrameBitmap: () -> Bitmap?,
    private val ocrTokens: () -> List<OcrToken>,
    private val aiBackend: () -> String = { AiBackendSelector.GOOGLE_AI },
    private val contextCrop: () -> Bitmap? = { null },
    private val recognizeText: suspend (Bitmap) -> RecognizedText = { MlKitRequestOcr.recognize(it) },
    /** Current `enable_cloud_fallback` value. When false, Format_Requests run `ONLY_ON_DEVICE`. */
    private val cloudFallbackEnabled: () -> Boolean = { true },
) : AiDelegate {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    @Volatile
    var readingMode: String = "glance"
        private set

    /** Foreground start: download or warm up the on-device model. Runs off the main thread and never throws. */
    fun initialize() {
        scope.launch { extractor.initialize(defaultOptions()) }
    }

    override suspend fun runSmartGlance(args: Map<String, Any?>): Map<String, Any?> {
        val opts = parseOptions(args)
        var tokens = ocrTokens()
        var snippet = ""
        val job = scope.async {
            val image: Bitmap?
            if (opts.deepVerify) {
                image = fullFrameBitmap()
            } else {
                val crop = contextCrop()
                if (crop != null) {
                    image = crop
                    // Request-time OCR over the same Bitmap, off the analysis thread.
                    val rec = try {
                        recognizeText(crop)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        null
                    }
                    if (rec != null) {
                        tokens = rec.tokens
                        snippet = rec.text.take(MAX_RAW_OCR_CHARS)
                    }
                } else {
                    image = roiBitmap()
                }
            }
            extractor.extract(image, tokens, opts)
        }
        return try {
            job.await().toMap(aiBackend()) + ("rawOcrSnippet" to snippet)
        } catch (e: CancellationException) {
            // cancelAll() cancelled the request but the caller is still active: answer with the fallback.
            currentCoroutineContext().ensureActive()
            DeterministicFallback.from(tokens).copy(inferenceMode = opts.inferenceMode).toMap(aiBackend()) +
                ("rawOcrSnippet" to snippet)
        }
    }

    override suspend fun formatMessage(text: String, cloudModel: String, inferenceMode: String): FormatResult {
        val mode = if (!cloudFallbackEnabled()) {
            InferenceModeName.ONLY_ON_DEVICE
        } else {
            modeOf(inferenceMode) ?: InferenceModeName.PREFER_ON_DEVICE
        }
        // Run in the own scope so cancelAll() stops it; the caller's cancellation propagates through await().
        return scope.async { extractor.formatMessage(text, cloudModel, mode) }.await()
    }

    override suspend fun summarizeMessage(body: String, cloudModel: String, inferenceMode: String): FormatResult {
        val mode = if (!cloudFallbackEnabled()) {
            InferenceModeName.ONLY_ON_DEVICE
        } else {
            modeOf(inferenceMode) ?: InferenceModeName.PREFER_ON_DEVICE
        }
        return scope.async { extractor.summarizeMessage(body, cloudModel, mode) }.await()
    }

    override fun setReadingMode(mode: String) {
        readingMode = mode
    }

    override fun cancelAll() {
        scope.coroutineContext.cancelChildren()
    }

    companion object {
        const val MAX_RAW_OCR_CHARS = 500
        const val DEFAULT_CLOUD_MODEL = "gemini-3.8-flash"
        const val DEFAULT_DEEP_VERIFY_MODEL = "gemini-4-hydrogen"
        const val DEFAULT_MAX_WORDS = 12

        fun defaultOptions(): ExtractorOptions = ExtractorOptions(
            maxWords = DEFAULT_MAX_WORDS,
            cloudFallbackEnabled = true,
            cloudModel = DEFAULT_CLOUD_MODEL,
            inferenceMode = InferenceModeName.PREFER_ON_DEVICE,
        )

        /** Parses validated `runSmartGlance` arguments. Release builds ignore the override inside the extractor. */
        fun parseOptions(args: Map<String, Any?>): ExtractorOptions {
            val deep = args["deepVerify"] as? Boolean ?: false
            val model = (args["cloudModel"] as? String)?.takeIf { it.isNotBlank() }
                ?: if (deep) DEFAULT_DEEP_VERIFY_MODEL else DEFAULT_CLOUD_MODEL
            val mode = modeOf(args["inferenceMode"]) ?: InferenceModeName.PREFER_ON_DEVICE
            return ExtractorOptions(
                maxWords = (args["maxWords"] as? Number)?.toInt() ?: DEFAULT_MAX_WORDS,
                cloudFallbackEnabled = args["useCloudFallback"] as? Boolean ?: true,
                cloudModel = model,
                inferenceMode = if (deep) InferenceModeName.PREFER_IN_CLOUD else mode,
                deepVerify = deep,
                inferenceModeOverride = modeOf(args["inferenceModeOverride"]),
            )
        }

        private fun modeOf(v: Any?): InferenceModeName? =
            (v as? String)?.let { name -> InferenceModeName.values().firstOrNull { it.name == name } }
    }
}

/** ML Kit Text Recognition v2 (Latin) over one Bitmap, at request time. Blocks: call off the main and analysis threads. */
object MlKitRequestOcr {
    private const val TIMEOUT_MS = 3000L
    private val recognizer: TextRecognizer by lazy {
        TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    }

    fun recognize(bitmap: Bitmap): RecognizedText {
        val text = Tasks.await(recognizer.process(InputImage.fromBitmap(bitmap, 0)), TIMEOUT_MS, TimeUnit.MILLISECONDS)
        val lines = text.textBlocks.flatMap { it.lines }
        val tokens = lines.flatMap { it.elements }
            .filter { it.text.isNotBlank() }
            .map { OcrToken(it.text, it.confidence.coerceIn(0f, 1f)) }
        return RecognizedText(lines.joinToString(" ") { it.text }.trim(), tokens)
    }
}
