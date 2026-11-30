package com.pulsenav.app.bridge

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.service.notification.NotificationListenerService
import androidx.core.app.NotificationManagerCompat
import com.pulsenav.app.notifications.AllowListStore
import com.pulsenav.app.notifications.MessageListenerService

/**
 * Platform side of the notification-access and allow-list commands. Methods may do blocking I/O
 * (preferences), so the bridge calls them off the main thread, except the two settings launchers,
 * which the bridge calls on the main thread.
 */
interface MessageSystemDelegate {
    /** True when the user has granted Notification_Access to this app. */
    fun isAccessGranted(): Boolean

    /** Starts the system notification-access settings page. False when nothing could handle it. */
    fun openNotificationAccessSettings(): Boolean

    /** Starts the App info settings page. False when nothing could handle it. */
    fun openAppInfoSettings(): Boolean

    /** Issues a rebind request for the Message_Listener. True when the request was made. */
    fun rebindListener(): Boolean

    /** Maps with `package`, `label`, `enabled`. */
    fun allowedApps(): List<Map<String, Any>>

    /** Stores every entry. True only when every entry was stored. */
    fun setAllowedApps(entries: List<Map<String, Any>>): Boolean
}

/** Default: access off, nothing can be opened. */
class NoOpMessageSystemDelegate : MessageSystemDelegate {
    override fun isAccessGranted(): Boolean = false
    override fun openNotificationAccessSettings(): Boolean = false
    override fun openAppInfoSettings(): Boolean = false
    override fun rebindListener(): Boolean = false
    override fun allowedApps(): List<Map<String, Any>> = emptyList()
    override fun setAllowedApps(entries: List<Map<String, Any>>): Boolean = false
}

class AndroidMessageSystemDelegate(context: Context) : MessageSystemDelegate {
    private val context: Context = context
    private val appContext: Context = context.applicationContext
    private val allowList by lazy { AllowListStore.from(appContext) }

    override fun isAccessGranted(): Boolean = try {
        NotificationManagerCompat.getEnabledListenerPackages(appContext).contains(appContext.packageName)
    } catch (_: Exception) {
        false
    }

    override fun openNotificationAccessSettings(): Boolean =
        start(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))

    override fun openAppInfoSettings(): Boolean = start(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", appContext.packageName, null)),
    )

    override fun rebindListener(): Boolean = try {
        NotificationListenerService.requestRebind(ComponentName(appContext, MessageListenerService::class.java))
        true
    } catch (_: Exception) {
        false
    }

    override fun allowedApps(): List<Map<String, Any>> =
        allowList.entries().map { mapOf("package" to it.packageName, "label" to it.label, "enabled" to it.enabled) }

    override fun setAllowedApps(entries: List<Map<String, Any>>): Boolean {
        var ok = true
        for (e in entries) {
            if (!allowList.setEnabled(e["package"] as String, e["enabled"] as Boolean)) ok = false
        }
        return ok
    }

    private fun start(intent: Intent): Boolean = try {
        context.startActivity(intent)
        true
    } catch (_: Exception) {
        false
    }
}
