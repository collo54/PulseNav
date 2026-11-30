# PulseNav Play data disclosure

This document is the source of the Google Play Data safety answers and the privacy disclosures for the Message Reader feature. The hosted privacy policy repeats the Data safety answers (a) to (e) below.

Public privacy policy (Privacy_Policy_URL, to enter in the Play Console): https://pulse-nav.web.app/privacy

The hosted Policy_Pages and the in-app Policy_Viewer_Screen show the same text.

## Data types the feature touches

| Data type | Leaves the device? Recipient | Purpose | Retention |
| --- | --- | --- | --- |
| Message text (first 500 characters of one body, only when the user has chosen "Use AI summaries" and the summary is not produced on the device) | Yes, to Google Gemini through Firebase AI Logic (HTTPS). Otherwise nowhere. | Make a summary of up to 5 words | None (memory only, nothing stored) |
| Sender name | Nowhere in the MVP. Only with the optional AI recipient assist (stretch): to Google Gemini through Firebase AI Logic. | Read the message by touch, pick a recipient | None |
| Phone number of a picked contact | Nowhere. Handed to the user's own messaging app on the device when the user chooses an SMS hand-off. | Start a message to the chosen recipient | None |
| Contact names, starred flags and phone numbers read for the Contact page | Nowhere. Processed on the device only, not collected, not shared. | Choose a message recipient by touch | None |
| Reply text | The user's own messaging app, on the device, at the user's request. | Send the reply the user wrote | None |

Contact names and phone numbers are processed on the device only. They are not collected and not shared. They are never sent to Google Gemini or to any server.

## Prominent_Disclosure

PulseNav Message Reader. To read your incoming messages by touch, PulseNav asks for Notification access. With it, PulseNav can see the sender and text of notifications from the messaging apps you choose below. PulseNav keeps this text in the phone's memory only. It does not save it and has no server that receives it. If you turn on AI summaries, the message text, without the sender's name or number, is sent to Google Gemini through Firebase AI Logic to make a summary of up to 5 words, unless your phone can do this on the device. When you reply, PulseNav gives your reply text to the messaging app you reply in. PulseNav does not read other notifications. You can turn off Notification access at any time in Android settings. If you turn on AI recipient assist, your typed text and the names of up to 5 recent senders are sent to Google Gemini through Firebase AI Logic to pick who you mean.

## Contacts_Disclosure

PulseNav Contacts. To let you choose who to message by touch, PulseNav asks to read your contacts. It reads names and phone numbers on this phone only, to show them on the tactile contact page. Contacts are never sent to Google Gemini, to any server, or saved by PulseNav. You can turn this off at any time in Android settings.

## Data safety answers

    <!-- data-safety-answers:start -->
    <ul>
      <li>Messages, under "SMS or MMS" and "Other in-app messages": Collected = yes, only when AI summaries are on and the summary is not produced on the device (the first 500 characters of the message body go to Google Gemini through Firebase AI Logic). Processed ephemerally = yes. Shared = no (Google acts as a service provider that processes the data on behalf of PulseNav). Required or optional = optional. Purpose = App functionality. Encrypted in transit = yes (HTTPS). Deletion = not stored, so nothing to delete.</li>
      <li>Contacts: Collected = no. Shared = no. Names and numbers are processed on the device only and never transmitted.</li>
      <li>Personal info, Name: sender names and contact names are never transmitted in the current version.</li>
      <li>Reply text: passed on the device to the app you chose, at your request. It is not collected by PulseNav (user-initiated transfer).</li>
      <li>App activity and Device or other IDs: unchanged from the existing app and not affected by the Message Reader.</li>
    </ul>
    <!-- data-safety-answers:end -->

Notes for the Play Console form:

- (a) Messages: the user can choose "Keep messages on this phone", so the data is optional.
- (b) Contacts: data processed only on the device need not be declared as collected. The privacy policy lists it.
- (c) Name: if the stretch AI recipient assist ships, Name becomes Collected = yes, processed ephemerally, optional, Purpose = App functionality.
- (d) Reply text: user-initiated transfer to the app the user chose.
- (e) App activity and Device or other IDs: unchanged and not affected by this feature.
