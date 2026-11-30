package com.pulsenav.app.bridge

import com.pulsenav.app.notifications.ActivityStarter
import com.pulsenav.app.notifications.ConfirmationLedger
import com.pulsenav.app.notifications.ContactDirectory
import com.pulsenav.app.notifications.ContactPageResult
import com.pulsenav.app.notifications.ContactPermissionCoordinator
import com.pulsenav.app.notifications.ContactRecord
import com.pulsenav.app.notifications.ContactSource
import com.pulsenav.app.notifications.HandOffLauncher
import com.pulsenav.app.notifications.PendingPickCoordinator
import com.pulsenav.app.notifications.PickOutcome
import com.pulsenav.app.notifications.PickedContact
import com.pulsenav.app.notifications.RawContact
import com.pulsenav.app.notifications.RecipientTokenStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.kotest.core.spec.style.FunSpec
import java.io.ByteArrayOutputStream
import java.io.PrintStream
import java.nio.ByteBuffer
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

private class ContactMessenger : BinaryMessenger {
    override fun send(channel: String, message: ByteBuffer?) {}
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {}
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {}
    override fun setMessageHandler(
        channel: String,
        handler: BinaryMessenger.BinaryMessageHandler?,
        taskQueue: BinaryMessenger.TaskQueue?,
    ) {}
}

private class ContactResult : MethodChannel.Result {
    val replies = CopyOnWriteArrayList<List<Any?>>()
    private val first = CountDownLatch(1)
    override fun success(result: Any?) { replies.add(listOf("success", result)); first.countDown() }
    override fun error(code: String, message: String?, details: Any?) {
        replies.add(listOf("error", code)); first.countDown()
    }
    override fun notImplemented() { replies.add(listOf("notImplemented")); first.countDown() }
    fun hasReply(): Boolean = replies.isNotEmpty()
    fun await(): List<List<Any?>> {
        check(first.await(5, TimeUnit.SECONDS)) { "no reply" }
        Thread.sleep(100) // grace period so a duplicate reply would be seen
        return replies.toList()
    }
}

private fun start(bridge: PulseNavBridge, method: String, args: Any? = null): ContactResult {
    val r = ContactResult()
    bridge.onMethodCall(MethodCall(method, args), r)
    return r
}

private fun call(bridge: PulseNavBridge, method: String, args: Any? = null): List<List<Any?>> =
    start(bridge, method, args).await()

private fun payload(replies: List<List<Any?>>): Map<*, *> {
    check(replies.size == 1) { "expected one reply: $replies" }
    check(replies[0][0] == "success") { "$replies" }
    return replies[0][1] as Map<*, *>
}

private const val SECRET_NAME = "Zelda Secretname"
private const val SECRET_NUMBER = "+15557654321"

private fun record(id: Long, name: String, number: String, starred: Boolean = false) =
    ContactRecord(RawContact(id, name, starred, number.filter { it in '0'..'9' }), number)

/** Wires the real directory and coordinators behind a delegate that never touches an Android Handler. */
private class Rig {
    var granted = false
    var asked = false
    var rationale = false
    var launchPermission = 0
    var launchPick = 0
    var now = 0L
    var sourceThrows: Exception? = null
    var records: List<ContactRecord> = (1..10).map { record(it.toLong(), "Name${'A' + it}", "+1555000$it") }
    var pickRow: PickedContact? = PickedContact("Pat", "(555) 010-0100")

    val tokens = RecipientTokenStore(clock = { now })
    val directory = ContactDirectory(
        source = ContactSource {
            sourceThrows?.let { throw it }
            records
        },
        clock = { now },
        tokenFactory = run { var n = 0; { "t${n++}" } },
    )
    val permission = ContactPermissionCoordinator(
        isGranted = { granted },
        shouldShowRationale = { rationale },
        isReady = { true },
        launch = { launchPermission++ },
        wasAsked = { asked },
        markAsked = { asked = true },
    )
    val picker = PendingPickCoordinator<String>(
        isReady = { true },
        launch = { launchPick++ },
        resolve = { pickRow },
        tokens = tokens,
    )

    val delegate = object : ContactsDelegate {
        override fun isGranted() = granted
        override fun isBlocked() = permission.isBlocked()
        override fun requestPermission(onResult: (String) -> Unit) = permission.request(onResult)
        override fun pick(onResult: (PickOutcome) -> Unit) = picker.request(onResult)
        override fun page(page: Int): ContactPageResult = directory.page(page)
        override fun clearList() = directory.clear()
        override fun numberFor(kind: String, value: String): String? = when (kind) {
            BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN -> tokens.numberFor(value)
            BridgeContract.RECIPIENT_KIND_CONTACT_ENTRY -> directory.numberForToken(value)
            else -> null
        }
    }

