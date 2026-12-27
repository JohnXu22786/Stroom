import 'dart:convert';
import 'dart:typed_data';

import '../utils/directory_store.dart';
import '../utils/directory_file_kind.dart';
import '../utils/folder_path_utils.dart';
import 'directory_cutover_migration.dart';

typedef UnifiedSourcePath = ({String root, String from});

class UnifiedDirectoryFile {
  const UnifiedDirectoryFile({
    required this.sourceRoot,
    required this.sourcePath,
    required this.path,
    required this.source,
    this.companionPath,
  });

  final String sourceRoot;
  final String sourcePath;
  final String path;
  final PlannedDirectoryFile source;
  final String? companionPath;
}

/// Deterministic mapping from the four v1 roots into the ordinary `files`
/// namespace. Each source root gets an independent physical folder tree.
class UnifiedDirectoryMigrationPlan {
  UnifiedDirectoryMigrationPlan._({
    required this.files,
    required this.folders,
    required this.targets,
    required this.ownedTargets,
    required this.displayTargets,
    required this.existing,
  });

  final List<UnifiedDirectoryFile> files;
  final Set<String> folders;

  /// Exact stored paths used by task and conversation references.
  final Map<UnifiedSourcePath, String> targets;

  /// Exact retry mappings whose destination ownership was recorded by an
  /// earlier cutover journal and revalidated against the current store.
  final Map<UnifiedSourcePath, String> ownedTargets;

  /// Display-path lookup retained for callers that plan from manifest rows.
  final Map<UnifiedSourcePath, String> displayTargets;
  final DirectoryStoreSnapshot existing;

  String? targetFor(String root, String from) =>
      targets[(root: root, from: from)] ??
      displayTargets[(root: root, from: from)];

  static Future<DirectoryStoreSnapshot> snapshot(DirectoryStore store) async {
    final files = <String>{};
    final folders = <String>{};
    final pending = <String>[''];
    while (pending.isNotEmpty) {
      final parent = pending.removeLast();
      for (final entry in await store.list(parent)) {
        if (entry.isFolder) {
          folders.add(entry.path);
          pending.add(entry.path);
        } else {
          files.add(entry.path);
        }
      }
    }
    return DirectoryStoreSnapshot(files: files, folders: folders);
  }

