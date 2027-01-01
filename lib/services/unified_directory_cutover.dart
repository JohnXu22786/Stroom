import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/atomic_file.dart';
import '../utils/directory_store.dart';
import '../utils/web_file_store.dart';
import 'directory_cutover_migration.dart';
import 'directory_mode.dart';
import 'unified_directory_migration.dart';

/// Performs the live v1-to-ordinary-files transition after the guarded
/// manifest cutover. The old roots remain intact as a recovery source.
abstract final class UnifiedDirectoryCutover {
  static const _marker = '.stroom-unified-directory-v2.json';
  static const _journal = '.stroom-unified-directory-journal-v2.json';
  static const _retry = '.stroom-unified-directory-retry-v2.json';
  static const _webMarker = '__stroom_unified_directory_v2__';
  static const _webRetry = '__stroom_unified_directory_retry_v2__';
  static const _webReceipt = '__stroom_unified_directory_receipt_v2__';

  static Future<bool> completed({String? documentsPath}) async {
    if (documentsPath == null) {
      final value = await WebFileStore.read(_webMarker);
      return value != null && value.length == 1 && value.single == 1;
    }
    final marker = File(p.join(documentsPath, _marker));
    if (!await marker.exists()) return false;
    final value = jsonDecode(await marker.readAsString());
    if (value is! Map || value['version'] != 2) {
      throw const FormatException(
        'Invalid unified directory completion marker',
      );
    }
    return true;
  }

  /// Read-only check used if the browser cannot provide origin-wide Web Locks.
  /// An incomplete marker or any recovery record means startup must wait for a
  /// browser with cross-tab locking before it can safely recover or migrate.
  static Future<bool> hasPendingWebCutover() async {
    final marker = await WebFileStore.read(_webMarker);
    if (marker == null || marker.length != 1 || marker.single != 1) return true;
    if (await WebFileStore.read(_journal) != null ||
        await WebFileStore.read(_webRetry) != null ||
        await DirectoryStore.web('files').readWebRecoveryKey(_webReceipt) !=
            null) {
      return true;
    }
    return false;
  }

  /// Reverts an interrupted in-place publication before startup reads refs.
  static Future<void> recover({String? documentsPath}) async {
    if (documentsPath == null) {
      final bytes = await WebFileStore.read(_journal);
      if (bytes == null) return;
      if (await completed()) {
        final data = jsonDecode(utf8.decode(bytes)) as Map;
        final receipt =
            await DirectoryStore.web('files').readWebRecoveryKey(_webReceipt);
        if (receipt != null) {
          final published = jsonDecode(utf8.decode(receipt)) as Map;
          data['owned'] = published['owned'];
          data['folderIntents'] = published['folderIntents'];
        }
        await _clearWebFolderOwnership(data['folderIntents'], data['owned']);
        await WebFileStore.delete(_webRetry);
        await DirectoryStore.web('files').deleteWebRecoveryKey(_webReceipt);
        await WebFileStore.delete(_journal);
        return;
      }
      final data = Map<String, Object?>.from(
        jsonDecode(utf8.decode(bytes)) as Map,
      );
      final receipt =
          await DirectoryStore.web('files').readWebRecoveryKey(_webReceipt);
      if (receipt != null) {
        final published = jsonDecode(utf8.decode(receipt)) as Map;
        data['owned'] = published['owned'];
        data['folderIntents'] = published['folderIntents'];
      }
      await _restoreWebReferences(data['references'] as Map?);
      await _writeWebJournal(data);
      await _writeWebRetryTargets(data['targets'], data['owned']);
      await DirectoryStore.web('files').deleteWebRecoveryKey(_webReceipt);
      await WebFileStore.delete(_journal);
      return;
    }
    final journal = File(p.join(documentsPath, _journal));
    if (!await journal.exists()) return;
    if (await completed(documentsPath: documentsPath)) {
      final data = jsonDecode(await journal.readAsString()) as Map;
      await _clearNativeFolderOwnership(
        documentsPath,
        data['folderIntents'],
        data['owned'],
      );
      await _cleanNativeTemporaryDirectories(documentsPath, data['intents']);
      final retryFile = File(p.join(documentsPath, _retry));
      if (await retryFile.exists()) await retryFile.delete();
      final recoveryName = data['recovery'];
      if (recoveryName is String &&
          RegExp(r'^\.stroom-unified-recovery-v2-[0-9]+$')
              .hasMatch(recoveryName)) {
        final recoveryDir = Directory(p.join(documentsPath, recoveryName));
        if (await recoveryDir.exists()) {
          await recoveryDir.delete(recursive: true);
        }
      }
      await journal.delete();
      return;
    }
    final data = jsonDecode(await journal.readAsString()) as Map;
    final recoveryName = data['recovery'] as String?;
    if (recoveryName == null ||
        !RegExp(r'^\.stroom-unified-recovery-v2-[0-9]+$')
            .hasMatch(recoveryName)) {
      throw const FormatException('Invalid unified directory recovery path');
    }
    final recovery = p.join(documentsPath, recoveryName);
    if (p.dirname(p.normalize(recovery)) != p.normalize(documentsPath)) {
      throw const FormatException('Unified recovery path escapes root');
    }
    final owned = await _recoverNativeIntentOwnership(documentsPath, data);
    await DirectoryReferenceMigration.restoreNative(documentsPath, recovery);
    await _writeNativeRetryTargets(documentsPath, data['targets'], owned);
    await _cleanNativeTemporaryDirectories(documentsPath, data['intents']);
    final recoveryDir = Directory(recovery);
    if (await recoveryDir.exists()) await recoveryDir.delete(recursive: true);
    await journal.delete();
  }

