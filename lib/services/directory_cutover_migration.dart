import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:idb_shim/idb_browser.dart' show idbFactoryBrowser;
import 'package:path/path.dart' as p;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'storage_service.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/directory_store.dart';
import '../utils/folder_path_utils.dart';
import '../utils/web_file_store.dart';
import '../utils/atomic_file.dart';
import '../utils/free_space.dart' as free_space;

import 'task_references.dart';
import 'directory_mode.dart';
import 'legacy_directory_reader.dart';

const _stagingOwner = '.stroom-migration-stage-owner-v1';

/// A legacy manifest entry and the bytes read from its indexed storage path.
/// The record identity and physical storage name are both retained because
/// task data may refer to either one.
class LegacyDirectoryFile {
  LegacyDirectoryFile({
    required this.id,
    required this.folder,
    required this.fileName,
    required this.legacyStoragePath,
    this.isUnindexed = false,
    this.legacyAliases = const [],
    this.companionLegacyStoragePath,
    this.companionLegacyAliases = const [],
    Uint8List? bytes,
    Future<Uint8List> Function()? loadBytes,
    int? byteLength,
    Uint8List? companionBytes,
    Future<Uint8List?> Function()? loadCompanionBytes,
    int? companionByteLength,
    bool? companionAvailable,
  })  : _bytes = bytes == null ? null : Uint8List.fromList(bytes),
        _loadBytes = loadBytes,
        byteLength = byteLength ?? bytes?.length ?? 0,
        _companionBytes =
            companionBytes == null ? null : Uint8List.fromList(companionBytes),
        _loadCompanionBytes = loadCompanionBytes,
        companionByteLength =
            companionByteLength ?? companionBytes?.length ?? 0,
        _companionAvailable = companionAvailable {
    if (_bytes == null && _loadBytes == null) {
      throw ArgumentError('A byte source is required');
    }
  }

  final String id;
  final String folder;
  final String fileName;
  final String legacyStoragePath;
  final bool isUnindexed;
  final List<String> legacyAliases;
  final String? companionLegacyStoragePath;
  final List<String> companionLegacyAliases;
  final Uint8List? _bytes;
  final Future<Uint8List> Function()? _loadBytes;
  final int byteLength;
  Uint8List get bytes => _bytes ?? Uint8List(0);
  bool get hasCompanion =>
      _companionAvailable ??
      (_companionBytes != null || _loadCompanionBytes != null);
  Future<Uint8List> readBytes() async => _bytes ?? await _loadBytes!();

  /// Audio source text is an ordinary `<audio path>.txt` file in the target.
  final Uint8List? _companionBytes;
  final Future<Uint8List?> Function()? _loadCompanionBytes;
  final bool? _companionAvailable;
  final int companionByteLength;
  Uint8List? get companionBytes => _companionBytes;
  Future<Uint8List?> readCompanionBytes() async =>
      _companionBytes ?? await _loadCompanionBytes?.call();
}

class PlannedDirectoryFile {
  const PlannedDirectoryFile({
    required this.source,
    required this.path,
    this.companionPath,
  });

  final LegacyDirectoryFile source;
  final String path;
  final String? companionPath;
}

class DirectoryReferenceMapping {
  const DirectoryReferenceMapping(
    this.root,
    this.from,
    this.to, {
    this.destinationRoot,
    this.attachmentSource,
    this.isFolder = false,
    this.isRecordId = false,
  });
  final String root;
  final String from;
  final String to;
  final String? destinationRoot;
  final AttachmentSource? attachmentSource;
  final bool isFolder;
  final bool isRecordId;
}

