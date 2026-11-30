package com.pulsenav.app.notifications

import android.app.Notification
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.os.Bundle
import java.util.concurrent.Callable
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

sealed interface ReplyResult {
    object Handed : ReplyResult
    object NoReplyAction : ReplyResult
    object Expired : ReplyResult
    object Failed : ReplyResult
}

/** Seam over the framework reply action so the result mapping is testable without a PendingIntent. */
fun interface ReplyTransport {
    /** Delivers [text] to the action behind [handle]. Throws [PendingIntent.CanceledException] when the action expired. */
    fun deliver(handle: Any, text: String)
}

/** Production transport: fills the action's RemoteInput(s) and sends its PendingIntent. */
class RemoteInputReplyTransport(private val context: Context) : ReplyTransport {
    override fun deliver(handle: Any, text: String) {
        val action = handle as? Notification.Action ?: throw IllegalArgumentException("not a Notification.Action")
        val inputs = action.remoteInputs
        if (inputs.isNullOrEmpty()) throw IllegalStateException("no remote input")
        val results = Bundle()
        for (input in inputs) results.putCharSequence(input.resultKey, text)
        val fill = Intent()
        RemoteInput.addResultsToIntent(inputs, fill, results)
        val pending = action.actionIntent ?: throw IllegalStateException("no action intent")
        pending.send(context, 0, fill)
    }
}

/**
 * Requirement 10. Hands a reply to the messaging app through the notification's own RemoteInput action.
 * Never throws past this boundary and never logs the text.
 */
class ReplySender(
    private val transport: ReplyTransport,
    private val timeoutMs: Long = TIMEOUT_MS,
    private val executor: ExecutorService = sharedExecutor,
) {
    constructor(context: Context) : this(RemoteInputReplyTransport(context.applicationContext))

    fun send(message: IncomingMessage, text: String): ReplyResult {
        val handle = message.replyActionHandle ?: return ReplyResult.NoReplyAction
        val future = try {
            executor.submit(Callable<ReplyResult> {
                try {
                    transport.deliver(handle, text)
                    ReplyResult.Handed
                } catch (_: PendingIntent.CanceledException) {
                    ReplyResult.Expired
                } catch (_: Exception) {
                    ReplyResult.Failed
                }
            })
        } catch (_: Exception) {
            return ReplyResult.Failed
        }
        return try {
            future.get(timeoutMs, TimeUnit.MILLISECONDS)
        } catch (_: TimeoutException) {
            future.cancel(true)
            ReplyResult.Failed
        } catch (_: Exception) {
            ReplyResult.Failed
        }
    }

    companion object {
        const val TIMEOUT_MS = 1500L
        private val sharedExecutor: ExecutorService = Executors.newCachedThreadPool { r ->
            Thread(r, "pulsenav-reply").apply { isDaemon = true }
        }
    }
}
