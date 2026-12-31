import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/nicestream_providers.dart';
import 'screens/home_screen.dart';
import 'services/audio_player_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final audioHandler = await AudioService.init<NiceStreamAudioHandler>(
    builder: NiceStreamAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.nicestream.audio.playback',
      androidNotificationChannelName: 'NiceStream Playback',
      androidNotificationOngoing: true,
      // Keep the media service in foreground across screen-off/app background transitions.
      // This also preserves the Android lock-screen media notification while paused.
      androidStopForegroundOnPause: false,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const NiceStreamApp(),
    ),
  );
}

class NiceStreamApp extends ConsumerWidget {
  const NiceStreamApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    const accent = Color(0xFFFF4D5A);

    final darkTheme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
        primary: accent,
        secondary: const Color(0xFF14B8A6),
        surface: const Color(0xFF16161C),
      ),
      scaffoldBackgroundColor: const Color(0xFF0E0E13),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0E0E13),
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );

    final lightTheme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.light,
        primary: accent,
        secondary: const Color(0xFF0D9488),
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xFFF8FAFC),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF8FAFC),
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );

    return MaterialApp(
      title: 'NiceStream',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      home: const HomeScreen(),
    );
  }
}
