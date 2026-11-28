import 'package:flutter/painting.dart';

/// Smallest font size (sp) the Show_Screen uses (requirement 11.3).
const double showScreenMinFontSize = 48;

/// Largest font size (sp) the Show_Screen uses (requirement 11.2).
const double showScreenMaxFontSize = 200;

/// Pure: returns the largest integer size in [48, 200] at which [text] laid
/// out in [box] fits without clipping, or 48 with `needsScroll` true when even
/// 48 does not fit (requirements 11.2, 11.3).
///
/// Laid-out height is non-decreasing in font size for a fixed width, so a
/// binary search finds the largest fitting size in at most 8 steps.
({double fontSize, bool needsScroll}) fitShowScreenText({
  required String text,
  required Size box,
  required TextStyle baseStyle,
  TextDirection textDirection = TextDirection.ltr,
  TextAlign textAlign = TextAlign.center,
}) {
  bool fits(int size) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: baseStyle.copyWith(fontSize: size.toDouble()),
      ),
      textDirection: textDirection,
      textAlign: textAlign,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: box.width);
    final result =
        painter.height <= box.height && painter.width <= box.width + 0.01;
    painter.dispose();
    return result;
  }

  var low = showScreenMinFontSize.toInt();
  var high = showScreenMaxFontSize.toInt();

  if (!fits(low)) {
    return (fontSize: showScreenMinFontSize, needsScroll: true);
  }

  // Invariant: `low` fits. Find the largest fitting size.
  while (low < high) {
    final mid = (low + high + 1) ~/ 2;
    if (fits(mid)) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return (fontSize: low.toDouble(), needsScroll: false);
}