/// Pure, preflightable conversion from indexed records to ordinary paths.
/// No storage is mutated while this plan is built.
class DirectoryMigrationPlan {
  /// Reserve only exact cache names for known hash-era originals. Never
  /// apply a suffix filter to a live directory or to unrelated files.
  static Iterable<String> legacyPreviews(String root, String hash) sync* {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(hash)) return;
    if (root == 'pictures') {
      yield '${hash}_thumb.png';
      yield '${hash}_thumb_v2.png';
    } else if (root == 'videos') {
      yield '${hash}_thumb.jpg';
    }
  }

  DirectoryMigrationPlan._({
    required this.root,
    required this.files,
    required this.folders,
    required this.recordTargets,
    required this.storageTargets,
    required this.folderTargets,
  });

  final String root;
  final List<PlannedDirectoryFile> files;
  final Set<String> folders;
  final Map<String, String> recordTargets;

  /// A legacy content hash can be shared by records with different names.
  /// Keep every destination; callers must resolve ambiguity using record IDs.
  final Map<String, List<String>> storageTargets;
  final Map<String, String> folderTargets;

  List<DirectoryReferenceMapping> get referenceMappings => [
        // Attachment IDs are already rooted storage keys. Treating them as
        // relative paths would also match a different file one level deeper.
        if (root != 'attachments')
          for (final entry in recordTargets.entries)
            DirectoryReferenceMapping(root, entry.key, entry.value,
                isRecordId: true),
        for (final entry in storageTargets.entries)
          DirectoryReferenceMapping(
            root,
            entry.key.startsWith('$root/')
                ? entry.key.substring(root.length + 1)
                : entry.key,
            entry.value.first,
            attachmentSource: root != 'attachments'
                ? null
                : entry.key.startsWith('attachments/')
                    ? AttachmentSource.rooted
                    : AttachmentSource.legacyEdit,
          ),
        // Chat references identify files, never a folder or its descendants.
        if (root != 'attachments')
          for (final entry in folderTargets.entries)
            DirectoryReferenceMapping(root, entry.key, entry.value,
                isFolder: true),
      ];

  /// Translate one concrete value only. Shared legacy hashes resolve to the
  /// first deterministic target for path-only records; each manifest record
  /// still receives its own independent destination through [recordTargets].
  String? targetForReference(String value) {
    final idTarget = recordTargets[value];
    if (idTarget != null) return idTarget;
    if (value == root) return '';
    final prefix = '$root/';
    final relative =
        value.startsWith(prefix) ? value.substring(prefix.length) : value;
    final paths = storageTargets[value] ?? storageTargets['$root/$relative'];
    if (paths != null && paths.isNotEmpty) return paths.first;
    return folderTargets[relative];
  }

  int get totalBytes => files.fold<int>(
        0,
        (sum, file) =>
            sum + file.source.byteLength + file.source.companionByteLength,
      );

  static DirectoryMigrationPlan build({
    required String root,
    required Iterable<LegacyDirectoryFile> files,
    Iterable<String> folders = const [],
    Iterable<String> reservedFileTargets = const [],
    Iterable<String> reservedFolderTargets = const [],
  }) {
    if (!const {
      'pictures',
      'videos',
      'texts',
      'tts_audio',
      'attachments',
    }.contains(root)) {
      throw ArgumentError.value(root, 'root');
    }

    final entries = files.toList()
      ..sort((a, b) {
        final pathOrder = '${a.folder}/${a.fileName}'.compareTo(
          '${b.folder}/${b.fileName}',
        );
        return pathOrder != 0 ? pathOrder : a.id.compareTo(b.id);
      });
    final seenIds = <String>{};
    for (final entry in entries) {
      if (entry.id.isEmpty || !seenIds.add(entry.id)) {
        throw ArgumentError.value(
          entry.id,
          'id',
          'must be unique and non-empty',
        );
      }
      _validateRelative(entry.folder, allowEmpty: true);
      if (entry.fileName.contains('/')) {
        throw ArgumentError.value(entry.fileName, 'fileName');
      }
      _validateRelative(entry.legacyStoragePath, allowEmpty: false);
      for (final alias in entry.legacyAliases) {
        _validateRelative(alias, allowEmpty: false);
      }
      if (entry.companionLegacyStoragePath != null) {
        _validateRelative(entry.companionLegacyStoragePath!, allowEmpty: false);
      }
      for (final alias in entry.companionLegacyAliases) {
        _validateRelative(alias, allowEmpty: false);
      }
    }

    final reservedFilePaths = reservedFileTargets.map(_key).toSet();
    final reservedFolderPaths = reservedFolderTargets.map(_key).toSet();
    final reservedFolderNamesByKey = <String, String>{};
    for (final path in reservedFolderTargets) {
      reservedFolderNamesByKey.putIfAbsent(_key(path), () => path);
    }
    final reservedFilePrefixes = <String>{};
    for (final reserved in reservedFilePaths) {
      var end = reserved.indexOf('/');
      while (end >= 0) {
        reservedFilePrefixes.add(reserved.substring(0, end));
        end = reserved.indexOf('/', end + 1);
      }
      reservedFilePrefixes.add(reserved);
    }
    final reservedFolderPrefixes = <String>{};
    for (final reserved in reservedFolderPaths) {
      var end = reserved.indexOf('/');
      while (end >= 0) {
        reservedFolderPrefixes.add(reserved.substring(0, end));
        end = reserved.indexOf('/', end + 1);
      }
      reservedFolderPrefixes.add(reserved);
    }
    Iterable<String> prefixes(String target) sync* {
      final path = _key(target);
      var end = path.indexOf('/');
      while (end >= 0) {
        yield path.substring(0, end);
        end = path.indexOf('/', end + 1);
      }
      yield path;
    }

    bool conflictsWithReservedFolder(String target) =>
        prefixes(target).any(reservedFilePaths.contains);
    bool conflictsWithReservedFile(String target) =>
        prefixes(target).any(reservedFilePaths.contains) ||
        reservedFilePrefixes.contains(_key(target)) ||
        reservedFolderPrefixes.contains(_key(target));

    final sourceFolders = <String>{...folders};
    for (final entry in entries) {
      var path = '';
      for (final segment
          in entry.folder.split('/').where((part) => part.isNotEmpty)) {
        path = path.isEmpty ? segment : '$path/$segment';
        sourceFolders.add(path);
      }
    }
    for (final folder in sourceFolders.toList()) {
      var path = '';
      for (final segment in folder.split('/')) {
        path = path.isEmpty ? segment : '$path/$segment';
        sourceFolders.add(path);
      }
    }
    for (final folder in sourceFolders) {
      _validateRelative(folder, allowEmpty: false);
    }

    // New names must never be another legacy key. Web cannot atomically roll
    // references back after a crash, so disjoint source and target namespaces
    // make a second startup unable to chain one mapping into the next.
    final reservedLegacyPaths = <String>{...sourceFolders};
    void reserveLegacyPath(String value) {
      final normalized = value.replaceAll('\\', '/');
      reservedLegacyPaths.add(
        normalized.startsWith('$root/')
            ? normalized.substring(root.length + 1)
            : normalized,
      );
    }

    for (final entry in entries) {
      reserveLegacyPath(entry.id);
      reserveLegacyPath(entry.legacyStoragePath);
      for (final alias in entry.legacyAliases) {
        reserveLegacyPath(alias);
      }
      if (entry.companionLegacyStoragePath != null) {
        reserveLegacyPath(entry.companionLegacyStoragePath!);
      }
      for (final alias in entry.companionLegacyAliases) {
        reserveLegacyPath(alias);
      }
    }

    final folderTargets = <String, String>{};
    final claimedFolders = <String, Set<String>>{'': <String>{}};
    final allocatedFolders = <String>{};
    final sortedFolders = sourceFolders.toList()
      ..sort((a, b) {
        final depth = a.split('/').length.compareTo(b.split('/').length);
        return depth != 0 ? depth : a.compareTo(b);
      });
    for (final source in sortedFolders) {
      final sourceParts = source.split('/');
      final sourceParent = sourceParts.length == 1
          ? ''
          : sourceParts.sublist(0, sourceParts.length - 1).join('/');
      final targetParent = folderTargets[sourceParent] ?? sourceParent;
      final claimed = claimedFolders.putIfAbsent(
        targetParent,
        () => <String>{},
      );
      final name = _allocate(
        sourceParts.last,
        claimed,
        folder: true,
        forbidden: (candidate) {
          final target =
              targetParent.isEmpty ? candidate : '$targetParent/$candidate';
          return (target != source && reservedLegacyPaths.contains(target)) ||
              conflictsWithReservedFolder(target);
        },
      );
      final allocatedTarget =
          targetParent.isEmpty ? name : '$targetParent/$name';
      final target =
          reservedFolderNamesByKey[_key(allocatedTarget)] ?? allocatedTarget;
      folderTargets[source] = target;
      allocatedFolders.add(target);
      claimedFolders.putIfAbsent(target, () => <String>{});
    }

    final claimedFiles = claimedFolders;
    for (final path in reservedFileTargets) {
      _validateRelative(path, allowEmpty: false);
      final parent = p.posix.dirname(path) == '.' ? '' : p.posix.dirname(path);
      claimedFiles.putIfAbsent(parent, () => <String>{}).add(
            _key(p.posix.basename(path)),
          );
    }
    final recordTargets = <String, String>{};
    final storageTargets = <String, List<String>>{};
    final planned = <PlannedDirectoryFile>[];
    for (final entry in entries) {
      final parent = entry.folder.isEmpty
          ? ''
          : (folderTargets[entry.folder] ?? entry.folder);
      final claimed = claimedFiles.putIfAbsent(parent, () => <String>{});
      final name = _allocate(
        entry.fileName,
        claimed,
        reserveCompanion: entry.hasCompanion,
        forbidden: (candidate) {
          final target = parent.isEmpty ? candidate : '$parent/$candidate';
          final companionTarget = '$target.txt';
          final ownSources = <String>{
            entry.id,
            entry.legacyStoragePath,
            ...entry.legacyAliases,
            if (entry.companionLegacyStoragePath != null)
              entry.companionLegacyStoragePath!,
            ...entry.companionLegacyAliases,
          }.map((value) {
            final normalized = value.replaceAll('\\', '/');
            return normalized.startsWith('$root/')
                ? normalized.substring(root.length + 1)
                : normalized;
          }).toSet();
          return (reservedLegacyPaths.contains(target) &&
                  !ownSources.contains(target)) ||
              (entry.hasCompanion &&
                  reservedLegacyPaths.contains(companionTarget) &&
                  !ownSources.contains(companionTarget)) ||
              conflictsWithReservedFile(target) ||
              (entry.hasCompanion &&
                  conflictsWithReservedFile(companionTarget));
        },
      );
      final target = parent.isEmpty ? name : '$parent/$name';
      final companion = entry.hasCompanion ? '$target.txt' : null;
      final item = PlannedDirectoryFile(
        source: entry,
        path: target,
        companionPath: companion,
      );
      planned.add(item);
      recordTargets[entry.id] = target;
      storageTargets.putIfAbsent(entry.legacyStoragePath, () => []).add(target);
      for (final alias in entry.legacyAliases) {
        storageTargets.putIfAbsent(alias, () => []).add(target);
      }
      if (entry.companionLegacyStoragePath != null && companion != null) {
        storageTargets
            .putIfAbsent(entry.companionLegacyStoragePath!, () => [])
            .add(companion);
      }
      if (companion != null) {
        for (final alias in entry.companionLegacyAliases) {
          storageTargets.putIfAbsent(alias, () => []).add(companion);
        }
      }
    }

    return DirectoryMigrationPlan._(
      root: root,
      files: List.unmodifiable(planned),
      folders: Set.unmodifiable(allocatedFolders),
      recordTargets: Map.unmodifiable(recordTargets),
      storageTargets: Map.unmodifiable({
        for (final item in storageTargets.entries)
          item.key: List<String>.unmodifiable(item.value),
      }),
      folderTargets: Map.unmodifiable(folderTargets),
    );
  }

  static void _validateRelative(String value, {required bool allowEmpty}) {
    if (value.isEmpty && allowEmpty) return;
    if (value.isEmpty || !DirectoryStore.isValidPath(value)) {
      throw ArgumentError.value(value, 'path');
    }
  }

  static String _key(String name) => directoryPathKey(unorm.nfc(name));

  static String _allocate(
    String requested,
    Set<String> claimed, {
    bool folder = false,
    bool reserveCompanion = false,
    bool Function(String candidate)? forbidden,
  }) {
    if (!_validName(requested)) throw ArgumentError.value(requested, 'name');
    final extension = folder ? '' : _extension(requested);
    final stem = extension.isEmpty
        ? requested
        : requested.substring(0, requested.length - extension.length);
    final bytes = utf8.encode(stem);
    String fit(String number) {
      final tail = '$number$extension';
      var end = (reserveCompanion ? 251 : 255) - utf8.encode(tail).length;
      // Never split a UTF-8 sequence to make room for a collision suffix.
      while (end > 0 && end < bytes.length && bytes[end] & 0xc0 == 0x80) {
        end--;
      }
      if (end <= 0) throw ArgumentError.value(requested, 'name');
      final prefix =
          end >= bytes.length ? stem : utf8.decode(bytes.sublist(0, end));
      final candidate = '${tail.isEmpty ? prefix.trimRight() : prefix}$tail';
      if (!DirectoryStore.isValidPath(candidate)) {
        throw ArgumentError.value(requested, 'name');
      }
      return candidate;
    }

    var candidate = fit('');
    var suffix = 2;
    while (claimed.contains(_key(candidate)) ||
        (reserveCompanion && claimed.contains(_key('$candidate.txt'))) ||
        (forbidden?.call(candidate) ?? false)) {
      candidate = fit(' ($suffix)');
      suffix++;
      if (suffix > 100000) throw StateError('Unable to allocate unique name');
    }
    claimed.add(_key(candidate));
    if (reserveCompanion) claimed.add(_key('$candidate.txt'));
    return candidate;
  }

  static String _extension(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? '' : name.substring(dot);
  }

  static bool _validName(String name) =>
      FolderPathUtils.validateEntryName(name, maxLength: name.length) == null &&
      utf8.decode(utf8.encode(name)) == name;
}

