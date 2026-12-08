/// AdMob integration, UMP EEA/UK consent gate, preload queue, and strict
/// player-friendly fairness policies (`no traps`, `no banners in gameplay`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ad_ids.example.dart';
import '../core/local_stats.dart';

/// Supported optional rewarded ad placements.
enum RewardedPlacement {
  /// Once per failed/low attempt: restores liquid to 70% from last checkpoint.
  refillAndContinue,

  /// Optional result-screen button doubling the run's earned tip coins.
  doubleTips,

  /// Optional Shop daily gift button awarding free starter coins once per UTC day.
  shopDailyGift,
}

/// Result of checking [AdPolicy] before showing any ad.
class AdPolicyDecision {
  /// Creates an ad policy check result.
  const AdPolicyDecision({
    required this.allowed,
    required this.reason,
  });

  /// Convenience allow decision.
  static const AdPolicyDecision ok = AdPolicyDecision(
    allowed: true,
    reason: 'allowed',
  );

  /// Whether showing the ad obeys every fairness rule.
  final bool allowed;

  /// Human-readable audit reason explaining why it was allowed or skipped.
  final String reason;
}

/// Resolves AdMob ad unit IDs, guaranteeing Google's official TEST IDs in
/// debug builds and safe fallback whenever real `lib/core/ad_ids.dart` is absent.
class AdUnitIds {
  /// Creates an immutable ad unit ID resolver.
  const AdUnitIds({
    this.prodInterstitialAndroid = AdIdsExample.prodInterstitialAndroid,
    this.prodInterstitialIos = AdIdsExample.prodInterstitialIos,
    this.prodRewardedAndroid = AdIdsExample.prodRewardedAndroid,
    this.prodRewardedIos = AdIdsExample.prodRewardedIos,
    this.isDebugOverride,
    this.platformOverride,
  });

  final String prodInterstitialAndroid;
  final String prodInterstitialIos;
  final String prodRewardedAndroid;
  final String prodRewardedIos;
  final bool? isDebugOverride;
  final TargetPlatform? platformOverride;

  bool get _isDebug => isDebugOverride ?? kDebugMode;
  TargetPlatform get _platform => platformOverride ?? defaultTargetPlatform;

  /// Effective interstitial ad unit ID for the active platform & build mode.
  String get interstitialUnitId {
    final isIos = _platform == TargetPlatform.iOS;
    if (_isDebug) {
      return isIos
          ? AdIdsExample.testInterstitialIos
          : AdIdsExample.testInterstitialAndroid;
    }
    final prod = isIos ? prodInterstitialIos : prodInterstitialAndroid;
    if (prod.trim().isNotEmpty) {
      return prod.trim();
    }
    // Never crash or pass empty unit IDs if gitignored ad_ids.dart is missing.
    return isIos
        ? AdIdsExample.testInterstitialIos
        : AdIdsExample.testInterstitialAndroid;
  }

  /// Effective rewarded ad unit ID for the active platform & build mode.
  String get rewardedUnitId {
    final isIos = _platform == TargetPlatform.iOS;
    if (_isDebug) {
      return isIos
          ? AdIdsExample.testRewardedIos
          : AdIdsExample.testRewardedAndroid;
    }
    final prod = isIos ? prodRewardedIos : prodRewardedAndroid;
    if (prod.trim().isNotEmpty) {
      return prod.trim();
    }
    return isIos
        ? AdIdsExample.testRewardedIos
        : AdIdsExample.testRewardedAndroid;
  }
}

/// Enforces non-predatory, testable ad UX rules across gameplay and menus.
class AdPolicy {
  /// Creates an [AdPolicy] seeded at [nowProvider].
  AdPolicy({DateTime Function()? nowProvider})
    : _now = nowProvider ?? (() => DateTime.now().toUtc());

  /// Rule 1: Early-player campaign level protection (`1..5`).
  static const int protectedEarlyLevels = 5;

