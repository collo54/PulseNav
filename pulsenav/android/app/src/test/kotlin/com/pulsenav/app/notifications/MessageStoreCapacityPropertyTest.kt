package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.arbitrary.map
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 3: Message store de-duplication and capacity invariant.
 *
 * **Validates: Requirements 4.11, 4.12, 5.2, 5.3**
 */
class MessageStoreCapacityPropertyTest : FunSpec({
    data class Post(val key: String, val ts: Long, val body: String)

    fun parsed(p: Post) = ParsedNotification(
        key = p.key, appPackage = "com.app", senderName = "Ann", body = p.body, timestampMs = p.ts,
        senderNumber = null, canReply = false, replyActionHandle = null,
    )

    // Small alphabets force repeated triples; long sequences force eviction past 20.
    val postArb: Arb<Post> = Arb.int(0 until 6 * 4 * 3 * 3).map { seed ->
        Post("k${seed % 6}", (seed / 6 % 4).toLong(), "b${seed / 24 % 3}${seed / 72 % 3}")
    }
    val sequences: Arb<List<Post>> = Arb.list(postArb, 0..80)

    beforeTest { MessageStore.resetForTest() }

    test("no duplicate triples, at most 20 entries, oldest evicted first, ids never reused") {
        checkAll(200, sequences) { posts ->
            MessageStore.resetForTest()
            var tick = 0L
            MessageStore.clock = { tick++ }

            val model = ArrayList<Post>() // newest first
            val seenIds = HashSet<String>()
            for (p in posts) {
                val result = MessageStore.addOrDedupe(parsed(p))
                if (p in model) {
                    check(result == null) { "duplicate $p was accepted" }
                } else {
                    check(result != null) { "distinct $p was rejected" }
                    check(seenIds.add(result.id)) { "id ${result.id} reused" }
                    model.add(0, p)
                    while (model.size > MessageStore.CAPACITY) model.removeAt(model.size - 1)
                }
                val held = MessageStore.list()
                check(held.size <= MessageStore.CAPACITY) { "over capacity: ${held.size}" }
                val triples = held.map { Triple(it.key, it.sourceTimestampMs, it.body) }
                check(triples.toSet().size == triples.size) { "duplicate triple held" }
                check(held.map { Post(it.key, it.sourceTimestampMs, it.body) } == model) {
                    "store diverged from model (oldest-first eviction)"
                }
            }
        }
    }
})