  /// Build from the ordinary v1 directory stores without consulting manifest
  /// indexes. Payload reads remain lazy until [UnifiedDirectoryMigrationStager]
  /// stages the completed plan.
  static Future<UnifiedDirectoryMigrationPlan> fromStores({
    required Map<String, DirectoryStore> sources,
    required DirectoryStore destination,
    Map<UnifiedSourcePath, String> retryTargets = const {},
  }) async {
    if (destination.root != 'files') {
      throw ArgumentError('Unified migration requires the files store');
    }
    final plans = <String, DirectoryMigrationPlan>{};
    for (final entry in sources.entries) {
      final root = entry.key;
      if (!const {'pictures', 'videos', 'texts', 'tts_audio'}.contains(root) ||
          entry.value.root != root) {
        throw ArgumentError('Invalid ordinary v1 source store: $root');
      }
      final store = entry.value;
      final scanned = await store.scanFiles();
      final folders = <String>{};
      final pending = <String>[''];
      while (pending.isNotEmpty) {
        final parent = pending.removeLast();
        for (final child in await store.list(parent)) {
          if (!child.isFolder) continue;
          folders.add(child.path);
          pending.add(child.path);
        }
      }
      final files = scanned.keys.toSet();
      final pairedSidecars = <String>{};
      final companionFor = <String, String>{};
      if (root == 'tts_audio') {
        final audioPaths = files.where(_isAudioPath).toList()..sort();
        final sidecars =
            files.where((path) => path.toLowerCase().endsWith('.txt')).toList()
              ..sort((a, b) {
                final aLowercase = a.endsWith('.txt');
                final bLowercase = b.endsWith('.txt');
                if (aLowercase != bLowercase) return aLowercase ? -1 : 1;
                return a.compareTo(b);
              });
        for (final sidecar in sidecars) {
          final audioStem = sidecar.substring(0, sidecar.length - 4);
          if (audioPaths.contains(audioStem) &&
              !companionFor.containsKey(audioStem)) {
            pairedSidecars.add(sidecar);
            companionFor[audioStem] = sidecar;
          }
        }
        for (final sidecar in sidecars) {
          if (pairedSidecars.contains(sidecar)) continue;
          final audioStem = sidecar.substring(0, sidecar.length - 4);
          final caseFoldedMatches = audioPaths
              .where(
                (candidate) =>
                    !companionFor.containsKey(candidate) &&
                    directoryPathKey(candidate) == directoryPathKey(audioStem),
              )
              .toList();
          if (caseFoldedMatches.length == 1) {
            pairedSidecars.add(sidecar);
            companionFor[caseFoldedMatches.single] = sidecar;
          }
        }
      }
      LegacyDirectoryFile legacyFile(String path) {
        final companion = companionFor[path];
        return LegacyDirectoryFile(
          id: path,
          folder: _parent(path),
          fileName: _name(path),
          legacyStoragePath: path,
          loadBytes: () => store.read(path),
          companionLegacyStoragePath: companion,
          loadCompanionBytes: companion == null
              ? null
              : () => store.read(companion),
          companionAvailable: companion != null,
        );
      }

      plans[root] = DirectoryMigrationPlan.build(
        root: root,
        folders: folders,
        files: [
          for (final path in files)
            if (!pairedSidecars.contains(path)) legacyFile(path),
        ],
      );
    }
    final plan = build(plans, existing: await snapshot(destination));
    return retryTargets.isEmpty
        ? plan
        : _applyRetryTargets(plan, destination, retryTargets);
  }

