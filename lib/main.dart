import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'audio/audio_service.dart';
import 'audio/haptics_service.dart';
import 'core/config.dart';
import 'core/frame_governor.dart';
import 'core/local_stats.dart';
import 'core/save_service.dart';
import 'core/tilt_source.dart';
import 'data/game_catalog.dart';
import 'data/level_spec.dart';
import 'data/save_store.dart';
import 'data/world_spec.dart';
import 'game/hello_glass_controller.dart';
import 'game/player_progress.dart';
import 'game/player_settings.dart';
import 'game/replay_progress.dart';
import 'monetization/ad_service.dart';
import 'render/liquid_painter.dart';
import 'ui/calibration_screen.dart';
import 'ui/dev/perf_overlay.dart';
import 'ui/game_screen.dart';
import 'ui/hello_glass_screen.dart';
import 'ui/splash_screen.dart';
import 'ui/theme.dart';

/// Entry routing mode for [DontSpillApp].
enum AppEntryMode {
  /// Production flow: 1.5 s Splash -> First-Launch Calibration -> Level 1 (or Home).
  autoSplash,

  /// Direct launch into Home (used by unit/golden tests targeting Home hub directly).
  homeDirect,
}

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
/// shop/world/level preloading (zero spinners), and splash/onboarding shell.
class DontSpillApp extends StatefulWidget {
  /// Creates the root application, accepting optional factories for tests.
  const DontSpillApp({
    super.key,
    this.entryMode = AppEntryMode.autoSplash,
    this.splashDuration = UiConfig.splashDuration,
    this.calibrationDuration = const Duration(milliseconds: 3000),
    this.calibrationTiltSourceFactory,
    this.tiltSourceFactory,
    this.controllerFactory,
    this.settingsFactory,
    this.progressFactory,
    this.replayProgressFactory,
    this.saveStore,
    this.saveService,
    this.localStats,
    this.adService,
    this.audioService,
    this.hapticsService,
    this.frameGovernor,
    this.shaderCache,
    this.perfOverlayOverride,
    this.autoInitServices = true,
  });

  /// Entry screen routing mode (`autoSplash` in app, `homeDirect` optional for tests).
  final AppEntryMode entryMode;

  /// Splash duration override (defaults to `1.5 s`).
  final Duration splashDuration;

  /// Onboarding calibration duration override (defaults to `3.0 s`).
  final Duration calibrationDuration;

  /// Optional tilt source factory forwarded to first-launch CalibrationScreen.
  final TiltSource Function()? calibrationTiltSourceFactory;

  /// Optional shared tilt source factory injected for playable [GameScreen] routes.
  final TiltSource Function()? tiltSourceFactory;

  /// Optional controller factory used by widget tests.
  final HelloGlassController Function()? controllerFactory;

  /// Optional player settings factory used by widget tests.
  final PlayerSettings Function()? settingsFactory;

  /// Optional player progress factory used by widget tests.
  final PlayerProgress Function()? progressFactory;

  /// Optional replay progress factory used by widget tests.
  final ReplayProgress Function()? replayProgressFactory;

  /// Optional persistent save store injected for testing.
  final SaveStore? saveStore;

  /// Optional atomic save service override for tests.
  final SaveService? saveService;

  /// Optional local tuning stats override for tests.
  final LocalStats? localStats;

  /// Optional AdMob monetization service override for tests.
  final AdService? adService;

  /// Optional audio service override (used in headless tests).
  final AudioService? audioService;

  /// Optional haptics service override (used in headless tests).
  final HapticsService? hapticsService;

  /// Optional rolling-p95 quality governor override for tests.
  final FrameGovernor? frameGovernor;

  /// Optional shared liquid shader cache override for tests.
  final LiquidShaderCache? shaderCache;

  /// Optional override enabling/disabling the `--dart-define=PERF_OVERLAY` HUD.
  final bool? perfOverlayOverride;

  /// Set `false` in unit/widget tests to skip native audio/vibrator plugin probes.
  final bool autoInitServices;

  @override
  State<DontSpillApp> createState() => _DontSpillAppState();
}

class _DontSpillAppState extends State<DontSpillApp> {
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  late final PlayerSettings _settings;
  late final PlayerProgress _progress;
  late final ReplayProgress _replayProgress;
  late final SaveService _saveService;
  late final LocalStats _localStats;
  late final AdService _adService;
  late final AudioService _audio;
  late final HapticsService _haptics;
  late final FrameGovernor _frameGovernor;
  late final LiquidShaderCache _sharedShaderCache;

  @override
  void initState() {
    super.initState();
    _settings = widget.settingsFactory?.call() ?? PlayerSettings();
    _progress = widget.progressFactory?.call() ?? PlayerProgress();
    _replayProgress =
        widget.replayProgressFactory?.call() ??
        ReplayProgress(store: widget.saveStore);
    _saveService = widget.saveService ?? SaveService();
    _localStats = widget.localStats ?? LocalStats();
    _adService =
        widget.adService ?? AdService(analytics: _localStats);
    _audio = widget.audioService ?? AudioService();
    _haptics = widget.hapticsService ?? HapticsService();
    _frameGovernor =
        widget.frameGovernor ??
        FrameGovernor(
          initialTier: _settings.qualityTier,
          manualOverride: _settings.manualQualityOverride,
        );
    _sharedShaderCache = widget.shaderCache ?? LiquidShaderCache();
    _settings.addListener(_syncAudioHapticsAndGovernor);
    _syncAudioHapticsAndGovernor();

    if (widget.autoInitServices) {
      unawaited(_bootstrapAsync());
    }
  }

