import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/directory_mode.dart';
import '../utils/directory_store.dart';
import '../utils/folder_path_utils.dart';
import 'constrained_text.dart';

enum UnifiedDestinationOperation { copy, move }

// A popped route stays mounted during its exit animation. A late callback
// must never return a result through the dialog beneath it.
void _finish<T>(BuildContext context, [T? result]) {
  if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
    Navigator.pop(context, result);
  }
}

/// All paths are relative to files. Root is '', cancellation is null.
/// Creating a directory never confirms or executes the transfer.
/// For a mixed selection the caller skips items already in the move target.
Future<String?> showUnifiedDestinationPanel(
  BuildContext context, {
  required String initialFolder,
  required UnifiedDestinationOperation operation,
  required Iterable<String> sourceFolders,
  required Iterable<String> sourceFiles,
  required int count,
}) {
  final folders = sourceFolders.map(directoryPathKey).toSet();
  return showDialog<String>(
    context: context,
    builder: (context) => _DestinationPanel(
      initialFolder: initialFolder,
      operation: operation,
      count: count,
      folders: folders,
      parents: [...folders, ...sourceFiles.map(directoryPathKey)]
          .map(FolderPathUtils.getParentFolderPath)
          .toSet(),
    ),
  );
}

class _DestinationPanel extends StatefulWidget {
  const _DestinationPanel(
      {required this.initialFolder,
      required this.operation,
      required this.count,
      required this.folders,
      required this.parents});
  final String initialFolder;
  final UnifiedDestinationOperation operation;
  final int count;
  final Set<String> folders;
  final Set<String> parents;

  @override
  State<_DestinationPanel> createState() => _DestinationPanelState();
}

class _DestinationPanelState extends State<_DestinationPanel> {
  late String folder = widget.initialFolder;
  late final StreamSubscription<DirectoryChange> changes;
  List<String> folders = [];
  final listing = ValueNotifier(const AsyncSnapshot<Set<String>>.waiting());
  Object? get failure => listing.value.error;
  bool loading = true;
  bool refreshing = false;
  bool showAncestors = false;
  int generation = 0;

  bool blocked(String path) {
    final key = directoryPathKey(path);
    return widget.folders
        .any((source) => key == source || key.startsWith('$source/'));
  }

  @override
  void initState() {
    super.initState();
    changes = DirectoryMode.changes.listen((event) {
      if (event.root == 'files' || event.root == '*') {
        load(folder, background: true);
      }
    });
    load(folder);
  }

  @override
  void dispose() {
    changes.cancel();
    listing.dispose();
    super.dispose();
  }

  Future<void> load(String path, {bool background = false}) async {
    final request = ++generation;
    setState(() {
      refreshing = background && !loading && failure == null;
      if (!refreshing) {
        folder = path;
        loading = true;
        showAncestors = false;
      }
      listing.value = const AsyncSnapshot.waiting();
    });
    try {
      final entries = await DirectoryMode.read(
          () async => (await DirectoryMode.store('files')).list(path));
      if (!mounted || request != generation) return;
      setState(() {
        listing.value = AsyncSnapshot.withData(ConnectionState.done,
            entries.map((e) => directoryPathKey(e.path)).toSet());
        folders = [
          for (final e in entries)
            if (e.isFolder) e.path
        ]..sort();
        loading = false;
        refreshing = false;
      });
    } catch (error) {
      if (!mounted || request != generation) return;
      setState(() {
        listing.value = AsyncSnapshot.withError(ConnectionState.done, error);
        loading = false;
        refreshing = false;
      });
    }
  }

  bool get ready =>
      !loading && !refreshing && failure == null && !blocked(folder);

  bool get sameParent =>
      widget.operation == UnifiedDestinationOperation.move &&
      widget.parents.length == 1 &&
      widget.parents.contains(directoryPathKey(folder));

  void confirm() {
    if (ready && !sameParent) _finish(context, folder);
  }

