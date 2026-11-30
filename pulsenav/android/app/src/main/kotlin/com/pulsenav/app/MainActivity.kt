package com.pulsenav.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.view.KeyEvent
import android.view.WindowManager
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
import com.pulsenav.app.bridge.ScreenDelegate
import com.pulsenav.app.bridge.AndroidContactsDelegate
import com.pulsenav.app.bridge.WiredBridge
import com.pulsenav.app.notifications.ContactPermissionCoordinator
import com.pulsenav.app.notifications.PendingPickCoordinator
import com.pulsenav.app.notifications.PickOutcome
import com.pulsenav.app.notifications.PickPhoneContract
import com.pulsenav.app.notifications.RecipientTokenStore
import com.pulsenav.app.notifications.readPickedContact
import java.util.concurrent.Executors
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

    private val contactPermissionLauncher: ActivityResultLauncher<String> =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            contactPermission.onResult(granted)
        }

    private val contactPickLauncher: ActivityResultLauncher<Unit?> =
        registerForActivityResult(PickPhoneContract()) { uri -> contactPicker.onResult(uri) }

    private val contactPermission = ContactPermissionCoordinator(
        isGranted = {
            ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CONTACTS) ==
                PackageManager.PERMISSION_GRANTED
        },
        shouldShowRationale = {
            ActivityCompat.shouldShowRequestPermissionRationale(this, Manifest.permission.READ_CONTACTS)
        },
        isReady = { lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) && !isFinishing },
        launch = { contactPermissionLauncher.launch(Manifest.permission.READ_CONTACTS) },
        wasAsked = { getSharedPreferences("contact_permission", MODE_PRIVATE).getBoolean("asked", false) },
        markAsked = { getSharedPreferences("contact_permission", MODE_PRIVATE).edit().putBoolean("asked", true).apply() },
    )

    private val recipientTokens = RecipientTokenStore()
    private val pickExecutor = Executors.newSingleThreadExecutor()

    private val contactPicker = PendingPickCoordinator<Uri>(
        isReady = { lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) && !isFinishing },
        launch = { contactPickLauncher.launch(null) },
        resolve = { uri -> readPickedContact(contentResolver, uri) },
        tokens = recipientTokens,
        background = { task -> pickExecutor.execute(task) },
    )

    private val contactsDelegate = AndroidContactsDelegate(
        resolver = { contentResolver },
        granted = {
            ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CONTACTS) ==
                PackageManager.PERMISSION_GRANTED
        },
        permission = contactPermission,
        picker = contactPicker,
        pickTokens = recipientTokens,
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

    // Runs on the main thread (method channel calls arrive there).
    private val screenDelegate = object : ScreenDelegate {
        override fun setKeepScreenOn(on: Boolean) {
            if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }

        override fun setGestureExclusionRects(rects: List<IntArray>) {
            if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.Q) return
            androidx.core.view.ViewCompat.setSystemGestureExclusionRects(
                window.decorView,
                rects.map { android.graphics.Rect(it[0], it[1], it[2], it[3]) },
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge?.dispose()
        wired = BridgeFactory.create(this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer, permissionDelegate, screenDelegate, contactsDelegate)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bridge?.dispose()
        wired = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // Volume keys: consumed (no system popup) only while Live Reader has them active; otherwise the
    // system handles them. Both key-down and key-up are consumed so no stray volume change happens.
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean =
        if (bridge?.handleVolumeKey(keyCode, event) == true) true else super.onKeyDown(keyCode, event)

    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean =
        if (bridge?.handleVolumeKey(keyCode, event) == true) true else super.onKeyUp(keyCode, event)

    override fun onStart() {
        super.onStart()
        // Starts the on-device model download or warm-up on a background coroutine.
        wired?.onForeground()
    }

    override fun onResume() {
        super.onResume()
        // Clears the pending hand-off flag; Dart plays handoffReturned() from its own lifecycle callback.
        bridge?.onActivityResumed()
    }

    override fun onPause() {
        bridge?.shutdownHardware()
        super.onPause()
    }

    override fun onDestroy() {
        cameraPermission.drain(CameraPermissionCoordinator.DENIED)
        contactPermission.drain(ContactPermissionCoordinator.DENIED)
        contactPicker.drain(PickOutcome.Cancelled)
        contactsDelegate.clearList()
        recipientTokens.clear()
        pickExecutor.shutdown()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        bridge?.shutdownHardware()
        super.onDestroy()
    }
}
