/// State of one segment of the drill Progress_Track.
enum SegmentState { done, current, upcoming }

/// Segments for a block of [total] prompts at [currentIndex]: the first
/// `currentIndex` are done, the next is current, the rest are upcoming.
///
/// A [currentIndex] equal to [total] means every segment is done (the block
/// is complete). [total] below 1 returns an empty list; the index is clamped
/// to `0..total`.
List<SegmentState> progressSegments(int total, int currentIndex) {
  if (total < 1) return const <SegmentState>[];
  final i = currentIndex.clamp(0, total);
  return List<SegmentState>.generate(total, (k) {
    if (k < i) return SegmentState.done;
    if (k == i) return SegmentState.current;
    return SegmentState.upcoming;
  }, growable: false);
}
