package com.pulsenav.app.notifications

import android.app.PendingIntent
import android.content.ActivityNotFoundException
import io.kotest.core.spec.style.FunSpec
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

private fun message(handle: Any?) = IncomingMessage(
    id = "m1",
    key = "k",
    appPackage = "com.example.chat",
    appLabel = "Chat",
    sender = "Alex",
    body = "hello",
    arrivedAtMs = 1L,
    unread = true,
    senderNumber = "+15551234567",
    replyActionHandle = handle,
)

class ReplyAndHandOffTest : FunSpec({
    test("ReplySender without a reply action returns NoReplyAction and never delivers") {
        var calls = 0
        val sender = ReplySender(ReplyTransport { _, _ -> calls++ })
        check(sender.send(message(null), "hi") === ReplyResult.NoReplyAction)
        check(calls == 0)
    }

    test("ReplySender delivers once with the handle and text and returns Handed") {
        val seen = ArrayList<Pair<Any, String>>()
        val handle = Any()
        val sender = ReplySender(ReplyTransport { h, t -> seen.add(h to t) })
        check(sender.send(message(handle), "on my way") === ReplyResult.Handed)
        check(seen.size == 1 && seen[0].first === handle && seen[0].second == "on my way")
    }

    test("ReplySender maps a cancelled PendingIntent to Expired") {
        val sender = ReplySender(ReplyTransport { _, _ -> throw PendingIntent.CanceledException() })
        check(sender.send(message(Any()), "hi") === ReplyResult.Expired)
    }

    test("ReplySender maps any other exception to Failed without throwing") {
        val sender = ReplySender(ReplyTransport { _, _ -> throw IllegalStateException("boom") })
        check(sender.send(message(Any()), "hi") === ReplyResult.Failed)
    }

    test("ReplySender returns Failed when the transport outlasts the timeout") {
        val release = CountDownLatch(1)
        val executor = Executors.newCachedThreadPool { r -> Thread(r).apply { isDaemon = true } }
        try {
            val sender = ReplySender(
                ReplyTransport { _, _ -> release.await() },
                timeoutMs = 100L,
                executor = executor,
            )
            check(sender.send(message(Any()), "hi") === ReplyResult.Failed)
        } finally {
            release.countDown()
            executor.shutdownNow()
        }
    }

    test("ReplySender returns Failed when the executor rejects the task") {
        val executor = Executors.newSingleThreadExecutor().also { it.shutdown() }
        val sender = ReplySender(ReplyTransport { _, _ -> }, executor = executor)
        check(sender.send(message(Any()), "hi") === ReplyResult.Failed)
    }

    test("HandOffLauncher launchSmsCompose starts one activity and returns Launched") {
        var starts = 0
        val launcher = HandOffLauncher(ActivityStarter { starts++ })
        check(launcher.launchSmsCompose("+15551234567", "hi") === HandOffResult.Launched)
        check(starts == 1)
    }

    test("HandOffLauncher maps ActivityNotFoundException to NoApp") {
        val launcher = HandOffLauncher(ActivityStarter { throw ActivityNotFoundException() })
        check(launcher.launchSmsCompose("+15551234567", "hi") === HandOffResult.NoApp)
    }

    test("HandOffLauncher maps any other exception to Failed") {
        val launcher = HandOffLauncher(ActivityStarter { throw SecurityException("denied") })
        check(launcher.launchSmsCompose("+15551234567", "hi") === HandOffResult.Failed)
    }
})