  static Future<void> migrate({
    String? documentsPath,
    Future<void> Function(String path)? beforeWrite,
    Future<void> Function()? afterReferences,
  }) async {
    if (await completed(documentsPath: documentsPath)) {
      await _clearRetryTargets(documentsPath);
      DirectoryMode.unified = true;
      return;
    }
    final destination = kIsWeb
        ? DirectoryStore.web('files')
        : DirectoryStore.native('files', documentsPath: documentsPath!);
    final sources = {
      for (final root in const ['pictures', 'videos', 'texts', 'tts_audio'])
        root: kIsWeb
            ? DirectoryStore.web(root)
            : DirectoryStore.native(root, documentsPath: documentsPath!),
    };
    final retryTargets = await _readRetryTargets(documentsPath);
    final plan = await UnifiedDirectoryMigrationPlan.fromStores(
      sources: sources,
      destination: destination,
      retryTargets: retryTargets,
    );
    final mappings = [
      for (final entry in plan.targets.entries)
        DirectoryReferenceMapping(
          entry.key.root,
          entry.key.from,
          entry.value,
          destinationRoot: 'files',
          isFolder: plan.folders.contains(entry.value),
        ),
      for (final entry in plan.targets.entries)
        if (!plan.folders.contains(entry.value))
          DirectoryReferenceMapping(
            entry.key.root,
            entry.key.from,
            entry.value,
            destinationRoot: 'files',
            isRecordId: true,
          ),
    ];

    if (documentsPath != null) {
      final recoveryName =
          '.stroom-unified-recovery-v2-${DateTime.now().microsecondsSinceEpoch}';
      final recoveryPath = p.join(documentsPath, recoveryName);
      await Directory(recoveryPath).create();
      final journal = File(p.join(documentsPath, _journal));
      final folderIntents = <Map<String, String>>[];
      for (final path in plan.ownedTargets.values.toSet().intersection(
            plan.folders,
          )) {
        final token = await destination.folderOwnershipToken(path);
        if (token != null) folderIntents.add({'path': path, 'token': token});
      }
      final journalData = <String, Object?>{
        'recovery': recoveryName,
        'targets': _encodeTargets(plan.targets),
        'owned': plan.ownedTargets.values.toSet().toList(),
        'intents': <Map<String, String>>[],
        'folderIntents': folderIntents,
      };
      await _writeNativeJournal(journal, journalData);
      try {
        await DirectoryReferenceMigration.backupReferences(
          documentsPath,
          recoveryPath,
        );
        await UnifiedDirectoryMigrationStager.stage(
          plan,
          destination,
          beforeWrite: beforeWrite,
          beforeFolderCreate: (path) async {
            final token =
                '${DateTime.now().microsecondsSinceEpoch}-${path.hashCode.abs()}';
            final intents =
                journalData['folderIntents'] as List<Map<String, String>>;
            intents.add({'path': path, 'token': token});
            await _writeNativeJournal(journal, journalData);
            return token;
          },
          beforeStage: (stagedPath, targetPath) async {
            final intents = journalData['intents'] as List<Map<String, String>>;
            intents.add({'staged': stagedPath, 'target': targetPath});
            await _writeNativeJournal(journal, journalData);
          },
          onCreated: (path) async {
            final owned = journalData['owned'] as List<String>;
            if (!owned.contains(path)) {
              owned.add(path);
              await _writeNativeJournal(journal, journalData);
            }
          },
        );
        await DirectoryReferenceMigration.rewriteMappings(
          mappings,
          documentsPath: documentsPath,
        );
        await afterReferences?.call();
        await AtomicFile.writeString(
          File(p.join(documentsPath, _marker)),
          jsonEncode({'version': 2}),
        );
        await _clearNativeFolderOwnership(
          documentsPath,
          journalData['folderIntents'],
          journalData['owned'],
        );
        await _cleanNativeTemporaryDirectories(
          documentsPath,
          journalData['intents'],
        );
        await Directory(recoveryPath).delete(recursive: true);
        await File(p.join(documentsPath, _journal)).delete();
        await _clearRetryTargets(documentsPath);
      } catch (_) {
        await recover(documentsPath: documentsPath);
        rethrow;
      }
    } else {
      final before = await _backupWebReferences();
      final folderIntents = <Map<String, String>>[];
      for (final path in plan.ownedTargets.values.toSet().intersection(
            plan.folders,
          )) {
        final token = await destination.folderOwnershipToken(path);
        if (token != null) folderIntents.add({'path': path, 'token': token});
      }
      final journalData = <String, Object?>{
        'references': before,
        'targets': _encodeTargets(plan.targets),
        'owned': plan.ownedTargets.values.toSet().toList(),
        'folderIntents': folderIntents,
      };
      await _writeWebJournal(journalData);
      try {
        await UnifiedDirectoryMigrationStager.stage(
          plan,
          destination,
          beforeWrite: beforeWrite,
          beforeFolderCreate: (path) async {
            final token =
                '${DateTime.now().microsecondsSinceEpoch}-${path.hashCode.abs()}';
            folderIntents.add({'path': path, 'token': token});
            final owned = journalData['owned'] as List<String>;
            if (!owned.contains(path)) owned.add(path);
            return token;
          },
          webReceipt: (path) async {
            final owned = journalData['owned'] as List<String>;
            if (!owned.contains(path)) owned.add(path);
            return Uint8List.fromList(utf8.encode(jsonEncode(journalData)));
          },
          onCreated: (path) async {
            final owned = journalData['owned'] as List<String>;
            if (!owned.contains(path)) {
              owned.add(path);
              await _writeWebJournal(journalData);
            }
          },
        );
        await DirectoryReferenceMigration.rewriteMappings(mappings);
        await afterReferences?.call();
        await _writeWebJournal(journalData);
        await WebFileStore.write(_webMarker, Uint8List.fromList([1]));
        await _clearWebFolderOwnership(
          journalData['folderIntents'],
          journalData['owned'],
        );
        await DirectoryStore.web('files').deleteWebRecoveryKey(_webReceipt);
        await WebFileStore.delete(_journal);
        await WebFileStore.delete(_webRetry);
      } catch (_) {
        await recover();
        rethrow;
      }
    }
    DirectoryMode.unified = true;
  }

