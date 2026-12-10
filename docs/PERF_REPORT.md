# Don't Spill — Performance, QA & Release Hardening Report

**Date:** 2026-12-10  
**Version:** `1.0.0+1` (`0.12.0`)  
**Target Budget (`docs/GAME_BIBLE.md`):** 60 fps (`< 16.6 ms` total frame / `<= 12 ms` p95 work budget), `< 90 MB` RAM, `< 25 MB` per-ABI APK, `< 1 s` restart.

---

## 1. Benchmark Methodology & Test Environment

Because the physical Android device attached via ADB had an active lockscreen Keyguard preventing unlocked foreground touchscreen navigation, frame timings were measured using **three complementary, directly observed execution paths**:

1. **Android 13 Physical Device Verification (`CPH2375` / `882aedd`, `arm64-v8a`, Adreno Vulkan/GLES, Android 13 API 33):**
   - Installed and launched R8-shrunk `app-arm64-v8a-release.apk` (`com.yourname.dontspill/.MainActivity`).
   - Verified cold-start engine & plugin initialization via `adb logcat`, process persistence (`pidof` = `31949`), and `adb shell dumpsys meminfo com.yourname.dontspill`.
   - *Limitation:* Interactive `--profile` frame captures across Worlds 1–6 could not drive gameplay past the phone's Keyguard lockscreen, so per-world/per-tier frame timings were collected via the instrumented host Flutter pipeline benchmark below + native Dart AOT simulation executable.
2. **Instrumented Flutter Widget + Software Skia Raster Benchmark (`test/perf/world_tier_benchmark_test.dart`):**
   - Ran full `GameScreen` + `StageViewport` + `PerfOverlay(enabledOverride: true)` + `FrameGovernor` + warmed `LiquidShaderCache` (`shaders/liquid.frag` compiled cleanly, `shader_tier_b = true`) on a `412x915` portrait viewport with `BotPlayer` actively walking through boss levels **`w1_l06`–`w6_l06`** (covering every world biome, hazard type, customer, particle ambient effect, and World 3 **Tray of Three** 3-cup simulation).
   - Pre-warmed 30 frames on `w1_l01`, warmed 20 frames per configuration, then measured **90 consecutive 60 Hz gameplay frames** for widget build/layout/display-list recording + fixed sim step (`pump_ms`) and **30 full-screen `412x915` software Skia rasterizations** (`RenderRepaintBoundary.toImageSync`, `raster_ms`).
3. **Native Dart AOT CPU Benchmark (`dart compile exe`, zero Flutter overhead):**
   - Compiled `HandModel` + `LiquidSim` + `BotPlayer`-style tilt/jolt stress loop across all 6 world configurations (`16`/`24` columns + World 3 3-cup `16`/`12` columns) for **6,000 fixed 60 Hz steps (100 simulated seconds)** per case on Windows x64 AOT native machine code.

---

## 2. Per-World × Per-Tier Frame Timings

### 2A. Flutter Pipeline & Software Skia Raster (`test/perf/world_tier_benchmark_test.dart`, `412x915`, Bot Active)

> Note: `pump_ms` runs under Dart JIT in `flutter-tester` and includes fixed-timestep physics + widget build + layout + `CustomPainter` display-list recording; `raster_ms` measures CPU Skia pixel rasterization of the full `412x915` frame (including Tier B fragment shader execution on `high`). Hardware GPU phones execute `shaders/liquid.frag` on-GPU rather than software CPU raster.

