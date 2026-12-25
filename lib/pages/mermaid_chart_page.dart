import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/utils/mermaid_folder_name_lock.dart';
import 'package:stroom/utils/mermaid_templates.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/widgets/folder_picker_dialog.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

import '../services/directory_mode.dart';
import '../utils/file_record.dart';
import '../utils/directory_store.dart';
import '../widgets/constrained_text.dart';

// ============================================================================
// Editor Mode
// ============================================================================

/// Three-state editor mode for the chart page.
enum EditorMode {
  /// 纯编辑 — only code editor visible
  edit,

  /// 一边编辑一边预览 — preview on top, code on bottom
  split,

  /// 纯预览 — only preview visible (with gesture zoom)
  preview;

  String label(AppLocalizations l10n) {
    switch (this) {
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
      case EditorMode.edit:
        return Icons.code;
      case EditorMode.split:
        return Icons.view_column;
      case EditorMode.preview:
        return Icons.visibility;
    }
  }
}

// ============================================================================
// MermaidChartPage
// ============================================================================

/// The height ratio of the split editor relative to the available space.
/// Set to 0.5 for a 50/50 split between preview and editor.
const double _splitEditorHeightRatio = 0.5;

/// 图表制作页面 — 使用 Mermaid.js 制作和预览各种图表
///
/// 功能特点：
/// - 支持 13 种 Mermaid 图表类型
/// - 三态编辑模式：纯编辑、编辑+预览（预览在上）、纯预览（支持手势缩放）
/// - 上下文章节快捷片段按钮
/// - 保存为 .mmd 格式到文本储存区
class MermaidChartPage extends StatefulWidget {
  /// 可选的初始代码，用于从文本储存区打开已有 .mmd 文件
  final String? initialCode;

  /// Existing storage record when editing a saved .mmd chart.
  final TextRecord? existingRecord;

  /// 初始是否显示预览（WebView）。测试环境中设为 false 以避免
  /// InAppWebView 平台未初始化导致的崩溃。
  final bool initialShowPreview;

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
    this.initialShowPreview = true,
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
  late final String _originalCode;
  bool _isCodeDirty = false;
  bool _didInitializeCode = false;

  /// Whether the left/right panels in wide split mode are swapped.
  /// Wide mode occurs when the available space is wider than tall.
  bool _isSplitSwapped = false;

  // Debounced preview code — passed to MermaidRenderWidget so the WebView
  // is only updated after the user stops typing (debounce in _onCodeChanged).
  String _previewCode = '';

