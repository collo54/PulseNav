package com.pulsenav.app.notifications

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri

sealed interface HandOffResult {
    object Launched : HandOffResult
    object NoApp : HandOffResult
    object Failed : HandOffResult
}

/** Seam over `Context.startActivity` so the result mapping is testable. */
fun interface ActivityStarter {
    /** Throws [ActivityNotFoundException] when no app can handle the intent. */
    fun start(intent: Intent)
}

/**
 * Requirement 11.3 to 11.8. Opens the user's own messaging app with the text prefilled. PulseNav
 * never sends the SMS itself. Never throws past this boundary and never logs the number or text.
 */
class HandOffLauncher(private val starter: ActivityStarter) {
    constructor(context: Context) : this(ContextActivityStarter(context.applicationContext))

    fun launchSmsCompose(phoneNumber: String, text: String): HandOffResult =
        launch(buildSmsIntent(phoneNumber, text))

    fun shareText(text: String): HandOffResult {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        return launch(Intent.createChooser(send, null))
    }

    private fun launch(intent: Intent): HandOffResult = try {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        starter.start(intent)
        HandOffResult.Launched
    } catch (_: ActivityNotFoundException) {
        HandOffResult.NoApp
    } catch (_: Exception) {
        HandOffResult.Failed
    }

    companion object {
        fun buildSmsIntent(phoneNumber: String, text: String): Intent =
            Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + Uri.encode(phoneNumber))).apply {
                putExtra("sms_body", text)
            }
    }
}

private class ContextActivityStarter(private val context: Context) : ActivityStarter {
    override fun start(intent: Intent) = context.startActivity(intent)
}
