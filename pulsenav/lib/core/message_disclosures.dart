import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Prominent_Disclosure: the exact text of requirement 15 criterion 8.
/// Any edit changes [version] and so resets AI_Summary_Consent to
/// unanswered (requirement 15.10). `docs/play-data-disclosure.md` and the
/// hosted privacy page must carry the same text character for character.
class ProminentDisclosure {
  ProminentDisclosure._();

  static const String text =
      "PulseNav Message Reader. To read your incoming messages by touch, "
      "PulseNav asks for Notification access. With it, PulseNav can see the "
      "sender and text of notifications from the messaging apps you choose "
      "below. PulseNav keeps this text in the phone's memory only. It does "
      "not save it and has no server that receives it. If you turn on AI "
      "summaries, the message text, without the sender's name or number, is "
      "sent to Google Gemini through Firebase AI Logic to make a summary of "
      "up to 5 words, unless your phone can do this on the device. When you "
      "reply, PulseNav gives your reply text to the messaging app you reply "
      "in. PulseNav does not read other notifications. You can turn off "
      "Notification access at any time in Android settings. If you turn on "
      "AI recipient assist, your typed text and the names of up to 5 recent "
      "senders are sent to Google Gemini through Firebase AI Logic to pick "
      "who you mean.";

  /// First 16 hex characters of the SHA-256 of [text].
  static final String version =
      sha256.convert(utf8.encode(text)).toString().substring(0, 16);
}

/// Contacts_Disclosure: the exact text of requirement 15 criterion 14.
class ContactsDisclosure {
  ContactsDisclosure._();

  static const String text =
      "PulseNav Contacts. To let you choose who to message by touch, "
      "PulseNav asks to read your contacts. It reads names and phone numbers "
      "on this phone only, to show them on the tactile contact page. "
      "Contacts are never sent to Google Gemini, to any server, or saved by "
      "PulseNav. You can turn this off at any time in Android settings.";
}