  /// Rule 1: Minimum cumulative active play duration before any ad (`3 minutes`).
  static const double minPlaySecondsBeforeAnyAd = 180.0;

  /// Rule 2: Natural break cadence (`every 4th completed level`).
  static const int interstitialEveryNCompletions = 4;

  /// Rule 2: Minimum cooldown since ANY ad impression (`120 s`).
  static const double minSecondsBetweenAds = 120.0;

  /// Rule 2: Grace period suppressing interstitials after a rewarded ad (`3 min`).
  static const double postRewardedInterstitialGraceSeconds = 180.0;

  /// Rule 3: Target liquid fraction restored on `"Refill & continue"`.
  static const double refillContinueTargetFraction = 0.70;

  /// Rule 4: Gameplay banners are strictly disabled.
  static const bool allowGameplayBanners = false;

  final DateTime Function() _now;

  double _totalPlaySeconds = 0.0;
  int _completedLevelsCount = 0;
  DateTime? _lastAdShownAtUtc;
  DateTime? _lastRewardedWatchedAtUtc;

  /// Cumulative active play seconds tracked across sessions.
  double get totalPlaySeconds => _totalPlaySeconds;

  /// Total completed level count across campaign/modes.
  int get completedLevelsCount => _completedLevelsCount;

  /// Parses campaign sequence number (`w1_l01 -> 1`, `w1_l05 -> 5`, `w2_l01 -> 7`).
  /// Non-campaign IDs (e.g. `daily_...`, `marathon_...`) return `> 5` unless tagged.
  static int campaignLevelNumber(String levelId) {
    final m = RegExp(r'^w(\d+)_l(\d+)').firstMatch(levelId.trim().toLowerCase());
    if (m != null) {
      final w = int.parse(m.group(1)!);
      final l = int.parse(m.group(2)!);
      return (w - 1) * 6 + l;
    }
    return 99;
  }

  /// Adds active gameplay duration cleanly (typically at end of run or tick).
  void addPlaySeconds(double seconds) {
    if (seconds.isFinite && seconds > 0.0) {
      _totalPlaySeconds += seconds;
    }
  }

  /// Increments total completed level counter cleanly when a shift finishes
  /// without a spill failure.
  int recordLevelCompleted() {
    _completedLevelsCount += 1;
    return _completedLevelsCount;
  }

  /// Marks an interstitial impression timestamp in policy cooldown state.
  void markInterstitialShown([DateTime? atUtc]) {
    _lastAdShownAtUtc = (atUtc ?? _now()).toUtc();
  }

  /// Marks a rewarded ad watch timestamp in BOTH ad & rewarded grace timers.
  void markRewardedWatched([DateTime? atUtc]) {
    final ts = (atUtc ?? _now()).toUtc();
    _lastAdShownAtUtc = ts;
    _lastRewardedWatchedAtUtc = ts;
  }

  /// Evaluates Rule 1: protected in levels 1–5 or during first 3 minutes of play.
  AdPolicyDecision evaluateEarlyPlayerProtection({String? levelId}) {
    if (levelId != null && campaignLevelNumber(levelId) <= protectedEarlyLevels) {
      return const AdPolicyDecision(
        allowed: false,
        reason: 'protected_early_level_1_to_5',
      );
    }
    if (_totalPlaySeconds < minPlaySecondsBeforeAnyAd) {
      return const AdPolicyDecision(
        allowed: false,
        reason: 'protected_first_3_minutes_of_play',
      );
    }
    return AdPolicyDecision.ok;
  }

