package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.bind
import io.kotest.property.arbitrary.boolean
import io.kotest.property.arbitrary.element
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.arbitrary.long
import io.kotest.property.arbitrary.string
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 11: Contact ordering invariant.
 *
 * **Validates: Requirements 12.5, 12.29**
 */
class ContactOrderingPropertyTest : FunSpec({
    // Small number pool so that contacts and senders collide often; includes long numbers
    // sharing the last 9 digits and empty numbers.
    val numbers: Arb<String> = Arb.element(
        listOf("", "1", "2", "3", "123456789", "0123456789", "9123456789", "555000111", "44555000111"),
    )
    // Small id range forces duplicate ids.
    val contactArb: Arb<RawContact> = Arb.bind(
        Arb.int(0..300),
        Arb.string(0..6),
        Arb.boolean(),
        numbers,
    ) { id, name, starred, phone -> RawContact(id.toLong(), name, starred, phone) }
    val senderArb: Arb<Pair<String, Long>> = Arb.bind(
        numbers,
        Arb.long(0L..1_000_000L),
    ) { n, t -> n to t }

    test("starred, then recent senders, then others; no duplicates; at most 200") {
        checkAll(
            200,
            Arb.list(contactArb, 0..260),
            Arb.list(senderArb, 0..8),
        ) { contacts, senders ->
            val result = ContactOrdering.order(contacts, senders)

            result.size shouldBe result.map { it.id }.toSet().size
            (result.size <= 200) shouldBe true
            (result.map { it.id }.toSet() - contacts.map { it.id }.toSet()).isEmpty() shouldBe true

            fun isRecent(c: RawContact) =
                !c.starred && senders.any { (n, _) -> ContactOrdering.numbersMatch(c.phoneDigits, n) }

            // group rank: 0 starred, 1 recent, 2 other
            val ranks = result.map { c -> if (c.starred) 0 else if (isRecent(c)) 1 else 2 }
            ranks shouldBe ranks.sorted()

            // Nothing is dropped unless the cap is reached.
            val distinct = contacts.map { it.id }.toSet().size
            result.size shouldBe minOf(distinct, 200)
        }
    }
})
