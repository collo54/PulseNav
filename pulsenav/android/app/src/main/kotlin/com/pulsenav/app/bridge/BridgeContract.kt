package com.pulsenav.app.bridge

/**
 * Incoming message reader bridge contract: command names, event types and result strings.
 * Must match the constants in lib/core/app_constants.dart. Defined once here; no inline strings.
 */
object BridgeContract {
    // Commands
    const val CMD_GET_NOTIFICATION_ACCESS_STATE = "getNotificationAccessState"
    const val CMD_OPEN_NOTIFICATION_ACCESS_SETTINGS = "openNotificationAccessSettings"
    const val CMD_OPEN_APP_INFO_SETTINGS = "openAppInfoSettings"
    const val CMD_REBIND_LISTENER = "rebindListener"
    const val CMD_GET_ALLOWED_APPS = "getAllowedApps"
    const val CMD_SET_ALLOWED_APPS = "setAllowedApps"
    const val CMD_LIST_MESSAGES = "listMessages"
    const val CMD_GET_MESSAGE_TEXT = "getMessageText"
    const val CMD_MARK_READ = "markRead"
    const val CMD_CLEAR_MESSAGES = "clearMessages"
    const val CMD_SUMMARIZE_MESSAGE = "summarizeMessage"
    const val CMD_SEND_REPLY = "sendReply"
    const val CMD_LAUNCH_SMS_COMPOSE = "launchSmsCompose"
    const val CMD_SHARE_TEXT = "shareText"
    const val CMD_PICK_CONTACT = "pickContact"
    const val CMD_GET_CONTACT_PERMISSION_STATE = "getContactPermissionState"
    const val CMD_REQUEST_CONTACT_PERMISSION = "requestContactPermission"
    const val CMD_LIST_CONTACT_PAGE = "listContactPage"
    const val CMD_CLEAR_CONTACT_LIST = "clearContactList"

    // Telemetry event types
    const val EVENT_MESSAGE_POSTED = "messagePosted"
    const val EVENT_MESSAGE_REMOVED = "messageRemoved"
    const val EVENT_LISTENER_STATE = "listenerState"

    // sendReply results
    const val RESULT_HANDED = "handed"
    const val RESULT_NO_REPLY_ACTION = "no_reply_action"
    const val RESULT_EXPIRED = "expired"

    // Shared by sendReply, launchSmsCompose, shareText
    const val RESULT_DUPLICATE = "duplicate"
    const val RESULT_FAILED = "failed"

    // launchSmsCompose and shareText results
    const val RESULT_LAUNCHED = "launched"
    const val RESULT_NO_NUMBER = "no_number"
    const val RESULT_NO_APP = "no_app"

    // pickContact results
    const val RESULT_PICKED = "picked"
    const val RESULT_CANCELLED = "cancelled"

    // requestContactPermission results
    const val RESULT_GRANTED = "granted"
    const val RESULT_DENIED = "denied"
    const val RESULT_BLOCKED = "blocked"

    // listContactPage status
    const val STATUS_OK = "ok"
    const val STATUS_NO_PERMISSION = "no_permission"
    const val STATUS_FAILED = "failed"

    // recipient.kind values
    const val RECIPIENT_KIND_MESSAGE_ID = "messageId"
    const val RECIPIENT_KIND_CONTACT_TOKEN = "contactToken"
    const val RECIPIENT_KIND_CONTACT_ENTRY = "contactEntry"

    // summarizeMessage route values
    const val ROUTE_ON_DEVICE = "on_device"
    const val ROUTE_CLOUD = "cloud"
}
