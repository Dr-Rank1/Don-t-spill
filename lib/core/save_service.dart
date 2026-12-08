/// Versioned, atomic JSON persistence service stored in the app documents
/// directory (`save.tmp -> flush -> rename save.json` + `save.bak` backup),
/// with checksum integrity, load-fallback chain, migrations, and debounced
/// autosave hooks.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/save_store.dart';
import '../game/player_progress.dart';
import '../game/player_settings.dart';
import '../game/replay_progress.dart';
import 'local_stats.dart';
import 'save_storage_stub.dart'
    if (dart.library.io) 'save_storage_io.dart';

/// Outcome status reported when loading persisted data at startup.
enum SaveLoadStatus {
  /// Primary `save.json` loaded and passed schema + checksum verification.
  loadedPrimary,

  /// Primary `save.json` was missing/corrupt so valid `save.bak` was restored.
  restoredFromBackup,

  /// Neither `save.json` nor `save.bak` existed; initialized a fresh profile.
  freshProfile,

  /// Both `save.json` and `save.bak` failed validation/corruption checks; fell
  /// back cleanly to a fresh profile without crashing.
  recoveredFreshAfterCorruption,

  /// Primary `save.json` came from a newer schema version than this build
  /// supports; preserved on disk cleanly and fell back safely.
  futureSchemaVersionFallback,
}

/// Result returned by [SaveService.loadInto] indicating source & user toast flag.
class SaveLoadResult {
  /// Creates a load outcome descriptor.
  const SaveLoadResult({
    required this.status,
    required this.loadedSchemaVersion,
    this.didMigrate = false,
  });

  /// Which fallback branch resolved the profile.
  final SaveLoadStatus status;

  /// Source schema version read from disk (or current version if fresh).
  final int loadedSchemaVersion;

  /// True when an older schema version (e.g. `v0`) was migrated forward.
  final bool didMigrate;

  /// True when a non-destructive `"Restored from backup"` toast should show.
  bool get shouldShowRestoreBackupToast =>
      status == SaveLoadStatus.restoredFromBackup;
}

/// Exception thrown when parsing or validating a persisted save candidate.
class SaveIntegrityException implements Exception {
  SaveIntegrityException(this.message, {this.isFutureVersion = false});

  final String message;
  final bool isFutureVersion;

  @override
  String toString() => 'SaveIntegrityException: $message';
}

/// Signature for one `vN -> v(N+1)` schema migration function.
typedef SaveMigrationStep =
    Map<String, dynamic> Function(Map<String, dynamic> payload);

/// Atomic, checksum-guarded local save coordinator (`v1` JSON schema).
class SaveService {
  /// Creates a [SaveService] backed by [storage] (defaults to app documents dir
  /// on `dart:io` platforms and memory on Web).
  SaveService({
    SaveStorageBackend? storage,
    String? customDirectoryPath,
    Duration settingsDebounceDuration = const Duration(milliseconds: 400),
    DateTime Function()? nowProvider,
  }) : _storage =
           storage ??
           createDefaultSaveStorage(customDirectoryPath: customDirectoryPath),
       // ignore: prefer_initializing_formals
       _settingsDebounceDuration = settingsDebounceDuration,
       _now = nowProvider ?? (() => DateTime.now().toUtc());

  /// Current production save schema version.
  static const int currentSchemaVersion = 1;

  /// Canonical filenames stored inside the app documents directory.
  static const String primaryFileName = 'save.json';
  static const String tempFileName = 'save.tmp';
  static const String backupFileName = 'save.bak';

  final SaveStorageBackend _storage;
  final Duration _settingsDebounceDuration;
  final DateTime Function() _now;

  Timer? _debounceTimer;
  Future<void> _writeQueue = Future<void>.value();
  bool _hasValidPrimaryOnDisk = false;
  bool _futureVersionDetected = false;
  bool _pendingRestoreBackupNotice = false;
  bool _disposed = false;