/// Writes and verifies a plan into a task-owned staging store. It is safe to
/// resume: already-correct staged files are reused, and partial files are
/// replaced before the caller publishes the completed tree.
abstract final class DirectoryMigrationStager {
  static Future<void> stage(
    DirectoryMigrationPlan plan,
    DirectoryStore staging,
  ) async {
    if (plan.root != staging.root) {
      throw ArgumentError('Plan and staging store roots differ');
    }
    final folders = plan.folders.toList()
      ..sort((a, b) {
        final depth = a.split('/').length.compareTo(b.split('/').length);
        return depth != 0 ? depth : a.compareTo(b);
      });
    for (final folder in folders) {
      final present = await staging.list(
        folder.contains('/')
            ? folder.substring(0, folder.lastIndexOf('/'))
            : '',
      );
      if (!present.any((entry) => entry.path == folder && entry.isFolder)) {
        await staging.createFolder(folder, exact: true);
      }
    }
    final expectedPaths = <String>{};
    for (final file in plan.files) {
      await writeAndVerify(staging, file.path, await file.source.readBytes());
      expectedPaths.add(file.path);
      final companion = file.companionPath;
      final bytes = await file.source.readCompanionBytes();
      if (companion != null && bytes != null) {
        await writeAndVerify(staging, companion, bytes);
        expectedPaths.add(companion);
      }
    }
    final actual = await staging.scanFiles();
    actual.remove(_stagingOwner);
    if (actual.length != expectedPaths.length ||
        !actual.keys.toSet().containsAll(expectedPaths)) {
      throw StateError('Staged directory contents do not match the plan');
    }
    for (final folder in plan.folders) {
      await staging.list(folder);
    }
  }

