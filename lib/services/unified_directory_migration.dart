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
    required this.existing,
  });

  final List<UnifiedDirectoryFile> files;
  final Set<String> folders;
  final Map<UnifiedSourcePath, String> targets;
  final DirectoryStoreSnapshot existing;

  String? targetFor(String root, String from) =>
      targets[(root: root, from: from)];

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
        final audioByPathKey = {
          for (final path in files)
            if (_isAudioPath(path)) directoryPathKey(path): path,
        };
        for (final sidecar in files) {
          if (!sidecar.toLowerCase().endsWith('.txt')) continue;
          final audioKey = directoryPathKey(
            sidecar.substring(0, sidecar.length - 4),
          );
          final audioPath = audioByPathKey[audioKey];
          if (audioPath != null) {
            pairedSidecars.add(sidecar);
            companionFor[audioPath] = sidecar;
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
    return build(plans, existing: await snapshot(destination));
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
    final outputFolders = <String>{};
    final outputFiles = <UnifiedDirectoryFile>[];

    for (final root in roots) {
      final sourcePlan = sourcePlans[root]!;
      if (sourcePlan.root != root) {
        throw ArgumentError('Plan root does not match map key: $root');
      }
      final mapped = <String, String>{};
      final orderedFolders = sourcePlan.folders.toList()
        ..sort((a, b) {
          final depth = a.split('/').length.compareTo(b.split('/').length);
          return depth != 0 ? depth : a.compareTo(b);
        });
      for (final folder in orderedFolders) {
        final parent = _parent(folder);
        final targetParent = parent.isEmpty ? '' : mapped[parent];
        if (parent.isNotEmpty && targetParent == null) {
          throw StateError('Missing parent migration mapping: $root/$folder');
        }
        final target = _allocate(
          targetParent ?? '',
          _name(folder),
          claimedByParent,
          folder: true,
        );
        mapped[folder] = target;
        targets[(root: root, from: folder)] = target;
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
        targets[(root: root, from: item.path)] = target;
        final companion = item.companionPath == null ? null : '$target.txt';
        if (companion != null) {
          final sourceCompanion =
              item.source.companionLegacyStoragePath ?? item.companionPath;
          targets[(root: root, from: sourceCompanion!)] = companion;
        }
        outputFiles.add(
          UnifiedDirectoryFile(
            sourceRoot: root,
            sourcePath: item.path,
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
      existing: existing,
    );
  }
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
      if (!entries.any((entry) => entry.path == folder && entry.isFolder)) {
        if (plan.existing.folders.any(
          (path) => directoryPathKey(path) == directoryPathKey(folder),
        )) {
          throw DirectoryConflict(folder);
        }
        await destination.createFolder(folder, exact: true);
      }
    }
    for (final file in plan.files) {
      final bytes = await file.source.source.readBytes();
      await beforeWrite?.call(file.path);
      await _writeVerified(destination, file.path, bytes);
      final companionPath = file.companionPath;
      final companionBytes = await file.source.source.readCompanionBytes();
      if (companionPath != null && companionBytes != null) {
        await beforeWrite?.call(companionPath);
        await _writeVerified(destination, companionPath, companionBytes);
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
  ) async {
    try {
      final existing = await store.read(path);
      if (_same(existing, bytes)) return; // safe retry of this staging pass
      throw DirectoryConflict(path);
    } on DirectoryEntryUnavailable {
      await store.write(path, bytes, exact: true);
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
