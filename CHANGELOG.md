# Changelog

All notable changes to **Don't Spill** will be documented in this file.

## [0.6.0] - 2026-12-07
### Added
- Implemented the pure-Dart 10-hazard catalog & 1D Perlin noise engine in `lib/sim/hazards.dart` (`HazardType`, `HazardEventSpec`, `HazardEngine`, `Perlin1D`): `pothole`, `speed_bump`, `stairs`, `gust`, `shove`, Matatu `brake`/`launch` (acting directly on liquid glass acceleration bypassing the tray), `wave_roll` (3–5 s sinusoidal swell), `monkey_ambush` (landing kick + 2 s Perlin tremor), `low_g_pulse` (gravity animated `0.35–1.4x`), distance fatigue `tremor`, and aligned 1 s `rest_stop` tables that reset fatigue, all with `>= 1.2 s` (`telegraphDistanceMeters`) advance warnings.
- Tuned `LiquidSim` (`lib/sim/liquid_sim.dart`) with a `2.4 m/s^2` fizz jolt threshold so calm `1.0x` walking footsteps preserve carbonated Soda while sharp shocks and shakes still fizz cleanly.
- Implemented data-driven level loading and strict validation in `lib/data/level_spec.dart` (`LevelSpec`, `LevelValidator`, `LevelCatalog`) supporting world/drink/cup/customer aliases, `starThresholds`, and explicit error messages.
- Implemented gameplay orchestration in `lib/game/level_runner.dart` (`LevelRunner`: driving hazards, `HandModel`, `WalkCycle`, `LiquidSim`, `StageCamera`, mid-course checkpoints, spill-fail checks, pause, `< 1 s` restart/retry, and rest stops), `lib/game/scoring.dart` (`ScoringCalculator`: `finalPercent`, `steadiness`, `paceBonus`, `stars`, `< 0.5%` `isZeroSpill`, and `floor(base * percent^2 * (1 + streakBonus) * sipPenalty)` tips), and `lib/game/level_generator.dart` (seeded Endless & Daily generator enforcing `>= 0.9 s` hazard spacing, `>= 1.2 s` big-impulse gaps, and gradual hazard unlocks).
- Authored all 12 campaign levels across `assets/worlds` (`assets/levels/w1_l01.json..w1_l06.json` teaching walk, speed bump, pothole, gust, shove, and boss `"Mama Mboga's Rush Hour"`, plus `assets/levels/w2_l01.json..w2_l06.json` featuring Matatu `brake`/`launch`, rumble `stairs`, crosswinds, fatigue `rest_stop`, and boss `"Pothole Highway"`).
- Built procedural telegraph overlays (`lib/render/hazard_painter.dart`) and the playable `GameScreen` (`lib/ui/game_screen.dart`, reachable via **Play Game** on `HelloGlassScreen`) supporting keyboard tilt, debug sliders, Bot toggle, Endless/Daily shifts, instant `< 1 s` Retry, Checkpoint recovery, and end-of-level result card.
- Added unit, schema validation, scoring, procedural generator, and full 12-level Bot difficulty validation (`Expert` 3 stars & `Average >= 1` star on every level) in `test/sim/hazards_test.dart`, `test/data/level_spec_test.dart`, and `test/game/level_gameplay_test.dart` (`83/83` passing), and verified Levels 1–12 end-to-end in Chrome.

