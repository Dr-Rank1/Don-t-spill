import 'dart:ui' as ui;

import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/data/world_spec.dart';
import 'package:dont_spill/render/stage_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WorldCatalog & Parallax Draw Budgets', () {
    test('loads all 6 world JSON files with valid palettes, grounds, ambient, and 3-4 layers', () async {
      final worlds = await WorldCatalog.loadAll();

      expect(worlds.length, equals(6));
      final seenNumbers = <int>{};
      final seenGrounds = <GroundType>{};
      final seenAmbient = <AmbientParticleType>{};

      for (final world in worlds) {
        expect(seenNumbers.add(world.worldNumber), isTrue);
        expect(world.layers.length, inInclusiveRange(3, 4));
        seenGrounds.add(world.groundType);
        seenAmbient.add(world.ambientParticle);
        expect(world.palette.inkArgb, isNonZero);

        // Layers ordered back-to-front by parallax scroll factor.
        for (var i = 1; i < world.layers.length; i++) {
          expect(
            world.layers[i].scrollFactor,
            greaterThan(world.layers[i - 1].scrollFactor),
          );
        }
      }

      // World 1 is Mama's Chai Stall with 4 detailed parallax layers.
      expect(worlds.first.id, equals('mama_chai_stall'));
      expect(worlds.first.layers.length, equals(4));
      expect(seenGrounds.length, equals(6));
      expect(seenAmbient.length, equals(5));
    });

    test('every parallax layer across all 6 worlds stays <= 40 draw operations', () async {
      final worlds = await WorldCatalog.loadAll();
      const stageSize = Size(420.0, 360.0);

      for (final world in worlds) {
        for (final layer in world.layers) {
          for (final cameraX in <double>[0.0, 185.0, 1420.0]) {
            final painter = ParallaxLayerPainter(
              layer: layer,
              inkArgb: world.palette.inkArgb,
              cameraWorldX: cameraX,
            );
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder, Offset.zero & stageSize);
            painter.paint(canvas, stageSize);
            final picture = recorder.endRecording();
            picture.dispose();

            expect(
              painter.lastDrawOpCount,
              lessThanOrEqualTo(StageConfig.maxDrawOpsPerParallaxLayer),
              reason: '${world.id}/${layer.id} exceeded 40 draw ops at x=$cameraX',
            );
            expect(
              painter.lastDrawOpCount,
              greaterThan(0),
              reason: '${world.id}/${layer.id} emitted zero draw ops',
            );
          }
        }
      }
    });
  });
}
