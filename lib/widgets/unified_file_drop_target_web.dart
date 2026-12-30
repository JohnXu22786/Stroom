import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:web/web.dart' as web;

import 'unified_import_entry.dart';

/// Runs the same root collection path used by browser drops against entries.
/// Web tests use this to exercise batched readers without an OS drag gesture.
Future<({List<UnifiedImportEntry> entries, List<String> failures})>
    collectUnifiedWebDropRootsForTesting(
  List<web.FileSystemEntry> roots, {
  required String Function(String, Set<String>) uniqueRootName,
  bool Function()? shouldContinue,
}) =>
        _collectWebDropRoots(
          roots.map(_WebDropRoot.entry).toList(),
          uniqueRootName: uniqueRootName,
          shouldContinue: shouldContinue ?? () => true,
        );

/// Verifies the cancellation boundary used before a web drop reaches its
/// captured callback, without synthesizing an operating system drop gesture.
Future<void> deliverUnifiedWebDropRootsForTesting(
  List<web.FileSystemEntry> roots, {
  required String Function(String, Set<String>) uniqueRootName,
  required bool Function() shouldContinue,
  required Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  ) onDropWithCancellation,
}) =>
    _deliverWebDropRoots(
      roots.map(_WebDropRoot.entry).toList(),
      uniqueRootName: uniqueRootName,
      shouldContinue: shouldContinue,
      onDropWithCancellation: onDropWithCancellation,
    );

Future<({List<UnifiedImportEntry> entries, List<String> failures})>
    _collectWebDropRoots(
  List<_WebDropRoot> roots, {
  required String Function(String, Set<String>) uniqueRootName,
  required bool Function() shouldContinue,
}) async {
  final entries = <UnifiedImportEntry>[];
  final failures = <String>[];
  final rootNames = <String>{};
  var rootIndex = 0;
  for (final root in roots) {
    final currentIndex = rootIndex++;
    final topLevelFile =
        root.file != null || (root.entry != null && !root.entry!.isDirectory);
    final familyGroup =
        topLevelFile ? 'web-root-file-$currentIndex' : 'web-root-$currentIndex';
    if (!shouldContinue()) break;
    try {
      if (root.entry case final entry?) {
        final name = entry.isDirectory
            ? uniqueRootName(entry.name, rootNames)
            : entry.name;
        await _appendWebEntry(
          entries,
          entry,
          '',
          name,
          shouldContinue,
          familyGroup: familyGroup,
        );
        continue;
      }
      final file = root.file;
      if (file != null) {
        entries.add(
          UnifiedImportEntry.fileFromSource(file.name, () async {
            if (!shouldContinue()) {
              throw StateError('Drop target is no longer active');
            }
            final bytes = await _readFile(file);
            if (!shouldContinue()) {
              throw StateError('Drop target is no longer active');
            }
            return bytes;
          }, familyGroup: familyGroup),
        );
      }
    } catch (error) {
      final entry = root.entry;
      final name = entry?.name ?? root.file?.name ?? '';
      failures.add(name.isEmpty ? error.toString() : '$name: $error');
    }
  }
  return (entries: entries, failures: failures);
}

Future<void> _deliverWebDropRoots(
  List<_WebDropRoot> roots, {
  required String Function(String, Set<String>) uniqueRootName,
  required bool Function() shouldContinue,
  required Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  ) onDropWithCancellation,
}) async {
  final collected = await _collectWebDropRoots(
    roots,
    uniqueRootName: uniqueRootName,
    shouldContinue: shouldContinue,
  );
  if (!shouldContinue()) return;
  await onDropWithCancellation(
    collected.entries,
    shouldContinue,
    collected.failures,
  );
}

Future<void> _appendWebEntry(
  List<UnifiedImportEntry> entries,
  web.FileSystemEntry entry,
  String parent,
  String rootName,
  bool Function() shouldContinue, {
  required String familyGroup,
}) async {
  if (!shouldContinue()) return;
  final name = parent.isEmpty ? rootName : entry.name;
  final path = parent.isEmpty ? name : p.posix.join(parent, name);
  if (entry.isDirectory) {
    final directory = entry as web.FileSystemDirectoryEntry;
    entries.add(UnifiedImportEntry.folder(path));
    final reader = directory.createReader();
    while (true) {
      final batch = await _readEntries(reader);
      if (!shouldContinue() || batch.isEmpty) break;
      for (final child in batch) {
        if (!shouldContinue()) break;
        await _appendWebEntry(
          entries,
          child,
          path,
          child.name,
          shouldContinue,
          familyGroup: familyGroup,
        );
      }
    }
    return;
  }
  if (!entry.isFile) return;
  final file = entry as web.FileSystemFileEntry;
  entries.add(
    UnifiedImportEntry.fileFromSource(path, () async {
      if (!shouldContinue()) {
        throw StateError('Drop target is no longer active');
      }
      final source = await _readFileEntry(file);
      if (!shouldContinue()) {
        throw StateError('Drop target is no longer active');
      }
      final bytes = await _readFile(source);
      if (!shouldContinue()) {
        throw StateError('Drop target is no longer active');
      }
      return bytes;
    }, familyGroup: familyGroup),
  );
}

