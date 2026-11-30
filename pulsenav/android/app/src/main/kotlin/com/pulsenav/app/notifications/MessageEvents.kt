package com.pulsenav.app.notifications

/**
 * Late-bound hook from the listener to the bridge's telemetry sink. The bridge installs [emitter]
 * when it is constructed and clears it on shutdown; while it is null (no engine) events are dropped.
 * Events never carry a body, number or contact name (requirement 14.2).
 */
object MessageEvents {
    @Volatile
    var emitter: ((Map<String, Any?>) -> Unit)? = null

    fun emit(event: Map<String, Any?>) {
        try {
            emitter?.invoke(event)
        } catch (_: Throwable) {
        }
    }
}
