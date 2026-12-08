# Dependencies

All dependencies are pinned to exact versions verified against pub.dev.

## Runtime Dependencies
- `flutter` (SDK): Core UI, rendering (`CustomPainter`), `Ticker` scheduling, and platform channels.
- `flutter_soloud: 5.5.2` — Low-latency SoLoud audio engine with pooled SFX voices, continuous slosh loop gain/pitch modulation, and music ducking.
- `google_mobile_ads: 9.2.0` — Google Mobile Ads SDK + UMP EEA/UK consent flow for policy-gated interstitials and optional rewarded ads (test unit IDs in debug builds).
- `path_provider: 2.1.6` — Resolves the platform app documents directory for atomic `save.tmp` / `save.json` / `save.bak` persistence and local tuning analytics.
- `provider: 6.1.5+1` — Lightweight `ChangeNotifier` state binding across the sim/model and UI layers with zero codegen.
- `sensors_plus: 7.1.1` — Cross-platform accelerometer stream for converting device gravity tilt into roll and pitch radians.
- `share_plus: 13.3.1` — Native Android/Web share sheet integration for sharing rendered Daily Delivery PNG score cards.
- `vibration: 3.3.0` — Android/iOS tactile haptic control with `hasAmplitudeControl` support for slosh rumble, rim danger ticks, and spill pulses.
- `wakelock_plus: 1.8.2` — Keeps the Android screen awake during active tilt gameplay without requiring user touches.

## Dev Dependencies
- `flutter_test` (SDK): Unit and widget test framework.
- `flutter_lints: 6.0.0` — Official Flutter static analysis ruleset enforced on every task.
