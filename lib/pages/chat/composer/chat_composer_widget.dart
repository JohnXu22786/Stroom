import 'dart:async';
import 'dart:convert';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart'
    show kIsWeb, listEquals, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mime/mime.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/providers/provider_config.dart'
    show CustomParam, ReasoningParam, findEffortParam, providerEntriesProvider;
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/utils/edited_image_metadata.dart';
import 'package:stroom/utils/system_pick_utils.dart';
import 'package:stroom/widgets/file_preview.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/widgets/chat_attachment_panel.dart';
import 'package:stroom/widgets/drag_sort_area.dart' show kDragSortDelay;
import 'package:stroom/widgets/image_preview_dialog.dart';
import 'package:stroom/widgets/inline_camera_capture.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/services/chat_protocol.dart';
import 'package:stroom/services/skill_tool_service.dart';

import 'package:stroom/services/chat_adapter.dart' show AvailableModel;
import 'package:stroom/utils/provider_model_identity.dart';

import 'chat_setting_panels.dart';
import 'chat_file_picker_dialog.dart';
import 'composer_shared.dart';

import '../../../widgets/constrained_text.dart';

part 'chat_composer_widget_draft.dart';
part 'chat_composer_widget_attachments.dart';
part 'chat_composer_widget_panels.dart';
part 'chat_model_picker.dart';
part 'chat_composer_widget_build_sections.dart';

/// Tap-region group shared by the composer input and the chat message
/// list. With the app-wide tap-outside blur ([TapOutsideUnfocus]), a tap on
/// the message list while composing would otherwise count as "outside" and
/// unfocus the composer, closing the keyboard the moment the user touches
/// the list to scroll. Grouping the list with the composer keeps the
/// deliberate chat behavior: the keyboard stays up while the user
/// reads/scrolls the list, and is dismissed via the keyboard's own close
/// key or the page's keyboard-dismiss button.
const chatComposerTapRegionGroupId = ValueKey('chat-composer-tap-region');

({String query, int start, int end})? composerMentionAt(
  String text,
  int caret,
) {
  if (caret < 0 || caret > text.length) return null;
  final beforeCaret = text.substring(0, caret);
  final match = RegExp(r'(?:^|\s)@([\w.-]*)$').firstMatch(beforeCaret);
  if (match == null) return null;
  final query = match.group(1) ?? '';
  return (query: query, start: caret - query.length - 1, end: caret);
}

class ChatComposerWidget extends ConsumerStatefulWidget {
  final void Function(String text, List<Attachment> attachments) onSend;
  final Future<bool> Function(
    String text,
    List<Attachment> attachments,
    List<String> skillIds,
  )?
  onSendWithSkillIds;
  final Future<bool> Function(
    String text,
    List<Attachment> attachments,
    List<String> skillIds,
    List<String> toolNames,
  )?
  onSendWithReferences;

  /// Check the live topic and history lock before clearing a submitted draft.
  final bool Function()? canSubmit;
  final VoidCallback onStop;
  final ValueChanged<Attachment>? onPreviewAttachment;
  final List<ToolDefinition> mcpTools;
  final Set<String> enabledTools;
  final ValueChanged<Set<String>> onEnabledToolsChanged;
  final List<AvailableModel> availableModels;
  final List<String> modelNames;
  final List<String>? modelIdentities;
  final int selectedModelIndex;
  final ValueChanged<int> onModelSelected;
  final ValueChanged<String>? onModelIdentitySelected;
  final String? conversationId;
  final String? assistantId;
  final List<String> skillIds;
  final String initialDraftText;
  @visibleForTesting
  final Future<XFile?> Function()? testCameraPicker;
  final InlineCameraSessionFactory? testCameraSessions;

  /// 该对话未发送的附件草稿（按对话隔离，与 [initialDraftText] 一起
  /// 恢复）。图片附件带预压缩 base64（发送零等待），文件附件只带
  /// 引用（恢复时重新读取编码）。
  final List<Attachment> initialDraftAttachments;
  final ValueChanged<List<String>>? onModelsReordered;
  final ValueChanged<List<String>>? onModelIdentitiesReordered;
  final List<ReasoningParam> reasoningParams;
  final List<CustomParam> customParams;

  // ── Edit mode support ──
  /// When non-null, the composer enters edit mode for the given message.
  final String? editingMessageId;

  /// The text to pre-fill when entering edit mode.
  final String? editingMessageText;

  /// The original attachments of the message being edited, pre-populated
  /// in the pending area so the user can see, add, or remove them.
  final List<Attachment>? editingMessageAttachments;
  final List<String> editingReferencedSkillIds;
  final Map<String, String> editingReferencedSkillNames;
  final List<String> editingReferencedToolNames;
  final Map<String, String> editingManualSkillContentSnapshots;

  /// Called when user taps send in edit mode.
  /// Passes the message id, edited text, and all pending attachments
  /// (original + newly added, minus any removed).
  final void Function(
    String messageId,
    String text,
    List<Attachment> attachments,
  )?
  onEditSend;
  final void Function(
    String messageId,
    String text,
    List<Attachment> attachments,
    List<String> skillIds,
    Map<String, String> skillNames,
    List<String> toolNames,
    Map<String, String> skillContentSnapshots,
  )?
  onEditSendWithReferences;

  /// Called when user taps X on the edit capsule to cancel editing.
  final VoidCallback? onEditCancel;