Future<List<web.FileSystemEntry>> _readEntries(
  web.FileSystemDirectoryReader reader,
) {
  final result = Completer<List<web.FileSystemEntry>>();
  reader.readEntries(
    (JSArray<web.FileSystemEntry> batch) {
      result.complete(batch.toDart);
    }.toJS,
    ((web.DOMException error) {
      result.completeError(StateError(error.message));
    }).toJS,
  );
  return result.future;
}

Future<web.File> _readFileEntry(web.FileSystemFileEntry entry) {
  final result = Completer<web.File>();
  entry.file(
    (web.File file) {
      result.complete(file);
    }.toJS,
    ((web.DOMException error) {
      result.completeError(StateError(error.message));
    }).toJS,
  );
  return result.future;
}

Future<Uint8List> _readFile(web.File file) async {
  final url = web.URL.createObjectURL(file);
  try {
    return await XFile(url, name: file.name).readAsBytes();
  } finally {
    web.URL.revokeObjectURL(url);
  }
}

Widget buildUnifiedWebDropTarget({
  required Widget child,
  required Future<void> Function(List<UnifiedImportEntry>) onDrop,
  required Future<void> Function(List<UnifiedImportEntry>) Function()?
      captureDropHandler,
  required Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  )? onDropWithCancellation,
  required Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  )
          Function()?
      captureDropHandlerWithCancellation,
  required ValueChanged<Object>? onDropError,
  required bool enabled,
  required String Function(String, Set<String>) uniqueRootName,
}) =>
    _WebDropTarget(
      enabled: enabled,
      onDrop: onDrop,
      captureDropHandler: captureDropHandler,
      onDropWithCancellation: onDropWithCancellation,
      captureDropHandlerWithCancellation: captureDropHandlerWithCancellation,
      onDropError: onDropError,
      uniqueRootName: uniqueRootName,
      child: child,
    );

class _WebDropTarget extends StatefulWidget {
  const _WebDropTarget({
    required this.enabled,
    required this.onDrop,
    required this.captureDropHandler,
    required this.onDropWithCancellation,
    required this.captureDropHandlerWithCancellation,
    required this.onDropError,
    required this.uniqueRootName,
    required this.child,
  });

  final bool enabled;
  final Future<void> Function(List<UnifiedImportEntry>) onDrop;
  final Future<void> Function(List<UnifiedImportEntry>) Function()?
      captureDropHandler;
  final Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  )? onDropWithCancellation;
  final Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  )
      Function()? captureDropHandlerWithCancellation;
  final ValueChanged<Object>? onDropError;
  final String Function(String, Set<String>) uniqueRootName;
  final Widget child;

  @override
  State<_WebDropTarget> createState() => _WebDropTargetState();
}

class _WebDropTargetState extends State<_WebDropTarget> {
  late final JSFunction _dragOverListener = _onDragOver.toJS;
  late final JSFunction _dropListener = _onDropEvent.toJS;
  int _dropEpoch = 0;

