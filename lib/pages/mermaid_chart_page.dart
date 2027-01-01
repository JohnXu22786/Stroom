import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'dart:math' as math;
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/utils/mermaid_rule.dart';
import 'package:stroom/utils/mermaid_extra.dart' show architectureIds;
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/utils/mermaid_folder_name_lock.dart';
import 'package:stroom/utils/mermaid_templates.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/widgets/folder_picker_dialog.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';
import 'package:stroom/widgets/mermaid_canvas.dart';
import 'package:stroom/widgets/island_feedback.dart';

import '../widgets/constrained_text.dart';
import '../widgets/code_editor_field.dart';

part 'mermaid_picker.dart';
part 'mermaid_visual.dart';

enum _Split {
  automatic('Automatic', Icons.auto_awesome_outlined),
  stacked('Stacked', Icons.horizontal_split),
  side('Side by side', Icons.vertical_split);

  const _Split(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum EditorMode {
  visual,

  /// 纯编辑 — only code editor visible
  edit,

  /// 一边编辑一边预览 — preview on top, code on bottom
  split,

  /// 纯预览 — only preview visible (with gesture zoom)
  preview;

  String label(AppLocalizations l10n) {
    switch (this) {
      case EditorMode.visual:
        return chartLabel(l10n, "Visual editor");
      case EditorMode.edit:
        return l10n.mermaidEditorModeEdit;
      case EditorMode.split:
        return l10n.mermaidEditorModeSplit;
      case EditorMode.preview:
        return l10n.mermaidEditorModePreview;
    }
  }

  IconData get icon {
    switch (this) {
      case EditorMode.visual:
        return Icons.account_tree_outlined;
      case EditorMode.edit:
        return Icons.code;
      case EditorMode.split:
        return Icons.view_column;
      case EditorMode.preview:
        return Icons.visibility;
    }
  }
}

class MermaidChartPage extends StatefulWidget {
  /// 可选的初始代码，用于从文本储存区打开已有 .mmd 文件
  final String? initialCode;

  /// Existing storage record when editing a saved .mmd chart.
  final TextRecord? existingRecord;

  /// Defaults to visual editing. A caller can explicitly open code or split.
  final bool? initialShowPreview;

  /// Test-only hook called immediately before the folder name lock is taken.
  @visibleForTesting
  final VoidCallback? testOnlyBeforeChartFolderNameLock;

  /// Test-only hook called after a name is selected but before it is saved.
  @visibleForTesting
  final Future<void> Function(String name)? testOnlyAfterChartNameAllocation;

  /// Test-only hook called after chart content is written but before the row
  /// update is attempted.
  @visibleForTesting
  final Future<void> Function()? testOnlyBeforeChartRecordUpdate;

  const MermaidChartPage({
    super.key,
    this.initialCode,
    this.existingRecord,
    this.initialShowPreview,
    this.testOnlyBeforeChartFolderNameLock,
    this.testOnlyAfterChartNameAllocation,
    this.testOnlyBeforeChartRecordUpdate,
  });

  @override
  State<MermaidChartPage> createState() => _MermaidChartPageState();
}

class _MermaidChartPageState extends State<MermaidChartPage> {
  // Editor state
  final _codeController = TextEditingController();
  String _selectedTypeId = 'flowchart';
  bool _isSaving = false;
  bool _isSaveFlowActive = false;
  late EditorMode _editorMode;
  late String _originalCode;
  bool _isCodeDirty = false;
  bool _didInitializeCode = false;
  bool _isSplitSwapped = false;
  double _ratio = .5;
  _Split _split = _Split.automatic;
  bool _preferencesDirty = false;
  bool _picking = false;
  String _previewCode = '';
  String? _error;
  late String _lastText;
  final _undo = <String>[], _redo = <String>[];
  bool _restoring = false;
  Timer? _debounceTimer;
  List<String> _recent = [];
  AppLocalizations get strings => AppLocalizations.of(context)!;
  String label(String name) => chartLabel(strings, name);

  @override
  void initState() {
    super.initState();
    _editorMode = switch (widget.initialShowPreview) {
      true => EditorMode.split,
      false => EditorMode.edit,
      null => EditorMode.visual
    };
    _picking = widget.initialCode == null && widget.existingRecord == null;
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!mounted || _preferencesDirty) return;
      setState(() {
        _recent = p.getStringList('mermaid.recent') ?? [];
        _split = _Split.values.firstWhere(
            (v) => v.name == p.getString('mermaid.split'),
            orElse: () => _Split.automatic);
        _ratio = (p.getDouble('mermaid.ratio') ?? .5).clamp(.2, .8);
        _isSplitSwapped = p.getBool('mermaid.swap') ?? false;
      });
    } on Exception catch (e) {
      debugPrint('Chart preferences: $e');
    }
  }

