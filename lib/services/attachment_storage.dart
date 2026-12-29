import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, listEquals, visibleForTesting;
import 'package:path/path.dart' as p;

import 'storage_service.dart';
import '../models/chat_message.dart' show Attachment;

import 'package:uuid/uuid.dart';

import '../utils/directory_store.dart';
import '../utils/image_send_compressor.dart' show CompressedImage;
import 'app_log_service.dart';

class AttachmentDeleteRollbackException implements Exception {
  const AttachmentDeleteRollbackException(
    this.deleteError,
    this.rollbackErrors,
  );

  final Object deleteError;
  final List<Object> rollbackErrors;

  @override
  String toString() =>
      'Attachment deletion failed and ${rollbackErrors.length} file restore(s) failed: '
      '$deleteError';
}

class AttachmentTooLargeException implements Exception {
  const AttachmentTooLargeException(this.maxBytes);

  final int maxBytes;
}

class AttachmentStorage {
  // Select once at startup, after all persisted references have been converted.
  static bool directoryMode = false;

  static Future<DirectoryStore> get directory async => kIsWeb
      ? DirectoryStore.web(_storageDirName)
      : DirectoryStore.native(
          _storageDirName,
          documentsPath: await AppStorage.directory,
        );

  // Only exact rooted paths are references. Never resolve an arbitrary
  // absolute path, old edit alias or malformed key by its basename.
  static String? relativePath(String path) {
    if (!path.startsWith('$_storageDirName/')) return null;
    final relative = path.substring(_storageDirName.length + 1);
    return DirectoryStore.isValidPath(relative) ? relative : null;
  }