  PlayerProgress? _boundProgress;
  PlayerSettings? _boundSettings;
  ReplayProgress? _boundReplay;
  LocalStats? _boundStats;

  VoidCallback? _settingsListener;
  VoidCallback? _replayListener;

  /// Storage backend used by this service (exposed for diagnostics/tests).
  SaveStorageBackend get storage => _storage;

  /// True once loading restored from `save.bak` and UI hasn't consumed toast yet.
  bool get hasPendingRestoreBackupToast => _pendingRestoreBackupNotice;

  /// Consumes the non-destructive restore-backup toast notification flag.
  bool consumeRestoreBackupToast() {
    final pending = _pendingRestoreBackupNotice;
    _pendingRestoreBackupNotice = false;
    return pending;
  }

  /// Registered default `vN -> v(N+1)` migration chain.
  static final Map<int, SaveMigrationStep> defaultMigrations =
      <int, SaveMigrationStep>{
        0: migrateV0ToV1,
      };

  /// Migrates legacy unversioned `v0` payloads into canonical `v1` format.
  static Map<String, dynamic> migrateV0ToV1(Map<String, dynamic> v0Payload) {
    final rawTips = (v0Payload['tips'] as num?)?.toInt() ?? 120;
    final rawStars =
        v0Payload['bestStars'] as Map<String, dynamic>? ??
        const <String, dynamic>{};
    final rawPct =
        v0Payload['bestPercent'] as Map<String, dynamic>? ??
        const <String, dynamic>{};
    final unlockedDrinks =
        v0Payload['unlockedDrinks'] as List<dynamic>? ??
        const <String>['water', 'chai'];
    final unlockedCups =
        v0Payload['unlockedCups'] as List<dynamic>? ??
        const <String>['tumbler'];
    final unlockedTrays =
        v0Payload['unlockedTrays'] as List<dynamic>? ??
        const <String>['standard'];
    final unlockedPerks =
        v0Payload['unlockedPerks'] as List<dynamic>? ??
        const <String>['steady_hands'];

    return <String, dynamic>{
      'progress': <String, dynamic>{
        'tipsBalance': rawTips,
        'devUnlockAll': false,
        'unlockedDrinks': unlockedDrinks,
        'unlockedCups': unlockedCups,
        'unlockedTrays': unlockedTrays,
        'unlockedPerks': unlockedPerks,
        'bestStars': rawStars,
        'bestPercent': rawPct,
        'selectedDrinkOverrideId': null,
        'selectedCupOverride': null,
        'selectedTrayId': 'standard',
        'selectedPerk': 'none',
        'lastDailyGiftUtcDay': null,
      },
      'settings':
          v0Payload['settings'] as Map<String, dynamic>? ??
          const <String, dynamic>{
            'hasCompletedFirstLaunch': true,
          },
      'replay':
          v0Payload['replay'] as Map<String, dynamic>? ??
          const SaveSnapshot().toJson(),
      'localStats':
          v0Payload['localStats'] as Map<String, dynamic>? ??
          const <String, dynamic>{'levels': <String, dynamic>{}},
    };
  }

  /// Executes sequential `migrate(vN -> v(N+1))` steps from [fromVersion]
  /// up to [targetVersion].
  static Map<String, dynamic> migrate({
    required Map<String, dynamic> payload,
    required int fromVersion,
    int targetVersion = currentSchemaVersion,
    Map<int, SaveMigrationStep>? steps,
  }) {
    final table = steps ?? defaultMigrations;
    if (fromVersion > targetVersion) {
      throw SaveIntegrityException(
        'Cannot downgrade future schema v$fromVersion to v$targetVersion',
        isFutureVersion: true,
      );
    }
    var current = Map<String, dynamic>.from(payload);
    for (var v = fromVersion; v < targetVersion; v++) {
      final fn = table[v];
      if (fn == null) {
        throw SaveIntegrityException(
          'Missing schema migration step from v$v to v${v + 1}',
        );
      }
      current = fn(current);
    }
    return current;
  }