  /// Whether the data-loss warning should be shown when entering edit mode.
  /// The chat page sets this when the edited message has newer messages
  /// below it (re-sending the edit would delete them). When set, the
  /// warning pill replaces the edit capsule immediately on entry (fading
  /// in), then fades out on auto-hide (2s of full visibility after the
  /// fade-in) or close so the edit capsule fades back in.
  final bool showEditWarningOnEntry;

  /// Bumped by the chat page on every explicit edit entry
  /// ([ChatPage._startEditMessage]). The composer re-arms the warning when
  /// the count changes even for the same message id, so re-tapping edit on
  /// the message being edited re-shows the warning after a dismissal.
  final int editWarningArmCount;

  const ChatComposerWidget({
    super.key,
    required this.onSend,
    this.onSendWithSkillIds,
    this.onSendWithReferences,
    required this.onStop,
    this.canSubmit,
    this.onPreviewAttachment,
    this.mcpTools = const [],
    this.enabledTools = const {},
    required this.onEnabledToolsChanged,
    this.availableModels = const [],
    this.modelNames = const [],
    this.modelIdentities,
    this.selectedModelIndex = 0,
    required this.onModelSelected,
    this.onModelIdentitySelected,
    this.conversationId,
    this.assistantId,
    this.skillIds = const [],
    this.initialDraftText = '',
    this.testCameraPicker,
    this.testCameraSessions,
    this.initialDraftAttachments = const [],
    this.onModelsReordered,
    this.onModelIdentitiesReordered,
    this.reasoningParams = const [],
    this.customParams = const [],
    this.editingMessageId,
    this.editingMessageText,
    this.editingMessageAttachments,
    this.editingReferencedSkillIds = const [],
    this.editingReferencedSkillNames = const {},
    this.editingReferencedToolNames = const [],
    this.editingManualSkillContentSnapshots = const {},
    this.onEditSend,
    this.onEditSendWithReferences,
    this.onEditCancel,
    this.showEditWarningOnEntry = false,
    this.editWarningArmCount = 0,
  });

  @override
  ConsumerState<ChatComposerWidget> createState() => ChatComposerWidgetState();
}

class _PendingAttachmentImport {
  _PendingAttachmentImport({
    required this.id,
    required this.fileName,
    required this.bytes,
    required this.origin,
  });

  final String id;
  final String fileName;
  final Uint8List bytes;
  final _PendingAttachmentOrigin origin;
  bool saving = true;
  Object? error;
}

