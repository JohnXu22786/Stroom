import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/directory_mode.dart';

import 'package:stroom/utils/folder_path_utils.dart';
import 'package:stroom/utils/natural_sort.dart';

import 'constrained_text.dart';

// ============================================================================
// MediaPickerConfig — configuration for the unified media picker
// ============================================================================

/// Configuration for the unified media picker dialog.
///
/// [T] is the record type (e.g., [AudioRecord], [VideoRecord], [ImageRecord]).
class MediaPickerConfig<T> {
  /// Dialog title (e.g., '选择应用内录音', '选择应用内视频').
  final String title;

  /// Icon shown in the empty state.
  final IconData emptyIcon;

  /// Text shown when there are no records (e.g., '暂无录音', '暂无视频').
  final String emptyText;

  /// Icon shown for each file item.
  final IconData fileIcon;

  /// Color tint for the file icon.
  final Color? fileIconColor;

  /// Whether multi-select mode is enabled.
  ///
  /// In single-select mode (default), tapping an item immediately selects it
  /// and closes the dialog. In multi-select mode, checkboxes and a preview
  /// bar are shown, and the user must tap a confirm button.
  final bool multiSelect;

  /// Loads all records for display.
  final Future<List<T>> Function() loadRecords;

  /// Loads all folder paths for navigation.
  final Future<Set<String>> Function() loadFolders;

  /// Reads the raw bytes of a given record.
  ///
  /// Optional: callers that only need the record identity (e.g. resolving
  /// its storage path via [onRecordPicked] / [onRecordsPicked]) can omit it —
  /// selection then works without buffering the whole file.
  final Future<Uint8List?> Function(T record)? readFile;

  /// Returns the display name for a record (shown as the primary text).
  final String Function(T record) displayName;

  /// Builds the subtitle widget shown below the display name.
  ///
  /// Typically shows format, size, duration, etc.
  final Widget Function(T record) subtitleBuilder;

  /// Optional builder for a file thumbnail widget (e.g. a video thumbnail
  /// image shown instead of [fileIcon]). When non-null, this widget replaces
  /// the default icon in the file item tile.
  final Widget Function(T record)? thumbnailBuilder;

  /// Called with the selected record right before the dialog closes in
  /// single-select mode (awaited before the pop). Lets callers resolve the
  /// record's storage path or identity (the dialog's own result only
  /// carries file name + bytes). Not invoked in multi-select mode.
  final Future<void> Function(T record)? onRecordPicked;

  /// Called with the selected records right before the dialog closes in
  /// multi-select mode (awaited before the pop). Lets callers resolve each
  /// record's storage path or identity — the dialog's own result only
  /// carries file names + bytes.
  ///
  /// When provided together with a null [readFile], multi-select works in
  /// path-only mode: no file bytes are buffered, and the caller resolves
  /// the paths from the records. Not invoked in single-select mode.
  final Future<void> Function(List<T> records)? onRecordsPicked;

  const MediaPickerConfig({
    required this.title,
    required this.emptyIcon,
    required this.emptyText,
    required this.fileIcon,
    this.fileIconColor,
    this.multiSelect = false,
    required this.loadRecords,
    required this.loadFolders,
    this.readFile,
    required this.displayName,
    required this.subtitleBuilder,
    this.thumbnailBuilder,
    this.onRecordPicked,
    this.onRecordsPicked,
  });
}

// ============================================================================
// Public API
// ============================================================================

/// Shows a unified media picker dialog for selecting files from the app's
/// internal storage.
///
/// Returns a list of (fileName, bytes) entries for the selected files,
/// or null if the user cancels.
///
/// In single-select mode (default), the list will contain at most one entry.
/// In multi-select mode, the list may contain multiple entries.
Future<List<MapEntry<String, Uint8List>>?> showMediaPickerDialog<T>(
  BuildContext context,
  MediaPickerConfig<T> config,
) {
  return showDialog<List<MapEntry<String, Uint8List>>?>(
    context: context,
    useSafeArea: false,
    builder: (ctx) => _AppMediaPickerDialog<T>(config: config),
  );
}

// ============================================================================
// Internal dialog widget
// ============================================================================

class _AppMediaPickerDialog<T> extends StatefulWidget {
  final MediaPickerConfig<T> config;

  const _AppMediaPickerDialog({required this.config});

  @override
  State<_AppMediaPickerDialog<T>> createState() =>
      _AppMediaPickerDialogState<T>();
}

class _AppMediaPickerDialogState<T> extends State<_AppMediaPickerDialog<T>> {
  List<T> _records = [];
  Set<String> _folders = {};
  bool _loading = true;
  String? _loadError;
  String _currentFolder = '';

