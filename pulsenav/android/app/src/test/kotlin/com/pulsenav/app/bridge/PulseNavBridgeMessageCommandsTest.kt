package com.pulsenav.app.bridge

import com.pulsenav.app.ai.FormatResult
import com.pulsenav.app.notifications.MessageEvents
import com.pulsenav.app.notifications.MessageStore
import com.pulsenav.app.notifications.ParsedNotification
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.kotest.core.spec.style.FunSpec
import java.nio.ByteBuffer
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

private class MsgMessenger : BinaryMessenger {
    override fun send(channel: String, message: ByteBuffer?) {}
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {}
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {}
    override fun setMessageHandler(
        channel: String,
        handler: BinaryMessenger.BinaryMessageHandler?,
        taskQueue: BinaryMessenger.TaskQueue?,
    ) {}
}

private class MsgRecordingResult : MethodChannel.Result {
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

private class MsgAi(private val summary: FormatResult) : AiDelegate {
    var summarizeCalls = 0
    var lastBody: String? = null
    override suspend fun runSmartGlance(args: Map<String, Any?>): Map<String, Any?> = emptyMap()
    override fun setReadingMode(mode: String) {}
    override fun cancelAll() {}
    override suspend fun formatMessage(text: String, cloudModel: String, inferenceMode: String): FormatResult =
        FormatResult.NoResult
    override suspend fun summarizeMessage(body: String, cloudModel: String, inferenceMode: String): FormatResult {
        summarizeCalls++
        lastBody = body
        return summary
    }
}

private class MsgSystem(private val granted: Boolean) : MessageSystemDelegate {
    override fun isAccessGranted() = granted
    override fun openNotificationAccessSettings() = true
    override fun openAppInfoSettings() = true
    override fun rebindListener() = true
    override fun allowedApps(): List<Map<String, Any>> = emptyList()
    override fun setAllowedApps(entries: List<Map<String, Any>>) = true
}

private fun msgCall(bridge: PulseNavBridge, method: String, args: Any?): List<List<Any?>> {
    val result = MsgRecordingResult()
    bridge.onMethodCall(MethodCall(method, args), result)
    return result.await()
}

private const val SECRET_BODY = "SECRET BODY TEXT 12345"
private const val SECRET_NUMBER = "+15551234567"

private fun addMessage(key: String = "k1", body: String = SECRET_BODY, timestamp: Long = 1L) =
    MessageStore.addOrDedupe(
        ParsedNotification(
            key = key,
            appPackage = "com.example.chat",
            senderName = "Alex",
            body = body,
            timestampMs = timestamp,
            senderNumber = SECRET_NUMBER,
            canReply = true,
            replyActionHandle = Any(),
        ),
        appLabel = "Chat",
    )!!

private val INVALID_ID_ARGS = listOf<Any?>(
    null,
    emptyMap<String, Any?>(),
    mapOf("id" to ""),
    mapOf("id" to 5),
    mapOf("id" to "x".repeat(65)),
    mapOf("other" to "m1"),
)

private fun summarizeArgs(id: String = "m1", model: String = "gemini-2.5-flash", mode: String = "PREFER_ON_DEVICE") =
    mapOf("id" to id, "cloudModel" to model, "inferenceMode" to mode)

class PulseNavBridgeMessageCommandsTest : FunSpec({
    beforeTest { MessageStore.resetForTest() }
    afterTest { MessageStore.resetForTest() }

    test("getMessageText, markRead and summarizeMessage reject invalid arguments with one reply") {
        val ai = MsgAi(FormatResult.Ok("X"))
        val bridge = PulseNavBridge(MsgMessenger(), ai = ai)
        for (method in listOf(
            BridgeContract.CMD_GET_MESSAGE_TEXT,
            BridgeContract.CMD_MARK_READ,
            BridgeContract.CMD_SUMMARIZE_MESSAGE,
        )) {
            for (args in INVALID_ID_ARGS) {
                val replies = msgCall(bridge, method, args)
                check(replies == listOf(listOf("error", "invalid_arguments"))) { "$method args=$args replies=$replies" }
            }
        }
        val badSummary = listOf<Any?>(
            summarizeArgs(model = ""),
            summarizeArgs(mode = "bogus"),
            mapOf("id" to "m1"),
        )
        for (args in badSummary) {
            val replies = msgCall(bridge, BridgeContract.CMD_SUMMARIZE_MESSAGE, args)
            check(replies == listOf(listOf("error", "invalid_arguments"))) { "args=$args replies=$replies" }
        }
        check(ai.summarizeCalls == 0)
    }

    test("setAllowedApps rejects invalid arguments before any side effect") {
        val bridge = PulseNavBridge(MsgMessenger(), messageSystem = MsgSystem(true))
        val bad = listOf<Any?>(
            null,
            mapOf("entries" to "nope"),
            mapOf("entries" to listOf(mapOf("package" to "no spaces!", "enabled" to true))),
            mapOf("entries" to listOf(mapOf("package" to "com.example.app", "enabled" to "yes"))),
            mapOf("entries" to List(31) { mapOf("package" to "com.example.a$it", "enabled" to true) }),
        )
        for (args in bad) {
            val replies = msgCall(bridge, BridgeContract.CMD_SET_ALLOWED_APPS, args)
            check(replies == listOf(listOf("error", "invalid_arguments"))) { "args=$args replies=$replies" }
        }
    }

    test("argument-free commands reject arguments") {
        val bridge = PulseNavBridge(MsgMessenger(), messageSystem = MsgSystem(true))
        for (method in listOf(
            BridgeContract.CMD_GET_NOTIFICATION_ACCESS_STATE,
            BridgeContract.CMD_OPEN_NOTIFICATION_ACCESS_SETTINGS,
            BridgeContract.CMD_OPEN_APP_INFO_SETTINGS,
            BridgeContract.CMD_REBIND_LISTENER,
            BridgeContract.CMD_GET_ALLOWED_APPS,
            BridgeContract.CMD_LIST_MESSAGES,
            BridgeContract.CMD_CLEAR_MESSAGES,
        )) {
            val replies = msgCall(bridge, method, mapOf("x" to 1))
            check(replies == listOf(listOf("error", "invalid_arguments"))) { "$method replies=$replies" }
        }
    }

    test("unknown id: getMessageText null, markRead false, summarizeMessage summary null") {
        val ai = MsgAi(FormatResult.Ok("X"))
        val bridge = PulseNavBridge(MsgMessenger(), ai = ai)
        check(msgCall(bridge, BridgeContract.CMD_GET_MESSAGE_TEXT, mapOf("id" to "nope")) ==
            listOf(listOf("success", null)))
        check(msgCall(bridge, BridgeContract.CMD_MARK_READ, mapOf("id" to "nope")) ==
            listOf(listOf("success", false)))
        val replies = msgCall(bridge, BridgeContract.CMD_SUMMARIZE_MESSAGE, summarizeArgs(id = "nope"))
        check(replies == listOf(listOf("success", mapOf("summary" to null, "route" to BridgeContract.ROUTE_ON_DEVICE)))) {
            "$replies"
        }
        check(ai.summarizeCalls == 0)
    }

    test("known id: getMessageText returns the body, markRead is idempotent, summarize reads from the store") {
        val ai = MsgAi(FormatResult.Ok("SHORT"))
        val bridge = PulseNavBridge(MsgMessenger(), ai = ai)
        val m = addMessage()
        check(msgCall(bridge, BridgeContract.CMD_GET_MESSAGE_TEXT, mapOf("id" to m.id)) ==
            listOf(listOf("success", SECRET_BODY)))
        check(msgCall(bridge, BridgeContract.CMD_MARK_READ, mapOf("id" to m.id)) == listOf(listOf("success", true)))
        check(msgCall(bridge, BridgeContract.CMD_MARK_READ, mapOf("id" to m.id)) == listOf(listOf("success", true)))
        check(MessageStore.get(m.id)!!.unread.not())

        val replies = msgCall(bridge, BridgeContract.CMD_SUMMARIZE_MESSAGE, summarizeArgs(id = m.id))
        check(replies == listOf(listOf("success", mapOf("summary" to "SHORT", "route" to BridgeContract.ROUTE_CLOUD)))) {
            "$replies"
        }
        check(ai.lastBody == SECRET_BODY)
        val onDevice = msgCall(bridge, BridgeContract.CMD_SUMMARIZE_MESSAGE, summarizeArgs(id = m.id, mode = "ONLY_ON_DEVICE"))
        check(onDevice == listOf(listOf("success", mapOf("summary" to "SHORT", "route" to BridgeContract.ROUTE_ON_DEVICE))))
    }

    test("summarizeMessage with no result or a failing delegate replies summary null once") {
        for (ai in listOf(MsgAi(FormatResult.NoResult), object : AiDelegate by MsgAi(FormatResult.NoResult) {
            override suspend fun summarizeMessage(body: String, cloudModel: String, inferenceMode: String): FormatResult =
                throw IllegalStateException("boom")
        })) {
            val bridge = PulseNavBridge(MsgMessenger(), ai = ai)
            val m = addMessage(key = "k${System.nanoTime()}")
            val replies = msgCall(bridge, BridgeContract.CMD_SUMMARIZE_MESSAGE, summarizeArgs(id = m.id))
            check(replies == listOf(listOf("success", mapOf("summary" to null, "route" to BridgeContract.ROUTE_ON_DEVICE)))) {
                "$replies"
            }
        }
    }

    test("listMessages maps carry no body, number or reply action") {
        val bridge = PulseNavBridge(MsgMessenger())
        val m = addMessage()
        val replies = msgCall(bridge, BridgeContract.CMD_LIST_MESSAGES, null)
        check(replies.size == 1 && replies[0][0] == "success")
        val list = replies[0][1] as List<*>
        check(list.size == 1)
        val map = list[0] as Map<*, *>
        check(map["id"] == m.id)
        check(map.keys == setOf("id", "appPackage", "appLabel", "sender", "arrivedAtMs", "unread", "canReply")) {
            "${map.keys}"
        }
        check(!map.toString().contains(SECRET_BODY) && !map.toString().contains(SECRET_NUMBER))
    }

    test("store backlog collected before the bridge existed is listed at once") {
        addMessage(key = "a", timestamp = 1L)
        addMessage(key = "b", body = "second", timestamp = 2L)
        val bridge = PulseNavBridge(MsgMessenger())
        val list = msgCall(bridge, BridgeContract.CMD_LIST_MESSAGES, null)[0][1] as List<*>
        check(list.size == 2)
        check((list[0] as Map<*, *>)["sender"] == "Alex")
    }

    test("clearMessages empties the store and replies true once") {
        val bridge = PulseNavBridge(MsgMessenger())
        addMessage()
        check(msgCall(bridge, BridgeContract.CMD_CLEAR_MESSAGES, null) == listOf(listOf("success", true)))
        check(MessageStore.list().isEmpty())
    }

    test("getNotificationAccessState clears the store when access is revoked") {
        addMessage()
        val off = PulseNavBridge(MsgMessenger(), messageSystem = MsgSystem(false))
        check(msgCall(off, BridgeContract.CMD_GET_NOTIFICATION_ACCESS_STATE, null) ==
            listOf(listOf("success", mapOf("granted" to false, "connected" to false))))
        check(MessageStore.list().isEmpty())

        addMessage(key = "again")
        MessageStore.setConnected(true)
        val on = PulseNavBridge(MsgMessenger(), messageSystem = MsgSystem(true))
        check(msgCall(on, BridgeContract.CMD_GET_NOTIFICATION_ACCESS_STATE, null) ==
            listOf(listOf("success", mapOf("granted" to true, "connected" to true))))
        check(MessageStore.list().size == 1)
    }

    test("message event hook is installed by the bridge, tolerates extra fields and is cleared on dispose") {
        val bridge = PulseNavBridge(MsgMessenger())
        check(MessageEvents.emitter != null)
        // No sink is attached, so nothing is delivered; emitting a body-bearing map must not throw.
        MessageEvents.emit(
            mapOf("type" to BridgeContract.EVENT_MESSAGE_POSTED, "id" to "m1", "body" to SECRET_BODY, "number" to SECRET_NUMBER),
        )
        MessageEvents.emit(mapOf("type" to "unknownType", "body" to SECRET_BODY))
        bridge.dispose()
        check(MessageEvents.emitter == null)
    }
})
