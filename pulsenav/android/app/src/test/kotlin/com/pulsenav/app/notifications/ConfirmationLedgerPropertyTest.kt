package com.pulsenav.app.notifications

import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.checkAll

/**
 * Feature: incoming-message-reader, Property 13: At-most-once send per Confirmation_Id.
 *
 * **Validates: Requirements 10.7, 10.8, 11.16, 11.17, 12.17, 12.30**
 */
class ConfirmationLedgerPropertyTest : FunSpec({
    // Small id range forces repeated ids within a sequence.
    val sequences: Arb<List<Int>> = Arb.list(Arb.int(-5..15), 0..60)

    test("side effect runs at most once per id and at most N times for N distinct ids") {
        checkAll(200, sequences) { ids ->
            val ledger = ConfirmationLedger()
            val effects = HashMap<Int, Int>()
            for (id in ids) {
                if (ledger.tryAccept(id)) effects.merge(id, 1, Int::plus)
            }
            effects.values.all { it == 1 } shouldBe true
            effects.keys shouldBe ids.toSet()
            effects.values.sum() shouldBe ids.toSet().size
        }
    }
})
