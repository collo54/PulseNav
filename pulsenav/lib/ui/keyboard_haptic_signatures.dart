import 'morse_haptic_signatures.dart';

/// Pure builders for the ten Keyboard_Cues (tactile-keyboard requirement 12).
/// Played through pulseRawWaveform, never built from Morse dots and dashes.
abstract final class KeyboardHapticSignatures {
  /// Requirement 12.1.
  static HapticWaveform pageNumberReady() =>
      HapticWaveform(const [200, 100, 80], const [200, 0, 200]);

  /// Requirement 12.2.
  static HapticWaveform scrollTick() =>
      HapticWaveform(const [30], const [120]);

  /// Requirement 12.3.
  static HapticWaveform limitPulse() =>
      HapticWaveform(const [400], const [255]);

  /// Requirement 12.4.
  static HapticWaveform committed() =>
      HapticWaveform(const [25, 40, 25], const [255, 0, 255]);

  /// Requirement 12.5.
  static HapticWaveform deleted() => HapticWaveform(const [250], const [100]);

  /// Requirement 12.6.
  static HapticWaveform cleared() => HapticWaveform(
      const [80, 60, 80, 60, 80], const [255, 0, 180, 0, 100]);

  /// Requirement 12.7.
  static HapticWaveform formattedReady() =>
      HapticWaveform(const [120, 80, 300], const [150, 0, 255]);

  /// Requirement 12.8.
  static HapticWaveform sentShown() => HapticWaveform(
      const [40, 40, 40, 40, 40, 40, 200],
      const [200, 0, 200, 0, 200, 0, 255]);

  /// Requirement 12.9.
  static HapticWaveform offlineFallback() => HapticWaveform(
      const [120, 200, 120, 200, 120], const [120, 0, 120, 0, 120]);

  /// Requirement 12.10.
  static HapticWaveform emptyBuffer() =>
      HapticWaveform(const [90], const [60]);
}