  @override
  void initState() {
    super.initState();
    _editorMode =
        widget.initialShowPreview ? EditorMode.split : EditorMode.edit;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInitializeCode) return;
    if (widget.initialCode != null) {
      _codeController.text = widget.initialCode!;
      _selectedTypeId = _detectTypeFromCode(widget.initialCode!);
    } else {
      _codeController.text = MermaidTemplates.getTemplate(
        _selectedTypeId,
        strings: AppLocalizations.of(context)!,
      );
    }
    _originalCode = _codeController.text;
    _previewCode = _codeController.text.trim();
    _codeController.addListener(_onCodeChanged);
    _didInitializeCode = true;
  }

  bool get _hasUnsavedChanges => _isCodeDirty;

  /// 从 Mermaid 代码中检测图表类型
  ///
  /// 跳过 %% 注释、%%{init} 配置指令和 YAML frontmatter，
  /// 以找到真正的图表类型声明。
  String _detectTypeFromCode(String code) {
    final lines = code.trimLeft().split('\n');
    var isFirstContentLine = true;
    var insideFrontmatter = false;
    var insideInitDirective = false;
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (insideInitDirective) {
        insideInitDirective = !line.endsWith('}%%');
        continue;
      }
      if (line.startsWith('%%{init:')) {
        insideInitDirective = !line.endsWith('}%%');
        continue;
      }
      // Skip %% comment lines and %%{init} directive lines
      if (line.isEmpty || line.startsWith('%%')) continue;

      if (insideFrontmatter) {
        if (line == '---') insideFrontmatter = false;
        continue;
      }

      if (isFirstContentLine && line == '---') {
        insideFrontmatter = true;
        isFirstContentLine = false;
        continue;
      }
      isFirstContentLine = false;

      for (final type in MermaidTemplates.getAllTypes()) {
        if (line.startsWith(type.keyword)) {
          return type.id;
        }
      }
      // Found a non-comment line that doesn't match any known type → stop
      break;
    }
    return 'flowchart';
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _codeController.removeListener(_onCodeChanged);
    _codeController.dispose();
    super.dispose();
  }

  void _onCodeChanged() {
    final detectedTypeId = _detectTypeFromCode(_codeController.text);
    final hasUnsavedChanges = _codeController.text != _originalCode;
    if (detectedTypeId != _selectedTypeId ||
        hasUnsavedChanges != _isCodeDirty) {
      setState(() {
        _selectedTypeId = detectedTypeId;
        _isCodeDirty = hasUnsavedChanges;
      });
    }
    _schedulePreviewUpdate();
  }

  Timer? _debounceTimer;

  /// Debounces preview updates so that the [MermaidRenderWidget] is not
  /// rebuilt on every keystroke. After 800ms of inactivity, [setState] is
  /// called with the latest code so [MermaidRenderWidget.didUpdateWidget]
  /// triggers a reload inside the WebView.
  void _schedulePreviewUpdate() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) {
        setState(() {
          _previewCode = _codeController.text.trim();
        });
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Diagram type selection
  // ---------------------------------------------------------------------------

  void _selectDiagramType(String typeId) {
    final template = MermaidTemplates.getTemplate(
      typeId,
      strings: AppLocalizations.of(context)!,
    );
    setState(() {
      _selectedTypeId = typeId;
      _codeController.text = template;
    });
  }

  // ---------------------------------------------------------------------------
  // Snippet insertion
  // ---------------------------------------------------------------------------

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

  // ---------------------------------------------------------------------------
  // Editor mode popup
  // ---------------------------------------------------------------------------

  void _showEditorModeMenu() {
    showMenu<EditorMode>(
      context: context,
      position: RelativeRect.fromLTRB(
        MediaQuery.of(context).size.width - 200,
        kToolbarHeight + MediaQuery.of(context).padding.top,
        MediaQuery.of(context).size.width - 4,
        kToolbarHeight + MediaQuery.of(context).padding.top + 140,
      ),
      items: EditorMode.values.map((mode) {
        return PopupMenuItem<EditorMode>(
          value: mode,
          child: Row(
            children: [
              Icon(mode.icon, size: 20),
              const SizedBox(width: 12),
              Flexible(
                child: ConstrainedText(
                  mode.label(AppLocalizations.of(context)!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (mode == _editorMode) ...[
                const Spacer(),
                const Icon(Icons.check, size: 16, color: Colors.green),
              ],
            ],
          ),
        );
      }).toList(),
    ).then((selected) {
      if (selected != null && selected != _editorMode) {
        setState(() {
          _editorMode = selected;
        });
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Save to text storage
  // ---------------------------------------------------------------------------

  void _showEmptyChartError() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.mermaidEditorEmptyChart),
      ),
    );
  }

  Future<void> _saveChart() async {
    if (_isSaveFlowActive) return;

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
      if (!mounted) return;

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

      final unchangedName = DirectoryMode.enabled &&
          fileNameController.text == existingRecord?.name;
      final userFileName = unchangedName
          ? fileNameController.text
          : fileNameController.text.trim();

      if (selectedFolder == null || !mounted) return;

      if (userFileName.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.mermaidEditorEmptyFileName)),
        );
        return;
      }

      final baseName =
          !unchangedName && userFileName.toLowerCase().endsWith('.mmd')
              ? userFileName.substring(0, userFileName.length - '.mmd'.length)
              : userFileName;
      if (baseName.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.mermaidEditorEmptyFileName)),
        );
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

      final typeLabel = MermaidTemplates.getAllTypes(l10n)
          .firstWhere((t) => t.id == _selectedTypeId)
          .label;

      final bytes = Uint8List.fromList(utf8.encode(content));
      final hash = DirectoryMode.enabled ? '' : computeTextHash(bytes);
      final storageFileName = '$hash.txt';

      // Use user-provided filename (without extension for storage consistency)
      final saveName =
          existingRecord == null ? '$baseName-$typeLabel' : baseName;
      widget.testOnlyBeforeChartFolderNameLock?.call();
      final fileName =
          await MermaidFolderNameLock.withLock(selectedFolder, () async {
        if (DirectoryMode.enabled) {
          final saved = existingRecord == null
              ? await TextManifest.library
                  .save(selectedFolder, saveName, 'mmd', bytes)
              : await TextManifest.library.replace(
                  existingRecord.id, selectedFolder, saveName, 'mmd', bytes,
                  expectedVersion: existingRecord.fileVersion);
          return saved.visibleFileName;
        }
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

        return '$finalName.mmd';
      });

      if (mounted) {
        setState(() {
          _isSaving = false;
          _isSaveFlowActive = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.mermaidEditorSavedToTextStorage(
                '${selectedFolder.isEmpty ? l10n.rootFolder : selectedFolder}/$fileName',
              ),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
        Navigator.pop(context, 'saved');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e is DirectoryEntryUnavailable
                ? l10n.taskFlowUiSelectedFilesUnavailable(1)
                : l10n.mermaidEditorSaveFailed(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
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

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final types = MermaidTemplates.getAllTypes(l10n);
    final snippets = MermaidTemplates.getSnippets(
      _selectedTypeId,
      code: _selectedTypeId == 'requirement' ? _codeController.text : null,
      strings: l10n,
    );

    final scaffold = Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          AppLocalizations.of(context)!.mermaidEditorTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          // Three-state editor mode selector (popup menu)
          IconButton(
            icon: Icon(_editorMode.icon, size: 20),
            tooltip: AppLocalizations.of(context)!.mermaidEditorSwitchViewMode,
            onPressed: _showEditorModeMenu,
          ),
          // Save
          if (_isSaving)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            IconButton(
              icon: const Icon(Icons.save, size: 20),
              tooltip:
                  AppLocalizations.of(context)!.mermaidEditorSaveToTextStorage,
              onPressed: _isSaveFlowActive ? null : _saveChart,
            ),
        ],
      ),
      body: Column(
        children: [
          // ----- Diagram type selector chips (hidden when opening .mmd file) -----
          if (widget.initialCode == null)
            Container(
              color: cs.surfaceContainerLow,
              child: SizedBox(
                height: 48,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: types.length,
                  itemBuilder: (context, index) {
                    final type = types[index];
                    final isSelected = type.id == _selectedTypeId;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: FilterChip(
                        selected: isSelected,
                        label: ConstrainedText(
                          type.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        avatar: Icon(type.icon, size: 16),
                        onSelected: _isSaving
                            ? null
                            : (_) => _selectDiagramType(type.id),
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                      ),
                    );
                  },
                ),
              ),
            ),

          // ----- Snippet buttons -----
          if (snippets.isNotEmpty)
            Container(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.3),
              child: SizedBox(
                height: 40,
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
                                if (_selectedTypeId == 'gantt' && index == 2) {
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
                                                  (item) => item.$1 == label,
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
        ],
      ),
    );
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

  // ---------------------------------------------------------------------------
  // Main content — no overlap between preview and editor
  // ---------------------------------------------------------------------------

  Widget _buildMainContent(ColorScheme cs) {
    final bool showPreview = _editorMode != EditorMode.edit;
    final bool isSplitMode = _editorMode == EditorMode.split;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final availableHeight = constraints.maxHeight;
        // Use horizontal side-by-side layout when the available space
        // is wider than tall (e.g. landscape window, wide split-screen,
        // desktop window dragged wide, tablet in landscape orientation).
        final bool useHorizontalLayout = availableWidth > availableHeight;

        // Horizontal split layout — side by side when space is wide
        if (isSplitMode && useHorizontalLayout) {
          final leftPanel = _isSplitSwapped
              ? _buildSplitEditorPart(cs)
              : _buildPreviewPanel(cs);
          final rightPanel = _isSplitSwapped
              ? _buildPreviewPanel(cs)
              : _buildSplitEditorPart(cs);

          return Row(
            children: [
              Expanded(child: leftPanel),
              // Swap button in the middle — centered vertically
              SizedBox(width: 28, child: Center(child: _buildSwapButton(cs))),
              Expanded(child: rightPanel),
            ],
          );
        }

        // Vertical layout for narrow split mode, edit mode, or preview mode
        final editorHeight =
            isSplitMode ? availableHeight * _splitEditorHeightRatio : 0.0;

        return Stack(
          children: [
            // Preview — uses MermaidRenderWidget which defers WebView creation
            // via postFrameCallback to avoid freezing the UI (same pattern as
            // the chat page's inline Mermaid rendering).
            if (showPreview)
              Positioned.fill(
                // In split mode, leave bottom space for the code editor
                bottom: editorHeight,
                child: _buildPreviewPanel(cs),
              ),
            // Editor overlay for edit mode (full area)
            if (_editorMode == EditorMode.edit)
              Positioned.fill(child: _buildCodeEditor(cs)),
            // Editor overlay for split mode (bottom portion, no overlap)
            if (isSplitMode)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: editorHeight,
                child: _buildSplitEditorPart(cs),
              ),
          ],
        );
      },
    );
  }

  /// Preview panel that uses [MermaidRenderWidget] — the same widget used
  /// by the chat page for inline Mermaid rendering. This avoids creating
  /// an [InAppWebView] directly in the chart page's widget tree, which was
  /// causing the entire application to freeze when the platform view
  /// (WebView2 on Windows) was created synchronously.
  ///
  /// [MermaidRenderWidget] handles deferred WebView creation, loading
  /// states, error reporting, zoom controls, source code toggle, and
  /// fullscreen — all without blocking the UI thread.
  Widget _buildPreviewPanel(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: MermaidRenderWidget(
        mermaidCode: _previewCode,
        expand: true,
        showToolbar: false,
        showZoomControls: true,
      ),
    );
  }

  /// Builds the swap button that appears between the two panels when
  /// the available space is wider than tall (horizontal split mode).
  /// Tapping it exchanges the left/right positions of the preview and
  /// code editor panels.
  Widget _buildSwapButton(ColorScheme cs) {
    return Tooltip(
      message: AppLocalizations.of(context)!.mermaidEditorSwapPreviewAndEditor,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            setState(() {
              _isSplitSwapped = !_isSplitSwapped;
            });
          },
          child: Container(
            width: 28,
            height: 48,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              Icons.swap_horiz,
              size: 18,
              color: cs.onSurfaceVariant,
              semanticLabel: AppLocalizations.of(context)!
                  .mermaidEditorSwapPreviewAndEditor,
            ),
          ),
        ),
      ),
    );
  }

  /// Editor-only part of the split view (no InAppWebView preview).
  /// The height is constrained by the parent [Positioned] widget so this
  /// widget does not set its own fixed height.
  Widget _buildSplitEditorPart(ColorScheme cs) {
    return Column(
      children: [
        // Divider + label
        Container(
          color: cs.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Icon(Icons.code, size: 14, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              Flexible(
                child: ConstrainedText(
                  AppLocalizations.of(context)!.mermaidEditorSplitCodeLabel,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Expanded(child: Divider(thickness: 0.5)),
            ],
          ),
        ),
        // Code editor
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: TextField(
              controller: _codeController,
              enabled: !_isSaving,
              decoration: InputDecoration(
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.all(10),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.mermaidEditorCodeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                isDense: true,
              ),
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Code editor only
  // ---------------------------------------------------------------------------

  Widget _buildCodeEditor(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.all(12),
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

  // ---------------------------------------------------------------------------
  // Preview — delegated to MermaidRenderWidget (see _buildPreviewPanel above)
  // ---------------------------------------------------------------------------
}