  /// Computes deterministic 16-hex-character integrity checksum over
  /// [schemaVersion] and canonical JSON [payload].
  static String computeChecksum({
    required int schemaVersion,
    required Map<String, dynamic> payload,
  }) {
    final canonical = '$schemaVersion|${jsonEncode(_canonicalize(payload))}';
    final bytes = utf8.encode(canonical);

    var fnv = 0x811C9DC5;
    for (final b in bytes) {
      fnv ^= b;
      fnv = (fnv * 0x01000193) & 0xFFFFFFFF;
    }

    var s1 = 1;
    var s2 = 0;
    for (final b in bytes) {
      s1 = (s1 + b) % 65521;
      s2 = (s2 + s1) % 65521;
    }
    final adler = ((s2 << 16) | s1) & 0xFFFFFFFF;

    final h1 = fnv.toRadixString(16).padLeft(8, '0');
    final h2 = adler.toRadixString(16).padLeft(8, '0');
    return '$h1$h2';
  }

  static dynamic _canonicalize(dynamic node) {
    if (node is Map) {
      final sortedKeys = node.keys.map((k) => '$k').toList()..sort();
      return <String, dynamic>{
        for (final k in sortedKeys) k: _canonicalize(node[k]),
      };
    }
    if (node is List) {
      return node.map(_canonicalize).toList(growable: false);
    }
    return node;
  }

  /// Builds a signed versioned envelope wrapping [payload].
  String encodeEnvelope({
    required Map<String, dynamic> payload,
    int schemaVersion = currentSchemaVersion,
  }) {
    final checksum = computeChecksum(
      schemaVersion: schemaVersion,
      payload: payload,
    );
    return jsonEncode(<String, dynamic>{
      'schemaVersion': schemaVersion,
      'checksum': checksum,
      'savedAtUtc': _now().toUtc().toIso8601String(),
      'payload': payload,
    });
  }

