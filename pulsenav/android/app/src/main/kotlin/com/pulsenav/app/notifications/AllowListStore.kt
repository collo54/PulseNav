package com.pulsenav.app.notifications

import android.content.Context
import android.content.SharedPreferences

/** One Messaging_Allow_List entry (requirement 4.1). */
data class AllowListEntry(val packageName: String, val label: String, val enabled: Boolean)

/**
 * Messaging_Allow_List with on/off states in local preferences (requirements 4.1, 4.2).
 * Unknown packages are never enabled. Every default entry is on until the user turns it off.
 */
class AllowListStore(private val prefs: SharedPreferences) {

    fun isEnabled(packageName: String): Boolean {
        if (packageName !in DEFAULT_LABELS) return false
        return try {
            prefs.getBoolean(key(packageName), true)
        } catch (_: Exception) {
            true
        }
    }

    fun labelFor(packageName: String): String = DEFAULT_LABELS[packageName] ?: packageName

    fun entries(): List<AllowListEntry> =
        DEFAULT_LABELS.map { (pkg, label) -> AllowListEntry(pkg, label, isEnabled(pkg)) }

    /** Stores the state. Returns false and keeps the previous state when storing fails or the package is unknown. */
    fun setEnabled(packageName: String, enabled: Boolean): Boolean {
        if (packageName !in DEFAULT_LABELS) return false
        return try {
            prefs.edit().putBoolean(key(packageName), enabled).commit()
        } catch (_: Exception) {
            false
        }
    }

    companion object {
        const val PREFS_NAME = "pulsenav_message_allow_list"

        /** The 7 default entries of requirement 4.1, in display order. */
        val DEFAULT_LABELS: Map<String, String> = linkedMapOf(
            "com.google.android.apps.messaging" to "Messages",
            "com.android.mms" to "Messages (Xiaomi)",
            "com.samsung.android.messaging" to "Messages (Samsung)",
            "com.whatsapp" to "WhatsApp",
            "com.whatsapp.w4b" to "WhatsApp Business",
            "org.telegram.messenger" to "Telegram",
            "org.thoughtcrime.securesms" to "Signal",
        )

        private fun key(packageName: String) = "enabled.$packageName"

        fun from(context: Context): AllowListStore =
            AllowListStore(context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE))
    }
}
