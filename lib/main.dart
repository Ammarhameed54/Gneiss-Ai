import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/db/database.dart';
import 'core/design/theme.dart';
import 'core/providers.dart';
import 'core/utils/app_paths.dart';
import 'features/chat/chat_controller.dart';
import 'features/home_shell.dart';
import 'features/image_studio/image_studio_controller.dart';
import 'features/notice_screen.dart';
import 'features/onboarding/onboarding_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Bricolage Grotesque',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    for (final (font, file) in [
      ('Roboto', 'Roboto_LICENSE.txt'),
      ('DejaVu Sans', 'DejaVu_LICENSE.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString('assets/pdf/$file'));
    }
  });
  // Android 15 always draws behind the system bars. Do the same everywhere.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final paths = await AppPaths.create();
  final database = AppDatabase();
  final settings = await database.allSettings();
  runApp(
    ProviderScope(
      overrides: [
        pathsProvider.overrideWithValue(paths),
        databaseProvider.overrideWithValue(database),
        initialSettingsProvider.overrideWithValue(settings),
      ],
      child: const StudioApp(),
    ),
  );
}

class StudioApp extends ConsumerStatefulWidget {
  const StudioApp({super.key});

  @override
  ConsumerState<StudioApp> createState() => _StudioAppState();
}

class _StudioAppState extends ConsumerState<StudioApp>
    with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The OS is short on RAM. Give the weights back before it kills the app.
  @override
  void didHaveMemoryPressure() {
    final orchestrator = ref.read(orchestratorProvider);
    if (!orchestrator.llm.isLoaded && !orchestrator.diffusion.isLoaded) return;
    final busy =
        ref.read(chatProvider).isBusy || ref.read(imageStudioProvider).isBusy;
    if (!busy) unawaited(orchestrator.unloadAll());
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          busy
              ? 'Memory is low. Close other apps to avoid interruptions.'
              : 'Memory was low, so the model was unloaded. It reloads when '
                    'you need it.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (onboarded, noticeAccepted) = ref.watch(
      settingsProvider.select((s) => (s.onboarded, s.noticeAccepted)),
    );
    return MaterialApp(
      title: 'Gneiss Ai',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      builder: (context, child) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        final icons = dark ? Brightness.light : Brightness.dark;
        return AnnotatedRegion(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: icons,
            statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: icons,
            systemNavigationBarContrastEnforced: false,
          ),
          child: child!,
        );
      },
      home: !onboarded
          ? const OnboardingScreen()
          : noticeAccepted
          ? const HomeShell()
          : NoticeScreen(
              onAccept: ref.read(settingsProvider.notifier).acceptNotice,
            ),
    );
  }
}
