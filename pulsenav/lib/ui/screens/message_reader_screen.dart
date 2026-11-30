import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/reader_volume_action.dart';
import '../../datamodels/incoming_message.dart';
import '../../datamodels/volume_key_event.dart';
import '../../providers/message_reader_provider.dart';
import '../../services/native_bridge_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../haptics/tactile_control.dart';
import '../haptics/tactile_feedback.dart';
import '../message_haptic_signatures.dart';
import '../widgets/editorial_card.dart';
import 'tactile_keyboard_screen.dart';

/// Visible texts of the Message_Reader_Screen (incoming-message-reader
/// requirements 6, 16 and 17).
abstract final class MessageReaderTexts {
  static const String title = 'Messages';
  static const String back = 'Back';
  static const String noMessages = 'No messages yet';
  static const String selected = 'Selected';
  static const String reply = 'Reply';
  static const String clear = 'Clear messages';
  static const String notificationAccess = 'Notification access';
  static const String openSettings = 'Open settings';
  static const String revoked =
      'Notification access is off. Open settings to turn it on.';
  static const String notConnected = 'Reader is not connected';
  static const String reconnect = 'Reconnect';
  static const String readSummary = 'Read summary';
  static const String older = 'Older message';
  static const String newer = 'Newer message';
  static String unread(int n) => 'Unread: $n';
  static String mode(ReaderMode m) => switch (m) {
        ReaderMode.idle => 'Idle',
        ReaderMode.summarizing => 'Summarizing',
        ReaderMode.playing => 'Playing',
      };
}

const int _senderLimit = 40;
const Duration _reconnectLock = Duration(milliseconds: 1000);
const Duration _reconnectCheck = Duration(milliseconds: 5000);
const Duration _arrivalWindow = Duration(milliseconds: 500);

/// Height of the two bottom actions, well above the 56 dp minimum.
const double kReaderActionHeight = 140;

String _cut(String s, int n) => s.length <= n ? s : s.substring(0, n);

/// Arrival time as text: "HH:mm" today, otherwise "dd MMM HH:mm"
/// (requirement 6.3).
String formatMessageTime(int arrivedAtMs, DateTime now) {
  final t = DateTime.fromMillisecondsSinceEpoch(arrivedAtMs);
  String two(int v) => v.toString().padLeft(2, '0');
  final hm = '${two(t.hour)}:${two(t.minute)}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) {
    return hm;
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${two(t.day)} ${months[t.month - 1]} $hm';
}

/// Semantics label of a row (requirement 17.2).
String messageRowLabel(IncomingMessage m, DateTime now) =>
    '${_cut(m.sender, _senderLimit)}, ${m.appLabel}, '
    '${formatMessageTime(m.arrivedAtMs, now)}, '
    '${m.unread ? 'unread' : 'read'}';

/// Lists Incoming_Messages, plays summaries and opens the keyboard in reply
/// mode (requirements 6, 16 and 17).
class MessageReaderScreen extends ConsumerStatefulWidget {
  const MessageReaderScreen({super.key});

  @override
  ConsumerState<MessageReaderScreen> createState() =>
      _MessageReaderScreenState();
}

