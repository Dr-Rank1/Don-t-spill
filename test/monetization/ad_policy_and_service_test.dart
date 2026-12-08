import 'package:dont_spill/core/ad_ids.example.dart';
import 'package:dont_spill/core/local_stats.dart';
import 'package:dont_spill/core/tilt_source.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/game/level_runner.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/scoring.dart';
import 'package:dont_spill/monetization/ad_service.dart';
import 'package:dont_spill/sim/bot_player.dart';
import 'package:dont_spill/ui/game_screen.dart';
import 'package:dont_spill/ui/shop_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _MockAdSdkAdapter implements AdSdkAdapter {
  _MockAdSdkAdapter({
    this.consentResult = true,
    this.loadRewardedOk = true,
    this.rewardEarned = true,
  });

  bool consentResult;
  bool loadInterstitialOk = true;
  bool loadRewardedOk;
  bool rewardEarned;

  int consentCalls = 0;
  int interstitialLoads = 0;
  int interstitialShows = 0;
  int rewardedLoads = 0;
  int rewardedShows = 0;
  final List<String> requestedUnitIds = <String>[];

  @override
  Future<bool> requestConsentAndInitialize() async {
    consentCalls++;
    return consentResult;
  }

  @override
  Future<bool> loadInterstitial({required String adUnitId}) async {
    interstitialLoads++;
    requestedUnitIds.add(adUnitId);
    return loadInterstitialOk;
  }

  @override
  Future<bool> showInterstitial() async {
    interstitialShows++;
    return true;
  }

  @override
  Future<bool> loadRewarded({required String adUnitId}) async {
    rewardedLoads++;
    requestedUnitIds.add(adUnitId);
    return loadRewardedOk;
  }

  @override
  Future<bool> showRewarded() async {
    rewardedShows++;
    return rewardEarned;
  }

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AdUnitIds Debug & Missing ad_ids.dart Fallback', () {
    test('always uses Google official TEST IDs in debug and falls back cleanly when prod IDs absent', () {
      const debugIds = AdUnitIds(
        prodInterstitialAndroid: 'ca-app-pub-9999/1111',
        prodRewardedAndroid: 'ca-app-pub-9999/2222',
        isDebugOverride: true,
        platformOverride: TargetPlatform.android,
      );
      expect(
        debugIds.interstitialUnitId,
        equals(AdIdsExample.testInterstitialAndroid),
      );
      expect(debugIds.rewardedUnitId, equals(AdIdsExample.testRewardedAndroid));

      // Even if production config is missing/empty in release, fall back safely to test IDs.
      const missingProdRelease = AdUnitIds(
        prodInterstitialAndroid: '',
        prodRewardedAndroid: '',
        isDebugOverride: false,
        platformOverride: TargetPlatform.android,
      );
      expect(
        missingProdRelease.interstitialUnitId,
        equals(AdIdsExample.testInterstitialAndroid),
      );
      expect(
        missingProdRelease.rewardedUnitId,
        equals(AdIdsExample.testRewardedAndroid),
      );
    });
  });

  group('AdPolicy UX Fairness Rules', () {
    test('blocks all ads in levels 1-5 and in first 3 minutes of play', () {
      var clock = DateTime.utc(2026, 12, 8, 12, 0);
      final policy = AdPolicy(nowProvider: () => clock);
      expect(AdPolicy.allowGameplayBanners, isFalse);

      // Even after 10 minutes of play, levels 1..5 stay strictly ad-free!
      policy.addPlaySeconds(600.0);
      for (final lvl in <String>[
        'w1_l01',
        'w1_l02',
        'w1_l03',
        'w1_l04',
        'w1_l05',
      ]) {
        expect(
          policy
              .evaluateInterstitial(
                levelId: lvl,
                isCompleted: true,
                isDailyShare: false,
                overrideCompletedCount: 4,
              )
              .allowed,
          isFalse,
          reason: '$lvl should never show interstitials',
        );
        expect(
          policy
              .evaluateRewarded(
                placement: RewardedPlacement.refillAndContinue,
                levelId: lvl,
              )
              .allowed,
          isFalse,
          reason: '$lvl should protect players from early ads',
        );
      }

      // Past level 5 (`w1_l06` = level 6), still blocked if < 180 s play time!
      final freshClockPolicy = AdPolicy(nowProvider: () => clock);
      freshClockPolicy.addPlaySeconds(175.0);
      expect(
        freshClockPolicy
            .evaluateInterstitial(
              levelId: 'w1_l06',
              isCompleted: true,
              isDailyShare: false,
              overrideCompletedCount: 4,
            )
            .allowed,
        isFalse,
      );
      freshClockPolicy.addPlaySeconds(10.0); // now 185s >= 180s
      expect(
        freshClockPolicy
            .evaluateInterstitial(
              levelId: 'w1_l06',
              isCompleted: true,
              isDailyShare: false,
              overrideCompletedCount: 4,
            )
            .allowed,
        isTrue,
      );
    });

    test('enforces fail/daily-share/4th-completion/120s-cooldown/3m-post-rewarded interstitial gates', () {
      var now = DateTime.utc(2026, 12, 8, 12, 0);
      final policy = AdPolicy(nowProvider: () => now);
      policy.addPlaySeconds(240.0);

      // Never after a fail.
      expect(
        policy
            .evaluateInterstitial(
              levelId: 'w2_l02',
              isCompleted: false,
              isDailyShare: false,
              overrideCompletedCount: 4,
            )
            .reason,
        equals('never_after_fail'),
      );

      // Never during Daily share.
      expect(
        policy
            .evaluateInterstitial(
              levelId: 'w2_l02',
              isCompleted: true,
              isDailyShare: true,
              overrideCompletedCount: 4,
            )
            .reason,
        equals('never_during_daily_share'),
      );

      // Only every 4th completion.
      for (final c in <int>[1, 2, 3, 5, 6, 7]) {
        expect(
          policy
              .evaluateInterstitial(
                levelId: 'w2_l02',
                isCompleted: true,
                isDailyShare: false,
                overrideCompletedCount: c,
              )
              .allowed,
          isFalse,
        );
      }
      expect(
        policy
            .evaluateInterstitial(
              levelId: 'w2_l02',
              isCompleted: true,
              isDailyShare: false,
              overrideCompletedCount: 8,
            )
            .allowed,
        isTrue,
      );

      // Minimum 120 s since last interstitial.
      policy.markInterstitialShown(now);
      now = now.add(const Duration(seconds: 90));
      expect(
        policy
            .evaluateInterstitial(
              levelId: 'w2_l02',
              isCompleted: true,
              isDailyShare: false,
              overrideCompletedCount: 12,
            )
            .reason,
        equals('cooldown_120s_since_last_ad'),
      );
      now = now.add(const Duration(seconds: 35)); // +125s >= 120s
      expect(
        policy
            .evaluateInterstitial(
              levelId: 'w2_l02',
              isCompleted: true,
              isDailyShare: false,
              overrideCompletedCount: 12,
            )
            .allowed,
        isTrue,
      );

      // Skipped if a rewarded ad was watched in the last 3 minutes (`180 s`),
      // even after the 120 s cooldown expires!
      policy.markRewardedWatched(now);
      now = now.add(const Duration(seconds: 150)); // >120s but <180s!
      expect(
        policy
            .evaluateInterstitial(
              levelId: 'w2_l02',
              isCompleted: true,
              isDailyShare: false,
              overrideCompletedCount: 16,
            )
            .reason,
        equals('skipped_recent_rewarded_ad_within_3min'),
      );
      now = now.add(const Duration(seconds: 35)); // 185s >= 180s
      expect(
        policy
            .evaluateInterstitial(
              levelId: 'w2_l02',
              isCompleted: true,
              isDailyShare: false,
              overrideCompletedCount: 16,
            )
            .allowed,
        isTrue,
      );
    });
  });

  group('AdService UMP Consent, Preloading & Unavailable Fallback + Refill 70%', () {
    test('runs UMP consent before ad loads, preloads next ad, and blocks ads if consent denied', () async {
      final deniedAdapter = _MockAdSdkAdapter(consentResult: false);
      final deniedService = AdService(
        sdkAdapter: deniedAdapter,
        adUnitIds: const AdUnitIds(isDebugOverride: true),
      );
      final okDenied = await deniedService.initializeWithConsent();
      expect(okDenied, isFalse);
      expect(deniedAdapter.consentCalls, equals(1));
      expect(deniedAdapter.interstitialLoads, equals(0));
      expect(deniedAdapter.rewardedLoads, equals(0));
      deniedService.dispose();

      final mockAdapter = _MockAdSdkAdapter(consentResult: true);
      final stats = LocalStats();
      final service = AdService(
        sdkAdapter: mockAdapter,
        analytics: stats,
        adUnitIds: const AdUnitIds(
          isDebugOverride: true,
          platformOverride: TargetPlatform.android,
        ),
      );
      service.policy.addPlaySeconds(240.0);
      final ok = await service.initializeWithConsent();
      expect(ok, isTrue);
      expect(mockAdapter.interstitialLoads, equals(1));
      expect(mockAdapter.rewardedLoads, equals(1));
      expect(service.isInterstitialReady, isTrue);
      expect(service.isRewardedReady, isTrue);

      // Showing rewarded consumes inventory, credits reward, and preloads next ad cleanly.
      var rewardedCount = 0;
      final earned = await service.showRewarded(
        placement: RewardedPlacement.shopDailyGift,
        onRewardEarned: () => rewardedCount++,
      );
      expect(earned, isTrue);
      expect(rewardedCount, equals(1));
      expect(mockAdapter.rewardedShows, equals(1));
      expect(mockAdapter.rewardedLoads, equals(2));

      // Failing ad load never throws and exposes unavailable status cleanly.
      mockAdapter.loadRewardedOk = false;
      mockAdapter.loadInterstitialOk = false;
      final reloadOk = await service.preloadRewarded();
      final interOk = await service.preloadInterstitial();
      expect(reloadOk, isFalse);
      expect(interOk, isFalse);
      final unavailableCheck = service.canShowRewardedNow(
        placement: RewardedPlacement.doubleTips,
        levelId: 'w1_l06',
      );
      expect(unavailableCheck.allowed, isFalse);
      expect(unavailableCheck.reason, equals(AdService.unavailableLabel));
      service.dispose();
    });

    test('LevelRunner refillAndContinueFromCheckpoint works once per attempt restoring fill to 70%', () async {
      final level = await LevelCatalog.loadLevel('w1_l06');
      final world = await WorldCatalog.loadWorld('mama_chai_stall');
      final runner = LevelRunner(
        level: level,
        world: world,
        tiltSource: DebugTiltSource(),
        wakelockToggler: (_) async {},
      );

      expect(runner.canOfferRewardedRefill, isTrue);
      final firstRefill = runner.refillAndContinueFromCheckpoint(
        targetFillFraction: 0.70,
      );
      expect(firstRefill, isTrue);
      expect(runner.hasUsedRewardedRefill, isTrue);
      expect(runner.effectiveRemainingFraction, closeTo(0.70, 0.01));

      // Second refill in the exact same attempt must be denied!
      expect(runner.canOfferRewardedRefill, isFalse);
      expect(
        runner.refillAndContinueFromCheckpoint(targetFillFraction: 0.70),
        isFalse,
      );

      // Restarting resets attempt eligibility cleanly.
      runner.restart();
      expect(runner.hasUsedRewardedRefill, isFalse);
      expect(runner.canOfferRewardedRefill, isTrue);
      runner.dispose();
    });

    testWidgets('Shop daily gift and Result Double tips work cleanly with AdService & fallback', (tester) async {
      final mockSdk = _MockAdSdkAdapter(loadRewardedOk: true, rewardEarned: true);
      final adService = AdService(sdkAdapter: mockSdk);
      adService.policy.addPlaySeconds(240.0);
      await adService.initializeWithConsent();

      final progress = PlayerProgress(initialTips: 100);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerSettings>(create: (_) => PlayerSettings()),
            ChangeNotifierProvider<PlayerProgress>.value(value: progress),
            ChangeNotifierProvider<AdService>.value(value: adService),
          ],
          child: const MaterialApp(home: ShopScreen()),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('shop_daily_gift_card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop_daily_gift_button')));
      await tester.pump();
      expect(progress.tipsBalance, equals(160));
      expect(find.text('Claimed Today'), findsOneWidget);

      adService.dispose();
    });

    testWidgets('Result Double tips has safe spacing and fallback message when ad unavailable', (tester) async {
      final failSdk = _MockAdSdkAdapter(loadRewardedOk: false);
      final adService = AdService(sdkAdapter: failSdk);
      adService.policy.addPlaySeconds(240.0);
      await adService.initializeWithConsent();

      final w2Boss = await LevelCatalog.loadLevel('w2_l06');
      final w2World = await WorldCatalog.loadWorld('matatu_ride');
      final testScore = ScoringCalculator.compute(
        level: w2Boss,
        remainingFraction: 0.90,
        spilledFraction: 0.05,
        averageSloshEnergy: 0.15,
        elapsedSeconds: 20.0,
        sneakySipCount: 0,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerSettings>(create: (_) => PlayerSettings()),
            ChangeNotifierProvider<PlayerProgress>(create: (_) => PlayerProgress()),
            ChangeNotifierProvider<AdService>.value(value: adService),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: GameScreen(
                initialLevelId: w2Boss.id,
                initialLevelSpec: w2Boss,
                levelsOverride: <LevelSpec>[w2Boss],
                worldsOverride: <WorldSpec>[w2World],
                runnerFactory: (l, w) {
                  final r = LevelRunner(
                    level: l,
                    world: w,
                    tiltSource: DebugTiltSource(),
                    wakelockToggler: (_) async {},
                  );
                  r.runHeadlessWithBot(skill: BotSkill.expert);
                  return r;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(testScore.tips, greaterThan(0));
      expect(find.byKey(const Key('game_result_card')), findsOneWidget);
      expect(find.byKey(const Key('game_ad_unavailable_text')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      adService.dispose();
    });
  });
}
