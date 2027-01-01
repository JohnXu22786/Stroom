import '../utils/directory_store.dart';
import '../utils/folder_path_utils.dart';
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
        audioPaths: audioPaths,
      );
      return UnifiedFilePlan._(action, entry);
    });
  }
}

class UnifiedFilePlan {
  UnifiedFilePlan._(this.action, this._entry);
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
        await _entry.commit(replace: replace);
        return target;
      },
      replace: replace,
      companion: companion == null
          ? null
          : (from: copy ? nextCompanion! : companion, to: nextCompanion),
    );
  }
}