## [0.5.0] - 2026-12-07
### Added
- Created world data definitions for all 6 chapters under `assets/worlds/` (`mama_chai_stall.json` polished for World 1, plus `matatu_ride.json`, `harambee_wedding.json`, `lamu_dhow.json`, `mara_sundowner.json`, `orbit_cafe.json`) and registered `assets/worlds/` in `pubspec.yaml`.
- Added `lib/data/world_spec.dart` (`WorldSpec`, `WorldPalette`, `ParallaxLayerSpec`, `GroundType`, `AmbientParticleType`, `PropGeneratorType`, `WorldCatalog`) parsing world palettes, 3–4 parallax layers, procedural generators (buildings with windows, matatus, tents, acacias, palms, dhow sails, stars/planets), ground tracks, and ambient particles (`dust`, `confetti`, `sea_spray`, `fireflies`, `floating_debris`).
- Implemented pure-Dart `lib/sim/walk_cycle.dart` (`WalkCycle`, `FootfallEvent`, `WalkCycleState`) synchronizing walking gait phase, volume-preserving squash-and-stretch, and speed-scaled footfall vertical impulses (`HandModel.applyVerticalJolt`), `lib/sim/stage_camera.dart` (`StageCamera` look-ahead, slosh tension zoom-in, and delivery pull-out), and `lib/sim/character_state.dart` (`WaiterExpression`, `WaiterOutfitSkin`, `CustomerArchetype`, `CustomerReaction`).
- Built `lib/render/stage_painter.dart` (`StageBackdropPainter`, `ParallaxLayerPainter` budgeted `<= 40` draw operations per layer via batched paths & precreated `Paint`s, `StageGroundPainter`, `AmbientParticleSystem`, and `RepaintBoundary`-isolated `StageViewport`), `lib/render/waiter_painter.dart` (`WaiterPainter` & `WaiterFigureRenderer` built from circles & rounded rects carrying the live rotating glass/liquid), and `lib/render/customer_painter.dart` (all 6 blob personalities + delivery table + 5 reactions).
- Built `StageGalleryController` (`lib/game/stage_gallery_controller.dart`) and `StageGalleryScreen` (`lib/ui/dev/stage_gallery_screen.dart`) accessible via **Stage Lab** on `HelloGlassScreen`, featuring 6-world switching, expression/skin/customer/reaction inspection, scripted 30 s World 1 walk, and World 1 per-tier timing benchmarks (`High: 1.245 ms`, `Medium: 1.070 ms`, `Low: 0.753 ms`).
- Added unit, draw-budget (`<= 40` ops), 30 s World 1 simulation, and 6-world golden tests (`73/73` passing).

## [0.4.0] - 2026-12-07
### Added
- Implemented pure-Dart `lib/sim/hand_model.dart` (`HandModel`, `TrayState`, `CalibrationData`, `AssistSettings`, `SipEvent`) with `1.5°` dead zone, `±40°` clamp, second-order wrist spring (`14 rad/s`, `0.7` damping), damped disturbance oscillator (`applyImpulse`, `applyForce`, `applyVerticalJolt`, `setContinuous`), pitch walking pace (`0.6x–1.6x` with `±5°` neutral zone and `dv/dt` slosh acceleration scaled for `LiquidSim`), and hold Emergency Sip (~6%/s drain down to `20%` floor).
- Implemented pure-Dart `lib/sim/bot_player.dart` (`BotPlayer`, `BotSkill`: `novice`, `average`, `expert`) with `180 ms` delay ring buffer, predictive disturbance tracking, and smoothed telegraph feedforward anticipation.
- Implemented `PlayerSettings` (`ChangeNotifier`), 3-second `CalibrationScreen` (`"Hold your phone how you'll play"`), and `SettingsScreen` (Steady Assist `0–3`, sensitivity slider, invert roll, left-hand mirror).
- Added automatic accelerometer timeout/error fallback to on-screen slider (`ResilientTiltSource` + `SensorTiltSource`) with friendly banner on `HelloGlassScreen`.
- Extended `SimLabController`, `SimLabPainter`, and `SimLabScreen` with a live tray-angle gauge (`disturbanceAngle` + `playerAngle` + needle), `Bot Play` toggle + skill selector, `Wind Torque` slider, and hold `Hold Sip` button.
- Added unit and widget tests in `test/sim/hand_model_test.dart`, `test/core/tilt_source_test.dart`, and `test/ui/calibration_settings_test.dart` (`55/55` passing).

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
