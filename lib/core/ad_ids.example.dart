/// Example AdMob unit ID configuration template (`lib/core/ad_ids.dart`).
///
/// Setup for production releases:
/// 1. Copy this file to `lib/core/ad_ids.dart` (already listed in `.gitignore`).
/// 2. Replace the empty production constants or pass `--dart-define-from-file`.
/// 3. Pass `AdIds.release()` into `AdService` inside `lib/main.dart` (or keep
///    the default fallback, which safely resolves to Google's official TEST IDs
///    whenever `ad_ids.dart` is absent or running in `kDebugMode`).
library;

/// Official Google Mobile Ads sample test unit IDs + production override hooks.
abstract final class AdIdsExample {
  /// Google's official Android test interstitial ad unit ID.
  static const String testInterstitialAndroid =
      'ca-app-pub-3940256099942544/1033173712';

  /// Google's official iOS test interstitial ad unit ID.
  static const String testInterstitialIos =
      'ca-app-pub-3940256099942544/4411468910';

  /// Google's official Android test rewarded ad unit ID.
  static const String testRewardedAndroid =
      'ca-app-pub-3940256099942544/5224354917';

  /// Google's official iOS test rewarded ad unit ID.
  static const String testRewardedIos =
      'ca-app-pub-3940256099942544/1712485313';

  /// Optional production Android interstitial unit ID (override via `ad_ids.dart`
  /// or `--dart-define=ADMOB_INTERSTITIAL_ANDROID=...`).
  static const String prodInterstitialAndroid = String.fromEnvironment(
    'ADMOB_INTERSTITIAL_ANDROID',
    defaultValue: '',
  );

  /// Optional production iOS interstitial unit ID.
  static const String prodInterstitialIos = String.fromEnvironment(
    'ADMOB_INTERSTITIAL_IOS',
    defaultValue: '',
  );

  /// Optional production Android rewarded unit ID.
  static const String prodRewardedAndroid = String.fromEnvironment(
    'ADMOB_REWARDED_ANDROID',
    defaultValue: '',
  );

  /// Optional production iOS rewarded unit ID.
  static const String prodRewardedIos = String.fromEnvironment(
    'ADMOB_REWARDED_IOS',
    defaultValue: '',
  );
}
