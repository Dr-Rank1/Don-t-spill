/// `dart:io` atomic file storage implementation writing into the application
/// documents directory (`path_provider`) or an injected test directory.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'save_storage_stub.dart';
export 'save_storage_stub.dart' show SaveStorageBackend, MemorySaveStorageBackend;

/// Creates the native file-backed storage handler for `dart:io` platforms.
SaveStorageBackend createDefaultSaveStorage({String? customDirectoryPath}) =>
    FileSaveStorageBackend(directoryPath: customDirectoryPath);

/// Atomic local filesystem backend supporting `save.tmp -> flush -> rename`
/// into `save.json` plus `save.bak` backup rotation.
class FileSaveStorageBackend implements SaveStorageBackend {
  /// Creates a storage backend targeting [directoryPath], or resolving the
  /// OS application documents directory lazily when omitted.
  FileSaveStorageBackend({String? directoryPath})
    : _customDirectoryPath = directoryPath;

  final String? _customDirectoryPath;
  Directory? _cachedDir;

  Future<Directory> _resolveDir() async {
    if (_cachedDir != null) {
      return _cachedDir!;
    }
    final Directory dir;
    if (_customDirectoryPath != null) {
      dir = Directory(_customDirectoryPath);
    } else {
      dir = await getApplicationDocumentsDirectory();
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedDir = dir;
    return dir;
  }

  Future<File> _file(String name) async {
    final dir = await _resolveDir();
    final sep = Platform.pathSeparator;
    return File('${dir.path}$sep$name');
  }

  @override
  Future<String?> readFile(String filename) async {
    final f = await _file(filename);
    if (!await f.exists()) {
      return null;
    }
    return f.readAsString(encoding: utf8);
  }

  @override
  Future<bool> fileExists(String filename) async {
    final f = await _file(filename);
    return f.exists();
  }

  @override
  Future<void> deleteFile(String filename) async {
    final f = await _file(filename);
    if (await f.exists()) {
      await f.delete();
    }
  }

  @override
  Future<void> writeAtomic({
    required String tempName,
    required String targetName,
    required String backupName,
    required String content,
    required bool backupExistingTarget,
  }) async {
    final dir = await _resolveDir();
    final sep = Platform.pathSeparator;
    final tmpFile = File('${dir.path}$sep$tempName');
    final targetFile = File('${dir.path}$sep$targetName');
    final backupFile = File('${dir.path}$sep$backupName');

    // 1. Write full UTF-8 bytes into temporary file and flush OS buffers.
    final bytes = utf8.encode(content);
    final raf = await tmpFile.open(mode: FileMode.write);
    try {
      await raf.writeFrom(bytes);
      await raf.flush();
    } finally {
      await raf.close();
    }

    // 2. Preserve the previous validated `save.json` into `save.bak` cleanly.
    if (backupExistingTarget && await targetFile.exists()) {
      await targetFile.copy(backupFile.path);
    }

    // 3. Atomically replace `save.json` via OS rename (`save.tmp -> save.json`).
    try {
      await tmpFile.rename(targetFile.path);
    } on FileSystemException {
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tmpFile.rename(targetFile.path);
    }
  }
}
