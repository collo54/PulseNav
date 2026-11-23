import '../datamodels/tactile_category.dart';

/// A vibration waveform. [timings] alternate vibrate, pause, vibrate, ...
/// (always starting with a vibrate). [amplitudes] has the same length;
/// pauses have amplitude 0.
class HapticWaveform {
  final List<int> timings;
  final List<int> amplitudes;

  HapticWaveform(List<int> timings, List<int> amplitudes)
      : timings = List.unmodifiable(timings),
        amplitudes = List.unmodifiable(amplitudes);

  @override
  bool operator ==(Object other) =>
      other is HapticWaveform &&
      _listEq(timings, other.timings) &&
      _listEq(amplitudes, other.amplitudes);

  @override
  int get hashCode => Object.hash(Object.hashAll(timings), Object.hashAll(amplitudes));

  @override
  String toString() => 'HapticWaveform($timings, $amplitudes)';

  static bool _listEq(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Pure builders for Activity-Start, reset and Category_Prefix patterns.
abstract final class MorseHapticSignatures {
  static const int pulseMs = 100;
  static const int gapMs = 100;
  static const int pulseAmplitude = 200;
  static const int resetMs = 1200;
  static const int resetAmplitude = 230;
  static const int priceLowAmplitude = 120;
  static const int priceHighAmplitude = 220;
  static const int prefixAmplitude = 200;

  /// [index] pulses (1..4) of 100 ms at amplitude 200 with 100 ms gaps.
  /// Throws [ArgumentError] outside 1..4.
  static HapticWaveform activityStart(int index) {
    if (index < 1 || index > 4) {
      throw ArgumentError.value(index, 'index', 'must be between 1 and 4');
    }
    final timings = <int>[];
    final amplitudes = <int>[];
    for (var i = 0; i < index; i++) {
      if (i > 0) {
        timings.add(gapMs);
        amplitudes.add(0);
      }
      timings.add(pulseMs);
      amplitudes.add(pulseAmplitude);
    }
    return HapticWaveform(timings, amplitudes);
  }

  /// One 1200 ms buzz at amplitude 230.
  static HapticWaveform resetSwipeBuzz() =>
      HapticWaveform(const [resetMs], const [resetAmplitude]);

  static const int hintPulseMs = 300;
  static const int hintGapMs = 150;

  /// "Try Deep Verify" hint: two 300 ms pulses at amplitude 200 with one
  /// 150 ms gap (requirement 2.29).
  static HapticWaveform tryDeepVerifyHint() => HapticWaveform(
        const [hintPulseMs, hintGapMs, hintPulseMs],
        const [pulseAmplitude, 0, pulseAmplitude],
      );

  /// Press_Confirmation: one 40 ms tick at amplitude 255, the same for Volume
  /// Up and Volume Down (requirement 2.35).
  static HapticWaveform pressConfirm() =>
      HapticWaveform(const [40], const [255]);

  /// Busy buzz: one 150 ms pulse at amplitude 150 when a press is ignored
  /// because a request still runs (requirement 2.36).
  static HapticWaveform busyBuzz() => HapticWaveform(const [150], const [150]);

  /// Ready pattern: 60 ms, 80 ms gap, 250 ms at amplitudes 180 and 255 once
  /// the camera runs (requirement 2.37).
  static HapticWaveform readyPattern() =>
      HapticWaveform(const [60, 80, 250], const [180, 0, 255]);

  /// Category_Prefix pattern. [TactileCategory.label] and
  /// [TactileCategory.general] have no prefix (empty waveform).
  static HapticWaveform categoryPrefix(TactileCategory category) {
    switch (category) {
      case TactileCategory.dosage:
        return HapticWaveform(
            const [45, 70, 45], const [prefixAmplitude, 0, prefixAmplitude]);
      case TactileCategory.hazard:
        return HapticWaveform(const [50, 50, 50, 50, 50], const [
          prefixAmplitude,
          0,
          prefixAmplitude,
          0,
          prefixAmplitude
        ]);
      case TactileCategory.price:
        return HapticWaveform(
            const [60, 60, 60], const [priceLowAmplitude, 0, priceHighAmplitude]);
      case TactileCategory.room:
        return HapticWaveform(const [70], const [prefixAmplitude]);
      case TactileCategory.label:
      case TactileCategory.general:
        return HapticWaveform(const [], const []);
    }
  }
}