  static Future<void> _writeNativeJournal(
    File journal,
    Map<String, Object?> data,
  ) =>
      AtomicFile.writeString(journal, jsonEncode(data));

  static List<Map<String, String>> _encodeTargets(
    Map<UnifiedSourcePath, String> targets,
  ) =>
      [
        for (final entry in targets.entries)
          {'root': entry.key.root, 'from': entry.key.from, 'to': entry.value},
      ];

  static Map<UnifiedSourcePath, String> _decodeTargets(Object? value) {
    if (value == null) return const {};
    if (value is! List) {
      throw const FormatException('Invalid unified retry target list');
    }
    final result = <UnifiedSourcePath, String>{};
    for (final item in value) {
      if (item is! Map ||
          item['root'] is! String ||
          item['from'] is! String ||
          item['to'] is! String) {
        throw const FormatException('Invalid unified retry target');
      }
      final root = item['root'] as String;
      final from = item['from'] as String;
      final to = item['to'] as String;
      if (!const {'pictures', 'videos', 'texts', 'tts_audio'}.contains(root) ||
          !DirectoryStore.isValidPath(from) ||
          !DirectoryStore.isValidPath(to)) {
        throw const FormatException('Unsafe unified retry target');
      }
      result[(root: root, from: from)] = to;
    }
    return Map.unmodifiable(result);
  }