  /// Evaluates Rules 1 & 2 before presenting a natural-break interstitial.
  AdPolicyDecision evaluateInterstitial({
    required String levelId,
    required bool isCompleted,
    required bool isDailyShare,
    int? overrideCompletedCount,
  }) {
    if (!isCompleted) {
      return const AdPolicyDecision(
        allowed: false,
        reason: 'never_after_fail',
      );
    }
    if (isDailyShare) {
      return const AdPolicyDecision(
        allowed: false,
        reason: 'never_during_daily_share',
      );
    }

    final early = evaluateEarlyPlayerProtection(levelId: levelId);
    if (!early.allowed) {
      return early;
    }

    final count = overrideCompletedCount ?? _completedLevelsCount;
    if (count <= 0 || count % interstitialEveryNCompletions != 0) {
      return const AdPolicyDecision(
        allowed: false,
        reason: 'not_4th_completion_cadence',
      );
    }

    final now = _now().toUtc();
    if (_lastRewardedWatchedAtUtc != null) {
      final sinceReward =
          now.difference(_lastRewardedWatchedAtUtc!).inMilliseconds / 1000.0;
      if (sinceReward < postRewardedInterstitialGraceSeconds) {
        return const AdPolicyDecision(
          allowed: false,
          reason: 'skipped_recent_rewarded_ad_within_3min',
        );
      }
    }

    if (_lastAdShownAtUtc != null) {
      final sinceAd = now.difference(_lastAdShownAtUtc!).inMilliseconds / 1000.0;
      if (sinceAd < minSecondsBetweenAds) {
        return const AdPolicyDecision(
          allowed: false,
          reason: 'cooldown_120s_since_last_ad',
        );
      }
    }

    return AdPolicyDecision.ok;
  }

  /// Evaluates Rules 1 & 3 before presenting an optional rewarded placement.
  AdPolicyDecision evaluateRewarded({
    required RewardedPlacement placement,
    String? levelId,
    bool hasUsedRefillThisAttempt = false,
    bool hasDoubledTipsThisResult = false,
    bool dailyShopGiftAvailable = true,
    bool hasCheckpointForRefill = true,
  }) {
    final early = evaluateEarlyPlayerProtection(
      levelId: placement == RewardedPlacement.shopDailyGift ? null : levelId,
    );
    if (!early.allowed) {
      return early;
    }

    switch (placement) {
      case RewardedPlacement.refillAndContinue:
        if (hasUsedRefillThisAttempt) {
          return const AdPolicyDecision(
            allowed: false,
            reason: 'refill_once_per_attempt_limit',
          );
        }
        if (!hasCheckpointForRefill) {
          return const AdPolicyDecision(
            allowed: false,
            reason: 'no_checkpoint_reached',
          );
        }
      case RewardedPlacement.doubleTips:
        if (hasDoubledTipsThisResult) {
          return const AdPolicyDecision(
            allowed: false,
            reason: 'already_doubled_tips',
          );
        }
      case RewardedPlacement.shopDailyGift:
        if (!dailyShopGiftAvailable) {
          return const AdPolicyDecision(
            allowed: false,
            reason: 'daily_gift_already_claimed',
          );
        }
    }

    return AdPolicyDecision.ok;
  }

  /// Resets session counters cleanly (mainly for tests or full progress wipe).
  void reset() {
    _totalPlaySeconds = 0.0;
    _completedLevelsCount = 0;
    _lastAdShownAtUtc = null;
    _lastRewardedWatchedAtUtc = null;
  }
}

/// Abstract mobile ads + UMP consent transport so tests mock SDK responses cleanly.
abstract class AdSdkAdapter {
  /// Runs UMP EEA/UK consent update & optional form, returning whether ads may
  /// legally be requested.
  Future<bool> requestConsentAndInitialize();

  /// Loads one interstitial ad and invokes callbacks cleanly.
  Future<bool> loadInterstitial({required String adUnitId});

  /// Shows currently preloaded interstitial, resolving `true` if dismissed cleanly.
  Future<bool> showInterstitial();

  /// Loads one rewarded ad.
  Future<bool> loadRewarded({required String adUnitId});

  /// Shows currently preloaded rewarded ad, resolving `true` ONLY if user earned reward.
  Future<bool> showRewarded();

  /// Disposes any cached platform ad objects.
  void dispose();
}