  Future<void> create() async {
    if (!ready || ModalRoute.of(context)?.isCurrent != true) return;
    final parent = folder;
    final created = await showDialog<String>(
      context: context,
      builder: (_) =>
          _NewFolder(parent: parent, listing: listing, blocked: blocked),
    );
    if (mounted && created != null) await load(created);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final move = widget.operation == UnifiedDestinationOperation.move;
    final action = move ? l.fileManagerMove : l.fileManagerCopy;
    final unavailable = blocked(folder);
    final parent = FolderPathUtils.getParentFolderPath(folder);
    final ancestors = <String>[];
    for (var p = parent;
        p.isNotEmpty;
        p = FolderPathUtils.getParentFolderPath(p)) {
      ancestors.add(p);
    }

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.all(12),
      constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: math.min(640, MediaQuery.sizeOf(context).height * .88)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: CustomScrollView(
            key: ValueKey(folder),
            shrinkWrap: true,
            slivers: [
              SliverToBoxAdapter(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        ConstrainedText(action,
                            useNaturalWidthLayout: true,
                            style: theme.textTheme.titleLarge,
                            maxLines: 1),
                        ConstrainedText(
                            l.fileManagerSelectedItems(widget.count),
                            useNaturalWidthLayout: true,
                            maxLines: 1,
                            style: theme.textTheme.labelLarge
                                ?.copyWith(color: theme.colorScheme.primary)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      IconButton(
                          tooltip: l.folderPickerRoot,
                          icon: const Icon(Icons.home_outlined),
                          onPressed: folder.isEmpty ? null : () => load('')),
                      if (ancestors.isNotEmpty)
                        IconButton(
                            tooltip: l.fileManagerAncestorFolders,
                            icon: const Icon(Icons.more_horiz),
                            isSelected: showAncestors,
                            onPressed: () =>
                                setState(() => showAncestors = !showAncestors)),
                      Expanded(
                          child: ConstrainedText(
                              folder.isEmpty
                                  ? l.folderPickerRoot
                                  : folder.split('/').last,
                              maxLines: 1,
                              style: theme.textTheme.titleMedium)),
                      IconButton(
                          tooltip: l.folderPickerBack,
                          icon: const Icon(Icons.arrow_upward),
                          onPressed:
                              folder.isEmpty ? null : () => load(parent)),
                    ]),
                    if (showAncestors)
                      for (final path in ancestors.reversed)
                        ListTile(
                            title: ConstrainedText(path, maxLines: 1),
                            onTap: () => load(path)),
                    OutlinedButton.icon(
                        onPressed: ready ? create : null,
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: ConstrainedText(l.fileManagerCreateFolder,
                            maxLines: 1)),
                    if (unavailable || sameParent)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                              unavailable
                                  ? l.destinationBlocked
                                  : l.destinationSameParent,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant))),
                    if (refreshing)
                      const SizedBox(
                          height: 16,
                          child: Center(child: LinearProgressIndicator()))
                    else
                      const Divider(),
                    if (loading)
                      const LinearProgressIndicator()
                    else if (failure != null) ...[
                      Text(l.folderPickerRefreshFailed(failure.toString()),
                          style: TextStyle(color: theme.colorScheme.error)),
                      TextButton(
                          onPressed: () => load(folder),
                          child: ConstrainedText(l.actionRetry)),
                    ] else if (folders.isEmpty)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Text(l.folderPickerNoFolders,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: theme.colorScheme.onSurfaceVariant))),
                  ])),
              if (!loading && failure == null)
                SliverList.builder(
                    itemCount: folders.length,
                    itemBuilder: (context, index) {
                      final path = folders[index];
                      final disabled = blocked(path);
                      return ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        enabled: !disabled,
                        leading: Icon(Icons.folder,
                            color: disabled ? null : Colors.amber),
                        title:
                            ConstrainedText(path.split('/').last, maxLines: 1),
                        trailing:
                            Icon(disabled ? Icons.block : Icons.chevron_right),
                        onTap: disabled ? null : () => load(path),
                      );
                    }),
            ],
          )),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Flexible(
                child: TextButton(
                    onPressed: () => _finish(context),
                    child: ConstrainedText(l.cancel, maxLines: 1))),
            const SizedBox(width: 8),
            Flexible(
                child: FilledButton(
                    onPressed: ready && !sameParent ? confirm : null,
                    child: ConstrainedText(action, maxLines: 1))),
          ]),
        ]),
      ),
    );
  }
}

class _NewFolder extends StatefulWidget {
  const _NewFolder(
      {required this.parent, required this.listing, required this.blocked});
  final String parent;
  final ValueNotifier<AsyncSnapshot<Set<String>>> listing;
  final bool Function(String) blocked;

  @override
  State<_NewFolder> createState() => _NewFolderState();
}

class _NewFolderState extends State<_NewFolder> {
  final controller = TextEditingController();
  bool saving = false;
  Object? error;

  String get path => widget.parent.isEmpty
      ? controller.text
      : '${widget.parent}/${controller.text}';

