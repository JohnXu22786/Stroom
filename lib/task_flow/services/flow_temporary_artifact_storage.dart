import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:path/path.dart' as p;

import '../../services/storage_service.dart';
import '../../utils/atomic_file.dart';
import '../../utils/web_file_store.dart';
import '../models/flow_payload.dart';

const String flowTemporaryExecutionIdKey = '_flowTemporaryExecutionId';
const String flowTemporaryBlockIdKey = '_flowTemporaryBlockId';

/// Durable storage for files owned by one task-flow execution. These files do
/// not enter the media manifests or galleries. Native references are files
/// under the app data directory; web references are private WebFileStore keys.
class FlowTemporaryArtifactStorage {
  FlowTemporaryArtifactStorage._();

  @visibleForTesting
  static Future<void> Function(String executionId)?
      beforeDeleteExecutionForTesting;

  static const _storageRoot = 'task_flow_temporary';

  static bool get _useWebStore => kIsWeb || WebFileStore.isTestMode;

  static String _segment(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  static String _webExecutionPrefix(String executionId) =>
      '$_storageRoot/${_segment(executionId)}/';

  static String _webBlockPrefix(String executionId, String blockId) =>
      '${_webExecutionPrefix(executionId)}${_segment(blockId)}/';

  static Future<String> _nativeExecutionDirectory(String executionId) async {
    return p.join(
        await AppStorage.directory, _storageRoot, _segment(executionId));
  }

  static Future<String> _nativeBlockDirectory(
      String executionId, String blockId) async {
    return p.join(
        await _nativeExecutionDirectory(executionId), _segment(blockId));
  }

  static String _safeFileName(String fileName) {
    final basename = p.basename(fileName);
    final safe = basename.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (safe.isEmpty || safe == '.' || safe == '..') return 'output.bin';
    const maxComponentLength = 240;
    if (safe.length <= maxComponentLength) return safe;
    final extension = p.extension(safe);
    if (extension.length >= maxComponentLength) {
      return safe.substring(0, maxComponentLength);
    }
    return '${safe.substring(0, maxComponentLength - extension.length)}$extension';
  }

  /// Saves bytes under the given execution/block owner and returns the
  /// platform reference consumed by later flow steps.
  static Future<String> writeBytes({
    required String executionId,
    required String blockId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final safeName = _safeFileName(fileName);
    if (_useWebStore) {
      final key = '${_webBlockPrefix(executionId, blockId)}$safeName';
      await WebFileStore.write(key, bytes);
      return key;
    }

    final directory =
        Directory(await _nativeBlockDirectory(executionId, blockId));
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, safeName));
    await AtomicFile.writeBytes(file, bytes);
    return file.path;
  }

