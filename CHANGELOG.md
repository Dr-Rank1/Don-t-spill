# Changelog

All notable changes to **Don't Spill** will be documented in this file.

## [0.12.0] - 2026-12-10
### Added & Hardened
- **Adaptive Quality Governor & Perf Overlay (`lib/core/frame_governor.dart`, `lib/core/config.dart`, `lib/ui/dev/perf_overlay.dart`, `lib/ui/settings_screen.dart`):**
  - Implemented `FrameGovernor` using `SchedulerBinding.instance.addTimingsCallback` rolling `p95` (`build + raster`, 60-sample ring buffer) to automatically step down `high -> medium -> low` when `p95 > 12 ms` continuously for `3 s` with `9.5 ms` recovery hysteresis and cooldown, strictly locking upgrades mid-level while honoring manual Settings overrides.
  - Added `--dart-define=PERF_OVERLAY=true` compact HUD displaying live FPS, `avg`/`p95` frame ms, active `QualityTier`, live/capped particle pool counts, and RSS memory (`lib/core/memory_info_io.dart` / `memory_info_stub.dart`).
- **Rendering & Lifecycle Hardening (`lib/render/`, `lib/ui/game_screen.dart`, `lib/main.dart`, `lib/game/level_runner.dart`):**
  - Added `LiquidShaderCache.warmUp(renderOffscreenPass: true)` during Splash, pooled `Paint`/`Path`/painter instances in `GlassPainter`, `StageForegroundPainter`, `WaiterPainter`, `CustomerPainter`, `HudPainters`, `HazardPainter`, `JuiceOverlayPainter`, and `LiquidTitlePainter`, and wrapped HUD meters, stage layers, telegraphs, and juice overlays in `RepaintBoundary`.
  - Added `WidgetsBindingObserver` lifecycle handling in `GameScreen` to pause simulation automatically on backgrounding and resume paused cleanly, plus explicit non-color `★`/`✓`/`!` status prefixes and compact `320x568`–`412x915` responsiveness fixes across `ui/theme.dart`, `ui/hello_glass_screen.dart`, and `ui/shop_screen.dart`.
- **QA, Integration & Release Hardening (`integration_test/`, `test/perf/`, `test/ui/`, `android/`):**
  - Enabled R8 code & resource shrinking (`isMinifyEnabled = true`, `isShrinkResources = true`), stripped unnecessary merged manifest permissions (retaining strictly `INTERNET`, `ACCESS_NETWORK_STATE`, `VIBRATE` + `screenOrientation="portrait"`), added R8 full-mode `RoomDatabase`/`WorkDatabase_Impl` & `InputMerger` keep rules in `android/app/proguard-rules.pro`, and verified clean launch + `AAudio`/`Impeller` startup on `CPH2375` Android 13 hardware.
  - Added `integration_test/world1_bot_integration_test.dart` (Bot clearing `w1_l01..w1_l06`), `test/core/frame_governor_and_perf_test.dart`, `test/ui/robustness_and_screens_golden_test.dart` (lifecycle, sensor fallback, portrait lock, colorblind HUD, `320x568`/`412x915` layout sweep, 5 main screen goldens), `test/perf/world_tier_benchmark_test.dart`, and [PERF_REPORT.md](docs/PERF_REPORT.md).

## [0.11.0] - 2026-12-08
### Added
- **Non-Predatory AdMob & UMP Consent (`lib/monetization/ad_service.dart`, `lib/core/ad_ids.example.dart`, `.gitignore`, `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`)**:
  - Added `google_mobile_ads: 9.2.0` (`minSdk = maxOf(23, flutter.minSdkVersion)` and official Google Mobile Ads test `APPLICATION_ID`), EEA/UK UMP consent flow (`ConsentInformation` / `ConsentForm`) before first ad load, and preloaded `InterstitialAd`/`RewardedAd` queue.
  - Added `AdUnitIds` guaranteeing Google official TEST unit IDs in debug (`kDebugMode`) and clean fallback when gitignored `lib/core/ad_ids.dart` is absent.
  - Enforced strict UX fairness via `AdPolicy`: zero ads in campaign levels 1–5 or first `180 s` of play; interstitials only after a completed level (never after fail or Daily share), every 4th completion, minimum `120 s` cooldown, and `180 s` suppression after rewarded ads; optional labeled rewarded placements (`"Refill & continue"` to `70%` once per attempt via `LevelRunner.refillAndContinueFromCheckpoint`, `"Double tips"` on Result, and `"Free Daily Gift"` `+60¢` in Shop); zero gameplay banners; `16 dp` safe ad button margins; graceful `"Ad unavailable, try later"` fallback.