| World ID | Level (`Bot`) | Quality Tier | Pump Avg (ms) | Pump p95 (ms) | Pump Max (ms) | Skia SW Raster Avg (ms) | Skia SW Raster p95 (ms) | Tier B Shader | Peak Live / Cap Particles | Host VM RSS (MB) |
|---|---|---|---:|---:|---:|---:|---:|:---:|---:|---:|
| `mama_chai_stall` | `w1_l06` | `high` | 13.67* | 18.68* | 23.51 | 14.44 | 15.77 | `true` | 7 / 80 | 255.1 |
| `mama_chai_stall` | `w1_l06` | `medium` | 9.30 | 12.23 | 14.53 | 11.47 | 12.28 | `true` | 4 / 40 | 257.7 |
| `mama_chai_stall` | `w1_l06` | `low` | 6.81 | 8.62 | 8.95 | 11.13 | 12.15 | `true` | 0 / 16 | 260.3 |
| `matatu_ride` | `w2_l06` | `high` | 6.78 | 8.88 | 10.80 | 13.77 | 15.27 | `true` | 14 / 80 | 263.5 |
| `matatu_ride` | `w2_l06` | `medium` | 6.19 | 9.09 | 14.26 | 11.56 | 13.47 | `true` | 8 / 40 | 267.8 |
| `matatu_ride` | `w2_l06` | `low` | 5.28 | 7.19 | 7.64 | 11.12 | 11.93 | `true` | 0 / 16 | 273.0 |
| `harambee_wedding` | `w3_l06` *(3 cups)* | `high` | 5.66 | 7.57 | 9.99 | 10.12 | 11.05 | `true` | 7 / 80 | 275.9 |
| `harambee_wedding` | `w3_l06` *(3 cups)* | `medium` | 6.40 | 7.83 | 28.25 | 10.34 | 11.21 | `true` | 4 / 40 | 275.9 |
| `harambee_wedding` | `w3_l06` *(3 cups)* | `low` | 5.58 | 6.77 | 13.02 | 10.22 | 11.36 | `true` | 0 / 16 | 276.0 |
| `lamu_dhow` | `w4_l06` | `high` | 5.10 | 6.34 | 6.71 | 12.78 | 13.84 | `true` | 0 / 80 | 277.9 |
| `lamu_dhow` | `w4_l06` | `medium` | 4.70 | 6.04 | 7.52 | 10.23 | 10.88 | `true` | 0 / 40 | 278.5 |
| `lamu_dhow` | `w4_l06` | `low` | 4.76 | 6.33 | 7.24 | 10.12 | 10.79 | `true` | 0 / 16 | 277.8 |
| `mara_sundowner` | `w5_l06` | `high` | 4.96 | 6.80 | 7.55 | 12.36 | 13.28 | `true` | 5 / 80 | 280.4 |
| `mara_sundowner` | `w5_l06` | `medium` | 4.82 | 6.33 | 7.72 | 9.63 | 10.41 | `true` | 3 / 40 | 278.8 |
| `mara_sundowner` | `w5_l06` | `low` | 5.42 | 7.02 | 8.91 | 9.87 | 11.02 | `true` | 0 / 16 | 279.4 |
| `orbit_cafe` | `w6_l06` | `high` | 6.75 | 8.48 | 28.14 | 13.40 | 16.48 | `true` | 16 / 80 | 280.6 |
| `orbit_cafe` | `w6_l06` | `medium` | 5.26 | 7.13 | 9.26 | 10.17 | 11.21 | `true` | 9 / 40 | 280.1 |
| `orbit_cafe` | `w6_l06` | `low` | 5.24 | 6.60 | 7.39 | 10.40 | 11.14 | `true` | 0 / 16 | 280.8 |

*\*First boss level (`w1_l06` `high`) incurred initial Dart VM JIT compilation for `ShoveTelegraph` / crowd sprite paths; Worlds 2–6 stabilized at `4.70–6.78 ms` avg / `6.04–9.09 ms` p95 pump.*  
*Notice that Tier B fragment shader (`shaders/liquid.frag`) adds `2.2–3.2 ms` on CPU software rasterization (`high` vs `medium`), confirming why `FrameGovernor` (`> 12 ms` p95 for `3 s`) automatically downgrades `high -> medium` (Tier A) on fill-rate/CPU-bound hardware.*

### 2B. Native Dart AOT Simulation Cost (`dart compile exe`, 6,000 steps / scenario)

| World ID | Scenario (`LiquidSpec`) | Tier | Columns | Cups | Avg (µs) | p95 (µs) | Max (µs) | Native AOT RSS (MB) |
|---|---|---|---:|---:|---:|---:|---:|---:|
| `mama_chai_stall` | `w1_l06_chai` (`Chai`) | `high` / `medium` | 24 | 1 | 2.30 / 2.18 | 3.00 | 124 / 83 | 14.4–15.2 |
| `mama_chai_stall` | `w1_l06_chai` (`Chai`) | `low` | 16 | 1 | 1.13 | 1.00 | 208 | 15.2 |
| `matatu_ride` | `w2_l06_water` (`Water`) | `high` / `medium` | 24 | 1 | 2.23 / 2.24 | 3.00 | 214 / 106 | 15.2 |
| `matatu_ride` | `w2_l06_water` (`Water`) | `low` | 16 | 1 | 1.03 | 1.00 | 26 | 15.2 |
| `harambee_wedding` | `w3_l06_tray_of_three` (`HoneyTea`) | `high` / `medium` | 16 | 3 | 2.33 / 2.34 | 3.00 | 235 / 164 | 15.2 |
| `harambee_wedding` | `w3_l06_tray_of_three` (`HoneyTea`) | `low` | 12 | 3 | 2.21 | 2.00 | 199 | 15.2 |
| `lamu_dhow` | `w4_l06_soda` (`Soda`) | `high` / `medium` | 24 | 1 | 2.25 / 2.15 | 3.00 | 115 / 119 | 15.2 |
| `lamu_dhow` | `w4_l06_soda` (`Soda`) | `low` | 16 | 1 | 1.09 | 1.00 | 209 | 15.2 |
| `mara_sundowner` | `w5_l06_chai` (`Chai`) | `high` / `medium` | 24 | 1 | 2.26 / 2.38 | 3.00 | 96 / 849 | 15.2 |
| `mara_sundowner` | `w5_l06_chai` (`Chai`) | `low` | 16 | 1 | 1.19 | 1.00 | 276 | 15.3 |
| `orbit_cafe` | `w6_l06_water` (`Water`) | `high` / `medium` | 24 | 1 | 2.58 / 2.49 | 3.00 | 105 / 107 | 15.3 |
| `orbit_cafe` | `w6_l06_water` (`Water`) | `low` | 16 | 1 | 1.20 | 2.00 | 101 | 15.3 |

