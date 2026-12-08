/// Platform storage interface for atomic save operations, with a pure
/// in-memory fallback for non-IO platforms such as Web.
library;

/// Platform-neutral storage contract consumed by [SaveService].
abstract class SaveStorageBackend {
  /// Reads full UTF-8 contents of [filename], returning `null` if absent.
  Future<String?> readFile(String filename);

  /// Returns whether [filename] currently exists.
  Future<bool> fileExists(String filename);

  /// Deletes [filename] silently if it exists.
  Future<void> deleteFile(String filename);

  /// Atomically writes [content] into [tempName], flushes to disk, optionally
  /// copies valid [targetName] into [backupName] when [backupExistingTarget]
  /// is `true`, and renames [tempName] -> [targetName].
  Future<void> writeAtomic({
    required String tempName,
    required String targetName,
    required String backupName,
    required String content,
    required bool backupExistingTarget,
  });
}

/// Default in-memory fallback backend used on Web (`!dart.library.io`).
SaveStorageBackend createDefaultSaveStorage({String? customDirectoryPath}) =>
    MemorySaveStorageBackend();

/// Pure-Dart in-memory [SaveStorageBackend] useful for Web & deterministic tests.
class MemorySaveStorageBackend implements SaveStorageBackend {
  final Map<String, String> _files = <String, String>{};

  /// Exposes internal virtual file contents for white-box corruption tests.
  Map<String, String> get files => _files;

  @override
  Future<String?> readFile(String filename) async => _files[filename];

  @override
  Future<bool> fileExists(String filename) async => _files.containsKey(filename);

  @override
  Future<void> deleteFile(String filename) async {
    _files.remove(filename);
  }

  @override
  Future<void> writeAtomic({
    required String tempName,
    required String targetName,
    required String backupName,
    required String content,
    required bool backupExistingTarget,
  }) async {
    _files[tempName] = content;
    if (backupExistingTarget && _files.containsKey(targetName)) {
      _files[backupName] = _files[targetName]!;
    }
    _files[targetName] = _files.remove(tempName)!;
  }
}
