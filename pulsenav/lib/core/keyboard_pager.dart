import 'keyboard_character_list.dart';

/// One 2x2 page: top-left, top-right, bottom-left, bottom-right.
/// An empty string means the quadrant is empty.
class KeyboardPage {
  const KeyboardPage(
    this.topLeft,
    this.topRight,
    this.bottomLeft,
    this.bottomRight,
  );

  final String topLeft, topRight, bottomLeft, bottomRight;

  List<String> get quadrants => [topLeft, topRight, bottomLeft, bottomRight];

  @override
  bool operator ==(Object other) =>
      other is KeyboardPage &&
      other.topLeft == topLeft &&
      other.topRight == topRight &&
      other.bottomLeft == bottomLeft &&
      other.bottomRight == bottomRight;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomLeft, bottomRight);

  @override
  String toString() =>
      'KeyboardPage($topLeft, $topRight, $bottomLeft, $bottomRight)';
}

enum PageStepResult { changed, limit }

abstract final class KeyboardPager {
  static const int firstPage = 1;
  static const int lastPage = 11;
  static const int _perPage = 4;

  /// Returns null outside [firstPage] to [lastPage].
  static KeyboardPage? pageAt(int page) {
    if (page < firstPage || page > lastPage) return null;
    final chars = KeyboardCharacterList.characters;
    final start = (page - 1) * _perPage;
    String at(int i) => start + i < chars.length ? chars[start + i] : '';
    return KeyboardPage(at(0), at(1), at(2), at(3));
  }

  /// At [lastPage] the page stays and the result is [PageStepResult.limit].
  static (int, PageStepResult) next(int page) {
    if (page >= lastPage) return (lastPage, PageStepResult.limit);
    final n = page < firstPage ? firstPage : page + 1;
    return (n, PageStepResult.changed);
  }

  /// At [firstPage] the page stays and the result is [PageStepResult.limit].
  static (int, PageStepResult) previous(int page) {
    if (page <= firstPage) return (firstPage, PageStepResult.limit);
    final p = page > lastPage ? lastPage : page - 1;
    return (p, PageStepResult.changed);
  }
}