/// Live `google_mobile_ads` + UMP EEA/UK adapter for Android and iOS builds.
class GoogleMobileAdsAdapter implements AdSdkAdapter {
  InterstitialAd? _interstitial;
  RewardedAd? _rewarded;
  bool _sdkInitialized = false;

  bool get _isSupportedMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<bool> requestConsentAndInitialize() async {
    if (!_isSupportedMobilePlatform) {
      return false;
    }

    final completer = Completer<bool>();
    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          try {
            await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
            final allowed = await ConsentInformation.instance.canRequestAds();
            if (allowed && !_sdkInitialized) {
              await MobileAds.instance.initialize();
              _sdkInitialized = true;
            }
            if (!completer.isCompleted) {
              completer.complete(allowed);
            }
          } catch (_) {
            if (!completer.isCompleted) {
              completer.complete(false);
            }
          }
        },
        (FormError error) {
          if (!completer.isCompleted) {
            completer.complete(false);
          }
        },
      );
    } catch (_) {
      if (!completer.isCompleted) {
        completer.complete(false);
      }
    }
    return completer.future;
  }

  @override
  Future<bool> loadInterstitial({required String adUnitId}) async {
    if (!_isSupportedMobilePlatform || !_sdkInitialized) {
      return false;
    }
    final completer = Completer<bool>();
    try {
      await InterstitialAd.load(
        adUnitId: adUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitial?.dispose();
            _interstitial = ad;
            if (!completer.isCompleted) {
              completer.complete(true);
            }
          },
          onAdFailedToLoad: (LoadAdError error) {
            _interstitial = null;
            if (!completer.isCompleted) {
              completer.complete(false);
            }
          },
        ),
      );
    } catch (_) {
      if (!completer.isCompleted) {
        completer.complete(false);
      }
    }
    return completer.future;
  }

  @override
  Future<bool> showInterstitial() async {
    final ad = _interstitial;
    if (ad == null) {
      return false;
    }
    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _interstitial = null;
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        a.dispose();
        _interstitial = null;
        if (!completer.isCompleted) {
          completer.complete(false);
        }
      },
    );
    await ad.show();
    return completer.future;
  }

  @override
  Future<bool> loadRewarded({required String adUnitId}) async {
    if (!_isSupportedMobilePlatform || !_sdkInitialized) {
      return false;
    }
    final completer = Completer<bool>();
    try {
      await RewardedAd.load(
        adUnitId: adUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _rewarded?.dispose();
            _rewarded = ad;
            if (!completer.isCompleted) {
              completer.complete(true);
            }
          },
          onAdFailedToLoad: (LoadAdError error) {
            _rewarded = null;
            if (!completer.isCompleted) {
              completer.complete(false);
            }
          },
        ),
      );
    } catch (_) {
      if (!completer.isCompleted) {
        completer.complete(false);
      }
    }
    return completer.future;
  }

  @override
  Future<bool> showRewarded() async {
    final ad = _rewarded;
    if (ad == null) {
      return false;
    }
    var earned = false;
    final completer = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback<RewardedAd>(
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _rewarded = null;
        if (!completer.isCompleted) {
          completer.complete(earned);
        }
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        a.dispose();
        _rewarded = null;
        if (!completer.isCompleted) {
          completer.complete(false);
        }
      },
    );
    await ad.show(
      onUserEarnedReward: (_, _) {
        earned = true;
      },
    );
    return completer.future;
  }

  @override
  void dispose() {
    _interstitial?.dispose();
    _interstitial = null;
    _rewarded?.dispose();
    _rewarded = null;
  }
}

/// High-level AdMob monetization service owning UMP consent initialization,
/// background ad preloading, policy gates, and safe offline/unavailable fallback.
class AdService extends ChangeNotifier {
  /// Creates an [AdService] wired with [AdPolicy], [AdUnitIds], and [AdSdkAdapter].
  AdService({
    AdPolicy? policy,
    AdUnitIds? adUnitIds,
    AdSdkAdapter? sdkAdapter,
    AnalyticsService? analytics,
  }) : _policy = policy ?? AdPolicy(),
       _adUnitIds = adUnitIds ?? const AdUnitIds(),
       _sdk = sdkAdapter ?? GoogleMobileAdsAdapter(),
       // ignore: prefer_initializing_formals
       _analytics = analytics;

