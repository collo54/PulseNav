import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/message_disclosures.dart';
import '../../datamodels/message_bridge_models.dart';
import '../../providers/message_consent_provider.dart';
import '../../services/native_bridge_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../haptics/tactile_control.dart';
import '../widgets/editorial_card.dart';
import 'policy_viewer_screen.dart';

/// Visible texts of the Notification_Setup_Screen (incoming-message-reader
/// requirements 3 and 4).
abstract final class NotificationSetupTexts {
  static const String title = 'Message reader setup';
  static const String useAi = 'Use AI summaries';
  static const String keepOnPhone = 'Keep messages on this phone';
  static const String recommended = 'Recommended';
  static const String readPolicy = 'Read the privacy policy';
  static const String consentExplanation =
      '"Use AI summaries" sends the message text (without the sender) to '
      'Google Gemini through Firebase AI Logic when the phone cannot '
      'summarize on the device. "Keep messages on this phone" keeps every '
      'message on the phone and uses the first words of the message when '
      'the phone has no on-device model.';
  static const String aiSwitch = 'AI summaries';
  static const String accessOn = 'Notification access: on';
  static const String accessOff = 'Notification access: off';
  static const String openSettings = 'Open settings';
  static const String openAppInfo = 'Open App info';
  static const String restrictedHelp =
      'If the switch is greyed out, open App info for PulseNav, tap the '
      'menu, and choose Allow restricted settings. Then return and try '
      'again.';
  static const String xiaomiHelp =
      'If messages stop arriving on Xiaomi or Redmi phones, allow '
      'Autostart for PulseNav and set battery use to No restrictions.';
  static const String allowListTitle = 'Messaging apps';
  static const String openSettingsFailed =
      'Could not open Notification access settings. Open Android Settings '
      'manually and choose Notification access.';
  static const String openAppInfoFailed =
      'Could not open App info. Open Android Settings manually, then Apps, '
      'then PulseNav.';
  static const String rebindFailed =
      'Could not reconnect the message listener. Open Android Settings '
      'manually and turn Notification access off and on.';
  static const String allowListFailed =
      'Could not save the messaging app choice. The previous choice is kept.';
  static const String contactsTitle = 'Contacts';
  static const String allowContacts = 'Allow contacts';
  static const String contactsAllowed = 'Contacts: allowed';
  static const String contactsOff = 'Contacts: off';
  static const String contactsDenied =
      'Contacts stay off. Choosing a contact then uses the system picker, '
      'which needs sight or a helper.';
  static const String contactsBlocked =
      'Contacts are blocked. Open App info, choose Permissions, then '
      'Contacts, and allow it.';
  static const String contactsTurnOff = 'To turn contacts off, open App info.';
  static const String contactsRequestFailed =
      'Could not ask for the Contacts permission. Open Android Settings '
      'manually, then Apps, then PulseNav, then Permissions.';
  static String aiAnswer(bool on) => 'AI summaries: ${on ? 'on' : 'off'}';
}

/// Setup and consent screen for the message reader (requirements 3, 4.2,
/// 15.8 and 15.11). The Contacts section and the policy controls belong to
/// later tasks.
///
/// [readerBuilder] builds the MessageReaderScreen route content, so this file
/// has no import of that screen.
class NotificationSetupScreen extends ConsumerStatefulWidget {
  const NotificationSetupScreen({super.key, required this.readerBuilder});

  final WidgetBuilder readerBuilder;

  @override
  ConsumerState<NotificationSetupScreen> createState() =>
      _NotificationSetupScreenState();
}