  // Multi-selection state: key = recordId, value = (fileName, bytes)
  final Map<String, MapEntry<String, Uint8List>> _selectedItems = {};

  /// Record identity per selected key, in selection order — lets callers
  /// resolve storage paths via [MediaPickerConfig.onRecordsPicked] when
  /// the dialog runs in path-only multi-select mode (no bytes buffered).
  final Map<String, T> _selectedRecords = {};

  /// Guard flag to prevent double [Navigator.pop] calls (e.g., rapid taps).
  bool _resultDelivered = false;

  /// Pending read token per record. Removing/replacing a token invalidates its
  /// completion, such as when the user clears or toggles a selection.
  final Map<String, int> _pendingSelectionReads = {};
  int _nextSelectionReadToken = 0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final records = await widget.config.loadRecords();
      final folders = await widget.config.loadFolders();
      if (mounted) {
        setState(() {
          _records = List<T>.from(records);
          _folders = Set<String>.from(folders);
          _loading = false;
          _loadError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e.toString();
        });
      }
    }
  }

  bool get _isRoot => _currentFolder.isEmpty;

  List<String> get _subFolders {
    return FolderPathUtils.getChildFolderPaths(_currentFolder, _folders)
      ..sort(compareNatural);
  }

  List<T> get _currentFiles {
    return _records
        .where(
          (r) =>
              _isRoot ? _getFolder(r).isEmpty : _getFolder(r) == _currentFolder,
        )
        .toList()
      ..sort(
        (a, b) => compareNatural(
          widget.config.displayName(a),
          widget.config.displayName(b),
        ),
      );
  }

  String _getFolder(T record) {
    // Use the folderPath getter if available via reflection.
    // We use dynamic access since T is generic.
    // All our record types (ImageRecord, AudioRecord, VideoRecord) have a
    // `folder` field.
    final dynamic r = record;
    return (r.folder as String?) ?? '';
  }

  String _getRecordId(T record) {
    final dynamic r = record;
    return (r.id as String?) ?? '';
  }

  void _navigateToFolder(String folder) {
    setState(() => _currentFolder = folder);
  }

  void _navigateBack() {
    final parent = FolderPathUtils.getParentFolderPath(_currentFolder);
    setState(() => _currentFolder = parent);
  }

  bool _isSelected(String recordId) => _selectedItems.containsKey(recordId);

  Future<void> _toggleSelection(T record) async {
    final key = _getRecordId(record);
    if (_selectedItems.containsKey(key)) {
      setState(() {
        _selectedItems.remove(key);
        _selectedRecords.remove(key);
      });
      return;
    }
    if (_pendingSelectionReads.containsKey(key)) {
      if (widget.config.multiSelect) {
        setState(() => _pendingSelectionReads.remove(key));
      }
      return;
    }

    // Read the file data (skipped entirely in path-only mode — the caller
    // provided no readFile, so single-select resolves via onRecordPicked
    // and multi-select resolves via onRecordsPicked).
    Uint8List? readData;
    final readFile = widget.config.readFile;
    if (readFile != null) {
      final readToken = ++_nextSelectionReadToken;
      setState(() => _pendingSelectionReads[key] = readToken);
      try {
        readData = await readFile(record);
      } catch (_) {}
      if (!mounted || _pendingSelectionReads[key] != readToken) return;
      setState(() => _pendingSelectionReads.remove(key));
      if (readData == null || readData.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(DirectoryMode.enabled
                ? AppLocalizations.of(context)!
                    .taskFlowUiSelectedFilesUnavailable(1)
                : AppLocalizations.of(context)!.appMediaUnreadable),
          ),
        );
        return;
      }
    }

    final fileName = widget.config.displayName(record);

    if (!widget.config.multiSelect) {
      // Single-select: close immediately with the result. The callback
      // (e.g. path resolution) runs first; a throwing callback must not
      // leave the dialog hanging open.
      try {
        await widget.config.onRecordPicked?.call(record);
      } catch (e) {
        debugPrint('[MediaPicker] onRecordPicked failed: $e');
      }
      if (mounted && !_resultDelivered) {
        _resultDelivered = true;
        Navigator.of(context)
            .pop([if (readData != null) MapEntry(fileName, readData)]);
      }
      return;
    }

    // Multi-select is byte-based unless path-only mode is enabled (no
    // readFile but an onRecordsPicked resolver is provided).
    if (readData == null && widget.config.onRecordsPicked == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.appMediaUnreadable),
          ),
        );
      }
      return;
    }
    final data = readData ?? Uint8List(0);
    setState(() {
      _selectedItems[key] = MapEntry(fileName, data);
      _selectedRecords[key] = record;
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedItems.clear();
      _selectedRecords.clear();
      _pendingSelectionReads.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasSelection = _selectedItems.isNotEmpty;
    final mediaQuery = MediaQuery.of(context);
    final view = View.of(context);
    final viewportWidth = view.physicalSize.width / view.devicePixelRatio;
    // Bound the clear action only when scaled text needs a finite slot; its
    // ConstrainedText keeps the full label accessible and reveals clipped text.
    final clearActionMaxWidth = mediaQuery.textScaler.scale(1) > 1
        ? viewportWidth * 0.36
        : viewportWidth;

    return PopScope(
      canPop: _isRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isRoot) {
          _navigateBack();
        }
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(
          title: ConstrainedText(
            widget.config.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () {
              if (!_resultDelivered) {
                _resultDelivered = true;
                Navigator.of(context).pop(null);
              }
            },
          ),
          actions: [
            if (widget.config.multiSelect && hasSelection)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: clearActionMaxWidth),
                child: TextButton(
                  key: const Key('media_picker_clear_btn'),
                  onPressed: _clearSelection,
                  child: ConstrainedText(
                    AppLocalizations.of(context)!
                        .appMediaClearSelection(_selectedItems.length),
                    style: TextStyle(color: cs.primary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            // Folder path indicator
            if (!_isRoot)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder,
                      size: 14,
                      color: cs.primary.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ConstrainedText(
                        _currentFolder,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),

            // Content
            Expanded(child: _buildContent(cs)),

            // Preview bar (multi-select only)
            if (widget.config.multiSelect && hasSelection) _buildPreviewBar(cs),

            // Confirm button (multi-select only)
            if (widget.config.multiSelect)
              SafeArea(
                top: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    border: Border(
                      top: BorderSide(color: cs.outlineVariant, width: 0.5),
                    ),
                  ),
                  child: FilledButton.icon(
                    key: const Key('media_picker_confirm_btn'),
                    onPressed:
                        _resultDelivered || _pendingSelectionReads.isNotEmpty
                            ? null
                            : () async {
                                // Guard re-entrancy synchronously BEFORE the
                                // await: a second tap while the resolver runs
                                // must not re-enter and double-pop.
                                if (_resultDelivered ||
                                    _pendingSelectionReads.isNotEmpty) {
                                  return;
                                }
                                _resultDelivered = true;
                                // Path resolution (onRecordsPicked) runs before
                                // the pop; a throwing resolver must not leave
                                // the dialog hanging open.
                                try {
                                  await widget.config.onRecordsPicked?.call(
                                    _selectedRecords.values.toList(),
                                  );
                                } catch (e) {
                                  debugPrint(
                                    '[MediaPicker] onRecordsPicked failed: $e',
                                  );
                                }
                                if (!context.mounted) return;
                                Navigator.of(context)
                                    .pop(_selectedItems.values.toList());
                              },
                    icon: const Icon(Icons.check, size: 18),
                    label: ConstrainedText(
                      hasSelection
                          ? AppLocalizations.of(context)!
                              .appMediaConfirmSelectionCount(
                              _selectedItems.length,
                            )
                          : AppLocalizations.of(context)!
                              .appMediaConfirmSelection,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(ColorScheme cs) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_loadError case final error?) {
      final l10n = AppLocalizations.of(context)!;
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.appMediaLoadError(error),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.error),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _loadData,
                      icon: const Icon(Icons.refresh),
                      label: ConstrainedText(
                        l10n.actionRetry,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final subFolders = _subFolders;
    final files = _currentFiles;
    final hasContent = subFolders.isNotEmpty || files.isNotEmpty;

    if (!hasContent) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _isRoot ? widget.config.emptyIcon : Icons.folder_open_outlined,
              size: 48,
              color: cs.onSurfaceVariant.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 12),
            Text(
              _isRoot
                  ? widget.config.emptyText
                  : AppLocalizations.of(context)!.appMediaEmptyFolder,
              style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        // Back item
        if (!_isRoot) _buildBackItem(cs),

        // Folders
        for (final folder in subFolders) _buildFolderItem(cs, folder),

        // Files
        ...files.map((r) => _buildFileItem(cs, r)),
      ],
    );
  }

  Widget _buildBackItem(ColorScheme cs) {
    final parent = FolderPathUtils.getParentFolderPath(_currentFolder);
    return Card(
      key: const Key('media_picker_back_item'),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        onTap: _navigateBack,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.arrow_back, size: 20, color: cs.primary),
              const SizedBox(width: 12),
              Expanded(
                child: ConstrainedText(
                  parent.isEmpty
                      ? AppLocalizations.of(context)!.appMediaRoot
                      : AppLocalizations.of(context)!.appMediaParentFolder(
                          FolderPathUtils.getFolderBaseName(parent),
                        ),
                  style: TextStyle(fontSize: 15, color: cs.primary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ConstrainedText(
                    FolderPathUtils.getFolderBaseName(_currentFolder),
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFolderItem(ColorScheme cs, String folderPath) {
    final baseName = FolderPathUtils.getFolderBaseName(folderPath);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        onTap: () => _navigateToFolder(folderPath),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Center(
                  child: Icon(
                    Icons.folder_outlined,
                    size: 22,
                    color: Colors.amber,
                  ),
                ),
              ),
              Expanded(
                child: ConstrainedText(
                  baseName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileItem(ColorScheme cs, T record) {
    final recordId = _getRecordId(record);
    final isSelected = _isSelected(recordId);
    final showCheckbox = widget.config.multiSelect;

    final iconColor = widget.config.fileIconColor ?? cs.primary;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        onTap: () => _toggleSelection(record),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              // Checkbox (multi-select only)
              if (showCheckbox)
                SizedBox(
                  width: 44,
                  height: 44,
                  child: Checkbox(
                    value: isSelected,
                    onChanged: (_) => _toggleSelection(record),
                  ),
                ),
              // File icon
              Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: widget.config.thumbnailBuilder != null
                      ? null
                      : iconColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: widget.config.thumbnailBuilder != null
                    ? Clip.antiAlias
                    : Clip.none,
                child: widget.config.thumbnailBuilder != null
                    ? widget.config.thumbnailBuilder!(record)
                    : Center(
                        child: Icon(
                          widget.config.fileIcon,
                          size: 22,
                          color: iconColor,
                        ),
                      ),
              ),
              // File info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConstrainedText(
                      widget.config.displayName(record),
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 15,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    widget.config.subtitleBuilder(record),
                  ],
                ),
              ),
              if (!showCheckbox)
                Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  // ====================================================================
  // Preview bar (multi-select only)
  // ====================================================================

  double _previewChipHeight(String label, ColorScheme cs) {
    final style = DefaultTextStyle.of(context).style.merge(
          TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
        );
    // The 0.5 dp border and 4 dp padding leave 63 dp from the 72 dp chip.
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: 63);
    final visibleLineHeight = painter.computeLineMetrics().take(3).fold<double>(
          0,
          (height, line) => height + line.height,
        );
    return math.max(72, visibleLineHeight + 9);
  }

  Widget _buildPreviewBar(ColorScheme cs) {
    final items = _selectedItems.entries.toList();
    final chipHeights =
        items.map((item) => _previewChipHeight(item.value.key, cs)).toList();
    final previewHeight = chipHeights.fold<double>(
      72,
      (height, chipHeight) => math.max(height, chipHeight),
    );
    final headerBottomPadding =
        MediaQuery.textScalerOf(context).scale(1) > 1 ? 8.0 : 2.0;

    return Container(
      key: const Key('media_picker_preview_bar'),
      constraints: const BoxConstraints(minHeight: 106),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(top: BorderSide(color: cs.outlineVariant, width: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, 6, 12, headerBottomPadding),
            child: Text(
              AppLocalizations.of(context)!.appMediaSelectedFiles(items.length),
              style: TextStyle(
                fontSize: 11,
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          SizedBox(
            height: previewHeight,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final mapEntry = items[index];
                final entry = mapEntry.value;
                return _PreviewChip(
                  label: entry.key,
                  height: chipHeights[index],
                  onRemove: () {
                    setState(() {
                      _selectedItems.remove(mapEntry.key);
                      // Keep the record map in sync — the confirm handler
                      // resolves paths from _selectedRecords, so a chip
                      // removal must drop the record too.
                      _selectedRecords.remove(mapEntry.key);
                    });
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ====================================================================
// Preview chip for the preview bar
// ====================================================================

class _PreviewChip extends StatelessWidget {
  final String label;
  final double height;
  final VoidCallback onRemove;

  const _PreviewChip({
    required this.label,
    required this.height,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      width: 72,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            key: const Key('media_picker_preview_chip'),
            height: height,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outlineVariant, width: 0.5),
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: ConstrainedText(
                  label,
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          // Remove button
          Positioned(
            top: -6,
            right: -6,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: cs.error,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.close, size: 12, color: cs.onError),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