  static UnifiedDirectoryMigrationPlan build(
    Map<String, DirectoryMigrationPlan> sourcePlans, {
    DirectoryStoreSnapshot existing = const DirectoryStoreSnapshot(),
  }) {
    if (sourcePlans.keys.any(
      (root) =>
          !const {'pictures', 'videos', 'texts', 'tts_audio'}.contains(root),
    )) {
      throw ArgumentError('Unified migration accepts only media roots');
    }
    final roots = sourcePlans.keys.toList()
      ..sort((a, b) {
        if (a == 'tts_audio') return b == 'tts_audio' ? 0 : -1;
        if (b == 'tts_audio') return 1;
        return a.compareTo(b);
      });
    final claimedByParent = <String, Set<String>>{};
    void reserve(String path) {
      final parent = _parent(path);
      claimedByParent
          .putIfAbsent(parent, () => <String>{})
          .add(directoryPathKey(_name(path)));
    }

    for (final path in [...existing.files, ...existing.folders]) {
      reserve(path);
    }
    for (final path in existing.files) {
      if (_isAudioPath(path)) {
        final sidecar = '$path.txt';
        claimedByParent
            .putIfAbsent(_parent(sidecar), () => <String>{})
            .add(directoryPathKey(_name(sidecar)));
      }
    }

    final targets = <UnifiedSourcePath, String>{};
    final displayTargets = <UnifiedSourcePath, String>{};
    final outputFolders = <String>{};
    final outputFiles = <UnifiedDirectoryFile>[];

    for (final root in roots) {
      final sourcePlan = sourcePlans[root]!;
      if (sourcePlan.root != root) {
        throw ArgumentError('Plan root does not match map key: $root');
      }
      final mapped = <String, String>{};
      final orderedFolders = sourcePlan.folderTargets.entries.toList()
        ..sort((a, b) {
          final depth = a.value
              .split('/')
              .length
              .compareTo(b.value.split('/').length);
          return depth != 0 ? depth : a.key.compareTo(b.key);
        });
      for (final entry in orderedFolders) {
        final sourceFolder = entry.key;
        final plannedFolder = entry.value;
        final parent = _parent(plannedFolder);
        final targetParent = parent.isEmpty ? '' : mapped[parent];
        if (parent.isNotEmpty && targetParent == null) {
          throw StateError(
            'Missing parent migration mapping: $root/$plannedFolder',
          );
        }
        final target = _allocate(
          targetParent ?? '',
          _name(plannedFolder),
          claimedByParent,
          folder: true,
        );
        mapped[plannedFolder] = target;
        targets[(root: root, from: sourceFolder)] = target;
        displayTargets[(root: root, from: sourceFolder)] = target;
        displayTargets[(root: root, from: plannedFolder)] = target;
        outputFolders.add(target);
      }
      for (final item in sourcePlan.files) {
        final parent = _parent(item.path);
        final mappedParent = parent.isEmpty ? '' : mapped[parent];
        if (parent.isNotEmpty && mappedParent == null) {
          throw StateError(
            'Missing parent migration mapping: $root/${item.path}',
          );
        }
        final target = _allocate(
          mappedParent ?? '',
          _name(item.path),
          claimedByParent,
          reserveCompanion: root == 'tts_audio' && _isAudioPath(item.path),
        );
        final sourcePath = item.source.legacyStoragePath;
        targets[(root: root, from: sourcePath)] = target;
        displayTargets[(root: root, from: item.path)] = target;
        final companion = item.companionPath == null ? null : '$target.txt';
        if (companion != null) {
          final sourceCompanion =
              item.source.companionLegacyStoragePath ?? item.companionPath;
          targets[(root: root, from: sourceCompanion!)] = companion;
        }
        outputFiles.add(
          UnifiedDirectoryFile(
            sourceRoot: root,
            sourcePath: sourcePath,
            path: target,
            source: item,
            companionPath: companion,
          ),
        );
      }
    }
    return UnifiedDirectoryMigrationPlan._(
      files: List.unmodifiable(outputFiles),
      folders: Set.unmodifiable(outputFolders),
      targets: Map.unmodifiable(targets),
      ownedTargets: const {},
      displayTargets: Map.unmodifiable(displayTargets),
      existing: existing,
    );
  }
}

