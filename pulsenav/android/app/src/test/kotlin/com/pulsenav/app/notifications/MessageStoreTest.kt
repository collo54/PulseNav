package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec

class MessageStoreTest : FunSpec({
    fun n(key: String = "k", body: String = "hi", ts: Long = 1L, reply: Any? = null) = ParsedNotification(
        key = key, appPackage = "com.app", senderName = "Ann", body = body, timestampMs = ts,
        senderNumber = "+15551234", canReply = reply != null, replyActionHandle = reply,
    )

    beforeTest { MessageStore.resetForTest() }

    test("dedupes by key, timestamp and body") {
        check(MessageStore.addOrDedupe(n()) != null)
        check(MessageStore.addOrDedupe(n()) == null)
        check(MessageStore.addOrDedupe(n(ts = 2L)) != null)
        check(MessageStore.list().size == 2)
    }

    test("caps at 20, newest first, ids never reused") {
        val ids = (1..25).map { MessageStore.addOrDedupe(n(body = "b$it"))!!.id }
        check(ids.toSet().size == 25)
        val list = MessageStore.list()
        check(list.size == 20)
        check(list.first().body == "b25" && list.last().body == "b6")
        check(list.zipWithNext().all { (a, b) -> a.arrivedAtMs >= b.arrivedAtMs })
    }

    test("markRead and getText on unknown ids") {
        val m = MessageStore.addOrDedupe(n())!!
        check(m.unread)
        check(MessageStore.markRead(m.id) && MessageStore.markRead(m.id))
        check(!MessageStore.list().single().unread)
        check(!MessageStore.markRead("nope"))
        check(MessageStore.getText("nope") == null)
        check(MessageStore.getText(m.id) == "hi")
    }

    test("dropReplyActionsForKey keeps entries and clears canReply") {
        val m = MessageStore.addOrDedupe(n(reply = Any()))!!
        check(m.canReply)
        check(MessageStore.dropReplyActionsForKey("k") == listOf(m.id))
        check(MessageStore.list().single().let { !it.canReply })
        check(MessageStore.dropReplyActionsForKey("k").isEmpty())
    }

    test("clear and revocation empty the store and summary cache") {
        val m = MessageStore.addOrDedupe(n())!!
        MessageStore.cacheSummary(m.id, SummaryCacheEntry("HI", "on_device"))
        check(MessageStore.cachedSummary(m.id) != null)
        MessageStore.onNotificationAccessRevoked()
        check(MessageStore.list().isEmpty() && MessageStore.cachedSummary(m.id) == null)
    }

    test("Dart map has no body, number or reply handle") {
        val map = MessageStore.addOrDedupe(n(reply = Any()))!!.toDartMap()
        check(map.keys == setOf("id", "appPackage", "appLabel", "sender", "arrivedAtMs", "unread", "canReply"))
    }

    test("body is truncated to 500 characters") {
        MessageStore.addOrDedupe(n(body = "x".repeat(600)))
        check(MessageStore.list().single().body.length == 500)
    }
})
