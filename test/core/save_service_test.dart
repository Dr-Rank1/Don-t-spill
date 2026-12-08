import 'dart:convert';
import 'dart:io';

import 'package:dont_spill/core/local_stats.dart';
import 'package:dont_spill/core/save_service.dart';
import 'package:dont_spill/data/game_catalog.dart';
import 'package:dont_spill/data/level_spec.dart';
import 'package:dont_spill/data/save_store.dart';
import 'package:dont_spill/game/player_progress.dart';
import 'package:dont_spill/game/player_settings.dart';
import 'package:dont_spill/game/replay_progress.dart';
import 'package:dont_spill/game/scoring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dont_spill_save_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Atomic Versioned SaveService (v1)', () {
    test('writes save.tmp -> save.json, creates save.bak on next save, and verifies checksum', () async {
      final service = SaveService(customDirectoryPath: tempDir.path);
      final progress = PlayerProgress(initialTips: 333);
      final settings = PlayerSettings(sfxMuted: true);
      final replay = ReplayProgress(store: InMemorySaveStore());
      final stats = LocalStats()..logLevelAttemptStart(levelId: 'w1_l01');

      progress.recordRunResult(
        ScoringCalculator.compute(
          level: await LevelCatalog.loadLevel('w1_l01'),
          remainingFraction: 0.96,
          spilledFraction: 0.01,
          averageSloshEnergy: 0.1,
          elapsedSeconds: 18.0,
          sneakySipCount: 0,
        ),
      );

      // 1st save creates save.json (no save.tmp leftover).
      await service.saveAllNow(
        progress: progress,
        settings: settings,
        replay: replay,
        localStats: stats,
      );

      final primary = File('${tempDir.path}${Platform.pathSeparator}save.json');
      final tmp = File('${tempDir.path}${Platform.pathSeparator}save.tmp');
      final backup = File('${tempDir.path}${Platform.pathSeparator}save.bak');
      expect(await primary.exists(), isTrue);
      expect(await tmp.exists(), isFalse);
      expect(await backup.exists(), isFalse);

      // 2nd save rotates previous good save.json -> save.bak before writing new save.json.
      progress.grantBonusTips(50);
      await service.saveAllNow(
        progress: progress,
        settings: settings,
        replay: replay,
        localStats: stats,
      );
      expect(await backup.exists(), isTrue);

      final backupEnv = jsonDecode(await backup.readAsString()) as Map<String, dynamic>;
      final primaryEnv = jsonDecode(await primary.readAsString()) as Map<String, dynamic>;
      final prevTips =
          ((backupEnv['payload'] as Map)['progress'] as Map)['tipsBalance'] as int;
      final currTips =
          ((primaryEnv['payload'] as Map)['progress'] as Map)['tipsBalance'] as int;
      expect(currTips, equals(prevTips + 50));

      // Fresh models reload exact hydrated state cleanly.
      final freshProg = PlayerProgress(initialTips: 0);
      final freshSet = PlayerSettings();
      final freshReplay = ReplayProgress(store: InMemorySaveStore());
      final freshStats = LocalStats();

      final loader = SaveService(customDirectoryPath: tempDir.path);
      final loadRes = await loader.loadInto(
        progress: freshProg,
        settings: freshSet,
        replay: freshReplay,
        localStats: freshStats,
      );
      expect(loadRes.status, equals(SaveLoadStatus.loadedPrimary));
      expect(freshProg.tipsBalance, equals(currTips));
      expect(freshSet.sfxMuted, isTrue);
      expect(freshStats.statsFor('w1_l01').attempts, equals(1));
      await service.dispose();
      await loader.dispose();
    });

    test('handles truncated file, garbage JSON, missing keys, future schema & save.tmp interruption', () async {
      final writer = SaveService(customDirectoryPath: tempDir.path);
      final p = PlayerProgress(initialTips: 210);
      final s = PlayerSettings();
      final r = ReplayProgress(store: InMemorySaveStore());
      final st = LocalStats();

      await writer.saveAllNow(progress: p, settings: s, replay: r, localStats: st);
      p.grantBonusTips(90); // 300 total -> rotates 210 into save.bak
      await writer.saveAllNow(progress: p, settings: s, replay: r, localStats: st);

      final primary = File('${tempDir.path}${Platform.pathSeparator}save.json');
      final backup = File('${tempDir.path}${Platform.pathSeparator}save.bak');
      final tmp = File('${tempDir.path}${Platform.pathSeparator}save.tmp');
      final originalJson = await primary.readAsString();

      // 1. Truncated save.json -> falls back to save.bak with restore toast!
      await primary.writeAsString(originalJson.substring(0, 25));
      var loader = SaveService(customDirectoryPath: tempDir.path);
      var p2 = PlayerProgress();
      var res = await loader.loadInto(
        progress: p2,
        settings: PlayerSettings(),
        replay: ReplayProgress(store: InMemorySaveStore()),
        localStats: LocalStats(),
      );
      expect(res.status, equals(SaveLoadStatus.restoredFromBackup));
      expect(res.shouldShowRestoreBackupToast, isTrue);
      expect(loader.consumeRestoreBackupToast(), isTrue);
      expect(p2.tipsBalance, equals(210));
      await loader.dispose();

      // 2. Garbage non-JSON string -> falls back to save.bak safely.
      await primary.writeAsString('<<<NOT_JSON_GARBAGE>>>@@@');
      loader = SaveService(customDirectoryPath: tempDir.path);
      res = await loader.loadInto(
        progress: PlayerProgress(),
        settings: PlayerSettings(),
        replay: ReplayProgress(store: InMemorySaveStore()),
        localStats: LocalStats(),
      );
      expect(res.status, equals(SaveLoadStatus.restoredFromBackup));
      await loader.dispose();

      // 3. Missing required keys in primary AND garbage backup -> recoveredFreshAfterCorruption.
      final env = jsonDecode(originalJson) as Map<String, dynamic>;
      (env['payload'] as Map<String, dynamic>).remove('progress');
      env['checksum'] = SaveService.computeChecksum(
        schemaVersion: 1,
        payload: env['payload'] as Map<String, dynamic>,
      );
      await primary.writeAsString(jsonEncode(env));
      await backup.writeAsString('{broken');
      loader = SaveService(customDirectoryPath: tempDir.path);
      final pFresh = PlayerProgress();
      res = await loader.loadInto(
        progress: pFresh,
        settings: PlayerSettings(),
        replay: ReplayProgress(store: InMemorySaveStore()),
        localStats: LocalStats(),
      );
      expect(res.status, equals(SaveLoadStatus.recoveredFreshAfterCorruption));
      expect(pFresh.tipsBalance, equals(120));
      await loader.dispose();

      // 4. Future schema version (v99) -> preserves file & never crashes or corrupts.
      await backup.delete();
      final futurePayload = <String, dynamic>{
        'progress': p.toJson(),
        'settings': s.toJson(),
        'replay': r.snapshot.toJson(),
        'localStats': st.toJson(),
      };
      await primary.writeAsString(
        writer.encodeEnvelope(payload: futurePayload, schemaVersion: 99),
      );
      loader = SaveService(customDirectoryPath: tempDir.path);
      res = await loader.loadInto(
        progress: PlayerProgress(),
        settings: PlayerSettings(),
        replay: ReplayProgress(store: InMemorySaveStore()),
        localStats: LocalStats(),
      );
      expect(res.status, equals(SaveLoadStatus.futureSchemaVersionFallback));
      await loader.dispose();

      // 5. Interrupted write leaving ONLY save.tmp (no save.json, no save.bak) -> freshProfile & cleans .tmp.
      await primary.delete();
      await tmp.writeAsString(originalJson);
      loader = SaveService(customDirectoryPath: tempDir.path);
      final pAfterTmp = PlayerProgress();
      res = await loader.loadInto(
        progress: pAfterTmp,
        settings: PlayerSettings(),
        replay: ReplayProgress(store: InMemorySaveStore()),
        localStats: LocalStats(),
      );
      expect(res.status, equals(SaveLoadStatus.freshProfile));
      expect(pAfterTmp.tipsBalance, equals(120));
      expect(await tmp.exists(), isFalse);
      await loader.dispose();
      await writer.dispose();
    });

    test('executes schema migration chain migrate(vN -> vN+1) cleanly', () async {
      // Legacy v0 payload on disk -> migrated through v0 -> v1 seamlessly on loadInto!
      final service = SaveService(customDirectoryPath: tempDir.path);
      final v0Payload = <String, dynamic>{
        'tips': 480,
        'bestStars': <String, dynamic>{'w1_l01': 3},
        'unlockedDrinks': <String>['water', 'chai', 'soda'],
      };
      final v0Envelope = service.encodeEnvelope(
        payload: v0Payload,
        schemaVersion: 0,
      );
      final primary = File('${tempDir.path}${Platform.pathSeparator}save.json');
      await primary.writeAsString(v0Envelope);

      final prog = PlayerProgress();
      final res = await service.loadInto(
        progress: prog,
        settings: PlayerSettings(),
        replay: ReplayProgress(store: InMemorySaveStore()),
        localStats: LocalStats(),
      );
      expect(res.status, equals(SaveLoadStatus.loadedPrimary));
      expect(res.didMigrate, isTrue);
      expect(res.loadedSchemaVersion, equals(0));
      expect(prog.tipsBalance, equals(480));
      expect(prog.bestStarsForLevel('w1_l01'), equals(3));
      expect(prog.isUnlocked(ShopCategory.drink, 'soda'), isTrue);

      // Verify custom multi-step migrate(v0 -> v1 -> v2) chain directly.
      final v2 = SaveService.migrate(
        payload: v0Payload,
        fromVersion: 0,
        targetVersion: 2,
        steps: <int, SaveMigrationStep>{
          0: SaveService.migrateV0ToV1,
          1: (v1) => <String, dynamic>{...v1, 'migratedToV2': true},
        },
      );
      expect(v2['migratedToV2'], isTrue);
      expect((v2['progress'] as Map)['tipsBalance'], equals(480));
      await service.dispose();
    });

    test('debounces autosave on settings changes cleanly', () async {
      final service = SaveService(
        customDirectoryPath: tempDir.path,
        settingsDebounceDuration: const Duration(milliseconds: 60),
      );
      final p = PlayerProgress();
      final s = PlayerSettings();
      final r = ReplayProgress(store: InMemorySaveStore());
      final st = LocalStats();

      service.attachModels(progress: p, settings: s, replay: r, localStats: st);
      s.setMusicMuted(true);
      s.setSfxVolume(0.42);
      s.setSensitivity(1.4);

      await Future<void>.delayed(const Duration(milliseconds: 140));
      await service.flush();

      final loader = SaveService(customDirectoryPath: tempDir.path);
      final restoredSettings = PlayerSettings();
      await loader.loadInto(
        progress: PlayerProgress(),
        settings: restoredSettings,
        replay: ReplayProgress(store: InMemorySaveStore()),
        localStats: LocalStats(),
      );
      expect(restoredSettings.musicMuted, isTrue);
      expect(restoredSettings.sfxVolume, closeTo(0.42, 1e-4));
      expect(restoredSettings.assist.sensitivity, closeTo(1.4, 1e-4));

      await service.dispose();
      await loader.dispose();
    });
  });
}
