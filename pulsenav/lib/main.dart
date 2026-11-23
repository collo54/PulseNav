import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';
import 'providers/app_startup_provider.dart';
import 'providers/theme_provider.dart';
import 'ui/primary_navigation_shell.dart';
import 'ui/screens/initialization_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