  Future<void> _bootstrapAsync() async {
    try {
      final catalog = await GameCatalogLoader.loadAll();
      final worlds = await WorldCatalog.loadAll();
      final levels = await LevelCatalog.loadAll();
      if (mounted) {
        _progress.updateCatalog(catalog);
        _progress.setWorldAndLevelData(worlds, levels);
      }
    } catch (_) {
      // Built-in defaults already active if assets unavailable.
    }

    try {
      final loadRes = await _saveService.loadInto(
        progress: _progress,
        settings: _settings,
        replay: _replayProgress,
        localStats: _localStats,
      );
      _saveService.attachModels(
        progress: _progress,
        settings: _settings,
        replay: _replayProgress,
        localStats: _localStats,
      );
      if (loadRes.shouldShowRestoreBackupToast && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final navCtx = _navKey.currentContext;
          if (navCtx != null && _saveService.consumeRestoreBackupToast()) {
            ScaffoldMessenger.maybeOf(navCtx)?.showSnackBar(
              SnackBar(
                content: Text(_settings.strings.t('save_restored_backup')),
                backgroundColor: AppColors.coastalTealDark,
              ),
            );
          }
        });
      }
    } catch (_) {
      // Safe fallback: default state remains usable cleanly.
    }

    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    // Warm shader pipeline once during Splash before gameplay starts.
    unawaited(
      _sharedShaderCache.warmUp(renderOffscreenPass: !isTestBinding),
    );
    if (isTestBinding) {
      return;
    }
    _frameGovernor.attach();
    await _haptics.init();
    await _audio.init();
    unawaited(_adService.initializeWithConsent());
    _syncAudioHapticsAndGovernor();
  }

  void _syncAudioHapticsAndGovernor() {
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
    _frameGovernor.applySettings(
      tier: _settings.qualityTier,
      manualOverride: _settings.manualQualityOverride,
    );
  }

  void _handleSplashFinished() {
    final nav = _navKey.currentState;
    if (nav == null) {
      return;
    }
    if (!_settings.hasCompletedFirstLaunch) {
      // First launch goes Splash -> Calibration -> Level 1 directly, no menu wall.
      nav.pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => CalibrationScreen(
            isFirstLaunch: true,
            duration: widget.calibrationDuration,
            tiltSourceFactory:
                widget.calibrationTiltSourceFactory ?? widget.tiltSourceFactory,
            onFinished: _routeDirectlyToTutorialLevel1,
          ),
        ),
      );
    } else {
      nav.pushReplacement<void, void>(
        MaterialPageRoute<void>(builder: (_) => const HelloGlassScreen()),
      );
    }
  }

  void _routeDirectlyToTutorialLevel1() {
    final nav = _navKey.currentState;
    if (nav == null) {
      return;
    }
    nav.pushAndRemoveUntil<void>(
      MaterialPageRoute<void>(builder: (_) => const HelloGlassScreen()),
      (_) => false,
    );
    nav.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          initialLevelId: 'w1_l01',
          tiltSourceFactory: widget.tiltSourceFactory,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _settings.removeListener(_syncAudioHapticsAndGovernor);
    _frameGovernor.dispose();
    _sharedShaderCache.dispose();
    unawaited(_saveService.dispose());
    _adService.dispose();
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
        ChangeNotifierProvider<ReplayProgress>.value(value: _replayProgress),
        ChangeNotifierProvider<LocalStats>.value(value: _localStats),
        Provider<AnalyticsService>.value(
          value: _localStats.asAnalyticsService(),
        ),
        Provider<SaveService>.value(value: _saveService),
        ChangeNotifierProvider<AdService>.value(value: _adService),
        ChangeNotifierProvider<FrameGovernor>.value(value: _frameGovernor),
        Provider<LiquidShaderCache>.value(value: _sharedShaderCache),
        Provider<AudioService>.value(value: _audio),
        Provider<HapticsService>.value(value: _haptics),
        Provider<TiltSource Function()?>.value(
          value: widget.tiltSourceFactory ?? widget.calibrationTiltSourceFactory,
        ),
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
        navigatorKey: _navKey,
        title: AppConfig.appTitle,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        builder: (context, child) => PerfOverlay(
          enabledOverride: widget.perfOverlayOverride,
          child: child ?? const SizedBox.shrink(),
        ),
        home: widget.entryMode == AppEntryMode.homeDirect
            ? const HelloGlassScreen()
            : SplashScreen(
                duration: widget.splashDuration,
                onComplete: _handleSplashFinished,
              ),
      ),
    );
  }
}