  Future<void> _remember() async {
    _preferencesDirty = true;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('mermaid.recent', _recent);
      await p.setString('mermaid.split', _split.name);
      await p.setDouble('mermaid.ratio', _ratio);
      await p.setBool('mermaid.swap', _isSplitSwapped);
    } on Exception catch (e) {
      debugPrint('Chart preferences: $e');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInitializeCode) return;
    _originalCode = _lastText = _codeController.text = widget.initialCode ?? '';
    _codeController.addListener(_onCodeChanged);
    _didInitializeCode = true;
    if (!_picking) {
      _selectedTypeId = chartType(_originalCode) ?? "flowchart";
      _validate();
      if (_error != null && widget.initialShowPreview == null)
        _editorMode = EditorMode.edit;
    }
  }

  bool get _hasUnsavedChanges => _isCodeDirty;
  @override
  void dispose() {
    _debounceTimer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _onCodeChanged() {
    final text = _codeController.text;
    if (_lastText == text) return;
    if (!_restoring) {
      _undo.add(_lastText);
      if (_undo.length > 100) _undo.removeAt(0);
      _redo.clear();
    }
    _lastText = text;
    _debounceTimer?.cancel();
    setState(() {
      _isCodeDirty = text != _originalCode;
      final type = chartType(text);
      if (type != null && type != _selectedTypeId) {
        _validate();
      }
    });
    _debounceTimer =
        Timer(const Duration(milliseconds: 350), () => setState(_validate));
  }

  void _validate() {
    _debounceTimer?.cancel();
    final source = _codeController.text;
    try {
      _check(source);
      _previewCode = source;
      _selectedTypeId = chartType(source)!;
      _error = null;
    } catch (e) {
      _error = e is FormatException ? e.message : e.toString();
    }
  }

  void _check(String source) {
    final type = chartType(source);
    if (type == null) throw FormatException(strings.mermaidEditorCodeHint);
    if (!previewStatementsComplete(type, source)) {
      throw FormatException(strings.mermaidEditorCodeHint);
    }
    core.Mermaid(
            measurer: FlutterTextMeasurer(),
            theme: MaterialMermaidTheme.fromTheme(Theme.of(context)))
        .render(source);
  }

  void _change(String value) {
    if (_isSaving) return;
    _codeController.value = TextEditingValue(
        text: value, selection: TextSelection.collapsed(offset: value.length));
    setState(_validate);
  }

  void _history(List<String> stack, List<String> target) {
    if (_isSaveFlowActive) return;
    target.add(_codeController.text);
    _restoring = true;
    _change(stack.removeLast());
    _restoring = false;
  }

  void _choose(String? type) {
    _picking = false;
    _editorMode = type == null || widget.initialShowPreview == false
        ? EditorMode.edit
        : EditorMode.visual;
    if (type != null) {
      _recent = [type, ..._recent.where((e) => e != type)].take(3).toList();
      _remember();
      _change(chartTemplate(type, strings));
      _undo.clear();
      _originalCode = _codeController.text;
      _isCodeDirty = false;
    } else {
      setState(() {});
    }
  }

  void _insertSnippet(String snippet) {
    final currentCode = _codeController.text;
    final snippetWithUniqueDiagramEntityId =
        MermaidTemplates.assignUniqueDiagramEntityId(
      currentCode,
      snippet,
      _selectedTypeId,
    );
    final snippetWithUniqueFlowchartSubgraphId = _selectedTypeId == 'flowchart'
        ? MermaidTemplates.assignUniqueFlowchartSubgraphId(
            currentCode,
            snippetWithUniqueDiagramEntityId,
          )
        : snippetWithUniqueDiagramEntityId;
    final snippetWithUniqueFlowchartNodeIds = _selectedTypeId == 'flowchart'
        ? MermaidTemplates.assignUniqueFlowchartNodeIds(
            currentCode,
            snippetWithUniqueFlowchartSubgraphId,
          )
        : snippetWithUniqueFlowchartSubgraphId;
    final snippetWithUniqueRequirementId =
        MermaidTemplates.assignUniqueRequirementId(
      currentCode,
      snippetWithUniqueFlowchartNodeIds,
    );
    final insertionPoint = currentCode.lastIndexOf('\n');
    if (insertionPoint >= 0) {
      final codeToPreserve = currentCode.endsWith('\n')
          ? currentCode.substring(0, insertionPoint)
          : currentCode;
      _codeController.text =
          '$codeToPreserve\n$snippetWithUniqueRequirementId\n';
    } else {
      _codeController.text = MermaidTemplates.insertSnippet(
        currentCode,
        snippetWithUniqueRequirementId,
      );
    }
    _codeController.selection = TextSelection.fromPosition(
      TextPosition(offset: _codeController.text.length),
    );
  }

  void _insertGanttDependencyTask() {
    final updatedCode = MermaidTemplates.insertGanttDependencyTask(
      _codeController.text,
      strings: AppLocalizations.of(context)!,
    );
    _codeController.value = TextEditingValue(
      text: updatedCode,
      selection: TextSelection.collapsed(offset: updatedCode.length),
    );
  }

  void _showEmptyChartError() {
    StroomFeedback.show(context,
        content: Text(AppLocalizations.of(context)!.mermaidEditorEmptyChart),
        kind: IslandFeedbackKind.warning);
  }

  Future<void> _saveChart() async {
    if (_isSaveFlowActive) return;
    final feedbackScope = StroomFeedback.capture(context);

    if (_codeController.text.trim().isEmpty) {
      _showEmptyChartError();
      return;
    }

    // Lock the entire asynchronous save flow before the first await so rapid
    // activations cannot open stacked folder pickers.
    setState(() => _isSaveFlowActive = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      // Show save dialog with filename input and folder picker.
      final folders = await TextManifest.getAllFolders();
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;

      // Local controller - will be garbage collected after _saveChart completes.
      // Not explicitly disposed because the dialog's dismiss animation still
      // references it after showDialog returns.
      final existingRecord = widget.existingRecord;
      final fileNameController = TextEditingController(
        text: existingRecord?.name ?? l10n.mermaidCatalogDefaultFileName,
      );
      final selectedFolder = await FolderPickerDialog.show(
        context,
        currentFolder: existingRecord?.folder ?? '',
        availableFolders: folders,
        title: l10n.mermaidEditorSaveChartTitle,
        hintText: l10n.mermaidEditorSaveFolderGuidance,
        fileNameController: fileNameController,
        fileNameHintText: l10n.mermaidEditorFileNameHint,
        onCreateFolder: (name) async {
          await TextManifest.addFolder(name);
          return null;
        },
        onRefreshFolders: () async => TextManifest.getAllFolders(),
      );

      final userFileName = fileNameController.text.trim();

      if (selectedFolder == null || !mounted) return;

      if (userFileName.isEmpty) {
        StroomFeedback.show(context,
            content: Text(l10n.mermaidEditorEmptyFileName),
            kind: IslandFeedbackKind.warning);
        return;
      }

      final baseName = userFileName.toLowerCase().endsWith('.mmd')
          ? userFileName.substring(0, userFileName.length - '.mmd'.length)
          : userFileName;
      if (baseName.isEmpty) {
        StroomFeedback.show(context,
            content: Text(l10n.mermaidEditorEmptyFileName),
            kind: IslandFeedbackKind.warning);
        return;
      }

      setState(() => _isSaving = true);

      // Freeze editing and snapshot only after the user confirms the save.
      // The following lock waits must not let newer editor text be lost when
      // this page closes after publishing the snapshot.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final content = _codeController.text;
      if (content.trim().isEmpty) {
        _showEmptyChartError();
        return;
      }

      final typeLabel =
          chartCatalog(l10n)[chartType(content) ?? _selectedTypeId]!;

      final bytes = Uint8List.fromList(utf8.encode(content));
      final hash = computeTextHash(bytes);
      final storageFileName = '$hash.txt';

      // Use user-provided filename (without extension for storage consistency)
      final saveName =
          existingRecord == null ? '$baseName-$typeLabel' : baseName;
      widget.testOnlyBeforeChartFolderNameLock?.call();
      final finalName =
          await MermaidFolderNameLock.withLock(selectedFolder, () async {
        // Name selection and record publication must stay together so a
        // concurrent Mermaid save sees the newly published name.
        final records = await TextManifest.loadRecordsUncached();
        var finalName = saveName;
        var counter = 2;
        bool hasNameConflict(TextRecord record) =>
            record.id != existingRecord?.id &&
            record.name == finalName &&
            record.folder == selectedFolder;
        while (records.any(hasNameConflict)) {
          finalName = '$saveName ($counter)';
          counter++;
        }

        await widget.testOnlyAfterChartNameAllocation?.call(finalName);

        if (existingRecord == null) {
          await TextManifest.withRecordSaveLock(hash, () async {
            await TextManifest.writeText(storageFileName, content);
            try {
              await TextManifest.addRecord(
                TextRecord(
                  name: finalName,
                  hash: hash,
                  format: 'mmd',
                  createdAt: DateTime.now(),
                  size: bytes.length,
                  folder: selectedFolder,
                  textLength: content.length,
                ),
              );
            } catch (error, stackTrace) {
              try {
                await TextManifest.deleteFileIfUnreferenced(
                  hash,
                  storageFileName,
                );
              } catch (cleanupError) {
                debugPrint(
                  'Failed to clean up Mermaid chart file $storageFileName '
                  'after record registration failed: $cleanupError',
                );
              }
              Error.throwWithStackTrace(error, stackTrace);
            }
          });
        } else {
          final updated = await TextManifest.withRecordSaveLocks(
            existingRecord.id,
            hash,
            () async {
              await TextManifest.writeText(storageFileName, content);
              try {
                await widget.testOnlyBeforeChartRecordUpdate?.call();
                await TextManifest.updateRecord(
                  TextRecord(
                    id: existingRecord.id,
                    name: finalName,
                    hash: hash,
                    format: existingRecord.format,
                    createdAt: existingRecord.createdAt,
                    modifiedAt: hash == existingRecord.hash
                        ? existingRecord.modifiedAt
                        : DateTime.now(),
                    size: bytes.length,
                    folder: selectedFolder,
                    textLength: content.length,
                  ),
                );
              } catch (error, stackTrace) {
                try {
                  await TextManifest.deleteFileIfUnreferenced(
                    hash,
                    storageFileName,
                  );
                } catch (cleanupError) {
                  debugPrint(
                    'Failed to clean up Mermaid chart file $storageFileName '
                    'after record update failed: $cleanupError',
                  );
                }
                TextManifest.invalidateCache();
                Error.throwWithStackTrace(error, stackTrace);
              }
            },
          );
          if (!updated) {
            throw StateError('The Mermaid chart was deleted before saving.');
          }

          if (hash != existingRecord.hash) {
            try {
              await TextManifest.deleteFileIfUnreferenced(
                existingRecord.hash,
                existingRecord.storagePath,
              );
            } catch (cleanupError) {
              debugPrint(
                'Failed to clean up old Mermaid chart file '
                '${existingRecord.storagePath} after record update succeeded: '
                '$cleanupError',
              );
            }
          }
        }

        return finalName;
      });

      if (mounted) {
        setState(() {
          _isSaving = false;
          _isSaveFlowActive = false;
        });
        feedbackScope.show(
            content: Text(
              l10n.mermaidEditorSavedToTextStorage(
                '${selectedFolder.isEmpty ? l10n.rootFolder : selectedFolder}/$finalName.mmd',
              ),
            ),
            kind: IslandFeedbackKind.success);
        Navigator.pop(context, 'saved');
      }
    } catch (e) {
      if (mounted) {
        StroomFeedback.show(context,
            content: Text(l10n.mermaidEditorSaveFailed(e.toString())),
            kind: IslandFeedbackKind.error);
      }
    } finally {
      if (mounted && (_isSaving || _isSaveFlowActive)) {
        setState(() {
          _isSaving = false;
          _isSaveFlowActive = false;
        });
      }
    }
  }

  Widget _guardEditing({required Widget child}) {
    final locked =
        _isSaving || _isSaveFlowActive && _editorMode == EditorMode.visual;
    return ExcludeFocus(
        excluding: locked,
        child: AbsorbPointer(absorbing: locked, child: child));
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = strings;
    final cs = Theme.of(context).colorScheme;
    if (_picking) return _ChartPicker(_recent, _choose);
    final identified = chartType(_codeController.text) == _selectedTypeId;
    final snippets = !identified
        ? const <(String, String)>[]
        : MermaidTemplates.getSnippets(_selectedTypeId,
            code:
                _selectedTypeId == 'requirement' ? _codeController.text : null,
            strings: l10n);
    final media = MediaQuery.of(context);
    final short = media.size.height -
            media.viewInsets.bottom -
            media.padding.vertical -
            kToolbarHeight <
        150;
    final warning = _error == null
        ? null
        : _previewCode.isNotEmpty && _editorMode != EditorMode.edit
            ? '${label("Last valid preview")} · $_error'
            : '${label("Check source")} · $_error';
    void showSource() => setState(() => _editorMode = EditorMode.edit);
    final scaffold = Scaffold(
        resizeToAvoidBottomInset: _editorMode != EditorMode.visual,
        appBar: AppBar(
            scrolledUnderElevation: 0,
            title: ConstrainedText(
                widget.existingRecord?.name ?? l10n.mermaidEditorTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            actions: [
              if (short && warning != null)
                Semantics(
                    liveRegion: true,
                    child: IconButton(
                        tooltip: warning,
                        icon: Icon(Icons.error_outline, color: cs.error),
                        onPressed: showSource)),
              _viewMenu(),
              if (_isSaving)
                const CircularProgressIndicator()
              else
                IconButton(
                    icon: const Icon(Icons.save),
                    tooltip: l10n.mermaidEditorSaveToTextStorage,
                    onPressed: _isSaveFlowActive ? null : _saveChart),
            ]),
        body: SafeArea(
            top: false,
            child: _guardEditing(
                child: Column(children: [
              const Divider(height: 1),
              if (warning != null && !short)
                Material(
                    color: cs.errorContainer,
                    child: InkWell(
                        onTap: showSource,
                        child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(children: [
                              Icon(Icons.error_outline,
                                  color: cs.onErrorContainer),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: ConstrainedText(warning,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: cs.onErrorContainer)))
                            ])))),

              if (!short &&
                  _editorMode == EditorMode.edit &&
                  snippets.isNotEmpty)
                Container(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.3),
                  child: SizedBox(
                    height: math.max(
                        48, MediaQuery.textScalerOf(context).scale(14) + 34),
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: snippets.length,
                      itemBuilder: (context, index) {
                        final (label, snippet) = snippets[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 6,
                          ),
                          child: ActionChip(
                            label: ConstrainedText(
                              label,
                              style: const TextStyle(fontSize: 11),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: _isSaving
                                ? null
                                : () {
                                    if (_selectedTypeId == 'gantt' &&
                                        index == 2) {
                                      _insertGanttDependencyTask();
                                    } else {
                                      if (_selectedTypeId == 'requirement' &&
                                          index >= 2) {
                                        final currentSnippet =
                                            MermaidTemplates.getSnippets(
                                          'requirement',
                                          code: _codeController.text,
                                          strings: l10n,
                                        )
                                                .firstWhere(
                                                  (item) => item.$1 == label,
                                                  orElse: () => (label, ''),
                                                )
                                                .$2;
                                        if (currentSnippet.isNotEmpty) {
                                          _insertSnippet(currentSnippet);
                                        }
                                      } else {
                                        final snippetToInsert =
                                            _selectedTypeId == 'gitGraph' &&
                                                    index == 3
                                                ? MermaidTemplates.getSnippets(
                                                    'gitGraph',
                                                    code: _codeController.text,
                                                    strings: l10n,
                                                  )
                                                    .firstWhere(
                                                      (item) =>
                                                          item.$1 == label,
                                                      orElse: () => (label, ''),
                                                    )
                                                    .$2
                                                : snippet;
                                        if (snippetToInsert.isNotEmpty) {
                                          _insertSnippet(snippetToInsert);
                                        }
                                      }
                                    }
                                  },
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        );
                      },
                    ),
                  ),
                ),

              // ----- Main content -----

              Expanded(child: _buildMainContent(cs)),
            ]))));
    return PopScope(
      canPop: !_isSaving && !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) async {
        // Once the user confirms a save, let its transaction finish instead
        // of offering to discard the same captured content while it commits.
        if (didPop || _isSaving || !_hasUnsavedChanges) return;

        final discard = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: ConstrainedText(
              AppLocalizations.of(dialogContext)!.modelDiscardTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            content: Text(AppLocalizations.of(dialogContext)!.modelDiscardBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: ConstrainedText(
                  AppLocalizations.of(dialogContext)!.cancel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: ConstrainedText(
                  AppLocalizations.of(dialogContext)!.textPreviewDiscard,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
        if (!mounted || discard != true) return;
        Navigator.pop(this.context, result);
      },
      child: scaffold,
    );
  }

  Widget _viewMenu({bool layoutOnly = false}) {
    PopupMenuItem<Object> item(
            Object value, IconData icon, String text, bool selected) =>
        PopupMenuItem(
            value: value,
            child: Semantics(
                selected: selected,
                child: Row(children: [
                  Icon(icon, size: 20),
                  const SizedBox(width: 12),
                  Flexible(
                      child: ConstrainedText(text,
                          maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (selected) ...[
                    const Spacer(),
                    Icon(
                        value is _Split
                            ? Icons.check_circle_outline
                            : Icons.check,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary)
                  ]
                ])));
    return PopupMenuButton<Object>(
      enabled: !_isSaveFlowActive,
      tooltip: layoutOnly
          ? label(_split.label)
          : strings.mermaidEditorSwitchViewMode,
      position: PopupMenuPosition.under,
      itemBuilder: (ctx) => [
        if (!layoutOnly)
          for (final mode in EditorMode.values)
            item(mode, mode.icon, mode.label(strings), mode == _editorMode),
        if (!layoutOnly) const PopupMenuDivider(),
        for (final layout in _Split.values)
          item(layout, layout.icon, label(layout.label), layout == _split)
      ],
      onSelected: (v) => setState(() {
        _validate();
        if (v is EditorMode) {
          _editorMode = v;
        }
        if (v is _Split) {
          _split = v;
          _editorMode = EditorMode.split;
          _remember();
        }
      }),
      child: layoutOnly
          ? Padding(padding: const EdgeInsets.all(12), child: Icon(_split.icon))
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                if (_editorMode == EditorMode.edit)
                  const Icon(Icons.code, size: 18),
                ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .23),
                    child: ConstrainedText(label('View'),
                        maxLines: 1,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: Theme.of(context).colorScheme.primary))),
                const Icon(Icons.arrow_drop_down)
              ])),
    );
  }

  Widget _buildMainContent(ColorScheme cs) {
    final preview = MermaidRenderWidget(
        mermaidCode: _previewCode,
        expand: true,
        showToolbar: false,
        showZoomControls: true);
    switch (_editorMode) {
      case EditorMode.preview:
        return preview;
      case EditorMode.edit:
        return _buildCodeEditor(cs);
      case EditorMode.visual:
        if (_error != null) {
          return Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              IconButton(
                  tooltip: label('Undo'),
                  onPressed:
                      _undo.isEmpty ? null : () => _history(_undo, _redo),
                  icon: const Icon(Icons.undo)),
              IconButton(
                  tooltip: label('Redo'),
                  onPressed:
                      _redo.isEmpty ? null : () => _history(_redo, _undo),
                  icon: const Icon(Icons.redo)),
            ]),
            Expanded(child: preview),
          ]);
        }
        return _VisualCanvas(
            locked: () => _isSaveFlowActive,
            source: _previewCode,
            change: _change,
            check: _check,
            undo: _undo.isEmpty ? null : () => _history(_undo, _redo),
            redo: _redo.isEmpty ? null : () => _history(_redo, _undo),
            code: () => setState(() => _editorMode = EditorMode.edit));
      case EditorMode.split:
        break;
    }
    final flow = _selectedTypeId == 'flowchart' &&
            _error == null &&
            _previewCode == _codeController.text
        ? FlowDocument(_previewCode)
        : null;
    final window = MediaQuery.sizeOf(context);
    return LayoutBuilder(builder: (context, c) {
      final horizontal = _split == _Split.side ||
          (_split == _Split.automatic &&
              c.maxWidth >= 680 &&
              c.maxWidth >= window.height * .95);
      final size = (horizontal ? c.maxWidth : c.maxHeight) - 20;
      final minSize = math.min(size * .36, horizontal ? 240.0 : 136.0);
      final keyboard = MediaQuery.viewInsetsOf(this.context).bottom > 0;
      final compact = keyboard && !horizontal && size < 340;
      final first = size <= 0
          ? 0.0
          : compact
              ? size * (_isSplitSwapped ? .68 : .32)
              : (_ratio * size).clamp(minSize, size - minSize);
      void adjust(double delta) => setState(() {
            if (size > 0) _ratio = ((first + delta) / size).clamp(.2, .8);
          });
      final field = ColoredBox(
          key: const ValueKey('source'),
          color: cs.surfaceContainerLow,
          child: LayoutBuilder(builder: (context, bounds) {
            final roomy = !keyboard && bounds.maxHeight >= 170;
            return Column(children: [
              if (bounds.maxHeight >= 85)
                Row(children: [
                  const SizedBox(width: 8),
                  Expanded(
                      child: ConstrainedText(
                          strings.mermaidEditorSplitCodeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis)),
                  if (bounds.maxWidth >= 360 && flow != null && flow.editable)
                    _flowDirection(context, flow, _change, compact: true),
                  if (bounds.maxWidth >= 280) _viewMenu(layoutOnly: true),
                  IconButton(
                      tooltip: strings.mermaidEditorSwapPreviewAndEditor,
                      icon:
                          Icon(horizontal ? Icons.swap_horiz : Icons.swap_vert),
                      onPressed: () {
                        setState(() {
                          _isSplitSwapped = !_isSplitSwapped;
                          _ratio = 1 - _ratio;
                        });
                        _remember();
                      }),
                  if (bounds.maxWidth >= 190)
                    IconButton(
                        tooltip: label('Visual editor'),
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                              _validate();
                              _editorMode = EditorMode.visual;
                            })),
                ]),
              Expanded(
                  child: CodeEditorField(
                      controller: _codeController,
                      enabled: !_isSaving,
                      smartInput: false,
                      highlightLine: true,
                      hintText: strings.mermaidEditorCodeHint)),
              if (roomy && _error == null && _previewCode.isNotEmpty)
                Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(children: [
                      Icon(Icons.check_circle_outline,
                          color: cs.primary, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                          child: ConstrainedText(
                              chartCatalog(strings)[_selectedTypeId]!,
                              maxLines: 1,
                              style: Theme.of(context).textTheme.labelMedium))
                    ])),
            ]);
          }));
      final handle = compact
          ? const SizedBox(height: 20)
          : Semantics(
              label: label('Resize panels'),
              onIncrease: () {
                adjust(24);
                _remember();
              },
              onDecrease: () {
                adjust(-24);
                _remember();
              },
              child: MouseRegion(
                  cursor: horizontal
                      ? SystemMouseCursors.resizeColumn
                      : SystemMouseCursors.resizeRow,
                  child: GestureDetector(
                      key: const ValueKey('split-drag'),
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => adjust(horizontal
                          ? (Directionality.of(context) == TextDirection.rtl
                              ? -d.delta.dx
                              : d.delta.dx)
                          : d.delta.dy),
                      onPanEnd: (_) => _remember(),
                      child: SizedBox(
                          width: horizontal ? 20 : null,
                          height: horizontal ? null : 20,
                          child: Center(
                              child: Container(
                                  width: horizontal ? 4 : 36,
                                  height: horizontal ? 36 : 4,
                                  decoration: BoxDecoration(
                                      color: cs.outline,
                                      borderRadius:
                                          BorderRadius.circular(4))))))));
      final editorOnly = !horizontal && c.maxHeight < 140;
      Widget pane(bool source, double length) => SizedBox(
            key: ValueKey(source),
            width: horizontal ? length : null,
            height: horizontal ? null : length,
            child: source ? field : preview,
          );
      return Flex(
          direction: horizontal ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (editorOnly)
              pane(true, c.maxHeight)
            else ...[
              pane(_isSplitSwapped, first),
              handle,
              pane(!_isSplitSwapped, size - first)
            ]
          ]);
    });
  }

  Widget _buildCodeEditor(ColorScheme cs) {
    final media = MediaQuery.of(context);
    final compact = media.size.height - media.viewInsets.bottom < 210;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 0 : 12),
      child: TextField(
        controller: _codeController,
        enabled: !_isSaving,
        decoration: InputDecoration(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          contentPadding: const EdgeInsets.all(12),
          hintText: AppLocalizations.of(context)!.mermaidEditorCodeHint,
          label: ConstrainedText(
            AppLocalizations.of(context)!.mermaidEditorCodeLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
          height: 1.5,
        ),
      ),
    );
  }
}
