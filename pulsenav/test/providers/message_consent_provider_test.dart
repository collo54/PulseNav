import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/message_disclosures.dart';
import 'package:pulsenav/datamodels/route_event.dart';
import 'package:pulsenav/providers/message_consent_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _container(Map<String, Object> initial) async {
  SharedPreferences.setMockInitialValues(initial);
  final c = ProviderContainer();
  addTearDown(c.dispose);
  await c.read(messageConsentProvider.notifier).ready;
  return c;
}

void main() {
  test('disclosure constants match requirement 15 text', () {
    final file = File('../.kiro/specs/incoming-message-reader/requirements.md');
    if (!file.existsSync()) return; // spec folder not present
    final doc = file.readAsStringSync();
    expect(doc, contains('"${ProminentDisclosure.text}"'));
    expect(doc, contains('"${ContactsDisclosure.text}"'));
  });

  test('version is 16 hex characters', () {
    expect(ProminentDisclosure.version, matches(RegExp(r'^[0-9a-f]{16}$')));
  });

  test('inferenceModeFor allows cloud only when consent is on', () {
    expect(inferenceModeFor(AiSummaryConsent.on),
        InferenceModeName.PREFER_ON_DEVICE);
    expect(inferenceModeFor(AiSummaryConsent.off),
        InferenceModeName.ONLY_ON_DEVICE);
    expect(inferenceModeFor(AiSummaryConsent.unanswered),
        InferenceModeName.ONLY_ON_DEVICE);
  });

  test('starts unanswered and survives a restart once answered', () async {
    var c = await _container({});
    expect(c.read(messageConsentProvider).summaryConsent,
        AiSummaryConsent.unanswered);
    await c
        .read(messageConsentProvider.notifier)
        .setConsent(AiSummaryConsent.on);
    final prefs = await SharedPreferences.getInstance();
    final stored = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
    c = await _container(stored);
    expect(c.read(messageConsentProvider).summaryConsent, AiSummaryConsent.on);
  });

  test('disclosure version change resets consent and assist, and persists',
      () async {
    final c = await _container({
      MessageConsentNotifier.consentKey: 'on',
      MessageConsentNotifier.versionKey: 'oldversion000000',
      MessageConsentNotifier.assistKey: true,
    });
    final s = c.read(messageConsentProvider);
    expect(s.summaryConsent, AiSummaryConsent.unanswered);
    expect(s.recipientAssist, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(MessageConsentNotifier.consentKey), isNull);
    expect(prefs.getBool(MessageConsentNotifier.assistKey), isFalse);
  });

  test('recipient assist persists, and unanswered cannot be set', () async {
    var c = await _container({});
    final n = c.read(messageConsentProvider.notifier);
    await n.setConsent(AiSummaryConsent.unanswered);
    expect(c.read(messageConsentProvider).summaryConsent,
        AiSummaryConsent.unanswered);
    await n.setRecipientAssist(true);
    final prefs = await SharedPreferences.getInstance();
    final stored = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
    c = await _container(stored);
    expect(c.read(messageConsentProvider).recipientAssist, isTrue);
  });

  test('an unknown stored consent value reads as unanswered', () async {
    final c = await _container({
      MessageConsentNotifier.consentKey: 'maybe',
      MessageConsentNotifier.versionKey: ProminentDisclosure.version,
    });
    expect(c.read(messageConsentProvider).summaryConsent,
        AiSummaryConsent.unanswered);
  });

  test('switch change counts as an answer and stores the current version',
      () async {
    final c = await _container({});
    final n = c.read(messageConsentProvider.notifier);
    await n.setConsent(AiSummaryConsent.off);
    expect(c.read(messageConsentProvider).summaryConsent,
        AiSummaryConsent.off);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(MessageConsentNotifier.versionKey),
        ProminentDisclosure.version);
  });
}
