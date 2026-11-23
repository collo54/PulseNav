import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../datamodels/tactile_read_result.dart';
import '../../providers/ai_reader_provider.dart';
import '../haptics/tactile_control.dart';
import '../haptics/tactile_feedback.dart';

/// Edge-anchored (72dp) Deep Verify button. Busy state is shown by icon and
/// text; taps are ignored while any Smart Glance or Deep Verify request runs.
class DeepVerifyButton extends ConsumerWidget {
  const DeepVerifyButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(aiReaderProvider.select((s) => s.busy));
    final deepBusy =
        ref.watch(aiReaderProvider.select((s) => s.deepVerifyBusy));
    return TactileControl(
      label: 'Deep Verify',
      icon: deepBusy ? Icons.hourglass_top : Icons.manage_search,
      edgeAction: true,
      fullWidth: true,
      selected: deepBusy,
      stateText: deepBusy ? 'Verifying' : (busy ? 'Busy' : 'Ready'),
      onPressed: busy
          ? null
          : () => unawaited(
              ref.read(aiReaderProvider.notifier).triggerDeepVerify()),
    );
  }
}

/// Detects a two-finger press held for [holdDuration] without lifting, using
/// raw pointer tracking so it does not compete in the gesture arena. Active
/// only in Smart Glance mode. Fires once per hold.
class DeepVerifyLongPressDetector extends ConsumerStatefulWidget {
  const DeepVerifyLongPressDetector({super.key, required this.child});

  static const Duration holdDuration = Duration(milliseconds: 800);

  final Widget child;

  @override
  ConsumerState<DeepVerifyLongPressDetector> createState() =>
      _DeepVerifyLongPressDetectorState();
}

class _DeepVerifyLongPressDetectorState
    extends ConsumerState<DeepVerifyLongPressDetector> {
  final Set<int> _pointers = <int>{};
  Timer? _timer;

  void _down(PointerDownEvent e) {
    _pointers.add(e.pointer);
    if (_pointers.length == 2) {
      _timer?.cancel();
      _timer = Timer(DeepVerifyLongPressDetector.holdDuration, _fire);
    } else if (_pointers.length > 2) {
      _timer?.cancel();
    }
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length != 2) _timer?.cancel();
  }

  void _fire() {
    if (!mounted || _pointers.length != 2) return;
    final reader = ref.read(aiReaderProvider);
    if (reader.mode != ReadingMode.smartGlance || reader.busy) return;
    ref.read(tactileFeedbackProvider).tactileConfirm();
    unawaited(ref.read(aiReaderProvider.notifier).triggerDeepVerify());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: widget.child,
    );
  }
}