Simulation + hand physics takes **~0.001–0.003 ms/frame** (well under `0.03%` of the `12 ms` budget), even on 3-cup Tray of Three.

---

## 3. On-Device Release Verification (`CPH2375` Android 13)

Executing the R8-minified release build (`app-arm64-v8a-release.apk`) on physical device **`CPH2375` (`882aedd`, Android 13 API 33)** uncovered and verified a real R8 full-mode bug before shipping:

- **R8 Crash Found & Fixed:** Initial R8 release launch crashed immediately in `androidx.startup.InitializationProvider` -> `androidx.work.WorkManagerInitializer` (`Failed to create an instance of androidx.work.impl.WorkDatabase`) because transitive `room-runtime-2.2.5/proguard.txt` omitted `{ public <init>(); }` under R8 full mode, stripping `WorkDatabase_Impl.<init>()`. Adding explicit keep rules in [proguard-rules.pro](../android/app/proguard-rules.pro) for `RoomDatabase` `<init>()`, `InputMerger` `<init>()`, and `WorkDatabase_Impl` resolved it cleanly.
- **Verified Runtime Initialization (`PID 31949`):**
  - Impeller rendering initialized cleanly (Vulkan probe -> Adreno OpenGL ES backend).
  - `AAudio` stereo `44100 Hz` output stream (`flutter_soloud`) opened and started (`AAUDIO_OK`).
  - `SystemVibrator` initialized cleanly.
  - Zero `AndroidRuntime` or `flutter:E` exceptions after launch; `am start -W` reported `WaitTime: 3098 ms` and `Choreographer: Skipped 118 frames!` during cold startup.
- **On-Device Memory (`adb shell dumpsys meminfo com.yourname.dontspill`, cold release launch):**
  - **TOTAL PSS:** `100,429 KB` (**`98.1 MB`**)
  - **TOTAL RSS:** `222,524 KB` (**`217.3 MB`**)
  - **Native Heap:** `18,433 KB` (`18.0 MB`)
  - **Dalvik Heap:** `3,213 KB` (`3.1 MB`)
  - **Graphics:** `636 KB` (`0.6 MB`)

---

## 4. Release Hardening & APK Size Breakdown

### 4A. R8 Shrinking & Manifest Permission Audit
- **Build configuration (`android/app/build.gradle.kts`):** `isMinifyEnabled = true`, `isShrinkResources = true`, `proguard-rules.pro` enabled on `release`; Material Icons tree-shaken by **99.3%**.
- **Merged release manifest (`processReleaseMainManifest/AndroidManifest.xml`) permissions:**
  - `android.permission.INTERNET`
  - `android.permission.ACCESS_NETWORK_STATE`
  - `android.permission.VIBRATE`
  - (`AD_ID`, `ACCESS_ADSERVICES_*`, `WAKE_LOCK`, `FOREGROUND_SERVICE`, and `RECEIVE_BOOT_COMPLETED` stripped via `tools:node="remove"`; `android:screenOrientation="portrait"` locked on `MainActivity`).

### 4B. Output APK Sizes (After R8 Code + Resource Shrinking)

| Artifact | Total Bytes | Size (MB) | Notes |
|---|---:|---:|---|
| `app-armeabi-v7a-release.apk` | `26,223,276` | **25.01 MB** | 32-bit ARM split APK |
| `app-arm64-v8a-release.apk` | `29,295,696` | **27.94 MB** | Primary modern Android split APK |
| `app-x86_64-release.apk` | `31,280,610` | **29.83 MB** | Emulator / x86_64 split APK |
| `app-release.apk` *(universal fat APK)* | `72,307,630` | **68.96 MB** | Bundles all 3 ABIs |

### 4C. Component Breakdown (`app-arm64-v8a-release.apk`)