  final AdPolicy _policy;
  final AdUnitIds _adUnitIds;
  final AdSdkAdapter _sdk;
  final AnalyticsService? _analytics;

  bool _consentResolved = false;
  bool _canRequestAds = false;
  bool _interstitialReady = false;
  bool _rewardedReady = false;
  bool _initializing = false;

  /// Policy instance governing ad cadence, cooldowns, and early-level shields.
  AdPolicy get policy => _policy;

  /// Active resolved ad unit IDs (always test IDs in debug or missing `ad_ids.dart`).
  AdUnitIds get adUnitIds => _adUnitIds;

  /// True once UMP EEA/UK consent flow finished before first ad request.
  bool get isConsentResolved => _consentResolved;

  /// True when UMP granted permission to request ads.
  bool get canRequestAds => _canRequestAds;

  /// True when a preloaded interstitial ad is ready to display immediately.
  bool get isInterstitialReady => _canRequestAds && _interstitialReady;

  /// True when a preloaded rewarded ad is ready to display immediately.
  bool get isRewardedReady => _canRequestAds && _rewardedReady;

  /// User-facing status copy displayed safely when rewarded inventory isn't loaded.
  static const String unavailableLabel = 'Ad unavailable, try later';

  /// Runs UMP EEA/UK consent before any ad request, initializes MobileAds, and
  /// begins preloading both interstitial and rewarded placements asynchronously.
  Future<bool> initializeWithConsent() async {
    if (_consentResolved) {
      return _canRequestAds;
    }
    if (_initializing) {
      return _canRequestAds;
    }
    _initializing = true;
    try {
      final allowed = await _sdk.requestConsentAndInitialize();
      _canRequestAds = allowed;
      _consentResolved = true;
      _analytics?.logAdEvent(
        adType: 'ump_consent',
        placement: 'startup',
        outcome: allowed ? 'granted' : 'not_granted',
      );
      if (allowed) {
        await Future.wait<void>(<Future<void>>[
          preloadInterstitial(),
          preloadRewarded(),
        ]);
      }
      notifyListeners();
      return allowed;
    } finally {
      _initializing = false;
    }
  }

  /// Preloads the next interstitial ad when UMP consent allows requests.
  Future<bool> preloadInterstitial() async {
    if (!_consentResolved) {
      final ok = await initializeWithConsent();
      if (!ok) {
        return false;
      }
    }
    if (!_canRequestAds) {
      _interstitialReady = false;
      return false;
    }
    _interstitialReady = await _sdk.loadInterstitial(
      adUnitId: _adUnitIds.interstitialUnitId,
    );
    notifyListeners();
    return _interstitialReady;
  }

  /// Preloads the next optional rewarded ad when UMP consent allows requests.
  Future<bool> preloadRewarded() async {
    if (!_consentResolved) {
      final ok = await initializeWithConsent();
      if (!ok) {
        return false;
      }
    }
    if (!_canRequestAds) {
      _rewardedReady = false;
      return false;
    }
    _rewardedReady = await _sdk.loadRewarded(
      adUnitId: _adUnitIds.rewardedUnitId,
    );
    notifyListeners();
    return _rewardedReady;
  }

