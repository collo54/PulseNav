import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/accessible_control.dart';
import 'tactile_feedback.dart';

/// [AccessibleControl] wired to the tactile confirmation helper.
///
/// On press it triggers the haptic tick first, then flips a visible
/// "Pressed" state in the same frame, so the change shows within 100 ms even
/// when haptic hardware is unavailable. Haptic failures never block [onPressed].
class TactileControl extends ConsumerStatefulWidget {
  const TactileControl({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.edgeAction = false,
    this.selected = false,
    this.stateText,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool edgeAction;
  final bool selected;
  final String? stateText;

  @override
  ConsumerState<TactileControl> createState() => _TactileControlState();
}

class _TactileControlState extends ConsumerState<TactileControl> {
  static const Duration flashDuration = Duration(milliseconds: 300);
  bool _flash = false;
  Timer? _timer;

  void _onHaptic() {
    ref.read(tactileFeedbackProvider).tactileConfirm();
    _timer?.cancel();
    setState(() => _flash = true);
    _timer = Timer(flashDuration, () {
      if (mounted) setState(() => _flash = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AccessibleControl(
      label: widget.label,
      icon: widget.icon,
      edgeAction: widget.edgeAction,
      selected: widget.selected || _flash,
      stateText: _flash ? 'Pressed' : widget.stateText,
      onPressed: widget.onPressed,
      onPressedHaptic: _onHaptic,
    );
  }
}
