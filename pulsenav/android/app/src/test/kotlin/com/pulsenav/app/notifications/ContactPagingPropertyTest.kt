package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.arbitrary.map
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 10: Contact paging partition invariant.
 *
 * **Validates: Requirements 12.7, 12.28**
 */
class ContactPagingPropertyTest : FunSpec({
    // Unique tokens make "appears on exactly one page" checkable.
    val entryLists: Arb<List<ContactEntry>> = Arb.list(Arb.int(0..9999), 0..200).map { seeds ->
        seeds.mapIndexed { i, s -> ContactEntry("t$i", "Name $s", "NAME $s") }
    }

    test("pages partition the list in order with page size 4") {
        checkAll(200, entryLists) { entries ->
            val pages = ContactPaging.pages(entries, 4)

            pages.flatten() shouldBe entries
            pages.flatten().map { it.token }.toSet().size shouldBe entries.size
            pages.dropLast(1).all { it.size == 4 } shouldBe true
            if (entries.isEmpty()) {
                pages.isEmpty() shouldBe true
            } else {
                (pages.last().size in 1..4) shouldBe true
            }
            pages.size shouldBe (entries.size + 3) / 4
        }
    }

    test("default page size is 4") {
        checkAll(100, entryLists) { entries ->
            ContactPaging.pages(entries) shouldBe ContactPaging.pages(entries, 4)
        }
    }
})
