# Don't Spill — TODO & Roadmap Backlog

Items intentionally deferred from Milestone 1 so there are no silent placeholders:

## Simulation (`lib/sim/`)
- [x] Implement pure-Dart 1D shallow-water slosh physics solver (`LiquidSim`) driven by tray roll angle, linear acceleration, and dispersion factor `kappa = tanh(pi*H/L) / (pi*H/L)`.
- [x] Add rim overflow calculation, `totalSpilled`, `SpillEvent` pooling, foam growth/decay, and fizzy foam-over.
- [x] Implement `HandModel`, pitch pace inertia, 3 s calibration, Steady Assist `0..3`, left-hand mirror, sensor fallback, Emergency Sip, and `BotPlayer` (`novice`/`average`/`expert`).
- [x] Add gameplay hazard force impulses (potholes, matatu brakes, wind gusts, wave deck roll, low-gravity pulses) and level/world integration.

## Rendering & Shaders (`lib/render/`, `shaders/`)
- [x] Implement `GlassPainter` with 4 vessel shapes (`Tumbler`, `Mug`, `Tall Glass`, `Paper Cup`) and back-wall -> liquid -> front-glass compositing.
- [x] Implement Tier A Catmull-Rom `LiquidPainter` and Tier B GLSL `shaders/liquid.frag` (`FragmentProgram` with 8 `vec4` uniforms and silent Tier A fallback).
- [x] Implement object-pooled `ParticleSystem` (80 cap), floor splat decals, puddle growth, edge drips > 90% rim, and `QualityTier` (`high`, `medium`, `low`).
- [x] Implement procedural Baraka character (circles + rounded rects) and walking gait animation coupled to pitch pace.
- [x] Implement customer reaction animations ("Safi sana!", "Eish!", "Pole!").

## Levels, Worlds & Progression (`lib/data/`, `assets/levels/`, `assets/worlds/`)
- [x] Author all 6 world visual specs (`assets/worlds/*.json`) with palettes, 3–4 parallax layers (`<= 40` draw ops), ground surfaces, and ambient particles.
- [x] Define level & hazard telegraph (>= 1.2 s lead time) course schemas, World 1–3 campaign levels (`w1_l01..w3_l06`), scoring, Special Orders (`+20%`), and Endless/Daily procedural generator.
- [x] Implement 8 drinks (including `Iced Drink` 1D floaters & `Milkshake` cherry), 5 cups (`Tumbler`, `Mug`, `Tall Glass`, `Wide Bowl`, `Lidded Paper Cup`), 4 trays, 3 perks, and star/tip unlock catalogs (`assets/data/*.json`).
- [ ] Author remaining Levels 1–5 for Worlds 4–6 (`lamu_dhow`, `mara_sundowner`, `orbit_cafe`; boss levels `w4_l06`, `w5_l06`, `w6_l06` + `w1_l06..w3_l06` including *Tray of Three* are shipped).

## Audio, Haptics & Juice (`lib/audio/`, `tool/`)
- [x] Create deterministic synthesis script `tool/generate_sfx.dart` producing 25 44.1 kHz 16-bit mono WAV assets (`assets/audio/`, zero clipping).
- [x] Build pooled `flutter_soloud` audio playback manager (`lib/audio/audio_service.dart`), continuous haptics (`lib/audio/haptics_service.dart`), and hit-stop/slow-mo/shake/vignette/caption/confetti juice (`lib/sim/juice_state.dart`).

## App Shell, Onboarding, Localization & HUD (`lib/ui/`)
- [x] Build `1.5 s` animated liquid Splash, first-launch `Calibration -> Level 1` onboarding, interactive Tutorial Levels 1–3 coach marks, sloshing liquid-glyph Home, 6-world Map, Level Select grid, Pre-Level card, left Liquid Vial, spirit-level Steady-o-meter, Result Slosh Chart, Shop, and EN/Kiswahili zero-codegen localization.
- [x] Build Endless Marathon (200 m checkpoints, Top 10), Daily Delivery (`YYYYMMDD` UTC seed, 1 official + practice, streak, PNG Share Card via `share_plus`), 2-player Pass-and-Play Relay + Podium, and 20 shape-drawn Achievements.
- [x] Back `SaveStore` (`lib/data/save_store.dart`), `PlayerProgress`, `PlayerSettings`, `ReplayProgress`, and `LocalStats` with atomic versioned JSON persistence (`lib/core/save_service.dart`, `save.tmp -> flush -> save.bak -> save.json` via `path_provider` on `dart:io`, `v0 -> v1` migrations, and checksum recovery).

## Monetization & Platform (`lib/monetization/`, `integration_test/`)
- [x] Integrate AdMob + UMP EEA/UK consent flow (`lib/monetization/ad_service.dart`), strict non-predatory ad policy checks, gitignored `lib/core/ad_ids.dart` with `ad_ids.example.dart`, and local `AnalyticsService` / `LocalStats` (`lib/core/local_stats.dart` + `lib/ui/dev/heatmap_screen.dart`).
- [ ] One-time `"No interstitials"` IAP unlock (stretch goal — do not build yet).
- [x] Add `integration_test/` portrait gameplay smoke tests (`integration_test/world1_bot_integration_test.dart`) and automated 6-world x 3-tier benchmark (`test/perf/world_tier_benchmark_test.dart` + `docs/PERF_REPORT.md`).
- [ ] Reduce `arm64-v8a` release APK from `27.94 MB` to `< 25 MB` (convert `3.75 MB` PCM `.wav` assets to `.ogg`/Opus), cut cold-start PSS from `98.1 MB` to `< 90 MB`, and capture unlocked hardware `--profile` traces on target device.