  /// Attempts to show a natural-break interstitial after level completion,
  /// honoring ALL UX rules (`1–5`, `3 min`, `every 4th completion`, `120 s`
  /// cooldown, `3 min` post-rewarded suppression, never after fail or Daily share).
  Future<bool> maybeShowInterstitialAfterCompletion({
    required String levelId,
    required bool isCompleted,
    required bool isDailyShare,
    double runDurationSeconds = 0.0,
  }) async {
    _policy.addPlaySeconds(runDurationSeconds);
    if (isCompleted) {
      _policy.recordLevelCompleted();
    }

    final decision = _policy.evaluateInterstitial(
      levelId: levelId,
      isCompleted: isCompleted,
      isDailyShare: isDailyShare,
    );
    if (!decision.allowed) {
      _analytics?.logAdEvent(
        adType: 'interstitial',
        placement: levelId,
        outcome: 'skipped_${decision.reason}',
      );
      return false;
    }
    if (!_canRequestAds || !_interstitialReady) {
      unawaited(preloadInterstitial());
      _analytics?.logAdEvent(
        adType: 'interstitial',
        placement: levelId,
        outcome: 'unavailable',
      );
      return false;
    }

    final shown = await _sdk.showInterstitial();
    _interstitialReady = false;
    if (shown) {
      _policy.markInterstitialShown();
    }
    _analytics?.logAdEvent(
      adType: 'interstitial',
      placement: levelId,
      outcome: shown ? 'shown' : 'failed_show',
    );
    // Automatically preload the next break ad in the background.
    unawaited(preloadInterstitial());
    notifyListeners();
    return shown;
  }

  /// Checks whether [placement] should be offered right now per policy & inventory.
  AdPolicyDecision canShowRewardedNow({
    required RewardedPlacement placement,
    String? levelId,
    bool hasUsedRefillThisAttempt = false,
    bool hasDoubledTipsThisResult = false,
    bool dailyShopGiftAvailable = true,
    bool hasCheckpointForRefill = true,
  }) {
    final policyDecision = _policy.evaluateRewarded(
      placement: placement,
      levelId: levelId,
      hasUsedRefillThisAttempt: hasUsedRefillThisAttempt,
      hasDoubledTipsThisResult: hasDoubledTipsThisResult,
      dailyShopGiftAvailable: dailyShopGiftAvailable,
      hasCheckpointForRefill: hasCheckpointForRefill,
    );
    if (!policyDecision.allowed) {
      return policyDecision;
    }
    if (!_canRequestAds || !_rewardedReady) {
      return const AdPolicyDecision(
        allowed: false,
        reason: unavailableLabel,
      );
    }
    return AdPolicyDecision.ok;
  }

  /// Shows an optional rewarded ad for [placement], invoking [onRewardEarned]
  /// only when the user watched until reward grant, and preloads the next ad.
  Future<bool> showRewarded({
    required RewardedPlacement placement,
    String? levelId,
    bool hasUsedRefillThisAttempt = false,
    bool hasDoubledTipsThisResult = false,
    bool dailyShopGiftAvailable = true,
    bool hasCheckpointForRefill = true,
    required VoidCallback onRewardEarned,
  }) async {
    final check = canShowRewardedNow(
      placement: placement,
      levelId: levelId,
      hasUsedRefillThisAttempt: hasUsedRefillThisAttempt,
      hasDoubledTipsThisResult: hasDoubledTipsThisResult,
      dailyShopGiftAvailable: dailyShopGiftAvailable,
      hasCheckpointForRefill: hasCheckpointForRefill,
    );
    if (!check.allowed) {
      unawaited(preloadRewarded());
      _analytics?.logAdEvent(
        adType: 'rewarded',
        placement: placement.name,
        outcome: 'blocked_${check.reason}',
      );
      return false;
    }

    final rewarded = await _sdk.showRewarded();
    _rewardedReady = false;
    if (rewarded) {
      _policy.markRewardedWatched();
      onRewardEarned();
    }
    _analytics?.logAdEvent(
      adType: 'rewarded',
      placement: placement.name,
      outcome: rewarded ? 'rewarded' : 'dismissed_no_reward',
    );
    unawaited(preloadRewarded());
    notifyListeners();
    return rewarded;
  }

  @override
  void dispose() {
    _sdk.dispose();
    super.dispose();
  }
}
