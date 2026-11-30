import 'morse_haptic_signatures.dart';

/// Pure builders for the six Message_Cues (incoming-message-reader
/// requirement 8). Played through pulseRawWaveform, never built from Morse.
abstract final class MessageHapticSignatures {
  /// Requirement 8.1.
  static HapticWaveform messageReady() => HapticWaveform(
      const [60, 50, 60, 50, 350], const [255, 0, 255, 0, 160]);

  /// Requirement 8.2.
  static HapticWaveform destinationOpened() =>
      HapticWaveform(const [150, 60, 150], const [200, 0, 200]);

  /// Requirement 8.3.
  static HapticWaveform replySent() =>
      HapticWaveform(const [300, 100, 300], const [255, 0, 255]);

  /// Requirement 8.4.
  static HapticWaveform handoffLaunched() =>
      HapticWaveform(const [500, 120, 100], const [160, 0, 255]);

  /// Requirement 8.5.
  static HapticWaveform handoffReturned() =>
      HapticWaveform(const [100, 100, 500], const [255, 0, 120]);

  /// Requirement 8.6.
  static HapticWaveform actionFailed() => HapticWaveform(
      const [500, 100, 500, 100, 500], const [255, 0, 255, 0, 255]);
}