  /// Copies a native producer file into execution-owned storage without
  /// buffering the file in memory. Cancellation removes only this partial
  /// copy; the source remains untouched.
  static Future<String> copyNativeFile({
    required String sourcePath,
    required String executionId,
    required String blockId,
    String fileNamePrefix = '',
    bool Function()? cancelled,
    Future<void> Function()? afterPublish,
  }) async {
    if (_useWebStore) {
      throw UnsupportedError('Native file staging is unavailable on Web');
    }
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException(
          'Temporary output source is missing', sourcePath);
    }
    final directory =
        Directory(await _nativeBlockDirectory(executionId, blockId));
    await directory.create(recursive: true);
    final target = File(p.join(
      directory.path,
      _safeFileName('$fileNamePrefix${p.basename(sourcePath)}'),
    ));
    await AtomicFile.writeFrom(
      target,
      (stagedFile) async {
        final sink = stagedFile.openWrite();
        try {
          await for (final bytes in source.openRead()) {
            if (cancelled?.call() ?? false) {
              throw FileSystemException('Temporary output copy cancelled');
            }
            sink.add(bytes);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
      },
      beforeCommit: () {
        if (cancelled?.call() ?? false) {
          throw FileSystemException('Temporary output copy cancelled');
        }
      },
      afterCommit: () async {
        if (cancelled?.call() ?? false) {
          throw FileSystemException('Temporary output copy cancelled');
        }
        await afterPublish?.call();
      },
    );
    return target.path;
  }

  /// Confirms that [reference] is a single file directly owned by the
  /// expected execution and block. Raw paths and shared manifest files fail.
  static Future<bool> ownsReference({
    required String executionId,
    required String blockId,
    required String reference,
  }) async {
    if (reference.isEmpty) return false;
    if (_useWebStore) {
      final prefix = _webBlockPrefix(executionId, blockId);
      final name = reference.startsWith(prefix)
          ? reference.substring(prefix.length)
          : '';
      return name.isNotEmpty &&
          !name.contains('/') &&
          name != '.' &&
          name != '..';
    }
    final directory = p.normalize(
        p.absolute(await _nativeBlockDirectory(executionId, blockId)));
    final absolute = p.normalize(p.absolute(reference));
    return p.isWithin(directory, absolute) && p.dirname(absolute) == directory;
  }

  /// Deletes a single verified temporary artifact. An invalid owner/reference
  /// pair is retained rather than risking deletion of an input or shared file.
  static Future<bool> deleteArtifact(
    FlowTemporaryArtifact artifact, {
    bool Function()? shouldDelete,
  }) async {
    if (!await ownsReference(
      executionId: artifact.executionId,
      blockId: artifact.blockId,
      reference: artifact.reference,
    )) {
      debugPrint('[TaskFlow] Refused unowned artifact cleanup');
      return false;
    }
    if (shouldDelete != null && !shouldDelete()) return false;
    if (_useWebStore) {
      await WebFileStore.delete(artifact.reference);
      return true;
    }
    final file = File(artifact.reference);
    if (await file.exists()) {
      if (shouldDelete != null && !shouldDelete()) return false;
      await file.delete();
    }
    return true;
  }

  /// Removes only the private storage namespace derived from an execution ID.
  /// Used after the execution record is durably deleted and before restored
  /// artifacts for the same ID are published.
  static Future<void> deleteExecution(String executionId) async {
    await beforeDeleteExecutionForTesting?.call(executionId);
    if (_useWebStore) {
      final prefix = _webExecutionPrefix(executionId);
      final keys = await WebFileStore.keysWithPrefix(prefix);
      for (final key in keys) {
        await WebFileStore.delete(key);
      }
      return;
    }
    final directory = Directory(await _nativeExecutionDirectory(executionId));
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  /// Removes files in a retained execution namespace that are not referenced
  /// by its persisted step results. This repairs outputs left behind when a
  /// producer wrote a file but the app stopped before checkpointing the step.
  static Future<void> cleanupUnreferencedArtifacts({
    required String executionId,
    required Iterable<FlowTemporaryArtifact> retainedArtifacts,
    bool Function()? shouldDelete,
  }) async {
    if (shouldDelete != null && !shouldDelete()) return;
    final retained = <String>{};
    for (final artifact in retainedArtifacts) {
      if (artifact.executionId != executionId ||
          !await ownsReference(
            executionId: executionId,
            blockId: artifact.blockId,
            reference: artifact.reference,
          )) {
        // An invalid persisted owner is ambiguous. Preserve the entire
        // namespace rather than risk deleting a file a completed step needs.
        return;
      }
      retained.add(
        _useWebStore
            ? artifact.reference
            : p.normalize(p.absolute(artifact.reference)),
      );
    }

    if (shouldDelete != null && !shouldDelete()) return;
    if (_useWebStore) {
      final prefix = _webExecutionPrefix(executionId);
      final keys = await WebFileStore.keysWithPrefix(prefix);
      for (final key in keys) {
        if (shouldDelete != null && !shouldDelete()) return;
        if (!retained.contains(key)) await WebFileStore.delete(key);
      }
      return;
    }

    final directory = Directory(await _nativeExecutionDirectory(executionId));
    if (!await directory.exists()) return;
    final directories = <Directory>[];
    await for (final entity
        in directory.list(recursive: true, followLinks: false)) {
      if (entity is Directory) {
        directories.add(entity);
        continue;
      }
      if (shouldDelete != null && !shouldDelete()) return;
      if (entity is File && !retained.contains(p.normalize(entity.path))) {
        await entity.delete();
      }
    }
    directories.sort((a, b) => b.path.length.compareTo(a.path.length));
    for (final child in directories) {
      if (shouldDelete != null && !shouldDelete()) return;
      if (await child.list(followLinks: false).isEmpty) {
        await child.delete();
      }
    }
  }

  /// Repairs an interrupted execution deletion on the next app restore.
  /// Names are hashes, so this can remove only directories/keys in this
  /// private namespace that have no durable execution record.
  static Future<void> cleanupOrphanedExecutions(
      Iterable<String> retainedExecutionIds) async {
    final retained = retainedExecutionIds.map(_segment).toSet();
    if (_useWebStore) {
      final prefix = '$_storageRoot/';
      final keys = await WebFileStore.keysWithPrefix(prefix);
      final orphanPrefixes = <String>{};
      for (final key in keys) {
        final rest = key.substring(prefix.length);
        final separator = rest.indexOf('/');
        if (separator <= 0) continue;
        final executionSegment = rest.substring(0, separator);
        if (!retained.contains(executionSegment)) {
          orphanPrefixes.add('$prefix$executionSegment/');
        }
      }
      for (final orphanPrefix in orphanPrefixes) {
        final orphanKeys = await WebFileStore.keysWithPrefix(orphanPrefix);
        for (final key in orphanKeys) {
          await WebFileStore.delete(key);
        }
      }
      return;
    }

    final directory =
        Directory(p.join(await AppStorage.directory, _storageRoot));
    if (!await directory.exists()) return;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is Directory && !retained.contains(p.basename(entity.path))) {
        await entity.delete(recursive: true);
      }
    }
  }
}
