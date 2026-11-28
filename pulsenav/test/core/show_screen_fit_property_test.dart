import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart'
    show TestWidgetsFlutterBinding, expect, isTrue, isFalse, greaterThanOrEqualTo, lessThanOrEqualTo, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/show_screen_fit.dart';

bool _fits(String text, Size box, TextStyle style, double size) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style.copyWith(fontSize: size)),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    textScaler: TextScaler.noScaling,
  )..layout(maxWidth: box.width);
  final result =
      painter.height <= box.height && painter.width <= box.width + 0.01;
  painter.dispose();
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Feature: tactile-keyboard, Property 11: Show_Screen auto-fit search.
  // **Validates: Requirements 11.2, 11.3**
  property('auto-fit returns the largest fitting size in 48..200', () {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ';
    const style = TextStyle(fontFamily: 'Roboto');
    forAll(
      combine3(
        list(integer(min: 0, max: alphabet.length - 1),
            minLength: 1, maxLength: 100),
        integer(min: 100, max: 900),
        integer(min: 60, max: 1400),
      ),
      (input) {
        final text = input.$1.map((i) => alphabet[i]).join();
        final box = Size(input.$2.toDouble(), input.$3.toDouble());
        final r = fitShowScreenText(text: text, box: box, baseStyle: style);

        expect(r.fontSize, greaterThanOrEqualTo(48));
        expect(r.fontSize, lessThanOrEqualTo(200));
        expect(r.fontSize, equals(r.fontSize.roundToDouble()));

        if (r.needsScroll) {
          expect(r.fontSize, equals(48));
          expect(_fits(text, box, style, 48), isFalse);
        } else {
          expect(_fits(text, box, style, r.fontSize), isTrue);
          if (r.fontSize < 200) {
            expect(_fits(text, box, style, r.fontSize + 1), isFalse);
          }
        }
      },
      maxExamples: 100,
    );
  });
}
