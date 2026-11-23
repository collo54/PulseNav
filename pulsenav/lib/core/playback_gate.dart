/// Keeps a fast result from merging with the Press_Confirmation tick
/// (requirement 7.35). Pure, no Flutter imports.
abstract final class PlaybackGate {
  /// `max(0, minGapMs - (resultAt - pressAt))` as a [Duration]. Zero when
  /// [resultAt] is at least [minGapMs] after [pressAt].
  static Duration delayBeforePlayback(
    DateTime pressAt,
    DateTime resultAt, {
    int minGapMs = 500,
  }) {
    final elapsedUs = resultAt.difference(pressAt).inMicroseconds;
    final remainingUs = minGapMs * 1000 - elapsedUs;
    return remainingUs <= 0 ? Duration.zero : Duration(microseconds: remainingUs);
  }
}
