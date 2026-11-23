import 'package:material_ui/material_ui.dart';

import '../../datamodels/telemetry_frame.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';

/// Live Morse oscilloscope.
///
/// Draws a rolling trace of the telemetry [symbol] stream. Every new
/// [timestampMs] adds one sample and repaints in the same frame, so a pulse
/// start or end shows on the next frame (well inside 20 ms of the frame).
/// Dots and dashes differ by shape and by a text label, never by color alone.
/// Also shows the raw OCR text and the Morse string.
class MorseOscilloscope extends StatefulWidget {
  const MorseOscilloscope({
    super.key,
    required this.symbol,
    required this.timestampMs,
    required this.rawText,
    required this.morseString,
  });

  final MorseSymbol symbol;

  /// Telemetry timestamp of the current sample. A change adds a sample.
  final int timestampMs;
  final String rawText;
  final String morseString;

  /// Number of samples kept in the trace.
  static const int maxSamples = 60;

  @override
  State<MorseOscilloscope> createState() => _MorseOscilloscopeState();
}

class _MorseOscilloscopeState extends State<MorseOscilloscope> {
  final List<MorseSymbol> _samples = [];
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _push();
  }

  @override
  void didUpdateWidget(covariant MorseOscilloscope old) {
    super.didUpdateWidget(old);
    if (old.timestampMs != widget.timestampMs || old.symbol != widget.symbol) {
      _push();
    }
  }

  void _push() {
    _samples.add(widget.symbol);
    if (_samples.length > MorseOscilloscope.maxSamples) {
      _samples.removeAt(0);
    }
    _version++;
  }

  static (IconData, String) _describe(MorseSymbol s) => switch (s) {
        MorseSymbol.dot => (Icons.circle, 'DOT'),
        MorseSymbol.dash => (Icons.horizontal_rule, 'DASH'),
        MorseSymbol.gap => (Icons.space_bar, 'GAP'),
        MorseSymbol.idle => (Icons.pause, 'IDLE'),
      };

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final (icon, name) = _describe(widget.symbol);
    final raw = widget.rawText.isEmpty ? 'none' : widget.rawText;
    final morse = widget.morseString.isEmpty ? 'none' : widget.morseString;
    return Semantics(
      container: true,
      label: 'Morse oscilloscope. Current symbol $name. '
          'Raw text $raw. Morse $morse.',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: AppSpacing.borderRadiusMd,
            border: Border.all(
              color: palette.isHighContrast ? palette.outline : palette.hairline,
              width: palette.isHighContrast ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icon, color: palette.textPrimary),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    name,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              SizedBox(
                height: 72,
                width: double.infinity,
                child: CustomPaint(
                  painter: _TracePainter(
                    samples: List.of(_samples),
                    version: _version,
                    dot: palette.pastelSky,
                    dash: palette.pastelAmber,
                    base: palette.outline,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text('Raw text: $raw',
                  style: TextStyle(color: palette.inkSecondary)),
              Text(
                'Morse: $morse',
                style: AppTypography.morse.copyWith(color: palette.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  _TracePainter({
    required this.samples,
    required this.version,
    required this.dot,
    required this.dash,
    required this.base,
  });

  final List<MorseSymbol> samples;
  final int version;
  final Color dot, dash, base;

  @override
  void paint(Canvas canvas, Size size) {
    final baseY = size.height - 4;
    final basePaint = Paint()
      ..color = base
      ..strokeWidth = 2;
    canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY), basePaint);
    final step = size.width / MorseOscilloscope.maxSamples;
    final start = MorseOscilloscope.maxSamples - samples.length;
    for (var i = 0; i < samples.length; i++) {
      final x = (start + i) * step + step / 2;
      switch (samples[i]) {
        case MorseSymbol.dot:
          final h = size.height * 0.45;
          final p = Paint()
            ..color = dot
            ..strokeWidth = step * 0.6;
          canvas.drawLine(Offset(x, baseY), Offset(x, baseY - h), p);
          canvas.drawCircle(Offset(x, baseY - h), step * 0.9, p);
        case MorseSymbol.dash:
          final h = size.height * 0.85;
          final p = Paint()
            ..color = dash
            ..strokeWidth = step * 0.9;
          canvas.drawLine(Offset(x, baseY), Offset(x, baseY - h), p);
          canvas.drawRect(
            Rect.fromCenter(
                center: Offset(x, baseY - h), width: step * 2.2, height: 3),
            p,
          );
        case MorseSymbol.gap:
        case MorseSymbol.idle:
          break;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TracePainter old) => old.version != version;
}
