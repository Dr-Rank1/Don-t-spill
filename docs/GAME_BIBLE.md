# Don't Spill — Game Bible

## 1. Pitch
You are **Baraka**, a waiter with the steadiest hands in Nairobi. Carry a brimming drink through chaotic places by tilting your phone. **ROLL** balances the tray. **PITCH** controls walking pace. Every drop counts, and customers react to what actually arrives.

---

## 2. Core Gameplay Loop (20–45 s per level)
1. **Order Up**: A customer calls for a signature drink in a specific cup (tall chai glass, wide coconut bowl, espresso demitasse, zero-G bulb).
2. **Walk & Read**: Tilt **PITCH** forward/back to regulate Baraka's walking pace through the stage; watch the path ahead for telegraphed hazards.
3. **Counter-Tilt Smoothly**: Tilt **ROLL** left/right to keep the tray level against bumps, turns, wind gusts, and deck sway—smooth accelerations keep the wave tame, while frantic snaps whip liquid over the rim.
4. **Deliver**: Reach the table before the timer bonuses fade. Remaining liquid percentage (`0–100%`), smoothness bonus, and delivery speed determine tips and `1–3` stars.
5. **Customer Reaction**:
   - **90–100% ("Safi sana!" / "Asante!")**: Big grin, generous tip, celebratory sip.
   - **60–89% ("Si mbaya!")**: Raised eyebrow, polite nod, standard tip.
   - **1–59% ("Eish, half a cup!")**: Dramatic side-eye at a wet napkin, tiny coin tip.
   - **0% Spill ("Pole, Baraka!")**: Comedic splat/puddle/splash freeze-frame, instant `< 1 s` tap-to-retry.
6. **Progression**: Tips and stars unlock new drinks (different viscosities, foam tops, ice cubes), tricky cup silhouettes (wide & shallow vs tall & narrow), and new worlds.

---

## 3. Design Pillars
1. **Smooth is skill**: Sudden jerks inject high-frequency slosh energy into the surface; slow, anticipatory counter-tilts keep the liquid calm.
2. **Readable chaos**: Every hazard is telegraphed **at least 1.2 s ahead** with unmistakable visual cues (dust puffs, brake lights, drum beats, wave crests, monkey shadows, gravity rings) and clean silhouette contrast.
3. **Funny failure**: Spills are never punishing—Baraka's wide eyes, dramatic splashes, customer facial reactions, and snappy `< 1 s` restarts turn failures into laughs and "one more try" moments.
4. **Clip-worthy**: The liquid always looks great—crisp meniscus curve, specular shimmer, foam/bubbles, and flying droplets rendered procedurally at 60 fps.

---

## 4. Controls & Feel
- **Portrait-only, one-handed or two-handed natural hold**:
  - **ROLL** (left/right tilt around phone's long axis): Directly tilts the serving tray and shifts lateral gravity component on the liquid.
  - **PITCH** (forward/back tilt): Controls Baraka's walking speed (neutral resting angle = steady stroll; lean forward = brisk trot; lean back = cautious creep / brake before hazards).
- **Accessibility & Dev Harness**:
  - Low-pass filtered accelerometer input (`SensorTiltSource`) tames hand tremor on budget Android sensors.
  - Full keyboard + on-screen drag slider parity (`DebugTiltSource`) enables rapid Chrome/desktop testing.

---

## 5. Worlds (6 Chapters)
1. **World 1 — Mama's Chai Stall**
   - *Setting*: Sun-drenched Nairobi street stall, dusty curbs, bustling morning commuters.
   - *Hazards*: Sidewalk potholes, rushing pedestrians, stray boda-boda curb splashes, uneven paving slabs.
   - *Signature Drinks*: Spiced Kenyan Tangawizi Chai, Mandazi Milk Tea.
2. **World 2 — Matatu Ride**
   - *Setting*: Inside a vibrant neon-trimmed matatu weaving down Ngong Road—the floor itself pitches, brakes, and jolts over speed bumps.
   - *Hazards*: Sudden matatu braking ("Shika!"), speed bumps (rumble strips), sharp corner swerves, conductor squeeze-bys.
   - *Signature Drinks*: Passion Juice, Cold Soda Float.
3. **World 3 — Harambee Wedding**
   - *Setting*: Joyful outdoor garden marquee with billowing canvas, speakers thumping, and guests dancing.
   - *Hazards*: Bass-drop floor bounce on the dance floor, darting flower-girl/ring-bearer kids, sudden tent wind gusts.
   - *Signature Drinks*: Hibiscus Hibiscus-Mint Punch, Mango Lassi Tower.
4. **World 4 — Lamu Dhow**
   - *Setting*: Sunlit Swahili coast aboard a wooden sailing dhow gliding past mangrove channels.
   - *Hazards*: Continuous rhythmic wave roll on the deck, boom-swing gusts, sudden swell crests.
   - *Signature Drinks*: Fresh Dafu (Coconut Water), Tamarind Cooler.
5. **World 5 — Mara Sundowner**
   - *Setting*: Golden-hour acacia camp lookout overlooking the savannah.
   - *Hazards*: Cheeky vervet monkey ambushes (telegraphed rustles/shadows), rocky uneven footpaths, sudden safari-jeep ruts.
   - *Signature Drinks*: Dawa Mocktail (honey, lime, ginger), Baobab Sunset Fizz.
6. **World 6 — Orbit Cafe**
   - *Setting*: Afro-futurist orbital observation lounge looking down on East Africa from low Earth orbit.
   - *Hazards*: Telegraphed low-gravity pulses (floating droplets & slow-motion slosh waves), magnetic boot clanks, airlock breeze bursts.
   - *Signature Drinks*: Stardust Boba, Zero-G Espresso Sphere.

---

## 6. Visual Direction ("Look")
- **Palette**: Bright flat daylight palette grounded in warm golds (`#F4A922`, `#FFE7B3`), sunlit cream (`#FFF7E6`), coastal teals (`#169E8E`, `#0F766E`), coral spill alerts (`#E85D3F`), and soft warm-espresso outlines (`#26211D`) instead of harsh pure black.
- **Line & Shape**: Thick, rounded, friendly outlines (`3–4 px`), big high-contrast glass centered cleanly in portrait view so players can read liquid height at a glance while moving.
- **Characters**: Expressive geometric characters built purely from circles and rounded rectangles (Baraka's bow-tie & tray, expressive wide eyes, varied customers) rendered via `CustomPainter`—zero bitmap sprites.
- **Shaders & Budget**: Procedural `CustomPainter` + lightweight GLSL fragment shaders targeting steady **60 fps**, **< 10 ms** UI thread per frame, **< 90 MB** RAM, and **< 25 MB** APK on 2 GB Android 13 phones.

---

## 7. Tone & Localization Flavor
- Lighthearted, warm, upbeat humor—never mean-spirited.
- Crisp English UI sprinkled with natural Kenyan/Swahili flavor:
  - *"Eish!"* (narrow save / wobble)
  - *"Pole!"* (sympathetic spill / retry)
  - *"Asante!"* / *"Safi sana!"* (smooth delivery / praise)
  - *"Twende!"* (start level / go)
  - *"Haraka!"* (timer hurry prompt)
