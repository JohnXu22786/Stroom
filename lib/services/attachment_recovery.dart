import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/atomic_file.dart';
import '../utils/web_file_store.dart';

typedef _Reference = ({String path, String hash, int size});

Iterable<_Reference> _references(Object? files) sync* {
  if (files is! List) return;
  for (final file in files.whereType<Map>()) {
    final path = file['storagePath'];
    final hash = file['hash'];
    final size = file['fileSize'];
    if (path is String &&
        RegExp(r'^(attachments|temp_edited)/[^/\\:\x00]+$').hasMatch(path) &&
        !{'.', '..'}.contains(p.posix.basename(path)) &&
        hash is String &&
        RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(hash) &&
        size is int &&
        size > 0) {
      yield (path: path, hash: hash.toLowerCase(), size: size);
    }
  }
}

List<_Reference> _snapshot(String source) {
  final records = jsonDecode(source);
  if (records is! List) return [];
  return [
    for (final record in records.whereType<Map>()) ...[
      ..._references(record['draftAttachments']),
      if (record['messages'] is List)
        for (final message in (record['messages'] as List).whereType<Map>())
          ..._references(message['attachments']),
    ],
  ];
}

/// Repair absent originals in place. A renamed copy is evidence only after
/// its bytes match the stored length and digest. Never rewrite a transcript,
/// discard unresolved references or replace an occupied storage location.
class AttachmentRecovery {
  static Future<void> repairSnapshot(String? source) async {
    if (source == null || source.isEmpty) return;
    try {
      await _repair(Stream.fromIterable(await compute(_snapshot, source)));
    } catch (error) {
      debugPrint('Attachment recovery deferred: ${error.runtimeType}');
    }
  }

  static Future<void> repairHistory(
      Stream<List<Map<String, dynamic>>> batches) async {
    try {
      final timer = Stopwatch()..start();
      await _repair(batches
          .takeWhile((_) => timer.elapsed < const Duration(seconds: 1))
          .expand(_references));
    } catch (error) {
      debugPrint('Attachment recovery deferred: ${error.runtimeType}');
    }
  }

  static Future<void> _repair(Stream<_Reference> references) async {
    final timer = Stopwatch()..start();
    bool expired() => timer.elapsed >= const Duration(seconds: 3);
    Stream<List<int>> boundedRead(File file, int size) async* {
      await for (final chunk in file.openRead(0, size)) {
        if (expired()) throw TimeoutException('Attachment scan deferred');
        yield chunk;
      }
    }

    final missing = <int, Map<String, Set<String>>>{};
    Directory? root;
    final web = kIsWeb || WebFileStore.isTestMode;
    if (!web) {
      root = Directory(p.join(
          (await getApplicationDocumentsDirectory()).path, 'attachments'));
      if (await FileSystemEntity.type(root.path, followLinks: false) !=
          FileSystemEntityType.directory) return;
    }
    await for (final ref in references) {
      if (timer.elapsed >= const Duration(seconds: 1)) break;
      final name = p.posix.basename(ref.path);
      final exists = web
          ? await WebFileStore.exists(ref.path) ||
              await WebFileStore.exists('attachments/$name')
          : await FileSystemEntity.type(p.join(root!.path, name),
                  followLinks: false) !=
              FileSystemEntityType.notFound;
      if (!exists) {
        (missing[ref.size] ??= {})
            .putIfAbsent(ref.hash, () => {})
            .add(ref.path);
      }
    }
    if (missing.isEmpty || expired()) return;
    if (web) {
      for (final prefix in ['attachments/', 'temp_edited/']) {
        for (final key in await WebFileStore.keysWithPrefix(prefix)) {
          if (expired()) return;
          if (key.substring(prefix.length).contains('/')) continue;
          try {
            final bytes =
                await WebFileStore.read(key, maxBytes: 8 * 1024 * 1024);
            if (bytes == null) continue;
            final targets =
                missing[bytes.length]?[md5.convert(bytes).toString()];
            if (targets == null) continue;
            for (final target in targets) {
              if (expired()) return;
              await WebFileStore.addAttachmentIfAbsent(target, bytes);
            }
          } on WebFileStoreReadLimitExceededException {
            continue;
          }
        }
      }
      return;
    }
    await for (final file in root!.list(followLinks: false)) {
      if (expired()) return;
      if (file is! File || file.path.contains('.pending.')) continue;
      try {
        final size = await file.length();
        final byHash = missing[size];
        if (byHash == null || byHash.isEmpty) continue;
        final digest = await md5.bind(boundedRead(file, size)).first;
        final targets = byHash.remove(digest.toString());
        if (targets == null) continue;
        for (final target in targets) {
          if (expired()) return;
          final destination = File(p.join(root.path, p.posix.basename(target)));
          await AtomicFile.writeFrom(destination, (staged) async {
            await boundedRead(file, size).pipe(staged.openWrite());
            if (await staged.length() != size ||
                await md5.bind(boundedRead(staged, size)).first != digest) {
              throw const FileSystemException(
                  'Attachment changed during recovery');
            }
          }, beforeCommit: () {
            if (expired() ||
                FileSystemEntity.typeSync(destination.path,
                        followLinks: false) !=
                    FileSystemEntityType.notFound) {
              throw const FileSystemException('Attachment recovery deferred');
            }
          });
        }
      } on FileSystemException {
        // A concurrent edit or removal can invalidate this candidate.
        continue;
      }
    }
  }
}
