import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/pill_button.dart';
import 'tactile_feedback.dart';

/// [PillButton] wired to the tactile confirmation helper.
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
    this.fullWidth = false,
    this.fill,
    this.visibleLabel,
  });

  final String label;
  final String? visibleLabel;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool edgeAction;
  final bool selected;
  final String? stateText;
  final bool fullWidth;
  final Color? fill;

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
    return PillButton(
      label: widget.label,
      icon: widget.icon,
      edgeAction: widget.edgeAction,
      selected: widget.selected || _flash,
      stateText: _flash ? 'Pressed' : widget.stateText,
      fullWidth: widget.fullWidth,
      fill: widget.fill,
      visibleLabel: widget.visibleLabel,
      onPressed: widget.onPressed,
      onPressedHaptic: _onHaptic,
    );
  }
}
