package com.pulsenav.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.view.KeyEvent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import com.pulsenav.app.bridge.BridgeFactory
import com.pulsenav.app.bridge.CameraPermissionCoordinator
import com.pulsenav.app.bridge.PermissionDelegate
import com.pulsenav.app.bridge.PulseNavBridge
import com.pulsenav.app.bridge.WiredBridge
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private var wired: WiredBridge? = null
    private val bridge: PulseNavBridge? get() = wired?.bridge

    // Registered during construction, which is before the activity is STARTED as the API requires.
    private val permissionLauncher: ActivityResultLauncher<String> =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            cameraPermission.onResult(granted)
        }

    private val cameraPermission = CameraPermissionCoordinator(
        isGranted = {
            ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
                PackageManager.PERMISSION_GRANTED
        },
        shouldShowRationale = {
            ActivityCompat.shouldShowRequestPermissionRationale(this, Manifest.permission.CAMERA)
        },
        isReady = { lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) && !isFinishing },
        launch = { permissionLauncher.launch(Manifest.permission.CAMERA) },
    )

    private val permissionDelegate = object : PermissionDelegate {
        override fun requestCameraPermission(onResult: (String) -> Unit) = cameraPermission.request(onResult)

        override fun openAppSettings(): Boolean = try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge?.dispose()
        wired = BridgeFactory.create(this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer, permissionDelegate)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bridge?.dispose()
        wired = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean =
        if (bridge?.handleVolumeKey(keyCode) == true) true else super.onKeyDown(keyCode, event)

    override fun onStart() {
        super.onStart()
        // Starts the on-device model download or warm-up on a background coroutine.
        wired?.onForeground()
    }

    override fun onPause() {
        bridge?.shutdownHardware()
        super.onPause()
    }

    override fun onDestroy() {
        cameraPermission.drain(CameraPermissionCoordinator.DENIED)
        bridge?.shutdownHardware()
        super.onDestroy()
    }
}
