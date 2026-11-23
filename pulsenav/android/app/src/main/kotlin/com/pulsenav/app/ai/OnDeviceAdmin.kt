package com.pulsenav.app.ai

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.google.firebase.ai.DownloadStatus
import com.google.firebase.appcheck.FirebaseAppCheck
import com.google.firebase.ai.type.PublicPreviewAPI
import com.pulsenav.app.AppCheckFactoryProvider
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume
import com.google.firebase.ai.OnDeviceModelStatus as SdkStatus

/**
 * Wraps the SDK's on-device model administration. Status reporting only: nothing here picks a model
 * or a route from the status value.
 */
interface OnDeviceAdmin {
    suspend fun checkStatus(): OnDeviceStatus

    /** Downloads the on-device model, reporting each state as a "model" event. Returns the final status. */
    suspend fun download(): OnDeviceStatus

    /** Loads the on-device model for [modelName] into memory. Failures are swallowed. */
    suspend fun warmUp(modelName: String)
}

/** Receives "model" EventChannel payloads (see [ModelEvent]). */
fun interface ModelEventSink {
    fun emit(event: Map<String, Any>)
}

/** Builds the `{"type":"model", ...}` EventChannel payload. */
object ModelEvent {
    const val DOWNLOAD_NONE = "none"
    const val DOWNLOAD_STARTED = "downloadStarted"
    const val DOWNLOAD_IN_PROGRESS = "downloadInProgress"
    const val DOWNLOAD_COMPLETED = "downloadCompleted"
    const val DOWNLOAD_FAILED = "downloadFailed"

    fun build(status: OnDeviceStatus, download: String, bytesDownloaded: Long): Map<String, Any> = mapOf(
        "type" to "model",
        "status" to status.name,
        "download" to download,
        "bytesDownloaded" to bytesDownloaded.coerceIn(0L, Int.MAX_VALUE.toLong()).toInt(),
    )
}

@OptIn(PublicPreviewAPI::class)
class RealOnDeviceAdmin(
    private val gateway: RealHybridModelGateway,
    private val modelName: () -> String,
    private val sink: ModelEventSink,
) : OnDeviceAdmin {

    override suspend fun checkStatus(): OnDeviceStatus {
        val status = try {
            map(gateway.onDeviceExtension(modelName()).checkStatus())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.d(TAG, "checkStatus failed: ${e.javaClass.simpleName}")
            OnDeviceStatus.UNAVAILABLE
        }
        sink.emit(ModelEvent.build(status, ModelEvent.DOWNLOAD_NONE, 0))
        return status
    }

    override suspend fun download(): OnDeviceStatus {
        var bytes = 0L
        try {
            gateway.onDeviceExtension(modelName()).download().collect { state ->
                val (name, status) = when (state) {
                    is DownloadStatus.DownloadStarted -> ModelEvent.DOWNLOAD_STARTED to OnDeviceStatus.DOWNLOADING
                    is DownloadStatus.DownloadInProgress -> {
                        bytes = state.totalBytesDownloaded
                        ModelEvent.DOWNLOAD_IN_PROGRESS to OnDeviceStatus.DOWNLOADING
                    }
                    is DownloadStatus.DownloadCompleted -> ModelEvent.DOWNLOAD_COMPLETED to OnDeviceStatus.AVAILABLE
                    is DownloadStatus.DownloadFailed -> ModelEvent.DOWNLOAD_FAILED to OnDeviceStatus.UNAVAILABLE
                    else -> return@collect
                }
                sink.emit(ModelEvent.build(status, name, bytes))
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.d(TAG, "download failed: ${e.javaClass.simpleName}")
            sink.emit(ModelEvent.build(OnDeviceStatus.UNAVAILABLE, ModelEvent.DOWNLOAD_FAILED, bytes))
        }
        return checkStatus()
    }

    override suspend fun warmUp(modelName: String) {
        try {
            gateway.warmUp(modelName)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.d(TAG, "warmUp failed: ${e.javaClass.simpleName}")
        }
    }

    private fun map(s: SdkStatus): OnDeviceStatus = when (s) {
        SdkStatus.AVAILABLE -> OnDeviceStatus.AVAILABLE
        SdkStatus.DOWNLOADABLE -> OnDeviceStatus.DOWNLOADABLE
        SdkStatus.DOWNLOADING -> OnDeviceStatus.DOWNLOADING
        else -> OnDeviceStatus.UNAVAILABLE
    }

    private companion object {
        const val TAG = "PulseNavHybrid"
    }
}

interface ConnectivityProbe {
    fun isOnline(): Boolean
}

interface ForegroundProbe {
    fun isForeground(): Boolean
}

interface AppCheckProbe {
    /** "debug" or "playIntegrity", from the build-type source set. */
    val providerName: String

    /** True when an App Check token can be obtained right now. */
    suspend fun tokenOk(): Boolean
}

class AndroidConnectivityProbe(context: Context) : ConnectivityProbe {
    private val manager = context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    override fun isOnline(): Boolean {
        val caps = manager.getNetworkCapabilities(manager.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }
}

/**
 * Foreground means the process lifecycle is at least STARTED (requirement 6.52). A
 * [DefaultLifecycleObserver] on [ProcessLifecycleOwner] updates a volatile flag; the observer is
 * registered on the main thread.
 */
class AndroidForegroundProbe : ForegroundProbe {
    @Volatile
    private var foreground = false

    private val observer = object : DefaultLifecycleObserver {
        override fun onStart(owner: LifecycleOwner) { foreground = true }
        override fun onStop(owner: LifecycleOwner) { foreground = false }
    }

    init {
        val register = {
            val lifecycle = ProcessLifecycleOwner.get().lifecycle
            foreground = lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
            lifecycle.addObserver(observer)
        }
        if (Looper.myLooper() == Looper.getMainLooper()) register() else Handler(Looper.getMainLooper()).post(register)
    }

    override fun isForeground(): Boolean = foreground
}

class AndroidAppCheckProbe : AppCheckProbe {
    override val providerName: String = AppCheckFactoryProvider.NAME

    override suspend fun tokenOk(): Boolean = try {
        suspendCancellableCoroutine { cont ->
            FirebaseAppCheck.getInstance().getToken(false)
                .addOnCompleteListener { task -> if (cont.isActive) cont.resume(task.isSuccessful) }
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        false
    }
}
