package com.pulsenav.app.bridge

import android.content.ContentResolver
import android.os.Handler
import android.os.Looper
import com.pulsenav.app.notifications.ContactDirectory
import com.pulsenav.app.notifications.ContactPageResult
import com.pulsenav.app.notifications.ContactPermissionCoordinator
import com.pulsenav.app.notifications.ContentResolverContactSource
import com.pulsenav.app.notifications.MessageStore
import com.pulsenav.app.notifications.PendingPickCoordinator
import com.pulsenav.app.notifications.PickOutcome
import com.pulsenav.app.notifications.RecipientTokenStore

/**
 * Platform side of the contact commands. [page] and [clearList] may block, so the bridge calls them
 * off the main thread. [requestPermission] and [pick] only start a system UI and return at once.
 */
interface ContactsDelegate {
    fun isGranted(): Boolean
    fun isBlocked(): Boolean

    /** Calls [onResult] once with `granted`, `denied` or `blocked`. */
    fun requestPermission(onResult: (String) -> Unit)

    /** Calls [onResult] once. */
    fun pick(onResult: (PickOutcome) -> Unit)

    /** Throws [SecurityException] when READ_CONTACTS is missing and any other exception on a read error. */
    fun page(page: Int): ContactPageResult

    /** True when a list was dropped. */
    fun clearList(): Boolean

    /** Resolves a `contactToken` or `contactEntry` value to a number. Null when unknown or expired. */
    fun numberFor(kind: String, value: String): String?
}

/** Default: no permission, nothing can be picked. */
class NoOpContactsDelegate : ContactsDelegate {
    override fun isGranted() = false
    override fun isBlocked() = false
    override fun requestPermission(onResult: (String) -> Unit) = onResult(BridgeContract.RESULT_DENIED)
    override fun pick(onResult: (PickOutcome) -> Unit) = onResult(PickOutcome.Failed)
    override fun page(page: Int): ContactPageResult = throw SecurityException("no permission")
    override fun clearList() = false
    override fun numberFor(kind: String, value: String): String? = null
}

/**
 * Real delegate. Coordinator calls are posted to the main thread. The list is dropped
 * [ContactDirectory.IDLE_DROP_MS] after the last page or number lookup (requirement 12.26).
 */
class AndroidContactsDelegate(
    resolver: () -> ContentResolver,
    private val granted: () -> Boolean,
    private val permission: ContactPermissionCoordinator,
    private val picker: PendingPickCoordinator<*>,
    private val pickTokens: RecipientTokenStore,
    private val directory: ContactDirectory = ContactDirectory(
        source = { ContentResolverContactSource(resolver()).query() },
        recentSenders = { MessageStore.list().mapNotNull { m -> m.senderNumber?.let { it to m.arrivedAtMs } } },
    ),
) : ContactsDelegate {
    private val main = Handler(Looper.getMainLooper())
    private val idleDrop = Runnable { directory.clear() }

    override fun isGranted(): Boolean = granted()

    override fun isBlocked(): Boolean = permission.isBlocked()

    override fun requestPermission(onResult: (String) -> Unit) {
        main.post { permission.request(onResult) }
    }

    override fun pick(onResult: (PickOutcome) -> Unit) {
        main.post { picker.request(onResult) }
    }

    override fun page(page: Int): ContactPageResult {
        val result = directory.page(page)
        scheduleIdleDrop()
        return result
    }

    override fun clearList(): Boolean {
        main.removeCallbacks(idleDrop)
        return directory.clear()
    }

    override fun numberFor(kind: String, value: String): String? {
        val number = when (kind) {
            BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN -> pickTokens.numberFor(value)
            BridgeContract.RECIPIENT_KIND_CONTACT_ENTRY -> directory.numberForToken(value).also { scheduleIdleDrop() }
            else -> null
        }
        return number
    }

    private fun scheduleIdleDrop() {
        main.removeCallbacks(idleDrop)
        main.postDelayed(idleDrop, ContactDirectory.IDLE_DROP_MS)
    }
}