- **Atomic Versioned JSON Persistence (`lib/core/save_service.dart`, `lib/core/save_storage_stub.dart`, `lib/core/save_storage_io.dart`)**:
  - Replaced session-only persistence with `v1` versioned JSON storage (`path_provider: 2.1.6` app documents dir on `dart:io`, memory fallback on Web) written atomically (`save.tmp -> flush -> save.bak backup -> rename save.json`) with deterministic 16-hex-char checksums (`FNV-1a` + `Adler-32`).
  - Implemented `save.json -> save.bak -> freshProfile` recovery with non-destructive `"Restored saved progress from backup."` snackbar notice, `migrate(vN -> vN+1)` (`v0 -> v1` + multi-step testability), immediate autosave on completions/purchases, and `400 ms` debounced autosave on settings edits.
- **Offline Tuning Analytics & Dev Heatmap (`lib/core/local_stats.dart`, `lib/ui/dev/heatmap_screen.dart`)**:
  - Added pure-local `AnalyticsService` / `LocalStats` recording per-level `attempts`, `fails`, `failXPositions`, `finalPercents`, `steadinessSamples`, 10-bin `spillBins`, and `firstSpillHazards`, plus a Dev Labs `HeatmapScreen` charting per-level spill density bars (`360x800` responsive).
- Updated `docs/TODO.md` to mark atomic JSON persistence complete and track the future one-time `"No interstitials"` IAP stretch item.
- Added comprehensive verification suites in `test/core/save_service_test.dart`, `test/monetization/ad_policy_and_service_test.dart`, and `test/core/local_stats_and_heatmap_test.dart` (`129/129` tests passing, zero analyzer issues).

## [0.10.0] - 2026-12-08
### Added
- **Save Layer (`lib/data/save_store.dart`, `lib/game/replay_progress.dart`)**: Pure-Dart JSON-serializable `SaveStore` abstraction (`InMemorySaveStore` session store, `DailyCalendar` UTC math, Marathon leaderboard & Achievement persistence cleanly separated for one-swap disk/`SharedPreferences` storage in `docs/TODO.md`).
- **Endless Marathon (`lib/game/marathon_generator.dart`, `lib/ui/marathon_screen.dart`, `lib/game/level_runner.dart`)**: Infinite streamed street with distance-ramped hazard chunks (`generateChunk`), disabled Emergency Sip refills (fill decreases strictly from spills), automatic `200 m` rest-table checkpoints, live `Score = distance x remaining%` tracking, `"Bank Score"` HUD finish, and Top 10 local leaderboard sorted descending.
- **Daily Delivery & Share Card (`lib/ui/daily_screen.dart`, `lib/ui/daily_share_card.dart`)**: Worldwide deterministic `YYYYMMDD` UTC seed (`LevelGenerator.dailySeedForDate`), single official attempt per UTC calendar day paired with unlimited `"Practice Mode"` replays, consecutive UTC streak counter, and `RepaintBoundary`-to-PNG Share Card (procedural glass fill graphic, date, remaining %, steadiness %, streak, emoji strip) exported via `share_plus: 13.3.1`.
- **Pass-and-Play Relay (`lib/ui/relay_screen.dart`)**: Two-player single-device Relay mode: lobby with seeded course selector, Player 1 run -> spoiler-free `"Pass Phone to Player 2"` handoff -> identical seeded Player 2 run with fresh glass -> side-by-side Podium comparing remaining %, steadiness %, tips, stars, and playful Kenyan commentary (`RelayPodiumCaptions`).
- **All 6 World Bosses & `"Tray of Three"` Multi-Cup Physics (`assets/levels/w1_l06.json..w6_l06.json`, `lib/render/waiter_painter.dart`, `lib/render/glass_painter.dart`)**:
  - Updated W1 `"Mama Mboga's Rush Hour"` with escalating market-crowd shove frequency.
  - Upgraded W3 `"Tray of Three"` (`w3_l06.json`) to carry 3 independent `16`-column `LiquidSim` vessels on one wide serving tray (`StageForegroundPainter` + 3 HUD mini vials), coupling outer cups with tray rotational offset accelerations, scoring by 3-cup average, failing immediately if any single cup drops below `20%`, and auto-downgrading `16 -> 12` columns when rolling frame work exceeds `10.5 ms`.
  - Authored W4 `"Storm Crossing"` (`lamu_dhow`), W5 `"Monkey Heist"` (`mara_sundowner`), and W6 `"Gravity Storm"` (`orbit_cafe`), registered all 21 campaign levels in `LevelCatalog.levelIds`, and verified `BotPlayer(BotSkill.expert)` earns `3★` on every boss W1–W6.
