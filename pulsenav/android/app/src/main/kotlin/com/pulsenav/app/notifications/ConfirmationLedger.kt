package com.pulsenav.app.notifications

import java.util.concurrent.ConcurrentHashMap

/**
 * Requirements 10.7-10.8, 11.16-11.17, 12.17, 12.30. Process-lifetime, thread-safe set of
 * Confirmation_Ids already acted on.
 */
class ConfirmationLedger {
    private val accepted: MutableSet<Int> = ConcurrentHashMap.newKeySet<Int>()

    /** True on first use of this id; false (duplicate, do nothing) on every later use. */
    fun tryAccept(confirmationId: Int): Boolean = accepted.add(confirmationId)
}