class _NotificationSetupScreenState
    extends ConsumerState<NotificationSetupScreen> with WidgetsBindingObserver {
  static const Duration _pressLock = Duration(milliseconds: 500);
  static const Duration _rebindGap = Duration(milliseconds: 5000);

  final FocusNode _openSettingsFocus = FocusNode(debugLabel: 'openSettings');
  final GlobalKey _openSettingsKey = GlobalKey();

  bool _accessOn = false;
  bool _openedSettings = false;
  List<AllowedApp> _allowed = const [];
  String? _error;
  String? _answerText;
  int _answerId = 0;
  bool _leaving = false;
  DateTime _settingsLockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _appInfoLockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastRebind;
  bool _allowListBusy = false;
  DateTime _policyLockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _policyOpen = false;
  bool _contactsGranted = false;
  bool _contactsBlocked = false;
  bool _contactsDenied = false;
  bool _contactsBusy = false;
  String? _contactsError;
  DateTime _contactsLockedUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(messageConsentProvider.notifier).load());
      unawaited(_refresh());
      unawaited(_refreshContacts());
      unawaited(_loadAllowed());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _openSettingsFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
      unawaited(_refreshContacts());
    }
  }

  /// Reads the READ_CONTACTS state. Never requests the permission (3.19).
  Future<void> _refreshContacts() async {
    ContactPermissionState? s;
    try {
      s = await ref.read(nativeBridgeServiceProvider).getContactPermissionState();
    } catch (_) {
      s = null; // Shown as off; retried at the next resume (3.23).
    }
    if (!mounted) return;
    setState(() {
      _contactsGranted = s?.granted ?? false;
      _contactsBlocked = !_contactsGranted && (s?.blocked ?? false);
      if (_contactsGranted) {
        _contactsDenied = false;
        _contactsError = null;
      }
    });
  }

  /// Only place that requests READ_CONTACTS (3.17, 3.19).
  Future<void> _allowContacts() async {
    final now = DateTime.now();
    if (_contactsBusy || now.isBefore(_contactsLockedUntil)) return;
    _contactsBusy = true;
    _contactsLockedUntil = now.add(_pressLock);
    ContactPermissionResult? result;
    try {
      result = await ref.read(nativeBridgeServiceProvider).requestContactPermission();
    } catch (_) {
      result = null;
    }
    _contactsBusy = false;
    if (!mounted) return;
    setState(() {
      _contactsError = null;
      _contactsDenied = false;
      switch (result) {
        case ContactPermissionResult.granted:
          _contactsGranted = true;
          _contactsBlocked = false;
        case ContactPermissionResult.blocked:
          _contactsGranted = false;
          _contactsBlocked = true;
        case ContactPermissionResult.denied:
          _contactsGranted = false;
          _contactsDenied = true;
        case null:
          _contactsGranted = false;
          _contactsError = NotificationSetupTexts.contactsRequestFailed;
      }
    });
  }

  // ------------------------------------------------------------- state

  Future<void> _refresh() async {
    NotificationAccessState? access;
    try {
      access = await ref
          .read(nativeBridgeServiceProvider)
          .getNotificationAccessState();
    } catch (_) {
      access = null; // Shown as off; retried at the next resume (3.13).
    }
    if (!mounted) return;
    final granted = access?.granted ?? false;
    setState(() => _accessOn = granted);
    if (access != null && access.granted && !access.connected) {
      await _rebind();
    }
  }

  Future<void> _rebind() async {
    final now = DateTime.now();
    final last = _lastRebind;
    if (last != null && now.difference(last) < _rebindGap) return;
    _lastRebind = now;
    var ok = false;
    try {
      ok = await ref.read(nativeBridgeServiceProvider).rebindListener();
    } catch (_) {}
    if (!ok && mounted) setState(() => _error = NotificationSetupTexts.rebindFailed);
  }

  Future<void> _loadAllowed() async {
    try {
      final apps = await ref.read(nativeBridgeServiceProvider).getAllowedApps();
      if (mounted) setState(() => _allowed = apps);
    } catch (_) {
      // The list stays empty; the next open retries.
    }
  }

  // ----------------------------------------------------------- actions

  void _openSettings() {
    final now = DateTime.now();
    if (now.isBefore(_settingsLockedUntil)) return;
    _settingsLockedUntil = now.add(_pressLock);
    _openedSettings = true;
    unawaited(_runSettingsCall(
      () => ref.read(nativeBridgeServiceProvider).openNotificationAccessSettings(),
      NotificationSetupTexts.openSettingsFailed,
    ));
  }

  void _openAppInfo() {
    final now = DateTime.now();
    if (now.isBefore(_appInfoLockedUntil)) return;
    _appInfoLockedUntil = now.add(_pressLock);
    unawaited(_runSettingsCall(
      () => ref.read(nativeBridgeServiceProvider).openAppInfoSettings(),
      NotificationSetupTexts.openAppInfoFailed,
    ));
  }

  Future<void> _runSettingsCall(
    Future<bool> Function() call,
    String failureText,
  ) async {
    var ok = false;
    try {
      ok = await call();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _error = ok ? null : failureText);
  }

  /// Opens the privacy policy. Touches no consent or permission state.
  void _openPolicy() {
    final now = DateTime.now();
    if (now.isBefore(_policyLockedUntil) || _policyOpen) return;
    _policyLockedUntil = now.add(_pressLock);
    _policyOpen = true;
    unawaited(Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(
          builder: (_) =>
              const PolicyViewerScreen(document: PolicyDocument.privacy),
        ))
        .whenComplete(() => _policyOpen = false));
  }

  void _onConsent(AiSummaryConsent consent) {
    if (_leaving) return;
    // The state changes synchronously; persistence continues in background.
    unawaited(ref.read(messageConsentProvider.notifier).setConsent(consent));
    if (_accessOn) {
      _leaving = true;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: widget.readerBuilder),
      );
      return;
    }
    setState(() {
      _answerText =
          NotificationSetupTexts.aiAnswer(consent == AiSummaryConsent.on);
      _answerId++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openSettingsFocus.requestFocus();
      final ctx = _openSettingsKey.currentContext;
      if (ctx != null) {
        unawaited(Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 150)));
      }
    });
  }

  void _onSwitch(bool on) {
    unawaited(ref.read(messageConsentProvider.notifier).setConsent(
        on ? AiSummaryConsent.on : AiSummaryConsent.off));
  }

  Future<void> _setAllowed(int index, bool enabled) async {
    if (_allowListBusy) return;
    _allowListBusy = true;
    final previous = _allowed;
    final next = [
      for (var i = 0; i < previous.length; i++)
        i == index
            ? AllowedApp(
                package: previous[i].package,
                label: previous[i].label,
                enabled: enabled)
            : previous[i],
    ];
    setState(() {
      _allowed = next;
      _error = null;
    });
    var ok = false;
    try {
      ok = await ref.read(nativeBridgeServiceProvider).setAllowedApps(next);
    } catch (_) {}
    _allowListBusy = false;
    if (!mounted || ok) return;
    setState(() {
      _allowed = previous;
      _error = NotificationSetupTexts.allowListFailed;
    });
  }

  // ------------------------------------------------------------- build

  TextStyle _bodyStyle(AppColorPalette p) =>
      AppTypography.body.copyWith(fontSize: 16, color: p.ink);

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final consent = ref.watch(messageConsentProvider).summaryConsent;
    final body = _bodyStyle(p);
    const gap = SizedBox(height: AppSpacing.md);

    final showRestricted = !_accessOn && _openedSettings;

    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        title: const Text(NotificationSetupTexts.title),
        backgroundColor: p.canvas,
        foregroundColor: p.ink,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Prominent_Disclosure: first TalkBack focus.
              EditorialCard(
                child: Semantics(
                  container: true,
                  child: Text(ProminentDisclosure.text, style: body),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              // Policy entry point (requirement 23.2): not a consent answer.
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TactileControl(
                  label: NotificationSetupTexts.readPolicy,
                  stateText: '',
                  onPressed: _openPolicy,
                ),
              ),
              gap,
              // 2. Consent Pill_Controls, neither selected nor focused.
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TactileControl(
                    label: NotificationSetupTexts.useAi,
                    stateText: '',
                    onPressed: () => _onConsent(AiSummaryConsent.on),
                  ),
                  Text(
                    NotificationSetupTexts.recommended,
                    style: body.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TactileControl(
                  label: NotificationSetupTexts.keepOnPhone,
                  stateText: '',
                  onPressed: () => _onConsent(AiSummaryConsent.off),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(NotificationSetupTexts.consentExplanation, style: body),
              if (_answerText != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  key: ValueKey<int>(_answerId),
                  liveRegion: true,
                  child: Text(_answerText!,
                      style: body.copyWith(fontWeight: FontWeight.w700)),
                ),
              ],
              gap,
              // 3. "AI summaries" switch, once answered.
              if (consent != AiSummaryConsent.unanswered) ...[
                _SwitchRow(
                  label: NotificationSetupTexts.aiSwitch,
                  value: consent == AiSummaryConsent.on,
                  style: body,
                  onChanged: _onSwitch,
                ),
                gap,
              ],
              // 4. Access state, settings, help.
              Semantics(
                liveRegion: true,
                child: Text(
                  _accessOn
                      ? NotificationSetupTexts.accessOn
                      : NotificationSetupTexts.accessOff,
                  style: body.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Focus(
                  key: _openSettingsKey,
                  focusNode: _openSettingsFocus,
                  child: TactileControl(
                    label: NotificationSetupTexts.openSettings,
                    stateText: '',
                    onPressed: _openSettings,
                  ),
                ),
              ),
              if (showRestricted) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(NotificationSetupTexts.restrictedHelp, style: body),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TactileControl(
                    label: NotificationSetupTexts.openAppInfo,
                    stateText: '',
                    onPressed: _openAppInfo,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(_error!, style: body),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Text(NotificationSetupTexts.xiaomiHelp, style: body),
              gap,
              // 5. Allow-list switches.
              if (_allowed.isNotEmpty) ...[
                Semantics(
                  header: true,
                  child: Text(NotificationSetupTexts.allowListTitle,
                      style: AppTypography.cardTitle.copyWith(color: p.ink)),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (var i = 0; i < _allowed.length; i++)
                  _SwitchRow(
                    label: _allowed[i].label.isEmpty
                        ? _allowed[i].package
                        : _allowed[i].label,
                    value: _allowed[i].enabled,
                    style: body,
                    onChanged: (v) => unawaited(_setAllowed(i, v)),
                  ),
              ],
              gap,
              // 6. Contacts section, independent of consent (3.24).
              Semantics(
                header: true,
                child: Text(NotificationSetupTexts.contactsTitle,
                    style: AppTypography.cardTitle.copyWith(color: p.ink)),
              ),
              const SizedBox(height: AppSpacing.xs),
              EditorialCard(
                child: Semantics(
                  container: true,
                  focusable: true,
                  child: Text(ContactsDisclosure.text, style: body),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              // No other control may sit between the disclosure and
              // "Allow contacts" (requirement 3.16).
              if (!_contactsGranted && !_contactsBlocked)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TactileControl(
                    label: NotificationSetupTexts.allowContacts,
                    stateText: '',
                    onPressed: () => unawaited(_allowContacts()),
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  _contactsGranted
                      ? NotificationSetupTexts.contactsAllowed
                      : NotificationSetupTexts.contactsOff,
                  style: body.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (_contactsDenied && !_contactsGranted && !_contactsBlocked) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(NotificationSetupTexts.contactsDenied, style: body),
                ),
              ],
              if (_contactsError != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(_contactsError!, style: body),
                ),
              ],
              if (_contactsBlocked || _contactsGranted) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _contactsBlocked
                      ? NotificationSetupTexts.contactsBlocked
                      : NotificationSetupTexts.contactsTurnOff,
                  style: body,
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TactileControl(
                    label: NotificationSetupTexts.openAppInfo,
                    stateText: '',
                    onPressed: _openAppInfo,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              // Policy entry point (requirement 23.2): not a consent answer.
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TactileControl(
                  label: NotificationSetupTexts.readPolicy,
                  stateText: '',
                  onPressed: _openPolicy,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A labelled switch with a hit area of at least 56 dp.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.style,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final TextStyle style;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label, style: style),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}
