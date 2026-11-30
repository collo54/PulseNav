package com.pulsenav.app.bridge

import com.pulsenav.app.notifications.ActivityStarter
import com.pulsenav.app.notifications.ConfirmationLedger
import com.pulsenav.app.notifications.HandOffLauncher
import com.pulsenav.app.notifications.MessageStore
import com.pulsenav.app.notifications.ParsedNotification
import com.pulsenav.app.notifications.ReplySender
import com.pulsenav.app.notifications.ReplyTransport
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

private class SendMessenger : BinaryMessenger {
    override fun send(channel: String, message: ByteBuffer?) {}
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {}
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {}
    override fun setMessageHandler(
        channel: String,
        handler: BinaryMessenger.BinaryMessageHandler?,
        taskQueue: BinaryMessenger.TaskQueue?,
    ) {}
}

private class SendResult : MethodChannel.Result {
    val replies = CopyOnWriteArrayList<List<Any?>>()
    val first = CountDownLatch(1)
    override fun success(result: Any?) { replies.add(listOf("success", result)); first.countDown() }
    override fun error(code: String, message: String?, details: Any?) {
        replies.add(listOf("error", code)); first.countDown()
    }
    override fun notImplemented() { replies.add(listOf("notImplemented")); first.countDown() }
    fun await(): List<List<Any?>> {
        check(first.await(5, TimeUnit.SECONDS)) { "no reply" }
        Thread.sleep(100) // grace period so a duplicate reply would be seen
        return replies.toList()
    }
}

private fun sendCall(bridge: PulseNavBridge, method: String, args: Any?): List<List<Any?>> {
    val result = SendResult()
    bridge.onMethodCall(MethodCall(method, args), result)
    return result.await()
}

private fun resultOf(replies: List<List<Any?>>): String? {
    check(replies.size == 1) { "expected one reply: $replies" }
    check(replies[0][0] == "success") { "$replies" }
    return (replies[0][1] as Map<*, *>)["result"] as String?
}

private const val SECRET_TEXT = "SECRET-REPLY-TEXT"
private const val SECRET_NUMBER = "+15559876543"

private fun addMsg(reply: Boolean, number: String? = SECRET_NUMBER, key: String = "k1") =
    MessageStore.addOrDedupe(
        ParsedNotification(
            key = key,
            appPackage = "com.example.chat",
            senderName = "Alex",
            body = "body",
            timestampMs = 1L,
            senderNumber = number,
            canReply = reply,
            replyActionHandle = if (reply) Any() else null,
        ),
        appLabel = "Chat",
    )!!

private class Counters {
    val delivered = CopyOnWriteArrayList<String>()
    val started = CopyOnWriteArrayList<Int>()
}

private fun newBridge(c: Counters, contactNumber: (String, String) -> String? = { _, _ -> null }) = PulseNavBridge(
    SendMessenger(),
    replySender = ReplySender(ReplyTransport { _, t -> c.delivered.add(t) }),
    handOff = HandOffLauncher(ActivityStarter { c.started.add(1) }),
    ledger = ConfirmationLedger(),
    contactNumber = contactNumber,
)

