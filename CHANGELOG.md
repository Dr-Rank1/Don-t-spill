# Changelog

All notable changes to **Don't Spill** will be documented in this file.

## [0.1.0] - 2026-12-07
### Added
- Created `dont_spill` Flutter project (`com.yourname.dontspill`) locked to portrait orientation, edge-to-edge system UI, and wakelock support while playing.
- Created project directory layout (`lib/{core,sim,render,game,data,ui,ui/dev,audio,monetization}`, `shaders`, `assets/{levels,worlds}`, `tool`, `test`, `integration_test`, `docs`).
- Authored `docs/GAME_BIBLE.md`, `docs/DEPENDENCIES.md`, and `docs/TODO.md`.
- Implemented `lib/core/config.dart` with all tunable constants grouped as `const` objects.
- Implemented `lib/core/tilt_source.dart` (`TiltSample`, `TiltSource`, low-pass filtered `SensorTiltSource`, keyboard + slider `DebugTiltSource`, and platform/`TILT=debug` selector).
- Implemented `lib/core/game_loop.dart` (`Ticker`-based 120 Hz fixed-timestep loop with max 4 substeps, render interpolation, pause/resume, and time-scale support).
- Implemented `lib/sim/glass_preview_sim.dart`, `lib/game/hello_glass_controller.dart`, `lib/render/glass_painter.dart`, `lib/ui/theme.dart` (including `PressableButton`), `lib/ui/dev/debug_tilt_controls.dart`, and the **Hello Glass** screen (`lib/ui/hello_glass_screen.dart`).
- Added unit and widget tests covering `GameLoop`, `TiltSource`, `PressableButton`, and `HelloGlassScreen`.