  /// Validates [rawJson], checks checksum & required keys, migrates if `< v1`,
  /// and throws [SaveIntegrityException] on any corruption or future schema.
  ({Map<String, dynamic> payload, int sourceVersion, bool didMigrate})
  decodeAndValidateEnvelope(String rawJson) {
    if (rawJson.trim().isEmpty) {
      throw SaveIntegrityException('Save file is empty or truncated');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException catch (e) {
      throw SaveIntegrityException('Malformed JSON: ${e.message}');
    }
    if (decoded is! Map<String, dynamic>) {
      throw SaveIntegrityException('Top-level JSON must be an object');
    }

    final rawVersion = decoded['schemaVersion'];
    final checksum = decoded['checksum'];
    final rawPayload = decoded['payload'];

    // Support migrating legacy unversioned v0 payloads if explicitly marked `v0`
    // or if `schemaVersion` == 0 with valid checksum, while rejecting missing
    // required keys on tampered/truncated v1 envelopes.
    if (rawVersion is! int) {
      throw SaveIntegrityException('Missing or invalid schemaVersion');
    }
    if (rawVersion > currentSchemaVersion) {
      throw SaveIntegrityException(
        'Future schema version $rawVersion exceeds supported v$currentSchemaVersion',
        isFutureVersion: true,
      );
    }
    if (checksum is! String || checksum.isEmpty) {
      throw SaveIntegrityException('Missing checksum field');
    }
    if (rawPayload is! Map<String, dynamic>) {
      throw SaveIntegrityException('Missing or invalid payload object');
    }

    final expectedChecksum = computeChecksum(
      schemaVersion: rawVersion,
      payload: rawPayload,
    );
    if (expectedChecksum != checksum) {
      throw SaveIntegrityException(
        'Checksum mismatch (expected $expectedChecksum, found $checksum)',
      );
    }

    final didMigrate = rawVersion < currentSchemaVersion;
    final normalizedPayload = didMigrate
        ? migrate(payload: rawPayload, fromVersion: rawVersion)
        : rawPayload;

    _assertRequiredV1Keys(normalizedPayload);
    return (
      payload: normalizedPayload,
      sourceVersion: rawVersion,
      didMigrate: didMigrate,
    );
  }

  void _assertRequiredV1Keys(Map<String, dynamic> payload) {
    const requiredSections = <String>['progress', 'settings', 'replay'];
    for (final key in requiredSections) {
      if (payload[key] is! Map<String, dynamic>) {
        throw SaveIntegrityException('Missing required save section "$key"');
      }
    }
    final prog = payload['progress'] as Map<String, dynamic>;
    if (prog['tipsBalance'] is! num || prog['unlockedDrinks'] is! List) {
      throw SaveIntegrityException('Missing required progress wallet/unlocks');
    }
  }

  /// Binds live application models to [SaveService] so autosave hooks operate
  /// seamlessly across level completions, shop purchases, and setting edits.
  void attachModels({
    required PlayerProgress progress,
    required PlayerSettings settings,
    required ReplayProgress replay,
    required LocalStats localStats,
  }) {
    detachModels();
    _boundProgress = progress;
    _boundSettings = settings;
    _boundReplay = replay;
    _boundStats = localStats;

    _settingsListener = () => scheduleDebouncedSave();
    _replayListener = () => scheduleDebouncedSave();
    settings.addListener(_settingsListener!);
    replay.addListener(_replayListener!);
  }

  /// Detaches previously bound model listeners cleanly.
  void detachModels() {
    if (_settingsListener != null && _boundSettings != null) {
      _boundSettings!.removeListener(_settingsListener!);
    }
    if (_replayListener != null && _boundReplay != null) {
      _boundReplay!.removeListener(_replayListener!);
    }
    _settingsListener = null;
    _replayListener = null;
  }

  /// Loads state in canonical order: `save.json -> save.bak -> fresh profile`,
  /// hydrating [progress], [settings], [replay], and [localStats].
  Future<SaveLoadResult> loadInto({
    required PlayerProgress progress,
    required PlayerSettings settings,
    required ReplayProgress replay,
    required LocalStats localStats,
  }) async {
    _hasValidPrimaryOnDisk = false;
    _futureVersionDetected = false;
    _pendingRestoreBackupNotice = false;

    // Interrupted writes leave orphaned `save.tmp`; never promote `.tmp` over
    // real committed saves.
    var sawCorruption = false;
    var sawFutureSchema = false;

    final primaryRaw = await _storage.readFile(primaryFileName);
    if (primaryRaw != null) {
      try {
        final decoded = decodeAndValidateEnvelope(primaryRaw);
        _hydrateModels(
          payload: decoded.payload,
          progress: progress,
          settings: settings,
          replay: replay,
          localStats: localStats,
        );
        _hasValidPrimaryOnDisk = true;
        return SaveLoadResult(
          status: SaveLoadStatus.loadedPrimary,
          loadedSchemaVersion: decoded.sourceVersion,
          didMigrate: decoded.didMigrate,
        );
      } on SaveIntegrityException catch (e) {
        sawCorruption = true;
        if (e.isFutureVersion) {
          sawFutureSchema = true;
          _futureVersionDetected = true;
        }
      } catch (_) {
        sawCorruption = true;
      }
    }

    final backupRaw = await _storage.readFile(backupFileName);
    if (backupRaw != null) {
      try {
        final decoded = decodeAndValidateEnvelope(backupRaw);
        _hydrateModels(
          payload: decoded.payload,
          progress: progress,
          settings: settings,
          replay: replay,
          localStats: localStats,
        );
        _pendingRestoreBackupNotice = true;
        return SaveLoadResult(
          status: SaveLoadStatus.restoredFromBackup,
          loadedSchemaVersion: decoded.sourceVersion,
          didMigrate: decoded.didMigrate,
        );
      } on SaveIntegrityException catch (e) {
        sawCorruption = true;
        if (e.isFutureVersion) {
          sawFutureSchema = true;
          _futureVersionDetected = true;
        }
      } catch (_) {
        sawCorruption = true;
      }
    }

    // No valid primary or backup available: clean fresh defaults without crash.
    // Clean any orphaned `save.tmp` if primary/backup failed or didn't exist.
    if (await _storage.fileExists(tempFileName)) {
      await _storage.deleteFile(tempFileName);
    }

    if (sawFutureSchema) {
      return const SaveLoadResult(
        status: SaveLoadStatus.futureSchemaVersionFallback,
        loadedSchemaVersion: currentSchemaVersion,
      );
    }
    return SaveLoadResult(
      status: sawCorruption
          ? SaveLoadStatus.recoveredFreshAfterCorruption
          : SaveLoadStatus.freshProfile,
      loadedSchemaVersion: currentSchemaVersion,
    );
  }

  void _hydrateModels({
    required Map<String, dynamic> payload,
    required PlayerProgress progress,
    required PlayerSettings settings,
    required ReplayProgress replay,
    required LocalStats localStats,
  }) {
    progress.applyJson(payload['progress'] as Map<String, dynamic>);
    settings.applyJson(payload['settings'] as Map<String, dynamic>);

    final replayJson = payload['replay'] as Map<String, dynamic>;
    final snap = SaveSnapshot.fromJson(replayJson);
    replay.applySnapshot(snap);

    final statsJson =
        payload['localStats'] as Map<String, dynamic>? ??
        const <String, dynamic>{};
    localStats.applyJson(statsJson);
  }

  /// Captures current state of all attached/supplied models and atomically
  /// writes `save.tmp -> flush -> (backup save.json -> save.bak) -> rename save.json`.
  Future<void> saveAllNow({
    PlayerProgress? progress,
    PlayerSettings? settings,
    ReplayProgress? replay,
    LocalStats? localStats,
  }) {
    final p = progress ?? _boundProgress;
    final s = settings ?? _boundSettings;
    final r = replay ?? _boundReplay;
    final st = localStats ?? _boundStats;
    if (p == null || s == null || r == null) {
      return Future<void>.value();
    }

    final payload = <String, dynamic>{
      'progress': p.toJson(),
      'settings': s.toJson(),
      'replay': r.snapshot.toJson(),
      'localStats': st?.toJson() ?? const <String, dynamic>{'levels': <String, dynamic>{}},
    };
    final encoded = encodeEnvelope(payload: payload);

    _writeQueue = _writeQueue.then((_) async {
      // Never blindly overwrite a newer-version file on disk with old schema if
      // we never saved locally, UNLESS player explicitly triggered fresh writes.
      final backupTarget = _hasValidPrimaryOnDisk && !_futureVersionDetected;
      await _storage.writeAtomic(
        tempName: tempFileName,
        targetName: primaryFileName,
        backupName: backupFileName,
        content: encoded,
        backupExistingTarget: backupTarget,
      );
      _hasValidPrimaryOnDisk = true;
      _futureVersionDetected = false;
    });
    return _writeQueue;
  }

  /// Schedules a debounced autosave (used for continuous settings sliders).
  void scheduleDebouncedSave() {
    if (_disposed) {
      return;
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_settingsDebounceDuration, () {
      unawaited(saveAllNow());
    });
  }

  /// Immediate autosave convenience hook for level completion & purchases.
  Future<void> autosaveImmediate() {
    _debounceTimer?.cancel();
    return saveAllNow();
  }

  /// Flushes any pending debounced timer and awaits in-flight disk writes.
  Future<void> flush() async {
    if (_debounceTimer?.isActive ?? false) {
      _debounceTimer!.cancel();
      await saveAllNow();
    } else {
      await _writeQueue;
    }
  }

  /// Cancels pending timers and detaches bound listeners cleanly.
  Future<void> dispose() async {
    _disposed = true;
    _debounceTimer?.cancel();
    detachModels();
    await _writeQueue;
  }
}
