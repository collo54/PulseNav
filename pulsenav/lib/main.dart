import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';
import 'providers/app_startup_provider.dart';
import 'providers/theme_provider.dart';
import 'ui/primary_navigation_shell.dart';
import 'ui/screens/initialization_screen.dart';
import 'website/website_app.dart';

Future<void> main() async {
  if (kIsWeb) {
    // A web build of the default target shows the Project_Website and never
    // reaches Firebase initialization (requirement 21.3).
    runApp(const WebsiteApp());
    return;
  }
  WidgetsBinding widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  String? firebaseError;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    firebaseError = e.runtimeType.toString();
  }
  runApp(
    ProviderScope(
      overrides: [firebaseInitErrorProvider.overrideWithValue(firebaseError)],
      child: const PulseNavApp(),
    ),
    
  );
  FlutterNativeSplash.remove();
}

class PulseNavApp extends ConsumerWidget {
  const PulseNavApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final startup = ref.watch(appStartupProvider);
    return MaterialApp(
      title: 'PulseNav',
      debugShowCheckedModeBanner: false,
      theme: ref.watch(themeDataProvider),
      home: startup == StartupState.ready
          ? const PrimaryNavigationShell()
          : const InitializationScreen(),
    );
  }
}

