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

  static const BorderRadius borderRadiusMd =
      BorderRadius.all(Radius.circular(radiusMd));
  static const BorderRadius borderRadiusLg =
      BorderRadius.all(Radius.circular(radiusLg));
}
