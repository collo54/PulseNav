package com.pulsenav.app.bridge

import androidx.fragment.app.FragmentActivity
import com.pulsenav.app.ai.AndroidAppCheckProbe
import com.pulsenav.app.ai.AndroidConnectivityProbe
import com.pulsenav.app.ai.AndroidForegroundProbe
import com.pulsenav.app.ai.HybridAiDelegate
import com.pulsenav.app.ai.HybridTactileExtractor
import com.pulsenav.app.ai.ModelEventSink
import com.pulsenav.app.ai.RealHybridModelGateway
import com.pulsenav.app.ai.RealOnDeviceAdmin
import com.pulsenav.app.ai.RouteReporter
import com.pulsenav.app.haptics.TactileReaderHaptics
import com.pulsenav.app.notifications.HandOffLauncher
import com.pulsenav.app.notifications.ReplySender
import com.pulsenav.app.vision.AlignmentEvent
import com.pulsenav.app.vision.FingerOcrAnalyzer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.view.TextureRegistry

/** Builds [PulseNavBridge] with the real camera, haptics and hybrid AI components. */
class WiredBridge(val bridge: PulseNavBridge, private val ai: HybridAiDelegate) {
    /** Foreground start: download or warm up the on-device model in the background. */
    fun onForeground() = ai.initialize()
}

object BridgeFactory {
    fun create(
        activity: FragmentActivity,
        messenger: BinaryMessenger,
        textureRegistry: TextureRegistry,
        permissions: PermissionDelegate = NoOpPermissionDelegate(),
        screen: ScreenDelegate = NoOpScreenDelegate(),
        contacts: ContactsDelegate = NoOpContactsDelegate(),
    ): WiredBridge {
        // The delegates need the bridge's emit and the bridge needs the delegates: late-bind through a holder.
        val holder = EmitHolder()
        val emit: (Map<String, Any?>) -> Unit = holder::emit

        val haptics = TactileReaderHaptics(activity)
        val camera = FingerOcrAnalyzer(
            context = activity,
            lifecycleOwner = activity,
            emit = emit,
            textureRegistry = textureRegistry,
            alignmentEnabled = { true },
            onAlignmentEvent = { event ->
                when (event) {
                    AlignmentEvent.Tick -> haptics.alignmentTick(false)
                    AlignmentEvent.Snap -> haptics.alignmentTick(true)
                    else -> {}
                }
            },
        )

        val gateway = RealHybridModelGateway()
        val admin = RealOnDeviceAdmin(
            gateway = gateway,
            modelName = { HybridAiDelegate.DEFAULT_CLOUD_MODEL },
            sink = ModelEventSink { event -> emit(event) },
        )
        val extractor = HybridTactileExtractor(
            gateway = gateway,
            onDeviceAdmin = admin,
            reporter = RouteReporter { event -> emit(event.toMap()) },
            connectivity = AndroidConnectivityProbe(activity),
            foreground = AndroidForegroundProbe(),
            appCheck = AndroidAppCheckProbe(),
            aiBackend = gateway.backendWireName,
        )
        val ai = HybridAiDelegate(
            extractor = extractor,
            roiBitmap = camera::latestRoiBitmap,
            fullFrameBitmap = camera::latestFullFrame,
            ocrTokens = camera::latestOcrTokens,
            contextCrop = camera::captureContextCrop,
            aiBackend = { gateway.backendWireName },
        )

        val bridge = PulseNavBridge(
            messenger, camera, haptics, ai, permissions, screen,
            messageSystem = AndroidMessageSystemDelegate(activity),
            replySender = ReplySender(activity),
            handOff = HandOffLauncher(activity),
            contactNumber = contacts::numberFor,
            contacts = contacts,
        )
        holder.target = bridge
        return WiredBridge(bridge, ai)
    }

    private class EmitHolder {
        @Volatile
        var target: PulseNavBridge? = null

        fun emit(event: Map<String, Any?>) {
            target?.emit(event)
        }
    }
}