  static Future<void> writeAndVerify(
    DirectoryStore store,
    String path,
    Uint8List bytes, {
    bool allowReplaceDifferent = true,
  }) async {
    try {
      if (_sameBytes(await store.read(path), bytes)) return;
      if (!allowReplaceDifferent) throw DirectoryConflict(path);
      await store.write(path, bytes, replace: true, exact: true);
    } on DirectoryEntryUnavailable {
      await store.write(path, bytes, exact: true);
    }
    if (!_sameBytes(await store.read(path), bytes)) {
      throw StateError('Staged file failed verification: $path');
    }
  }

  static bool _sameBytes(Uint8List left, Uint8List right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}

/// Publishes fully staged roots only after callers have durably rewritten all
/// references. Native rollback is run before normal startup reads on every
/// launch; Web keeps its source store intact and retries idempotent writes.
abstract final class DirectoryCutoverCoordinator {
  static const _marker = '.stroom-directory-cutover-v1.json';
  static const _journal = '.stroom-directory-cutover-journal.json';
  static const _webJournal = '__stroom_directory_cutover_references_v1__';
  static const _webMarker = '__stroom_directory_cutover_v1__';

  static Future<bool> completed({String? documentsPath}) async {
    if (documentsPath == null) {
      final marker = await WebFileStore.read(_webMarker);
      final done = marker != null && marker.length == 1 && marker.single == 1;
      final journal = await WebFileStore.read(_webJournal);
      if (journal != null) {
        // Restore the original display-name sources before rebuilding plans.
        // Keep the journal until every restore succeeds, even across crashes.
        if (!done) {
          final original = jsonDecode(utf8.decode(journal)) as Map;
          for (final task in DirectoryReferenceMigration._taskFiles) {
            final value = original[task.path] as String?;
            if (value != null) {
              await WebFileStore.write(task.path, base64Decode(value));
            }
          }
          final conversations = original['conversations'] as String?;
          if (conversations != null &&
              !await (await SharedPreferences.getInstance())
                  .setString('conversations', conversations)) {
            throw StateError('Could not restore conversation references');
          }
        }
        await WebFileStore.delete(_webJournal);
      }
      return done;
    }
    final file = File(p.join(documentsPath, _marker));
    if (!await file.exists()) return false;
    final value = jsonDecode(await file.readAsString());
    if (value is! Map || value['version'] != 1 || value['roots'] is! List) {
      throw const FormatException(
        'Invalid directory cutover completion marker',
      );
    }
    final staging = value['staging'];
    if (staging is Map) {
      for (final entry in staging.entries) {
        if (entry.key is! String || entry.value is! String) continue;
        final root = entry.key as String;
        if (!const {
          'pictures',
          'videos',
          'texts',
          'tts_audio',
          'attachments',
        }.contains(root)) {
          continue;
        }
        final owner = File(p.join(documentsPath, root, _stagingOwner));
        if (await owner.exists() &&
            await owner.readAsString() == '$root\n${entry.value}') {
          await owner.delete();
        }
      }
    }
    return true;
  }

  /// Read-only check used when Web Locks is unavailable. Startup may proceed
  /// without a cross-tab lock only after the cutover marker is durable and no
  /// reference journal remains to replay.
  static Future<bool> hasPendingWebCutover() async {
    final marker = await WebFileStore.read(_webMarker);
    final journal = await WebFileStore.read(_webJournal);
    return marker == null ||
        marker.length != 1 ||
        marker.single != 1 ||
        journal != null;
  }

  static Future<void> migrateNative({
    required String documentsPath,
    required Map<String, DirectoryMigrationPlan> plans,
    required Future<void> Function(
      Map<String, DirectoryMigrationPlan> plans,
      String recoveryPath,
    ) rewriteReferences,
  }) async {
    if (await completed(documentsPath: documentsPath)) return;
    final requiredBytes = plans.values.fold<int>(
      0,
      (sum, plan) => sum + plan.totalBytes,
    );
    final availableBytes = free_space.getFreeDiskSpaceBytes(documentsPath);
    if (availableBytes != null && availableBytes < requiredBytes) {
      throw DirectoryMigrationInsufficientSpace(
        requiredBytes: requiredBytes,
        availableBytes: availableBytes,
      );
    }
    var stagingSuffix = DateTime.now().microsecondsSinceEpoch;
    Map<String, String> stagingNames() => {
          for (final root in plans.keys)
            root: '.stroom-tmp-migration-v1-$stagingSuffix-$root',
        };
    var selectedStagingNames = stagingNames();
    while (selectedStagingNames.values.any(
      (name) => Directory(p.join(documentsPath, name)).existsSync(),
    )) {
      stagingSuffix++;
      selectedStagingNames = stagingNames();
    }
    final recoveryName =
        '.stroom-recovery-directory-cutover-v1-${DateTime.now().microsecondsSinceEpoch}';
    final recovery = Directory(p.join(documentsPath, recoveryName));
    await recovery.create(recursive: true);
    final roots = <String, bool>{};
    for (final root in plans.keys) {
      final live = Directory(p.join(documentsPath, root));
      final type = await FileSystemEntity.type(live.path, followLinks: false);
      if (type == FileSystemEntityType.link ||
          (type != FileSystemEntityType.notFound &&
              type != FileSystemEntityType.directory)) {
        throw StateError('Unsafe directory root: ${live.path}');
      }
      roots[root] = type == FileSystemEntityType.directory;
    }
    await _writeJson(File(p.join(documentsPath, _journal)), {
      'recovery': recoveryName,
      'staging': selectedStagingNames,
      'roots': roots,
      'phase': 'rewriting_references',
    });

    // Persist journal ownership before writing payloads so a crash during
    // staging is recoverable without touching unrelated directories.
    for (final entry in plans.entries) {
      final stagingName = selectedStagingNames[entry.key]!;
      final stagingPath = p.join(documentsPath, stagingName);
      await Directory(stagingPath).create(recursive: true);
      await File(p.join(stagingPath, _stagingOwner))
          .writeAsString('${entry.key}\n$stagingName', flush: true);
      await DirectoryMigrationStager.stage(
        entry.value,
        DirectoryStore.nativeStaging(
          entry.key,
          documentsPath: documentsPath,
          stagingName: stagingName,
        ),
      );
    }

    await rewriteReferences(plans, recovery.path);
    await _writeJson(File(p.join(documentsPath, _journal)), {
      'recovery': recoveryName,
      'staging': selectedStagingNames,
      'roots': roots,
      'phase': 'publishing',
    });

    for (final root in plans.keys) {
      final live = Directory(p.join(documentsPath, root));
      final backup = Directory(p.join(recovery.path, root));
      final staging = Directory(
        p.join(documentsPath, selectedStagingNames[root]!),
      );
      if (roots[root] == true) await live.rename(backup.path);
      final owner = File(p.join(staging.path, _stagingOwner));
      if (!await owner.exists() ||
          await owner.readAsString() !=
              '$root\n${selectedStagingNames[root]}') {
        throw StateError('Migration staging ownership check failed: $root');
      }
      await staging.rename(live.path);
    }
    await _writeJson(File(p.join(documentsPath, _marker)), {
      'version': 1,
      'roots': plans.keys.toList()..sort(),
      'staging': selectedStagingNames,
    });
    await completed(documentsPath: documentsPath);
    await _writeJson(File(p.join(documentsPath, _journal)), {
      'recovery': recoveryName,
      'staging': selectedStagingNames,
      'roots': roots,
      'phase': 'committed',
    });
  }

