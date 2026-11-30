package com.pulsenav.app.notifications

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.ContactsContract
import androidx.activity.result.contract.ActivityResultContract
import java.util.UUID

/**
 * One pending READ_CONTACTS request. A second caller while one is pending gets `denied` with no second
 * dialog and the pending request stays unchanged (requirement 14.15). Call every member on the main thread.
 */
class ContactPermissionCoordinator(
    private val isGranted: () -> Boolean,
    private val shouldShowRationale: () -> Boolean,
    private val isReady: () -> Boolean,
    private val launch: () -> Unit,
    /** True once the system dialog was shown at least once (persisted by the caller). */
    private val wasAsked: () -> Boolean = { false },
    private val markAsked: () -> Unit = {},
) {
    private var pending: ((String) -> Unit)? = null

    /** True only when not granted and the system will show no dialog. */
    fun isBlocked(): Boolean = !isGranted() && wasAsked() && !shouldShowRationale()

    fun request(onResult: (String) -> Unit) {
        if (isGranted()) {
            onResult(GRANTED)
            return
        }
        if (pending != null) {
            onResult(DENIED)
            return
        }
        if (!isReady()) {
            onResult(DENIED)
            return
        }
        if (isBlocked()) {
            onResult(BLOCKED)
            return
        }
        pending = onResult
        try {
            markAsked()
            launch()
        } catch (_: Exception) {
            drain(DENIED)
        }
    }

    /** Called by the launcher callback. */
    fun onResult(granted: Boolean) {
        drain(
            when {
                granted -> GRANTED
                shouldShowRationale() -> DENIED
                else -> BLOCKED
            },
        )
    }

    fun drain(status: String) {
        val cb = pending ?: return
        pending = null
        try { cb(status) } catch (_: Exception) {}
    }

    companion object {
        const val GRANTED = "granted"
        const val DENIED = "denied"
        const val BLOCKED = "blocked"
    }
}

/** A contact read from the one URI the system picker returned. */
data class PickedContact(val displayName: String, val number: String)

sealed interface PickOutcome {
    data class Picked(val token: String, val displayName: String) : PickOutcome
    object Cancelled : PickOutcome
    object Failed : PickOutcome
}

/**
 * Holds the number of the last system pick behind an opaque Recipient_Token for at most [ttlMs]
 * (requirement 11.10). A new pick invalidates the previous token.
 */
class RecipientTokenStore(
    private val clock: () -> Long = { System.currentTimeMillis() },
    private val ttlMs: Long = TTL_MS,
    private val tokenFactory: () -> String = { UUID.randomUUID().toString() },
) {
    private var token: String? = null
    private var number: String? = null
    private var issuedAtMs = 0L

    @Synchronized
    fun issue(phoneNumber: String): String {
        val t = tokenFactory()
        token = t
        number = phoneNumber
        issuedAtMs = clock()
        return t
    }

    @Synchronized
    fun numberFor(value: String): String? {
        if (value != token) return null
        if (clock() - issuedAtMs > ttlMs) {
            clear()
            return null
        }
        return number
    }

    @Synchronized
    fun clear() {
        token = null
        number = null
    }

    companion object {
        const val TTL_MS = 5 * 60 * 1000L
    }
}

/**
 * One pending `ACTION_PICK`. A second caller while one is pending gets `Cancelled` and the pending pick
 * stays unchanged (requirement 14.14). [resolve] reads the one returned row and may do I/O, so it runs
 * through [background]; an empty row or a throw gives `Failed` and issues no token (requirement 11.22).
 * [request] and [onResult] run on the main thread. [U] is the picked URI type.
 */
class PendingPickCoordinator<U : Any>(
    private val isReady: () -> Boolean,
    private val launch: () -> Unit,
    private val resolve: (U) -> PickedContact?,
    private val tokens: RecipientTokenStore,
    private val background: (() -> Unit) -> Unit = { it() },
) {
    private var pending: ((PickOutcome) -> Unit)? = null

    fun request(onResult: (PickOutcome) -> Unit) {
        if (pending != null) {
            onResult(PickOutcome.Cancelled)
            return
        }
        if (!isReady()) {
            onResult(PickOutcome.Failed)
            return
        }
        pending = onResult
        try {
            launch()
        } catch (_: Exception) {
            drain(PickOutcome.Failed)
        }
    }

    /** Called by the launcher callback with the picked URI, or null when the user backed out. */
    fun onResult(uri: U?) {
        val cb = pending ?: return
        pending = null
        if (uri == null) {
            deliver(cb, PickOutcome.Cancelled)
            return
        }
        try {
            background { deliver(cb, resolveOutcome(uri)) }
        } catch (_: Exception) {
            deliver(cb, PickOutcome.Failed)
        }
    }

    fun drain(outcome: PickOutcome) {
        val cb = pending ?: return
        pending = null
        deliver(cb, outcome)
    }

    private fun resolveOutcome(uri: U): PickOutcome = try {
        val picked = resolve(uri)
        if (picked == null || ContactNumbers.normalize(picked.number) == null) {
            PickOutcome.Failed
        } else {
            val number = ContactNumbers.normalize(picked.number)!!
            PickOutcome.Picked(tokens.issue(number), picked.displayName.trim().take(ContactDirectory.MAX_NAME_CHARS))
        }
    } catch (_: Exception) {
        PickOutcome.Failed
    }

    private fun deliver(cb: (PickOutcome) -> Unit, outcome: PickOutcome) {
        try { cb(outcome) } catch (_: Exception) {}
    }
}

/** `ACTION_PICK` on the phone data kind. The result is the picked row URI, or null. */
class PickPhoneContract : ActivityResultContract<Unit?, Uri?>() {
    override fun createIntent(context: Context, input: Unit?): Intent =
        Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)

    override fun parseResult(resultCode: Int, intent: Intent?): Uri? =
        if (resultCode == android.app.Activity.RESULT_OK) intent?.data else null
}

/** Reads the display name and number of the one picked row. Needs no READ_CONTACTS (temporary grant). */
fun readPickedContact(resolver: ContentResolver, uri: Uri): PickedContact? {
    val projection = arrayOf(
        ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
        ContactsContract.CommonDataKinds.Phone.NUMBER,
    )
    resolver.query(uri, projection, null, null, null)?.use {
        if (!it.moveToFirst()) return null
        return PickedContact(it.getString(0) ?: "", it.getString(1) ?: "")
    }
    return null
}