class PulseNavBridgeSendCommandsTest : FunSpec({
    beforeTest { MessageStore.resetForTest() }
    afterTest { MessageStore.resetForTest() }

    test("invalid arguments reply invalid_arguments once with no side effect") {
        val c = Counters()
        val bridge = newBridge(c)
        val bad = listOf<Any?>(
            null,
            emptyMap<String, Any?>(),
            mapOf("id" to "m1", "text" to "", "confirmationId" to 1),
            mapOf("id" to "m1", "text" to "X".repeat(121), "confirmationId" to 1),
            mapOf("id" to "m1", "text" to "HI", "confirmationId" to -1),
            mapOf("id" to "m1", "text" to "HI", "confirmationId" to "1"),
            mapOf("id" to "", "text" to "HI", "confirmationId" to 1),
        )
        for (args in bad) {
            check(sendCall(bridge, BridgeContract.CMD_SEND_REPLY, args) ==
                listOf(listOf("error", "invalid_arguments"))) { "sendReply $args" }
        }
        val badSms = listOf<Any?>(
            null,
            mapOf("text" to "HI", "confirmationId" to 1),
            mapOf("recipient" to mapOf("kind" to "bogus", "value" to "m1"), "text" to "HI", "confirmationId" to 1),
            mapOf("recipient" to mapOf("kind" to BridgeContract.RECIPIENT_KIND_MESSAGE_ID, "value" to ""),
                "text" to "HI", "confirmationId" to 1),
            mapOf("recipient" to mapOf("kind" to BridgeContract.RECIPIENT_KIND_MESSAGE_ID, "value" to "m1"),
                "text" to "", "confirmationId" to 1),
        )
        for (args in badSms) {
            check(sendCall(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, args) ==
                listOf(listOf("error", "invalid_arguments"))) { "launchSmsCompose $args" }
        }
        for (args in listOf<Any?>(null, mapOf("text" to "HI"), mapOf("text" to "", "confirmationId" to 1))) {
            check(sendCall(bridge, BridgeContract.CMD_SHARE_TEXT, args) ==
                listOf(listOf("error", "invalid_arguments"))) { "shareText $args" }
        }
        check(c.delivered.isEmpty() && c.started.isEmpty())
    }

    test("sendReply hands off once and a repeated confirmationId replies duplicate with no second delivery") {
        val c = Counters()
        val bridge = newBridge(c)
        val m = addMsg(reply = true)
        val args = mapOf("id" to m.id, "text" to "OK", "confirmationId" to 7)
        check(resultOf(sendCall(bridge, BridgeContract.CMD_SEND_REPLY, args)) == BridgeContract.RESULT_HANDED)
        check(resultOf(sendCall(bridge, BridgeContract.CMD_SEND_REPLY, args)) == BridgeContract.RESULT_DUPLICATE)
        check(c.delivered.toList() == listOf("OK"))
    }

    test("sendReply replies no_reply_action for a message without one and for an unknown id") {
        val c = Counters()
        val bridge = newBridge(c)
        val m = addMsg(reply = false)
        check(resultOf(sendCall(bridge, BridgeContract.CMD_SEND_REPLY,
            mapOf("id" to m.id, "text" to "OK", "confirmationId" to 1))) == BridgeContract.RESULT_NO_REPLY_ACTION)
        check(resultOf(sendCall(bridge, BridgeContract.CMD_SEND_REPLY,
            mapOf("id" to "nope", "text" to "OK", "confirmationId" to 2))) == BridgeContract.RESULT_NO_REPLY_ACTION)
        check(c.delivered.isEmpty())
    }

    test("launchSmsCompose replies no_number without launching when no number is derived") {
        val c = Counters()
        val bridge = newBridge(c)
        val m = addMsg(reply = true, number = null)
        val args = mapOf(
            "recipient" to mapOf("kind" to BridgeContract.RECIPIENT_KIND_MESSAGE_ID, "value" to m.id),
            "text" to "HI",
            "confirmationId" to 1,
        )
        check(resultOf(sendCall(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, args)) == BridgeContract.RESULT_NO_NUMBER)
        val contact = mapOf(
            "recipient" to mapOf("kind" to BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN, "value" to "tok"),
            "text" to "HI",
            "confirmationId" to 2,
        )
        check(resultOf(sendCall(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, contact)) == BridgeContract.RESULT_NO_NUMBER)
        check(c.started.isEmpty())
    }

    test("launchSmsCompose launches once for a message number and for a resolved contact number") {
        val c = Counters()
        val bridge = newBridge(c) { kind, value -> if (kind == BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN && value == "tok") "+1555" else null }
        val m = addMsg(reply = true)
        val byMessage = mapOf(
            "recipient" to mapOf("kind" to BridgeContract.RECIPIENT_KIND_MESSAGE_ID, "value" to m.id),
            "text" to "HI",
            "confirmationId" to 1,
        )
        check(resultOf(sendCall(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, byMessage)) == BridgeContract.RESULT_LAUNCHED)
        check(resultOf(sendCall(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, byMessage)) == BridgeContract.RESULT_DUPLICATE)
        check(c.started.size == 1)
        val byContact = mapOf(
            "recipient" to mapOf("kind" to BridgeContract.RECIPIENT_KIND_CONTACT_TOKEN, "value" to "tok"),
            "text" to "HI",
            "confirmationId" to 2,
        )
        check(resultOf(sendCall(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, byContact)) == BridgeContract.RESULT_LAUNCHED)
        check(c.started.size == 2)
    }

    test("shareText launches once and a repeated confirmationId replies duplicate") {
        val c = Counters()
        val bridge = newBridge(c)
        val args = mapOf("text" to "HI", "confirmationId" to 3)
        val first = resultOf(sendCall(bridge, BridgeContract.CMD_SHARE_TEXT, args))
        check(first == BridgeContract.RESULT_LAUNCHED || first == BridgeContract.RESULT_FAILED) { "$first" }
        check(resultOf(sendCall(bridge, BridgeContract.CMD_SHARE_TEXT, args)) == BridgeContract.RESULT_DUPLICATE)
        check(c.started.size <= 1)
    }

    test("sends reply only {result} and write no text or number to stdout or stderr") {
        val c = Counters()
        val bridge = newBridge(c)
        val m = addMsg(reply = true)
        val out = ByteArrayOutputStream()
        val oldOut = System.out
        val oldErr = System.err
        val ps = PrintStream(out, true)
        System.setOut(ps)
        System.setErr(ps)
        val replies = try {
            listOf(
                sendCall(bridge, BridgeContract.CMD_SEND_REPLY,
                    mapOf("id" to m.id, "text" to SECRET_TEXT, "confirmationId" to 1)),
                sendCall(bridge, BridgeContract.CMD_LAUNCH_SMS_COMPOSE, mapOf(
                    "recipient" to mapOf("kind" to BridgeContract.RECIPIENT_KIND_MESSAGE_ID, "value" to m.id),
                    "text" to SECRET_TEXT,
                    "confirmationId" to 2,
                )),
                sendCall(bridge, BridgeContract.CMD_SHARE_TEXT, mapOf("text" to SECRET_TEXT, "confirmationId" to 3)),
            )
        } finally {
            System.setOut(oldOut)
            System.setErr(oldErr)
        }
        for (r in replies) {
            check(r.size == 1 && (r[0][1] as Map<*, *>).keys == setOf("result")) { "$r" }
            check(!r.toString().contains(SECRET_TEXT) && !r.toString().contains(SECRET_NUMBER))
        }
        val logged = out.toString()
        check(!logged.contains(SECRET_TEXT) && !logged.contains(SECRET_NUMBER)) { "text or number was logged" }
    }
})
