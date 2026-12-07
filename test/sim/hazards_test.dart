import 'package:dont_spill/sim/hazards.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Perlin1D & 10-Hazard Catalog', () {
    test('Perlin1D is deterministic and smooth in [-1, 1]', () {
      final a = Perlin1D(seed: 42);
      final b = Perlin1D(seed: 42);

      for (var i = 0; i < 100; i++) {
        final x = i * 0.13;
        final va = a.sample(x);
        final vb = b.sample(x);
        expect(va, equals(vb));
        expect(va.abs(), lessThanOrEqualTo(1.0 + 1e-9));
      }
    });

    test('pothole, speed_bump, stairs, gust, shove emit distinct physical effects', () {
      const pothole = HazardEventSpec(atMeters: 8.0, type: HazardType.pothole, direction: 1, magnitude: 0.6);
      final potEngine = HazardEngine(events: const [pothole], lengthMeters: 40.0);
      final potBefore = potEngine.step(dt: 0.016, distanceMeters: 6.0, deltaDistanceMeters: 0.1);
      expect(potBefore.verticalJolt, equals(0.0));
      expect(potEngine.visibleTelegraphs.length, equals(1)); // Within telegraph window!

      final potHit = potEngine.step(dt: 0.016, distanceMeters: 8.1, deltaDistanceMeters: 0.1);
      expect(potHit.verticalJolt, greaterThan(4.0));
      expect(potHit.impulseTorque.abs(), greaterThan(0.5));

      const bump = HazardEventSpec(atMeters: 10.0, type: HazardType.speedBump, magnitude: 0.8);
      final bumpEngine = HazardEngine(events: const [bump], lengthMeters: 40.0);
      bumpEngine.step(dt: 0.016, distanceMeters: 10.05, deltaDistanceMeters: 0.05);
      final bumpMid = bumpEngine.step(dt: 0.25, distanceMeters: 10.4, deltaDistanceMeters: 0.35);
      expect(bumpMid.directGlassAccelY, greaterThan(1.0));
      expect(bumpMid.directGlassAccelX, greaterThan(0.05));

      const stairs = HazardEventSpec(atMeters: 10.0, type: HazardType.stairs, magnitude: 0.7, durationSeconds: 1.5);
      final stairsEngine = HazardEngine(events: const [stairs], lengthMeters: 40.0);
      var stairHits = 0;
      for (var s = 0; s < 100; s++) {
        final out = stairsEngine.step(dt: 0.016, distanceMeters: 10.0 + s * 0.02, deltaDistanceMeters: 0.02);
        if (out.verticalJolt > 0.0) {
          stairHits++;
        }
      }
      expect(stairHits, greaterThanOrEqualTo(4));

      const gust = HazardEventSpec(atMeters: 10.0, type: HazardType.gust, direction: -1, magnitude: 0.6, durationSeconds: 2.0);
      final gustEngine = HazardEngine(events: const [gust], lengthMeters: 40.0);
      gustEngine.step(dt: 0.016, distanceMeters: 10.1, deltaDistanceMeters: 0.1);
      final gustActive = gustEngine.step(dt: 0.4, distanceMeters: 10.7, deltaDistanceMeters: 0.6);
      expect(gustActive.continuousTorque, lessThan(-1.0));

      const shove = HazardEventSpec(atMeters: 10.0, type: HazardType.shove, direction: 1, magnitude: 0.7);
      final shoveEngine = HazardEngine(events: const [shove], lengthMeters: 40.0);
      final shoveHit = shoveEngine.step(dt: 0.016, distanceMeters: 10.05, deltaDistanceMeters: 0.05);
      expect(shoveHit.lateralForce, greaterThan(3.0));
    });

    test('matatu brake/launch act directly on glass; wave_roll, monkey_ambush, low_g_pulse, tremor & rest_stop work cleanly', () {
      const brake = HazardEventSpec(atMeters: 8.0, type: HazardType.brake, magnitude: 0.7, durationSeconds: 1.4);
      const launch = HazardEventSpec(atMeters: 16.0, type: HazardType.launch, magnitude: 0.7, durationSeconds: 1.4);
      final matatu = HazardEngine(events: const [brake, launch], lengthMeters: 40.0);

      matatu.step(dt: 0.016, distanceMeters: 8.05, deltaDistanceMeters: 0.05);
      final brakeOut = matatu.step(dt: 0.3, distanceMeters: 8.5, deltaDistanceMeters: 0.45);
      expect(brakeOut.directGlassAccelX, greaterThan(0.15));
      expect(brakeOut.impulseTorque, equals(0.0));
      expect(brakeOut.continuousTorque, equals(0.0));

      // Advance past brake's 1.4s duration before hitting launch at 16.0m.
      matatu.step(dt: 1.5, distanceMeters: 12.0, deltaDistanceMeters: 3.5);
      matatu.step(dt: 0.016, distanceMeters: 16.05, deltaDistanceMeters: 4.05);
      final launchOut = matatu.step(dt: 0.3, distanceMeters: 16.5, deltaDistanceMeters: 0.45);
      expect(launchOut.directGlassAccelX, lessThan(-0.15));
      expect(launchOut.impulseTorque, equals(0.0));

      const wave = HazardEventSpec(atMeters: 5.0, type: HazardType.waveRoll, direction: 1, magnitude: 0.8, durationSeconds: 4.5, periodSeconds: 4.0);
      final waveEngine = HazardEngine(events: const [wave], lengthMeters: 40.0);
      waveEngine.step(dt: 0.016, distanceMeters: 5.05, deltaDistanceMeters: 0.05);
      final w1 = waveEngine.step(dt: 1.0, distanceMeters: 6.5, deltaDistanceMeters: 1.45);
      final w2 = waveEngine.step(dt: 2.0, distanceMeters: 9.5, deltaDistanceMeters: 3.0);
      expect(w1.continuousTorque.sign, equals(-w2.continuousTorque.sign));

      const monkey = HazardEventSpec(atMeters: 6.0, type: HazardType.monkeyAmbush, direction: 1, magnitude: 0.6);
      final monkeyEngine = HazardEngine(events: const [monkey], lengthMeters: 40.0);
      final mLand = monkeyEngine.step(dt: 0.016, distanceMeters: 6.05, deltaDistanceMeters: 0.05);
      expect(mLand.impulseTorque, greaterThan(1.0));
      final mTremor = monkeyEngine.step(dt: 0.5, distanceMeters: 6.8, deltaDistanceMeters: 0.75);
      expect(mTremor.continuousTorque.abs(), greaterThan(0.01));

      const pulse = HazardEventSpec(atMeters: 6.0, type: HazardType.lowGPulse, magnitude: 0.8, durationSeconds: 3.0);
      final orbitEngine = HazardEngine(events: const [pulse], lengthMeters: 40.0);
      orbitEngine.step(dt: 0.016, distanceMeters: 6.05, deltaDistanceMeters: 0.05);
      var minG = 2.0;
      var maxG = 0.0;
      for (var s = 0; s < 60; s++) {
        final out = orbitEngine.step(dt: 0.05, distanceMeters: 6.1 + s * 0.05, deltaDistanceMeters: 0.05);
        if (out.gravityMultiplier < minG) {
          minG = out.gravityMultiplier;
        }
        if (out.gravityMultiplier > maxG) {
          maxG = out.gravityMultiplier;
        }
      }
      expect(minG, closeTo(0.35, 0.06));
      expect(maxG, closeTo(1.40, 0.06));

      const rest = HazardEventSpec(atMeters: 20.0, type: HazardType.restStop, magnitude: 0.0);
      final fatigueEngine = HazardEngine(events: const [rest], lengthMeters: 40.0, ambientFatigueStrength: 0.8);
      fatigueEngine.step(dt: 0.016, distanceMeters: 20.0, deltaDistanceMeters: 20.0);
      expect(fatigueEngine.fatigueLevel, closeTo(0.5, 1e-6));
      expect(fatigueEngine.alignedRestStop(20.4), isNotNull);
      fatigueEngine.resetFatigue();
      expect(fatigueEngine.fatigueLevel, equals(0.0));
    });
  });
}
