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
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.disabledFill,
    required this.hairline,
    required this.calloutCream,
    required this.pastelPeriwinkle,
    required this.pastelSky,
    required this.pastelCyan,
    required this.pastelMint,
    required this.pastelLime,
    required this.pastelAmber,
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

  // Editorial fields (requirements 2.8 and 2.9).
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color disabledFill;
  final Color hairline;
  final Color calloutCream;
  final Color pastelPeriwinkle;
  final Color pastelSky;
  final Color pastelCyan;
  final Color pastelMint;
  final Color pastelLime;
  final Color pastelAmber;

  /// Flat editorial palette. Text and icons on a pastel fill use [ink].
  static const AppColorPalette light = AppColorPalette(
    canvas: Color(0xFFF8F9FC),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    borderSubtle: Color(0xFFE5E7EB),
    borderStrong: Color(0xFF1D2226),
    primary: Color(0xFF9299F8),
    onPrimary: Color(0xFF1D2226),
    secondary: Color(0xFF4A4E54),
    morseDotActive: Color(0xFF6AC1FA),
    morseDashActive: Color(0xFFF0CE54),
    alignmentNear: Color(0xFFCEDB65),
    alignmentLocked: Color(0xFF96E08D),
    offlineBadge: Color(0xFFF0CE54),
    cloudFallbackBadge: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF1D2226),
    textSecondary: Color(0xFF4A4E54),
    danger: Color(0xFFB42318),
    ink: Color(0xFF1D2226),
    inkSecondary: Color(0xFF4A4E54),
    inkMuted: Color(0xFF8C9196),
    disabledFill: Color(0xFFE5E7EB),
    hairline: Color(0xFFE5E7EB),
    calloutCream: Color(0xFFFFF4DE),
    pastelPeriwinkle: Color(0xFF9299F8),
    pastelSky: Color(0xFF6AC1FA),
    pastelCyan: Color(0xFF35D6F7),
    pastelMint: Color(0xFF96E08D),
    pastelLime: Color(0xFFCEDB65),
    pastelAmber: Color(0xFFF0CE54),
  );

  /// Dark keeps its colors and darkens the pastels until [textPrimary] on
  /// each of them is at least 4.5:1.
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
    cloudFallbackBadge: Color(0xFF151A23),
    textPrimary: Color(0xFFF3F4F6),
    textSecondary: Color(0xFF9CA3AF),
    danger: Color(0xFFF87171),
    ink: Color(0xFFF3F4F6),
    inkSecondary: Color(0xFF9CA3AF),
    inkMuted: Color(0xFF8C9196),
    disabledFill: Color(0xFF1F2530),
    hairline: Color(0xFF2A3140),
    calloutCream: Color(0xFF2B2518),
    pastelPeriwinkle: Color(0xFF4F57C8),
    pastelSky: Color(0xFF1B6FA8),
    pastelCyan: Color(0xFF0E7388),
    pastelMint: Color(0xFF2A7339),
    pastelLime: Color(0xFF5F6D10),
    pastelAmber: Color(0xFF7F6209),
  );

  /// High-Contrast keeps #FFD600 on #000000 and has no pastel colors: every
  /// pastel field is #FFD600, so text on it is [onPrimary] (#000000).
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
    cloudFallbackBadge: Color(0xFF0A0A0A),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFFFFFFF),
    danger: Color(0xFFFF5252),
    ink: Color(0xFFFFFFFF),
    inkSecondary: Color(0xFFFFFFFF),
    inkMuted: Color(0xFFFFFFFF),
    disabledFill: Color(0xFF0A0A0A),
    hairline: Color(0xFFFFD600),
    calloutCream: Color(0xFF000000),
    pastelPeriwinkle: Color(0xFFFFD600),
    pastelSky: Color(0xFFFFD600),
    pastelCyan: Color(0xFFFFD600),
    pastelMint: Color(0xFFFFD600),
    pastelLime: Color(0xFFFFD600),
    pastelAmber: Color(0xFFFFD600),
  );

  /// True for the High-Contrast palette (black canvas, #FFD600 borders).
  bool get isHighContrast => canvas == const Color(0xFF000000);

  /// Border color of pills, tiles and fields: ink, or #FFD600 in High-Contrast.
  Color get outline => isHighContrast ? borderStrong : ink;

  /// Thin outline width: 1.2 px, or 2dp in High-Contrast.
  double get outlineWidth => isHighContrast ? 2.0 : 1.2;

  /// Heavier outline width: 1.5 px, or 2dp in High-Contrast.
  double get outlineStrongWidth => isHighContrast ? 2.0 : 1.5;

  /// Text or icon color to draw on [fill]: [ink] when it reaches 4.5:1,
  /// otherwise [onPrimary] (High-Contrast, where every pastel is #FFD600).
  Color onFill(Color fill) =>
      contrastRatio(ink, fill) >= 4.5 ? ink : onPrimary;

  /// Every text/fill pair a screen uses, for the contrast test (Property 40).
  /// The disabled pair (inkMuted on disabledFill) is excluded: it is exempt
  /// while the control also carries the non-color cues of requirement 10.9.
  Map<String, (Color, Color)> get declaredPairs {
    final pastels = <String, Color>{
      'periwinkle': pastelPeriwinkle,
      'sky': pastelSky,
      'cyan': pastelCyan,
      'mint': pastelMint,
      'lime': pastelLime,
      'amber': pastelAmber,
    };
    return {
      'textPrimary on canvas': (textPrimary, canvas),
      'textPrimary on surface': (textPrimary, surface),
      'textPrimary on surfaceElevated': (textPrimary, surfaceElevated),
      'inkSecondary on canvas': (inkSecondary, canvas),
      'inkSecondary on surface': (inkSecondary, surface),
      'ink on surface': (ink, surface),
      'ink on calloutCream': (ink, calloutCream),
      'danger on canvas': (danger, canvas),
      'danger on surface': (danger, surface),
      'onPrimary on primary': (onPrimary, primary),
      for (final e in pastels.entries)
        'ink on ${e.key}': (onFill(e.value), e.value),
    };
  }

  /// WCAG 2.x contrast ratio between two colors.
  static double contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }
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
    Color? ink,
    Color? inkSecondary,
    Color? inkMuted,
    Color? disabledFill,
    Color? hairline,
    Color? calloutCream,
    Color? pastelPeriwinkle,
    Color? pastelSky,
    Color? pastelCyan,
    Color? pastelMint,
    Color? pastelLime,
    Color? pastelAmber,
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
      ink: ink ?? this.ink,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      disabledFill: disabledFill ?? this.disabledFill,
      hairline: hairline ?? this.hairline,
      calloutCream: calloutCream ?? this.calloutCream,
      pastelPeriwinkle: pastelPeriwinkle ?? this.pastelPeriwinkle,
      pastelSky: pastelSky ?? this.pastelSky,
      pastelCyan: pastelCyan ?? this.pastelCyan,
      pastelMint: pastelMint ?? this.pastelMint,
      pastelLime: pastelLime ?? this.pastelLime,
      pastelAmber: pastelAmber ?? this.pastelAmber,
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
      ink: l(ink, other.ink),
      inkSecondary: l(inkSecondary, other.inkSecondary),
      inkMuted: l(inkMuted, other.inkMuted),
      disabledFill: l(disabledFill, other.disabledFill),
      hairline: l(hairline, other.hairline),
      calloutCream: l(calloutCream, other.calloutCream),
      pastelPeriwinkle: l(pastelPeriwinkle, other.pastelPeriwinkle),
      pastelSky: l(pastelSky, other.pastelSky),
      pastelCyan: l(pastelCyan, other.pastelCyan),
      pastelMint: l(pastelMint, other.pastelMint),
      pastelLime: l(pastelLime, other.pastelLime),
      pastelAmber: l(pastelAmber, other.pastelAmber),
    );
  }
}
