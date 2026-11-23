import 'package:material_ui/material_ui.dart';

/// Spacing, hit-target and radius tokens, all in dp.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;

  /// Minimum hit area for every interactive control.
  static const double touchMin = 56;

  /// Minimum height of primary edge-anchored actions.
  static const double edgeActionHeight = 72;

  static const double radiusMd = 14;
  static const double radiusLg = 20;

  /// Flat editorial shape tokens (requirement 10.2).
  static const double radiusTile = 16;
  static const double radiusField = 12;
  static const double radiusSegment = 10;

  /// Gap between keypad pads and tiles.
  static const double keyGap = 10;

  static const BorderRadius borderRadiusMd =
      BorderRadius.all(Radius.circular(radiusMd));
  static const BorderRadius borderRadiusTile =
      BorderRadius.all(Radius.circular(radiusTile));
  static const BorderRadius borderRadiusField =
      BorderRadius.all(Radius.circular(radiusField));
  static const BorderRadius borderRadiusSegment =
      BorderRadius.all(Radius.circular(radiusSegment));
  static const BorderRadius borderRadiusLg =
      BorderRadius.all(Radius.circular(radiusLg));
}
