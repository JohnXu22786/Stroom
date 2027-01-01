import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:stroom/widgets/mermaid_canvas.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/dialogs/mermaid_preview_dialog.dart';
import 'package:stroom/utils/mermaid_folder_name_lock.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/widgets/folder_picker_dialog.dart';
import 'package:stroom/widgets/code_block_source_widget.dart';

/// Renders Mermaid source with the bundled Dart renderer.
///
/// The constructor retains the options used by existing chat and editor
/// callers. The editor's own canvas can render independently of this widget.
class MermaidRenderWidget extends StatefulWidget {
  final String mermaidCode;
  final double? height;
  final bool expand;
  final bool showToolbar;
  final bool showZoomControls;
  final bool? testOnlyShowSourceCode;
  final Future<Set<String>> Function()? testOnlyGetAllFolders;
  final VoidCallback? testOnlyBeforeMmdFolderNameLock;
  final Future<void> Function(String name)? testOnlyAfterMmdNameAllocation;
  final VoidCallback? testOnlyOnMmdSaveComplete;

  const MermaidRenderWidget({
    super.key,
    required this.mermaidCode,
    this.height,
    this.expand = false,
    this.showToolbar = true,
    this.showZoomControls = false,
    this.testOnlyShowSourceCode,
    this.testOnlyGetAllFolders,
    this.testOnlyBeforeMmdFolderNameLock,
    this.testOnlyAfterMmdNameAllocation,
    this.testOnlyOnMmdSaveComplete,
  });

  @override
  State<MermaidRenderWidget> createState() => _MermaidRenderWidgetState();
}

class _MermaidRenderWidgetState extends State<MermaidRenderWidget> {
  GlobalKey<MermaidCanvasState> _canvasKey = GlobalKey<MermaidCanvasState>();
  late bool _showSource = widget.testOnlyShowSourceCode ?? false;
  bool _isSaving = false;

