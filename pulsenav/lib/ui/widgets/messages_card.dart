import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/keyboard_provider.dart';
import '../../providers/message_consent_provider.dart';
import '../../providers/messages_card_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../chip_style.dart';
import '../haptics/tactile_feedback.dart';
import '../screens/message_reader_screen.dart';
import '../screens/notification_setup_screen.dart';
import 'accessible_control.dart';
import 'editorial_card.dart';
import 'status_chip.dart';

/// Visible texts of the "Messages" card (incoming-message-reader 2.1, 2.2).
abstract final class MessagesCardTexts {
  static const String title = 'Messages';
  static const String accessOn = 'Access on';
  static const String accessOff = 'Access off';
  static const String open = 'Open message reader';
  static String unread(int n) => 'Unread: $n';
}

/// The Tune tab "Messages" card: Notification access chip, unread count and
/// the "Open message reader" control. It refreshes when the app resumes.
class MessagesCard extends ConsumerStatefulWidget {
  const MessagesCard({super.key});

  @override
  ConsumerState<MessagesCard> createState() => _MessagesCardState();
}

class _MessagesCardState extends ConsumerState<MessagesCard>
    with WidgetsBindingObserver {
  DateTime? _lastOpenAt;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(messagesCardStateProvider);
    }
  }

  /// Ignores a second press within 500 ms and while the pushed route is open.
  /// The access state is read fresh so the route never uses a stale chip.
  Future<void> _openDebounced() async {
    final now = ref.read(keyboardClockProvider)();
    final last = _lastOpenAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 500)) {
      return;
    }
    if (_open) return;
    _lastOpenAt = now;
    _open = true;
    try {
      ref.invalidate(messagesCardStateProvider);
      final MessagesCardState card;
      try {
        card = await ref.read(messagesCardStateProvider.future);
      } catch (_) {
        return;
      }
      try {
        await ref.read(messageConsentProvider.notifier).ready;
      } catch (_) {
        // Unanswered is the safe default.
      }
      if (!mounted) return;
      final answered = ref.read(messageConsentProvider).summaryConsent !=
          AiSummaryConsent.unanswered;
      final WidgetBuilder builder = card.accessOn && answered
          ? (_) => const MessageReaderScreen()
          : (_) => NotificationSetupScreen(
                readerBuilder: (_) => const MessageReaderScreen(),
              );
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: builder),
      );
    } finally {
      _open = false;
      _lastOpenAt = null;
      if (mounted) ref.invalidate(messagesCardStateProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final card = ref.watch(messagesCardStateProvider).value ??
        MessagesCardState.off;
    final text =
        card.accessOn ? MessagesCardTexts.accessOn : MessagesCardTexts.accessOff;
    final unreadText = MessagesCardTexts.unread(card.unread);
    return EditorialCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              MessagesCardTexts.title,
              style: AppTypography.cardTitle.copyWith(color: palette.ink),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusChip(
                icon: card.accessOn ? Icons.check_circle : Icons.info_outline,
                text: text,
                semanticsLabel: 'Notification $text',
                fill: card.accessOn ? ChipFill.mint : ChipFill.amber,
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  unreadText,
                  style: AppTypography.cardTitle.copyWith(color: palette.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          SizedBox(
            width: double.infinity,
            child: AccessibleControl(
              label: MessagesCardTexts.open,
              icon: Icons.mark_chat_unread,
              fullWidth: true,
              stateText: 'Ready',
              onPressedHaptic: () =>
                  ref.read(tactileFeedbackProvider).tactileConfirm(),
              onPressed: () => unawaited(_openDebounced()),
            ),
          ),
        ],
      ),
    );
  }
}
