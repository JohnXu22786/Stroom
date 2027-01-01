import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:stroom/widgets/island_feedback.dart';

import '../../services/attachment_storage.dart';
import '../../utils/duration_parser.dart';
import '../../utils/file_manifest.dart';
import '../../utils/image_manifest.dart';
import '../../utils/video_manifest.dart';
import '../../utils/web_file_store.dart';
import '../../widgets/app_media_picker_dialog.dart';
import '../models/block_type_definition.dart';
import '../models/flow_payload.dart'
    show flowFileMimeType, flowMimeType, maxFlowImageInputBytes;
import '../models/flow_temporary_output.dart';
import '../models/io_type.dart';
import '../models/task_flow_definition.dart';
import '../models/task_flow_chain_editor.dart';
import '../models/task_flow_execution.dart';
import '../models/task_flow_exception.dart';
import '../providers/task_flow_provider.dart';
import '../providers/task_flow_execution_provider.dart';
import '../services/task_flow_execution_service.dart';
import '../services/task_flow_input_cleanup.dart';
import '../services/task_flow_validator.dart';
import '../utils/block_param_display.dart';
import '../utils/task_flow_localization.dart';
import '../widgets/block_chain_editor.dart';
import '../widgets/block_editor_dialog.dart';
import 'task_flow_run_page.dart';
import '../../l10n/app_localizations.dart';

import '../../widgets/constrained_text.dart';

@visibleForTesting
String taskFlowLaunchErrorMessage(Object error, AppLocalizations strings) =>
    error is FlowLaunchModelUnavailableException
        ? strings.taskFlowUiModelUnavailable
        : error.toString();

/// Unified page for editing AND launching a task flow.
///
/// When [startInRunMode] is true, the page opens in "run" mode showing the
/// execution UI (overview, input, step list, start button) with an edit
/// button in the top-right corner. Tapping edit switches to edit mode.
///
/// When [startInRunMode] is false (default), the page opens in edit mode
/// for building / modifying the block chain. If [flowId] is null the page
/// acts as "create new flow".
class TaskFlowBuilderPage extends ConsumerStatefulWidget {
  final String? flowId;
  final bool startInRunMode;
  final TaskFlowDefinition? initialDraft;
  final TaskFlowValidationException? validationError;
  final FlowRunInput? initialInput;

  const TaskFlowBuilderPage({
    super.key,
    this.flowId,
    this.startInRunMode = false,
    this.initialDraft,
    this.validationError,
    this.initialInput,
  });

  @override
  ConsumerState<TaskFlowBuilderPage> createState() =>
      _TaskFlowBuilderPageState();
}

/// Compact read-only timeline row used by the run overview and other flow
/// summaries. Its connector expands with the card, so wrapped labels stay
/// aligned with the following step.
class _RunTimelineStep extends StatelessWidget {
  const _RunTimelineStep({
    required this.block,
    required this.index,
    required this.isLast,
    required this.onTap,
  });

  final TaskFlowBlock block;
  final int index;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final definition = block.getDefinition();
    final title = definition == null
        ? localizedBlockTypeName(block.typeKey, strings)
        : localizedBlockTypeLabel(definition, strings);
    final input = definition == null
        ? strings.taskFlowIoTypeAny
        : localizedIoTypeLabel(definition.inputType, strings);
    final output = block.followsDownstreamOutput
        ? strings.taskFlowOutputVideoAudioDownstream
        : localizedIoTypeDisplayLabel(block.outputTypeLabel, strings);
    final accent = definition?.color ?? cs.primary;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$index',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1,
                      margin: const EdgeInsets.only(top: 8),
                      color: cs.outlineVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              elevation: 0,
              color: cs.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          definition?.icon ?? Icons.extension_outlined,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              strings.taskFlowUiInputOutput(input, output),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One CatCatch-style run input entry: a URL plus optional 时/分/秒 duration
/// fields — mirrors the CatCatch page's task card.
class _CatCatchInputEntry {
  final TextEditingController urlController;
  final MaterialStatesController urlHintStates;
  final TextEditingController hourController;
  final TextEditingController minuteController;
  final TextEditingController secondController;

  _CatCatchInputEntry()
      : urlController = TextEditingController(),
        urlHintStates = MaterialStatesController(),
        hourController = TextEditingController(),
        minuteController = TextEditingController(),
        secondController = TextEditingController();

  void dispose() {
    urlController.dispose();
    urlHintStates.dispose();
    hourController.dispose();
    minuteController.dispose();
    secondController.dispose();
  }
}

/// Media manifests store the display name and format separately. Keep the
/// format in the attachment name so chat previews can recognize the file.
@visibleForTesting
String flowMediaRecordFileName(String name, String format) {
  final suffix = format.trim().replaceFirst(RegExp(r'^\.'), '').toLowerCase();
  if (suffix.isEmpty || name.toLowerCase().endsWith('.$suffix')) return name;
  return '$name.$suffix';
}

class _TaskFlowBuilderPageState extends ConsumerState<TaskFlowBuilderPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _inputController;

  /// Run-mode inputs collected in the FIRST block's style:
  /// - CatCatch-first: one entry per URL (+ optional duration fields).
  final List<_CatCatchInputEntry> _catcatchInputs = [];

  /// Run-mode file references: app media paths or persisted document paths
  /// selected through the system picker for a generic file input.
  final List<String> _mediaInputs = [];
  final Map<String, String> _inputDisplayNames = {};
  final Map<String, String> _inputMimeTypes = {};
  final Map<String, String> _ownedStoragePaths = {};
  final Map<String, String> _manifestStoragePaths = {};
  final Map<String, FlowInputManifestType> _manifestTypes = {};
  final Set<String> _unsubmittedFileInputs = {};

  final _chain = TaskFlowChainEditor();
  List<TaskFlowBlock> get _blocks => _chain.blocks;
  IOType get _inputType => _chain.inputType;
  bool _isEditing = false;
  String? _editingFlowId;
  bool _isRunMode = false;
  bool _enteredFromRunMode = false;
  bool _isSaving = false;
  bool _isStarting = false;
  bool _isPickingFiles = false;
  TaskFlowDefinition? _failedSave;
  IslandFeedbackHandle? _saveFeedback;

  String _initialName = '';
  String _initialDesc = '';
  IOType _initialInputType = IOType.text;
  List<TaskFlowBlock> _initialBlocks = [];

