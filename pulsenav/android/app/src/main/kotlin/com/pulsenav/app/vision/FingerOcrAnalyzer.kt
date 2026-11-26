package com.pulsenav.app.vision

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.util.Size
import android.view.OrientationEventListener
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.android.gms.tasks.Tasks
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker.HandLandmarkerOptions
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.pulsenav.app.ai.OcrToken
import com.pulsenav.app.bridge.CameraDelegate
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * CameraX + MediaPipe Hand Landmarker + ML Kit OCR pipeline (Point-to-Read).
 *
 * MODEL ASSET: the Hand Landmarker needs `hand_landmarker.task`. Download it by hand from the
 * MediaPipe model page and place it at `android/app/src/main/assets/hand_landmarker.task`.
 * The binary is not committed. When it is missing, [start] returns false instead of crashing.
 *
 * Threading:
 * - The ImageAnalysis executor ([analysisExecutor]) only converts the frame, runs the landmark
 *   and OCR calls, then hands a small immutable [Observation] to [pipelineDispatcher].
 * - Alignment state, map encoding and event emission run on the single-thread [pipelineDispatcher].
 *   If it is backed up, frames are dropped instead of queued.
 * - Telemetry is throttled to at most 30 Hz.
 *
 * All emitted coordinates are normalized to 0..1 of the upright (rotation-corrected) frame.
 */
