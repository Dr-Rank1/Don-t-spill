import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'audio/audio_service.dart';
import 'audio/haptics_service.dart';
import 'core/config.dart';
import 'data/game_catalog.dart';
import 'game/hello_glass_controller.dart';
import 'game/player_progress.dart';
import 'game/player_settings.dart';
import 'ui/hello_glass_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(const DontSpillApp());
}

/// Root application widget wiring state providers, audio/haptics services,
/// shop progression catalog, and theme.
class DontSpillApp extends StatefulWidget {
  /// Creates the root application, accepting optional factories for tests.
  const DontSpillApp({
    super.key,
    this.controllerFactory,
    this.settingsFactory,
    this.progressFactory,
    this.audioService,
    this.hapticsService,
    this.autoInitServices = true,
  });

  /// Optional controller factory used by widget tests.
  final HelloGlassController Function()? controllerFactory;

  /// Optional player settings factory used by widget tests.
  final PlayerSettings Function()? settingsFactory;

  /// Optional player progress factory used by widget tests.
  final PlayerProgress Function()? progressFactory;

  /// Optional audio service override (used in headless tests).
  final AudioService? audioService;

  /// Optional haptics service override (used in headless tests).
  final HapticsService? hapticsService;

  /// Set `false` in unit/widget tests to skip native audio/vibrator plugin probes.
  final bool autoInitServices;

  @override
  State<DontSpillApp> createState() => _DontSpillAppState();
}

class _DontSpillAppState extends State<DontSpillApp> {
  late final PlayerSettings _settings;
  late final PlayerProgress _progress;
  late final AudioService _audio;
  late final HapticsService _haptics;

  @override
  void initState() {
    super.initState();
    _settings = widget.settingsFactory?.call() ?? PlayerSettings();
    _progress = widget.progressFactory?.call() ?? PlayerProgress();
    _audio = widget.audioService ?? AudioService();
    _haptics = widget.hapticsService ?? HapticsService();
    _settings.addListener(_syncAudioAndHaptics);
    _syncAudioAndHaptics();

    if (widget.autoInitServices) {
      unawaited(_bootstrapAsync());
    }
  }

  Future<void> _bootstrapAsync() async {
    try {
      final catalog = await GameCatalogLoader.loadAll();
      if (mounted) {
        _progress.updateCatalog(catalog);
      }
    } catch (_) {
      // Built-in defaults already active if assets unavailable.
    }
    final isTestBinding =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTestBinding) {
      return;
    }
    await _haptics.init();
    await _audio.init();
    _syncAudioAndHaptics();
  }

  void _syncAudioAndHaptics() {
    _audio.updateSettings(
      sfxMuted: _settings.sfxMuted,
      musicMuted: _settings.musicMuted,
      sfxVolume: _settings.sfxVolume,
      musicVolume: _settings.musicVolume,
    );
    _haptics.updateSettings(
      hapticsEnabled: _settings.hapticsEnabled,
      sloshHapticsEnabled: _settings.sloshHapticsEnabled,
      footstepHapticsEnabled: _settings.footstepHapticsEnabled,
    );
  }

  @override
  void dispose() {
    _settings.removeListener(_syncAudioAndHaptics);
    unawaited(_audio.dispose());
    _haptics.cancelAll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<PlayerSettings>.value(value: _settings),
        ChangeNotifierProvider<PlayerProgress>.value(value: _progress),
        Provider<AudioService>.value(value: _audio),
        Provider<HapticsService>.value(value: _haptics),
        ChangeNotifierProvider<HelloGlassController>(
          create: (_) {
            final controller =
                widget.controllerFactory?.call() ?? HelloGlassController();
            unawaited(controller.start());
            return controller;
          },
        ),
      ],
      child: MaterialApp(
        title: AppConfig.appTitle,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        home: const HelloGlassScreen(),
      ),
    );
  }
}