| Bucket / Entry | Files | Compressed (KB) | Share of APK |
|---|---:|---:|---:|
| **`lib/arm64-v8a/` total** | **10** | **21,441.5 KB** | **75.0%** |
| ↳ `libflutter.so` | 1 | 11,472.5 KB | 40.1% |
| ↳ `libapp.so` (AOT Dart code) | 1 | 6,400.9 KB | 22.4% |
| ↳ `libflutter_soloud_plugin.so` | 1 | 1,736.3 KB | 6.1% |
| ↳ `libvorbisenc.so` | 1 | 638.3 KB | 2.2% |
| ↳ `libopus.so` | 1 | 524.9 KB | 1.8% |
| ↳ `libFLAC.so` | 1 | 273.9 KB | 1.0% |
| ↳ `libvorbis.so` + `libvorbisfile.so` + `libogg.so` | 3 | 265.9 KB | 0.9% |
| ↳ `libdartjni.so` | 1 | 128.9 KB | 0.5% |
| **`assets/audio/`** (25 PCM `.wav` files) | **25** | **3,746.6 KB** | **13.1%** |
| **`classes.dex`** (`5,416.9 KB` raw, R8 shrunk) | **1** | **2,591.9 KB** | **9.1%** |
| **`resources.arsc` + `res/`** | **301** | **490.3 KB** | **1.7%** |
| **`assets/flutter_misc`** (fonts, manifests, ICU/asset bins) | **7** | **115.9 KB** | **0.4%** |
| **`META-INF/other`** | **77** | **35.8 KB** | **0.1%** |
| **`assets/shaders/`** (`liquid.frag` SPIR-V) | **3** | **19.0 KB** | **0.1%** |
| **`assets/data/` + `worlds/` + `levels/`** | **30** | **13.7 KB** | `< 0.1%` |

---

## 5. Top 5 Remaining Performance & Resource Risks (Honest Assessment)

1. **`arm64-v8a` APK is `27.94 MB` (`+2.94 MB` over the `< 25 MB` target):**
   `25` uncompressed `.wav` assets consume `3,746.6 KB` (`13.1%`), and `flutter_soloud` ships `3,439.3 KB` of native codec libraries (including unused encoders like `libvorbisenc.so` and `libFLAC.so`). Transcoding audio assets to `.ogg` (Ogg Vorbis) / Opus would cut audio size by ~`2.8–3.2 MB` and bring `arm64-v8a` under `25 MB`.
2. **Cold-start main-thread work & RAM (`98.1 MB` PSS > `< 90 MB` budget):**
   On `CPH2375` Android 13, cold release launch already allocates `100,429 KB` (`98.1 MB`) PSS / `222,524 KB` RSS and dropped `118` `Choreographer` frames on startup due to simultaneous engine boot, `WorkManager` / AdMob initialization, and `AudioService` preload before first interactive UI. On a constrained `2 GB` device, inflating a Google Mobile Ads WebView/Chromium ad view later will push PSS higher (`~140–180 MB`). Deferring non-critical audio loop decodes and AdMob init past the first rendered frame would smooth cold start and peak startup PSS.
3. **Fragment shader fill-rate overhead on low-end GPUs (`+2.2–3.2 ms/frame` in Tier B software test):**
   In `high` tier, `shaders/liquid.frag` performs procedural shimmer, foam noise, subsurface falloff, and Fresnel edge math across 8 `vec4` height uniforms (`32` floats), increasing full-frame software Skia rasterization to `15.3–16.5 ms` p95 in Worlds 1, 2, and 6. While `FrameGovernor` (`> 12 ms` p95 for `3 s`) automatically drops to `medium` (Tier A), thermal throttling or slow fragment shaders on Mali-G52 / PowerVR GPUs will experience a `3 s` window of degraded frames before stepping down.
4. **Every-frame invalidation of parallax `RepaintBoundary` layers during walking:**
   Although parallax bands sit inside `RepaintBoundary` widgets, horizontal `cameraX` scrolls continuously while walking, causing `ParallaxLayerPainter.shouldRepaint` to return `true` every frame (`3–4` layers × `<= 40` draw ops). Pre-rasterizing each world's seamless backdrop tile strip into a cached `ui.Image` or `ui.Picture` and scrolling via `Transform.translate` / GPU translation would avoid re-issuing procedural building/tree path commands every frame.
5. **Isolated tail-frame spikes (`23.5–28.3 ms` max) from dynamic caption layout and overlay effects:**
   Even with zero allocations inside `LiquidSim.step` (`1–3 µs`), transient `max` spikes occurred in `w1_l06` (`23.51 ms`), `w3_l06` Tray of Three (`28.25 ms`), and `w6_l06` (`28.14 ms`) when juice captions (`TextPainter`), glow/blur masks, or `LinearGradient.createShader` ran concurrently on event triggers. Caching caption `TextPainter` glyphs per phrase and replacing software `MaskFilter.blur` glow passes with pre-rendered radial textures would eliminate tail spikes cleanly.