  static Future<void> migrateWeb({
    required Map<String, DirectoryMigrationPlan> plans,
    required Future<void> Function(
      Map<String, DirectoryMigrationPlan> plans,
      String? recoveryPath,
    ) rewriteReferences,
  }) async {
    if (await completed()) return;
    await idbFactoryBrowser.deleteDatabase('stroom_directories_migration');
    for (final entry in plans.entries) {
      await DirectoryMigrationStager.stage(
        entry.value,
        DirectoryStore.web(
          entry.key,
          databaseName: 'stroom_directories_migration',
        ),
      );
    }
    final original = <String, String?>{
      'conversations':
          (await SharedPreferences.getInstance()).getString('conversations'),
    };
    for (final task in DirectoryReferenceMigration._taskFiles) {
      final bytes = await WebFileStore.read(task.path);
      if (bytes != null) original[task.path] = base64Encode(bytes);
    }
    await WebFileStore.write(_webJournal, utf8.encode(jsonEncode(original)));
    await rewriteReferences(plans, null);
    for (final entry in plans.entries) {
      final staged = DirectoryStore.web(
        entry.key,
        databaseName: 'stroom_directories_migration',
      );
      final live = DirectoryStore.web(entry.key);
      final folders = entry.value.folders.toList()
        ..sort((a, b) => a.split('/').length.compareTo(b.split('/').length));
      for (final folder in folders) {
        final parent = folder.contains('/')
            ? folder.substring(0, folder.lastIndexOf('/'))
            : '';
        final current = await live.list(parent);
        if (!current.any((item) => item.path == folder && item.isFolder)) {
          await live.createFolder(folder, exact: true);
        }
      }
      for (final file in entry.value.files) {
        await DirectoryMigrationStager.writeAndVerify(
          live,
          file.path,
          await staged.read(file.path),
          allowReplaceDifferent: false,
        );
        if (file.companionPath != null) {
          await DirectoryMigrationStager.writeAndVerify(
            live,
            file.companionPath!,
            await staged.read(file.companionPath!),
            allowReplaceDifferent: false,
          );
        }
      }
    }
    // Publish completion only after temporary payloads are gone. If deletion
    // fails, a later startup can safely rebuild staging and replay the copy.
    await idbFactoryBrowser.deleteDatabase('stroom_directories_migration');
    await WebFileStore.write(_webMarker, Uint8List.fromList([1]));
    await WebFileStore.delete(_webJournal);
  }

  /// Roll back an interrupted native publication before startup opens legacy
  /// manifests. The journal names only paths owned by this migration.
  static Future<void> recoverInterruptedNative(String documentsPath) async {
    if (await completed(documentsPath: documentsPath)) return;
    final journalFile = File(p.join(documentsPath, _journal));
    if (!await journalFile.exists()) return;
    final decoded = jsonDecode(await journalFile.readAsString());
    if (decoded is! Map || decoded['roots'] is! Map) {
      throw const FormatException('Invalid directory migration journal');
    }
    final recoveryName = decoded['recovery'];
    final roots = decoded['roots'] as Map;
    final staging = decoded['staging'] as Map? ?? const {};
    if (recoveryName is! String ||
        !RegExp(r'^\.stroom-recovery-directory-cutover-v1-[0-9]+$')
            .hasMatch(recoveryName) ||
        p.basename(recoveryName) != recoveryName) {
      throw const FormatException('Invalid directory migration recovery path');
    }
    final normalizedDocuments = p.normalize(p.absolute(documentsPath));
    final normalizedRecovery = p.normalize(
      p.join(normalizedDocuments, recoveryName),
    );
    if (!p.isWithin(normalizedDocuments, normalizedRecovery)) {
      throw const FormatException(
        'Directory migration recovery path escapes root',
      );
    }
    for (final entry in staging.entries) {
      if (entry.key is! String ||
          entry.value is! String ||
          !const {
            'pictures',
            'videos',
            'texts',
            'tts_audio',
            'attachments',
          }.contains(entry.key) ||
          !RegExp(
            r'^\.stroom-tmp-migration-v1-[0-9]+-(pictures|videos|texts|tts_audio|attachments)$',
          ).hasMatch(entry.value as String)) {
        throw const FormatException('Invalid directory migration staging path');
      }
    }
    final recovery = Directory(normalizedRecovery);
    await DirectoryReferenceMigration.restoreNative(
      documentsPath,
      recovery.path,
    );
    for (final entry in roots.entries) {
      final root = entry.key;
      if (root is! String ||
          !const {
            'pictures',
            'videos',
            'texts',
            'tts_audio',
            'attachments',
          }.contains(root) ||
          entry.value is! bool) {
        throw const FormatException('Invalid directory migration root');
      }
      final live = Directory(p.join(documentsPath, root));
      final backup = Directory(p.join(recovery.path, root));
      if (await backup.exists()) {
        if (await live.exists()) {
          final owner = File(p.join(live.path, _stagingOwner));
          if (staging[root] is! String ||
              !await owner.exists() ||
              await owner.readAsString() != '$root\n${staging[root]}') {
            throw StateError(
              'Cannot verify ownership of interrupted live directory: $root',
            );
          }
          await live.delete(recursive: true);
        }
        await backup.rename(live.path);
      } else if (entry.value == false &&
          staging[root] is String &&
          !await Directory(p.join(documentsPath, staging[root] as String))
              .exists() &&
          await live.exists()) {
        final owner = File(p.join(live.path, _stagingOwner));
        if (staging[root] is! String ||
            !await owner.exists() ||
            await owner.readAsString() != '$root\n${staging[root]}') {
          throw StateError(
            'Cannot verify ownership of interrupted live directory: $root',
          );
        }
        await live.delete(recursive: true);
      }
    }
    for (final entry in staging.entries) {
      if (entry.value is! String ||
          !(entry.value as String).startsWith('.stroom-tmp-migration-v1-') ||
          (entry.value as String).contains('/') ||
          (entry.value as String).contains('\\')) {
        throw const FormatException('Invalid directory migration staging path');
      }
      final stagingDirectory = Directory(
        p.join(documentsPath, entry.value as String),
      );
      if (await stagingDirectory.exists()) {
        final owner = File(p.join(stagingDirectory.path, _stagingOwner));
        final children =
            await stagingDirectory.list(followLinks: false).toList();
        if (await owner.exists()) {
          final ownerText = await owner.readAsString();
          final expected = '${entry.key}\n${entry.value}';
          if (ownerText != expected &&
              !(children.length == 1 && expected.startsWith(ownerText))) {
            throw const FormatException(
              'Directory migration staging ownership cannot be verified',
            );
          }
        } else if (children.isNotEmpty) {
          throw const FormatException(
            'Directory migration staging ownership cannot be verified',
          );
        }
        await stagingDirectory.delete(recursive: true);
      }
    }
    await journalFile.delete();
  }

