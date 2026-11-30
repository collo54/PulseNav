import 'package:material_ui/material_ui.dart';

import '../ui/app_theme.dart';
import 'router.dart';

/// The public Project_Website. No providers, no Firebase, no bridge.
class WebsiteApp extends StatelessWidget {
  const WebsiteApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PulseNav',
        theme: AppTheme.build(AppThemeMode.light),
        darkTheme: AppTheme.build(AppThemeMode.dark),
        highContrastTheme: AppTheme.build(AppThemeMode.highContrast),
        highContrastDarkTheme: AppTheme.build(AppThemeMode.highContrast),
        onGenerateRoute: WebsiteRouter.onGenerateRoute,
        debugShowCheckedModeBanner: false,
      );
}
