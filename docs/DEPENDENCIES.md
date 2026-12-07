# Dependencies

All dependencies are pinned to exact versions verified against pub.dev.

## Runtime Dependencies
- `flutter` (SDK): Core UI, rendering (`CustomPainter`), `Ticker` scheduling, and platform channels.
- `provider: 6.1.5+1` — Lightweight `ChangeNotifier` state binding across the sim/model and UI layers with zero codegen.
- `sensors_plus: 7.1.1` — Cross-platform accelerometer stream for converting device gravity tilt into roll and pitch radians.
- `wakelock_plus: 1.8.2` — Keeps the Android screen awake during active tilt gameplay without requiring user touches.

## Dev Dependencies
- `flutter_test` (SDK): Unit and widget test framework.
- `flutter_lints: 6.0.0` — Official Flutter static analysis ruleset enforced on every task.