Future<UnifiedDirectoryMigrationPlan> _applyRetryTargets(
  UnifiedDirectoryMigrationPlan plan,
  DirectoryStore destination,
  Map<UnifiedSourcePath, String> retryTargets,
) async {
  final targets = Map<UnifiedSourcePath, String>.of(plan.targets);
  final displayTargets = Map<UnifiedSourcePath, String>.of(plan.displayTargets);
  final fileKeys = fileKeysOf(plan);
  final validFiles = <UnifiedSourcePath, String>{};
  final validCompanions = <UnifiedSourcePath, String>{};
  final ownedTargets = <UnifiedSourcePath, String>{};

  for (final file in plan.files) {
    final fileKey = (root: file.sourceRoot, from: file.sourcePath);
    final previous = retryTargets[fileKey];
    if (previous == null || !DirectoryStore.isValidPath(previous)) continue;
    if (!await _retryPathMatches(
      destination,
      plan.existing,
      previous,
      await file.source.source.readBytes(),
    )) {
      continue;
    }
    final sourceCompanion =
        file.source.source.companionLegacyStoragePath ??
        file.source.companionPath;
    String? validCompanion;
    if (file.companionPath != null && sourceCompanion != null) {
      final companionKey = (root: file.sourceRoot, from: sourceCompanion);
      final priorCompanion = retryTargets[companionKey];
      final companionBytes = await file.source.source.readCompanionBytes();
      if (companionBytes != null) {
        if (priorCompanion != null &&
            DirectoryStore.isValidPath(priorCompanion)) {
          if (await _retryPathMatches(
            destination,
            plan.existing,
            priorCompanion,
            companionBytes,
          )) {
            validCompanion = priorCompanion;
          } else {
            // Keep the verified primary in place; never allocate a second
            // audio family when its journaled sidecar slot became occupied.
            throw DirectoryConflict(priorCompanion);
          }
        } else if (priorCompanion == null) {
          // The primary may have been journaled before its sidecar write.
          // Reuse its expected sidecar slot only when it is still unoccupied;
          // any file already present at the retry snapshot is user data.
          final expectedCompanion = '$previous.txt';
          if (plan.existing.files.contains(expectedCompanion) ||
              plan.existing.folders.contains(expectedCompanion) ||
              !_noCaseVariantConflict(plan.existing, expectedCompanion)) {
            throw DirectoryConflict(expectedCompanion);
          }
          validCompanion = expectedCompanion;
        } else {
          throw DirectoryConflict(priorCompanion);
        }
      }
      if (validCompanion != null) {
        validCompanions[companionKey] = validCompanion;
      }
    }
    validFiles[fileKey] = previous;
    ownedTargets[fileKey] = previous;
    if (file.companionPath != null &&
        sourceCompanion != null &&
        validCompanions.containsKey((
          root: file.sourceRoot,
          from: sourceCompanion,
        ))) {
      ownedTargets[(root: file.sourceRoot, from: sourceCompanion)] =
          validCompanions[(root: file.sourceRoot, from: sourceCompanion)]!;
    }
  }

  final folderTargets = <UnifiedSourcePath, String>{};
  final claimedFolders = <String>{};
  final occupied = <String, Set<String>>{};
  for (final path in [...plan.existing.files, ...plan.existing.folders]) {
    occupied
        .putIfAbsent(_parent(path), () => <String>{})
        .add(directoryPathKey(_name(path)));
  }
  final folderEntries =
      plan.targets.entries
          .where((entry) => !fileKeys.contains(entry.key))
          .toList()
        ..sort((a, b) {
          final depth = a.key.from
              .split('/')
              .length
              .compareTo(b.key.from.split('/').length);
          return depth != 0 ? depth : a.key.from.compareTo(b.key.from);
        });
  for (final entry in folderEntries) {
    final parent = _parent(entry.key.from);
    final mappedParent = parent.isEmpty
        ? ''
        : folderTargets[(root: entry.key.root, from: parent)] ??
              _parent(entry.value);
    final previous = retryTargets[entry.key];
    var target = entry.value;
    if (previous != null &&
        DirectoryStore.isValidPath(previous) &&
        _parent(previous) == mappedParent &&
        _noCaseVariantConflict(plan.existing, previous) &&
        !claimedFolders.contains(directoryPathKey(previous)) &&
        (!plan.existing.folders.contains(previous) ||
            await destination.folderOwnershipToken(previous) != null) &&
        await _retryFolderMatches(
          plan,
          entry.key.root,
          entry.key.from,
          previous,
          retryTargets,
          validFiles,
          validCompanions,
        )) {
      target = previous;
      ownedTargets[entry.key] = previous;
    } else {
      target = _allocate(
        mappedParent,
        _name(entry.value),
        occupied,
        folder: true,
      );
    }
    claimedFolders.add(directoryPathKey(target));
    occupied
        .putIfAbsent(_parent(target), () => <String>{})
        .add(directoryPathKey(_name(target)));
    folderTargets[entry.key] = target;
    targets[entry.key] = target;
    displayTargets[entry.key] = target;
  }

  final files = <UnifiedDirectoryFile>[];
  final usedTargets = <String>{};
  for (final file in plan.files) {
    final parent = _parent(file.sourcePath);
    final targetParent = parent.isEmpty
        ? ''
        : folderTargets[(root: file.sourceRoot, from: parent)] ??
              _parent(file.path);
    final previous = validFiles[(root: file.sourceRoot, from: file.sourcePath)];
    final retryTarget =
        previous != null &&
            _parent(previous) == targetParent &&
            usedTargets.add(directoryPathKey(previous))
        ? previous
        : null;
    final parentChanged = targetParent != _parent(file.path);
    final target =
        retryTarget ??
        (parentChanged
            ? _allocate(
                targetParent,
                _name(file.source.path),
                occupied,
                reserveCompanion: file.companionPath != null,
              )
            : file.path);
    occupied
        .putIfAbsent(targetParent, () => <String>{})
        .add(directoryPathKey(_name(target)));
    final sourceCompanion =
        file.source.source.companionLegacyStoragePath ??
        file.source.companionPath;
    final companionPath = file.companionPath == null ? null : '$target.txt';
    targets[(root: file.sourceRoot, from: file.sourcePath)] = target;
    displayTargets[(root: file.sourceRoot, from: file.source.path)] = target;
    if (companionPath != null && sourceCompanion != null) {
      final priorCompanion =
          validCompanions[(root: file.sourceRoot, from: sourceCompanion)];
      targets[(
        root: file.sourceRoot,
        from: sourceCompanion,
      )] = retryTarget != null && priorCompanion != null
          ? priorCompanion
          : companionPath;
    }
    files.add(
      UnifiedDirectoryFile(
        sourceRoot: file.sourceRoot,
        sourcePath: file.sourcePath,
        path: target,
        source: file.source,
        companionPath: companionPath,
      ),
    );
  }
  return UnifiedDirectoryMigrationPlan._(
    files: List.unmodifiable(files),
    folders: Set.unmodifiable(folderTargets.values),
    targets: Map.unmodifiable(targets),
    ownedTargets: Map.unmodifiable(ownedTargets),
    displayTargets: Map.unmodifiable(displayTargets),
    existing: plan.existing,
  );
}