  static Future<Map<UnifiedSourcePath, String>> _readRetryTargets(
    String? documentsPath,
  ) async {
    if (documentsPath == null) {
      final bytes = await WebFileStore.read(_webRetry);
      if (bytes == null) return const {};
      final data = jsonDecode(utf8.decode(bytes)) as Map;
      return _decodeTargets(data['targets']);
    }
    final retryFile = File(p.join(documentsPath, _retry));
    if (!await retryFile.exists()) return const {};
    final data = jsonDecode(await retryFile.readAsString()) as Map;
    return _decodeTargets(data['targets']);
  }

  static Future<void> _writeNativeRetryTargets(
    String documentsPath,
    Object? value,
    Object? ownedValue,
  ) async {
    final targets = _ownedTargets(value, ownedValue);
    final retryFile = File(p.join(documentsPath, _retry));
    if (targets.isEmpty) {
      if (await retryFile.exists()) await retryFile.delete();
    } else {
      await AtomicFile.writeString(
        retryFile,
        jsonEncode({'targets': _encodeTargets(targets)}),
      );
    }
  }

  static Future<void> _writeWebRetryTargets(
    Object? value,
    Object? ownedValue,
  ) async {
    final targets = _ownedTargets(value, ownedValue);
    if (targets.isEmpty) {
      await WebFileStore.delete(_webRetry);
    } else {
      await WebFileStore.write(
        _webRetry,
        Uint8List.fromList(
          utf8.encode(jsonEncode({'targets': _encodeTargets(targets)})),
        ),
      );
    }
  }

  static Map<UnifiedSourcePath, String> _ownedTargets(
    Object? value,
    Object? ownedValue,
  ) {
    final targets = _decodeTargets(value);
    if (ownedValue == null) return const {};
    if (ownedValue is! List || ownedValue.any((path) => path is! String)) {
      throw const FormatException('Invalid unified owned target list');
    }
    final owned = ownedValue.cast<String>().toSet();
    if (owned.any((path) => !DirectoryStore.isValidPath(path))) {
      throw const FormatException('Unsafe unified owned target');
    }
    return Map.unmodifiable(
      Map<UnifiedSourcePath, String>.fromEntries(
        targets.entries.where((entry) => owned.contains(entry.value)),
      ),
    );
  }

  static Future<void> _clearRetryTargets(String? documentsPath) async {
    if (documentsPath == null) {
      await WebFileStore.delete(_webRetry);
      return;
    }
    final retryFile = File(p.join(documentsPath, _retry));
    if (await retryFile.exists()) await retryFile.delete();
  }

  static Future<void> _cleanNativeTemporaryDirectories(
    String documentsPath,
    Object? intentsValue,
  ) async {
    final filesRoot = p.normalize(p.join(documentsPath, 'files'));
    for (final intent in _nativeIntents(documentsPath, intentsValue)) {
      final stagedPath = intent.$1;
      final tempDirectory = Directory(p.dirname(stagedPath));
      if (!_safeStageDirectory(filesRoot, tempDirectory.path)) continue;
      try {
        if (FileSystemEntity.typeSync(stagedPath, followLinks: false) ==
            FileSystemEntityType.file) {
          await File(stagedPath).delete();
        }
        // Never recursively remove a journaled directory. A file placed there
        // after publication is unrelated and must survive recovery.
        await tempDirectory.delete();
      } on FileSystemException {
        // Missing, changed, or non-empty artifacts are safer left in place.
      }
    }
  }