class FingerOcrAnalyzer(
    private val context: Context,
    private val lifecycleOwner: LifecycleOwner,
    private val emit: (Map<String, Any?>) -> Unit,
    private val textureRegistry: TextureRegistry? = null,
    private val alignmentEnabled: () -> Boolean = { true },
    private val tickIntervalMs: Long = 150L,
    private val onAlignmentEvent: (AlignmentEvent) -> Unit = {},
    private val symbolProvider: () -> String = { "idle" },
    private val charProvider: () -> String = { "" },
) : CameraDelegate {

    private class Observation(
        val ts: Long,
        val elapsedMs: Long,
        val finger: FingerPoint?,
        val textBox: TextBox?,
        val roi: TextBox?,
        val ocr: String,
        val frameW: Int,
        val frameH: Int,
    )

    private val lock = Any()
    private var analysisExecutor: ExecutorService? = null
    private var pipelineExecutor: ExecutorService? = null
    private var scope: CoroutineScope? = null
    private var provider: ProcessCameraProvider? = null
    private var imageAnalysis: ImageAnalysis? = null
    private var preview: Preview? = null
    private var previewProducer: TextureRegistry.SurfaceProducer? = null
    @Volatile private var previewTextureId: Long? = null
    private var orientationListener: OrientationEventListener? = null // main thread
    private var surfaceRotation = OrientationMapper.ROTATION_0 // main thread
    @Volatile private var lastPreviewInfo: Map<String, Any?>? = null
    private var landmarker: HandLandmarker? = null
    private var recognizer: TextRecognizer? = null
    private var machine: AlignmentStateMachine? = null

    @Volatile private var running = false
    @Volatile private var latestFrame: Bitmap? = null
    @Volatile private var latestRoi: Bitmap? = null
    @Volatile private var latestSnap: FrameSnap? = null
    @Volatile private var latestTokens: List<OcrToken> = emptyList()
    @Volatile private var lastAnalyzedMs = 0L
    private var lastEmitMs = 0L // pipeline thread only
    private var trackingLost = false // pipeline thread only
    private var noFingerSinceMs = -1L // pipeline thread only
    private val pending = AtomicInteger(0)

    override suspend fun start(): Boolean {
        synchronized(lock) { if (running) return true }
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) return false
        if (!modelAssetExists()) return false

        return try {
            val newLandmarker = createLandmarker() ?: return false
            val newRecognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            val cameraProvider = awaitProvider()
            if (!cameraProvider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)) {
                closeQuietly(newLandmarker, newRecognizer)
                return false
            }

            val analysisExec = Executors.newSingleThreadExecutor()
            val pipelineExec = Executors.newSingleThreadExecutor()
            val newScope = CoroutineScope(SupervisorJob() + pipelineExec.asCoroutineDispatcher())
            val analysis = ImageAnalysis.Builder()
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                .setResolutionSelector(
                    ResolutionSelector.Builder()
                        .setResolutionStrategy(
                            ResolutionStrategy(
                                Size(ANALYSIS_TARGET_W, ANALYSIS_TARGET_H),
                                ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                            )
                        )
                        .build()
                )
                .build()

            synchronized(lock) {
                landmarker = newLandmarker
                recognizer = newRecognizer
                analysisExecutor = analysisExec
                pipelineExecutor = pipelineExec
                scope = newScope
                imageAnalysis = analysis
                provider = cameraProvider
                machine = AlignmentStateMachine(tickIntervalMs, alignmentEnabled)
                pending.set(0)
                lastAnalyzedMs = 0L
                lastEmitMs = 0L
                trackingLost = false
                noFingerSinceMs = -1L
                running = true
            }
            analysis.setAnalyzer(analysisExec) { proxy -> analyze(proxy) }

            val bound = withContext(Dispatchers.Main) {
                try {
                    cameraProvider.unbindAll()
                    val previewUseCase = createPreview()
                    if (previewUseCase != null) {
                        cameraProvider.bindToLifecycle(
                            lifecycleOwner,
                            CameraSelector.DEFAULT_BACK_CAMERA,
                            analysis,
                            previewUseCase,
                        )
                    } else {
                        cameraProvider.bindToLifecycle(
                            lifecycleOwner,
                            CameraSelector.DEFAULT_BACK_CAMERA,
                            analysis,
                        )
                    }
                    startOrientationListener()
                    true
                } catch (e: Exception) {
                    logFailure("camera bind", e)
                    false
                }
            }
            if (!bound) {
                stop()
                return false
            }
            true
        } catch (e: Throwable) {
            logFailure("start", e)
            stop()
            false
        }
    }

    override fun stop() {
        val toClose: Closeables
        synchronized(lock) {
            if (!running && analysisExecutor == null && provider == null) return
            running = false
            toClose = Closeables(
                analysis = imageAnalysis,
                preview = preview,
                producer = previewProducer,
                provider = provider,
                analysisExec = analysisExecutor,
                pipelineExec = pipelineExecutor,
                scope = scope,
                landmarker = landmarker,
                recognizer = recognizer,
            )
            imageAnalysis = null
            preview = null
            previewProducer = null
            previewTextureId = null
            lastPreviewInfo = null
            provider = null
            analysisExecutor = null
            pipelineExecutor = null
            scope = null
            landmarker = null
            recognizer = null
            machine = null
            latestFrame = null
            latestRoi = null
            latestSnap = null
            latestTokens = emptyList()
        }
        try { toClose.analysis?.clearAnalyzer() } catch (_: Throwable) {}
        try { toClose.scope?.cancel() } catch (_: Throwable) {}
        try { toClose.analysisExec?.shutdownNow() } catch (_: Throwable) {}
        try { toClose.pipelineExec?.shutdownNow() } catch (_: Throwable) {}

        val unbind = Runnable {
            stopOrientationListener()
            try { toClose.provider?.unbindAll() } catch (_: Throwable) {}
            // Release the producer only after the camera stopped writing into its surface.
            try { toClose.producer?.setCallback(null) } catch (_: Throwable) {}
            try { toClose.producer?.release() } catch (_: Throwable) {}
        }
        if (Looper.myLooper() == Looper.getMainLooper()) unbind.run()
        else Handler(Looper.getMainLooper()).post(unbind)

        // Close native resources off-thread so stop() stays fast; wait for an in-flight frame first.
        Thread {
            try { toClose.analysisExec?.awaitTermination(1, TimeUnit.SECONDS) } catch (_: Throwable) {}
            closeQuietly(toClose.landmarker, toClose.recognizer)
        }.apply { isDaemon = true }.start()
    }

    /** Flutter texture id of the camera preview, or null when no preview is bound. */
    override fun previewTextureId(): Int? = previewTextureId?.toInt()

    /**
     * Builds the Preview use case and its Flutter SurfaceProducer. Main thread only.
     * Returns null (analysis still runs without a preview) when no registry is given or setup fails.
     * The buffer is about 640x480 sensor-oriented; the `"preview"` event tells Dart the upright size
     * and the clockwise rotation to apply to the texture.
     */
    private fun createPreview(): Preview? {
        val registry = textureRegistry ?: return null
        var producer: TextureRegistry.SurfaceProducer? = null
        return try {
            val p = registry.createSurfaceProducer()
            producer = p
            val useCase = Preview.Builder()
                .setResolutionSelector(
                    ResolutionSelector.Builder()
                        .setResolutionStrategy(
                            ResolutionStrategy(
                                Size(640, 480),
                                ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                            )
                        )
                        .build()
                )
                .build()
            val mainExecutor = ContextCompat.getMainExecutor(context)
            useCase.setSurfaceProvider(mainExecutor) { request ->
                try {
                    if (!running) {
                        request.willNotProvideSurface()
                    } else {
                        val res = request.resolution
                        p.setSize(res.width, res.height)
                        request.provideSurface(p.surface, mainExecutor) { }
                        // Called now and again whenever the target rotation or crop changes.
                        request.setTransformationInfoListener(mainExecutor) { info ->
                            onPreviewTransformation(res.width, res.height, info.rotationDegrees)
                        }
                    }
                } catch (_: Throwable) {
                    try { request.willNotProvideSurface() } catch (_: Throwable) {}
                }
            }
            // After the engine recreates the surface (for example after the app returned from the
            // background), rebind only the Preview so it requests the new surface.
            p.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                override fun onSurfaceAvailable() {
                    if (!running) return
                    mainExecutor.execute { rebindPreview(useCase) }
                }

                override fun onSurfaceCleanup() {}
            })
            synchronized(lock) {
                preview = useCase
                previewProducer = p
                previewTextureId = p.id()
            }
            useCase
        } catch (_: Throwable) {
            try { producer?.release() } catch (_: Throwable) {}
            null
        }
    }

    /** Last upright preview geometry, or null before the first transformation info. */
    override fun previewInfo(): Map<String, Any?>? = lastPreviewInfo

    /**
     * Records and emits the upright preview size. [bufferWidth] x [bufferHeight] is the sensor
     * buffer; a 90 or 270 degree transformation swaps them. Emits only when the value changed.
     */
    private fun onPreviewTransformation(bufferWidth: Int, bufferHeight: Int, rotation: Int) {
        if (!running) return
        val rot = OrientationMapper.normalizedRotation(rotation)
        val swap = rot == 90 || rot == 270
        val info: Map<String, Any?> = mapOf(
            "type" to "preview",
            "width" to if (swap) bufferHeight else bufferWidth,
            "height" to if (swap) bufferWidth else bufferHeight,
            "rotationDegrees" to rot,
        )
        if (info == lastPreviewInfo) return
        lastPreviewInfo = info
        try { emit(info) } catch (_: Throwable) {}
    }

    /** Main thread only. Starts the physical-orientation listener (works with the system rotation lock on). */
    private fun startOrientationListener() {
        stopOrientationListener()
        surfaceRotation = initialSurfaceRotation()
        val listener = object : OrientationEventListener(context) {
            override fun onOrientationChanged(orientation: Int) {
                if (!running) return
                val next = OrientationMapper.surfaceRotation(orientation, surfaceRotation)
                if (next == surfaceRotation) return
                surfaceRotation = next
                // Direct update on the use cases. No unbind or rebind.
                try { preview?.targetRotation = next } catch (_: Throwable) {}
                try { imageAnalysis?.targetRotation = next } catch (_: Throwable) {}
            }
        }
        orientationListener = listener
        if (listener.canDetectOrientation()) listener.enable()
    }

    private fun stopOrientationListener() {
        val l = orientationListener
        orientationListener = null
        try { l?.disable() } catch (_: Throwable) {}
    }

    @Suppress("DEPRECATION")
    private fun initialSurfaceRotation(): Int = try {
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager
        wm.defaultDisplay.rotation
    } catch (_: Throwable) {
        OrientationMapper.ROTATION_0
    }

    private fun rebindPreview(useCase: Preview) {
        val cp: ProcessCameraProvider
        synchronized(lock) {
            if (!running || preview !== useCase) return
            cp = provider ?: return
        }
        try {
            cp.unbind(useCase)
            cp.bindToLifecycle(lifecycleOwner, CameraSelector.DEFAULT_BACK_CAMERA, useCase)
        } catch (_: Throwable) {
            // Keep running without a preview rather than crash.
        }
    }

    /** Copy of the latest upright full frame for Deep Verify, or null if none yet. */
    fun latestFullFrame(): Bitmap? = copyOf(latestFrame)

    /** Copy of the latest ROI crop for Smart Glance, or null if none yet. */
    fun latestRoiBitmap(): Bitmap? = copyOf(latestRoi)

    /** Upright frame with the fingertip found in it; published as one unit so the crop matches. */
    private class FrameSnap(val frame: Bitmap, val finger: FingerPoint?)

    /**
     * Builds the one Bitmap of a Smart Glance request: the Context_Crop of the latest upright frame
     * (full frame when no fingertip was found). Returns null when there is no frame yet.
     * Safe to call from any thread; the analysis thread is not blocked.
     */
    fun captureContextCrop(): Bitmap? {
        val snap = latestSnap ?: return null
        return try {
            val frame = snap.frame
            if (frame.isRecycled) return null
            val r = CropGeometry.contextCrop(frame.width, frame.height, snap.finger?.x, snap.finger?.y)
            if (r.left == 0 && r.top == 0 && r.width == frame.width && r.height == frame.height) {
                copyOf(frame)
            } else {
                Bitmap.createBitmap(frame, r.left, r.top, r.width, r.height)
            }
        } catch (_: Throwable) {
            null
        }
    }

    /** OCR words from the latest ROI crop with their ML Kit confidences. Empty when there is none. */
    fun latestOcrTokens(): List<OcrToken> = latestTokens

    private fun copyOf(b: Bitmap?): Bitmap? = try {
        if (b == null || b.isRecycled) null else b.copy(Bitmap.Config.ARGB_8888, false)
    } catch (_: Throwable) {
        null
    }

    // ---- analysis thread ----

    private fun analyze(proxy: ImageProxy) {
        try {
            if (!running) return
            val now = SystemClock.elapsedRealtime()
            if (now - lastAnalyzedMs < MIN_FRAME_INTERVAL_MS) return // cap near 30 FPS
            lastAnalyzedMs = now

            val frame = toUprightBitmap(proxy)
            latestFrame = frame
            val w = frame.width
            val h = frame.height

            val finger = detectFingertip(frame)
            latestSnap = FrameSnap(frame, finger)
            var roi: TextBox? = null
            var textBox: TextBox? = null
            var ocr = ""
            if (finger != null) {
                val r = roiFor(finger, w, h)
                roi = r
                val crop = cropOf(frame, r)
                if (crop != null) {
                    latestRoi = crop
                    val result = recognizeIn(crop, r, finger)
                    textBox = result.first
                    ocr = result.second
                }
            }
            submit(Observation(System.currentTimeMillis(), now, finger, textBox, roi, ocr, w, h))
        } catch (_: Throwable) {
            // Never throw out of the analyzer callback.
        } finally {
            try { proxy.close() } catch (_: Throwable) {}
        }
    }

    private fun toUprightBitmap(proxy: ImageProxy): Bitmap {
        val raw = proxy.toBitmap()
        val rotation = proxy.imageInfo.rotationDegrees
        if (rotation == 0) return raw
        val m = Matrix().apply { postRotate(rotation.toFloat()) }
        return Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
    }

    /** Landmark_8 (index fingertip) in frame pixels, or null when no hand is found. */
    private fun detectFingertip(frame: Bitmap): FingerPoint? {
        val lm = landmarker ?: return null
        val result = lm.detect(BitmapImageBuilder(frame).build())
        val hand = result.landmarks().firstOrNull() ?: return null
        val tip = hand.getOrNull(INDEX_FINGER_TIP) ?: return null
        val x = tip.x() * frame.width
        val y = tip.y() * frame.height
        if (!x.isFinite() || !y.isFinite()) return null
        return FingerPoint(x.coerceIn(0f, frame.width.toFloat()), y.coerceIn(0f, frame.height.toFloat()))
    }

    /** ROI band above the fingertip, centered horizontally on it. Offsets and width scale with the frame height. */
    private fun roiFor(f: FingerPoint, w: Int, h: Int): TextBox {
        val spec = CropGeometry.scaleRoi(h)
        val half = spec.widthPx / 2f
        val left = (f.x - half).coerceIn(0f, w.toFloat())
        val right = (f.x + half).coerceIn(0f, w.toFloat())
        val top = (f.y - spec.gapFarPx).coerceIn(0f, h.toFloat())
        val bottom = (f.y - spec.gapNearPx).coerceIn(0f, h.toFloat())
        return TextBox(left, top, right, bottom)
    }

    private fun cropOf(frame: Bitmap, r: TextBox): Bitmap? {
        val x = r.left.toInt()
        val y = r.top.toInt()
        val cw = (r.right - r.left).toInt()
        val ch = (r.bottom - r.top).toInt()
        if (cw < 2 || ch < 2 || x + cw > frame.width || y + ch > frame.height) return null
        return Bitmap.createBitmap(frame, x, y, cw, ch)
    }

    /** Runs OCR inside the ROI crop. Returns the nearest line box (frame pixels) and the ROI text. */
    private fun recognizeIn(crop: Bitmap, roi: TextBox, finger: FingerPoint): Pair<TextBox?, String> {
        val rec = recognizer ?: return Pair(null, "")
        val text = Tasks.await(rec.process(InputImage.fromBitmap(crop, 0)), OCR_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        val lines = text.textBlocks.flatMap { it.lines }
        var best: TextBox? = null
        var bestDist = Float.MAX_VALUE
        for (line in lines) {
            val bb = line.boundingBox ?: continue
            val box = TextBox(roi.left + bb.left, roi.top + bb.top, roi.left + bb.right, roi.top + bb.bottom)
            val dx = maxOf(box.left - finger.x, 0f, finger.x - box.right)
            val dy = maxOf(box.top - finger.y, 0f, finger.y - box.bottom)
            val d = dx * dx + dy * dy
            if (d < bestDist) {
                bestDist = d
                best = box
            }
        }
        latestTokens = lines.flatMap { it.elements }
            .filter { it.text.isNotBlank() }
            .map { OcrToken(it.text, it.confidence.coerceIn(0f, 1f)) }
        val snippet = lines.joinToString(" ") { it.text }.trim().take(MAX_OCR_CHARS)
        return Pair(best, snippet)
    }

    private fun submit(obs: Observation) {
        val s = scope ?: return
        if (pending.incrementAndGet() > MAX_PENDING) {
            pending.decrementAndGet() // drop instead of queueing
            return
        }
        try {
            s.launch {
                try {
                    process(obs)
                } catch (_: Throwable) {
                } finally {
                    pending.decrementAndGet()
                }
            }
        } catch (_: Throwable) {
            pending.decrementAndGet()
        }
    }

    // ---- pipeline thread ----

    private fun process(obs: Observation) {
        if (!running) return
        val sm = machine ?: return
        val events = sm.onObservation(obs.elapsedMs, obs.finger, obs.textBox)
        for (e in events) {
            if (e is AlignmentEvent.TrackingLost) trackingLost = true
            try { onAlignmentEvent(e) } catch (_: Throwable) {}
        }

        val finger = obs.finger
        if (finger != null) {
            trackingLost = false
            noFingerSinceMs = -1L
        } else {
            // A hand that was never seen is also "lost" once the grace period passes.
            if (noFingerSinceMs < 0) noFingerSinceMs = obs.elapsedMs
            if (obs.elapsedMs - noFingerSinceMs > AlignmentStateMachine.TRACKING_LOST_MS) trackingLost = true
            if (!trackingLost) return
        }
        if (obs.elapsedMs - lastEmitMs < MIN_EMIT_INTERVAL_MS) return
        lastEmitMs = obs.elapsedMs
        val roi = obs.roi ?: TextBox(0f, 0f, 0f, 0f)
        val w = obs.frameW.toFloat()
        val h = obs.frameH.toFloat()
        val payload: Map<String, Any?> = if (finger == null) mapOf(
            "type" to "frame",
            "tracking" to false,
            "fingerX" to 0.0,
            "fingerY" to 0.0,
            "roi" to mapOf("left" to 0.0, "top" to 0.0, "right" to 0.0, "bottom" to 0.0),
            "ocr" to "",
            "alignment" to "none",
            "symbol" to symbolProvider(),
            "char" to charProvider(),
            "ts" to obs.ts,
        ) else mapOf(
            "type" to "frame",
            "tracking" to true,
            "fingerX" to norm(finger.x, w),
            "fingerY" to norm(finger.y, h),
            "roi" to mapOf(
                "left" to norm(roi.left, w),
                "top" to norm(roi.top, h),
                "right" to norm(roi.right, w),
                "bottom" to norm(roi.bottom, h),
            ),
            "ocr" to obs.ocr,
            "alignment" to alignmentOf(finger, obs.textBox),
            "symbol" to symbolProvider(),
            "char" to charProvider(),
            "ts" to obs.ts,
        )
        if (running) {
            try { emit(payload) } catch (_: Throwable) {}
        }
    }

    private fun alignmentOf(f: FingerPoint, b: TextBox?): String {
        if (b == null || !alignmentEnabled()) return "none"
        val dx = maxOf(b.left - f.x, 0f, f.x - b.right)
        val dy = maxOf(b.top - f.y, 0f, f.y - b.bottom)
        if (Math.sqrt((dx * dx + dy * dy).toDouble()) > AlignmentStateMachine.NEAR_PX) return "none"
        val locked = f.x >= b.left && f.x <= b.right &&
            f.y >= b.top && f.y <= b.bottom + AlignmentStateMachine.LOCK_BAND_PX
        return if (locked) "locked" else "near"
    }

    private fun norm(v: Float, size: Float): Double =
        if (size <= 0f) 0.0 else (v / size).toDouble().coerceIn(0.0, 1.0)

    // ---- setup helpers ----

    private fun modelAssetExists(): Boolean = try {
        context.assets.open(MODEL_ASSET).close()
        true
    } catch (_: Throwable) {
        false
    }

    private fun createLandmarker(): HandLandmarker? = try {
        val base = BaseOptions.builder().setModelAssetPath(MODEL_ASSET).build()
        val options = HandLandmarkerOptions.builder()
            .setBaseOptions(base)
            .setRunningMode(RunningMode.IMAGE)
            .setNumHands(1)
            .build()
        HandLandmarker.createFromOptions(context, options)
    } catch (e: Throwable) {
        logFailure("createLandmarker", e)
        null
    }

    /** One diagnostic line: step, throwable class and message only. */
    private fun logFailure(step: String, e: Throwable) {
        try {
            Log.w("PulseNavVision", "$step failed: ${e.javaClass.name}: ${e.message}")
            var c = e.cause
            var depth = 0
            while (c != null && depth < 4) {
                Log.w("PulseNavVision", "$step caused by: ${c.javaClass.name}: ${c.message}")
                c = c.cause
                depth++
            }
        } catch (_: Throwable) {}
    }

    private suspend fun awaitProvider(): ProcessCameraProvider =
        suspendCancellableCoroutine { cont ->
            val future = ProcessCameraProvider.getInstance(context)
            future.addListener(
                {
                    try {
                        cont.resume(future.get())
                    } catch (e: Throwable) {
                        cont.resumeWithException(e)
                    }
                },
                ContextCompat.getMainExecutor(context),
            )
        }

    private fun closeQuietly(l: HandLandmarker?, r: TextRecognizer?) {
        try { l?.close() } catch (_: Throwable) {}
        try { r?.close() } catch (_: Throwable) {}
    }

    private class Closeables(
        val analysis: ImageAnalysis?,
        val preview: Preview?,
        val producer: TextureRegistry.SurfaceProducer?,
        val provider: ProcessCameraProvider?,
        val analysisExec: ExecutorService?,
        val pipelineExec: ExecutorService?,
        val scope: CoroutineScope?,
        val landmarker: HandLandmarker?,
        val recognizer: TextRecognizer?,
    )

    companion object {
        const val MODEL_ASSET = "hand_landmarker.task"
        private const val INDEX_FINGER_TIP = 8
        // About 1280x720; CameraX picks the closest supported size.
        private const val ANALYSIS_TARGET_W = 1280
        private const val ANALYSIS_TARGET_H = 720
        private const val MIN_FRAME_INTERVAL_MS = 33L // about 30 FPS
        private const val MIN_EMIT_INTERVAL_MS = 34L // at most 30 Hz
        private const val MAX_PENDING = 2
        private const val OCR_TIMEOUT_MS = 500L
        private const val MAX_OCR_CHARS = 64
    }
}
