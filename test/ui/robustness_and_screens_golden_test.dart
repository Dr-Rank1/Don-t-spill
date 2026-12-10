import 'dart:io';

import 'package:dont_spill/core/frame_governor.dart';
import 'package:dont_spill/core/local_stats.dart';
import 'package:dont_spill/core/save_service.dart';
import 'package:dont_spill/core/save_storage_stub.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/hello_glass_controller.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/replay_progress.dart';
import 'package:dont_spill/monetization/ad_service.dart';
import 'package:dont_spill/ui/achievements_screen.dart';
import 'package:dont_spill/ui/calibration_screen.dart';
import 'package:dont_spill/ui/daily_screen.dart';
import 'package:dont_spill/ui/game_screen.dart';
import 'package:dont_spill/ui/hello_glass_screen.dart';
import 'package:dont_spill/ui/marathon_screen.dart';
import 'package:dont_spill/ui/relay_screen.dart';
import 'package:dont_spill/ui/settings_screen.dart';
import 'package:dont_spill/ui/shop_screen.dart';
import 'package:dont_spill/ui/theme.dart';
import 'package:dont_spill/ui/world_map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sensors_plus/sensors_plus.dart' as sensors_plus;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<WorldSpec> cachedWorlds;
  late List<LevelSpec> cachedLevels;

  setUpAll(() async {
    cachedWorlds = await WorldCatalog.loadAll();
    cachedLevels = await LevelCatalog.loadAll();
  });

  Widget wrapScreen({
    required Widget child,
    PlayerSettings? settings,
    PlayerProgress? progress,
    HelloGlassController? helloCtrl,
    FrameGovernor? governor,
    TiltSource Function()? tiltFactory,
  }) {
    final s =
        settings ??
        PlayerSettings(hasCompletedFirstLaunch: true, tutorialSkipped: true);
    final p = progress ?? PlayerProgress();
    p.setWorldAndLevelData(cachedWorlds, cachedLevels);
    final r = ReplayProgress();
    final stats = LocalStats();
    final save = SaveService(storage: MemorySaveStorageBackend());
    final ads = AdService(analytics: stats);
    final gov = governor ?? FrameGovernor(initialTier: s.qualityTier);
    final hc =
        helloCtrl ??
        HelloGlassController(
          tiltSource: DebugTiltSource(),
          wakelockToggler: (_) async {},
        );

    return MultiProvider(
      key: ValueKey<Type>(child.runtimeType),
      providers: [
        ChangeNotifierProvider<PlayerSettings>.value(value: s),
        ChangeNotifierProvider<PlayerProgress>.value(value: p),
        ChangeNotifierProvider<ReplayProgress>.value(value: r),
        ChangeNotifierProvider<LocalStats>.value(value: stats),
        Provider<AnalyticsService>.value(value: stats.asAnalyticsService()),
        Provider<SaveService>.value(value: save),
        ChangeNotifierProvider<AdService>.value(value: ads),
        ChangeNotifierProvider<FrameGovernor>.value(value: gov),
        ChangeNotifierProvider<HelloGlassController>.value(value: hc),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        home: child,
      ),
    );
  }

  group('QA Robustness (Lifecycle, Sensor Fallback, Orientation, Colorblind)', () {
    testWidgets('app backgrounding mid-level pauses gameplay and resumes paused', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        wrapScreen(
          child: GameScreen(
            initialLevelId: 'w1_l01',
            worldsOverride: cachedWorlds,
            levelsOverride: cachedLevels,
            tiltSourceFactory: () => DebugTiltSource(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      // Advance active run slightly.
      await tester.pump(const Duration(milliseconds: 400));
      final initialPauseBtn = tester.widget<PressableButton>(
        find.byKey(const Key('game_pause_button')),
      );
      expect(initialPauseBtn.label, equals('Pause'));
      final distBeforePause =
          tester.widget<Text>(find.byKey(const Key('game_distance_readout'))).data;

      // Simulate OS backgrounding mid-level -> must pause automatically.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      final pausedBtn = tester.widget<PressableButton>(
        find.byKey(const Key('game_pause_button')),
      );
      expect(pausedBtn.label, equals('Resume'));

      // Elapsed frames while paused must not advance Baraka.
      await tester.pump(const Duration(seconds: 2));
      final distDuringPause =
          tester.widget<Text>(find.byKey(const Key('game_distance_readout'))).data;
      expect(distDuringPause, equals(distBeforePause));

      // Resuming app leaves run safely paused until player taps Resume.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(
        tester.widget<PressableButton>(find.byKey(const Key('game_pause_button'))).label,
        equals('Resume'),
      );
    });

    testWidgets('missing or denied accelerometer falls back cleanly to on-screen roll slider in GameScreen', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late ResilientTiltSource resilient;
      await tester.pumpWidget(
        wrapScreen(
          child: GameScreen(
            initialLevelId: 'w1_l01',
            worldsOverride: cachedWorlds,
            levelsOverride: cachedLevels,
            tiltSourceFactory: () {
              resilient = ResilientTiltSource(
                sensorSource: SensorTiltSource(
                  accelerometerStreamFactory:
                      ({Duration samplingPeriod = Duration.zero}) {
                    return Stream<sensors_plus.AccelerometerEvent>.error(
                      Exception('Accelerometer permission denied'),
                    );
                  },
                ),
                fallbackSource: DebugTiltSource(),
              );
              return resilient;
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pump();

      expect(resilient.isFallbackActive, isTrue);
      expect(resilient.isDebug, isTrue);
      expect(resilient.fallbackMessage, isNotNull);
      expect(find.byKey(const Key('game_roll_slider')), findsOneWidget);
      expect(find.textContaining('ROLL'), findsOneWidget);
    });

    test('portrait rotation lock enforced in AndroidManifest and main.dart', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final mainSource = File('lib/main.dart').readAsStringSync();
      expect(manifest, contains('android:screenOrientation="portrait"'));
      expect(mainSource, contains('DeviceOrientation.portraitUp'));
    });

    testWidgets('colorblind safety: HUD uses explicit text, icons & geometry instead of red/green alone', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        wrapScreen(
          child: GameScreen(
            initialLevelId: 'w1_l01',
            worldsOverride: cachedWorlds,
            levelsOverride: cachedLevels,
            tiltSourceFactory: () => DebugTiltSource(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Fill chip has explicit drop/warning icon + percentage text.
      expect(find.byIcon(Icons.water_drop_rounded), findsOneWidget);
      expect(find.byKey(const Key('game_fill_pct')), findsOneWidget);

      // Steady-o-meter status badge pairs icon + text word ('LEVEL' / 'TILT L' / 'TILT R').
      expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
      expect(find.text('LEVEL'), findsOneWidget);
    });
  });

  group('Multi-Resolution Layout Safety (320x568 Tiny & 412x915 Tall)', () {
    for (final viewport in <Size>[const Size(320, 568), const Size(412, 915)]) {
      final tag = '${viewport.width.toInt()}x${viewport.height.toInt()}';
      testWidgets('all main screens fit without RenderFlex overflow at $tag', (tester) async {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final screens = <Widget>[
          const HelloGlassScreen(),
          CalibrationScreen(
            tiltSourceFactory: () => DebugTiltSource(),
            duration: const Duration(milliseconds: 500),
          ),
          WorldMapScreen(
            worldsOverride: cachedWorlds,
            levelsOverride: cachedLevels,
          ),
          const ShopScreen(),
          const SettingsScreen(),
          const DailyScreen(),
          const MarathonScreen(),
          const RelayScreen(),
          const AchievementsScreen(),
          GameScreen(
            initialLevelId: 'w1_l01',
            worldsOverride: cachedWorlds,
            levelsOverride: cachedLevels,
            tiltSourceFactory: () => DebugTiltSource(),
          ),
        ];

        for (final screen in screens) {
          String? capturedDetails;
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            capturedDetails ??= details.toString();
            prevOnError?.call(details);
          };
          try {
            await tester.pumpWidget(wrapScreen(child: screen));
            await tester.pump(const Duration(milliseconds: 80));
          } finally {
            FlutterError.onError = prevOnError;
          }
          expect(
            tester.takeException(),
            isNull,
            reason:
                'Overflow or layout exception on ${screen.runtimeType} at $tag:\n$capturedDetails',
          );
        }
      });
    }
  });

  group('Main Screen Goldens (360x800)', () {
    testWidgets('matches main screen golden snapshots cleanly', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('golden_home_root'),
          child: wrapScreen(child: const HelloGlassScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await expectLater(
        find.byKey(const Key('golden_home_root')),
        matchesGoldenFile('goldens/screen_home.png'),
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('golden_map_root'),
          child: wrapScreen(
            child: WorldMapScreen(
              worldsOverride: cachedWorlds,
              levelsOverride: cachedLevels,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await expectLater(
        find.byKey(const Key('golden_map_root')),
        matchesGoldenFile('goldens/screen_world_map.png'),
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('golden_shop_root'),
          child: wrapScreen(child: const ShopScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await expectLater(
        find.byKey(const Key('golden_shop_root')),
        matchesGoldenFile('goldens/screen_shop.png'),
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('golden_settings_root'),
          child: wrapScreen(child: const SettingsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await expectLater(
        find.byKey(const Key('golden_settings_root')),
        matchesGoldenFile('goldens/screen_settings.png'),
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('golden_game_root'),
          child: wrapScreen(
            child: GameScreen(
              initialLevelId: 'w1_l01',
              worldsOverride: cachedWorlds,
              levelsOverride: cachedLevels,
              tiltSourceFactory: () => DebugTiltSource(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 180));
      await expectLater(
        find.byKey(const Key('golden_game_root')),
        matchesGoldenFile('goldens/screen_game_hud.png'),
      );
    });
  });
}
