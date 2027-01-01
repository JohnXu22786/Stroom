import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../services/unified_file_operations.dart';
import '../utils/directory_file_kind.dart';
import '../utils/directory_store.dart';
import '../utils/folder_path_utils.dart';
import 'unified_destination_panel.dart';

/// Only probe segment boundaries, even with thousands of selected roots.
bool hasTransferAncestor(String path, bool Function(String) contains) {
  var slash = path.lastIndexOf('/');
  while (slash > 0) {
    if (contains(path.substring(0, slash))) return true;
    slash = path.lastIndexOf('/', slash - 1);
  }
  return false;
}

/// Completed maps original paths to published paths, even on partial failure.
/// Skipped lists intentional skips, excluding unprocessed items.
typedef UnifiedTransferResult = ({
  Map<String, String> completed,
  List<String> skipped,
  bool cancelled,
  String? failedSource,
  Object? error,
});

/// Collect all conflict decisions before committing any transfers. Creating
/// folders in the destination panel is an independent, confirmed action.
Future<UnifiedTransferResult> showUnifiedTransfer(
  BuildContext context, {
  required String initialFolder,
  required UnifiedDestinationOperation operation,
  required Iterable<String> sourceFolders,
  required Iterable<String> sourceFiles,
  String? destinationFolder,
  Set<String> audioPaths = const {},
  Map<String, (bool, String?)>? expectedSources,
  Map<String, Map<String, DirectoryFileStat?>>? expectedFolderTrees,
  Map<String, (String, DirectoryFileStat)?>? expectedCompanions,
  bool Function()? canContinue,
  ValueChanged<String>? onMoved,
}) async {
  final completed = <String, String>{};
  final skipped = <String>[];
  String? current;
  UnifiedTransferResult result({bool cancelled = false, Object? error}) => (
        completed: completed,
        skipped: skipped,
        cancelled: cancelled,
        failedSource: error == null ? null : current,
        error: error,
      );

  bool active() =>
      context.mounted &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      (canContinue?.call() ?? true);

  try {
    final folders = sourceFolders.toSet();
    final files = sourceFiles.toSet();
    final sources = {...folders, ...files};
    if (sources.isEmpty || folders.intersection(files).isNotEmpty) {
      throw ArgumentError.value(sources);
    }
    for (final source in sources) {
      current = source;
      if (hasTransferAncestor(source, folders.contains)) {
        throw ArgumentError.value(source);
      }
    }
    current = null;
    if (!active()) return result(cancelled: true);
    final folder = destinationFolder ??
        await showUnifiedDestinationPanel(
          context,
          initialFolder: initialFolder,
          operation: operation,
          sourceFolders: folders,
          sourceFiles: files,
          count: sources.length,
        );
    if (folder == null || !active()) return result(cancelled: true);

    final move = operation == UnifiedDestinationOperation.move;
    final reserved = {...sources};
    final pending = <(UnifiedFilePlan, UnifiedConflictPolicy)>[];
    UnifiedConflictAction? remaining;
    for (final source in sources) {
      current = source;
      if (move && FolderPathUtils.getParentFolderPath(source) == folder) {
        skipped.add(source);
        continue;
      }
      final name = p.posix.basename(source);
      final plan = await UnifiedFileOperations.plan(
        move ? UnifiedFileAction.move : UnifiedFileAction.copy,
        source,
        destination: p.posix.join(folder, name),
        protectedSources: reserved,
        audioPaths: audioPaths,
      );
      if (!context.mounted || !active()) return result(cancelled: true);
      final expected = expectedSources?[source];
      if (plan.isFolder != folders.contains(source) ||
          expected != null &&
              (plan.isFolder != expected.$1 ||
                  plan.sourceVersion != expected.$2)) {
        throw DirectoryEntryUnavailable(source);
      }

      if (expectedCompanions != null &&
          expectedCompanions.containsKey(source) &&
          expectedCompanions[source] != plan.companionSnapshot) {
        throw DirectoryEntryUnavailable(source);
      }
      if (plan.isFolder && expectedFolderTrees != null) {
        final tree = expectedFolderTrees[source];
        if (tree == null || !plan.matchesFolderSnapshot(tree)) {
          throw DirectoryEntryUnavailable(source);
        }
      }

      final audio = !plan.isFolder &&
          DirectoryFileKindClassifier.matches(
            source,
            DirectoryFileKind.audio,
            audioPaths: audioPaths,
          );
      var policy = UnifiedConflictPolicy.keepBoth;
      if (plan.hasConflict) {
        // The service checks on-disk siblings for replacement eligibility.
        // A planned output may also occupy the audio companion path.
        final canReplace = plan.canReplace &&
            !(audio &&
                reserved
                    .map(directoryPathKey)
                    .contains(directoryPathKey('${plan.destination}.txt')));
        var action = remaining;
        if (action == null ||
            action == UnifiedConflictAction.replace && !canReplace) {
          final decision = await showUnifiedConflictDialog(
            context,
            name: name,
            canReplace: canReplace,
            hasRemaining: source != sources.last,
          );
          if (decision == null || !active()) return result(cancelled: true);
          action = decision.action;
          if (decision.applyToRemaining) remaining = action;
        }
        if (action == UnifiedConflictAction.skip) {
          skipped.add(source);
          continue;
        }
        if (action == UnifiedConflictAction.replace) {
          policy = UnifiedConflictPolicy.replace;
        }
      }

      // Later plans must see names that are not on disk yet, including
      // audio sidecars, and must never replace an earlier batch output.
      final target = policy == UnifiedConflictPolicy.replace
          ? plan.destination!
          : plan.keepBothPath!;
      reserved.add(target);
      if (audio) {
        reserved.add('$target.txt');
      }
      pending.add((plan, policy));
    }

    for (final (plan, policy) in pending) {
      if (!active()) return result(cancelled: true);
      current = plan.source;
      completed[plan.source] = (await plan.commit(policy: policy))!;
      if (move) {
        onMoved?.call(plan.source);
        final companion = plan.companionSnapshot;
        if (companion != null) onMoved?.call(companion.$1);
      }
    }
    return result();
  } catch (error) {
    return result(error: error);
  }
}