- **20 Procedural Achievements (`lib/game/achievements.dart`, `lib/render/achievement_icon_painter.dart`, `lib/ui/achievements_screen.dart`)**: 20 local badges with shape-drawn vector icons (`First Zero Spill`, `Kibera Legend` 3★ W1, `10 Sneaky Sips`, `Monkey Proof` 100%, `Daily Streak of 7`, `Triple Balance Master` > 80%, plus 14 additional mode/craft milestones), HUD unlock snackbars, and an Achievements gallery screen reachable from Home (`lib/ui/hello_glass_screen.dart`).
- Added comprehensive replay/boss test suite `test/game/replay_modes_and_bosses_test.dart` (`116/116` tests passing, zero analyzer issues).

## [0.9.0] - 2026-12-08
### Added
- Built the complete game shell around gameplay (`lib/main.dart`, zero loading spinners, `< 1 s` restarts, bottom 40% one-handed control zones, minimum `48 dp` tap targets & `Semantics` in `lib/ui/theme.dart`):
  - **Splash (`1.5 s`)**: `lib/ui/splash_screen.dart` animating a tumbler filling and sloshing with Chai while silently preloading `WorldCatalog`, `LevelCatalog`, and `GameContentCatalog` into `PlayerProgress`.
  - **First-Launch Onboarding & Tutorial (`Levels 1–3`)**: Routes first launch directly through `Splash -> Calibration -> Level 1` with no Home menu wall, plus skippable interactive coach marks on Levels 1–3 (`Calibrate & Level Tray`, `Read the Telegraph`, `Pace Control`).
  - **Home (`lib/ui/hello_glass_screen.dart` + `lib/render/liquid_title_painter.dart`)**: `"DON'T SPILL"` logo rendered as 9 liquid-filled vector letter glyphs that tilt and slosh with phone roll, paired with bottom-40% `Play`, `Daily`, `Shop`, and `Settings` actions.
  - **World Map (`lib/ui/world_map_screen.dart`) & Level Select (`lib/ui/level_select_screen.dart`)**: Winding 6-world path with star gates, animated mini Baraka sprite at the frontier, and per-world level grids showing earned stars and best remaining `%`.
  - **Pre-Level Card (`lib/ui/pre_level_card.dart`)**: Procedural customer avatar portrait, ordered drink & Special Order badge, deduplicated hazard preview icons, drink/cup/tray pickers, and one-use perk selector.
  - **One-Handed HUD (`lib/ui/game_screen.dart` + `lib/render/hud_painters.dart`)**: Left vertical `LiquidVialPainter` with 25% triangle danger notch, bottom spirit-level `SteadyOMeterPainter` (bubble + center rails + non-color status glyphs), Pace indicator, `Hold Sip`, Pause, Order, Bot, and `< 1 s` Retry.
  - **Result Overlay**: Springy animated stars, `% remaining`, tips roll-up, pre-allocated `SloshHistoryChartPainter` curve with coral spill markers (`LevelRunner.sloshHistory` / `spillMarkSeconds`), prominent `Retry`, `Next`, clipboard `Share`, and `Map`.
  - **Shop & Localization (`lib/ui/shop_screen.dart`, `lib/ui/strings.dart`, `lib/ui/settings_screen.dart`)**: Category-filtered Shop (drinks, cups, trays, perks), zero-codegen EN/Swahili localization maps, Graphics Quality selector (`High`, `Medium`, `Low`), and Reset Progress confirmation dialog.
- Added end-to-end widget tests (`test/ui/app_shell_flow_test.dart`: first-launch onboarding `Splash -> Calibration -> Level 1 -> Result -> World Map`, `Home -> Level 1 -> Result`, Shop/Swahili/Quality/Reset, Tutorial L2–L3 coach & skip) and verified all screens at `360x800` in Chrome.