  String? validate(AppLocalizations l) {
    final state = widget.listing.value;
    if (state.hasError) {
      return l.folderPickerRefreshFailed(state.error.toString());
    }
    if (controller.text.contains('/') || !DirectoryStore.isValidPath(path)) {
      return l.destinationInvalidName;
    }
    if (widget.blocked(path)) return l.destinationBlocked;
    if (error is DirectoryConflict ||
        state.data?.contains(directoryPathKey(path)) == true) {
      return l.destinationNameTaken;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.listing.addListener(_revalidate);
  }

  void _revalidate() {
    setState(() {
      if (error is DirectoryConflict) error = null;
    });
  }

  @override
  void dispose() {
    widget.listing.removeListener(_revalidate);
    controller.dispose();
    super.dispose();
  }

  void cancel() {
    if (!saving) _finish(context);
  }

  Future<void> save() async {
    if (saving ||
        ModalRoute.of(context)?.isCurrent != true ||
        !widget.listing.value.hasData ||
        validate(AppLocalizations.of(context)!) != null) {
      return;
    }
    final target = path;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final created = await DirectoryMode.change(
          'files',
          target,
          target,
          () async => (await DirectoryMode.store('files'))
              .createFolder(target, exact: true));
      if (mounted) _finish(context, created);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e;
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final compact = MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        260;
    final invalid = validate(l);
    final message = controller.text.isEmpty && !widget.listing.value.hasError
        ? null
        : invalid ??
            (error == null
                ? null
                : l.folderPickerCreateFailed(error.toString()));
    // Back and barrier dismissals must consult the current write state,
    // including the frame in which the user submitted the name.
    return PopScope<String>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) cancel();
      },
      child: Dialog(
        alignment: Alignment.topCenter,
        constraints: const BoxConstraints(maxWidth: 480),
        insetPadding: const EdgeInsets.all(12),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compact) ...[
                  ConstrainedText(l.fileManagerCreateFolder,
                      maxLines: 1,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 16),
                ],
                TextField(
                  autofocus: true,
                  controller: controller,
                  readOnly: saving,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    label: ConstrainedText(l.batchDlgFolderName, maxLines: 1),
                    error: message == null
                        ? null
                        : Semantics(liveRegion: true, child: Text(message)),
                  ),
                  onChanged: (_) => setState(() => error = null),
                  onSubmitted: (_) => save(),
                ),
                if (saving ||
                    widget.listing.value.connectionState ==
                        ConnectionState.waiting)
                  const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                  TextButton(
                      onPressed: saving ? null : cancel,
                      child: ConstrainedText(l.cancel, maxLines: 1)),
                  FilledButton(
                      onPressed: saving ||
                              !widget.listing.value.hasData ||
                              invalid != null
                          ? null
                          : save,
                      child: ConstrainedText(l.fileManagerCreate, maxLines: 1)),
                ]),
              ]),
        ),
      ),
    );
  }
}

enum UnifiedConflictAction { keepBoth, skip, replace }

typedef UnifiedConflictDecision = ({
  UnifiedConflictAction action,
  bool applyToRemaining
});

/// A null result cancels the batch. Recheck eligibility before reusing a
/// replacement decision, including when applying it to later conflicts.
Future<UnifiedConflictDecision?> showUnifiedConflictDialog(
  BuildContext context, {
  required String name,
  required bool canReplace,
  bool hasRemaining = false,
}) {
  var choice = UnifiedConflictAction.keepBoth;
  var apply = false;
  return showDialog<UnifiedConflictDecision>(
    context: context,
    builder: (context) => StatefulBuilder(builder: (context, update) {
      final l = AppLocalizations.of(context)!;
      final colors = Theme.of(context).colorScheme;
      Future<void> confirm() async {
        if (ModalRoute.of(context)?.isCurrent != true) return;
        final decision = (action: choice, applyToRemaining: apply);
        if (decision.action == UnifiedConflictAction.replace) {
          if (!canReplace) return;
          final accepted = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              scrollable: true,
              insetPadding: const EdgeInsets.all(16),
              title: ConstrainedText(l.taskFlowUiReplace, maxLines: 2),
              content: Text(
                  '$name\n\n${decision.applyToRemaining ? l.destinationReplaceAllWarning : l.destinationReplaceWarning}'),
              actions: [
                TextButton(
                    onPressed: () => _finish(context),
                    child: ConstrainedText(l.cancel)),
                FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: colors.error,
                        foregroundColor: colors.onError),
                    onPressed: () => _finish(context, true),
                    child: ConstrainedText(l.taskFlowUiReplace)),
              ],
            ),
          );
          if (!context.mounted || accepted != true) return;
        }
        _finish(context, decision);
      }

      return AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.all(16),
        title: ConstrainedText(l.destinationConflictTitle, maxLines: 2),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name),
              RadioGroup<UnifiedConflictAction>(
                groupValue: choice,
                onChanged: (value) => update(() => choice = value!),
                child: Column(children: [
                  RadioListTile(
                      value: UnifiedConflictAction.keepBoth,
                      contentPadding: EdgeInsets.zero,
                      title:
                          ConstrainedText(l.destinationKeepBoth, maxLines: 2)),
                  RadioListTile(
                      value: UnifiedConflictAction.skip,
                      contentPadding: EdgeInsets.zero,
                      title: ConstrainedText(l.skip, maxLines: 2)),
                  if (canReplace) ...[
                    const Divider(),
                    RadioListTile(
                        value: UnifiedConflictAction.replace,
                        contentPadding: EdgeInsets.zero,
                        fillColor: WidgetStatePropertyAll(colors.error),
                        title: ConstrainedText(l.taskFlowUiReplace,
                            maxLines: 2,
                            style: TextStyle(color: colors.error))),
                  ],
                ]),
              ),
              if (hasRemaining)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: apply,
                  onChanged: (value) => update(() => apply = value!),
                  title: Text(l.destinationApplyRemaining),
                ),
            ]),
        actions: [
          TextButton(
              onPressed: () => _finish(context),
              child: ConstrainedText(l.cancel)),
          FilledButton(
              onPressed: confirm, child: ConstrainedText(l.actionConfirm)),
        ],
      );
    }),
  );
}