  @override
  void didUpdateWidget(covariant MermaidRenderWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mermaidCode != oldWidget.mermaidCode ||
        widget.testOnlyShowSourceCode != oldWidget.testOnlyShowSourceCode) {
      _showSource = widget.testOnlyShowSourceCode ?? false;
    }
  }

  /// Saves the Mermaid source code as a .mmd file using [FolderPickerDialog]
  /// for folder selection and [TextManifest] for persistent storage.
  Future<void> _saveAsMmd() async {
    if (_isSaving) return;
    _isSaving = true;

    final content = widget.mermaidCode.trim();
    if (content.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.mermaidSaveEmpty),
          ),
        );
      }
      _isSaving = false;
      return;
    }

    late final Set<String> folders;
    try {
      folders = await (widget.testOnlyGetAllFolders?.call() ??
          TextManifest.getAllFolders(throwOnError: true));
    } catch (e) {
      _isSaving = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .mermaidFolderLoadFailed(e.toString()),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    if (!mounted) {
      _isSaving = false;
      return;
    }

    // Use first line of code as default filename suggestion
    final firstLine = content.split('\n').first.trim();
    final defaultName = firstLine.isNotEmpty ? firstLine : 'mermaid-diagram';

    // Local controller - will be garbage collected after _saveAsMmd completes.
    // Not explicitly disposed because the dialog's dismiss animation still
    // references it after showDialog returns.
    final fileNameController = TextEditingController(text: defaultName);

    final selectedFolder = await FolderPickerDialog.show(
      context,
      availableFolders: folders,
      title: AppLocalizations.of(context)!.mermaidSaveTitle,
      hintText: AppLocalizations.of(context)!.mermaidSaveHint,
      fileNameController: fileNameController,
      fileNameHintText: AppLocalizations.of(context)!.mermaidSaveFilenameHint,
      onCreateFolder: (name) async {
        await TextManifest.addFolder(name);
        return null;
      },
      onRefreshFolders: () async => TextManifest.getAllFolders(),
    );

    final enteredFileName = fileNameController.text.trim();
    const mmdExtension = '.mmd';
    final userFileName = enteredFileName.toLowerCase().endsWith(mmdExtension)
        ? enteredFileName.substring(
            0,
            enteredFileName.length - mmdExtension.length,
          )
        : enteredFileName;

    if (selectedFolder == null || !mounted) {
      _isSaving = false;
      return;
    }

    if (userFileName.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.mermaidFilenameEmpty),
          ),
        );
      }
      _isSaving = false;
      return;
    }

    try {
      final bytes = Uint8List.fromList(utf8.encode(content));
      final hash = computeTextHash(bytes);

      widget.testOnlyBeforeMmdFolderNameLock?.call();
      final finalName = await MermaidFolderNameLock.withLock(
        selectedFolder,
        () async {
          // Name selection and record insertion must be one serialized
          // operation so concurrent saves cannot choose the same visible name.
          final records = await TextManifest.loadRecordsUncached();
          var finalName = userFileName;
          var counter = 2;
          while (records.any(
            (r) => r.name == finalName && r.folder == selectedFolder,
          )) {
            finalName = '$userFileName ($counter)';
            counter++;
          }

          await widget.testOnlyAfterMmdNameAllocation?.call(finalName);
          await TextManifest.saveTextRecord(
            TextRecord(
              name: finalName,
              hash: hash,
              format: 'mmd',
              createdAt: DateTime.now(),
              size: bytes.length,
              folder: selectedFolder,
              textLength: content.length,
            ),
            content,
          );
          return finalName;
        },
      );

      widget.testOnlyOnMmdSaveComplete?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.mermaidSaveSuccess(
                selectedFolder.isEmpty
                    ? AppLocalizations.of(context)!.folderPickerRoot
                    : selectedFolder,
                finalName,
              ),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      _isSaving = false;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.mermaidSaveFailed(e.toString()),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      _isSaving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final empty = widget.mermaidCode.trim().isEmpty;
    final colors = Theme.of(context).colorScheme;
    final height = widget.expand ? double.infinity : widget.height ?? 240;
    return SizedBox(
        height: height,
        child: Stack(children: [
          Positioned.fill(
              child: ExcludeFocus(
                  excluding: _showSource,
                  child: Offstage(
                      offstage: !empty && _showSource,
                      child: empty
                          ? Center(
                              child: SingleChildScrollView(
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                  Icon(Icons.insert_chart_outlined,
                                      color: colors.onSurfaceVariant),
                                  const SizedBox(height: 8),
                                  Text(strings.mermaidEmptyPlaceholder,
                                      textAlign: TextAlign.center),
                                ])))
                          : MermaidCanvas(
                              key: _canvasKey,
                              source: widget.mermaidCode,
                              showZoomControls: widget.showZoomControls ||
                                  (widget.expand && widget.showToolbar),
                              errorBuilder: (context, error) =>
                                  _buildErrorWidget(
                                      colors, error.toString()))))),
          if (!empty && widget.showToolbar && !_showSource)
            Align(
                alignment: AlignmentDirectional.topEnd,
                child: Material(
                    color: colors.surface.withValues(alpha: .88),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                            color: colors.outlineVariant.withValues(alpha: .45),
                            width: 0.5)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          tooltip: strings.mermaidFullscreen,
                          onPressed: () => showMermaidPreviewDialog(
                              context: context,
                              mermaidCode: widget.mermaidCode),
                          icon: const Icon(Icons.fullscreen)),
                      PopupMenuButton<String>(
                          useRootNavigator: true,
                          clipBehavior: Clip.antiAlias,
                          tooltip:
                              MaterialLocalizations.of(context).showMenuTooltip,
                          icon: const Icon(Icons.more_horiz, size: 22),
                          onSelected: (action) {
                            if (action == 'zoom_in') {
                              _canvasKey.currentState?.zoomIn();
                            } else if (action == 'zoom_out') {
                              _canvasKey.currentState?.zoomOut();
                            } else if (action == 'fit') {
                              _canvasKey.currentState?.fit();
                            } else if (action == 'save') {
                              _saveAsMmd();
                            } else if (action == 'source') {
                              setState(() => _showSource = true);
                            }
                          },
                          itemBuilder: (context) => [
                                if (!widget.expand) ...[
                                  PopupMenuItem(
                                      value: 'zoom_in',
                                      child: ListTile(
                                          leading: const Icon(Icons.zoom_in),
                                          title: Text(strings.mermaidZoomIn),
                                          contentPadding: EdgeInsets.zero,
                                          visualDensity:
                                              VisualDensity.compact)),
                                  PopupMenuItem(
                                      value: 'zoom_out',
                                      child: ListTile(
                                          leading: const Icon(Icons.zoom_out),
                                          title: Text(strings.mermaidZoomOut),
                                          contentPadding: EdgeInsets.zero,
                                          visualDensity:
                                              VisualDensity.compact)),
                                  PopupMenuItem(
                                      value: 'fit',
                                      child: ListTile(
                                          leading: const Icon(Icons.fit_screen),
                                          title:
                                              Text(strings.mermaidWorkspaceFit),
                                          contentPadding: EdgeInsets.zero,
                                          visualDensity:
                                              VisualDensity.compact)),
                                  const PopupMenuDivider(),
                                ],
                                PopupMenuItem(
                                    value: 'save',
                                    child: ListTile(
                                        leading: const Icon(Icons.save),
                                        title: Text(strings.mermaidSaveButton),
                                        contentPadding: EdgeInsets.zero,
                                        visualDensity: VisualDensity.compact)),
                                PopupMenuItem(
                                    value: 'source',
                                    child: ListTile(
                                        leading: const Icon(Icons.code),
                                        title:
                                            Text(strings.mermaidSourceButton),
                                        contentPadding: EdgeInsets.zero,
                                        visualDensity: VisualDensity.compact)),
                              ]),
                    ]))),
          if (!empty && _showSource)
            Positioned.fill(
                child: CodeBlockSourceView(
                    code: widget.mermaidCode,
                    language: 'mermaid',
                    height: widget.height,
                    actionButtons: [
                  SizedBox.square(
                      dimension: 36,
                      child: IconButton(
                          padding: const EdgeInsets.all(8),
                          tooltip: strings.mermaidDiagramSemantic,
                          onPressed: () => setState(() => _showSource = false),
                          icon: const Icon(Icons.image, size: 20)))
                ]))
        ]));
  }

  void _retry() => setState(() => _canvasKey = GlobalKey<MermaidCanvasState>());

  Widget _buildErrorWidget(ColorScheme cs, String message) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final toolbarInset =
            widget.showToolbar || widget.showZoomControls ? 48.0 : 16.0;
        final contentHeight = constraints.hasBoundedHeight
            ? (constraints.maxHeight - toolbarInset).clamp(
                0.0,
                constraints.maxHeight,
              )
            : 0.0;
        return Padding(
          padding: EdgeInsets.only(top: toolbarInset),
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: contentHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.error_outline, size: 32, color: cs.error),
                    const SizedBox(height: 8),
                    Text(
                      AppLocalizations.of(context)!.mermaidRenderErrorTitle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: cs.error,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.mermaidRetry,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
