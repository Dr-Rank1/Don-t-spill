# Don't Spill — TODO & Roadmap Backlog

Items intentionally deferred from Milestone 1 so there are no silent placeholders:

## Simulation (`lib/sim/`)
- [ ] Implement 1D shallow-water / multi-mode slosh physics solver driven by tray roll acceleration and walking acceleration.
- [ ] Add rim overflow calculation, drop-loss tracking (`0–100%`), and droplet particle emission.
- [ ] Add hazard force impulses (potholes, matatu brakes, wind gusts, wave deck roll, low-gravity pulses).

## Rendering & Shaders (`lib/render/`, `shaders/`)
- [ ] Write GLSL fragment shader for clip-worthy liquid meniscus, refraction highlight, and foam cap.
- [ ] Implement procedural Baraka character (circles + rounded rects) and walking gait animation coupled to pitch pace.
- [ ] Implement customer reaction animations ("Safi sana!", "Eish!", "Pole!").

## Levels, Worlds & Progression (`lib/data/`, `assets/levels/`, `assets/worlds/`)
- [ ] Define level & hazard telegraph (>= 1.2 s lead time) data schemas and world definitions for all 6 worlds.
- [ ] Implement drink & cup presets (chai glass, coconut bowl, demitasse, orbit bulb) and star/tip unlock progression.

## Audio (`lib/audio/`, `tool/`)
- [ ] Create synthesis script in `tool/` to procedurally generate splash, clink, footstep, and Swahili-flavored stinger WAV/PCM assets (no downloaded audio).
- [ ] Build low-overhead audio playback manager in `lib/audio/`.

## Monetization & Platform (`lib/monetization/`, `integration_test/`)
- [ ] Define non-intrusive tip-jar / cosmetic unlock hooks in `lib/monetization/`.
- [ ] Add `integration_test/` portrait gameplay smoke tests and Android release APK size (< 25 MB) + frame-time (< 10 ms) + RAM (< 90 MB) profiling on 2 GB target hardware.
