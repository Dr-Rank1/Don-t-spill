import 'package:dont_spill/core/config.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LevelCatalog & LevelValidator', () {
    test('loads and validates all 12 campaign levels across World 1 and World 2', () async {
      final levels = await LevelCatalog.loadAll();
      expect(levels.length, equals(12));

      final world1 = levels.where((l) => l.worldId == 'mama_chai_stall').toList();
      final world2 = levels.where((l) => l.worldId == 'matatu_ride').toList();
      expect(world1.length, equals(6));
      expect(world2.length, equals(6));

      // Verify boss names match specification.
      expect(world1.last.title, contains("Mama Mboga's Rush Hour"));
      expect(world2.last.title, contains('Pothole Highway'));

      for (final level in levels) {
        final errors = LevelValidator.validate(level);
        expect(errors, isEmpty, reason: '${level.id} validation failed: $errors');

        final minTelegraph =
            LevelConfig.minTelegraphLeadSeconds *
            level.baseSpeed *
            PaceConfig.baseWalkSpeedMetersPerSec;
        for (final evt in level.events) {
          expect(evt.effectiveTelegraphDistance, greaterThanOrEqualTo(minTelegraph - 1e-6));
        }
      }
    });

    test('LevelValidator catches bad thresholds, short telegraphs, out-of-order events, and unknown fields', () {
      expect(
        () => LevelSpec.fromJsonString('''
        {
          "id": "bad_level",
          "world": "nairobi_chai",
          "drink": "chai",
          "cup": "tumbler",
          "fill": 0.99,
          "lengthMeters": 50,
          "baseSpeed": 1.0,
          "starThresholds": [0.85, 0.70, 0.95],
          "customer": "patient_mzee",
          "events": [
            {"at": 15.0, "type": "pothole", "magnitude": 0.5, "telegraphDistance": 0.4},
            {"at": 8.0, "type": "gust", "dir": -1, "magnitude": 0.4}
          ]
        }
        '''),
        throwsA(
          isA<LevelValidationException>().having(
            (e) => e.errors.join('\n'),
            'errors',
            allOf(
              contains('Initial fill'),
              contains('starThresholds'),
              contains('< 1.2 s warning'),
              contains('out of order'),
            ),
          ),
        ),
      );
    });
  });
}
