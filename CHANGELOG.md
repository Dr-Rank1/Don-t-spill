# Changelog

All notable changes to **Don't Spill** will be documented in this file.

## [0.3.0] - 2026-12-07
### Added
- Added `QualityTier` (`high`, `medium`, `low`) and `RenderQualityConfig` in `lib/core/config.dart`.
- Added pure-Dart `lib/sim/glass_shape.dart` (`Tumbler`, `Mug`, `Tall Glass`, `Paper Cup`) and `LiquidSim.fromShape` so vessel interior dimensions and low-tier column counts (`16`) derive directly from shape and quality tier.
- Updated `LiquidSpec` drink colors in `lib/sim/liquid_spec.dart` (`Water` clear blue tint, `Chai` warm tan with milk skin, `Soda` dark cola with fizz, `Honey Tea` thick amber).
- Implemented `GlassPainter` & `DrinkScenePainter` (`lib/render/glass_painter.dart`) drawing back wall, clipped liquid + bubbles, and front glass highlights/thickness/shadow without `saveLayer` or `BackdropFilter`.
- Implemented Tier A Catmull-Rom `LiquidPainter` (`lib/render/liquid_painter.dart`) and Tier B `shaders/liquid.frag` (`8 vec4` packed height uniforms, subsurface falloff, caustics, foam noise, fresnel rim) with automatic silent fallback to Tier A.
- Implemented object-pooled `ParticleSystem` (capped at `80`, `40`, `16` per tier) with single-bounce spill droplets, fading floor splat decals, steam wisps, clipped fizz bubbles, foam blobs, edge drips above 90% rim, and `PuddlePainter` in `lib/render/particles.dart`.
- Built `RenderGalleryController` and `RenderGalleryScreen` (`lib/ui/dev/render_gallery_screen.dart`) showing `0°`, `15°`, `30°`, and `-30°` tray angles across all drinks, shapes, tiers, shader-fail toggle, and per-tier paint-time logger.
- Added golden tests (4 shapes x 3 fill levels), shader failure fallback tests, particle pool/bounce tests, and Render Lab navigation tests.

## [0.2.0] - 2026-12-07
### Added
- Implemented pure-Dart `lib/sim/liquid_spec.dart` (`LiquidSpec`) seeded with `Water`, `Chai`, `Soda`, and `Honey Tea`.
- Implemented pure-Dart zero-allocation 1D staggered shallow-water solver `lib/sim/liquid_sim.dart` (`LiquidSim`) with `Float64List` buffers, flux-form continuity, `kappa = tanh(pi*H/L)/(pi*H/L)` dispersion, CFL substepping, pooled `SpillEvent`s, turbulence/vertical-jolt foam with fizzy foam-over, and `remainingFraction` / `sloshEnergy` / `nearRimRatio` metrics.
- Added `LiquidSimConfig` constants in `lib/core/config.dart` tuned for ~`0.83 s` first-mode water slosh period at `85%` fill (`gScale = 0.15`).
- Built `SimLabController`, `SimLabPainter` (height-field polyline + foam + droplets), and `lib/ui/dev/sim_lab_screen.dart` reachable from a debug **Sim Lab** button on `HelloGlassScreen`.
- Added comprehensive physics unit tests in `test/liquid_sim_test.dart` and Sim Lab navigation/interaction assertions in `test/ui/hello_glass_screen_test.dart`.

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