Set<UnifiedSourcePath> fileKeysOf(UnifiedDirectoryMigrationPlan plan) => {
  for (final file in plan.files) ...[
    (root: file.sourceRoot, from: file.sourcePath),
    if (file.source.source.companionLegacyStoragePath != null ||
        file.source.companionPath != null)
      (
        root: file.sourceRoot,
        from:
            file.source.source.companionLegacyStoragePath ??
            file.source.companionPath!,
      ),
  ],
};

Future<bool> _retryFolderMatches(
  UnifiedDirectoryMigrationPlan plan,
  String root,
  String sourceFolder,
  String targetFolder,
  Map<UnifiedSourcePath, String> retryTargets,
  Map<UnifiedSourcePath, String> validFiles,
  Map<UnifiedSourcePath, String> validCompanions,
) async {
  final allowedFiles = <String>{};
  final allowedFolders = <String>{};
  for (final entry in retryTargets.entries) {
    if (entry.key.root != root ||
        !entry.key.from.startsWith('$sourceFolder/')) {
      continue;
    }
    if (validFiles[entry.key] == entry.value ||
        validCompanions[entry.key] == entry.value) {
      allowedFiles.add(entry.value);
    } else if (!fileKeysOf(plan).contains(entry.key)) {
      allowedFolders.add(entry.value);
    }
  }
  if (plan.existing.files.contains(targetFolder)) return false;
  if (!plan.existing.folders.contains(targetFolder)) {
    return _noCaseVariantConflict(plan.existing, targetFolder);
  }
  for (final path in plan.existing.files.where(
    (path) => path.startsWith('$targetFolder/'),
  )) {
    if (!allowedFiles.contains(path)) return false;
  }
  for (final path in plan.existing.folders.where(
    (path) => path.startsWith('$targetFolder/'),
  )) {
    if (!allowedFolders.contains(path)) return false;
  }
  return true;
}

Future<bool> _retryPathMatches(
  DirectoryStore destination,
  DirectoryStoreSnapshot existing,
  String path,
  Uint8List sourceBytes,
) async {
  if (!_noCaseVariantConflict(existing, path)) return false;
  if (existing.folders.contains(path)) return false;
  if (!existing.files.contains(path)) return true;
  return _sameBytes(await destination.read(path), sourceBytes);
}