  @override
  void initState() {
    super.initState();
    unawaited(TaskFlowInputCleanup.retryPending());
    _nameController = TextEditingController();
    _descController = TextEditingController();
    _inputController = TextEditingController();

    _inputController.addListener(() {
      if (mounted) setState(() {});
    });

    if (widget.flowId != null) {
      _editingFlowId = widget.flowId;
      _isEditing = true;
      _isRunMode = widget.startInRunMode;
      _enteredFromRunMode = widget.startInRunMode;

      final flow = ref.read(taskFlowListProvider).firstWhere(
            (f) => f.id == widget.flowId,
            orElse: () => TaskFlowDefinition(name: ''),
          );
      _nameController.text = flow.name;
      _descController.text = flow.description;
      _chain.reset(blocks: flow.blocks, inputType: flow.inputType);
    } else if (widget.initialDraft != null) {
      final draft = widget.initialDraft!;
      _nameController.text = draft.name;
      _descController.text = draft.description;
      _chain.reset(blocks: draft.blocks, inputType: draft.inputType);
    }

    final initialInput = widget.initialInput;
    if (initialInput != null) {
      if (_isFileRunInput) {
        _mediaInputs.add(initialInput.text);
        if (initialInput.fileName != null)
          _inputDisplayNames[initialInput.text] = initialInput.fileName!;
        if (initialInput.mimeType != null)
          _inputMimeTypes[initialInput.text] = initialInput.mimeType!;
        if (initialInput.ownedStoragePath != null)
          _ownedStoragePaths[initialInput.text] =
              initialInput.ownedStoragePath!;
        if (initialInput.manifestStoragePath != null &&
            initialInput.manifestType != null) {
          _manifestStoragePaths[initialInput.text] =
              initialInput.manifestStoragePath!;
          _manifestTypes[initialInput.text] = initialInput.manifestType!;
        }
      } else if (_firstBlockDef?.typeKey == BlockType.catcatch) {
        final entry = _CatCatchInputEntry();
        entry.urlController.text = initialInput.text;
        entry.secondController.text = '${initialInput.durationSec}';
        _catcatchInputs.add(entry);
      } else {
        _inputController.text = initialInput.text;
      }
    }
    if (widget.validationError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showValidationError(widget.validationError!);
      });
    }

    _initialName = _nameController.text.trim();
    _initialDesc = _descController.text.trim();
    _initialInputType = _inputType;
    _initialBlocks = TaskFlowChainEditor.copyBlocks(_blocks);
  }

  @override
  void dispose() {
    _saveFeedback?.dismiss();
    _saveFeedback = null;
    // Copies made by the generic picker are only needed after submission.
    // Keep them if a launch is still settling: it may already have persisted
    // records that will read these files on a later retry.
    if (!_isStarting) {
      _discardAllUnsubmittedInputs();
    }
    _nameController.dispose();
    _descController.dispose();
    _inputController.dispose();
    for (final entry in _catcatchInputs) {
      entry.dispose();
    }
    super.dispose();
  }

  void _discardAllUnsubmittedInputs() {
    final references = List<String>.of(_unsubmittedFileInputs);
    unawaited(_queueAndDiscardUnsubmittedInputs(references));
  }

  Future<void> _queueAndDiscardUnsubmittedInputs(
    List<String> references,
  ) async {
    final ownedPaths = references
        .map((reference) => _ownedStoragePaths[reference])
        .whereType<String>()
        .toSet();
    if (ownedPaths.isEmpty) {
      _unsubmittedFileInputs.removeAll(references);
      for (final reference in references) {
        _ownedStoragePaths.remove(reference);
      }
      return;
    }
    try {
      await TaskFlowInputCleanup.enqueueAndRetry(
        ownedPaths,
        onQueued: () {
          _unsubmittedFileInputs.removeAll(references);
          for (final reference in references) {
            _ownedStoragePaths.remove(reference);
          }
        },
      );
    } catch (error) {
      debugPrint('Failed to queue unsubmitted flow input cleanup: $error');
    }
  }

  /// A successful launch releases copies only after an execution record owns
  /// them. Editing a file-input flow into a text-input flow can leave a
  /// previously picked copy in this builder without handing it to the run.
  Future<void> _releaseInputsAfterLaunch(
    TaskFlowExecutionNotifier execNotifier,
    bool hasExecutions,
  ) async {
    // A launch implementation that returns no records has not taken ownership.
    // Keep picker copies available to the caller until the builder is disposed.
    if (!hasExecutions) return;
    if (!execNotifier.mounted) {
      // The saved owner cannot be inspected after app disposal. Retain copies.
      _unsubmittedFileInputs.clear();
      return;
    }
    for (final reference in List<String>.of(_unsubmittedFileInputs)) {
      final storagePath = _ownedStoragePaths[reference];
      if (storagePath == null) {
        _unsubmittedFileInputs.remove(reference);
        continue;
      }
      if (execNotifier.referencesInputStoragePath(storagePath)) {
        _unsubmittedFileInputs.remove(reference);
        continue;
      }
      try {
        await AttachmentStorage.deleteFile(storagePath);
        _unsubmittedFileInputs.remove(reference);
        _mediaInputs.remove(reference);
        _inputDisplayNames.remove(reference);
        _inputMimeTypes.remove(reference);
        _ownedStoragePaths.remove(reference);
      } catch (error) {
        debugPrint('Failed to discard unused flow input: $error');
        // Keep ownership so dispose can retry the cleanup.
      }
    }
  }

  // =========================================================================
  // Dirty check helpers
  // =========================================================================

  bool get _isDirty {
    if (!_isEditing) {
      return _nameController.text.trim().isNotEmpty ||
          _descController.text.trim().isNotEmpty ||
          _blocks.isNotEmpty ||
          _inputType != IOType.text;
    }
    return _nameController.text.trim() != _initialName ||
        _descController.text.trim() != _initialDesc ||
        _inputType != _initialInputType ||
        _blocksDiffer(_blocks, _initialBlocks);
  }

  bool _blocksDiffer(List<TaskFlowBlock> a, List<TaskFlowBlock> b) =>
      !TaskFlowChainEditor.sameBlocks(a, b);

  Future<bool> _showUnsavedChangesDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.taskFlowUiDiscardTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(AppLocalizations.of(context)!.taskFlowUiDiscardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.taskFlowUiContinueEditing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: ConstrainedText(
              AppLocalizations.of(context)!.taskFlowUiDiscard,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    return result == true;
  }

  /// Returns to run mode if entered from there, otherwise pops.
  ///
  /// On discard the local edits must be dropped — otherwise run mode would
  /// render the edited chain while [_startFlow] executes the persisted flow.
  void _goBackFromEdit() {
    _saveFeedback?.dismiss();
    final failedSave = _failedSave;
    if (failedSave != null) {
      final notifier = ref.read(taskFlowListProvider.notifier);
      // Only undo this editor's failed draft, not a newer external update.
      if (identical(notifier.getFlow(failedSave.id), failedSave)) {
        if (_isEditing) {
          notifier.updateFlow(
            failedSave.id,
            name: _initialName,
            description: _initialDesc,
            inputType: _initialInputType,
            blocks: _initialBlocks,
          );
        } else {
          notifier.removeFlow(failedSave.id);
        }
      }
      _failedSave = null;
    }
    if (_enteredFromRunMode) {
      setState(() {
        _isRunMode = true;
        _resetToInitial();
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Restore the local state from the last saved snapshots.
  void _resetToInitial() {
    _chain.reset(blocks: _initialBlocks, inputType: _initialInputType);
    _nameController.text = _initialName;
    _descController.text = _initialDesc;
  }

  // =========================================================================
  // Build entry – mode dispatch
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    if (_isRunMode) return _buildRunMode();
    return _buildEditMode();
  }

  // ============================================================
  // EDIT MODE (existing builder UI)
  // ============================================================

  Widget _buildEditMode() {
    final cs = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (!mounted || _isSaving) return;
        if (!_isDirty) {
          _goBackFromEdit();
          return;
        }
        final shouldDiscard = await _showUnsavedChangesDialog();
        if (shouldDiscard && context.mounted) {
          _goBackFromEdit();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: ConstrainedText(
            _isEditing
                ? AppLocalizations.of(context)!.taskFlowUiEditTitle
                : AppLocalizations.of(context)!.taskFlowUiCreateTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: AppLocalizations.of(context)!.taskFlowUiUndo,
              icon: const Icon(Icons.undo),
              onPressed: _isSaving || !_chain.canUndo ? null : _undoBlockEdit,
            ),
            FilledButton.icon(
              onPressed: _isSaving ? null : _saveFlow,
              icon: const Icon(Icons.save, size: 18),
              label: ConstrainedText(
                AppLocalizations.of(context)!.taskFlowUiSave,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: _isSaving,
          child: GestureDetector(
            onTap: () => FocusScope.of(context).unfocus(),
            child: Column(
              children: [
                Expanded(
                  child: BlockChainEditor(
                    editorHeader: _buildEditHeader(cs),
                    blocks: _blocks,
                    inputType: _inputType,
                    selectedBlockId: _chain.selectedBlockId,
                    onInputTypeChanged: (type) =>
                        setState(() => _chain.changeInputType(type)),
                    onAddBlock: _addBlock,
                    onEditBlock: _editBlock,
                    onDeleteBlock: _removeBlock,
                    onReplaceBlock: _replaceBlock,
                    onInsertBlock: _insertBlock,
                    onDuplicateBlock: (index) =>
                        setState(() => _chain.duplicate(index)),
                    onMoveBlock: (index, destination) =>
                        setState(() => _chain.move(index, destination)),
                    onTemporaryOutputsChanged: (enabled) =>
                        setState(() => _chain.setTemporaryOutputs(enabled)),
                    onTemporaryOutputChanged: (index, enabled) {
                      if (index < 0 || index >= _blocks.length) return;
                      final block = _blocks[index];
                      setState(
                        () => _chain.updateParams(
                          block.id,
                          Map<String, dynamic>.from(block.params)
                            ..[flowTemporaryOutputParam] = enabled,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditHeader(ColorScheme cs) {
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _nameController,
              enabled: !_isSaving,
              decoration: InputDecoration(
                label: ConstrainedText(
                  AppLocalizations.of(context)!.taskFlowUiNameHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
          ),
          Divider(
              height: 1, indent: 16, endIndent: 16, color: cs.outlineVariant),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _descController,
              enabled: !_isSaving,
              decoration: InputDecoration(
                label: ConstrainedText(
                  AppLocalizations.of(context)!.taskFlowUiDescriptionHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
              maxLines: 2,
              minLines: 1,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  void _undoBlockEdit() {
    _saveFeedback?.dismiss();
    setState(() => _chain.undo());
  }

  void _addBlock(BlockType typeKey) => _insertBlock(_blocks.length, typeKey);

  void _insertBlock(int index, BlockType typeKey) {
    setState(() => _chain.insert(index, typeKey));
  }

  void _removeBlock(int index) {
    setState(() => _chain.remove(index));
  }

  void _replaceBlock(int index, BlockType typeKey) {
    setState(() => _chain.replace(index, typeKey));
  }

  Future<void> _editBlock(int index) async {
    if (index < 0 || index >= _blocks.length) return;
    final block = _blocks[index];
    setState(() => _chain.select(block.id));
    // Settings receive their own nested values so cancellation cannot mutate
    // the draft, the persisted flow, or an undo snapshot.
    final updated = await showBlockEditorDialog(
      context,
      block: TaskFlowChainEditor.copyBlock(block),
      allowTemporaryOutput: isFlowTemporaryOutputEligible(_blocks, index),
    );
    if (updated != null && mounted) {
      setState(() => _chain.updateParams(block.id, updated.params));
    }
  }

  Future<void> _saveFlow({bool isRetry = false}) async {
    if (!mounted || _isSaving || _isRunMode) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      IslandFeedback.show(context,
          content: Text(AppLocalizations.of(context)!.taskFlowUiNameRequired),
          kind: IslandFeedbackKind.warning);
      return;
    }

    if (_chain.issues.isNotEmpty) {
      final issue = _chain.issues.first;
      IslandFeedback.show(context,
          content: Text(
            AppLocalizations.of(context)!.taskFlowUiStepNumber(
              issue.blockIndex + 1,
              localizedChainIssueMessage(
                issue,
                _blocks,
                _inputType,
                AppLocalizations.of(context)!,
              ),
            ),
          ),
          kind: IslandFeedbackKind.warning);
      return;
    }

    // Validate required params (e.g. the chat block's assistant) before
    // persisting — a flow that can never run should not be saveable.
    for (final block in _blocks) {
      final def = block.getDefinition();
      if (def == null) continue;
      for (final p in def.params) {
        if (!p.required) continue;
        final raw = block.params[p.key]?.toString() ?? '';
        if (raw.trim().isEmpty) {
          IslandFeedback.show(context,
              content: Text(
                AppLocalizations.of(context)!.taskFlowUiParameterRequired(
                  localizedBlockTypeLabel(def, AppLocalizations.of(context)!),
                  localizedBlockParamLabel(
                    def,
                    p,
                    AppLocalizations.of(context)!,
                  ),
                ),
              ),
              kind: IslandFeedbackKind.warning);
          return;
        }
      }
    }

    final notifier = ref.read(taskFlowListProvider.notifier);
    final current =
        _editingFlowId == null ? null : notifier.getFlow(_editingFlowId!);
    final flow = TaskFlowDefinition(
      id: _editingFlowId,
      name: name,
      description: _descController.text.trim(),
      inputType: _inputType,
      blocks: _blocks,
      createdAt: current?.createdAt,
    );
    // Keep the id on failure so retry replaces the same in-memory draft.
    _editingFlowId = flow.id;
    final feedbackScope = IslandFeedback.capture(context);
    final saveRoute = ModalRoute.of(context);
    final strings = AppLocalizations.of(context)!;
    setState(() => _isSaving = true);
    if (isRetry && _saveFeedback != null) {
      _saveFeedback!.updateText(
        strings.batchDlgSaving,
        kind: IslandFeedbackKind.progress,
      );
    } else {
      _saveFeedback?.dismiss();
      _saveFeedback = feedbackScope.show(
        content: Text(strings.batchDlgSaving),
        kind: IslandFeedbackKind.progress,
        // Pin this in-flight operation until its result updates the handle.
        onAction: () {},
      );
    }
    var saved = false;
    try {
      saved = await notifier.saveFlow(flow);
    } catch (_) {}
    if (!mounted) return;
    if (!saved && saveRoute?.isCurrent != true) {
      _saveFeedback?.dismiss();
      _saveFeedback = null;
    }
    _failedSave = saved ? null : flow;
    setState(() => _isSaving = false);
    if (!saved) {
      if (saveRoute?.isCurrent == true) {
        void retry() {
          if (mounted && saveRoute?.isCurrent == true) _retrySaveFlow();
        }

        if (isRetry && _saveFeedback != null) {
          _saveFeedback!.update(
            content: Text(strings.taskFlowUiSaveFailed),
            kind: IslandFeedbackKind.error,
            actionLabel: strings.taskFlowUiRetry,
            onAction: retry,
          );
        } else {
          _saveFeedback = feedbackScope.show(
            content: Text(strings.taskFlowUiSaveFailed),
            kind: IslandFeedbackKind.error,
            actionLabel: strings.taskFlowUiRetry,
            onAction: retry,
          );
        }
      }
      return;
    }
    final successMessage = Text(
      _isEditing ? strings.taskFlowUiUpdated : strings.taskFlowUiCreated,
    );
    if (saveRoute?.isCurrent == true && _saveFeedback != null) {
      _saveFeedback!.update(
        content: successMessage,
        kind: IslandFeedbackKind.success,
      );
    } else if (saveRoute?.isCurrent == true) {
      _saveFeedback = feedbackScope.show(
        content: successMessage,
        kind: IslandFeedbackKind.success,
      );
    } else {
      _saveFeedback?.dismiss();
      _saveFeedback = null;
    }
    _isEditing = true;

    _initialName = flow.name;
    _initialDesc = flow.description;
    _initialInputType = flow.inputType;
    _initialBlocks = TaskFlowChainEditor.copyBlocks(flow.blocks);
    _chain.clearHistory();

    if (_enteredFromRunMode) {
      // Return to run mode with fresh state snapshots
      setState(() => _isRunMode = true);
      return;
    }
    if (saveRoute?.isCurrent != true) return;
    _saveFeedback = null;
    Navigator.of(context).pop();
  }

  Future<void> _retrySaveFlow() async {
    if (!mounted || _isSaving || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await _saveFlow(isRetry: true);
  }

  // ============================================================
  // RUN MODE (merged from execution page)
  // ============================================================

  Widget _buildRunMode() {
    final cs = Theme.of(context).colorScheme;
    final flowName = _nameController.text.trim();

    if (flowName.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: ConstrainedText(
            AppLocalizations.of(context)!.taskFlowUiTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          centerTitle: true,
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                AppLocalizations.of(context)!.taskFlowUiNotFound,
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: ConstrainedText(
                  AppLocalizations.of(context)!.taskFlowUiBack,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          flowName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => setState(() => _isRunMode = false),
              tooltip: AppLocalizations.of(context)!.taskFlowUiEdit,
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  _buildRunOverviewCard(cs),
                  const SizedBox(height: 16),
                  _buildRunInputSection(cs),
                  const SizedBox(height: 24),
                  _buildRunSteps(cs),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('taskflow_start_run'),
                  onPressed:
                      !_isStarting && _canStartFlow() ? _startFlow : null,
                  icon: const Icon(Icons.play_arrow),
                  label: ConstrainedText(
                    AppLocalizations.of(context)!.taskFlowUiStart,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRunOverviewCard(ColorScheme cs) {
    final description = _descController.text.trim();
    if (description.isEmpty) return const SizedBox.shrink();
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(16),
      child: Text(
        description,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }

  Widget _buildRunSteps(ColorScheme cs) {
    final strings = AppLocalizations.of(context)!;
    final lastBlock = _blocks.isEmpty ? null : _blocks.last;
    final finalOutput = lastBlock == null
        ? localizedIoTypeLabel(_runInputType, strings)
        : lastBlock.followsDownstreamOutput
            ? strings.taskFlowOutputVideoAudioDownstream
            : localizedIoTypeDisplayLabel(lastBlock.outputTypeLabel, strings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                strings.taskFlowUiProcessingSteps,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              strings.taskFlowBlockCount(_blocks.length),
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _blocks.length; i++) ...[
          _RunTimelineStep(
            block: _blocks[i],
            index: i + 1,
            isLast: i == _blocks.length - 1,
            onTap: () => _showBlockInfo(_blocks[i].getDefinition(), _blocks[i]),
          ),
          if (i < _blocks.length - 1) const SizedBox(height: 12),
        ],
        if (_blocks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              strings.taskFlowValidationNoSteps,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.graphic_eq, size: 20, color: cs.tertiary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                strings.taskFlowUiOutputLabel(finalOutput),
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// The flow's first block definition — the run input section adapts to
  /// THIS block's input style ("直接运行该功能块"), not the flow's generic
  /// input type: CatCatch gets its URL + 时/分/秒 box, media blocks get a
  /// multi-select picker, text blocks keep the plain text field.
  BlockTypeDefinition? get _firstBlockDef {
    if (_blocks.isEmpty) return null;
    return _blocks.first.getDefinition();
  }

  /// The effective input type for the run input section: the first block's
  /// declared input, falling back to the flow's initial input type.
  IOType get _runInputType => _firstBlockDef?.inputType == IOType.any
      ? _inputType.userFacing
      : _firstBlockDef?.inputType ?? _inputType.userFacing;

  bool get _isFileRunInput => const {
        IOType.image,
        IOType.audio,
        IOType.video,
        IOType.file,
      }.contains(_runInputType);

  Widget _buildRunInputSection(ColorScheme cs) {
    final firstDef = _firstBlockDef;
    final strings = AppLocalizations.of(context)!;
    final label = firstDef == null
        ? localizedIoTypeLabel(_inputType.userFacing, strings)
        : localizedBlockTypeLabel(firstDef, strings);
    final inputIcon =
        firstDef?.typeKey == BlockType.catcatch || _runInputType == IOType.url
            ? Icons.link
            : _runInputType == IOType.image
                ? Icons.image_outlined
                : _runInputType == IOType.audio
                    ? Icons.audiotrack
                    : _runInputType == IOType.video
                        ? Icons.videocam_outlined
                        : _isFileRunInput
                            ? Icons.insert_drive_file_outlined
                            : Icons.text_fields;

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(inputIcon, size: 20, color: cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.taskFlowUiInput(label),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (firstDef?.typeKey == BlockType.catcatch)
              _buildCatCatchRunInput(cs)
            else if (_isFileRunInput)
              _buildMediaRunInput(cs)
            else
              TextField(
                controller: _inputController,
                decoration: InputDecoration(
                  hintText: AppLocalizations.of(context)!.taskFlowUiInputHint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  prefixIcon: Icon(inputIcon, size: 18),
                  filled: true,
                  fillColor: cs.surface,
                ),
                style: const TextStyle(fontSize: 14),
                maxLines: 3,
              ),
          ],
        ),
      ),
    );
  }

  // ====================================================================
  // Run input — CatCatch first block: the CatCatch page's main box
  // (URL + 时/分/秒 duration + preview). Multiple entries supported.
  // ====================================================================

  Widget _buildCatCatchRunInput(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < _catcatchInputs.length; i++) ...[
          _buildCatCatchInputCard(cs, i),
          if (i < _catcatchInputs.length - 1) const SizedBox(height: 10),
        ],
        if (_catcatchInputs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              AppLocalizations.of(context)!.taskFlowUiNoInput,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            key: const Key('taskflow_add_catcatch_input'),
            onPressed: () =>
                setState(() => _catcatchInputs.add(_CatCatchInputEntry())),
            icon: const Icon(Icons.add_link, size: 18),
            label: ConstrainedText(
              AppLocalizations.of(context)!.taskFlowUiAddResource,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCatCatchInputCard(ColorScheme cs, int index) {
    final entry = _catcatchInputs[index];
    final preview = _catcatchDurationPreview(entry);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    hint: AppLocalizations.of(context)!.taskFlowUiUrlHint,
                    child: TextField(
                      controller: entry.urlController,
                      statesController: entry.urlHintStates,
                      decoration: InputDecoration(
                        hint: ExcludeSemantics(
                          child: ConstrainedInputHint(
                            AppLocalizations.of(context)!.taskFlowUiUrlHint,
                            statesController: entry.urlHintStates,
                          ),
                        ),
                        prefixIcon: const Icon(Icons.link, size: 20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                        fillColor: cs.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 36,
                  height: 36,
                  child: IconButton(
                    icon: Icon(Icons.close, size: 18, color: cs.error),
                    onPressed: () {
                      setState(() {
                        entry.dispose();
                        _catcatchInputs.removeAt(index);
                      });
                    },
                    tooltip:
                        AppLocalizations.of(context)!.taskFlowUiDeleteInput,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: entry.hourController,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.taskFlowUiHour,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      hintText: '0',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      filled: true,
                      fillColor: cs.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: entry.minuteController,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.taskFlowUiMinute,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      hintText: '0',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      filled: true,
                      fillColor: cs.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: entry.secondController,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.taskFlowUiSecond,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      hintText: '0',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      filled: true,
                      fillColor: cs.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Row(
                children: [
                  Icon(Icons.timer_outlined, size: 16, color: cs.primary),
                  const SizedBox(width: 4),
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        Expanded(
                          child: ConstrainedText(
                            AppLocalizations.of(context)!.taskFlowUiPreview,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Expanded(
                          child: ConstrainedText(
                            preview,
                            style: TextStyle(
                              fontSize: 13,
                              color: cs.primary,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'monospace',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: ConstrainedText(
                      AppLocalizations.of(context)!.taskFlowUiDurationFormat,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 4),
              child: Text(
                AppLocalizations.of(context)!.taskFlowUiDurationHint,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _catcatchEntrySeconds(_CatCatchInputEntry entry) {
    final h = int.tryParse(entry.hourController.text.trim()) ?? 0;
    final m = int.tryParse(entry.minuteController.text.trim()) ?? 0;
    final s = int.tryParse(entry.secondController.text.trim()) ?? 0;
    return totalSeconds(hours: h, minutes: m, seconds: s);
  }

  String _catcatchDurationPreview(_CatCatchInputEntry entry) {
    final total = _catcatchEntrySeconds(entry);
    return formatHms(
      DurationResult(
        hours: total ~/ 3600,
        minutes: (total % 3600) ~/ 60,
        seconds: total % 60,
      ),
    );
  }

  bool _isValidUrl(String trimmed) {
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  // ====================================================================
  // Run input — media first block (OCR/ASR/audioSeparation): the in-app
  // multi-select picker. "必须确切的选择" — no manual path/identifier
  // typing, the user picks real files from app storage.
  // ====================================================================

  Widget _buildMediaRunInput(ColorScheme cs) {
    final isImage = _runInputType == IOType.image;
    final isAudio = _runInputType == IOType.audio;
    final isFile = _runInputType == IOType.file;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            key: const Key('taskflow_pick_media_input'),
            onPressed: _isStarting || _isPickingFiles ? null : _pickMediaInputs,
            icon: Icon(
              isImage
                  ? Icons.image_outlined
                  : isAudio
                      ? Icons.audiotrack
                      : isFile
                          ? Icons.insert_drive_file_outlined
                          : Icons.videocam_outlined,
              size: 16,
            ),
            label: ConstrainedText(
              isImage
                  ? AppLocalizations.of(context)!.taskFlowUiSelectImages
                  : isAudio
                      ? AppLocalizations.of(context)!.taskFlowUiSelectAudio
                      : isFile
                          ? AppLocalizations.of(context)!.taskFlowUiSelectFiles
                          : AppLocalizations.of(context)!.taskFlowUiSelectVideo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (_mediaInputs.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (int i = 0; i < _mediaInputs.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    isImage
                        ? Icons.image
                        : isAudio
                            ? Icons.audiotrack
                            : isFile
                                ? Icons.insert_drive_file
                                : Icons.videocam,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ConstrainedText(
                      _inputDisplayNames[_mediaInputs[i]] ??
                          _fileName(_mediaInputs[i]),
                      style: Theme.of(context).textTheme.bodyMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close,
                      size: 16,
                      color: cs.error.withValues(alpha: 0.8),
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: AppLocalizations.of(context)!.taskFlowUiRemove,
                    onPressed: _isStarting || _isPickingFiles
                        ? null
                        : () async {
                            if (_isStarting || _isPickingFiles) return;
                            final reference = _mediaInputs[i];
                            setState(() {
                              _inputDisplayNames.remove(reference);
                              _inputMimeTypes.remove(reference);
                              _manifestStoragePaths.remove(reference);
                              _manifestTypes.remove(reference);
                              _mediaInputs.removeAt(i);
                            });
                            if (_unsubmittedFileInputs.contains(reference)) {
                              final storagePath = _ownedStoragePaths[reference];
                              if (storagePath == null) {
                                _unsubmittedFileInputs.remove(reference);
                                return;
                              }
                              try {
                                await AttachmentStorage.deleteFile(storagePath);
                                _unsubmittedFileInputs.remove(reference);
                                _ownedStoragePaths.remove(reference);
                              } catch (error) {
                                if (mounted) {
                                  IslandFeedback.show(context,
                                      content: Text(
                                        AppLocalizations.of(context)!
                                            .taskFlowUiCleanupError(
                                          error.toString(),
                                        ),
                                      ),
                                      kind: IslandFeedbackKind.error);
                                }
                              }
                            }
                          },
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  bool _canStartFlow() {
    if (_isPickingFiles) return false;
    if (_firstBlockDef?.typeKey == BlockType.catcatch) {
      final urls = _catcatchInputs
          .map((e) => e.urlController.text.trim())
          .where((url) => url.isNotEmpty)
          .toList();
      return urls.isNotEmpty && urls.every(_isValidUrl);
    }
    if (_isFileRunInput) {
      return _mediaInputs.isNotEmpty;
    }
    return _inputController.text.trim().isNotEmpty;
  }

  String _fileName(String path) {
    final sep = path.contains('\\') ? '\\' : '/';
    final parts = path.split(sep);
    return parts.isNotEmpty ? parts.last : path;
  }

  void _showBlockInfo(BlockTypeDefinition? def, TaskFlowBlock block) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          def == null
              ? localizedBlockTypeName(block.typeKey, strings)
              : localizedBlockTypeLabel(def, strings),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context)!.taskFlowUiBlockInputValue(
                  def == null
                      ? '-'
                      : localizedIoTypeLabel(def.inputType, strings),
                ),
                style: TextStyle(fontSize: 14, color: cs.onSurface),
              ),
              const SizedBox(height: 4),
              Text(
                strings.taskFlowUiBlockOutputValue(
                  def == null
                      ? '-'
                      : (block.followsDownstreamOutput
                          ? strings.taskFlowOutputVideoAudioDownstream
                          : localizedIoTypeDisplayLabel(
                              block.outputTypeLabel,
                              strings,
                            )),
                ),
                style: TextStyle(fontSize: 14, color: cs.onSurface),
              ),
              if (block.params.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  AppLocalizations.of(context)!.taskFlowUiParameters,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                ...block.params.entries.map((e) {
                  final paramDef =
                      def?.params.where((p) => p.key == e.key).firstOrNull;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: Text(
                            '${paramDef == null ? e.key : localizedBlockParamLabel(def!, paramDef, strings)}: ',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: cs.primary),
                          ),
                        ),
                        Expanded(
                          // Friendly display — raw ids (assistant uuids,
                          // voice ids, model indices) must never appear.
                          child: Text(
                            friendlyParamValue(
                              paramDef,
                              e.value,
                              ref,
                              strings: strings,
                              params: block.params,
                            ),
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              AppLocalizations.of(context)!.taskFlowUiClose,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // Run mode – start execution
  // =========================================================================

  /// Opens the in-app media picker in MULTI-SELECT mode for the first
  /// block's input type (OCR → images, ASR → audio, audioSeparation →
  /// video, or a generic file for the assistant) and appends durable file
  /// references to [_mediaInputs].
  ///
  /// Path-only mode: no file bytes are buffered — the dialog resolves each
  /// record's storage path via [MediaPickerConfig.onRecordsPicked] before
  /// closing. Generic files are copied into attachment storage so queued and
  /// retried executions can still read them after the picker cache expires.
  Future<void> _pickMediaInputs() async {
    if (_isStarting || _isPickingFiles) return;
    setState(() => _isPickingFiles = true);
    final ioType = _runInputType;
    try {
      switch (ioType) {
        case IOType.image:
          await _pickMediaPaths<ImageRecord>(
            title: AppLocalizations.of(context)!.taskFlowUiSelectAppImages,
            emptyIcon: Icons.image_outlined,
            emptyText: AppLocalizations.of(context)!.taskFlowUiNoImages,
            fileIcon: Icons.image,
            fileIconColor: Colors.blue,
            loadRecords: ImageManifest.loadRecords,
            loadFolders: ImageManifest.getAllFolders,
            manifestType: FlowInputManifestType.image,
            resolvePath: (r) => ImageManifest.readFilePath(r.storagePath),
          );
        case IOType.audio:
          await _pickMediaPaths<AudioRecord>(
            title: AppLocalizations.of(context)!.taskFlowUiSelectAppAudio,
            emptyIcon: Icons.multitrack_audio_outlined,
            emptyText: AppLocalizations.of(context)!.taskFlowUiNoAudio,
            fileIcon: Icons.audiotrack,
            fileIconColor: Colors.green,
            loadRecords: FileManifest.loadRecords,
            loadFolders: FileManifest.getAllFolders,
            manifestType: FlowInputManifestType.audio,
            resolvePath: (r) => FileManifest.readFilePath(r.storagePath),
          );
        case IOType.video:
          await _pickMediaPaths<VideoRecord>(
            title: AppLocalizations.of(context)!.taskFlowUiSelectAppVideo,
            emptyIcon: Icons.videocam_outlined,
            emptyText: AppLocalizations.of(context)!.taskFlowUiNoVideo,
            fileIcon: Icons.videocam,
            fileIconColor: Colors.orange,
            loadRecords: VideoManifest.loadRecords,
            loadFolders: VideoManifest.getAllFolders,
            manifestType: FlowInputManifestType.video,
            resolvePath: (r) => VideoManifest.readFilePath(r.storagePath),
          );
        case IOType.file:
          await _pickGenericFileInputs();
        default:
          break; // text/url/any use the text input
      }
    } finally {
      if (mounted) setState(() => _isPickingFiles = false);
    }
  }

  Future<void> _pickGenericFileInputs() async {
    final savedPaths = <String>[];
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final selected = <String, String>{};
      final owned = <String, String>{};
      for (final file in files) {
        final bytes = await _readGenericFile(file);
        final storagePath = await AttachmentStorage.saveFile(file.name, bytes);
        savedPaths.add(storagePath);
        // Keep the local path expected by FlowRunInput callers. The separate
        // ownedStoragePath remains the durable key used when persisting runs.
        final reference = kIsWeb
            ? storagePath
            : p.join(
                await AttachmentStorage.getStorageDirPath(),
                p.basename(storagePath),
              );
        selected[reference] = file.name;
        owned[reference] = storagePath;
      }
      if (!mounted || _isStarting) {
        for (final path in savedPaths) {
          await AttachmentStorage.deleteFile(path);
        }
        return;
      }
      setState(() {
        _mediaInputs.addAll(
          selected.keys.where((reference) => !_mediaInputs.contains(reference)),
        );
        _inputDisplayNames.addAll(selected);
        _ownedStoragePaths.addAll(owned);
        _unsubmittedFileInputs.addAll(selected.keys);
      });
    } catch (error) {
      for (final path in savedPaths) {
        try {
          await AttachmentStorage.deleteFile(path);
        } catch (_) {}
      }
      if (mounted) {
        IslandFeedback.show(context,
            content: Text(
              AppLocalizations.of(context)!
                  .taskFlowUiFileSelectFailed(error.toString()),
            ),
            kind: IslandFeedbackKind.error);
      }
    }
  }

  Future<Uint8List> _readGenericFile(PlatformFile file) async {
    final strings = AppLocalizations.of(context)!;
    // Task Flow retains its 20 MiB image-input bound. Other file sizes are
    // governed by the selected block and provider endpoint.
    Never imageTooLarge() => throw FormatException(
          strings.taskFlowUiFileTooLarge(
            maxFlowImageInputBytes ~/ (1024 * 1024),
            file.name,
          ),
        );
    bool isImage(List<int> header) =>
        flowMimeType(flowFileMimeType(file.name, headerBytes: header)) ==
        IOType.image;

    Uint8List bytes;
    if (!kIsWeb && file.path != null) {
      final handle = await File(file.path!).open();
      try {
        final length = await handle.length();
        final reportedLength = file.lengthSync();
        final header = await handle.read(32);
        if (header.isEmpty)
          throw StateError(strings.taskFlowUiFileUnreadable(file.name));
        if (isImage(header) &&
            ((reportedLength != null &&
                    reportedLength > maxFlowImageInputBytes) ||
                length > maxFlowImageInputBytes)) {
          imageTooLarge();
        }
        await handle.setPosition(0);
        bytes = await handle.read(length + 1);
        final finalLength = await handle.length();
        if (isImage(bytes.take(32).toList()) &&
            bytes.length > maxFlowImageInputBytes) {
          imageTooLarge();
        }
        if (bytes.length != length || finalLength != length) {
          throw StateError(strings.taskFlowUiFileUnreadable(file.name));
        }
      } finally {
        await handle.close();
      }
    } else {
      final builder = BytesBuilder(copy: false);
      final header = <int>[];
      await for (final chunk in file.readAsByteStream()) {
        if (header.length < 32) {
          header.addAll(chunk.take(32 - header.length));
        }
        if (header.isNotEmpty &&
            isImage(header) &&
            builder.length + chunk.length > maxFlowImageInputBytes) {
          imageTooLarge();
        }
        builder.add(chunk);
      }
      bytes = builder.takeBytes();
    }

    if (bytes.isEmpty)
      throw StateError(strings.taskFlowUiFileUnreadable(file.name));
    final image = isImage(bytes.take(32).toList());
    final reportedLength = file.lengthSync();
    if (image &&
        ((reportedLength != null && reportedLength > maxFlowImageInputBytes) ||
            bytes.length > maxFlowImageInputBytes)) {
      imageTooLarge();
    }
    return bytes;
  }

  Future<void> _pickMediaPaths<T>({
    required String title,
    required IconData emptyIcon,
    required String emptyText,
    required IconData fileIcon,
    required Color fileIconColor,
    required Future<List<T>> Function() loadRecords,
    required Future<Set<String>> Function() loadFolders,
    required FlowInputManifestType manifestType,
    required Future<String?> Function(T record) resolvePath,
  }) async {
    final paths = <String>[];
    final names = <String, String>{};
    final manifestPaths = <String, String>{};
    var unresolvedRecords = 0;
    // Multi-select path-only mode: no readFile — the dialog resolves each
    // record's path via onRecordsPicked without buffering the files.
    final result = await showMediaPickerDialog<T>(
      context,
      MediaPickerConfig<T>(
        title: title,
        emptyIcon: emptyIcon,
        emptyText: emptyText,
        fileIcon: fileIcon,
        fileIconColor: fileIconColor,
        multiSelect: true,
        loadRecords: loadRecords,
        loadFolders: loadFolders,
        displayName: (record) {
          final dynamic r = record;
          return (r.name as String?) ?? '';
        },
        subtitleBuilder: (record) {
          final dynamic r = record;
          final format = (r.format as String?) ?? '';
          final size = (r.size as int?) ?? 0;
          return Text(
            '$format · ${_formatBytes(size)}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          );
        },
        onRecordsPicked: (records) async {
          // Resolved before the dialog pops; the paths land in [paths]
          // for the caller below.
          for (final record in records) {
            final path = await resolvePath(record);
            if (path != null && path.isNotEmpty) {
              paths.add(path);
              final dynamic named = record;
              final storagePath = named.storagePath as String?;
              if (storagePath != null && storagePath.isNotEmpty) {
                manifestPaths[path] = storagePath;
              }
              final name = named.name as String?;
              final format = named.format as String?;
              if (name != null && name.isNotEmpty) {
                names[path] = flowMediaRecordFileName(name, format ?? '');
              }
            } else {
              unresolvedRecords++;
            }
          }
        },
      ),
    );

    if (result == null || !mounted || _isStarting) return;
    // On web and in-memory test mode readFilePath returns a WebFileStore key,
    // not a filesystem path — skip the existence check there.
    final valid = <String>[];
    for (final path in paths) {
      if (kIsWeb ||
          (WebFileStore.isTestMode && await WebFileStore.exists(path)) ||
          File(path).existsSync()) {
        valid.add(path);
      }
    }
    if (!mounted || _isStarting) return;
    final unavailableCount = unresolvedRecords + paths.length - valid.length;
    if (unavailableCount > 0) {
      IslandFeedback.show(context,
          content: Text(
            AppLocalizations.of(context)!
                .taskFlowUiSelectedFilesUnavailable(unavailableCount),
          ),
          kind: IslandFeedbackKind.warning);
      return;
    }
    // Skip paths already selected — re-picking the same file must not
    // fan out a duplicate execution.
    final fresh = valid.where((p) => !_mediaInputs.contains(p)).toList();
    setState(() {
      _mediaInputs.addAll(fresh);
      for (final path in fresh) {
        final name = names[path];
        if (name != null) _inputDisplayNames[path] = name;
        final manifestPath = manifestPaths[path];
        if (manifestPath != null) {
          _manifestStoragePaths[path] = manifestPath;
          _manifestTypes[path] = manifestType;
        }
      }
    });
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Collects run input cards according to the first block's input style.
  List<FlowRunInput> _collectRunInputs() {
    if (_firstBlockDef?.typeKey == BlockType.catcatch) {
      final urls = [
        for (var index = 0; index < _catcatchInputs.length; index++)
          if (_catcatchInputs[index].urlController.text.trim().isNotEmpty)
            FlowRunInput(
              text: _catcatchInputs[index].urlController.text.trim(),
              durationSec: _catcatchEntrySeconds(_catcatchInputs[index]),
              sourceIndex: index,
            ),
      ];
      if (urls.isEmpty) return const [];
      // One submission is one logical execution: URL count must never fan out
      // TaskFlowExecution records or downstream assistant conversations.
      return [
        FlowRunInput(
          text: urls.first.text,
          durationSec: urls.first.durationSec,
          childInputs: urls,
        ),
      ];
    }
    if (_isFileRunInput) {
      return [
        for (final path in _mediaInputs)
          FlowRunInput(
            text: path,
            mimeType: _inputMimeTypes[path],
            fileName: _inputDisplayNames[path],
            ownedStoragePath: _ownedStoragePaths[path],
            manifestStoragePath: _manifestStoragePaths[path],
            manifestType: _manifestTypes[path],
          ),
      ];
    }
    final text = _inputController.text.trim();
    return text.isEmpty ? const [] : [FlowRunInput(text: text)];
  }

  String _localizedValidationMessage(
    TaskFlowValidationException error,
    AppLocalizations strings,
  ) {
    final message = error.message;
    final blockIndex = error.blockIndex;
    final block = error.blockId == null
        ? null
        : _blocks.where((item) => item.id == error.blockId).firstOrNull;
    final definition = block?.getDefinition();
    final blockLabel =
        definition == null ? '' : localizedBlockTypeLabel(definition, strings);

    switch (message) {
      case '任务流没有步骤，请先添加功能块':
        return strings.taskFlowValidationNoSteps;
      case '请添加运行输入':
        return strings.taskFlowValidationInputRequired;
      case '任务流已删除，请重新选择':
        return strings.taskFlowValidationFlowRemoved;
      case '初始输入类型已修改，请重新选择运行输入':
        return strings.taskFlowValidationInputTypeChanged;
      case '旧记录没有运行快照，请选择使用最新配置重试':
        return strings.taskFlowValidationSnapshotMissing;
      case '助手模型未选择或不可用，请先在对话页选择模型或给助手设置默认模型':
        return strings.taskFlowValidationAssistantModelMissing;
      case '已保存的步骤文件不存在、为空或无法读取，请重新运行':
        return strings.taskFlowValidationSavedFileUnavailable;
      case '功能块已不受支持，请替换此步骤':
        return strings.taskFlowValidationUnsupportedBlock;
      case '助手绑定的模型已删除或供应商配置不可用，请在助手设置中重新选择模型':
        return strings.taskFlowValidationAssistantModelUnavailable;
      default:
        break;
    }

    if (error.inputIndex != null) {
      final inputNumber = (error.inputIndex! + 1).toString();
      final separator = message.indexOf('：');
      final detail =
          separator < 0 ? message : message.substring(separator + 1).trim();
      if (detail == '文件不存在、为空或无法读取，请重新选择文件') {
        return strings.taskFlowValidationInputFileUnavailable(inputNumber);
      }
      if (detail == '请输入有效的 HTTP 或 HTTPS 链接') {
        return strings.taskFlowValidationInputUrlInvalid(inputNumber);
      }
      if (detail == '输入为空，请重新输入或选择文件') {
        return strings.taskFlowValidationInputEmpty(inputNumber);
      }
      if (detail == '助手对话图片超过 20 MB，请选择较小图片') {
        return strings.taskFlowValidationImageTooLarge(inputNumber);
      }
      if (detail == '助手对话附件超过 10 MB，请选择较小文件') {
        return strings.taskFlowValidationAttachmentTooLarge(inputNumber);
      }
      if (detail == '助手对话图片无法压缩到 10 MB 以下，请选择较小图片') {
        return strings.taskFlowValidationImageCompressionFailed(inputNumber);
      }
      if (detail == '助手对话不支持 SVG 图片附件，请转换为 PNG 或 JPEG') {
        return strings.taskFlowValidationSvgUnsupported(inputNumber);
      }
      if (detail == '此助手的 Anthropic 对话格式只支持图片和 PDF 附件，请选择支持此文件的助手') {
        return strings.taskFlowValidationEndpointPdfOnly(inputNumber);
      }
      if (detail == '文本附件不是有效的 UTF-8 编码，请转换后重试') {
        return strings.taskFlowValidationTextEncodingFailed(inputNumber);
      }
      final typeMismatch =
          RegExp(r'^文件实际类型为(.+)，需要(.+)，请重新选择文件$').firstMatch(detail);
      if (typeMismatch != null) {
        return strings.taskFlowValidationFileTypeMismatch(
          inputNumber,
          localizedIoTypeDisplayLabel(typeMismatch.group(1)!, strings),
          localizedIoTypeDisplayLabel(typeMismatch.group(2)!, strings),
        );
      }
      final imageMime = RegExp(r'^助手对话不支持 (.+) 图片附件，请转换为 PNG、JPEG、GIF 或 WebP$')
          .firstMatch(detail);
      if (imageMime != null) {
        return strings.taskFlowValidationImageMimeUnsupported(
          inputNumber,
          imageMime.group(1)!,
        );
      }
      final audioMime =
          RegExp(r'^助手对话不支持 (.+) 音频附件，请转换为 MP3、WAV 或 M4A$').firstMatch(detail);
      if (audioMime != null) {
        return strings.taskFlowValidationAudioMimeUnsupported(
          inputNumber,
          audioMime.group(1)!,
        );
      }
      final unsupportedEndpointMedia = RegExp(
        r'^此助手的 Anthropic 对话格式不支持(.+)附件，请选择支持此媒体的助手$',
      ).firstMatch(detail);
      if (unsupportedEndpointMedia != null) {
        return strings.taskFlowValidationEndpointMediaUnsupported(
          inputNumber,
          localizedIoTypeDisplayLabel(
            unsupportedEndpointMedia.group(1)!,
            strings,
          ),
        );
      }
      return strings.taskFlowValidationInputError(inputNumber, detail);
    }

    if (definition != null && block != null) {
      if (message.contains('为必填项')) {
        final parameter = definition.params
            .where((item) => message.contains('「${item.label}」'))
            .firstOrNull;
        if (parameter != null) {
          return strings.taskFlowValidationRequiredParameter(
            localizedBlockParamLabel(definition, parameter, strings),
            blockLabel,
          );
        }
      }
      if (message.startsWith('旧版模型选择需要确认')) {
        return strings.taskFlowValidationLegacyModel(blockLabel);
      }
      if (message.startsWith('模型未选择、已删除或供应商配置不可用')) {
        return strings.taskFlowValidationModelUnavailable(blockLabel);
      }
      if (message.startsWith('助手未选择或已删除')) {
        return strings.taskFlowValidationAssistantUnavailable(blockLabel);
      }
      if (message.startsWith('资源选择策略或输出类型无效')) {
        return strings.taskFlowValidationPolicyInvalid(blockLabel);
      }
      if (message.startsWith('输出类型无效')) {
        return strings.taskFlowValidationOutputInvalid(blockLabel);
      }
      if (message.startsWith('资源选择策略无效')) {
        return strings.taskFlowValidationResourcePolicyInvalid(blockLabel);
      }
      if (blockIndex != null &&
          (message.startsWith('下游需要') ||
              message.startsWith('初始输入') ||
              message.startsWith('上一步输出'))) {
        return localizedChainIssueMessage(
          TaskFlowChainIssue(block.id, blockIndex, message),
          _blocks,
          _inputType,
          strings,
        );
      }
    }
    return message;
  }

  Future<void> _showValidationError(TaskFlowValidationException error) async {
    final strings = AppLocalizations.of(context)!;
    final message = _localizedValidationMessage(error, strings);
    final displayedMessage = error.blockIndex == null
        ? message
        : strings.taskFlowUiStepNumber(error.blockIndex! + 1, message);
    IslandFeedback.show(context,
        content: Text(displayedMessage), kind: IslandFeedbackKind.warning);
    if (error.isInputError) return;
    setState(() => _isRunMode = false);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || error.blockId == null) return;
    final index = _blocks.indexWhere((b) => b.id == error.blockId);
    if (index >= 0) await _editBlock(index);
  }

  Future<void> _startFlow() async {
    if (_isStarting || _isPickingFiles) return;
    final inputs = _collectRunInputs();
    final execNotifier = ref.read(taskFlowExecutionsProvider.notifier);
    setState(() => _isStarting = true);
    late final List<String> executionIds;
    try {
      executionIds = await ref
          .read(taskFlowExecutionServiceProvider)
          .launchFlowMany(_editingFlowId!, inputs);
      await _releaseInputsAfterLaunch(execNotifier, executionIds.isNotEmpty);
    } on TaskFlowValidationException catch (error) {
      if (mounted) {
        await _showValidationError(error);
      }
      return;
    } catch (error) {
      // Failed saves can retain retry records that already own picker copies.
      _unsubmittedFileInputs.removeWhere((reference) {
        if (!execNotifier.mounted) return true;
        final path = _ownedStoragePaths[reference];
        return path != null && execNotifier.referencesInputStoragePath(path);
      });
      if (mounted) {
        IslandFeedback.show(context,
            content: Text(
              taskFlowLaunchErrorMessage(error, AppLocalizations.of(context)!),
            ),
            kind: IslandFeedbackKind.error);
      }
      return;
    } finally {
      if (mounted) {
        setState(() => _isStarting = false);
      } else {
        // A failed launch may settle after the page has already been closed.
        // Successful launches cleared this set before reaching this point.
        _discardAllUnsubmittedInputs();
      }
    }

    if (mounted) {
      final feedbackScope = IslandFeedback.capture(context);
      final queuedMessage = inputs.length == 1
          ? AppLocalizations.of(context)!.taskFlowUiQueuedOne
          : AppLocalizations.of(context)!.taskFlowUiQueuedMany(inputs.length);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TaskFlowRunPage(executionIds: executionIds),
        ),
      );
      feedbackScope.show(
        content: Text(queuedMessage),
        kind: IslandFeedbackKind.info,
      );
    }
  }
}
