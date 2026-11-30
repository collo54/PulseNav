package com.pulsenav.app.bridge

import com.pulsenav.app.ai.FormatResult
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.kotest.core.spec.style.FunSpec
import java.nio.ByteBuffer
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

private class FakeMessenger : BinaryMessenger {
    override fun send(channel: String, message: ByteBuffer?) {}
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {}
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {}
    override fun setMessageHandler(
        channel: String,
        handler: BinaryMessenger.BinaryMessageHandler?,
        taskQueue: BinaryMessenger.TaskQueue?,
    ) {}
}

/** Records every reply. The latch opens on the first reply so tests can wait for async commands. */
private class RecordingResult : MethodChannel.Result {
    val replies = CopyOnWriteArrayList<List<Any?>>()
    val first = CountDownLatch(1)

    override fun success(result: Any?) { replies.add(listOf("success", result)); first.countDown() }
    override fun error(code: String, message: String?, details: Any?) {
        replies.add(listOf("error", code)); first.countDown()
    }
    override fun notImplemented() { replies.add(listOf("notImplemented")); first.countDown() }

    /** Waits for the first reply, then a short grace period so a duplicate reply would be seen. */
    fun await(): List<List<Any?>> {
        check(first.await(5, TimeUnit.SECONDS)) { "no reply" }
        Thread.sleep(100)
        return replies.toList()
    }
}

private class FakeAi(private val behavior: suspend () -> FormatResult) : AiDelegate {
    var calls = 0
    override suspend fun runSmartGlance(args: Map<String, Any?>): Map<String, Any?> = emptyMap()
    override fun setReadingMode(mode: String) {}
    override fun cancelAll() {}
    override suspend fun formatMessage(text: String, cloudModel: String, inferenceMode: String): FormatResult {
        calls++
        return behavior()
    }
    override suspend fun summarizeMessage(body: String, cloudModel: String, inferenceMode: String): FormatResult =
        FormatResult.NoResult
}

private class FakeScreen(private val failure: Exception? = null) : ScreenDelegate {
    val applied = ArrayList<List<IntArray>>()
    override fun setKeepScreenOn(on: Boolean) {}
    override fun setGestureExclusionRects(rects: List<IntArray>) {
        applied.add(rects)
        failure?.let { throw it }
    }
}

private fun call(bridge: PulseNavBridge, method: String, args: Any?): List<List<Any?>> {
    val result = RecordingResult()
    bridge.onMethodCall(MethodCall(method, args), result)
    return result.await()
}

private fun formatArgs(text: String = "HELLO", mode: String = "PREFER_ON_DEVICE") =
    mapOf("text" to text, "cloudModel" to "gemini-2.5-flash", "inferenceMode" to mode)

private fun rect(l: Int, t: Int, r: Int, b: Int) = mapOf("left" to l, "top" to t, "right" to r, "bottom" to b)

class PulseNavBridgeCommandsTest : FunSpec({
    test("formatMessage with invalid arguments replies invalid_arguments once and skips the delegate") {
        val ai = FakeAi { FormatResult.Ok("x") }
        val bridge = PulseNavBridge(FakeMessenger(), ai = ai)
        val bad = listOf<Any?>(
            null,
            emptyMap<String, Any?>(),
            formatArgs(text = ""),
            formatArgs(mode = "bogus"),
            formatArgs(text = "hello"),
            mapOf("text" to "HELLO"),
        )
        for (args in bad) {
            val replies = call(bridge, "formatMessage", args)
            check(replies == listOf(listOf("error", "invalid_arguments"))) { "args=$args replies=$replies" }
        }
        check(ai.calls == 0)
    }

    test("formatMessage ok reply carries status and text") {
        val bridge = PulseNavBridge(FakeMessenger(), ai = FakeAi { FormatResult.Ok("Hello.") })
        val replies = call(bridge, "formatMessage", formatArgs())
        check(replies == listOf(listOf("success", mapOf("status" to "ok", "text" to "Hello.")))) { "$replies" }
    }

    test("formatMessage noResult reply carries status only") {
        val bridge = PulseNavBridge(FakeMessenger(), ai = FakeAi { FormatResult.NoResult })
        val replies = call(bridge, "formatMessage", formatArgs())
        check(replies == listOf(listOf("success", mapOf("status" to "noResult")))) { "$replies" }
    }

    test("formatMessage delegate failure still yields exactly one noResult reply") {
        val bridge = PulseNavBridge(FakeMessenger(), ai = FakeAi { throw IllegalStateException("boom") })
        val replies = call(bridge, "formatMessage", formatArgs())
        check(replies == listOf(listOf("success", mapOf("status" to "noResult")))) { "$replies" }
    }

    test("formatMessage cancelled by shutdown yields exactly one noResult reply") {
        val started = CountDownLatch(1)
        val bridge = PulseNavBridge(
            FakeMessenger(),
            ai = FakeAi { started.countDown(); kotlinx.coroutines.awaitCancellation() },
        )
        val result = RecordingResult()
        bridge.onMethodCall(MethodCall("formatMessage", formatArgs()), result)
        check(started.await(5, TimeUnit.SECONDS))
        bridge.shutdownHardware()
        val replies = result.await()
        check(replies == listOf(listOf("success", mapOf("status" to "noResult")))) { "$replies" }
    }

    test("setGestureExclusionRects with invalid arguments replies invalid_arguments and applies nothing") {
        val screen = FakeScreen()
        val bridge = PulseNavBridge(FakeMessenger(), screen = screen)
        val bad = listOf<Any?>(
            null,
            mapOf("rects" to "nope"),
            mapOf("rects" to listOf(rect(10, 0, 10, 50))),
            mapOf("rects" to listOf(rect(-1, 0, 10, 50))),
            mapOf("rects" to listOf("x")),
        )
        for (args in bad) {
            val replies = call(bridge, "setGestureExclusionRects", args)
            check(replies == listOf(listOf("error", "invalid_arguments"))) { "args=$args replies=$replies" }
        }
        check(screen.applied.isEmpty())
    }

    test("setGestureExclusionRects with valid rects applies them and replies null once") {
        val screen = FakeScreen()
        val bridge = PulseNavBridge(FakeMessenger(), screen = screen)
        val replies = call(
            bridge,
            "setGestureExclusionRects",
            mapOf("rects" to listOf(rect(0, 0, 100, 800), rect(900, 0, 1000, 800))),
        )
        check(replies == listOf(listOf("success", null))) { "$replies" }
        check(screen.applied.size == 1)
        check(screen.applied[0].map { it.toList() } == listOf(listOf(0, 0, 100, 800), listOf(900, 0, 1000, 800)))
    }

    test("setGestureExclusionRects accepts an empty list and ignores delegate failures") {
        val bridge = PulseNavBridge(FakeMessenger(), screen = FakeScreen(IllegalStateException("window gone")))
        check(call(bridge, "setGestureExclusionRects", mapOf("rects" to emptyList<Any>())) ==
            listOf(listOf("success", null)))
        check(call(bridge, "setGestureExclusionRects", mapOf("rects" to listOf(rect(0, 0, 10, 10)))) ==
            listOf(listOf("success", null)))
    }
})