  static Future<void> _writeJson(File file, Map<String, Object?> value) async {
    await AtomicFile.writeString(file, jsonEncode(value));
  }
}

/// Rewrites only persisted schema fields that identify files or folders.
/// Each JSON file is replaced atomically on native storage; Web writes one
/// complete IndexedDB value. Reapplying the same mappings is idempotent.
abstract final class DirectoryReferenceMigration {
  static const _taskFiles = <({String path, String kind})>[
    (path: 'synthesis/tasks.json', kind: 'synthesis'),
    (path: 'background/tasks.json', kind: 'background'),
    (path: 'catcatch/tasks.json', kind: 'catcatch'),
    (path: 'task_flows/flows.json', kind: 'flow'),
    (path: 'task_flows/executions.json', kind: 'execution'),
  ];

  static Future<void> rewriteAll(
    Map<String, DirectoryMigrationPlan> plans, {
    String? documentsPath,
    String? recoveryPath,
  }) async {
    if (documentsPath != null) {
      if (recoveryPath == null) {
        throw ArgumentError(
          'Native reference rewrites require recovery storage',
        );
      }
      await _backupNativeReferences(documentsPath, recoveryPath);
    }
    final mappings = [
      for (final plan in plans.values) ...plan.referenceMappings,
    ];
    await rewriteMappings(mappings, documentsPath: documentsPath);
  }

  static Future<void> rewriteMappings(
    List<DirectoryReferenceMapping> mappings, {
    String? documentsPath,
  }) async {
    if (mappings.isEmpty) return;
    final references = TaskReferences.indexed([
      for (final mapping in mappings)
        TaskReferences(mapping.root, mapping.from, mapping.to,
            documentsPath: documentsPath,
            attachmentSource: mapping.attachmentSource,
            destinationRoot: mapping.destinationRoot,
            isFolder: mapping.isFolder,
            isRecordId: mapping.isRecordId),
    ], documentsPath: documentsPath);
    for (final taskFile in _taskFiles) {
      await _rewriteFile(
        taskFile.path,
        taskFile.kind,
        references,
        documentsPath: documentsPath,
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('conversations');
    if (raw == null || raw.isEmpty) return;
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('Invalid conversations');
    var changed = false;
    for (final conversation in decoded) {
      if (conversation is! Map) {
        throw const FormatException('Invalid conversation');
      }
      changed |= references.conversation(conversation);
    }
    if (changed &&
        !await prefs.setString('conversations', jsonEncode(decoded))) {
      throw StateError('Could not persist migrated conversation references');
    }
  }

  static Future<void> backupReferences(
    String documentsPath,
    String recoveryPath,
  ) =>
      _backupNativeReferences(documentsPath, recoveryPath);

  static Future<void> _backupNativeReferences(
    String documentsPath,
    String recoveryPath,
  ) async {
    final refs = Directory(p.join(recoveryPath, 'references'));
    await refs.create(recursive: true);
    for (final taskFile in _taskFiles) {
      final source = File(p.join(documentsPath, taskFile.path));
      if (!await source.exists()) continue;
      final backup = File(p.join(refs.path, taskFile.path));
      await backup.parent.create(recursive: true);
      await AtomicFile.writeBytes(backup, await source.readAsBytes());
    }
    final prefs = await SharedPreferences.getInstance();
    final conversations = prefs.getString('conversations');
    if (conversations != null) {
      await AtomicFile.writeString(
        File(p.join(refs.path, 'conversations.json')),
        conversations,
      );
    }
  }

  static Future<void> restoreNative(
    String documentsPath,
    String recoveryPath,
  ) async {
    final refs = Directory(p.join(recoveryPath, 'references'));
    if (!await refs.exists()) return;
    for (final taskFile in _taskFiles) {
      final backup = File(p.join(refs.path, taskFile.path));
      if (!await backup.exists()) continue;
      await AtomicFile.writeBytes(
        File(p.join(documentsPath, taskFile.path)),
        await backup.readAsBytes(),
      );
    }
    final conversations = File(p.join(refs.path, 'conversations.json'));
    if (await conversations.exists()) {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(
        'conversations',
        await conversations.readAsString(),
      )) {
        throw StateError('Could not restore conversation references');
      }
    }
  }

  static Future<void> _rewriteFile(
    String path,
    String kind,
    TaskReferences references, {
    String? documentsPath,
  }) async {
    final String? source;
    late final File file;
    if (documentsPath == null) {
      final bytes = await WebFileStore.read(path);
      source = bytes == null ? null : utf8.decode(bytes);
    } else {
      file = File(p.join(documentsPath, path));
      source = await file.exists() ? await file.readAsString() : null;
    }
    if (source == null) return;
    final decoded = jsonDecode(source);
    if (decoded is! List) {
      throw FormatException('Invalid persisted rows in $path');
    }
    var changed = false;
    for (final row in decoded) {
      if (row is! Map) throw FormatException('Invalid persisted row in $path');
      changed |= switch (kind) {
        'synthesis' => references.synthesis(row),
        'background' => references.background(row),
        'catcatch' => references.catcatch(row),
        'flow' => references.flow(row),
        'execution' => references.execution(row),
        _ => false,
      };
    }
    if (!changed) return;
    final contents = jsonEncode(decoded);
    if (documentsPath == null) {
      await WebFileStore.write(
        path,
        Uint8List.fromList(utf8.encode(contents)),
      );
    } else {
      await AtomicFile.writeString(file, contents);
    }
  }
}

class DirectoryMigrationMissingFile implements Exception {
  const DirectoryMigrationMissingFile(this.root, this.path);
  final String root;
  final String path;
  @override
  String toString() => 'Legacy file is missing: $root/$path';
}

class DirectoryMigrationInsufficientSpace implements Exception {
  const DirectoryMigrationInsufficientSpace({
    required this.requiredBytes,
    required this.availableBytes,
  });

