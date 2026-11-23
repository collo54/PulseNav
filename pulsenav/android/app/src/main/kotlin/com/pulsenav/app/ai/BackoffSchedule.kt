package com.pulsenav.app.ai

/** BUSY retry delays (requirement 6.28): 200, 400, 800 ms by default, doubling each time. */
object BackoffSchedule {
    const val BUDGET_MS = 1500L
    private const val MAX_RETRIES = 3

    /**
     * Returns exactly `maxRetries` delays (clamped to 0..3), each double the previous.
     * The caller stops retrying and falls back once total waiting would exceed [BUDGET_MS];
     * use [withinBudget] for that.
     */
    fun delaysMs(maxRetries: Int = 3, startMs: Long = 200): List<Long> {
        val count = maxRetries.coerceIn(0, MAX_RETRIES)
        val start = startMs.coerceAtLeast(0L)
        return List(count) { start shl it }
    }

    /** The longest prefix of [delays] whose cumulative sum stays within [budgetMs]. */
    fun withinBudget(delays: List<Long>, budgetMs: Long = BUDGET_MS): List<Long> {
        var total = 0L
        val out = ArrayList<Long>(delays.size)
        for (d in delays) {
            total += d
            if (total > budgetMs) break
            out.add(d)
        }
        return out
    }
}