bool _noCaseVariantConflict(DirectoryStoreSnapshot existing, String path) {
  final key = directoryPathKey(path);
  return ![
    ...existing.files,
    ...existing.folders,
  ].any((candidate) => candidate != path && directoryPathKey(candidate) == key);
}

bool _sameBytes(Uint8List left, Uint8List right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

class DirectoryStoreSnapshot {
  const DirectoryStoreSnapshot({
    this.files = const {},
    this.folders = const {},
  });
  final Set<String> files;
  final Set<String> folders;
}

String _allocate(
  String parent,
  String requested,
  Map<String, Set<String>> claimedByParent, {
  bool folder = false,
  bool reserveCompanion = false,
}) {
  if (FolderPathUtils.validateEntryName(requested) != null) {
    throw ArgumentError.value(requested, 'name');
  }
  final claimed = claimedByParent.putIfAbsent(parent, () => <String>{});
  final extension = folder ? '' : _extension(requested);
  final stem = extension.isEmpty
      ? requested
      : requested.substring(0, requested.length - extension.length);
  var candidate = requested;
  var suffix = 2;
  if (utf8.encode(candidate).length > (reserveCompanion ? 251 : 255)) {
    candidate = _fitName(stem, extension, '', reserveCompanion ? 251 : 255);
  }
  while (claimed.contains(directoryPathKey(candidate)) ||
      (reserveCompanion &&
          claimed.contains(directoryPathKey('$candidate.txt'))) ||
      utf8.encode(candidate).length > (reserveCompanion ? 251 : 255)) {
    candidate = _fitName(
      stem,
      extension,
      ' ($suffix)',
      reserveCompanion ? 251 : 255,
    );
    suffix++;
    if (suffix > 100000) throw StateError('Unable to allocate unique name');
  }
  claimed.add(directoryPathKey(candidate));
  if (reserveCompanion) claimed.add(directoryPathKey('$candidate.txt'));
  return _join(parent, candidate);
}

String _fitName(String stem, String extension, String suffix, int maxBytes) {
  var portableSuffix = suffix;
  if (utf8.encode('$portableSuffix$extension').length > maxBytes) {
    final number = int.parse(RegExp(r'\d+').firstMatch(suffix)!.group(0)!);
    portableSuffix = _compactNumber(number);
  }
  if (utf8.encode('$portableSuffix$extension').length > maxBytes) {
    throw StateError('File extension cannot fit in a portable path segment');
  }
  final runes = stem.runes.toList();
  while (runes.isNotEmpty &&
      utf8
              .encode('${String.fromCharCodes(runes)}$portableSuffix$extension')
              .length >
          maxBytes) {
    runes.removeLast();
  }
  final candidate = '${String.fromCharCodes(runes)}$portableSuffix$extension';
  if (candidate.isEmpty ||
      FolderPathUtils.validateEntryName(candidate) != null) {
    throw StateError('Unable to allocate a portable path segment');
  }
  return candidate;
}

String _compactNumber(int number) {
  const digits =
      '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
  if (number < digits.length) return digits[number];
  var value = number;
  final result = <int>[];
  while (value > 0) {
    result.add(value % digits.length);
    value ~/= digits.length;
  }
  return String.fromCharCodes(
    result.reversed.map((index) => digits.codeUnitAt(index)),
  );
}

bool _isAudioPath(String path) =>
    DirectoryFileKindClassifier.matches(path, DirectoryFileKind.audio);

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.substring(dot);
}

String _name(String path) => path.substring(path.lastIndexOf('/') + 1);
String _parent(String path) =>
    path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
String _join(String parent, String name) =>
    parent.isEmpty ? name : '$parent/$name';