## [0.8.0] - 2026-12-08
### Added
- Created deterministic procedural audio synthesis script `tool/generate_sfx.dart` writing 25 44.1 kHz 16-bit mono WAV files (`3.66 MB` total, peaks `0.550–0.850`, zero clipping) into `assets/audio/`: 3 viscosity slosh loops (`slosh_thin`, `slosh_medium`, `slosh_thick`), 3 droplet plinks, spill splash, glass clink, 3 surface footsteps (`step_pavement`, `step_turf_deck`, `step_magboot`), 2 UI cues (`ui_pop`, `ui_whoosh`), delivery `success_arpeggio`, comedic `fail_sweep`, 6 ambient world loops, and 4 procedural pentatonic/percussion music loops.
- Implemented `lib/audio/audio_service.dart` using `flutter_soloud: 5.5.2` with a 16-voice circular sound pool, continuous viscosity-matched slosh loop pitch/gain modulation driven by `sloshEnergy` and tray angular velocity, music ducking during major events, independent SFX/music mutes and volumes, and app lifecycle pause/resume.
- Implemented `lib/audio/haptics_service.dart` using `vibration: 3.3.0` (`hasAmplitudeControl` runtime probe with `HapticFeedback` fallback) delivering continuous slosh-scaled vibration, pulsing danger ticks above `90%` rim ratio, sharp spill & delivery flourishes, and toggleable footstep ticks controlled via `SettingsScreen` (`PlayerSettings`).
- Implemented pure-Dart `lib/sim/juice_state.dart` (`JuiceState`) and `lib/render/juice_overlay_painter.dart` + tray trail/accents: `60 ms` hit-stop on spill start, `0.30x` final-drop slow-mo with camera zoom push-in, capped trauma screen shake, pulsing `< 25%` liquid red vignette, randomized floating captions (`"Eish!"`, `"Pole!"`, `"Steady, steady..."`, etc.), `1.5 s` tray ghost trail, 3-star celebration confetti, rolling tip counter, and springy end-of-level stars.
- Added audio WAV integrity, haptics, audio modulation, and juice unit tests in `test/audio/haptics_audio_juice_test.dart`, updated settings UI tests (`test/ui/settings_and_variety_ui_test.dart`), updated golden snapshots (`wideBowl`, `paperCup`, and stage previews), and verified live gameplay + spill-moment screenshot sequence in Chrome.

## [0.7.0] - 2026-12-08
### Added
- Expanded `lib/sim/liquid_spec.dart` to all 8 distinct drinks (`Water`, `Chai`, `Soda`, `Honey Tea`, `Mango Juice`, `Milkshake`, `Glowing Potion`, `Iced Drink`) plus `lib/sim/ice_floater_sim.dart` (3–5 custom 1D floater ice cubes riding the wave slope, bouncing off cup walls, adding velocity kicks & clink events) and `LiquidSim` viscous creep settling, whipped-cream/cherry slip penalty (`-8%` on steep spill), and lid spill blocking (`50%` spill block, `0.5x` tips).
- Expanded cups to all 5 shapes (`Tumbler`, `Mug`, `Tall Glass`, `Wide Bowl`, `Lidded Paper Cup`) in `lib/sim/glass_shape.dart` and `lib/render/glass_painter.dart`, added 4 trays (`Standard`, `Grippy`, `Heavy Wedding`, `Rubber Duck`) in `lib/sim/tray_spec.dart`, and 3 single-use perks (`Steady Hands`, `Coaster`, `Anti-Foam Pill`) in `lib/sim/perk_spec.dart`.
- Added data catalogs `assets/data/drinks.json`, `assets/data/cups.json`, and `assets/data/shop.json` loaded via `lib/data/game_catalog.dart`, star/tip unlock progression in `lib/game/player_progress.dart`, `+20%` Special Order bonus in `lib/game/scoring.dart`, and 6 authored World 3 levels (`assets/levels/w3_l01.json..w3_l06.json`, 18 total campaign levels).
- Added drink visual accents (`lib/render/drink_accents_painter.dart`, pulp specks & sparkles in `lib/render/particles.dart`), dev drink/cup/tray swappers on `SimLabScreen` and `RenderGalleryScreen`, and Pre-Level `Order & Loadout` customization card + active Perk trigger on `GameScreen`.
- Added distinct physics settling-time tests (`Water` fastest at `2.733 s` to `Honey Tea` slowest at `22.933 s`), catalog/unlock tests, and 18-level Bot difficulty validation (`Expert` 3 stars & `Avg >= 1` star across all 18 levels).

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
