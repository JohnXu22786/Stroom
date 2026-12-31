import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../services/directory_library.dart';
import '../services/directory_mode.dart';
import '../services/unified_file_operations.dart';
import '../utils/batch_rename.dart';
import '../utils/batch_rename_execution.dart';
import '../utils/directory_file_kind.dart';
import '../utils/directory_store.dart';
import '../utils/folder_path_utils.dart';
import '../utils/manifest_bridge.dart';
import '../utils/sort_config.dart';
import 'batch_rename_dialog.dart';
import 'batch_rename_run_dialog.dart';
import 'constrained_text.dart';
import 'stroom_menu_style.dart';

/// A path change published by a successful rename operation.
typedef UnifiedRenameChange = ({String oldPath, String newPath});

/// Opens the shared rename flow for selected paths under `files/`.
abstract final class UnifiedRenameAdapter {
  /// Opens single rename input for one path and the existing batch planner for
  /// multiple paths. The complete directory snapshot is always read from the
  /// live store; callers cannot supply stale planner state.
  static Future<UnifiedRenameSession?> show(
    BuildContext context,
    List<String> selectedPaths, {
    List<String>? renameFormatOptions,
    bool forceBatch = false,
    Map<String, (bool, String?)>? expectedSources,
    bool Function()? canContinue,
  }) async {
    bool active() => context.mounted && (canContinue?.call() ?? true);
    final snapshot = await _readSnapshot();
    if (!active()) return null;
    if (expectedSources != null) {
      for (final entry in expectedSources.entries) {
        final isFolder = snapshot.folders.contains(entry.key);
        final stat = snapshot.files[entry.key];
        final version = stat == null
            ? null
            : '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
        if (isFolder != entry.value.$1) {
          throw DirectoryEntryUnavailable(entry.key);
        }
        if (!isFolder && version != entry.value.$2) {
          throw DirectoryEntryUnavailable(entry.key);
        }
      }
    }
    final strings = AppLocalizations.of(context)!;
    final selected = selectedPaths.toSet();
    final audioPaths = snapshot.audioPaths;
    for (final path in selected.toList()) {
      if (snapshot.companions.contains(path)) {
        final audioPath = path.substring(0, path.length - 4);
        if (audioPaths.contains(audioPath)) {
          selected.remove(path);
          selected.add(audioPath);
        }
      }
    }
    final paths = selected.toList();
    if (!context.mounted) return null;
    if (paths.isEmpty ||
        paths.any(
          (path) =>
              !snapshot.folders.contains(path) &&
              !snapshot.files.containsKey(path),
        )) {
      throw StateError(AppLocalizations.of(context)!.batchDlgConflictError);
    }
    if (paths.length == 1 && !forceBatch) {
      final path = paths.single;
      final isFolder = snapshot.folders.contains(path);
      if (isFolder) {
        final currentName = p.posix.basename(path);
        final name = await _singleName(
          context,
          path,
          validate: (input) async {
            final newName = normalizeSingleFolderName(input, path, currentName);
            if (newName == null) return null;
            if (newName.isEmpty) return strings.batchDlgConflictError;
            final nameError = validateSingleFolderName(newName, strings);
            if (nameError != null) return nameError;
            try {
              final operation = await UnifiedFileOperations.plan(
                UnifiedFileAction.rename,
                path,
                destination: _sibling(path, newName),
                audioPaths: audioPaths,
              );
              return operation.hasConflict
                  ? strings.batchDlgFolderNameConflict
                  : null;
            } on ArgumentError {
              return strings.batchDlgConflictError;
            }
          },
        );
        if (name == null || !active()) return null;
        final newName = normalizeSingleFolderName(name, path, currentName);
        if (newName == null || newName.isEmpty) return null;
        final target = _sibling(path, newName);
        final result = await _rename(
          path,
          target,
          expectedSources: expectedSources,
          canContinue: canContinue,
        );
        return UnifiedRenameSession._create(
          [result],
          folderChanges: [true],
          before: snapshot,
        );
      }
      final fileName = p.posix.basename(path);
      final extension = p.posix.extension(path);
      final baseName = extension.isEmpty
          ? fileName
          : fileName.substring(0, fileName.length - extension.length);
      final originalFormat =
          extension.isEmpty ? '' : extension.substring(1).toLowerCase();
      final showFormat = renameFormatOptions != null &&
          renameFormatOptions.contains(originalFormat);
      final result = await _singleFileInput(
        context,
        baseName,
        originalFormat,
        showFormat ? renameFormatOptions : const [],
        validate: (input, nextFormat) async {
          final newName = normalizeSingleFileName(
            input,
            baseName,
            originalFormat,
            nextFormat,
          );
          if (newName.isEmpty) {
            return strings.batchDlgConflictError;
          }
          final target = singleFileTargetPath(
            path,
            input,
            baseName,
            originalFormat,
            nextFormat,
          );
          if (target == null || target == path) return null;
          final nameError = validateSingleFileName(
            newName,
            strings,
            allowExistingOverlength:
                newName == baseName && nextFormat != originalFormat,
          );
          if (nameError != null) return nameError;
          try {
            final operation = await UnifiedFileOperations.plan(
              UnifiedFileAction.rename,
              path,
              destination: target,
              audioPaths: audioPaths,
            );
            return operation.hasConflict
                ? strings.batchDlgFileNameConflict
                : null;
          } on ArgumentError {
            return strings.batchDlgConflictError;
          }
        },
      );
      if (result == null || !active()) return null;
      final target = singleFileTargetPath(
        path,
        result.$1,
        baseName,
        originalFormat,
        result.$2,
      );
      if (target == null) return null;
      final change = await _rename(
        path,
        target,
        expectedSources: expectedSources,
        canContinue: canContinue,
      );
      return UnifiedRenameSession._create(
        [change],
        folderChanges: [false],
        before: snapshot,
      );
    }

    final selectedItems = <BatchRenameItem>[
      for (final path in paths.where(snapshot.folders.contains))
        BatchRenameItem(
          id: path,
          isFolder: true,
          name: p.posix.basename(path),
          folder: FolderPathUtils.getParentFolderPath(path),
        ),
      for (final path in paths.where(
        (path) =>
            snapshot.files.containsKey(path) &&
            !snapshot.companions.contains(path),
      ))
        _item(path, snapshot.files[path]!),
    ];
    final allItems = <BatchRenameItem>[
      for (final entry in snapshot.files.entries)
        if (!snapshot.companions.contains(entry.key))
          _item(entry.key, entry.value),
    ];
    final plan = await showDialog<BatchRenamePlan>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => BatchRenameDialog(
        items: selectedItems,
        allFolders: snapshot.folders,
        allFiles: allItems,
        companions: snapshot.companions,
        bridge: _bridge,
        initialConfig: const BatchRenameConfig(sortField: SortField.name),
      ),
    );
    if (plan == null || !active()) return null;
    final result = await showBatchRenameRunDialog(
      context: context,
      plan: plan,
      bridge: _bridge,
      readSnapshot: _readBatchSnapshot,
      canContinue: canContinue,
      renameFile: (path, name) => _renameFileBase(
        path,
        name,
        expectedSources: expectedSources,
        canContinue: canContinue,
      ),
      renameFolder: (path, name) => _renameFolderBase(
        path,
        name,
        expectedSources: expectedSources,
        canContinue: canContinue,
      ),
    );
    if (result == null) return null;
    return UnifiedRenameSession._create(
      [
        for (final change in result.completed)
          (oldPath: change.sourcePath, newPath: change.targetPath),
      ],
      execution: result,
      before: snapshot,
    );
  }

  /// Applies exact basename targets. Exposed for callers that already collect
  /// an explicit rename mapping; every source is still revalidated live.
  static Future<UnifiedRenameSession> renamePaths(
    Map<String, String> targetPaths,
  ) async {
    final before = await _readSnapshot();
    final uniqueTargets = targetPaths.values.map(directoryPathKey).toSet();
    if (uniqueTargets.length != targetPaths.length) {
      throw ArgumentError.value(targetPaths, 'targetPaths');
    }
    final entries = targetPaths.entries.toList();
    for (final entry in entries) {
      final plan = await UnifiedFileOperations.plan(
        UnifiedFileAction.rename,
        entry.key,
        destination: entry.value,
        audioPaths: before.audioPaths,
      );
      if (plan.hasConflict) throw DirectoryConflict(entry.value);
    }
    final changes = <UnifiedRenameChange>[];
    final folderChanges = <bool>[];
    final completedFolders = <({String source, String target})>[];
    for (final entry in entries) {
      var source = entry.key;
      var target = entry.value;
      for (final folder in completedFolders) {
        if (source == folder.source || source.startsWith('${folder.source}/')) {
          source = '${folder.target}${source.substring(folder.source.length)}';
        }
        if (target == folder.source || target.startsWith('${folder.source}/')) {
          target = '${folder.target}${target.substring(folder.source.length)}';
        }
      }
      try {
        final plan = await UnifiedFileOperations.plan(
          UnifiedFileAction.rename,
          source,
          destination: target,
          audioPaths: (await _readSnapshot()).audioPaths,
        );
        if (plan.hasConflict) throw DirectoryConflict(target);
        final actual = await plan.commit(
          policy: UnifiedConflictPolicy.keepBoth,
        );
        if (actual == null || actual != plan.destination) {
          throw DirectoryConflict(plan.destination ?? plan.source);
        }
        changes.add((oldPath: plan.source, newPath: actual));
        folderChanges.add(plan.isFolder);
        if (plan.isFolder) {
          completedFolders.add((source: plan.source, target: actual));
        }
      } catch (error) {
        if (changes.isNotEmpty) {
          throw UnifiedRenamePartialFailure(
            error,
            await UnifiedRenameSession._create(
              changes,
              folderChanges: folderChanges,
              before: before,
            ),
          );
        }
        rethrow;
      }
    }
    return UnifiedRenameSession._create(
      changes,
      folderChanges: folderChanges,
      before: before,
    );
  }

  static final _bridge = ManifestBridge(
    getFolderBaseName: FolderPathUtils.getFolderBaseName,
    getParentFolderPath: FolderPathUtils.getParentFolderPath,
    getChildFolderPaths: FolderPathUtils.getChildFolderPaths,
    validateFolderName: FolderPathUtils.validateFolderName,
    validateFileName: FolderPathUtils.validateFileName,
    getAllDescendantFolderPaths: FolderPathUtils.getAllDescendantFolderPaths,
  );

  static Future<_UnifiedSnapshot> _readSnapshot() =>
      DirectoryMode.read(() async {
        final store = await DirectoryMode.store('files');
        final snapshot = await store.scanSnapshot();
        final audioPaths = snapshot.files.keys
            .where((path) => DirectoryFileKindClassifier.matches(
                path, DirectoryFileKind.audio))
            .toSet()
          ..addAll(
            await DirectoryLibrary.audioOnlySharedContainerPaths(
              store,
              snapshot,
            ),
          );
        return _UnifiedSnapshot(
          snapshot.files,
          snapshot.folders,
          audioPaths,
        );
      });

  static Future<BatchRenameSnapshot> _readBatchSnapshot() async {
    final snapshot = await _readSnapshot();
    return BatchRenameSnapshot(
      [
        for (final entry in snapshot.files.entries)
          if (!snapshot.companions.contains(entry.key))
            _item(entry.key, entry.value),
      ],
      snapshot.folders,
      companions: snapshot.companions,
    );
  }

  static String normalizeSingleFileName(
    String input,
    String initial,
    String currentFormat,
    String nextFormat,
  ) {
    var name = input == initial ? initial : input.trim();
    if (input != initial) {
      if (currentFormat.isNotEmpty &&
          name.toLowerCase().endsWith('.${currentFormat.toLowerCase()}')) {
        name = name.substring(0, name.length - currentFormat.length - 1);
      }
      if (nextFormat != currentFormat &&
          nextFormat.isNotEmpty &&
          name.toLowerCase().endsWith('.${nextFormat.toLowerCase()}')) {
        name = name.substring(0, name.length - nextFormat.length - 1);
      }
    }
    return name;
  }

  /// Applies the filesystem name rules used by batch rename to single-file
  /// input and returns localized inline feedback.
  static String? validateSingleFileName(
    String name,
    AppLocalizations strings, {
    bool allowExistingOverlength = false,
  }) {
    if (allowExistingOverlength) return null;
    final error = FolderPathUtils.validateFileName(name);
    if (error == null) return null;
    if (name.length > 110) {
      return strings.batchDlgNameTooLong(strings.batchDlgFileName, '110');
    }
    return strings.batchDlgConflictError;
  }

  /// Applies the filesystem name rules used by batch rename to single-folder
  /// input and returns localized inline feedback.
  static String? normalizeSingleFolderName(
    String input,
    String path,
    String currentName,
  ) {
    if (input == currentName || input == path) return null;
    final name = input.trim();
    if (name == currentName || name == path) return null;
    return name;
  }

  static String? validateSingleFolderName(
    String name,
    AppLocalizations strings,
  ) {
    final error = FolderPathUtils.validateFolderName(name);
    if (error == null) return null;
    if (name.length > 100) {
      return strings.batchDlgNameTooLong(strings.batchDlgFolderName, '100');
    }
    return strings.batchDlgConflictError;
  }

  /// Returns null when the text and format represent an exact no-op.
  static String? singleFileTargetPath(
    String sourcePath,
    String input,
    String initialName,
    String currentFormat,
    String nextFormat,
  ) {
    if (input == initialName && nextFormat == currentFormat) return null;
    final name = normalizeSingleFileName(
      input,
      initialName,
      currentFormat,
      nextFormat,
    );
    if (name.isEmpty) return null;
    final extension = p.posix.extension(sourcePath);
    final targetName = nextFormat == currentFormat
        ? '$name$extension'
        : nextFormat.isEmpty
            ? name
            : '$name.$nextFormat';
    final targetPath = _sibling(sourcePath, targetName);
    return targetPath == sourcePath ? null : targetPath;
  }

  static BatchRenameItem _item(String path, DirectoryFileStat stat) {
    final extension = p.posix.extension(path);
    return BatchRenameItem(
      id: path,
      isFolder: false,
      name: extension.isEmpty
          ? p.posix.basename(path)
          : p.posix
              .basename(path)
              .substring(0, p.posix.basename(path).length - extension.length),
      format: extension.isEmpty ? '' : extension.substring(1),
      folder: p.posix.dirname(path) == '.' ? '' : p.posix.dirname(path),
      createdAt: null,
      modifiedAt: stat.modified,
      size: stat.size,
    );
  }

  static String _sibling(String source, String name) {
    final parent = FolderPathUtils.getParentFolderPath(source);
    return parent.isEmpty ? name : '$parent/$name';
  }

  static Future<UnifiedRenameChange> _rename(
    String source,
    String target, {
    Set<String>? audioPaths,
    Map<String, (bool, String?)>? expectedSources,
    bool Function()? canContinue,
  }) async {
    if (!(canContinue?.call() ?? true)) {
      throw DirectoryEntryUnavailable(source);
    }
    audioPaths ??= (await _readSnapshot()).audioPaths;
    final operation = await UnifiedFileOperations.plan(
      UnifiedFileAction.rename,
      source,
      destination: target,
      audioPaths: audioPaths,
    );
    final expected = expectedSources?[source];
    if (expected != null &&
        (operation.isFolder != expected.$1 ||
            operation.sourceVersion != expected.$2)) {
      throw DirectoryEntryUnavailable(source);
    }
    if (!(canContinue?.call() ?? true)) {
      throw DirectoryEntryUnavailable(source);
    }
    if (operation.hasConflict) throw DirectoryConflict(target);
    final actual = await operation.commit(
      policy: UnifiedConflictPolicy.keepBoth,
    );
    if (actual == null || actual != target) {
      throw DirectoryConflict(target);
    }
    return (oldPath: source, newPath: actual);
  }

  static Future<void> _renameFileBase(
    String path,
    String name, {
    Set<String>? audioPaths,
    Map<String, (bool, String?)>? expectedSources,
    bool Function()? canContinue,
  }) async {
    final extension = p.posix.extension(path);
    await _rename(
      path,
      _sibling(path, '$name$extension'),
      audioPaths: audioPaths,
      expectedSources: expectedSources,
      canContinue: canContinue,
    );
  }

  static Future<void> _renameFolderBase(
    String path,
    String name, {
    Set<String>? audioPaths,
    Map<String, (bool, String?)>? expectedSources,
    bool Function()? canContinue,
  }) async =>
      _rename(
        path,
        _sibling(path, name),
        audioPaths: audioPaths,
        expectedSources: expectedSources,
        canContinue: canContinue,
      );

  static Future<String?> _singleName(
    BuildContext context,
    String path, {
    required Future<String?> Function(String) validate,
  }) async {
    final controller = TextEditingController(text: p.posix.basename(path));
    try {
      return await showDialog<String>(
        context: context,
        builder: (_) => _UnifiedRenameFolderDialog(
          controller: controller,
          validate: validate,
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  static Future<(String, String)?> _singleFileInput(
    BuildContext context,
    String baseName,
    String format,
    List<String> formatOptions, {
    required Future<String?> Function(String, String) validate,
  }) async {
    final controller = TextEditingController(text: baseName);
    return showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) => UnifiedRenameFileDialog(
        controller: controller,
        ownsController: true,
        initialFormat: format,
        formatOptions: formatOptions,
        validate: validate,
      ),
    );
  }
}

class _UnifiedSnapshot {
  const _UnifiedSnapshot(this.files, this.folders, this.audioPaths);
  final Map<String, DirectoryFileStat> files;
  final Set<String> folders;
  final Set<String> audioPaths;
  Set<String> get companions => {
        for (final path in files.keys)
          if (DirectoryFileKindClassifier.isAudioCompanion(path, audioPaths))
            path,
      };
}

bool _isAudioCompanionFor(String path, String audioPath) =>
    path.length == audioPath.length + 4 &&
    path.startsWith(audioPath) &&
    path.substring(audioPath.length).toLowerCase() == '.txt';

/// Keeps the successful rename history so the caller can undo after refresh.
class UnifiedRenameSession {
  UnifiedRenameSession._(
    this.changes,
    this._expectedFileVersions, {
    required this._expectedFolders,
    required this._expectedCompanions,
    required this._folderChangeIndices,
    required this._verifiedAtCreation,
    this.execution,
  });

  static Future<UnifiedRenameSession> _create(
    List<UnifiedRenameChange> changes, {
    BatchRenameExecution? execution,
    List<bool>? folderChanges,
    required _UnifiedSnapshot before,
  }) async {
    final folderChangeIndices = <int>{};
    for (var index = 0; index < changes.length; index++) {
      final isFolder = folderChanges != null
          ? folderChanges[index]
          : execution != null
              ? execution.completed[index].forward.isFolder
              : before.folders.contains(changes[index].oldPath);
      if (isFolder) folderChangeIndices.add(index);
    }
    var files = Map<String, DirectoryFileStat>.of(before.files);
    var folders = Set<String>.of(before.folders);
    var companions = Set<String>.of(before.companions);
    final trackedFiles = <String>{};
    final trackedFolders = <String>{};
    final trackedCompanions = <String>{};
    String movedPath(String path, String source, String target) =>
        '$target${path.substring(source.length)}';
    for (var index = 0; index < changes.length; index++) {
      final change = changes[index];
      final source = change.oldPath;
      final target = change.newPath;
      if (folderChangeIndices.contains(index)) {
        final fileMoves = files.keys
            .where((path) => path == source || path.startsWith('$source/'))
            .toList();
        for (final path in fileMoves) {
          final next = movedPath(path, source, target);
          files[next] = files.remove(path)!;
          if (trackedFiles.remove(path)) trackedFiles.add(next);
          trackedFiles.add(next);
        }
        final folderMoves = folders
            .where((path) => path == source || path.startsWith('$source/'))
            .toList();
        for (final path in folderMoves) {
          final next = movedPath(path, source, target);
          folders.remove(path);
          folders.add(next);
          if (trackedFolders.remove(path)) trackedFolders.add(next);
          trackedFolders.add(next);
        }
        final companionMoves = companions
            .where((path) => path == source || path.startsWith('$source/'))
            .toList();
        for (final path in companionMoves) {
          final next = movedPath(path, source, target);
          companions.remove(path);
          companions.add(next);
          if (trackedCompanions.remove(path)) trackedCompanions.add(next);
          trackedCompanions.add(next);
        }
      } else {
        final stat = files.remove(source);
        if (stat != null) {
          files[target] = stat;
          trackedFiles.add(target);
        }
        final sourceCompanions = companions
            .where((path) => _isAudioCompanionFor(path, source))
            .toList();
        if (sourceCompanions.length > 1) continue;
        for (final companion in sourceCompanions) {
          companions.remove(companion);
          final companionStat = files.remove(companion);
          final targetCompanion =
              '$target${companion.substring(source.length)}';
          if (companionStat != null) {
            files[targetCompanion] = companionStat;
          }
          companions.add(targetCompanion);
          trackedFiles.add(targetCompanion);
          trackedCompanions.add(targetCompanion);
        }
      }
    }
    final expectedFileVersions = {
      for (final path in trackedFiles)
        if (files[path] case final stat?) path: (stat.size, stat.modified),
    };
    final expectedFolders = {
      for (final path in trackedFolders)
        if (folders.contains(path)) path,
    };
    final expectedCompanions = {
      for (final path in trackedCompanions)
        if (companions.contains(path)) path,
    };
    final snapshot = await UnifiedRenameAdapter._readSnapshot();
    var verifiedAtCreation = true;
    for (final entry in expectedFileVersions.entries) {
      final actual = snapshot.files[entry.key];
      if (actual == null ||
          actual.size != entry.value.$1 ||
          actual.modified != entry.value.$2) {
        verifiedAtCreation = false;
        break;
      }
    }
    if (verifiedAtCreation &&
        (!expectedFolders.every(snapshot.folders.contains) ||
            !expectedCompanions.every(snapshot.companions.contains))) {
      verifiedAtCreation = false;
    }
    return UnifiedRenameSession._(
      List.of(changes),
      expectedFileVersions,
      expectedFolders: expectedFolders,
      expectedCompanions: expectedCompanions,
      folderChangeIndices: folderChangeIndices,
      verifiedAtCreation: verifiedAtCreation,
      execution: execution,
    );
  }

  List<UnifiedRenameChange> changes;
  final Map<String, (int, DateTime)> _expectedFileVersions;
  final Set<String> _expectedFolders;
  final Set<String> _expectedCompanions;
  Set<int> _folderChangeIndices;
  final bool _verifiedAtCreation;
  BatchRenameExecution? execution;
  final _reversedFolderMoves = <({String source, String target})>[];
  bool get canUndo =>
      _verifiedAtCreation && (execution?.canUndo ?? changes.isNotEmpty);

  /// Verifies the live entries still match this session before undo.
  Future<void> validateUndo() async {
    if (!_verifiedAtCreation) throw const UnifiedRenameStaleState();
    final snapshot = await UnifiedRenameAdapter._readSnapshot();
    for (final expected in _expectedFileVersions.entries) {
      final current = snapshot.files[expected.key];
      if (current == null ||
          current.size != expected.value.$1 ||
          current.modified != expected.value.$2) {
        throw const UnifiedRenameStaleState();
      }
    }
    final affectedFolderRoots = <String>{};
    for (var index = 0; index < changes.length; index++) {
      final finalPath = _finalPathAfterChange(index, changes[index].newPath);
      if (_expectedFolders.contains(finalPath)) {
        affectedFolderRoots.add(finalPath);
      }
    }
    for (final root in affectedFolderRoots) {
      final expectedFiles = _expectedFileVersions.keys
          .where((path) => path.startsWith('$root/'))
          .toSet();
      final currentFiles = snapshot.files.keys
          .where((path) => path.startsWith('$root/'))
          .toSet();
      final expectedFolders = _expectedFolders
          .where((path) => path == root || path.startsWith('$root/'))
          .toSet();
      final currentFolders = snapshot.folders
          .where((path) => path == root || path.startsWith('$root/'))
          .toSet();
      if (!setEquals(expectedFiles, currentFiles) ||
          !setEquals(expectedFolders, currentFolders)) {
        throw const UnifiedRenameStaleState();
      }
    }
    for (var index = 0; index < changes.length; index++) {
      final change = changes[index];
      final finalPath = _finalPathAfterChange(index, change.newPath);
      final currentCompanions = snapshot.companions
          .where((path) => _isAudioCompanionFor(path, finalPath))
          .toList();
      final expectedCompanions = _expectedCompanions
          .where((path) => _isAudioCompanionFor(path, finalPath))
          .toList();
      if (currentCompanions.length != expectedCompanions.length ||
          currentCompanions.length > 1 ||
          (currentCompanions.isNotEmpty &&
              currentCompanions.single != expectedCompanions.single)) {
        throw const UnifiedRenameStaleState();
      }
      if (!snapshot.files.containsKey(finalPath) &&
          !snapshot.folders.contains(finalPath)) {
        throw const UnifiedRenameStaleState();
      }
    }
    final batch = execution;
    if (batch != null &&
        !batch.after.sameNames(
          BatchRenameSnapshot(
            [
              for (final entry in snapshot.files.entries)
                if (!snapshot.companions.contains(entry.key))
                  UnifiedRenameAdapter._item(entry.key, entry.value),
            ],
            snapshot.folders,
            companions: snapshot.companions,
          ),
        )) {
      throw const UnifiedRenameStaleState();
    }
  }

  /// Reverses changes only when every current source still matches the result.
  Future<void> undo(BuildContext context) async {
    if (!context.mounted) return;
    try {
      await validateUndo();
    } on UnifiedRenameStaleState {
      if (!context.mounted) return;
      throw StateError(AppLocalizations.of(context)!.batchDlgConflictError);
    }
    if (!context.mounted) return;
    final batchExecution = execution;
    if (batchExecution != null) {
      var reversedCount = 0;
      final remaining = await showBatchRenameRunDialog(
        context: context,
        history: batchExecution,
        bridge: UnifiedRenameAdapter._bridge,
        readSnapshot: UnifiedRenameAdapter._readBatchSnapshot,
        renameFile: (path, name) async {
          final source = _currentUndoPath(path);
          await _validateUndoSource(source);
          final target = UnifiedRenameAdapter._sibling(
            source,
            '$name${p.posix.extension(source)}',
          );
          await UnifiedRenameAdapter._renameFileBase(source, name);
          _recordReverse(source, target, isFolder: false);
        },
        renameFolder: (path, name) async {
          final source = _currentUndoPath(path);
          await _validateUndoSource(source, isFolder: true);
          final target = UnifiedRenameAdapter._sibling(source, name);
          await UnifiedRenameAdapter._renameFolderBase(source, name);
          _recordReverse(source, target, isFolder: true);
        },
        onChangesApplied: (changes) => reversedCount = changes.length,
      );
      if (!context.mounted) return;
      if (remaining != null) {
        if (remaining.completed.length < batchExecution.completed.length) {
          changes = [
            for (final change in remaining.completed)
              (oldPath: change.sourcePath, newPath: change.targetPath),
          ];
          _folderChangeIndices = {
            for (var index = 0; index < remaining.completed.length; index++)
              if (remaining.completed[index].forward.isFolder) index,
          };
          execution = remaining;
        }
      } else {
        if (reversedCount != batchExecution.completed.length) {
          throw StateError(AppLocalizations.of(context)!.batchDlgConflictError);
        }
        _clearAfterUndo();
      }
      return;
    }
    for (var index = changes.length - 1; index >= 0; index--) {
      final change = changes[index];
      try {
        final source = _currentUndoPath(change.newPath);
        await _validateUndoSource(
          source,
          isFolder: _folderChangeIndices.contains(index),
        );
        final audioPaths =
            (await UnifiedRenameAdapter._readSnapshot()).audioPaths;
        final plan = await UnifiedFileOperations.plan(
          UnifiedFileAction.rename,
          source,
          destination: change.oldPath,
          audioPaths: audioPaths,
        );
        if (plan.hasConflict) throw DirectoryConflict(change.oldPath);
        await plan.commit(policy: UnifiedConflictPolicy.keepBoth);
        _recordReverse(source, change.oldPath, isFolder: plan.isFolder);
      } catch (error) {
        if (index == changes.length - 1) rethrow;
        changes = changes.take(index + 1).toList();
        _folderChangeIndices = _folderChangeIndices
            .where((remainingIndex) => remainingIndex <= index)
            .toSet();
        execution = null;
        throw UnifiedRenamePartialFailure(error, this);
      }
    }
    _clearAfterUndo();
  }

  void _clearAfterUndo() {
    changes = [];
    _expectedFileVersions.clear();
    _expectedFolders.clear();
    _expectedCompanions.clear();
    _folderChangeIndices.clear();
    execution = null;
    _reversedFolderMoves.clear();
  }

  /// Rechecks the original source version at the point each reverse operation
  /// is about to plan. The run dialog may remain open while files are edited.
  String _finalPathAfterChange(int index, String path) {
    var result = path;
    for (var later = index + 1; later < changes.length; later++) {
      final folder = changes[later];
      if (!_folderChangeIndices.contains(later)) continue;
      if (result == folder.oldPath || result.startsWith('${folder.oldPath}/')) {
        result = '${folder.newPath}${result.substring(folder.oldPath.length)}';
      }
    }
    return result;
  }

  String _currentUndoPath(String path) {
    var result = path;
    for (final move in _reversedFolderMoves) {
      if (result == move.source || result.startsWith('${move.source}/')) {
        result = '${move.target}${result.substring(move.source.length)}';
      }
    }
    return result;
  }

  void _recordReverse(String source, String target, {required bool isFolder}) {
    bool shouldMove(String path) {
      if (isFolder) {
        return path == source || path.startsWith('$source/');
      }
      return path == source || _isAudioCompanionFor(path, source);
    }

    String move(String path) => isFolder
        ? '$target${path.substring(source.length)}'
        : path == source
            ? target
            : '$target${path.substring(source.length)}';

    final fileVersions = <String, (int, DateTime)>{};
    for (final entry in _expectedFileVersions.entries) {
      final path = shouldMove(entry.key) ? move(entry.key) : entry.key;
      fileVersions[path] = entry.value;
    }
    _expectedFileVersions
      ..clear()
      ..addAll(fileVersions);
    final folders = _expectedFolders
        .map((path) => shouldMove(path) ? move(path) : path)
        .toSet();
    _expectedFolders
      ..clear()
      ..addAll(folders);
    final companions = _expectedCompanions
        .map((path) => shouldMove(path) ? move(path) : path)
        .toSet();
    _expectedCompanions
      ..clear()
      ..addAll(companions);
    if (isFolder) _reversedFolderMoves.add((source: source, target: target));
  }

  Future<void> _validateUndoSource(String path, {bool isFolder = false}) async {
    final snapshot = await UnifiedRenameAdapter._readSnapshot();
    final expectedPath = path;
    if (!isFolder) {
      final expected = _expectedFileVersions[expectedPath];
      final current = snapshot.files[path];
      if (expected == null ||
          current == null ||
          current.size != expected.$1 ||
          current.modified != expected.$2) {
        throw const UnifiedRenameStaleState();
      }
      final expectedCompanionPaths = _expectedCompanions
          .where((candidate) => _isAudioCompanionFor(candidate, path))
          .toList();
      final currentCompanionPaths = snapshot.companions
          .where((candidate) => _isAudioCompanionFor(candidate, path))
          .toList();
      if (expectedCompanionPaths.length != currentCompanionPaths.length ||
          expectedCompanionPaths.length > 1 ||
          (expectedCompanionPaths.isNotEmpty &&
              expectedCompanionPaths.single != currentCompanionPaths.single)) {
        throw const UnifiedRenameStaleState();
      }
      if (expectedCompanionPaths.isNotEmpty) {
        final companionVersion =
            _expectedFileVersions[expectedCompanionPaths.single];
        final companion = snapshot.files[currentCompanionPaths.single];
        if (companionVersion == null ||
            companion == null ||
            companion.size != companionVersion.$1 ||
            companion.modified != companionVersion.$2) {
          throw const UnifiedRenameStaleState();
        }
      }
      return;
    }
    if (!_expectedFolders.contains(expectedPath) ||
        !snapshot.folders.contains(path)) {
      throw const UnifiedRenameStaleState();
    }
    final expectedFiles = _expectedFileVersions.keys
        .where((candidate) => candidate.startsWith('$path/'))
        .toSet();
    final currentFiles = snapshot.files.keys
        .where((candidate) => candidate.startsWith('$path/'))
        .toSet();
    if (!setEquals(expectedFiles, currentFiles)) {
      throw const UnifiedRenameStaleState();
    }
    final expectedFolders = _expectedFolders
        .where(
          (candidate) => candidate == path || candidate.startsWith('$path/'),
        )
        .toSet();
    final currentFolders = snapshot.folders
        .where(
          (candidate) => candidate == path || candidate.startsWith('$path/'),
        )
        .toSet();
    if (!setEquals(expectedFolders, currentFolders)) {
      throw const UnifiedRenameStaleState();
    }
    for (final candidate in expectedFiles) {
      final expected = _expectedFileVersions[candidate]!;
      final currentPath = '$path${candidate.substring(expectedPath.length)}';
      final current = snapshot.files[currentPath]!;
      if (current.size != expected.$1 || current.modified != expected.$2) {
        throw const UnifiedRenameStaleState();
      }
    }
  }
}

class UnifiedRenameStaleState implements Exception {
  const UnifiedRenameStaleState();
}

class UnifiedRenamePartialFailure implements Exception {
  const UnifiedRenamePartialFailure(this.cause, this.completed);
  final Object cause;
  final UnifiedRenameSession completed;
}

class _UnifiedRenameFolderDialog extends StatefulWidget {
  const _UnifiedRenameFolderDialog({
    required this.controller,
    required this.validate,
  });
  final TextEditingController controller;
  final Future<String?> Function(String) validate;
  @override
  State<_UnifiedRenameFolderDialog> createState() =>
      _UnifiedRenameFolderDialogState();
}

class _UnifiedRenameFolderDialogState
    extends State<_UnifiedRenameFolderDialog> {
  String? _error;
  bool _validating = false;

  Future<void> _submit() async {
    final input = widget.controller.text;
    setState(() {
      _error = null;
      _validating = true;
    });
    String? error;
    try {
      error = await widget.validate(input);
    } catch (_) {
      if (!mounted) return;
      error = AppLocalizations.of(context)!.batchDlgConflictError;
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      _validating = false;
    });
    if (error == null) Navigator.pop(context, input);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.fileManagerRenameFolderTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: TextField(
          key: const Key('fm_rename_folder_input'),
          controller: widget.controller,
          autofocus: true,
          enabled: !_validating,
          decoration: InputDecoration(
            label: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerNewNameHint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            errorText: _error,
          ),
        ),
        actions: [
          TextButton(
            key: const Key('fm_rename_cancel_btn'),
            onPressed: () => Navigator.pop(context),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton(
            key: const Key('fm_rename_confirm_btn'),
            onPressed: _validating ? null : _submit,
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerRename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
}

class UnifiedRenameFileDialog extends StatefulWidget {
  const UnifiedRenameFileDialog({
    super.key,
    required this.controller,
    this.ownsController = false,
    required this.initialFormat,
    required this.formatOptions,
    this.validate,
  });
  final TextEditingController controller;
  final bool ownsController;
  final String initialFormat;
  final List<String> formatOptions;
  final Future<String?> Function(String, String)? validate;
  @override
  State<UnifiedRenameFileDialog> createState() =>
      _UnifiedRenameFileDialogState();
}

class _UnifiedRenameFileDialogState extends State<UnifiedRenameFileDialog> {
  late String format = widget.initialFormat;
  String? _error;
  bool _validating = false;

  @override
  void dispose() {
    if (widget.ownsController) widget.controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final input = widget.controller.text;
    final selectedFormat = format;
    setState(() {
      _error = null;
      _validating = true;
    });
    String? error;
    try {
      error = await widget.validate?.call(input, selectedFormat);
    } catch (_) {
      if (!mounted) return;
      error = AppLocalizations.of(context)!.batchDlgConflictError;
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      _validating = false;
    });
    if (error == null) {
      Navigator.pop(context, (input, selectedFormat));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        key: const Key('fm_rename_file_dialog'),
        title: ConstrainedText(
          AppLocalizations.of(context)!.fileManagerRenameFileTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                hint: AppLocalizations.of(context)!.fileManagerNewNameHint,
                child: TextField(
                  key: const Key('fm_rename_file_input'),
                  controller: widget.controller,
                  autofocus: true,
                  enabled: !_validating,
                  decoration: InputDecoration(
                    label: ConstrainedText(
                      AppLocalizations.of(context)!.fileManagerNewNameHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    errorText: _error,
                  ),
                ),
              ),
              if (widget.formatOptions.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('fm_rename_file_format_dropdown'),
                  initialValue: format,
                  isExpanded: true,
                  dropdownColor: StroomMenuStyle.surface(context),
                  borderRadius: StroomMenuStyle.borderRadius,
                  decoration: InputDecoration(
                    label: ConstrainedText(
                      AppLocalizations.of(context)!.fileManagerFormat,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final option in widget.formatOptions)
                      DropdownMenuItem(
                        value: option,
                        child: ConstrainedText(
                          option,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _validating
                      ? null
                      : (value) {
                          if (value != null) setState(() => format = value);
                        },
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('fm_rename_cancel_btn'),
            onPressed: () => Navigator.pop(context),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton(
            key: const Key('fm_rename_confirm_btn'),
            onPressed: _validating ? null : _submit,
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerRename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
}