  static bool _safeStageDirectory(String filesRoot, String stageDirectory) {
    if (!p.isWithin(filesRoot, stageDirectory) ||
        !p.basename(stageDirectory).startsWith('.stroom-tmp-')) {
      return false;
    }
    if (FileSystemEntity.typeSync(filesRoot, followLinks: false) !=
        FileSystemEntityType.directory) {
      return false;
    }
    var current = filesRoot;
    final relative = p.relative(stageDirectory, from: filesRoot);
    for (final part in p.split(relative)) {
      current = p.join(current, part);
      if (FileSystemEntity.typeSync(current, followLinks: false) !=
          FileSystemEntityType.directory) {
        return false;
      }
    }
    return true;
  }

  static bool _safeNativeTargetPath(String filesRoot, String targetPath) {
    if (!p.isWithin(filesRoot, targetPath)) return false;
    var current = filesRoot;
    final relative = p.relative(p.dirname(targetPath), from: filesRoot);
    if (relative != '.') {
      for (final part in p.split(relative)) {
        current = p.join(current, part);
        if (FileSystemEntity.typeSync(current, followLinks: false) !=
            FileSystemEntityType.directory) {
          return false;
        }
      }
    }
    return FileSystemEntity.typeSync(targetPath, followLinks: false) ==
        FileSystemEntityType.file;
  }

  static List<(String, String)> _nativeIntents(
    String documentsPath,
    Object? value,
  ) {
    if (value == null) return const [];
    if (value is! List) {
      throw const FormatException('Invalid unified publication intents');
    }
    final filesRoot = p.normalize(p.join(documentsPath, 'files'));
    final result = <(String, String)>[];
    for (final item in value) {
      if (item is! Map ||
          item['staged'] is! String ||
          item['target'] is! String) {
        throw const FormatException('Invalid unified publication intent');
      }
      final staged = p.normalize(item['staged'] as String);
      final target = p.normalize(item['target'] as String);
      final stageDir = p.dirname(staged);
      if (p.dirname(stageDir) != p.dirname(target) ||
          !p.isWithin(filesRoot, stageDir) ||
          !p.basename(stageDir).startsWith('.stroom-tmp-') ||
          p.basename(staged) != 'payload' ||
          p.dirname(target) != filesRoot && !p.isWithin(filesRoot, target)) {
        throw const FormatException('Unsafe unified publication intent');
      }
      result.add((staged, target));
    }
    return result;
  }

  static Future<List<String>> _recoverNativeIntentOwnership(
    String documentsPath,
    Map data,
  ) async {
    final owned =
        (data['owned'] as List? ?? const []).whereType<String>().toSet();
    for (final (stagedPath, targetPath) in _nativeIntents(
      documentsPath,
      data['intents'],
    )) {
      try {
        if (_safeStageDirectory(
              p.normalize(p.join(documentsPath, 'files')),
              p.dirname(stagedPath),
            ) &&
            _safeNativeTargetPath(
              p.normalize(p.join(documentsPath, 'files')),
              targetPath,
            ) &&
            FileSystemEntity.typeSync(stagedPath, followLinks: false) ==
                FileSystemEntityType.file &&
            FileSystemEntity.identicalSync(stagedPath, targetPath)) {
          owned.add(
            p
                .relative(targetPath, from: p.join(documentsPath, 'files'))
                .replaceAll('\\', '/'),
          );
        }
      } on FileSystemException {
        // If identity cannot be proven, leave the destination untouched.
      }
    }
    for (final (path, token) in _nativeFolderIntents(
      documentsPath,
      data['folderIntents'],
    )) {
      final store = DirectoryStore.native(
        'files',
        documentsPath: documentsPath,
      );
      await store.recoverNativeFolderStage(path, token);
      if (await store.folderOwnershipToken(path) == token) {
        owned.add(path);
      }
      final folder = Directory(
        p.joinAll([documentsPath, 'files', ...path.split('/')]),
      );
      final owner = Directory(
        p.join(folder.path, '.stroom-tmp-unified-owner-$token'),
      );
      if (_safeNativeFolderPath(
            p.normalize(p.join(documentsPath, 'files')),
            folder.path,
          ) &&
          FileSystemEntity.typeSync(folder.path, followLinks: false) ==
              FileSystemEntityType.directory &&
          FileSystemEntity.typeSync(owner.path, followLinks: false) ==
              FileSystemEntityType.directory) {
        owned.add(path);
      }
    }
    return owned.toList();
  }

