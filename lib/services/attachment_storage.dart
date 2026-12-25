import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, listEquals, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../utils/directory_store.dart';
import '../utils/image_send_compressor.dart' show CompressedImage;
import '../utils/web_file_store.dart';
import 'app_log_service.dart';

class AttachmentDeleteRollbackException implements Exception {
  const AttachmentDeleteRollbackException(
      this.deleteError, this.rollbackErrors);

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
      : DirectoryStore.native(_storageDirName,
          documentsPath: (await getApplicationDocumentsDirectory()).path);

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
  static final Map<({String conversationId, String hash}), Future<void>>
      _compressedCacheOperations = {};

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
    readFileBoundedOverrideForTesting = null;
    restoreFileOverrideForTesting = null;
    deletionIdentitiesOverrideForTesting = null;
  }

  @visibleForTesting
  static set nowForTesting(DateTime Function() now) => _now = now;

  @visibleForTesting
  static void resetNowForTesting() => _now = DateTime.now;

  static String _createStorageName(String hash, String extension) {
    final uniqueId = '${_now().millisecondsSinceEpoch}_${_uuid.v4()}';
    return '${hash}_$uniqueId.$extension';
  }

  static String _extractExtension(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot == -1) return 'bin';
    return fileName.substring(dot + 1).toLowerCase();
  }

  /// Directory attachments retain this checksum solely to verify manual relinks.
  static String computeHash(Uint8List data) {
    final digest = md5.convert(data);
    return digest.toString();
  }

  static String _webKey(String storagePath) => storagePath;

  /// Returns the storage identities removed when [storagePath] is deleted.
  /// Native storage resolves paths by basename; web edited files are aliased
  /// with their original `attachments/` key.
  static Set<String> deletionIdentities(String storagePath) {
    final override = deletionIdentitiesOverrideForTesting;
    if (override != null) return override(storagePath);
    if (directoryMode) return {storagePath};
    final name = p.basename(storagePath);
    if (!kIsWeb) return {name};
    final identities = <String>{storagePath};
    if (storagePath.startsWith('temp_edited/')) {
      identities.add('attachments/$name');
    }
    return identities;
  }

  static Uint8List? _checkMaxBytes(Uint8List? bytes, int? maxBytes) {
    if (maxBytes != null && bytes != null && bytes.length > maxBytes) {
      throw AttachmentTooLargeException(maxBytes);
    }
    return bytes;
  }

  static Future<Uint8List?> _readWebFile(String key, int? maxBytes) async {
    try {
      return await WebFileStore.read(key, maxBytes: maxBytes);
    } on WebFileStoreReadLimitExceededException catch (e) {
      throw AttachmentTooLargeException(e.maxBytes);
    }
  }

  static Future<String> get _storagePath async =>
      p.join((await getApplicationDocumentsDirectory()).path, _storageDirName);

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
    if (directoryMode) return _saveNamed(fileName, bytes);

    await AppLogService.info(
        'AttachmentStorage', '保存文件: $fileName, 大小: ${bytes.length} 字节');
    String? pendingTemporaryPath;
    try {
      final ext = _extractExtension(fileName);
      final hash = computeHash(bytes);
      final storageName = _createStorageName(hash, ext);
      final storagePath = '$_storageDirName/$storageName';

      if (kIsWeb) {
        // IndexedDB writes are transactional; the storage name includes a
        // fresh UUID, so a failed write cannot target an existing attachment.
        await WebFileStore.write(_webKey(storagePath), bytes);
      } else {
        final dir = await _storageDir;
        final filePath = p.join(dir, storageName);
        final temporaryName = '$storageName.pending.${_uuid.v4()}';
        final temporaryPath = p.join(dir, temporaryName);
        pendingTemporaryPath = '$_storageDirName/$temporaryName';
        await File(temporaryPath).writeAsBytes(bytes, flush: true);
        await File(temporaryPath).rename(filePath);
        pendingTemporaryPath = null;
      }

      return storagePath;
    } catch (e) {
      if (pendingTemporaryPath != null) {
        try {
          await deleteFile(pendingTemporaryPath);
        } catch (_) {
          // Preserve the original write error; callers can retry the source.
        }
      }
      await AppLogService.error('AttachmentStorage', '保存文件失败: $fileName', e);
      rethrow;
    }
  }

  /// Directory edits are independent named files. Legacy behavior follows.
  ///
  /// 与 [saveFile] 的物理位置完全一致（桌面端落在附件存储目录、Web 端
  /// 使用相同存储键规则），但返回的 storagePath 带 `temp_edited/` 前缀
  /// 标记，供清理逻辑识别"编辑产物"。
  ///
  /// 修复背景：编辑后的图片之前被直接写入系统临时目录，而 readFile 按
  /// basename 解析到附件目录 → 发送后消息气泡加载文件失败
  /// （“无法加载文件”）。现在编辑产物与普通附件同目录存储，
  /// readFile/deleteFile 通过 basename 即可正确解析（Web 端则因键名
  /// 本身就是 storagePath 而天然一致），标记仍保留用于移除/删除语义。
  static Future<String> saveEditedFile(String fileName, Uint8List bytes) async {
    final override = saveEditedFileOverrideForTesting;
    if (override != null) return override(fileName, bytes);
    if (directoryMode) return _saveNamed(fileName, bytes);

    final ext = _extractExtension(fileName);
    final hash = computeHash(bytes);
    final storageName = _createStorageName(hash, ext);
    final storagePath = 'temp_edited/$storageName';

    if (kIsWeb) {
      await WebFileStore.write(storagePath, bytes);
    } else {
      final dir = await _storageDir;
      final target = p.join(dir, storageName);
      final pending = File('$target.pending.${_uuid.v4()}');
      try {
        await pending.writeAsBytes(bytes, flush: true);
        await pending.rename(target);
      } finally {
        if (await pending.exists()) await pending.delete();
      }
    }
    return storagePath;
  }

  static Future<Uint8List?> readFile(
    String storagePath, {
    int? maxBytes,
  }) async {
    final boundedOverride = readFileBoundedOverrideForTesting;
    if (maxBytes != null && boundedOverride != null) {
      return _checkMaxBytes(
        await boundedOverride(storagePath, maxBytes: maxBytes),
        maxBytes,
      );
    }
    final override = readFileOverrideForTesting;
    if (override != null) {
      return _checkMaxBytes(await override(storagePath), maxBytes);
    }

    if (directoryMode) {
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
    await AppLogService.info('AttachmentStorage', '读取文件: $storagePath');
    try {
      if (kIsWeb) {
        final data = await _readWebFile(_webKey(storagePath), maxBytes);
        if (data != null || !storagePath.startsWith('temp_edited/')) {
          return _checkMaxBytes(data, maxBytes);
        }
        // Cross-device backups normalize edited files into attachments/.
        final fallback = await _readWebFile(
          'attachments/${p.basename(storagePath)}',
          maxBytes,
        );
        return _checkMaxBytes(fallback, maxBytes);
      }
      final dir = await _storagePath;
      final name = p.basename(storagePath);
      final filePath = p.join(dir, name);
      final file = File(filePath);
      if (await file.exists()) {
        if (maxBytes == null) return await file.readAsBytes();
        final handle = await file.open();
        try {
          final bytes = BytesBuilder(copy: false);
          while (bytes.length < maxBytes + 1) {
            final chunk = await handle.read(maxBytes + 1 - bytes.length);
            if (chunk.isEmpty) break;
            bytes.add(chunk);
          }
          if (bytes.length > maxBytes) {
            throw AttachmentTooLargeException(maxBytes);
          }
          return bytes.takeBytes();
        } finally {
          await handle.close();
        }
      }
      return null;
    } on AttachmentTooLargeException {
      rethrow;
    } catch (e) {
      await AppLogService.error('AttachmentStorage', '读取文件失败: $storagePath', e);
      rethrow;
    }
  }

  /// Returns the native attachment path without materializing its bytes.
  static Future<String?> nativeFilePath(String storagePath) async {
    if (kIsWeb) return null;
    if (directoryMode) {
      final relative = relativePath(storagePath);
      if (relative == null) return null;
      try {
        return await (await directory).nativePath(relative);
      } on DirectoryEntryUnavailable {
        return null;
      }
    }
    final dir = await _storagePath;
    final path = p.join(dir, p.basename(storagePath));
    return await File(path).exists() ? path : null;
  }

  static Future<int?> nativeFileSize(String storagePath) async {
    final path = await nativeFilePath(storagePath);
    return path == null ? null : File(path).length();
  }

  static Future<bool> deleteFile(String storagePath) async {
    final override = deleteFileOverrideForTesting;
    if (override != null) return override(storagePath);

    if (directoryMode) {
      final relative = relativePath(storagePath);
      if (relative == null) return false;
      try {
        await (await directory).delete(relative, fileOnly: true);
        return true;
      } on DirectoryEntryUnavailable {
        return false;
      }
    }
    await AppLogService.info('AttachmentStorage', '删除文件: $storagePath');
    try {
      if (kIsWeb) {
        await WebFileStore.delete(_webKey(storagePath));
        if (storagePath.startsWith('temp_edited/')) {
          await WebFileStore.delete('attachments/${p.basename(storagePath)}');
        }
        return true;
      }
      final dir = await _storagePath;
      final name = p.basename(storagePath);
      final filePath = p.join(dir, name);
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (e) {
      await AppLogService.error('AttachmentStorage', '删除文件失败: $storagePath', e);
      rethrow;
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

    if (directoryMode) {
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
    if (kIsWeb) {
      await WebFileStore.write(_webKey(storagePath), bytes);
      return;
    }
    final dir = await _storageDir;
    await File(p.join(dir, p.basename(storagePath))).writeAsBytes(bytes);
  }

  /// Restores a file after a draft cleanup raced with a newly queued reference.
  static Future<void> restoreFile(String storagePath, Uint8List bytes) =>
      _restoreFile(storagePath, bytes);

  static Future<String> getStorageDirPath() async {
    if (kIsWeb) return '';
    return _storageDir;
  }

  // ─────────────────────────────────────────────────────────────────────
  // Legacy only. Directory files can change outside the app. A cached
  // payload keyed by their old digest could send different bytes.
  // 图片发送压缩缓存（`temp_compressed/<conversationId>/<hash>.<ext>`）
  // ─────────────────────────────────────────────────────────────────────
  //
  // 压缩产物按（对话, 原字节哈希）隔离存储：
  // - 对话：图片压缩缓存"属于"选中它的那个对话，删除对话时整目录清理；
  // - 哈希：原字节 md5，图片被编辑（字节变化）后自动失效换新。
  // 这是派生的发送缓存，绝不覆盖/删除原附件文件（storagePath）；
  // 删除缓存永远是安全的（最坏情况是下次发送时重新压缩）。
  static const _compressedCacheDirName = 'temp_compressed';

  static bool _isSafeConversationId(String? conversationId) =>
      conversationId != null &&
      conversationId.isNotEmpty &&
      conversationId != '.' &&
      conversationId != '..' &&
      !conversationId.contains('/') &&
      !conversationId.contains('\\');

  static bool _isSafeCompressedCacheHash(String hash) =>
      hash.isNotEmpty &&
      hash != '.' &&
      hash != '..' &&
      !hash.contains('/') &&
      !hash.contains('\\') &&
      !hash.contains('\u0000');

  /// Serializes writes and deletes for one conversation/hash cache key.
  /// A stale delete must finish before a later re-add writes its cache.
  static Future<T> _runCompressedCacheOperation<T>(
    String conversationId,
    String hash,
    Future<T> Function() operation,
  ) async {
    final key = (conversationId: conversationId, hash: hash);
    final previous = _compressedCacheOperations[key] ?? Future<void>.value();
    final result = Completer<T>();
    late final Future<void> queued;
    queued = previous.catchError((Object _) {}).then((_) async {
      try {
        result.complete(await operation());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    _compressedCacheOperations[key] = queued;
    try {
      return await result.future;
    } finally {
      if (identical(_compressedCacheOperations[key], queued)) {
        _compressedCacheOperations.remove(key);
      }
    }
  }

  /// 图片压缩缓存目录：`<附件目录>/temp_compressed/<conversationId>/`
  static Future<Directory> _compressedCacheDir(String conversationId) async {
    final base = await _storageDir;
    final dir =
        Directory(p.join(base, _compressedCacheDirName, conversationId));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 保存图片发送压缩缓存（不覆盖原附件文件）。
  ///
  /// [conversationId]/[hash] 缺失时 no-op（返回 null，如"选中时对话
  /// 尚未创建"的待发送附件）。返回存储路径。
  static Future<String?> saveCompressedImage({
    required String? conversationId,
    required String hash,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (directoryMode) return null;
    if (!_isSafeConversationId(conversationId) ||
        !_isSafeCompressedCacheHash(hash) ||
        bytes.isEmpty) {
      return null;
    }
    final safeConversationId = conversationId!;
    final ext = mimeType == 'image/png' ? 'png' : 'jpg';
    final storageName = '$hash.$ext';
    final storagePath =
        '$_compressedCacheDirName/$safeConversationId/$storageName';
    return _runCompressedCacheOperation(
      safeConversationId,
      hash,
      () async {
        final override = saveCompressedImageOverrideForTesting;
        if (override != null) {
          return override(
            conversationId: safeConversationId,
            hash: hash,
            bytes: bytes,
            mimeType: mimeType,
          );
        }
        await AppLogService.info(
            'AttachmentStorage', '保存图片压缩缓存: $storagePath, ${bytes.length} 字节');
        if (kIsWeb) {
          await WebFileStore.write(storagePath, bytes);
        } else {
          final dir = await _compressedCacheDir(safeConversationId);
          await File(p.join(dir.path, storageName)).writeAsBytes(bytes);
        }
        return storagePath;
      },
    );
  }

  /// 读取图片发送压缩缓存；不存在/损坏返回 null。
  ///
  /// 压缩产物可能是 JPEG 或 PNG（由输入格式决定），两种扩展名都尝试，
  /// 并以魔数校验内容与扩展名一致（不一致视为损坏）。
  static Future<CompressedImage?> readCompressedImage({
    required String? conversationId,
    required String hash,
  }) async {
    if (directoryMode) return null;
    if (!_isSafeConversationId(conversationId) ||
        !_isSafeCompressedCacheHash(hash)) {
      return null;
    }
    final safeConversationId = conversationId!;
    for (final (ext, mimeType) in [
      ('jpg', 'image/jpeg'),
      ('png', 'image/png'),
    ]) {
      Uint8List? bytes;
      final storagePath =
          '$_compressedCacheDirName/$safeConversationId/$hash.$ext';
      if (kIsWeb) {
        bytes = await WebFileStore.read(storagePath);
      } else {
        // 只读路径不创建目录：避免"删除后又被读操作重建空目录"
        final base = await _storagePath;
        final file = File(p.join(
            base, _compressedCacheDirName, safeConversationId, '$hash.$ext'));
        bytes = await file.exists() ? await file.readAsBytes() : null;
      }
      if (bytes == null || bytes.isEmpty) continue;
      if (ext == 'jpg' &&
          !(bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8)) {
        continue; // 扩展名 .jpg 但内容不是 JPEG 魔数 → 损坏
      }
      if (ext == 'png' &&
          !(bytes.length >= 8 &&
              bytes[0] == 0x89 &&
              bytes[1] == 0x50 &&
              bytes[2] == 0x4E &&
              bytes[3] == 0x47 &&
              bytes[4] == 0x0D &&
              bytes[5] == 0x0A &&
              bytes[6] == 0x1A &&
              bytes[7] == 0x0A)) {
        continue; // 扩展名 .png 但内容不是 PNG 魔数（完整 8 字节）→ 损坏
      }
      return CompressedImage(bytes: bytes, mimeType: mimeType);
    }
    return null;
  }

  /// 删除指定附件的图片压缩缓存（JPEG/PNG 两种扩展名都尝试）。
  static Future<bool> deleteCompressedImage({
    required String? conversationId,
    required String hash,
  }) async {
    if (directoryMode) return false;
    if (!_isSafeConversationId(conversationId) ||
        !_isSafeCompressedCacheHash(hash)) {
      final override = deleteCompressedImageOverrideForTesting;
      if (override != null) {
        return override(conversationId: conversationId, hash: hash);
      }
      return false;
    }
    final safeConversationId = conversationId!;
    return _runCompressedCacheOperation(safeConversationId, hash, () async {
      final override = deleteCompressedImageOverrideForTesting;
      if (override != null) {
        return override(conversationId: safeConversationId, hash: hash);
      }
      var deleted = false;
      for (final ext in ['jpg', 'png']) {
        final storagePath =
            '$_compressedCacheDirName/$safeConversationId/$hash.$ext';
        if (kIsWeb) {
          // 与原生端语义一致：仅当文件真实存在才算删除
          if (await WebFileStore.exists(storagePath)) {
            await WebFileStore.delete(storagePath);
            deleted = true;
          }
        } else {
          final base = await _storagePath;
          final file = File(p.join(
              base, _compressedCacheDirName, safeConversationId, '$hash.$ext'));
          if (await file.exists()) {
            await file.delete();
            deleted = true;
          }
        }
      }
      return deleted;
    });
  }

  /// 删除整个对话的图片压缩缓存目录（删除对话时调用）。
  static Future<void> deleteConversationCompressedImages(
      String conversationId) async {
    if (directoryMode) return;
    if (!_isSafeConversationId(conversationId)) return;
    await AppLogService.info(
        'AttachmentStorage', '删除对话图片压缩缓存: $conversationId');
    if (kIsWeb) {
      await WebFileStore.deleteByPrefix(
          '$_compressedCacheDirName/$conversationId/');
      return;
    }
    final base = await _storagePath;
    final dir =
        Directory(p.join(base, _compressedCacheDirName, conversationId));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}