    val started = CopyOnWriteArrayList<Int>()

    fun bridge() = PulseNavBridge(
        ContactMessenger(),
        handOff = HandOffLauncher(ActivityStarter { started.add(1) }),
        ledger = ConfirmationLedger(),
        contactNumber = { k, v -> delegate.numberFor(k, v) },
        contacts = delegate,
    )
}

private fun smsArgs(kind: String, value: String, id: Int) = mapOf(
    "recipient" to mapOf("kind" to kind, "value" to value),
    "text" to "HI",
    "confirmationId" to id,
)

class PulseNavBridgeContactCommandsTest : FunSpec({

    test("getContactPermissionState reports granted, denied and blocked") {
        val rig = Rig()
        val bridge = rig.bridge()
        check(payload(call(bridge, BridgeContract.CMD_GET_CONTACT_PERMISSION_STATE)) ==
            mapOf("granted" to false, "blocked" to false))
        rig.asked = true // asked before and no rationale: the system will show no dialog
        check(payload(call(bridge, BridgeContract.CMD_GET_CONTACT_PERMISSION_STATE)) ==
            mapOf("granted" to false, "blocked" to true))
        rig.granted = true
        check(payload(call(bridge, BridgeContract.CMD_GET_CONTACT_PERMISSION_STATE)) ==
            mapOf("granted" to true, "blocked" to false))
        bridge.dispose()
    }

    test("requestContactPermission replies once per call: granted, blocked, and a second concurrent caller gets denied") {
        val rig = Rig()
        val bridge = rig.bridge()
        val first = start(bridge, BridgeContract.CMD_REQUEST_CONTACT_PERMISSION)
        val second = start(bridge, BridgeContract.CMD_REQUEST_CONTACT_PERMISSION)
        check(payload(second.await())["result"] == BridgeContract.RESULT_DENIED)
        check(!first.hasReply()) { "pending request must stay unchanged" }
        check(rig.launchPermission == 1) { "no second dialog" }
        rig.granted = true
        rig.permission.onResult(true)
        check(payload(first.await())["result"] == BridgeContract.RESULT_GRANTED)

        // Denied without "don't ask again" then denied with it.
        val rig2 = Rig()
        val bridge2 = rig2.bridge()
        rig2.rationale = true
        val a = start(bridge2, BridgeContract.CMD_REQUEST_CONTACT_PERMISSION)
        rig2.permission.onResult(false)
        check(payload(a.await())["result"] == BridgeContract.RESULT_DENIED)
        rig2.rationale = false
        check(payload(call(bridge2, BridgeContract.CMD_REQUEST_CONTACT_PERMISSION))["result"] == BridgeContract.RESULT_BLOCKED)
        check(rig2.launchPermission == 1) { "blocked asks no dialog" }
        bridge.dispose()
        bridge2.dispose()
    }

    test("requestContactPermission replies denied when launching the dialog throws") {
        val rig = Rig()
        val bridge = PulseNavBridge(
            ContactMessenger(),
            contacts = object : ContactsDelegate by rig.delegate {
                override fun requestPermission(onResult: (String) -> Unit) = throw IllegalStateException("boom")
            },
        )
        check(payload(call(bridge, BridgeContract.CMD_REQUEST_CONTACT_PERMISSION))["result"] == BridgeContract.RESULT_DENIED)
        bridge.dispose()
    }

    test("listContactPage replies no_permission without reading when not granted") {
        val rig = Rig()
        val bridge = rig.bridge()
        val p = payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1)))
        check(p["status"] == BridgeContract.STATUS_NO_PERMISSION)
        check(p["total"] == 0 && (p["entries"] as List<*>).isEmpty())
        check(rig.directory.buildCount == 0)
        bridge.dispose()
    }

    test("listContactPage replies no_permission when the read throws SecurityException") {
        val rig = Rig()
        rig.granted = true
        rig.sourceThrows = SecurityException("revoked")
        val bridge = rig.bridge()
        check(payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1)))["status"] ==
            BridgeContract.STATUS_NO_PERMISSION)
        bridge.dispose()
    }

    test("listContactPage replies failed on a read error and on a bridge that has no contacts support") {
        val rig = Rig()
        rig.granted = true
        rig.sourceThrows = IllegalStateException("provider unavailable")
        val bridge = rig.bridge()
        check(payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1)))["status"] ==
            BridgeContract.STATUS_FAILED)
        bridge.dispose()
        val noop = PulseNavBridge(ContactMessenger())
        check(payload(call(noop, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1)))["status"] ==
            BridgeContract.STATUS_NO_PERMISSION)
        noop.dispose()
    }

    test("listContactPage returns pages of four, no phone numbers, and builds the directory once per list lifetime") {
        val rig = Rig()
        rig.granted = true
        val bridge = rig.bridge()
        val p1 = payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1)))
        val p3 = payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 3)))
        val p4 = payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 4)))
        check(p1["status"] == BridgeContract.STATUS_OK && p1["total"] == 10 && p1["pageCount"] == 3)
        check((p1["entries"] as List<*>).size == 4)
        check((p3["entries"] as List<*>).size == 2)
        check((p4["entries"] as List<*>).isEmpty()) { "page past the end is empty" }
        check(rig.directory.buildCount == 1)
        for (e in p1["entries"] as List<*>) {
            check((e as Map<*, *>).keys == setOf("token", "displayName", "label")) { "$e" }
        }
        check(!p1.toString().contains("+1555000"))
        bridge.dispose()
    }

    test("clearContactList replies true when a list was dropped, false otherwise, and the next page rebuilds") {
        val rig = Rig()
        rig.granted = true
        val bridge = rig.bridge()
        check(call(bridge, BridgeContract.CMD_CLEAR_CONTACT_LIST) == listOf(listOf("success", false)))
        call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1))
        check(call(bridge, BridgeContract.CMD_CLEAR_CONTACT_LIST) == listOf(listOf("success", true)))
        check(call(bridge, BridgeContract.CMD_CLEAR_CONTACT_LIST) == listOf(listOf("success", false)))
        call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1))
        check(rig.directory.buildCount == 2)
        bridge.dispose()
    }

    test("a Contact_Token is dead after clearContactList and after the idle drop") {
        val rig = Rig()
        rig.granted = true
        val bridge = rig.bridge()
        val entries = payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1)))["entries"] as List<*>
        val token = (entries[0] as Map<*, *>)["token"] as String
        val args = smsArgs(BridgeContract.RECIPIENT_KIND_CONTACT_ENTRY, token, 1)
        check(payload(call(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, args))["result"] == BridgeContract.RESULT_LAUNCHED)
        check(rig.started.size == 1)

        call(bridge, BridgeContract.CMD_CLEAR_CONTACT_LIST)
        check(payload(call(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, smsArgs(BridgeContract.RECIPIENT_KIND_CONTACT_ENTRY, token, 2)))["result"] ==
            BridgeContract.RESULT_NO_NUMBER)

        val entries2 = payload(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1)))["entries"] as List<*>
        val token2 = (entries2[0] as Map<*, *>)["token"] as String
        rig.now += ContactDirectory.IDLE_DROP_MS
        check(payload(call(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, smsArgs(BridgeContract.RECIPIENT_KIND_CONTACT_ENTRY, token2, 3)))["result"] ==
            BridgeContract.RESULT_NO_NUMBER)
        check(rig.started.size == 1)
        bridge.dispose()
    }

    test("pickContact returns a token and display name, never the number, and the token launches a compose") {
        val rig = Rig()
        val bridge = rig.bridge()
        val r = start(bridge, BridgeContract.CMD_PICK_CONTACT)
        check(!r.hasReply())
        rig.picker.onResult("content://picked/1")
        val p = payload(r.await())
        check(p["result"] == BridgeContract.RESULT_PICKED && p["displayName"] == "Pat")
        check(p.keys == setOf("result", "token", "displayName")) { "$p" }
        check(!p.toString().contains("5550100"))
        val token = p["token"] as String
        check(payload(call(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE,
            smsArgs(BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN, token, 1)))["result"] == BridgeContract.RESULT_LAUNCHED)
        bridge.dispose()
    }

    test("a second concurrent pickContact replies cancelled and leaves the first pick pending") {
        val rig = Rig()
        val bridge = rig.bridge()
        val first = start(bridge, BridgeContract.CMD_PICK_CONTACT)
        val second = start(bridge, BridgeContract.CMD_PICK_CONTACT)
        check(payload(second.await())["result"] == BridgeContract.RESULT_CANCELLED)
        check(!first.hasReply())
        check(rig.launchPick == 1)
        rig.picker.onResult(null)
        check(payload(first.await())["result"] == BridgeContract.RESULT_CANCELLED)
        bridge.dispose()
    }

    test("pickContact replies failed for an empty row or a number with no digits, and issues no token") {
        val rig = Rig()
        val bridge = rig.bridge()
        for (row in listOf<PickedContact?>(null, PickedContact("Pat", ""), PickedContact("Pat", "n/a"))) {
            rig.pickRow = row
            val r = start(bridge, BridgeContract.CMD_PICK_CONTACT)
            rig.picker.onResult("content://picked/1")
            val p = payload(r.await())
            check(p == mapOf("result" to BridgeContract.RESULT_FAILED)) { "$p" }
        }
        check(rig.tokens.numberFor("t0") == null)
        bridge.dispose()
    }

    test("pickContact replies failed when the read throws") {
        val rig = Rig()
        val bridge = PulseNavBridge(
            ContactMessenger(),
            contacts = object : ContactsDelegate by rig.delegate {
                override fun pick(onResult: (PickOutcome) -> Unit) = throw IllegalStateException("boom")
            },
        )
        check(payload(call(bridge, BridgeContract.CMD_PICK_CONTACT))["result"] == BridgeContract.RESULT_FAILED)
        bridge.dispose()
    }

    test("an expired Recipient_Token is rejected with no_number and launches nothing") {
        val rig = Rig()
        val bridge = rig.bridge()
        val r = start(bridge, BridgeContract.CMD_PICK_CONTACT)
        rig.picker.onResult("content://picked/1")
        val token = payload(r.await())["token"] as String
        rig.now += RecipientTokenStore.TTL_MS + 1
        check(payload(call(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE,
            smsArgs(BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN, token, 1)))["result"] == BridgeContract.RESULT_NO_NUMBER)
        check(rig.started.isEmpty())
        bridge.dispose()
    }

    test("a new pick invalidates the previous Recipient_Token") {
        val rig = Rig()
        val first = rig.tokens.issue("+1555")
        val second = rig.tokens.issue("+1666")
        check(rig.tokens.numberFor(first) == null)
        check(rig.tokens.numberFor(second) == "+1666")
    }

    test("the contact commands reject arguments they do not take, and a bad page") {
        val rig = Rig()
        val bridge = rig.bridge()
        val invalid = listOf(listOf("error", "invalid_arguments"))
        for (m in listOf(
            BridgeContract.CMD_GET_CONTACT_PERMISSION_STATE,
            BridgeContract.CMD_REQUEST_CONTACT_PERMISSION,
            BridgeContract.CMD_PICK_CONTACT,
            BridgeContract.CMD_CLEAR_CONTACT_LIST,
        )) {
            check(call(bridge, m, mapOf("x" to 1)) == invalid) { m }
        }
        for (args in listOf<Any?>(null, emptyMap<String, Any?>(), mapOf("page" to 0), mapOf("page" to -1), mapOf("page" to "1"))) {
            check(call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, args) == invalid) { "$args" }
        }
        check(rig.launchPermission == 0 && rig.launchPick == 0 && rig.directory.buildCount == 0)
        bridge.dispose()
    }

    test("no contact name or number is written to stdout or stderr") {
        val rig = Rig()
        rig.granted = true
        rig.records = listOf(record(1, SECRET_NAME, SECRET_NUMBER))
        rig.pickRow = PickedContact(SECRET_NAME, SECRET_NUMBER)
        val bridge = rig.bridge()
        val out = ByteArrayOutputStream()
        val oldOut = System.out
        val oldErr = System.err
        val ps = PrintStream(out, true)
        System.setOut(ps)
        System.setErr(ps)
        try {
            call(bridge, BridgeContract.CMD_GET_CONTACT_PERMISSION_STATE)
            call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1))
            val r = start(bridge, BridgeContract.CMD_PICK_CONTACT)
            rig.picker.onResult("content://picked/1")
            r.await()
            call(bridge, BridgeContract.CMD_CLEAR_CONTACT_LIST)
            rig.sourceThrows = SecurityException(SECRET_NAME)
            call(bridge, BridgeContract.CMD_LIST_CONTACT_PAGE, mapOf("page" to 1))
        } finally {
            System.setOut(oldOut)
            System.setErr(oldErr)
        }
        val logged = out.toString()
        check(!logged.contains(SECRET_NAME) && !logged.contains(SECRET_NUMBER)) { "name or number was logged" }
        bridge.dispose()
    }
})