class ChatComposerWidgetState extends ConsumerState<ChatComposerWidget>
    with WidgetsBindingObserver {
  late final ConversationsNotifier _conversationsNotifier;
  final _savingImages = <String, ({Completer<void> token, Uint8List bytes})>{};
  final _textController = TextEditingController();
  final _inputTextFieldKey = GlobalKey();
  final _composerSurfaceKey = GlobalKey(debugLabel: 'chat composer surface');
  final _focusNode = FocusNode();
  final _composerFocusScopeNode = FocusScopeNode(debugLabel: 'chat composer');
  final _addButtonFocusNode = FocusNode(debugLabel: 'chat composer add');
  final _cameraOriginKey = GlobalKey(debugLabel: 'chat camera origin');
  final _cameraPreviewDestinationKey = GlobalKey(
    debugLabel: 'chat camera preview destination',
  );
  Uint8List? _cameraCapturePreview;

  /// A UI action can only prepare a draft. The user still reviews and sends it.
  void insertUiDraft(String text) {
    if (!mounted || widget.editingMessageId != null || text.trim().isEmpty)
      return;
    final current = _textController.text;
    final draft = current.isEmpty ? text : '$current\n$text';
    _textController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    _focusNode.requestFocus();
  }

  final List<Attachment> _pendingAttachments = [];
  List<String> _selectedSkillIds = const [];
  final Map<String, String> _skillNames = {};
  final Map<String, String> _selectedSkillContentSnapshots = {};
  List<String> _selectedToolNames = const [];
  bool _sendingSkillMessage = false;
  String? _mentionQuery;
  String _mentionCategory = 'all';
  bool _mentionPanelOpen = false;
  int? _mentionStartOffset;
  int? _mentionEndOffset;
  OverlayEntry? _mentionOverlayEntry;
  List<LocalSkillDescriptor> _mentionSkillCatalog = const [];
  bool _mentionCatalogLoaded = false;
  bool _mentionCatalogLoading = false;
  bool _mentionCatalogFailed = false;
  int _mentionCatalogRequestId = 0;
  int _mentionHighlightedIndex = 0;
  final ScrollController _mentionListScrollController = ScrollController();
  final List<_PendingAttachmentImport> _pendingAttachmentImports = [];
  final Map<String, Uint8List> _pendingImageBytes = {};
  late VoidCallback _openAddMenu;
  final _panelRoutes = <_ComposerPanelRoute>{};
  List<String>? _pendingModelOrder;
  Completer<void>? _fullscreenInvalidation;

  void _invalidateFullscreenEditor() {
    _fullscreenInvalidation?.complete();
    _fullscreenInvalidation = null;
  }

  void _dismissOwnedPanels() {
    // A temporary conversation can expire while a popup covers the chat.
    // Only remove routes owned by this composer, after the frame unlocks
    // navigation. Never pop an unrelated management route.
    final routes = _panelRoutes.toList();
    _panelRoutes.clear();
    if (routes.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final route in routes) {
        if (route.isActive) route.navigator?.removeRoute(route);
      }
    });
  }

  void _setSelectedSkillIds(List<String> ids) {
    if (!mounted) return;
    final selected = ids.toSet().toList();
    setState(() {
      _selectedSkillIds = selected;
      _selectedSkillContentSnapshots.removeWhere(
        (id, _) => !selected.contains(id),
      );
    });
  }

  void _setSelectedToolNames(List<String> names) {
    if (!mounted) return;
    setState(() => _selectedToolNames = names.toSet().toList());
  }

  void _finishMentionSelection() {
    final value = _textController.value;
    final start = _mentionStartOffset;
    final end = _mentionEndOffset;
    if (start != null && end != null && end <= value.text.length) {
      final text = value.text.replaceRange(start, end, '');
      _textController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: start),
      );
      _onTextChanged(text);
    }
    _mentionQuery = null;
    _mentionStartOffset = null;
    _mentionEndOffset = null;
  }

  void _syncMentionPanelFromController() {
    if (!mounted ||
        (_textController.value.composing.isValid &&
            !_textController.value.composing.isCollapsed)) {
      return;
    }
    final selection = _textController.selection;
    final caret = selection.isValid
        ? selection.extentOffset
        : _textController.text.length;
    final mention = composerMentionAt(
      _textController.text,
      caret.clamp(0, _textController.text.length),
    );
    if (mention == null) {
      if (_mentionPanelOpen &&
          (_mentionCategory == 'all' || _mentionStartOffset != null)) {
        _dismissReferenceChooser();
      } else if (!_mentionPanelOpen) {
        _mentionQuery = null;
        _mentionStartOffset = null;
        _mentionEndOffset = null;
      }
      return;
    }
    _mentionQuery = mention.query;
    if (_mentionPanelOpen &&
        _mentionCategory != 'all' &&
        _mentionStartOffset == null) {
      _mentionCategory = 'all';
    }
    _mentionStartOffset = mention.start;
    _mentionEndOffset = mention.end;
    if (_composerSurfaceKey.currentContext == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncMentionPanelFromController();
      });
      return;
    }
    if (_mentionPanelOpen) {
      _mentionHighlightedIndex = 0;
      _mentionOverlayEntry?.markNeedsBuild();
    } else {
      _showReferenceChooser('all', query: mention.query);
    }
  }

  int _pendingAttachmentDraftGeneration = 0;
  int _pendingAttachmentEditRequestId = 0;
  final Map<String, int> _pendingAttachmentEditRequests = {};
  String? _editSessionConversationId;

  @visibleForTesting
  Future<void> addPendingAttachmentForTesting(
    String fileName,
    Uint8List bytes, {
    bool scheduleDraftSave = true,
  }) => _addPendingAttachment(
    fileName,
    bytes,
    scheduleDraftSave: scheduleDraftSave,
  );

  @visibleForTesting
  Future<void> removePendingAttachmentForTesting(int index) =>
      _removePendingAttachment(index);

  @visibleForTesting
  List<Attachment> get pendingAttachmentsForTesting =>
      List.unmodifiable(_pendingAttachments);

  @visibleForTesting
  void setPreCompressFutureForTesting(String hash, Future<void> future) {
    _preCompressFutures[hash] = future;
  }

  @visibleForTesting
  Future<void> waitForPendingPreCompressionForTesting() async {
    await Future.wait(_preCompressFutures.values.toList());
  }

  @visibleForTesting
  Future<void> updatePendingAttachmentAfterEditForTesting(
    int index,
    Uint8List bytes,
  ) => _updatePendingAttachmentAfterEdit(index, bytes);

  @visibleForTesting
  void reorderPendingAttachmentsForTesting(int oldIndex, int newIndex) =>
      _onReorderPendingAttachment(oldIndex, newIndex);

  @visibleForTesting
  Future<void> addPendingAttachmentAfterPickerForTesting(
    String fileName,
    Future<Uint8List> selectedBytes,
  ) async {
    final origin = _capturePendingAttachmentOrigin();
    await _addPendingAttachment(fileName, await selectedBytes, origin: origin);
  }

  // ── Edit data-loss warning state ──
  /// Whether the warning pill is currently shown in the edit capsule's
  /// row. While visible it replaces the edit capsule.
  bool _editWarningVisible = false;

  final ScrollController _shortHeightScrollController = ScrollController();

  /// Whether the warning pill is in its fade-out phase: dismissed (auto-
  /// hide or close) but still in the tree until the fade completes, so the
  /// edit capsule fades back in only after the pill is gone.
  bool _editWarningFadingOut = false;
  bool _editWarningTimerPausedForScrollableText = false;

  /// Timer that auto-hides the warning pill after the fade-in and hold period.
  /// It pauses while constrained warning text needs vertical scrolling.
  Timer? _editWarningTimer;

  /// Timer that removes the pill from the tree once its fade-out finished.
  Timer? _editWarningFadeOutTimer;

  /// How long the pill's fade-in lasts on entry (clearly visible fade).
  static const Duration _editWarningFadeInDuration = Duration(
    milliseconds: 300,
  );

  /// How long the warning stays fully visible before auto-hiding when all
  /// warning text fits without scrolling. The countdown starts after fade-in.
  static const Duration _editWarningAutoHideDelay = Duration(seconds: 2);

  /// How long the pill's fade-out (and the capsule's fade-in) lasts.
  static const Duration _editWarningFadeOutDuration = Duration(
    milliseconds: 200,
  );

  /// How long after dismissal the pill stays in the tree before being
  /// removed: slightly longer than the fade-out, so the removal never
  /// preempts the fade animation (frame jank) and the pill→capsule swap
  /// stays strictly sequential.
  static final Duration _editWarningFadeOutRemovalDelay =
      _editWarningFadeOutDuration + const Duration(milliseconds: 50);

  /// 在途的图片后台预压缩任务（按附件 hash 追踪）。
  ///
  /// 移除/编辑清理磁盘缓存时必须先等对应的预压缩完成，否则会出现
  /// "清理先执行、压缩后写盘"的竞态——缓存文件被删除后又被重新
  /// 创建（对话已删除时还会留下永久孤儿目录）。
  final Map<String, Future<void>> _preCompressFutures = {};

  /// 编辑模式下被移除的原消息附件（缓存推迟到确定重发时清理）。
  ///
  /// 编辑期间用户可能取消编辑：此时移除原附件不能立即删缓存（取消
  /// 后原消息仍引用该附件）；只有点发送（确定重发）时才由
  /// _handleSubmitted 的编辑分支统一清理。编辑时**新加**的附件不在此
  /// 列——它们与普通发送一致，移除即清（见 _removePendingAttachment）。
  final List<Attachment> _removedEditAttachments = [];

  Timer? _draftTimer;

  /// Tracks the last draft text that was saved, so we can avoid redundant
  /// saves when the text hasn't actually changed.
  String _lastSavedDraft = '';

  /// Tracks the last saved attachment-draft signature (per-attachment
  /// id/hash/type), so attachment changes also trigger a draft save even
  /// when the text is unchanged.
  List<String> _lastSavedDraftAttSignature = const [];

  /// Tracks the previous send-button enabled state to avoid calling
  /// setState on every keystroke. Only triggers a rebuild when the
  /// send-button state actually transitions (empty ↔ non-empty).
  /// `null` means uninitialized (first call), which always triggers a rebuild.
  bool? _lastHadText;

  /// Whether the current platform is mobile (Android/iOS) where the soft
  /// keyboard should show a "newline" button. On desktop/web, the keyboard
  /// shows a "send" action and Enter is intercepted via [onKeyEvent].
  bool _isMobile(BuildContext context) {
    switch (Theme.of(context).platform) {
      case TargetPlatform.iOS:
      case TargetPlatform.android:
        return true;
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
      case TargetPlatform.fuchsia:
        return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _conversationsNotifier = ref.read(conversationsProvider.notifier);
    _focusNode.addListener(_onComposerFocusChanged);
    _composerFocusScopeNode.addListener(_onComposerFocusChanged);
    _textController.addListener(_syncMentionPanelFromController);
    if (widget.skillIds.isNotEmpty) {
      unawaited(_loadMentionSkillCatalog());
    }

    if (widget.editingMessageId != null) {
      _editSessionConversationId =
          widget.conversationId ??
          (widget.editingMessageAttachments?.isNotEmpty == true
              ? widget.editingMessageAttachments!.first.conversationId
              : null);
    }

    // Listen to app lifecycle events so drafts are saved even when the
    // app goes to background or is terminated unexpectedly.
    WidgetsBinding.instance.addObserver(this);

    // Restore draft text for the current conversation, if any
    if (widget.initialDraftText.isNotEmpty) {
      _textController.text = widget.initialDraftText;
      _lastSavedDraft = widget.initialDraftText;
    }
    _lastHadText = _textController.text.trim().isNotEmpty;

    // Restore the conversation's unsent attachment draft (if any).
    // Edit mode populates its own attachments below.
    if (widget.editingMessageId == null) {
      _restoreDraftAttachments(widget.initialDraftAttachments);
      _lastSavedDraftAttSignature = _draftAttSignature();
    }

    // If entering edit mode, pre-fill with the message text
    // and pre-populate pending attachments with the original attachments.
    if (widget.editingMessageId != null && widget.editingMessageText != null) {
      _selectedSkillIds = widget.editingReferencedSkillIds;
      _selectedToolNames = widget.editingReferencedToolNames;
      _skillNames.addAll(widget.editingReferencedSkillNames);
      _selectedSkillContentSnapshots.addAll(
        widget.editingManualSkillContentSnapshots,
      );
      _textController.text = widget.editingMessageText!;
      _lastSavedDraft = widget.editingMessageText!;
      _lastHadText = widget.editingMessageText!.trim().isNotEmpty;
      _loadEditingAttachments(widget.editingMessageAttachments);
      // Arm the data-loss warning: the pill replaces the edit capsule on
      // the first build. Safe during initState — no setState, no view
      // access (unlike the removed keyboard-based reveal). No-op unless
      // showEditWarningOnEntry is set.
      _armEditWarning();
    }

    _focusNode.onKeyEvent = (node, event) {
      if (_mentionPanelOpen && event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _dismissReferenceChooser();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _moveMentionHighlight(1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _moveMentionHighlight(-1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) {
          if (_mentionVisibleItemCount > 0) {
            _selectHighlightedMention();
            return KeyEventResult.handled;
          }
        }
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.backspace &&
          _textController.selection.isValid &&
          _textController.selection.isCollapsed &&
          _textController.selection.extentOffset == 0) {
        if (_selectedToolNames.isNotEmpty) {
          _setSelectedToolNames(
            _selectedToolNames.take(_selectedToolNames.length - 1).toList(),
          );
          return KeyEventResult.handled;
        }
        if (_selectedSkillIds.isNotEmpty) {
          _setSelectedSkillIds(
            _selectedSkillIds.take(_selectedSkillIds.length - 1).toList(),
          );
          return KeyEventResult.handled;
        }
      }
      // Only intercept Enter key for desktop platforms.
      // On mobile, soft keyboard events don't trigger
      // onKeyEvent, so TextInputAction.newline applies.
      if (!_isMobile(context) &&
          event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.enter) {
        final isShift = HardwareKeyboard.instance.isShiftPressed;
        if (isShift) {
          // Shift+Enter: let default behavior insert newline
          return KeyEventResult.ignored;
        } else {
          // Enter without Shift: send the message.
          // Guard against streaming — the send IconButton is hidden
          // during streaming, but the keyboard Enter path has no
          // such guard and could double-append user messages if the
          // user presses Enter rapidly in the brief window between
          // _onMessageSend's guard and isStreamingProvider == true.
          final streamingConvs = ref.read(streamingConversationsProvider);
          if (widget.conversationId == null ||
              !streamingConvs.contains(widget.conversationId)) {
            _handleSubmitted(_textController.text);
          }
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
  }

  void _onComposerFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(ChatComposerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId ||
        oldWidget.assistantId != widget.assistantId) {
      _selectedSkillIds = const [];
      _selectedToolNames = const [];
      _skillNames.clear();
      _selectedSkillContentSnapshots.clear();
      _dismissReferenceChooser();
    } else if (!listEquals(oldWidget.skillIds, widget.skillIds)) {
      _selectedSkillIds = _selectedSkillIds
          .where(widget.skillIds.contains)
          .toList();
      _selectedSkillContentSnapshots.removeWhere(
        (id, _) => !widget.skillIds.contains(id),
      );
      _mentionOverlayEntry?.markNeedsBuild();
    }
    if (oldWidget.conversationId != widget.conversationId ||
        oldWidget.editingMessageId != widget.editingMessageId) {
      _invalidateFullscreenEditor();
    }
    // A drag changes both the order and selected index. Keep the sorting
    // dialog alive for that exact update, but dismiss on external changes.
    final ownReorder =
        _pendingModelOrder != null &&
        listEquals(_pendingModelOrder, widget.modelIdentities);
    _pendingModelOrder = null;
    if (oldWidget.conversationId != widget.conversationId ||
        (!ownReorder &&
            _panelRoutes.isNotEmpty &&
            (oldWidget.selectedModelIndex != widget.selectedModelIndex ||
                !listEquals(
                  oldWidget.modelIdentities,
                  widget.modelIdentities,
                )))) {
      _dismissOwnedPanels();
    }

    // Detect edit mode change: if editingMessageId changed, update the
    // text field with the new message text and pre-populate attachments.
    // If edit was cancelled (editingMessageId became null), clear everything.
    if (oldWidget.editingMessageId != widget.editingMessageId) {
      _draftTimer?.cancel();
      if (widget.editingMessageId != null &&
          widget.editingMessageText != null) {
        // Entering edit mode (or switching to a different message)
        if (oldWidget.editingMessageId != null) {
          _discardPendingEditReplacements(
            oldWidget.editingMessageAttachments,
            conversationId: _editSessionConversationId,
          );
        }
        _editSessionConversationId =
            widget.conversationId ??
            (widget.editingMessageAttachments?.isNotEmpty == true
                ? widget.editingMessageAttachments!.first.conversationId
                : null);
        _selectedSkillIds = widget.editingReferencedSkillIds;
        _selectedToolNames = widget.editingReferencedToolNames;
        _skillNames
          ..clear()
          ..addAll(widget.editingReferencedSkillNames);
        _selectedSkillContentSnapshots
          ..clear()
          ..addAll(widget.editingManualSkillContentSnapshots);
        _textController.text = widget.editingMessageText!;
        _lastSavedDraft = widget.editingMessageText!;
        _lastHadText = widget.editingMessageText!.trim().isNotEmpty;
        // Auto-focus the text field so keyboard appears on mobile
        _focusNode.requestFocus();
        // Pre-populate pending attachments with the original message's
        // attachments, and load image bytes for preview.
        _loadEditingAttachments(widget.editingMessageAttachments);
        // Arm the data-loss warning: it is revealed immediately, replacing
        // the capsule until dismissed (auto-hide or close).
        _armEditWarning();
      } else if (widget.editingMessageId == null &&
          oldWidget.editingMessageId != null) {
        // Edit mode cancelled - clear everything, then restore the current
        // conversation's draft (text + attachments). Covers both plain
        // cancel and the "switched conversation while editing" case (the
        // page clears edit state asynchronously after the history load —
        // the switch branch skipped the restore, this branch does it).
        _draftTimer?.cancel();
        _textController.clear();
        _selectedSkillContentSnapshots.clear();
        _lastSavedDraft = '';
        _lastSavedDraftAttSignature = const [];
        _lastHadText = false;
        _discardPendingEditReplacements(
          oldWidget.editingMessageAttachments,
          conversationId: _editSessionConversationId,
        );
        _editSessionConversationId = null;
        _clearPendingAttachments();
        _disarmEditWarning();
        if (widget.initialDraftText.isNotEmpty) {
          _textController.text = widget.initialDraftText;
          _lastSavedDraft = widget.initialDraftText;
        }
        _lastHadText = _textController.text.trim().isNotEmpty;
        _restoreDraftAttachments(widget.initialDraftAttachments);
        _lastSavedDraftAttSignature = _draftAttSignature();
      }
      return;
    }

    // Re-entry on the SAME message (the edit button tapped again while it
    // is already being edited): the id didn't transition, so re-arm on the
    // page's explicit entry bump — re-shows the warning after a dismissal.
    // Also cancels an in-progress fade-out (re-tap during the fade
    // restarts the countdown instead of letting the pill vanish). When the
    // pill is already fully showing, keep it (avoid a hide/re-show blip);
    // the current auto-hide countdown continues.
    if (widget.editingMessageId != null &&
        widget.editWarningArmCount != oldWidget.editWarningArmCount) {
      if (!_editWarningVisible || _editWarningFadingOut) {
        _armEditWarning();
      }
      return;
    }

    // Detect conversation change: save draft for old conversation,
    // then restore draft for the new one
    if (oldWidget.conversationId != widget.conversationId) {
      // In edit mode the page clears the edit session asynchronously, so this
      // branch does not restore a draft (which normally advances the draft
      // generation). Still invalidate imports from the previous conversation
      // immediately, including if the user switches away and back before an
      // import finishes.
      if (oldWidget.editingMessageId != null) {
        _pendingAttachmentDraftGeneration++;
        _pendingAttachmentImports.clear();
        _savingImages.clear();
      }
      // The warning refers to the previous conversation's messages — a
      // stale pill would be misleading after switching conversations.
      _disarmEditWarning();
      // Cancel any pending debounced save to avoid it firing with a stale
      // text value for the wrong conversation after the switch.
      _draftTimer?.cancel();
      // 编辑中切换对话：不保存、不恢复草稿——页面清除编辑态是异步的
      // （历史加载完成后），此帧 editingMessageId 仍非空，保存会把
      // "正在编辑的消息内容"当成旧对话草稿写进去；恢复会把编辑文本
      // 冲掉。页面清除编辑态后由下面的取消分支统一恢复当前对话草稿。
      if (oldWidget.editingMessageId == null) {
        // 保存旧对话草稿（文字 + 附件快照）。必须在恢复新对话**之前**
        // 快照旧内容；且不能在 didUpdateWidget（构建阶段）同步修改
        // provider（Riverpod 调试断言），推迟到帧后执行。
        final oldConvId = oldWidget.conversationId;
        final oldTextSnapshot = _textController.text;
        final oldAttsSnapshot = _draftAttachmentSnapshot(oldWidget);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (oldConvId == null) return;
          try {
            ref
                .read(conversationsProvider.notifier)
                .saveDraft(
                  oldConvId,
                  oldTextSnapshot,
                  draftAttachments: oldAttsSnapshot,
                );
          } catch (e) {
            // 帧后组件可能已销毁：草稿保存 best-effort
            debugPrint(
              '[ChatComposer] failed to save old-conversation draft: $e',
            );
          }
        });

        // Restore draft for the new conversation
        if (widget.initialDraftText.isNotEmpty) {
          _textController.text = widget.initialDraftText;
          _lastSavedDraft = widget.initialDraftText;
          _lastHadText = widget.initialDraftText.trim().isNotEmpty;
        } else {
          _textController.clear();
          _lastSavedDraft = '';
          _lastHadText = false;
        }
        // 附件草稿同样按对话隔离：切走时已保存旧对话快照，切回时
        // 加载新对话的草稿附件（替换当前 pending）。
        _restoreDraftAttachments(widget.initialDraftAttachments);
        _lastSavedDraftAttSignature = _draftAttSignature();
      }
    }
  }

  /// Arms the edit data-loss warning for the current edit session: the
  /// warning pill replaces the edit capsule immediately on the next build
  /// (the fade-in is handled by the pill's own TweenAnimationBuilder) and
  /// auto-hides after the fade-in plus [_editWarningAutoHideDelay] when its
  /// text fits; the countdown pauses while constrained text needs scrolling.
  ///
  /// No-op unless the page says re-sending the edit can delete messages
  /// below ([ChatComposerWidget.showEditWarningOnEntry]) — but the pill
  /// state is reset in either case, so switching the edit target from a
  /// warned to an unwarned message hides the pill. Called during the build
  /// phase ([initState]/[didUpdateWidget]) only, so it mutates state
  /// directly — the build that follows renders the pill or the capsule.
  void _armEditWarning() {
    _editWarningTimer?.cancel();
    _editWarningFadeOutTimer?.cancel();
    _editWarningTimerPausedForScrollableText = false;
    _editWarningVisible = false;
    _editWarningFadingOut = false;
    if (!widget.showEditWarningOnEntry) return;
    _editWarningVisible = true;
    _editWarningTimer = Timer(
      _editWarningFadeInDuration + _editWarningAutoHideDelay,
      _dismissEditWarning,
    );
  }

  /// Keeps the decision-critical warning available while its text needs
  /// vertical scrolling. Once the warning fits again, restart its two-second
  /// hold period; the fade-in has already completed by then.
  void _updateEditWarningScrollableText(bool needsScrolling) {
    if (!_editWarningVisible || _editWarningFadingOut) return;
    if (needsScrolling) {
      if (!_editWarningTimerPausedForScrollableText) {
        _editWarningTimer?.cancel();
        _editWarningTimer = null;
        _editWarningTimerPausedForScrollableText = true;
      }
    } else if (_editWarningTimerPausedForScrollableText) {
      _editWarningTimerPausedForScrollableText = false;
      _editWarningTimer = Timer(_editWarningAutoHideDelay, _dismissEditWarning);
    }
  }

  /// Dismisses the warning pill (close button or auto-hide). Dismissing
  /// also disarms: the warning is shown at most once per edit entry
  /// (re-armed only by a new entry bump).
  ///
  /// The pill fades out over [_editWarningFadeOutDuration] before being
  /// removed from the tree (after [_editWarningFadeOutRemovalDelay]), so
  /// the edit capsule only fades back in once the fade-out finished
  /// (sequential, not a cross-fade).
  void _dismissEditWarning() {
    _editWarningTimer?.cancel();
    _editWarningTimerPausedForScrollableText = false;
    if (!mounted || !_editWarningVisible || _editWarningFadingOut) return;
    setState(() => _editWarningFadingOut = true);
    _editWarningFadeOutTimer = Timer(_editWarningFadeOutRemovalDelay, () {
      if (!mounted) return;
      setState(() {
        _editWarningVisible = false;
        _editWarningFadingOut = false;
      });
    });
  }

  /// Disarms the warning without a rebuild (called during the build phase
  /// from [didUpdateWidget] when edit mode ends or the conversation
  /// changes; the build that follows renders the capsule again).
  void _disarmEditWarning() {
    _editWarningTimerPausedForScrollableText = false;
    _editWarningTimer?.cancel();
    _editWarningFadeOutTimer?.cancel();
    _editWarningVisible = false;
    _editWarningFadingOut = false;
  }

  @override
  void dispose() {
    _invalidateFullscreenEditor();
    _dismissOwnedPanels();
    _dismissReferenceChooser();
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    _pendingAttachmentImports.clear();
    _editWarningTimer?.cancel();
    _editWarningFadeOutTimer?.cancel();
    _shortHeightScrollController.dispose();
    if (widget.editingMessageId != null) {
      _discardPendingEditReplacements(
        widget.editingMessageAttachments,
        conversationId: _editSessionConversationId,
      );
    }
    // Defer the provider mutation until teardown has finished; Riverpod rejects
    // synchronous state updates while Flutter is deactivating this subtree.
    try {
      _saveDraftAfterDispose(widget);
    } catch (e) {
      // Non-critical: draft is best-effort during disposal.
      // Log unexpected errors so they are visible during development
      // without crashing the app.
      debugPrint('[ChatComposer] failed to save draft on dispose: $e');
    }
    _focusNode.onKeyEvent = null;
    _focusNode.removeListener(_onComposerFocusChanged);
    _composerFocusScopeNode.removeListener(_onComposerFocusChanged);
    _textController.removeListener(_syncMentionPanelFromController);
    _textController.dispose();
    _focusNode.dispose();
    _composerFocusScopeNode.dispose();
    _addButtonFocusNode.dispose();
    _mentionListScrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Save draft immediately when the app goes to background, is hidden,
    // or is about to be terminated. This ensures unsent text is preserved
    // even if dispose() never runs (e.g. app was killed by OS).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _draftTimer?.cancel();
      _saveDraftImmediately(widget);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Chat retains its navigator across tabs. Settings can replace a model
    // or its merged parameters while a dialog still holds the previous ones.
    if (widget.availableModels.isNotEmpty) {
      ref.listen(providerEntriesProvider, (_, next) => _dismissOwnedPanels());
    }
    ref.listen(attachmentRelinkProvider, (_, event) {
      if (event == null ||
          event.conversationId != widget.conversationId ||
          widget.editingMessageId != event.messageId)
        return;
      final index = _pendingAttachments.indexWhere(
        (a) =>
            a.id == event.before.id &&
            a.storagePath == event.before.storagePath &&
            a.hash == event.before.hash,
      );
      if (index < 0) return;
      _savingImages.remove(event.before.id);
      _pendingAttachmentEditRequests.remove(event.before.id);
      final replacement = event.after;
      if (replacement == null) {
        setState(() {
          _pendingAttachments.removeAt(index);
          _pendingImageBytes.remove(event.before.id);
        });
        return;
      }
      final updated = Attachment.fromMap(
        replacement.toMap(includeBase64Data: true),
      );
      if (updated.missingOriginal) {
        updated.base64Data ??= _pendingAttachments[index].base64Data;
      }
      setState(() {
        _pendingAttachments[index] = updated;
        if (!updated.missingOriginal) _pendingImageBytes.remove(updated.id);
      });
      if (!updated.missingOriginal) {
        unawaited(_restoreDraftAttachmentPayload(updated));
      }
    });
    final streamingConvs = ref.watch(streamingConversationsProvider);
    final isStreaming =
        widget.conversationId != null &&
        streamingConvs.contains(widget.conversationId);
    final hasText = _textController.text.trim().isNotEmpty;
    final hasAttachments = _pendingAttachments.isNotEmpty;
    final composerDescendantHasFocus =
        _composerFocusScopeNode.hasFocus &&
        !_composerFocusScopeNode.hasPrimaryFocus;
    final expanded =
        composerDescendantHasFocus ||
        hasText ||
        hasAttachments ||
        _pendingAttachmentImports.isNotEmpty ||
        _cameraCapturePreview != null ||
        _selectedSkillIds.isNotEmpty ||
        _selectedToolNames.isNotEmpty ||
        widget.editingMessageId != null;
    final cs = Theme.of(context).colorScheme;

    final composer = LayoutBuilder(
      builder: (context, constraints) {
        final shortHeightViewport =
            constraints.hasBoundedHeight && constraints.maxHeight < 700;
        final pinEditWarning =
            shortHeightViewport &&
            widget.editingMessageId != null &&
            _editWarningVisible;
        final warningTextMaxHeight = pinEditWarning
            ? (constraints.maxHeight - 96).clamp(20.0, double.infinity)
            : null;
        if (!pinEditWarning && _editWarningTimerPausedForScrollableText) {
          _updateEditWarningScrollableText(false);
        }
        // The add menu uses the same current model and tool state as the
        // expanded toolbar, even when its compact plus button is visible.
        final chipsSettingsRow = _buildChipsSettingsRow(
          cs: cs,
          isStreaming: isStreaming,
          hasText: hasText,
          hasAttachments: hasAttachments,
        );
        final composerContent = AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Pending attachments row (reorderable) ──
              if (hasAttachments ||
                  _pendingAttachmentImports.isNotEmpty ||
                  _cameraCapturePreview != null)
                _buildPendingAttachmentsRow(),

              // Keep the safety note separate from the edit controls so the
              // user can read it and still cancel editing from this row.
              if (widget.editingMessageId != null &&
                  _editWarningVisible &&
                  !pinEditWarning)
                _buildEditWarningPill(cs: cs, fadingOut: _editWarningFadingOut),
              if (widget.editingMessageId != null)
                _buildEditModeCapsule(cs: cs),
              if (_selectedSkillIds.isNotEmpty || _selectedToolNames.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final id in _selectedSkillIds)
                        _messageReferenceChip(
                          id: id,
                          label: _skillNames[id] ?? id,
                          skill: true,
                        ),
                      for (final name in _selectedToolNames)
                        _messageReferenceChip(
                          id: name,
                          label: name,
                          skill: false,
                        ),
                    ],
                  ),
                ),
              // ── Input row ──
              _buildInputRow(
                cs: cs,
                compact: !expanded,
                isStreaming: isStreaming,
              ),
              if (expanded) chipsSettingsRow,
            ],
          ),
        );

        final composerContentViewport = shortHeightViewport
            ? SingleChildScrollView(
                controller: _shortHeightScrollController,
                child: composerContent,
              )
            : composerContent;

        return SizedBox(
          width: constraints.hasBoundedWidth ? constraints.maxWidth : null,
          child: Material(
            type: MaterialType.transparency,
            // The whole composer is part of the composer's tap region group
            // ([chatComposerTapRegionGroupId], shared with the message list): with
            // the app-wide tap-outside blur, tapping the composer's OWN controls
            // (attach / model chip / send / edit capsule) must not unfocus the
            // input — the keyboard stays up while the user adjusts the composer,
            // exactly like it stays up while reading/scrolls the list.
            child: FocusScope(
              node: _composerFocusScopeNode,
              child: Focus(
                skipTraversal: true,
                child: TextFieldTapRegion(
                  groupId: chatComposerTapRegionGroupId,
                  child: KeyedSubtree(
                    key: _cameraOriginKey,
                    child: KeyedSubtree(
                      key: const ValueKey('chat-composer-surface'),
                      child: Container(
                        key: _composerSurfaceKey,
                        margin: EdgeInsets.fromLTRB(
                          constraints.maxWidth < 360 ? 8 : 12,
                          expanded ? (shortHeightViewport ? 4 : 6) : 2,
                          constraints.maxWidth < 360 ? 8 : 12,
                          8,
                        ),
                        padding: expanded
                            ? EdgeInsets.all(shortHeightViewport ? 4 : 6)
                            : const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                        decoration: BoxDecoration(
                          color: cs.brightness == Brightness.light
                              ? cs.surfaceContainerLowest
                              : cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: .36),
                            width: .5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: cs.shadow.withValues(alpha: .09),
                              blurRadius: 12,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: pinEditWarning
                            ? Column(
                                mainAxisSize: MainAxisSize.max,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Keep the decision-critical text in the visible area
                                  // while keyboard focus scrolls the editable controls.
                                  _buildEditWarningPill(
                                    cs: cs,
                                    fadingOut: _editWarningFadingOut,
                                    maxTextHeight: warningTextMaxHeight,
                                  ),
                                  Expanded(child: composerContentViewport),
                                ],
                              )
                            : composerContentViewport,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    // An async import can add a row while a floating panel is open.
    // Its overlay does not receive a new viewport constraint in that case.
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        final entry = _mentionOverlayEntry;
        if (entry != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && identical(entry, _mentionOverlayEntry)) {
              entry.markNeedsBuild();
            }
          });
        }
        if (_panelRoutes.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            for (final route in _panelRoutes) {
              route.remeasure?.call();
            }
          });
        }
        return false;
      },
      child: SizeChangedLayoutNotifier(child: composer),
    );
  }

  Widget _messageReferenceChip({
    required String id,
    required String label,
    required bool skill,
  }) {
    final cs = Theme.of(context).colorScheme;
    final color = skill ? cs.primary : const Color(0xFF16A893);
    return InputChip(
      key: ValueKey('${skill ? 'skill' : 'tool'}-reference-$id'),
      avatar: Icon(
        skill ? Icons.auto_awesome : Icons.build_outlined,
        size: 16,
        color: color,
      ),
      label: Text(label),
      labelStyle: TextStyle(color: color),
      backgroundColor: color.withValues(alpha: .12),
      side: BorderSide.none,
      deleteIcon: const Icon(Icons.close, size: 16),
      onDeleted: () {
        if (skill) {
          _setSelectedSkillIds(
            _selectedSkillIds.where((value) => value != id).toList(),
          );
        } else {
          _setSelectedToolNames(
            _selectedToolNames.where((value) => value != id).toList(),
          );
        }
      },
    );
  }
}

/// A small chip button for the settings row above the composer input.
typedef _SettingsChip = SettingsChip;
