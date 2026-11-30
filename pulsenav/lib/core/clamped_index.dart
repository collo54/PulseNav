/// Pure index stepping that never leaves 0..length-1 and never wraps
/// (requirement 6.15). No Flutter imports.
abstract final class ClampedIndex {
  /// Returns [index] moved by [delta], clamped to 0..length-1.
  /// Returns null when [length] is 0 or less (no valid index).
  /// An [index] outside the range is clamped first.
  static int? step(int index, int length, int delta) {
    if (length <= 0) return null;
    final next = index + delta;
    if (next < 0) return 0;
    if (next > length - 1) return length - 1;
    return next;
  }
}
