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
- [x] Define level & hazard telegraph (>= 1.2 s lead time) course schemas, World 1–2 campaign levels (`w1_l01..w2_l06`), scoring, and Endless/Daily procedural generator.
- [ ] Author authored campaign levels for Worlds 3–6 (`harambee_wedding`, `lamu_dhow`, `mara_sundowner`, `orbit_cafe`) and star/tip unlock progression.
- [ ] Implement drink & cup presets (chai glass, coconut bowl, demitasse, orbit bulb) and star/tip unlock progression.

## Audio (`lib/audio/`, `tool/`)
- [ ] Create synthesis script in `tool/` to procedurally generate splash, clink, footstep, and Swahili-flavored stinger WAV/PCM assets (no downloaded audio).
- [ ] Build low-overhead audio playback manager in `lib/audio/`.

## Monetization & Platform (`lib/monetization/`, `integration_test/`)
- [ ] Define non-intrusive tip-jar / cosmetic unlock hooks in `lib/monetization/`.
- [ ] Add `integration_test/` portrait gameplay smoke tests and Android release APK size (< 25 MB) + frame-time (< 10 ms) + RAM (< 90 MB) profiling on 2 GB target hardware.
