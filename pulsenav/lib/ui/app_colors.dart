import 'package:material_ui/material_ui.dart';

/// Color tokens as a [ThemeExtension]. All fields are non-null.
@immutable
class AppColorPalette extends ThemeExtension<AppColorPalette> {
  const AppColorPalette({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.borderSubtle,
    required this.borderStrong,
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.morseDotActive,
    required this.morseDashActive,
    required this.alignmentNear,
    required this.alignmentLocked,
    required this.offlineBadge,
    required this.cloudFallbackBadge,
    required this.textPrimary,
    required this.textSecondary,
    required this.danger,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color borderSubtle;
  final Color borderStrong;
  final Color primary;
  final Color onPrimary;
  final Color secondary;
  final Color morseDotActive;
  final Color morseDashActive;
  final Color alignmentNear;
  final Color alignmentLocked;
  final Color offlineBadge;
  final Color cloudFallbackBadge;
  final Color textPrimary;
  final Color textSecondary;
  final Color danger;

  static const AppColorPalette light = AppColorPalette(
    canvas: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    borderSubtle: Color(0xFFE5E7EB),
    borderStrong: Color(0xFF6B7280),
    primary: Color(0xFF0052CC),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF4B5563),
    morseDotActive: Color(0xFFD97706),
    morseDashActive: Color(0xFF1D4ED8),
    alignmentNear: Color(0xFFB45309),
    alignmentLocked: Color(0xFF059669),
    offlineBadge: Color(0xFF4B5563),
    cloudFallbackBadge: Color(0xFF7C3AED),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF4B5563),
    danger: Color(0xFFB91C1C),
  );

  static const AppColorPalette dark = AppColorPalette(
    canvas: Color(0xFF0B0E14),
    surface: Color(0xFF11151D),
    surfaceElevated: Color(0xFF151A23),
    borderSubtle: Color(0xFF2A3140),
    borderStrong: Color(0xFF6B7280),
    primary: Color(0xFF4DA3FF),
    onPrimary: Color(0xFF0B0E14),
    secondary: Color(0xFF9CA3AF),
    morseDotActive: Color(0xFFFFB020),
    morseDashActive: Color(0xFF60A5FA),
    alignmentNear: Color(0xFFFBBF24),
    alignmentLocked: Color(0xFF34D399),
    offlineBadge: Color(0xFF9CA3AF),
    cloudFallbackBadge: Color(0xFFA78BFA),
    textPrimary: Color(0xFFF3F4F6),
    textSecondary: Color(0xFF9CA3AF),
    danger: Color(0xFFF87171),
  );

  static const AppColorPalette highContrast = AppColorPalette(
    canvas: Color(0xFF000000),
    surface: Color(0xFF0A0A0A),
    surfaceElevated: Color(0xFF0A0A0A),
    borderSubtle: Color(0xFFFFD600),
    borderStrong: Color(0xFFFFD600),
    primary: Color(0xFFFFD600),
    onPrimary: Color(0xFF000000),
    secondary: Color(0xFFFFFFFF),
    morseDotActive: Color(0xFFFFD600),
    morseDashActive: Color(0xFFFFFFFF),
    alignmentNear: Color(0xFF00E5FF),
    alignmentLocked: Color(0xFF00FF66),
    offlineBadge: Color(0xFFFFFFFF),
    cloudFallbackBadge: Color(0xFF00E5FF),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFFFFFFF),
    danger: Color(0xFFFF5252),
  );

  /// Reads the palette from the nearest theme.
  static AppColorPalette of(BuildContext context) =>
      Theme.of(context).extension<AppColorPalette>()!;

  @override
  AppColorPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? borderSubtle,
    Color? borderStrong,
    Color? primary,
    Color? onPrimary,
    Color? secondary,
    Color? morseDotActive,
    Color? morseDashActive,
    Color? alignmentNear,
    Color? alignmentLocked,
    Color? offlineBadge,
    Color? cloudFallbackBadge,
    Color? textPrimary,
    Color? textSecondary,
    Color? danger,
  }) {
    return AppColorPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      secondary: secondary ?? this.secondary,
      morseDotActive: morseDotActive ?? this.morseDotActive,
      morseDashActive: morseDashActive ?? this.morseDashActive,
      alignmentNear: alignmentNear ?? this.alignmentNear,
      alignmentLocked: alignmentLocked ?? this.alignmentLocked,
      offlineBadge: offlineBadge ?? this.offlineBadge,
      cloudFallbackBadge: cloudFallbackBadge ?? this.cloudFallbackBadge,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      danger: danger ?? this.danger,
    );
  }

  @override
  AppColorPalette lerp(ThemeExtension<AppColorPalette>? other, double t) {
    if (other is! AppColorPalette) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColorPalette(
      canvas: l(canvas, other.canvas),
      surface: l(surface, other.surface),
      surfaceElevated: l(surfaceElevated, other.surfaceElevated),
      borderSubtle: l(borderSubtle, other.borderSubtle),
      borderStrong: l(borderStrong, other.borderStrong),
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
      secondary: l(secondary, other.secondary),
      morseDotActive: l(morseDotActive, other.morseDotActive),
      morseDashActive: l(morseDashActive, other.morseDashActive),
      alignmentNear: l(alignmentNear, other.alignmentNear),
      alignmentLocked: l(alignmentLocked, other.alignmentLocked),
      offlineBadge: l(offlineBadge, other.offlineBadge),
      cloudFallbackBadge: l(cloudFallbackBadge, other.cloudFallbackBadge),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      danger: l(danger, other.danger),
    );
  }
}