  final int requiredBytes;
  final int availableBytes;

  @override
  String toString() =>
      'Directory migration needs $requiredBytes bytes but only '
      '$availableBytes bytes are available. Free space and restart Stroom.';
}

/// Reads every legacy manifest and its current bytes before any cutover write.
/// A missing record payload aborts the plan instead of publishing a partial set.
abstract final class LegacyDirectoryPlans {
  static Future<Map<String, DirectoryMigrationPlan>> readAll() async {
    if (DirectoryMode.enabled) {
      throw StateError('Legacy directory plans must be read before cutover');
    }
    final result = <String, DirectoryMigrationPlan>{};
    final pictures = await LegacyDirectoryReader.images();
    result['pictures'] = DirectoryMigrationPlan.build(
      root: 'pictures',
      folders: await LegacyDirectoryReader.imageFolders(),
      files: [
        for (final record in pictures)
          await _file(
            root: 'pictures',
            id: record.id,
            folder: record.folder,
            name: record.name,
            format: record.format,
            storagePath: record.legacyStorageFileName,
            size: record.size,
            read: (path) => LegacyDirectoryReader.read('pictures', path),
          ),
      ],
    );
    result['pictures'] = await _includeUnindexedFiles(
      'pictures',
      result['pictures']!,
    );
    final videos = await LegacyDirectoryReader.videos();
    result['videos'] = DirectoryMigrationPlan.build(
      root: 'videos',
      folders: await LegacyDirectoryReader.videoFolders(),
      files: [
        for (final record in videos)
          await _file(
            root: 'videos',
            id: record.id,
            folder: record.folder,
            name: record.name,
            format: record.format,
            storagePath: record.legacyStorageFileName,
            size: record.size,
            read: (path) => LegacyDirectoryReader.read('videos', path),
          ),
      ],
    );
    result['videos'] = await _includeUnindexedFiles(
      'videos',
      result['videos']!,
    );
    final texts = await LegacyDirectoryReader.texts();
    result['texts'] = DirectoryMigrationPlan.build(
      root: 'texts',
      folders: await LegacyDirectoryReader.textFolders(),
      files: [
        for (final record in texts)
          await _file(
            root: 'texts',
            id: record.id,
            folder: record.folder,
            name: record.name,
            format: record.format,
            storagePath: record.legacyStorageFileName,
            size: record.size,
            read: (path) => LegacyDirectoryReader.read('texts', path),
          ),
      ],
    );
    result['texts'] = await _includeUnindexedFiles('texts', result['texts']!);
    final audio = await LegacyDirectoryReader.audio();
    result['tts_audio'] = DirectoryMigrationPlan.build(
      root: 'tts_audio',
      folders: await LegacyDirectoryReader.audioFolders(),
      files: [
        for (final record in audio)
          await _file(
            root: 'tts_audio',
            id: record.id,
            folder: record.folder,
            name: record.name,
            format: record.format,
            storagePath: record.legacyStorageFileName,
            size: record.size,
            read: (path) => LegacyDirectoryReader.read('tts_audio', path),
            companionPath: record.legacyTextStoragePath,
            companionFallback: record.sourceText,
            companionLegacyStoragePath: record.legacyTextStoragePath,
          ),
      ],
    );
    result['tts_audio'] = await _includeUnindexedFiles(
      'tts_audio',
      result['tts_audio']!,
    );
    result['attachments'] = await readAttachments(
        documentsPath: kIsWeb ? null : await AppStorage.directory);
    return Map.unmodifiable(result);
  }

  static Future<DirectoryMigrationPlan> readAttachments(
      {String? documentsPath}) async {
    final names = await _attachmentNames(documentsPath);
    final files = documentsPath == null
        ? await _readWebAttachments(names)
        : await _readNativeAttachments(documentsPath, names);
    final present = {for (final file in files) file.legacyStoragePath};
    return DirectoryMigrationPlan.build(
      root: 'attachments',
      files: files,
      reservedFileTargets: [
        for (final key in names.keys)
          if (key.startsWith('attachments/') &&
              !present.contains(key) &&
              DirectoryStore.isValidPath(key.substring('attachments/'.length)))
            key.substring('attachments/'.length),
      ],
    );
  }

  static Future<DirectoryMigrationPlan> _includeUnindexedFiles(
    String root,
    DirectoryMigrationPlan plan,
  ) async {
    final indexed = <String>{};
    for (final file in plan.files) {
      final prefix = '$root/';
      if (file.source.legacyStoragePath.startsWith(prefix)) {
        final name = file.source.legacyStoragePath.substring(prefix.length);
        indexed.add(name);
        indexed.addAll(DirectoryMigrationPlan.legacyPreviews(
          root,
          p.posix.withoutExtension(name),
        ));
      }
      if (file.source.companionLegacyStoragePath?.startsWith(prefix) == true) {
        indexed.add(
          file.source.companionLegacyStoragePath!.substring(prefix.length),
        );
      }
    }
    final extras = <LegacyDirectoryFile>[];
    if (kIsWeb) {
      for (final key in await WebFileStore.keysWithPrefix('$root/')) {
        final relative = key.substring(root.length + 1);
        if (indexed.contains(relative)) continue;
        extras.add(
          LegacyDirectoryFile(
            id: 'unindexed:$relative',
            folder: p.posix.dirname(relative) == '.'
                ? ''
                : p.posix.dirname(relative),
            fileName: p.posix.basename(relative),
            legacyStoragePath: key,
            loadBytes: () async {
              final bytes = await WebFileStore.read(key);
              if (bytes == null) {
                throw DirectoryMigrationMissingFile(root, relative);
              }
              return bytes;
            },
          ),
        );
      }
    } else {
      final documents = await AppStorage.directory;
      final store = DirectoryStore.native(root, documentsPath: documents);
      for (final entry in (await store.scanFiles()).entries) {
        final relative = entry.key;
        if (indexed.contains(relative)) continue;
        extras.add(
          LegacyDirectoryFile(
            id: 'unindexed:$relative',
            folder: p.posix.dirname(relative) == '.'
                ? ''
                : p.posix.dirname(relative),
            fileName: p.posix.basename(relative),
            legacyStoragePath: '$root/$relative',
            byteLength: entry.value.size,
            loadBytes: () => store.read(relative),
          ),
        );
      }
    }
    if (extras.isEmpty) return plan;
    return DirectoryMigrationPlan.build(
      root: root,
      folders: plan.folders,
      files: [for (final file in plan.files) file.source, ...extras],
    );
  }