  static List<(String, String)> _nativeFolderIntents(
    String documentsPath,
    Object? value,
  ) {
    if (value == null) return const [];
    if (value is! List) {
      throw const FormatException('Invalid unified folder intents');
    }
    final result = <(String, String)>[];
    for (final item in value) {
      if (item is! Map || item['path'] is! String || item['token'] is! String) {
        throw const FormatException('Invalid unified folder intent');
      }
      final path = item['path'] as String;
      final token = item['token'] as String;
      if (!DirectoryStore.isValidPath(path) ||
          !RegExp(r'^[0-9]+-[0-9]+$').hasMatch(token)) {
        throw const FormatException('Unsafe unified folder intent');
      }
      result.add((path, token));
    }
    return result;
  }

  static bool _safeNativeFolderPath(String filesRoot, String folderPath) {
    if (!p.isWithin(filesRoot, folderPath) ||
        FileSystemEntity.typeSync(filesRoot, followLinks: false) !=
            FileSystemEntityType.directory) {
      return false;
    }
    var current = filesRoot;
    for (final part in p.split(p.relative(folderPath, from: filesRoot))) {
      current = p.join(current, part);
      if (FileSystemEntity.typeSync(current, followLinks: false) !=
          FileSystemEntityType.directory) {
        return false;
      }
    }
    return true;
  }

  static Future<void> _clearNativeFolderOwnership(
    String documentsPath,
    Object? intents,
    Object? ownedValue,
  ) async {
    if (ownedValue is! List) return;
    final owned = ownedValue.whereType<String>().toSet();
    final store = DirectoryStore.native('files', documentsPath: documentsPath);
    for (final (path, token) in _nativeFolderIntents(documentsPath, intents)) {
      if (owned.contains(path)) await store.clearFolderOwnership(path, token);
    }
  }

  static Future<void> _clearWebFolderOwnership(
    Object? intents,
    Object? ownedValue,
  ) async {
    if (ownedValue is! List) return;
    final owned = ownedValue.whereType<String>().toSet();
    final store = DirectoryStore.web('files');
    for (final (path, token) in _nativeFolderIntents('', intents)) {
      if (owned.contains(path)) await store.clearFolderOwnership(path, token);
    }
  }

  static Future<void> _writeWebJournal(Map<String, Object?> data) =>
      WebFileStore.write(
        _journal,
        Uint8List.fromList(utf8.encode(jsonEncode(data))),
      );

  static const _referencePaths = [
    'synthesis/tasks.json',
    'background/tasks.json',
    'catcatch/tasks.json',
    'task_flows/flows.json',
    'task_flows/executions.json',
  ];

  static Future<Map<String, String>> _backupWebReferences() async {
    final result = <String, String>{};
    for (final path in _referencePaths) {
      final bytes = await WebFileStore.read(path);
      if (bytes != null) result[path] = base64Encode(bytes);
    }
    final prefs = await SharedPreferences.getInstance();
    final conversations = prefs.getString('conversations');
    if (conversations != null) result['@conversations'] = conversations;
    return result;
  }

  static Future<void> _restoreWebReferences(Map? saved) async {
    if (saved == null) return;
    for (final path in _referencePaths) {
      final encoded = saved[path];
      if (encoded is String) {
        await WebFileStore.write(path, base64Decode(encoded));
      }
    }
    final conversations = saved['@conversations'];
    if (conversations is String) {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('conversations', conversations)) {
        throw StateError('Could not restore web conversation references');
      }
    }
  }
}
