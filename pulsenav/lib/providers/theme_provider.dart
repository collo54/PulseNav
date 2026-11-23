import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeData;

import '../ui/app_theme.dart';

/// Holds the current [AppThemeMode]. Task 3.x wires it to the stored
/// TactilePreferences.themeMode via [ThemeModeNotifier.set].
class ThemeModeNotifier extends Notifier<AppThemeMode> {
  @override
  AppThemeMode build() => AppThemeMode.light;

  void set(AppThemeMode mode) => state = mode;
}

final themeProvider =
    NotifierProvider<ThemeModeNotifier, AppThemeMode>(ThemeModeNotifier.new);

/// The [ThemeData] for the current mode.
final themeDataProvider = Provider<ThemeData>(
  (ref) => AppTheme.build(ref.watch(themeProvider)),
);