  static Future<List<LegacyDirectoryFile>> _readNativeAttachments(
    String documentsPath,
    Map<String, String> names,
  ) async {
    final root = Directory(p.join(documentsPath, 'attachments'));
    if (!await root.exists()) return const [];
    final result = <LegacyDirectoryFile>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is Link) {
        throw StateError(
          'Cannot safely migrate attachment link: ${entity.path}',
        );
      }
      if (entity is! File) continue;
      final relative =
          p.relative(entity.path, from: root.path).split(p.separator).join('/');
      final key = 'attachments/$relative';
      final stat = await entity.stat();
      final basename = p.posix.basename(relative);
      final preferred = names[key] ?? names['temp_edited/$basename'];
      result.add(
        LegacyDirectoryFile(
          id: key,
          folder:
              p.posix.dirname(relative) == '.' ? '' : p.posix.dirname(relative),
          fileName: _attachmentFileName(preferred, basename),
          legacyStoragePath: key,
          legacyAliases:
              relative.contains('/') ? const [] : ['temp_edited/$relative'],
          byteLength: stat.size,
          loadBytes: entity.readAsBytes,
        ),
      );
    }
    return result;
  }

  static Future<List<LegacyDirectoryFile>> _readWebAttachments(
      Map<String, String> names) async {
    final keys = [
      ...await WebFileStore.keysWithPrefix('attachments/'),
      ...await WebFileStore.keysWithPrefix('temp_edited/'),
    ]..sort();
    final result = <LegacyDirectoryFile>[];
    for (final key in keys) {
      final basename = p.posix.basename(key);
      result.add(
        LegacyDirectoryFile(
          id: key,
          folder: '',
          fileName: _attachmentFileName(names[key], basename),
          legacyStoragePath: key,
          loadBytes: () async {
            final bytes = await WebFileStore.read(key);
            if (bytes == null) {
              throw DirectoryMigrationMissingFile('attachments', key);
            }
            return bytes;
          },
        ),
      );
    }
    return result;
  }

  static String _attachmentFileName(String? preferred, String storedName) {
    final extension = p.posix.extension(storedName);
    if (preferred == null || preferred.isEmpty) return storedName;
    final name = p.posix.basename(preferred.replaceAll('\\', '/'));
    if (name.isEmpty) return storedName;
    return p.posix.extension(name).isEmpty && extension.isNotEmpty
        ? '$name$extension'
        : name;
  }

  static Future<Map<String, String>> _attachmentNames(
    String? documentsPath,
  ) async {
    final prefix = documentsPath == null
        ? null
        : '${p.normalize(documentsPath).replaceAll('\\', '/')}/';
    final raw = (await SharedPreferences.getInstance()).getString(
      'conversations',
    );
    if (raw == null || raw.isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('Invalid conversations');
    final names = <String, String>{};
    void collect(Object? items) {
      if (items == null) return;
      if (items is! List) throw const FormatException('Invalid attachments');
      for (final item in items) {
        if (item is! Map) throw const FormatException('Invalid attachment');
        final name = item['fileName'];
        for (final key in const ['storagePath', 'thumbnailPath']) {
          final path = item[key];
          if (path is String) {
            final normalized = path.replaceAll('\\', '/');
            final canonical = prefix != null && normalized.startsWith(prefix)
                ? normalized.substring(prefix.length)
                : normalized;
            if (names[canonical]?.isNotEmpty != true) {
              names[canonical] = name is String ? name : '';
            }
          }
        }
      }
    }

    for (final conversation in decoded) {
      if (conversation is! Map) {
        throw const FormatException('Invalid conversation');
      }
      for (final message in (conversation['messages'] as List? ?? const [])) {
        if (message is! Map) throw const FormatException('Invalid message');
        collect(message['attachments']);
      }
      collect(conversation['draftAttachments']);
    }
    return names;
  }

  static Future<LegacyDirectoryFile> _file({
    required String root,
    required String id,
    required String folder,
    required String name,
    required String format,
    required String storagePath,
    required int size,
    required Future<Uint8List?> Function(String) read,
    String? companionPath,
    String? companionFallback,
    String? companionLegacyStoragePath,
  }) async {
    final fallbackCompanion =
        companionFallback == null || companionFallback.isEmpty
            ? null
            : Uint8List.fromList(utf8.encode(companionFallback));
    final probedCompanion =
        companionPath == null ? null : await read(companionPath);
    final companionAvailable =
        fallbackCompanion != null || probedCompanion != null;
    return LegacyDirectoryFile(
      id: id,
      folder: folder,
      fileName: format.isEmpty ? name : '$name.$format',
      legacyStoragePath: '$root/$storagePath',
      companionLegacyStoragePath: companionLegacyStoragePath == null
          ? null
          : '$root/$companionLegacyStoragePath',
      companionAvailable: companionAvailable,
      companionByteLength:
          probedCompanion?.length ?? fallbackCompanion?.length ?? 0,
      byteLength: size,
      loadBytes: () async {
        final bytes = await read(storagePath);
        if (bytes == null) {
          throw DirectoryMigrationMissingFile(root, storagePath);
        }
        return bytes;
      },
      loadCompanionBytes: companionPath == null || !companionAvailable
          ? (fallbackCompanion == null ? null : () async => fallbackCompanion)
          : () async => await read(companionPath) ?? fallbackCompanion,
    );
  }
}
