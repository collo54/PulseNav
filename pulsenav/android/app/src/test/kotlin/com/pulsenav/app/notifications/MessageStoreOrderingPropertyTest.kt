package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 4: Message store ordering invariant.
 *
 * For all sequences of adds, removals and clears, list() is ordered by arrival time newest first,
 * ties broken by most-recently-added first, with no duplicate Message_Id.
 *
 * **Validates: Requirements 5.1, 5.12**
 */
class MessageStoreOrderingPropertyTest : FunSpec({
    fun note(key: Int, ts: Int, body: Int) = ParsedNotification(
        key = "k$key", appPackage = "com.app", senderName = "Ann", body = "b$body", timestampMs = ts.toLong(),
        senderNumber = null, canReply = true, replyActionHandle = Any(),
    )

    fun checkInvariant(trace: String) {
        val list = MessageStore.list()
        check(list.map { it.id }.toSet().size == list.size) { "duplicate id after $trace" }
        check(list.zipWithNext().all { (a, b) -> a.arrivedAtMs >= b.arrivedAtMs }) {
            "not newest-first by arrival after $trace: ${list.map { it.arrivedAtMs }}"
        }
        // Ids are issued in increasing order, so for equal arrival times the more recently added
        // entry (larger id number) must come first.
        check(
            list.zipWithNext().all { (a, b) ->
                a.arrivedAtMs != b.arrivedAtMs || a.id.drop(1).toLong() > b.id.drop(1).toLong()
            },
        ) { "tie not broken by most-recently-added after $trace: ${list.map { it.id }}" }
    }

    beforeTest { MessageStore.resetForTest() }
    afterTest { MessageStore.resetForTest() }

    test("Property 4: list stays newest first, ties by most recent add, ids unique") {
        // Each op: [kind 0..9, a, b, c, clockOffset]. Clock offsets are small so they repeat and
        // go backwards, exercising ties and the monotonic clamp. Small key/body/ts spaces force dedupes.
        val op = Arb.list(Arb.int(0..9), 5..5)
        checkAll(200, Arb.list(op, 1..60)) { ops ->
            MessageStore.resetForTest()
            val trace = StringBuilder()
            ops.forEach { r ->
                val kind = r[0]
                val a = r[1] % 5
                val b = r[2] % 5
                val c = r[3] % 5
                val offset = r[4].toLong()
                MessageStore.clock = { 1000L + offset }
                when {
                    kind <= 5 -> {
                        trace.append("add($a,$b,$c)@$offset;")
                        MessageStore.addOrDedupe(note(a, b, c))
                    }
                    kind <= 6 -> {
                        trace.append("markRead($a);")
                        MessageStore.list().getOrNull(a)?.let { MessageStore.markRead(it.id) }
                    }
                    kind <= 8 -> {
                        trace.append("dropReply($a);")
                        MessageStore.dropReplyActionsForKey("k$a")
                    }
                    else -> {
                        trace.append("clear;")
                        MessageStore.clear()
                    }
                }
                checkInvariant(trace.toString())
            }
        }
    }
})