class _MessageReaderScreenState extends ConsumerState<MessageReaderScreen>
    with WidgetsBindingObserver {
  late final MessageReaderNotifier _notifier;

  String _liveText = '';
  int _liveId = 0;
  int _lastProviderAnnouncement = 0;

  Set<String>? _knownIds;
  int _pendingArrivals = 0;
  String _pendingSender = '';
  Timer? _arrivalTimer;

  DateTime _reconnectLockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _reconnectTimer;
  bool _pushing = false;

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(messageReaderProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    // Provider state may not change while the tree builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifier.open();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _arrivalTimer?.cancel();
    _reconnectTimer?.cancel();
    // Closing changes provider state, which is not allowed while unmounting.
    Future<void>.microtask(_notifier.close);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _notifier.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      _notifier.onAppResumed();
    }
  }

  // --------------------------------------------------------- announcements

  void _announce(String text) {
    if (!mounted) return;
    setState(() {
      _liveText = text;
      _liveId++;
    });
  }

  /// Announces arrivals without the message body (requirements 17.9, 17.10).
  void _onMessages(List<IncomingMessage> list) {
    final known = _knownIds;
    _knownIds = list.map((m) => m.id).toSet();
    if (known == null) return;
    final added = list.where((m) => !known.contains(m.id)).toList();
    if (added.isEmpty) return;
    _pendingArrivals += added.length;
    _pendingSender = _cut(added.first.sender, _senderLimit);
    _arrivalTimer ??= Timer(_arrivalWindow, () {
      _arrivalTimer = null;
      final n = _pendingArrivals;
      final sender = _pendingSender;
      _pendingArrivals = 0;
      if (n >= 2) {
        _announce('$n new messages');
      } else if (n == 1) {
        _announce(sender.isEmpty ? 'New message' : 'New message from $sender');
      }
    });
  }

  // --------------------------------------------------------------- actions

  Future<void> _reply() async {
    if (_pushing) return;
    final target = _notifier.onReply();
    if (target == null) return;
    _pushing = true;
    _notifier.onCovered();
    final navigator = Navigator.of(context);
    await navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TactileKeyboardScreen(replyTarget: target),
      ),
    );
    _pushing = false;
    if (mounted) _notifier.onUncovered();
  }

  void _clear() => unawaited(_notifier.onClearMessages());

  void _openSettings() {
    unawaited(() async {
      try {
        await ref.read(nativeBridgeServiceProvider).openNotificationAccessSettings();
      } catch (_) {}
    }());
  }

  void _reconnect() {
    final now = DateTime.now();
    if (now.isBefore(_reconnectLockedUntil)) return;
    _reconnectLockedUntil = now.add(_reconnectLock);
    final bridge = ref.read(nativeBridgeServiceProvider);
    unawaited(() async {
      try {
        await bridge.rebindListener();
      } catch (_) {}
    }());
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(_reconnectCheck, () {
      if (!mounted) return;
      final s = ref.read(messageReaderProvider);
      if (s.connected || s.accessRevoked) return;
      final w = MessageHapticSignatures.actionFailed();
      unawaited(() async {
        try {
          await bridge.pulseRawWaveform(w.timings, w.amplitudes);
        } catch (_) {}
      }());
    });
  }

  void _older() => _volume(VolumeKeyDirection.down);
  void _newer() => _volume(VolumeKeyDirection.up);

  void _volume(VolumeKeyDirection direction) {
    final s = ref.read(messageReaderProvider);
    if (s.mode == ReaderMode.summarizing) {
      _notifier.onBusyInput();
      return;
    }
    _notifier.onVolumeKey(VolumeKeyEvent(direction: direction));
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    ref.listen<List<IncomingMessage>>(
      messageReaderProvider.select((s) => s.messages),
      (_, next) => _onMessages(next),
    );
    ref.listen<ReaderAnnouncement?>(
      messageReaderProvider.select((s) => s.announcement),
      (_, next) {
        if (next != null && next.id != _lastProviderAnnouncement) {
          _lastProviderAnnouncement = next.id;
          _announce(next.text);
        }
      },
    );

    final s = ref.watch(messageReaderProvider);
    final p = AppColorPalette.of(context);
    final now = DateTime.now();
    final body = AppTypography.body.copyWith(fontSize: 16, color: p.ink);
    final big = AppTypography.body.copyWith(
      fontSize: 24,
      fontWeight: FontWeight.w600,
      color: p.ink,
    );
    final empty = s.messages.isEmpty;
    final busy = s.mode == ReaderMode.summarizing;

    final accessOn = !s.accessRevoked;
    final showDisconnected = accessOn && !s.connected;

    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.canvas,
        foregroundColor: p.ink,
        automaticallyImplyLeading: false,
        leadingWidth: AppSpacing.touchMin + AppSpacing.xs,
        leading: Semantics(
          button: true,
          label: MessageReaderTexts.back,
          excludeSemantics: true,
          sortKey: const OrdinalSortKey(0),
          child: IconButton(
            constraints: const BoxConstraints(
              minWidth: AppSpacing.touchMin,
              minHeight: AppSpacing.touchMin,
            ),
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        title: Semantics(
          header: true,
          child: const Text(MessageReaderTexts.title),
        ),
      ),
      // Reply and Clear messages fill the bottom of the screen as two large
      // halves, easy to find by touch.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.md),
          child: SizedBox(
            height: kReaderActionHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _BigAction(
                    label: MessageReaderTexts.reply,
                    icon: Icons.reply,
                    primary: true,
                    onPressed: busy
                        ? _notifier.onBusyInput
                        : () => unawaited(_reply()),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _BigAction(
                    label: MessageReaderTexts.clear,
                    icon: Icons.delete_sweep_outlined,
                    onPressed: _clearAction,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Live region for announcements (requirements 17.9, 17.10).
              Semantics(
                key: ValueKey<int>(_liveId),
                liveRegion: true,
                label: _liveText,
                child: const SizedBox(height: 0),
              ),
              Semantics(
                sortKey: const OrdinalSortKey(1),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TactileControl(
                    label: MessageReaderTexts.notificationAccess,
                    stateText: accessOn ? 'On' : 'Off',
                    selected: accessOn,
                    onPressed: _openSettings,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (s.accessRevoked) ...[
                EditorialCard(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(MessageReaderTexts.revoked, style: body),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TactileControl(
                    label: MessageReaderTexts.openSettings,
                    stateText: '',
                    onPressed: _openSettings,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (showDisconnected) ...[
                EditorialCard(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(MessageReaderTexts.notConnected, style: body),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TactileControl(
                    label: MessageReaderTexts.reconnect,
                    stateText: '',
                    onPressed: _reconnect,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  Semantics(
                    sortKey: const OrdinalSortKey(2),
                    child: Text(
                      'Mode: ${MessageReaderTexts.mode(s.mode)}',
                      style: body.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    MessageReaderTexts.unread(s.unreadCount),
                    style: body.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _MessageArea(
                state: s,
                big: big,
                body: body,
                empty: empty,
                onTap: () => _notifier.onSingleTap(),
                onDoubleTap: () => unawaited(_reply()),
                onSwipe: busy ? _notifier.onBusyInput : null,
                actions: {
                  CustomSemanticsAction(label: MessageReaderTexts.readSummary):
                      _readSummary,
                  CustomSemanticsAction(label: MessageReaderTexts.reply):
                      () => unawaited(_reply()),
                  CustomSemanticsAction(label: MessageReaderTexts.older):
                      _older,
                  CustomSemanticsAction(label: MessageReaderTexts.newer):
                      _newer,
                  CustomSemanticsAction(label: MessageReaderTexts.clear):
                      _clearAction,
                },
              ),
              const SizedBox(height: AppSpacing.md),
              if (empty)
                Semantics(
                  container: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(MessageReaderTexts.noMessages, style: big),
                      Text('0',
                          style: AppTypography.bigNumber.copyWith(color: p.ink)),
                    ],
                  ),
                )
              else
                for (var i = 0; i < s.messages.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: _MessageRow(
                      message: s.messages[i],
                      selected: i == s.selectedIndex,
                      now: now,
                      body: body,
                    ),
                  ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
      ),
    );
  }

  void _readSummary() {
    final s = ref.read(messageReaderProvider);
    if (s.mode == ReaderMode.summarizing) {
      _notifier.onBusyInput();
      return;
    }
    _notifier.onSingleTap();
  }

  void _clearAction() => _clear();
}

/// The selected message text. A single tap replays or stops, a double tap
/// replies (requirements 6.7, 6.8).
class _MessageArea extends StatelessWidget {
  const _MessageArea({
    required this.state,
    required this.big,
    required this.body,
    required this.empty,
    required this.onTap,
    required this.onDoubleTap,
    required this.onSwipe,
    required this.actions,
  });

  final MessageReaderState state;
  final TextStyle big;
  final TextStyle body;
  final bool empty;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback? onSwipe;
  final Map<CustomSemanticsAction, VoidCallback> actions;

  @override
  Widget build(BuildContext context) {
    final text = state.selectedText;
    final summary = state.summary;
    return Semantics(
      sortKey: const OrdinalSortKey(3),
      container: true,
      customSemanticsActions: actions,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        onHorizontalDragStart: onSwipe == null ? null : (_) => onSwipe!(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.touchMin * 2),
          child: EditorialCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (summary != null) ...[
                  Text('Summary: $summary',
                      style: body.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: AppSpacing.xs),
                ],
                Text(
                  text ?? (empty ? MessageReaderTexts.noMessages : '…'),
                  style: big,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.selected,
    required this.now,
    required this.body,
  });

  final IncomingMessage message;
  final bool selected;
  final DateTime now;
  final TextStyle body;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final sender = _cut(message.sender, _senderLimit);
    return Semantics(
      container: true,
      selected: selected,
      label: messageRowLabel(message, now),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? p.pastelPeriwinkle : p.surface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusField),
            border: Border.all(
              color: selected ? p.outline : p.hairline,
              width: selected ? 1.5 : p.outlineWidth,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (message.unread)
                      Padding(
                        padding:
                            const EdgeInsets.only(right: AppSpacing.xs),
                        child: Text('Unread',
                            style: body.copyWith(
                                fontWeight: FontWeight.w800,
                                color: p.onFill(
                                    selected ? p.pastelPeriwinkle : p.surface))),
                      ),
                    Expanded(
                      child: Text(
                        sender.isEmpty ? message.appLabel : sender,
                        style: body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: p.onFill(
                              selected ? p.pastelPeriwinkle : p.surface),
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  '${message.appLabel}, ${formatMessageTime(message.arrivedAtMs, now)}',
                  style: body.copyWith(
                    color:
                        p.onFill(selected ? p.pastelPeriwinkle : p.surface),
                  ),
                ),
                if (selected)
                  Text(MessageReaderTexts.selected,
                      style: body.copyWith(
                        fontWeight: FontWeight.w800,
                        color: p.onFill(p.pastelPeriwinkle),
                      )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One half of the bottom action bar: a large flat button with an icon, a
/// bold label and the press tick.
class _BigAction extends ConsumerWidget {
  const _BigAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppColorPalette.of(context);
    final fill = primary ? p.pastelPeriwinkle : p.surface;
    final ink = p.onFill(fill);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusTile),
          side: BorderSide(color: p.outline, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            ref.read(tactileFeedbackProvider).tactileConfirm();
            onPressed();
          },
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 40, color: ink),
                const SizedBox(height: AppSpacing.xxs),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: AppTypography.body.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
