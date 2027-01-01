import 'package:flutter/foundation.dart' show kIsWeb;

import '../catcatch/models/media_kind.dart';
import '../utils/directory_file_kind.dart';
import '../utils/directory_store.dart';
import '../utils/folder_path_utils.dart';
import 'directory_library.dart';
import 'directory_mode.dart';

enum UnifiedFileAction { copy, move, rename, delete }

enum UnifiedConflictPolicy { keepBoth, skip, replace }

/// All names are relative to files/, including the destination basename.
/// Plan the selection before asking for confirmation. Pass all selected paths
/// as [protectedSources] so replace cannot consume a later source.
abstract final class UnifiedFileOperations {
  static Future<UnifiedFilePlan> plan(
    UnifiedFileAction action,
    String source, {
    String? destination,
    Iterable<String> protectedSources = const [],
    // Batch callers supply directoryPathKey values once for the entire plan.
    Set<String> protectedKeys = const {},
    bool? expectedAudio,
    Set<String> audioPaths = const {},
  }) async {
    if ((action == UnifiedFileAction.delete) != (destination == null) ||
        (action != UnifiedFileAction.copy && destination == source) ||
        (action == UnifiedFileAction.rename &&
            FolderPathUtils.getParentFolderPath(source) !=
                FolderPathUtils.getParentFolderPath(destination!))) {
      throw ArgumentError.value(destination);
    }
    final protected = protectedSources.toSet();
    return DirectoryMode.read(() async {
      final store = await DirectoryMode.store('files');
      final entry = await store.planMutation(
        source,
        destination,
        copy: action == UnifiedFileAction.copy,
        protectedSources: protected,
        protectedKeys: protectedKeys,
        audioPaths: audioPaths,
      );
      final companion = entry.companion;
      final digest =
          companion == null ? null : await store.fingerprint(companion);
      Future<CatCatchMediaKind?> verifyKind(String? target) async {
        // DirectoryLibrary uses extension-only video classification on Web.
        if (kIsWeb || expectedAudio == null || entry.isFolder) return null;
        if (_ambiguous(source)) {
          return _verifyTracks(store, source, expectedAudio, target: target);
        } else if (source.toLowerCase().endsWith('.txt')) {
          // A new audio neighbor may not have reached the browser snapshot.
          await _verifyStandaloneText(store, source);
          if (target != null) await _verifyStandaloneText(store, target);
        }
        return null;
      }

      await verifyKind(entry.keepBothPath);
      final checkNeighbors = !kIsWeb &&
          expectedAudio != null &&
          !entry.isFolder &&
          source.toLowerCase().endsWith('.txt') &&
          _ambiguous(source.substring(0, source.length - 4));
      return UnifiedFilePlan._(
          action, entry, digest, verifyKind, checkNeighbors);
    });
  }

  static bool _ambiguous(String path) => const {
        'avi',
        'flv',
        'mov',
        'mpeg',
        'mpg'
      }.contains(DirectoryFileKindClassifier.extension(path));

  static Future<void> _verifyStandaloneText(
      DirectoryStore store, String path) async {
    final primary = path.substring(0, path.length - 4);
    if (!_ambiguous(primary)) return;
    final key = directoryPathKey(primary);
    final siblings =
        await store.list(FolderPathUtils.getParentFolderPath(path));
    for (final sibling in siblings) {
      if (!sibling.isFolder && directoryPathKey(sibling.path) == key) {
        await _verifyTracks(store, sibling.path, false);
      }
    }
  }

  static Future<bool> _hasCompanion(
      DirectoryStore store, String primary) async {
    final key = directoryPathKey('$primary.txt');
    final siblings =
        await store.list(FolderPathUtils.getParentFolderPath(primary));
    return siblings
        .any((entry) => !entry.isFolder && directoryPathKey(entry.path) == key);
  }

  static Future<CatCatchMediaKind> _verifyTracks(
      DirectoryStore store, String path, bool expectedAudio,
      {String? target}) async {
    final native = await store.nativePath(path);
    final probe = DirectoryLibrary.audioProbeOverrideForTesting ??
        catCatchMediaKindFromPath;
    final kind = native == null ? CatCatchMediaKind.other : await probe(native);
    if (kind == CatCatchMediaKind.other) {
      // An inconclusive native probe is safe for a primary transfer
      // only when there is no possible pairing on either side.
      if (target == null ||
          await _hasCompanion(store, path) ||
          await _hasCompanion(store, target)) {
        throw DirectoryEntryUnavailable(path);
      }
    } else if ((kind == CatCatchMediaKind.audio) != expectedAudio) {
      throw DirectoryEntryUnavailable(path);
    }
    return kind;
  }
}

class UnifiedFilePlan {
  UnifiedFilePlan._(this.action, this._entry, this.companionFingerprint,
      this._verify, this._checkNeighbors);
  final bool _checkNeighbors;
  final String? companionFingerprint;
  final Future<CatCatchMediaKind?> Function(String?) _verify;
  final UnifiedFileAction action;
  final DirectoryMutation _entry;
  String get source => _entry.source;
  String? get destination => _entry.destination;
  bool get isFolder => _entry.isFolder;
  String? get sourceVersion => _entry.sourceVersion;
  (String, DirectoryFileStat)? get companionSnapshot =>
      _entry.companionSnapshot;
  String? get keepBothPath => _entry.keepBothPath;
  bool get hasConflict => destination != keepBothPath;
  bool get canReplace => _entry.canReplace;
  bool matchesFolderSnapshot(Map<String, DirectoryFileStat?> expected) =>
      _entry.matchesFolderSnapshot(expected);

  /// Returns the actual path or null on skip/delete. A stale plan fails
  /// closed. The caller can plan again and obtain fresh confirmation.
  Future<String?> commit({
    UnifiedConflictPolicy policy = UnifiedConflictPolicy.keepBoth,
    Set<String> Function()? currentAudioPaths,
  }) async {
    if (hasConflict && policy == UnifiedConflictPolicy.skip) return null;
    final replace = policy == UnifiedConflictPolicy.replace;
    if (replace && !canReplace) throw DirectoryConflict(destination ?? source);
    final target = replace ? destination : keepBothPath;
    final copy = action == UnifiedFileAction.copy;
    final companion = _entry.companion;
    final nextCompanion = _entry.targetCompanion(target);
    return DirectoryMode.change(
      'files',
      copy ? target! : source,
      target,
      () async {
        final kind = await _verify(target);
        await _entry.commit(
            replace: replace,
            companionFingerprint: companionFingerprint,
            guardCompanionAbsence: kind == CatCatchMediaKind.other,
            probeMedia: _checkNeighbors || kind != null
                ? DirectoryLibrary.audioProbeOverrideForTesting ??
                    catCatchMediaKindFromPath
                : null,
            latestAudioPaths: currentAudioPaths?.call());
        return target;
      },
      replace: replace,
      companion: companion == null
          ? null
          : (from: copy ? nextCompanion! : companion, to: nextCompanion),
    );
  }
}