  @override
  void didUpdateWidget(covariant _WebDropTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) _dropEpoch++;
  }

  @override
  Widget build(BuildContext context) => widget.child;

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('dragover', _dragOverListener, true.toJS);
    web.window.addEventListener('drop', _dropListener, true.toJS);
  }

  @override
  void dispose() {
    web.window.removeEventListener('dragover', _dragOverListener, true.toJS);
    web.window.removeEventListener('drop', _dropListener, true.toJS);
    super.dispose();
  }

  void _onDragOver(web.Event event) {
    if (!widget.enabled || !event.isA<web.DragEvent>()) return;
    final drag = event as web.DragEvent;
    if (_contains(drag.clientX.toDouble(), drag.clientY.toDouble()) &&
        _hasFileTransferType(drag.dataTransfer)) {
      event.preventDefault();
    }
  }

  bool _hasFileTransferType(web.DataTransfer? transfer) {
    if (transfer == null) return false;
    try {
      return transfer.types.toDart.any(
        (type) => type.toDart.toLowerCase() == 'files',
      );
    } catch (error) {
      _reportError(error);
      return false;
    }
  }

  void _onDropEvent(web.Event event) {
    if (!widget.enabled || !event.isA<web.DragEvent>()) return;
    final drag = event as web.DragEvent;
    if (!_contains(drag.clientX.toDouble(), drag.clientY.toDouble())) return;
    final transfer = drag.dataTransfer;
    if (transfer == null) return;
    if (!_hasFileTransferType(transfer)) return;
    event.preventDefault();
    // The browser invalidates DataTransferItem access after the drop event.
    // Snapshot every file root before yielding to asynchronous traversal.
    final roots = _snapshotRoots(transfer);
    if (roots.isEmpty) return;
    unawaited(_handleDrop(roots));
  }

  bool _contains(double x, double y) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final local = box.globalToLocal(Offset(x, y));
    return box.paintBounds.contains(local);
  }

  List<_WebDropRoot> _snapshotRoots(web.DataTransfer? transfer) {
    if (transfer == null) return const [];
    final roots = <_WebDropRoot>[];
    try {
      final items = transfer.items;
      for (var index = 0; index < items.length; index++) {
        final item = items[index];
        if (item.kind != 'file') continue;
        final entry = item.webkitGetAsEntry();
        if (entry != null) {
          roots.add(_WebDropRoot.entry(entry));
          continue;
        }
        final file = item.getAsFile();
        if (file != null) roots.add(_WebDropRoot.file(file));
      }
    } catch (error) {
      roots.clear();
      _reportError(error);
      return const [];
    }
    final directoryPaths = <(web.FileSystem, String)>[];
    for (final root in roots) {
      final entry = root.entry;
      if (entry == null || !entry.isDirectory) continue;
      final path = _normalizedEntryPath(entry.fullPath);
      if (path.isNotEmpty) {
        directoryPaths.add((entry.filesystem, path));
      }
    }
    final seenEntries = <(web.FileSystem, String)>[];
    return roots.where((root) {
      final entry = root.entry;
      if (entry == null) return true;
      final path = _normalizedEntryPath(entry.fullPath);
      if (path.isNotEmpty &&
          directoryPaths.any(
            (directory) =>
                identical(directory.$1, entry.filesystem) &&
                directory.$2 != path &&
                path.startsWith('${directory.$2}/'),
          )) {
        return false;
      }
      if (path.isEmpty) return true;
      if (seenEntries.any(
        (seen) => identical(seen.$1, entry.filesystem) && seen.$2 == path,
      )) {
        return false;
      }
      seenEntries.add((entry.filesystem, path));
      return true;
    }).toList();
  }

  Future<void> _handleDrop(List<_WebDropRoot> roots) async {
    final dropEpoch = _dropEpoch;
    bool isActive() => mounted && widget.enabled && _dropEpoch == dropEpoch;
    try {
      final cancellationHandler =
          widget.captureDropHandlerWithCancellation?.call() ??
              widget.onDropWithCancellation;
      final handler = cancellationHandler == null
          ? widget.captureDropHandler?.call() ?? widget.onDrop
          : null;
      if (cancellationHandler != null) {
        await _deliverWebDropRoots(
          roots,
          uniqueRootName: widget.uniqueRootName,
          shouldContinue: isActive,
          onDropWithCancellation: cancellationHandler,
        );
        return;
      }
      final collected = await _collectWebDropRoots(
        roots,
        uniqueRootName: widget.uniqueRootName,
        shouldContinue: isActive,
      );
      if (!isActive()) return;
      if (collected.failures.isNotEmpty) {
        _reportError(
          StateError(collected.failures.join('\n')),
          shouldContinue: isActive,
        );
      }
      if (isActive()) await handler!(collected.entries);
    } catch (error) {
      _reportError(error, shouldContinue: isActive);
    }
  }

  String _normalizedEntryPath(String path) {
    var normalized = path.replaceAll('\\', '/');
    while (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  void _reportError(Object error, {bool Function()? shouldContinue}) {
    if (shouldContinue != null
        ? !shouldContinue()
        : !mounted || !widget.enabled) {
      return;
    }
    final callback = widget.onDropError;
    if (callback != null) {
      callback(error);
    } else {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          library: 'stroom unified file drop',
        ),
      );
    }
  }
}

class _WebDropRoot {
  const _WebDropRoot.entry(this.entry) : file = null;
  const _WebDropRoot.file(this.file) : entry = null;

  final web.FileSystemEntry? entry;
  final web.File? file;
}