abstract final class UnifiedDirectoryMigrationStager {
  static Future<void> stage(
    UnifiedDirectoryMigrationPlan plan,
    DirectoryStore destination, {
    Future<void> Function(String path)? beforeWrite,
    Future<void> Function(String path)? onCreated,
    Future<String?> Function(String path)? beforeFolderCreate,
    Future<void> Function(String stagedPath, String targetPath)? beforeStage,
    Future<Uint8List> Function(String targetPath)? webReceipt,
  }) async {
    if (destination.root != 'files') {
      throw ArgumentError('Unified staging requires the files store');
    }
    for (final folder
        in plan.folders.toList()..sort(
          (a, b) => a.split('/').length.compareTo(b.split('/').length),
        )) {
      final parent = _parent(folder);
      final entries = await destination.list(parent);
      final existsNow = entries.any(
        (entry) => entry.path == folder && entry.isFolder,
      );
      final existedAtPlan = plan.existing.folders.contains(folder);
      if (existsNow != existedAtPlan) {
        throw DirectoryConflict(folder);
      }
      if (!existsNow) {
        final ownershipToken = await beforeFolderCreate?.call(folder);
        await destination.createFolder(
          folder,
          exact: true,
          webReceiptKey: webReceipt == null
              ? null
              : '__stroom_unified_directory_receipt_v2__',
          webReceipt: webReceipt,
          ownershipToken: ownershipToken,
        );
        await onCreated?.call(folder);
      }
    }
    for (final file in plan.files) {
      final bytes = await file.source.source.readBytes();
      await beforeWrite?.call(file.path);
      await _writeVerified(
        destination,
        file.path,
        bytes,
        onCreated,
        beforeStage,
        webReceipt,
      );
      final companionPath = file.companionPath;
      final companionBytes = await file.source.source.readCompanionBytes();
      if (companionPath != null && companionBytes != null) {
        await beforeWrite?.call(companionPath);
        await _writeVerified(
          destination,
          companionPath,
          companionBytes,
          onCreated,
          beforeStage,
          webReceipt,
        );
      }
    }
    final actual = await destination.scanFiles();
    final expected = <String>{
      for (final file in plan.files) file.path,
      for (final file in plan.files)
        if (file.companionPath != null && file.source.source.hasCompanion)
          file.companionPath!,
    };
    final allowedExisting = plan.existing.files;
    if (!actual.keys.toSet().containsAll(expected) ||
        actual.keys.any(
          (path) => !expected.contains(path) && !allowedExisting.contains(path),
        )) {
      throw StateError('Unified staged contents do not match the plan');
    }
    for (final folder in plan.folders) {
      await destination.list(folder);
    }
  }

  static Future<void> _writeVerified(
    DirectoryStore store,
    String path,
    Uint8List bytes,
    Future<void> Function(String path)? onCreated,
    Future<void> Function(String stagedPath, String targetPath)? beforeStage,
    Future<Uint8List> Function(String targetPath)? webReceipt,
  ) async {
    try {
      final existing = await store.read(path);
      if (_same(existing, bytes)) return;
      throw DirectoryConflict(path);
    } on DirectoryEntryUnavailable {
      final modified = DateTime.fromMillisecondsSinceEpoch(
        DateTime.now().millisecondsSinceEpoch,
      );
      final ownership = '${bytes.length}:${modified.microsecondsSinceEpoch}';
      final actual = await store.writeCreatedWithVersion(
        path,
        bytes,
        modified,
        beforeStage: beforeStage,
        webReceiptKey: webReceipt == null
            ? null
            : '__stroom_unified_directory_receipt_v2__',
        webReceipt: webReceipt,
      );
      if (actual != ownership) {
        throw StateError('Staged file ownership token changed: $path');
      }
      await onCreated?.call(path);
    }
    if (!_same(await store.read(path), bytes)) {
      throw StateError('Staged file failed verification: $path');
    }
  }

  static bool _same(Uint8List left, Uint8List right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }
}