  static Future<int?> directoryFileSize(String path) async {
    final relative = relativePath(path);
    if (relative == null) return null;
    try {
      return await (await directory).fileSize(relative);
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  /// Keep the original display name separate from an editor's output format.
  static String imageOutputName(String name, String? mimeType) =>
      switch (mimeType) {
        'image/png' => p.posix.setExtension(name, '.png'),
        'image/jpeg' => p.posix.setExtension(name, '.jpg'),
        _ => name,
      };

  static Future<String> _saveNamed(String fileName, Uint8List bytes) async {
    // A missing file can still have an owner. Never allocate its old name
    // to another chat, even if the directory currently looks empty.
    final original = p.posix.basename(fileName.replaceAll('\\', '/'));
    final ext = p.posix.extension(original);
    final id = ' (${_uuid.v4()})';
    final suffix =
        DirectoryStore.isValidPath('attachment$id$ext') ? '$id$ext' : id;
    final stem = p.posix.basenameWithoutExtension(original);
    final prefix = StringBuffer();
    var remaining = 255 - utf8.encode(suffix).length;
    for (final rune in stem.runes) {
      final char = String.fromCharCode(rune);
      remaining -= utf8.encode(char).length;
      if (remaining < 0) break;
      prefix.write(char);
    }
    var name = '$prefix$suffix';
    if (prefix.isEmpty || !DirectoryStore.isValidPath(name)) {
      name = 'attachment$suffix';
    }
    return '$_storageDirName/${await (await directory).write(name, bytes)}';
  }

  static const _storageDirName = 'attachments';
  static const _uuid = Uuid();
  static DateTime Function() _now = DateTime.now;

  @visibleForTesting
  static Future<String> Function(String, Uint8List)? saveFileOverrideForTesting;

  @visibleForTesting
  static Future<String> Function(String, Uint8List)?
      saveEditedFileOverrideForTesting;

  @visibleForTesting
  static Future<bool> Function(String)? deleteFileOverrideForTesting;

  @visibleForTesting
  static Future<bool> Function({
    required String? conversationId,
    required String hash,
  })? deleteCompressedImageOverrideForTesting;

  @visibleForTesting
  static Future<String?> Function({
    required String conversationId,
    required String hash,
    required Uint8List bytes,
    required String mimeType,
  })? saveCompressedImageOverrideForTesting;

  @visibleForTesting
  static Future<Uint8List?> Function(String)? readFileOverrideForTesting;

  @visibleForTesting
  static Future<Uint8List?> Function(
    Attachment attachment, {
    required int? maxBytes,
  })? readAttachmentBytesOverrideForTesting;

  @visibleForTesting
  static bool get hasReadOverrideForTesting =>
      readAttachmentBytesOverrideForTesting != null ||
      readFileBoundedOverrideForTesting != null ||
      readFileOverrideForTesting != null;

  static Future<Uint8List?> Function(String, {required int? maxBytes})?
      readFileBoundedOverrideForTesting;

  @visibleForTesting
  static Future<void> Function(String, Uint8List)?
      restoreFileOverrideForTesting;

  @visibleForTesting
  static Set<String> Function(String)? deletionIdentitiesOverrideForTesting;

  @visibleForTesting
  static void resetOverridesForTesting() {
    saveFileOverrideForTesting = null;
    saveEditedFileOverrideForTesting = null;
    deleteFileOverrideForTesting = null;
    deleteCompressedImageOverrideForTesting = null;
    saveCompressedImageOverrideForTesting = null;
    readFileOverrideForTesting = null;
    readAttachmentBytesOverrideForTesting = null;
    readFileBoundedOverrideForTesting = null;
    restoreFileOverrideForTesting = null;
    deletionIdentitiesOverrideForTesting = null;
  }

  @visibleForTesting
  static set nowForTesting(DateTime Function() now) => _now = now;

  @visibleForTesting
  static void resetNowForTesting() => _now = DateTime.now;

  /// Directory attachments retain this checksum solely to verify manual relinks.
  static String computeHash(Uint8List data) {
    final digest = md5.convert(data);
    return digest.toString();
  }

  static Set<String> deletionIdentities(String storagePath) {
    final override = deletionIdentitiesOverrideForTesting;
    if (override != null) return override(storagePath);
    return {storagePath};
  }

  static Uint8List? _checkMaxBytes(Uint8List? bytes, int? maxBytes) {
    if (maxBytes != null && bytes != null && bytes.length > maxBytes) {
      throw AttachmentTooLargeException(maxBytes);
    }
    return bytes;
  }

  static Future<String> get _storagePath async =>
      p.join(await AppStorage.directory, _storageDirName);

  // A new directory cannot establish what was missing before it existed.
  static final _createdRoots = <String>{};
  static bool createdThisSession(String root) => _createdRoots.contains(root);

  static Future<void> ensureRoot(Directory directory) async {
    if (!await directory.exists()) {
      _createdRoots.add(directory.path);
      await directory.create(recursive: true);
    }
  }

  static Future<String> get _storageDir async {
    if (kIsWeb) return '';
    try {
      final dir = await _storagePath;
      await ensureRoot(Directory(dir));
      return dir;
    } catch (e) {
      await AppLogService.error('AttachmentStorage', '获取存储目录失败', e);
      rethrow;
    }
  }

  static Future<String> saveFile(String fileName, Uint8List bytes) async {
    final override = saveFileOverrideForTesting;
    if (override != null) return override(fileName, bytes);
    return _saveNamed(fileName, bytes);
  }

  static Future<String> saveEditedFile(String fileName, Uint8List bytes) async {
    final override = saveEditedFileOverrideForTesting;
    if (override != null) return override(fileName, bytes);
    return _saveNamed(fileName, bytes);
  }

  static Future<Uint8List?> readFile(
    String storagePath, {
    int? maxBytes,
  }) async {
    final boundedOverride = readFileBoundedOverrideForTesting;
    if (boundedOverride != null) {
      return _checkMaxBytes(
        await boundedOverride(storagePath, maxBytes: maxBytes),
        maxBytes,
      );
    }
    final override = readFileOverrideForTesting;
    if (override != null) {
      return _checkMaxBytes(await override(storagePath), maxBytes);
    }

    final relative = relativePath(storagePath);
    if (relative == null) return null;
    try {
      return await (await directory).read(relative, maxBytes: maxBytes);
    } on DirectoryFileTooLarge catch (e) {
      throw AttachmentTooLargeException(e.limit);
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  /// Returns the native attachment path without materializing its bytes.
  static Future<String?> nativeFilePath(String storagePath) async {
    if (kIsWeb) return null;

    final relative = relativePath(storagePath);
    if (relative == null) return null;
    try {
      return await (await directory).nativePath(relative);
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  static Future<int?> nativeFileSize(String storagePath) async {
    final path = await nativeFilePath(storagePath);
    return path == null ? null : File(path).length();
  }

  static Future<bool> deleteFile(String storagePath) async {
    final override = deleteFileOverrideForTesting;
    if (override != null) return override(storagePath);

    final relative = relativePath(storagePath);
    if (relative == null) return false;
    try {
      await (await directory).delete(relative, fileOnly: true);
      return true;
    } on DirectoryEntryUnavailable {
      return false;
    }
  }

  /// Deletes a set of attachment files as one logical operation. If a delete
  /// throws, bytes from files already deleted are restored at their original
  /// storage paths before the error is rethrown.
  static Future<void> deleteFilesWithRollback(
    Iterable<String> storagePaths, {
    bool Function(String storagePath)? shouldDelete,
    void Function(String storagePath)? onCleanupFailure,
  }) async {
    final paths = storagePaths.toList();
    final originals = <String, Map<String, Uint8List>>{};
    for (final path in paths) {
      final pathOriginals = <String, Uint8List>{};
      for (final identity in deletionIdentities(path)) {
        final bytes = await readFile(identity);
        if (bytes != null) pathOriginals[identity] = bytes;
      }
      originals[path] = pathOriginals;
    }

    final deletedPaths = <String>[];
    try {
      for (final path in paths) {
        if (shouldDelete != null && !shouldDelete(path)) continue;
        // A storage delete can partially remove a file before throwing (for
        // example, temp_edited files have two web keys). Include the current
        // path in rollback before attempting deletion for that case.
        deletedPaths.add(path);
        try {
          await deleteFile(path);
        } catch (_) {
          onCleanupFailure?.call(path);
          rethrow;
        }
        if (shouldDelete != null && !shouldDelete(path)) {
          try {
            await _restoreDeletionIdentities(path, originals[path]!);
          } catch (_) {
            onCleanupFailure?.call(path);
            rethrow;
          }
          deletedPaths.removeLast();
        }
      }
    } catch (deleteError) {
      final rollbackErrors = <Object>[];
      for (final path in deletedPaths.reversed) {
        try {
          await _restoreDeletionIdentities(path, originals[path]!);
        } catch (restoreError) {
          rollbackErrors.add(restoreError);
          onCleanupFailure?.call(path);
          await AppLogService.error(
            'AttachmentStorage',
            '回滚附件删除失败: $path',
            restoreError,
          );
        }
      }
      if (rollbackErrors.isNotEmpty) {
        throw AttachmentDeleteRollbackException(deleteError, rollbackErrors);
      }
      rethrow;
    }
  }

  static Future<void> _restoreDeletionIdentities(
    String storagePath,
    Map<String, Uint8List> originals,
  ) async {
    for (final identity in deletionIdentities(storagePath)) {
      final bytes = originals[identity];
      if (bytes != null) await _restoreFile(identity, bytes);
    }
  }

  static Future<void> _restoreFile(String storagePath, Uint8List bytes) async {
    final override = restoreFileOverrideForTesting;
    if (override != null) {
      await override(storagePath, bytes);
      return;
    }

    final relative = relativePath(storagePath);
    if (relative == null) throw ArgumentError.value(storagePath);
    try {
      await (await directory).write(relative, bytes, exact: true);
    } on DirectoryConflict catch (conflict) {
      // A failed delete may have left the original in place. Never
      // overwrite a newer file which acquired the same name.
      try {
        final current = await readFile(storagePath, maxBytes: bytes.length);
        if (!listEquals(current, bytes)) rethrow;
      } on AttachmentTooLargeException {
        throw conflict;
      }
    }
    return;
  }

  /// Restores a file after a draft cleanup raced with a newly queued reference.
  static Future<void> restoreFile(String storagePath, Uint8List bytes) =>
      _restoreFile(storagePath, bytes);

  static Future<String> getStorageDirPath() async {
    if (kIsWeb) return '';
    return _storageDir;
  }

  // Legacy callers may still request cache cleanup. No derived files are kept.
  static Future<String?> saveCompressedImage({
    required String? conversationId,
    required String hash,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    return null;
  }

  static Future<CompressedImage?> readCompressedImage({
    required String? conversationId,
    required String hash,
  }) async {
    return null;
  }

  static Future<bool> deleteCompressedImage({
    required String? conversationId,
    required String hash,
  }) async {
    return false;
  }

  static Future<void> deleteConversationCompressedImages(
    String conversationId,
  ) async {
    return;
  }
}
