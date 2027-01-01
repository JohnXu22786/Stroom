import 'dart:async';
import 'dart:convert';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/foundation.dart'
    show kIsWeb, listEquals, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:stroom/pages/home_navigation_modal_scope.dart';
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
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/widgets/chat_attachment_panel.dart';
import 'package:stroom/widgets/drag_sort_area.dart' show kDragSortDelay;
import 'package:stroom/widgets/image_preview_dialog.dart';
import 'package:stroom/utils/chat_thumbnail_loader.dart';
import 'package:stroom/utils/format_file_size.dart';
import 'package:stroom/widgets/pending_video_thumbnail.dart';
import 'package:stroom/widgets/inline_camera_capture.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/services/chat_protocol.dart';
import 'package:stroom/services/skill_tool_service.dart';
import 'package:stroom/services/chat_adapter.dart' show AvailableModel;
import 'package:stroom/utils/provider_model_identity.dart';
import 'package:stroom/widgets/island_feedback.dart';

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
  if (caret <= 0 || caret > text.length) return null;
  final at = text.lastIndexOf('@', caret - 1);
  if (at < 0) return null;
  // Chinese and other non-ASCII text may directly precede a mention. Keep
  // email addresses and identifier-like embedded @ signs literal.
  if (at > 0 && RegExp(r'[A-Za-z0-9_.+-]').hasMatch(text[at - 1])) {
    return null;
  }
  final query = text.substring(at + 1, caret);
  if (!RegExp(r'^[\p{L}\p{N}_.-]*$', unicode: true).hasMatch(query)) {
    return null;
  }
  return (query: query, start: at, end: caret);
}

typedef _ComposerInlineReference = ({
  String id,
  String name,
  bool skill,
  String motionKey,
  bool animateIn,
  int start,
  int end,
});

class _InlineTokenExit {
  const _InlineTokenExit({
    required this.motionKey,
    required this.entry,
    required this.controller,
  });

  final String motionKey;
  final OverlayEntry entry;
  final AnimationController controller;
}

class _InlineTrailingTextShift {
  const _InlineTrailingTextShift({
    required this.start,
    required this.end,
    required this.text,
    required this.fragments,
    required this.entry,
    required this.controller,
  });

  final int start;
  final int end;
  final String text;
  final List<_InlineTrailingTextFragment> fragments;
  final OverlayEntry entry;
  final AnimationController controller;
}

class _InlineTrailingTextFragment {
  const _InlineTrailingTextFragment({
    required this.text,
    required this.from,
    required this.to,
    required this.crossesLines,
  });

  final String text;
  final Offset from;
  final Offset to;
  final bool crossesLines;
}

typedef _InlineEditorSnapshot = ({
  String text,
  TextSelection selection,
  List<_ComposerInlineReference> references,
  List<String> skillIds,
  List<String> toolNames,
  Map<String, String> skillNames,
  Map<String, String> skillSnapshots,
});

class _InlineMentionController extends TextEditingController {
  _InlineMentionController(this.references, this.hiddenTextRange);

  final List<_ComposerInlineReference> Function() references;
  final (int, int)? Function() hiddenTextRange;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    const objectReplacement = '\uFFFC';
    final value = text;
    final refs = references()
        .where(
          (ref) =>
              ref.start >= 0 &&
              ref.end == ref.start + 1 &&
              ref.end <= value.length &&
              value.substring(ref.start, ref.end) == objectReplacement,
        )
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final hiddenRange = hiddenTextRange();
    if (refs.isEmpty && hiddenRange == null) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final spans = <InlineSpan>[];
    void addText(int start, int end) {
      if (end <= start) return;
      final hiddenStart =
          hiddenRange == null ? end : hiddenRange.$1.clamp(start, end);
      final hiddenEnd =
          hiddenRange == null ? end : hiddenRange.$2.clamp(start, end);
      if (start < hiddenStart) {
        spans.add(TextSpan(text: value.substring(start, hiddenStart)));
      }
      if (hiddenEnd > hiddenStart) {
        spans.add(
          TextSpan(
            text: value.substring(hiddenStart, hiddenEnd),
            style: const TextStyle(color: Colors.transparent),
          ),
        );
      }
      if (hiddenEnd < end) {
        spans.add(TextSpan(text: value.substring(hiddenEnd, end)));
      }
    }

    var cursor = 0;
    for (final ref in refs) {
      if (ref.start < cursor) continue;
      if (ref.start > cursor) addText(cursor, ref.start);
      final color = ref.skill
          ? Theme.of(context).colorScheme.primary
          : const Color(0xFF16A893);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: TweenAnimationBuilder<double>(
            key: ValueKey('inline-reference-motion-${ref.motionKey}'),
            tween: Tween<double>(begin: ref.animateIn ? 0 : 1, end: 1),
            duration: !ref.animateIn || MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    ref.skill ? Icons.auto_awesome : Icons.build_outlined,
                    size: 14,
                    color: color,
                  ),
                  const SizedBox(width: 3),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      ref.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            builder: (context, value, child) => ClipRect(
              child: Align(
                key: ValueKey('inline-reference-motion-${ref.motionKey}'),
                alignment: Alignment.centerLeft,
                widthFactor: value,
                child: Opacity(opacity: value, child: child),
              ),
            ),
          ),
        ),
      );
      cursor = ref.end;
    }
    if (cursor < value.length) addText(cursor, value.length);
    return TextSpan(style: style, children: spans);
  }
}

class ChatComposerWidget extends ConsumerStatefulWidget {
  final void Function(String text, List<Attachment> attachments) onSend;
  final Future<bool> Function(
    String text,
    List<Attachment> attachments,
    List<String> skillIds,
  )? onSendWithSkillIds;
  final Future<bool> Function(
    String text,
    List<Attachment> attachments,
    List<String> skillIds,
    List<String> toolNames,
    List<InlineMessageReference> inlineReferences,
  )? onSendWithReferences;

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
  final VoidCallback? onAccountOverrideTap;
  final String? accountOverrideName;
  final ValueChanged<int> onModelSelected;
  final ValueChanged<String>? onModelIdentitySelected;
  final String? conversationId;
  final String? assistantId;
  final List<String> skillIds;
  final List<LocalSkill> assistantSkills;
  final String initialDraftText;
  @visibleForTesting
  final Future<XFile?> Function()? testCameraPicker;
  final InlineCameraSessionFactory? testCameraSessions;

  /// 该对话未发送的附件草稿（按对话隔离，与 [initialDraftText] 一起
  /// 恢复）。图片附件带预压缩 base64（发送零等待），文件附件只带
  /// 引用（恢复时重新读取编码）。
  final List<Attachment> initialDraftAttachments;
  final List<InlineMessageReference> initialDraftInlineReferences;
  final ValueChanged<List<String>>? onModelsReordered;
  final ValueChanged<List<String>>? onModelIdentitiesReordered;
  final List<ReasoningParam> reasoningParams;
  final List<CustomParam> customParams;
  final Map<String, String>? resolvedCustomSelections;
  final void Function(String, Map<String, dynamic>)? onParameterEdit;

  // ── Edit mode support ──
  /// When non-null, the composer enters edit mode for the given message.
  final String? editingMessageId;

  /// The text to pre-fill when entering edit mode.
  final String? editingMessageText;

  /// The original attachments of the message being edited, pre-populated
  /// in the pending area so the user can see, add, or remove them.
  final List<Attachment>? editingMessageAttachments;
  final List<String> editingReferencedSkillIds;
  final List<InlineMessageReference> editingInlineReferences;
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
  )? onEditSend;
  final void Function(
    String messageId,
    String text,
    List<Attachment> attachments,
    List<String> skillIds,
    Map<String, String> skillNames,
    List<String> toolNames,
    Map<String, String> skillContentSnapshots,
    List<InlineMessageReference> inlineReferences,
  )? onEditSendWithReferences;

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
    this.onAccountOverrideTap,
    this.accountOverrideName,
    required this.onModelSelected,
    this.onModelIdentitySelected,
    this.conversationId,
    this.assistantId,
    this.skillIds = const [],
    this.assistantSkills = const [],
    this.initialDraftText = '',
    this.testCameraPicker,
    this.testCameraSessions,
    this.initialDraftAttachments = const [],
    this.initialDraftInlineReferences = const [],
    this.onModelsReordered,
    this.onModelIdentitiesReordered,
    this.reasoningParams = const [],
    this.customParams = const [],
    this.resolvedCustomSelections,
    this.onParameterEdit,
    this.editingMessageId,
    this.editingMessageText,
    this.editingMessageAttachments,
    this.editingReferencedSkillIds = const [],
    this.editingInlineReferences = const [],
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
    this.previewBytes,
    this.previewMotionKey,
  });

  final String id;
  final String fileName;
  final Uint8List bytes;
  final _PendingAttachmentOrigin origin;
  final Uint8List? previewBytes;
  final String? previewMotionKey;
  bool saving = true;
  Object? error;
}

class _CameraPreviewHandoff {
  const _CameraPreviewHandoff({
    required this.motionKey,
    required this.finalHash,
    required this.previewBytes,
  });

  final String motionKey;
  final String finalHash;
  final Uint8List? previewBytes;
}

class ChatComposerWidgetState extends ConsumerState<ChatComposerWidget>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final ConversationsNotifier _conversationsNotifier;
  final _savingImages = <String, ({Completer<void> token, Uint8List bytes})>{};
  late final _InlineMentionController _textController =
      _InlineMentionController(
    () => _inlineReferences,
    () => _inlineTrailingTextShift == null
        ? null
        : (_inlineTrailingTextShift!.start, _inlineTrailingTextShift!.end),
  );
  final List<_InlineEditorSnapshot> _undoStack = [];
  final List<_InlineEditorSnapshot> _redoStack = [];
  TextSelection _previousInlineSelection = const TextSelection.collapsed(
    offset: 0,
  );
  bool _restoringEditorSnapshot = false;
  final _inputTextFieldKey = GlobalKey();
  final _composerSurfaceKey = GlobalKey(debugLabel: 'chat composer surface');
  final _focusNode = FocusNode();
  final _composerFocusScopeNode = FocusScopeNode(debugLabel: 'chat composer');
  final _addButtonFocusNode = FocusNode(debugLabel: 'chat composer add');
  final _cameraOriginKey = GlobalKey(debugLabel: 'chat camera origin');
  final _cameraPreviewDestinationKey = GlobalKey(
    debugLabel: 'chat camera preview destination',
  );
  bool _cameraCaptureActive = false;
  Uint8List? _cameraCapturePreview;
  bool _cameraCapturePreviewSaving = false;
  String? _cameraCapturePreviewMotionKey;
  final Map<String, _CameraPreviewHandoff> _cameraPreviewAttachmentKeys = {};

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
  final List<_ComposerInlineReference> _inlineReferences = [];
  final List<_InlineTokenExit> _inlineTokenExits = [];
  _InlineTrailingTextShift? _inlineTrailingTextShift;
  String _previousInlineText = '';
  List<String> _selectedSkillIds = const [];
  final Map<String, String> _skillNames = {};
  final Map<String, String> _selectedSkillContentSnapshots = {};
  List<String> _selectedToolNames = const [];
  bool _sendingSkillMessage = false;
  String? _mentionQuery;
  String _mentionCategory = 'all';
  bool _mentionPanelOpen = false;
  List<_ReferenceItem>? _mentionExitingItems;
  int? _mentionStartOffset;
  int? _mentionEndOffset;
  OverlayEntry? _mentionOverlayEntry;
  HomeNavigationModalController? _referenceNavigationController;
  late final AnimationController _mentionTransitionController;
  bool _mentionOverlayClosing = false;
  bool _mentionExitingLoading = false;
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
    _clearInlineTokenExits();
    _clearInlineTrailingTextShift();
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

  static const String _inlineMentionObject = '\uFFFC';

  String get _serializedEditorText {
    final current = _textController.text;
    final references = _inlineReferences.toList()
      ..sort((a, b) => b.start.compareTo(a.start));
    var result = current;
    for (final reference in references) {
      if (reference.start >= 0 &&
          reference.end <= result.length &&
          result.substring(reference.start, reference.end) ==
              _inlineMentionObject) {
        result = result.replaceRange(
          reference.start,
          reference.end,
          '@${reference.name}',
        );
      }
    }
    return result;
  }

  String _serializeEditorRange(int start, int end) {
    final refs = _inlineReferences.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final text = _textController.text;
    final output = StringBuffer();
    var cursor = start;
    for (final ref in refs) {
      if (ref.end <= start || ref.end <= cursor || ref.start >= end) continue;
      final beforeEnd = ref.start.clamp(cursor, end).toInt();
      if (beforeEnd > cursor) output.write(text.substring(cursor, beforeEnd));
      output.write('@${ref.name}');
      cursor = ref.end.clamp(start, end).toInt();
    }
    if (cursor < end) output.write(text.substring(cursor, end));
    return output.toString();
  }

  int _serializedEditorOffset(int editorOffset) {
    final safeOffset =
        editorOffset.clamp(0, _textController.text.length).toInt();
    return _serializeEditorRange(0, safeOffset).length;
  }

  TextSelection _serializedEditorSelection(TextSelection selection) {
    if (!selection.isValid) {
      return TextSelection.collapsed(offset: _serializedEditorText.length);
    }
    return TextSelection(
      baseOffset: _serializedEditorOffset(selection.baseOffset),
      extentOffset: _serializedEditorOffset(selection.extentOffset),
      affinity: selection.affinity,
      isDirectional: selection.isDirectional,
    );
  }

  TextSelection _editorSelectionFromSerialized(
    TextSelection selection,
    String text,
    List<InlineMessageReference> references,
  ) {
    if (!selection.isValid) {
      return TextSelection.collapsed(offset: _textController.text.length);
    }

    int mapOffset(int offset) {
      final safeOffset = offset.clamp(0, text.length).toInt();
      var removedLength = 0;
      for (final reference in references) {
        if (reference.start < 0 ||
            reference.end > text.length ||
            reference.end <= reference.start ||
            text.substring(reference.start, reference.end) !=
                reference.displayText) {
          continue;
        }
        if (safeOffset <= reference.start) break;
        final internalStart = reference.start - removedLength;
        if (safeOffset < reference.end) {
          final beforeDistance = safeOffset - reference.start;
          final afterDistance = reference.end - safeOffset;
          return internalStart + (beforeDistance < afterDistance ? 0 : 1);
        }
        removedLength += reference.end - reference.start - 1;
      }
      return safeOffset - removedLength;
    }

    return TextSelection(
      baseOffset: mapOffset(selection.baseOffset),
      extentOffset: mapOffset(selection.extentOffset),
      affinity: selection.affinity,
      isDirectional: selection.isDirectional,
    );
  }

  void _cutInlineSelection() {
    final selection = _textController.selection;
    if (!selection.isValid || selection.isCollapsed) return;
    final overlapping = _inlineReferences
        .where(
          (reference) =>
              selection.start < reference.end &&
              selection.end > reference.start,
        )
        .toList();
    if (overlapping.isEmpty) return;
    for (final reference in overlapping) {
      _animateInlineTokenExit(reference);
    }
    unawaited(
      Clipboard.setData(
        ClipboardData(
          text: _serializeEditorRange(selection.start, selection.end),
        ),
      ),
    );
    var start = selection.start;
    var end = selection.end;
    for (final reference in overlapping) {
      start = start < reference.start ? start : reference.start;
      end = end > reference.end ? end : reference.end;
    }
    _textController.value = TextEditingValue(
      text: _textController.text.replaceRange(start, end, ''),
      selection: TextSelection.collapsed(offset: start),
    );
    for (final reference in overlapping) {
      if (_inlineReferences.any((candidate) => candidate.id == reference.id))
        continue;
      if (reference.skill) {
        _setSelectedSkillIds(
          _selectedSkillIds.where((id) => id != reference.id).toList(),
        );
        _selectedSkillContentSnapshots.remove(reference.id);
      } else {
        _setSelectedToolNames(
          _selectedToolNames.where((name) => name != reference.id).toList(),
        );
      }
    }
    _onTextChanged(_textController.text);
  }

  void _replaceReferencesWithPlainText(
    List<_ComposerInlineReference> references,
  ) {
    if (references.isEmpty) return;
    var text = _textController.text;
    final oldSelection = _textController.selection;
    final ascending = references.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    int mapOffset(int offset) {
      var shift = 0;
      for (final reference in ascending) {
        final replacementLength = '@${reference.name}'.length;
        if (offset <= reference.start) return offset + shift;
        if (offset < reference.end) {
          return reference.start + shift + replacementLength;
        }
        shift += replacementLength - (reference.end - reference.start);
      }
      return offset + shift;
    }

    final selection = oldSelection.isValid
        ? TextSelection(
            baseOffset: mapOffset(oldSelection.baseOffset),
            extentOffset: mapOffset(oldSelection.extentOffset),
            affinity: oldSelection.affinity,
            isDirectional: oldSelection.isDirectional,
          )
        : TextSelection.collapsed(offset: text.length);
    final sorted = references.toList()
      ..sort((a, b) => b.start.compareTo(a.start));
    for (final reference in sorted) {
      if (reference.start >= 0 &&
          reference.end <= text.length &&
          text.substring(reference.start, reference.end) ==
              _inlineMentionObject) {
        text = text.replaceRange(
          reference.start,
          reference.end,
          '@${reference.name}',
        );
      }
    }
    final removedIds = references.map((reference) => reference.id).toSet();
    _inlineReferences.removeWhere(
      (reference) => removedIds.contains(reference.id),
    );
    final wasRestoringEditorSnapshot = _restoringEditorSnapshot;
    _restoringEditorSnapshot = true;
    try {
      _textController.value = TextEditingValue(
        text: text,
        selection: selection,
      );
    } finally {
      _restoringEditorSnapshot = wasRestoringEditorSnapshot;
    }
    _previousInlineText = text;
    _previousInlineSelection = _textController.selection;
    _scheduleDraftSave();
  }

  Widget _buildInlineMentionContextMenu(
    BuildContext context,
    EditableTextState editableTextState,
  ) {
    final selection = _textController.selection;
    final intersectsReference = selection.isValid &&
        !selection.isCollapsed &&
        _inlineReferences.any(
          (reference) =>
              selection.start < reference.end &&
              selection.end > reference.start,
        );
    final items = editableTextState.contextMenuButtonItems.map((item) {
      if (!intersectsReference ||
          (item.type != ContextMenuButtonType.copy &&
              item.type != ContextMenuButtonType.cut)) {
        return item;
      }
      return ContextMenuButtonItem(
        type: item.type,
        onPressed: () {
          unawaited(
            Clipboard.setData(
              ClipboardData(
                text: _serializeEditorRange(selection.start, selection.end),
              ),
            ),
          );
          if (item.type == ContextMenuButtonType.cut) {
            _cutInlineSelection();
          }
          editableTextState.hideToolbar();
        },
      );
    }).toList();
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: editableTextState.contextMenuAnchors,
      buttonItems: items,
    );
  }

  void _restoreInlineReferenceState(
    List<InlineMessageReference> references, {
    bool notifyController = true,
    bool mergeSelections = false,
  }) {
    var restoredText = _textController.text;
    final converted = <_ComposerInlineReference>[];
    var delta = 0;
    final orderedReferences = references.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final replacements = <InlineMessageReference>[];
    for (final reference in orderedReferences) {
      final start = reference.start;
      final end = reference.end;
      if (start < 0 || end > _textController.text.length || end <= start)
        continue;
      final token = _textController.text.substring(start, end);
      final legacyToken =
          reference.skill ? '✧ ${reference.name}' : '⚒ ${reference.name}';
      if (token != reference.displayText && token != legacyToken) continue;
      final internalStart = start - delta;
      converted.add((
        id: reference.id,
        name: reference.name,
        skill: reference.skill,
        motionKey: UniqueKey().toString(),
        animateIn: false,
        start: internalStart,
        end: internalStart + 1,
      ));
      replacements.add(reference);
      delta += end - start - 1;
    }
    for (final reference in replacements.reversed) {
      restoredText = restoredText.replaceRange(
        reference.start,
        reference.end,
        _inlineMentionObject,
      );
    }
    _inlineReferences
      ..clear()
      ..addAll(converted);
    if (restoredText != _textController.text) {
      _previousInlineText = restoredText;
      _textController.value = TextEditingValue(
        text: restoredText,
        selection: TextSelection.collapsed(offset: restoredText.length),
      );
    }
    _selectedSkillIds = {
      if (mergeSelections) ..._selectedSkillIds,
      ..._inlineReferences
          .where((reference) => reference.skill)
          .map((reference) => reference.id),
    }.toList();
    _selectedToolNames = {
      if (mergeSelections) ..._selectedToolNames,
      ..._inlineReferences
          .where((reference) => !reference.skill)
          .map((reference) => reference.id),
    }.toList();
    for (final reference in _inlineReferences.where(
      (reference) => reference.skill,
    )) {
      _skillNames[reference.id] = reference.name;
    }
    _previousInlineText = _textController.text;
    _previousInlineSelection = _textController.selection;
    if (notifyController) _textController.value = _textController.value;
  }

  void _restoreEditorTextWithReferences(
    String text,
    List<InlineMessageReference> references,
  ) {
    final wasRestoringEditorSnapshot = _restoringEditorSnapshot;
    _restoringEditorSnapshot = true;
    try {
      _textController.text = text;
      _restoreInlineReferenceState(references);
    } finally {
      _restoringEditorSnapshot = wasRestoringEditorSnapshot;
    }
  }

  _InlineEditorSnapshot _captureInlineEditorSnapshot() => (
        text: _textController.text,
        selection: _textController.selection,
        references: List.of(_inlineReferences),
        skillIds: List.of(_selectedSkillIds),
        toolNames: List.of(_selectedToolNames),
        skillNames: Map.of(_skillNames),
        skillSnapshots: Map.of(_selectedSkillContentSnapshots),
      );

  void _restoreInlineEditorSnapshot(
    _InlineEditorSnapshot snapshot, {
    bool preserveReferenceExit = false,
  }) {
    if (!preserveReferenceExit) {
      _clearInlineTokenExits();
      _clearInlineTrailingTextShift();
    }
    _restoringEditorSnapshot = true;
    _inlineReferences
      ..clear()
      ..addAll(snapshot.references);
    _selectedSkillIds = List.of(snapshot.skillIds);
    _selectedToolNames = List.of(snapshot.toolNames);
    _skillNames
      ..clear()
      ..addAll(snapshot.skillNames);
    _selectedSkillContentSnapshots
      ..clear()
      ..addAll(snapshot.skillSnapshots);
    _previousInlineText = snapshot.text;
    _previousInlineSelection = snapshot.selection;
    _textController.value = TextEditingValue(
      text: snapshot.text,
      selection: snapshot.selection,
    );
    _restoringEditorSnapshot = false;
    if (mounted) setState(() {});
  }

  _InlineEditorSnapshot _animateRestoredReferenceInsertions(
    _InlineEditorSnapshot snapshot,
  ) {
    final currentMotionKeys =
        _inlineReferences.map((reference) => reference.motionKey).toSet();
    final references = snapshot.references.map((reference) {
      if (currentMotionKeys.contains(reference.motionKey)) return reference;
      return (
        id: reference.id,
        name: reference.name,
        skill: reference.skill,
        motionKey: reference.motionKey,
        animateIn: true,
        start: reference.start,
        end: reference.end,
      );
    }).toList();
    return (
      text: snapshot.text,
      selection: snapshot.selection,
      references: references,
      skillIds: snapshot.skillIds,
      toolNames: snapshot.toolNames,
      skillNames: snapshot.skillNames,
      skillSnapshots: snapshot.skillSnapshots,
    );
  }

  bool _undoInlineEdit({required bool redo}) {
    final source = redo ? _redoStack : _undoStack;
    final destination = redo ? _undoStack : _redoStack;
    if (source.isEmpty) return false;
    destination.add(_captureInlineEditorSnapshot());
    final snapshot = _animateRestoredReferenceInsertions(source.removeLast());
    final animateReferences = _animateInlineReferenceSnapshotChange(snapshot);
    _restoreInlineEditorSnapshot(
      snapshot,
      preserveReferenceExit: animateReferences,
    );
    return true;
  }

  bool _restoreNativeUndoSnapshot(String nextText) {
    final undoIndex = _undoStack.lastIndexWhere(
      (snapshot) => snapshot.text == nextText,
    );
    if (undoIndex >= 0) {
      final current = _captureInlineEditorSnapshot();
      _redoStack.add(current);
      final snapshot = _animateRestoredReferenceInsertions(
        _undoStack[undoIndex],
      );
      _undoStack.removeRange(undoIndex, _undoStack.length);
      final animateReferences = _animateInlineReferenceSnapshotChange(snapshot);
      _restoreInlineEditorSnapshot(
        snapshot,
        preserveReferenceExit: animateReferences,
      );
      return true;
    }
    final redoIndex = _redoStack.lastIndexWhere(
      (snapshot) => snapshot.text == nextText,
    );
    if (redoIndex >= 0) {
      final current = _captureInlineEditorSnapshot();
      _undoStack.add(current);
      final snapshot = _animateRestoredReferenceInsertions(
        _redoStack[redoIndex],
      );
      _redoStack.removeRange(redoIndex, _redoStack.length);
      final animateReferences = _animateInlineReferenceSnapshotChange(snapshot);
      _restoreInlineEditorSnapshot(
        snapshot,
        preserveReferenceExit: animateReferences,
      );
      return true;
    }
    return false;
  }

  bool _animateInlineReferenceSnapshotChange(_InlineEditorSnapshot snapshot) {
    final removedReferences = _inlineReferences
        .where(
          (reference) => !snapshot.references.any(
            (candidate) => candidate.motionKey == reference.motionKey,
          ),
        )
        .toList();
    if (removedReferences.isEmpty) return false;

    final oldText = _previousInlineText;
    final nextText = snapshot.text;
    var prefix = 0;
    final limit =
        oldText.length < nextText.length ? oldText.length : nextText.length;
    while (prefix < limit &&
        oldText.codeUnitAt(prefix) == nextText.codeUnitAt(prefix)) {
      prefix++;
    }
    var oldSuffix = oldText.length;
    var newSuffix = nextText.length;
    while (oldSuffix > prefix &&
        newSuffix > prefix &&
        oldText.codeUnitAt(oldSuffix - 1) ==
            nextText.codeUnitAt(newSuffix - 1)) {
      oldSuffix--;
      newSuffix--;
    }
    for (final reference in removedReferences) {
      _animateInlineTokenExit(reference);
    }
    if (newSuffix < nextText.length) {
      final trailingEnd = nextText.indexOf(_inlineMentionObject, newSuffix);
      _animateInlineTrailingTextShift(
        oldOffset: oldSuffix,
        newOffset: newSuffix,
        text: nextText.substring(
          newSuffix,
          trailingEnd < 0 ? nextText.length : trailingEnd,
        ),
        textLength: nextText.length,
      );
    }
    return true;
  }

  List<InlineMessageReference> get _inlineReferenceSnapshot {
    final leadingTrim =
        _serializedEditorText.length - _serializedEditorText.trimLeft().length;
    return _draftInlineReferenceSnapshot
        .map(
          (reference) => InlineMessageReference(
            id: reference.id,
            name: reference.name,
            skill: reference.skill,
            start: reference.start - leadingTrim,
            end: reference.end - leadingTrim,
          ),
        )
        .where((reference) => reference.start >= 0)
        .toList(growable: false);
  }

  /// Draft text is stored untrimmed, so its occurrence offsets must stay in
  /// that coordinate space. Send callbacks use [_inlineReferenceSnapshot]
  /// because their text argument is trimmed before dispatch.
  List<InlineMessageReference> get _draftInlineReferenceSnapshot =>
      _untrimmedInlineReferenceRanges;

  List<InlineMessageReference> get _untrimmedInlineReferenceRanges {
    final current = _textController.text;
    final refs = _inlineReferences.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    var expansion = 0;
    final output = <InlineMessageReference>[];
    for (final reference in refs) {
      final start = reference.start + expansion;
      final end = start + '@${reference.name}'.length;
      if (start >= 0 &&
          reference.end <= current.length &&
          current.substring(reference.start, reference.end) ==
              _inlineMentionObject) {
        output.add(
          InlineMessageReference(
            id: reference.id,
            name: reference.name,
            skill: reference.skill,
            start: start,
            end: end,
          ),
        );
      }
      expansion +=
          '@${reference.name}'.length - (reference.end - reference.start);
    }
    return output;
  }

  List<InlineMessageReference> _mapInlineReferencesThroughEdit(
    String oldText,
    String newText,
    List<InlineMessageReference> references,
  ) {
    var prefix = 0;
    final limit =
        oldText.length < newText.length ? oldText.length : newText.length;
    while (prefix < limit &&
        oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    var oldSuffix = oldText.length;
    var newSuffix = newText.length;
    while (oldSuffix > prefix &&
        newSuffix > prefix &&
        oldText.codeUnitAt(oldSuffix - 1) ==
            newText.codeUnitAt(newSuffix - 1)) {
      oldSuffix--;
      newSuffix--;
    }
    final delta = newSuffix - oldSuffix;
    return references
        .map((reference) {
          if (oldSuffix <= reference.start) {
            return InlineMessageReference(
              id: reference.id,
              name: reference.name,
              skill: reference.skill,
              start: reference.start + delta,
              end: reference.end + delta,
            );
          }
          return reference;
        })
        .where(
          (reference) =>
              prefix >= reference.end || oldSuffix <= reference.start,
        )
        .toList(growable: false);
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

  void _finishMentionSelection(
    _ReferenceItem item, {
    required _InlineEditorSnapshot undoSnapshot,
  }) {
    final value = _textController.value;
    final start = _mentionStartOffset;
    final end = _mentionEndOffset;
    final safeCaret = value.selection.isValid
        ? value.selection.extentOffset.clamp(0, value.text.length)
        : value.text.length;
    final replacementStart = start ?? safeCaret;
    final replacementEnd = end ?? safeCaret;
    if (replacementEnd <= value.text.length) {
      _undoStack.add(undoSnapshot);
      _redoStack.clear();
      final display = _inlineMentionObject;
      final text = value.text.replaceRange(
        replacementStart,
        replacementEnd,
        display,
      );
      final referenceDelta =
          display.length - (replacementEnd - replacementStart);
      final removedSkillIds = <String>{};
      final removedToolNames = <String>{};
      final retainedReferences = <_ComposerInlineReference>[];
      for (final reference in _inlineReferences) {
        if (replacementEnd <= reference.start) {
          retainedReferences.add((
            id: reference.id,
            name: reference.name,
            skill: reference.skill,
            motionKey: reference.motionKey,
            animateIn: reference.animateIn,
            start: reference.start + referenceDelta,
            end: reference.end + referenceDelta,
          ));
        } else if (replacementStart >= reference.end) {
          retainedReferences.add(reference);
        } else if (reference.skill) {
          removedSkillIds.add(reference.id);
        } else {
          removedToolNames.add(reference.id);
        }
      }
      _inlineReferences
        ..clear()
        ..addAll(retainedReferences);
      _inlineReferences.add((
        id: item.id,
        name: item.name,
        skill: item.skill,
        motionKey: UniqueKey().toString(),
        animateIn: true,
        start: replacementStart,
        end: replacementStart + 1,
      ));
      _selectedSkillIds = _selectedSkillIds.where((id) {
        return !removedSkillIds.contains(id) ||
            _inlineReferences.any(
              (reference) => reference.skill && reference.id == id,
            );
      }).toList();
      _selectedToolNames = _selectedToolNames
          .where(
            (name) =>
                !removedToolNames.contains(name) ||
                _inlineReferences.any(
                  (reference) => !reference.skill && reference.id == name,
                ),
          )
          .toList();
      _previousInlineText = text;
      _previousInlineSelection = TextSelection.collapsed(
        offset: replacementStart + 1,
      );
      _textController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: replacementStart + 1),
      );
      _onTextChanged(text);
    }
  }

  void _syncMentionPanelFromController() {
    if (!mounted ||
        _restoringEditorSnapshot ||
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
      } else if (!_mentionPanelOpen && !_mentionOverlayClosing) {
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
  }) =>
      _addPendingAttachment(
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
  ) =>
      _updatePendingAttachmentAfterEdit(index, bytes);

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
  Timer? _draftMaxTimer;
  bool _draftMaximumDue = false;
  Timer? _draftRetryTimer;
  int _draftSaveGeneration = 0;
  final Set<String> _draftPersistInFlightConversations = {};
  final Map<String, ({int generation, String conversationId})>
      _draftPersistPending = {};
  int _draftRetryCount = 0;
  bool _wasDraftComposing = false;
  bool _flushedDraftForBackground = false;

  /// Tracks the last draft text that was saved, so we can avoid redundant
  /// writes to provider memory when the text hasn't actually changed. This is
  /// distinct from durable persistence, which is acknowledged by saveDraftAndWait.
  String _lastDraftInMemory = '';
  int _lastDraftMemoryRevision = 0;
  // Tracks the last revision acknowledged by durable storage separately from
  // provider memory. Normal typing still uses the provider's 500ms timer.
  int _lastDurableDraftRevision = 0;
  String? _lastDurableDraftConversationId;

  /// Tracks the persisted occurrence metadata as well as its readable text.
  /// Replacing literal `@name` text with an inline token leaves serialized
  /// text unchanged, but still needs a draft write to retain the reference.
  String _lastDraftInMemoryInlineReferenceSignature = '[]';

  /// Tracks the last saved attachment-draft signature (per-attachment
  /// id/hash/type), so attachment changes also trigger a draft save even
  /// when the text is unchanged.
  List<String> _lastDraftInMemoryAttSignature = const [];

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
    _mentionTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 250),
    )..addListener(() => _mentionOverlayEntry?.markNeedsBuild());
    HardwareKeyboard.instance.addHandler(_handleComposerGlobalKey);
    _conversationsNotifier = ref.read(conversationsProvider.notifier);
    if (widget.conversationId != null) {
      _lastDraftMemoryRevision = _conversationsNotifier.draftRevision(
        widget.conversationId!,
      );
      _lastDurableDraftConversationId = widget.conversationId;
      _lastDurableDraftRevision = _lastDraftMemoryRevision;
    }
    _focusNode.addListener(_onComposerFocusChanged);
    _addButtonFocusNode.addListener(_onComposerFocusChanged);
    _composerFocusScopeNode.addListener(_onComposerFocusChanged);
    _textController.addListener(_syncInlineReferenceRanges);
    _textController.addListener(_syncMentionPanelFromController);
    _textController.addListener(_trackDraftComposition);
    if (widget.skillIds.isNotEmpty) {
      unawaited(_loadMentionSkillCatalog());
    }

    if (widget.editingMessageId != null) {
      _editSessionConversationId = widget.conversationId ??
          (widget.editingMessageAttachments?.isNotEmpty == true
              ? widget.editingMessageAttachments!.first.conversationId
              : null);
    }

    // Listen to app lifecycle events so drafts are saved even when the
    // app goes to background or is terminated unexpectedly.
    WidgetsBinding.instance.addObserver(this);

    // Restore draft text for the current conversation, if any
    if (widget.initialDraftText.isNotEmpty) {
      _lastDraftInMemory = widget.initialDraftText;
      _restoreEditorTextWithReferences(
        widget.initialDraftText,
        widget.initialDraftInlineReferences,
      );
    }
    _lastDraftInMemoryInlineReferenceSignature =
        _draftInlineReferenceSignature();
    _lastHadText = _textController.text.trim().isNotEmpty;

    // Restore the conversation's unsent attachment draft (if any).
    // Edit mode populates its own attachments below.
    if (widget.editingMessageId == null) {
      _restoreDraftAttachments(widget.initialDraftAttachments);
      _lastDraftInMemoryAttSignature = _draftAttSignature();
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
      _restoreInlineReferenceState(
        widget.editingInlineReferences,
        mergeSelections: true,
      );
      _lastDraftInMemoryInlineReferenceSignature =
          _draftInlineReferenceSignature();
      _lastDraftInMemory = widget.editingMessageText!;
      _lastHadText = widget.editingMessageText!.trim().isNotEmpty;
      _loadEditingAttachments(widget.editingMessageAttachments);
      // Arm the data-loss warning: the pill replaces the edit capsule on
      // the first build. Safe during initState — no setState, no view
      // access (unlike the removed keyboard-based reveal). No-op unless
      // showEditWarningOnEntry is set.
      _armEditWarning();
    }

    _focusNode.onKeyEvent = (node, event) {
      if (event is KeyDownEvent &&
          (HardwareKeyboard.instance.isControlPressed ||
              HardwareKeyboard.instance.isMetaPressed)) {
        if (event.logicalKey == LogicalKeyboardKey.keyZ) {
          return _undoInlineEdit(redo: HardwareKeyboard.instance.isShiftPressed)
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyY) {
          return _undoInlineEdit(redo: true)
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
      }
      if (event is KeyDownEvent &&
          (HardwareKeyboard.instance.isControlPressed ||
              HardwareKeyboard.instance.isMetaPressed) &&
          (event.logicalKey == LogicalKeyboardKey.keyX ||
              event.logicalKey == LogicalKeyboardKey.keyC) &&
          _textController.selection.isValid &&
          !_textController.selection.isCollapsed) {
        final selected = _textController.selection;
        final overlappingReference = _inlineReferences.any(
          (reference) =>
              selected.start < reference.end && selected.end > reference.start,
        );
        if (overlappingReference) {
          unawaited(
            Clipboard.setData(
              ClipboardData(
                text: _serializeEditorRange(selected.start, selected.end),
              ),
            ),
          );
          if (event.logicalKey == LogicalKeyboardKey.keyC) {
            return KeyEventResult.handled;
          }
          _cutInlineSelection();
          return KeyEventResult.handled;
        }
      }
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
          (event.logicalKey == LogicalKeyboardKey.backspace ||
              event.logicalKey == LogicalKeyboardKey.delete) &&
          _deleteInlineReferenceForKey(event.logicalKey)) {
        return KeyEventResult.handled;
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
            _handleSubmitted(_serializedEditorText);
          }
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
  }

  bool _handleComposerGlobalKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (_mentionPanelOpen) {
        _dismissReferenceChooser();
        return true;
      }
      final route = _panelRoutes.where((route) => route.isCurrent).firstOrNull;
      if (route != null) {
        route.navigator?.maybePop();
        return true;
      }
    }
    return false;
  }

  void _syncInlineReferenceRanges() {
    final next = _textController.text;
    if (_restoringEditorSnapshot) return;
    if (next == _previousInlineText) {
      _previousInlineSelection = _textController.selection;
      return;
    }
    _clearInlineTrailingTextShift();
    if (_restoreNativeUndoSnapshot(next)) return;
    _undoStack.add((
      text: _previousInlineText,
      selection: _previousInlineSelection,
      references: List.of(_inlineReferences),
      skillIds: List.of(_selectedSkillIds),
      toolNames: List.of(_selectedToolNames),
      skillNames: Map.of(_skillNames),
      skillSnapshots: Map.of(_selectedSkillContentSnapshots),
    ));
    if (_undoStack.length > 100) _undoStack.removeAt(0);
    _redoStack.clear();
    var prefix = 0;
    final limit = next.length < _previousInlineText.length
        ? next.length
        : _previousInlineText.length;
    while (prefix < limit &&
        next.codeUnitAt(prefix) == _previousInlineText.codeUnitAt(prefix)) {
      prefix++;
    }
    var oldSuffix = _previousInlineText.length;
    var newSuffix = next.length;
    while (oldSuffix > prefix &&
        newSuffix > prefix &&
        _previousInlineText.codeUnitAt(oldSuffix - 1) ==
            next.codeUnitAt(newSuffix - 1)) {
      oldSuffix--;
      newSuffix--;
    }
    final delta = newSuffix - oldSuffix;
    var removedReference = false;
    final removedSkillIds = <String>{};
    final removedToolNames = <String>{};
    for (var i = _inlineReferences.length - 1; i >= 0; i--) {
      final ref = _inlineReferences[i];
      if (oldSuffix <= ref.start) {
        _inlineReferences[i] = (
          id: ref.id,
          name: ref.name,
          skill: ref.skill,
          motionKey: ref.motionKey,
          animateIn: ref.animateIn,
          start: ref.start + delta,
          end: ref.end + delta,
        );
      } else if (prefix >= ref.end) {
        continue;
      } else {
        final trailingEnd = next.indexOf(_inlineMentionObject, newSuffix);
        if (next.length != _previousInlineText.length &&
            newSuffix < next.length) {
          _animateInlineTrailingTextShift(
            oldOffset: oldSuffix,
            newOffset: newSuffix,
            text: next.substring(
              newSuffix,
              trailingEnd < 0 ? next.length : trailingEnd,
            ),
            textLength: next.length,
          );
        }
        _animateInlineTokenExit(ref);
        _inlineReferences.removeAt(i);
        removedReference = true;
        if (ref.skill) {
          removedSkillIds.add(ref.id);
        } else {
          removedToolNames.add(ref.id);
        }
      }
    }
    _selectedSkillIds = _selectedSkillIds.where((id) {
      final wasRemoved = removedSkillIds.contains(id);
      final stillReferenced = _inlineReferences.any(
        (reference) => reference.skill && reference.id == id,
      );
      if (wasRemoved && !stillReferenced) {
        _selectedSkillContentSnapshots.remove(id);
      }
      return !wasRemoved || stillReferenced;
    }).toList();
    _selectedToolNames = _selectedToolNames
        .where(
          (name) =>
              !removedToolNames.contains(name) ||
              _inlineReferences.any(
                (reference) => !reference.skill && reference.id == name,
              ),
        )
        .toList();
    _previousInlineText = next;
    _previousInlineSelection = _textController.selection;
    if (removedReference && mounted) setState(() {});
  }

  void _animateInlineTrailingTextShift({
    required int oldOffset,
    required int newOffset,
    required String text,
    required int textLength,
  }) {
    if (!mounted || MediaQuery.disableAnimationsOf(context) || text.isEmpty) {
      return;
    }
    final fieldContext = _inputTextFieldKey.currentContext;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject();
    if (fieldContext == null || overlayBox is! RenderBox) {
      return;
    }
    RenderEditable? editable;
    void findEditable(Element element) {
      if (editable != null) return;
      final renderObject = element.renderObject;
      if (renderObject is RenderEditable) {
        editable = renderObject;
        return;
      }
      element.visitChildElements(findEditable);
    }

    if (fieldContext is Element) findEditable(fieldContext);
    final renderEditable = editable;
    if (renderEditable == null || !renderEditable.attached) {
      return;
    }
    final fontSize = renderEditable.text?.style?.fontSize ?? 14;
    final safeFontSize = fontSize > 0 ? fontSize : 14.0;
    // Use a narrow average glyph width and two extra rows so all text that can
    // be visible in this viewport is covered without walking an unbounded tail.
    final maxCharsPerLine =
        (renderEditable.size.width / (safeFontSize * 0.15)).ceil();
    final visibleLineBudget =
        (renderEditable.size.height / (safeFontSize * 1.3)).ceil() + 2;
    final visibleCodeUnitBudget = maxCharsPerLine * visibleLineBudget + 32;
    var animatedEnd = text.length > visibleCodeUnitBudget
        ? visibleCodeUnitBudget
        : text.length;
    if (animatedEnd < text.length &&
        animatedEnd > 0 &&
        text.codeUnitAt(animatedEnd - 1) >= 0xD800 &&
        text.codeUnitAt(animatedEnd - 1) <= 0xDBFF) {
      animatedEnd--;
    }
    final shiftedText = text.substring(0, animatedEnd);

    RenderEditable? currentEditable() {
      RenderEditable? current;
      void findCurrent(Element element) {
        if (current != null) return;
        final renderObject = element.renderObject;
        if (renderObject is RenderEditable) {
          current = renderObject;
          return;
        }
        element.visitChildElements(findCurrent);
      }

      if (fieldContext is Element) findCurrent(fieldContext);
      return current;
    }

    final rtl = Directionality.of(context) == TextDirection.rtl;
    List<({int start, int end, Offset position})?>? glyphLayout(
      RenderEditable activeEditable,
      int offset,
      int limit,
    ) {
      if (offset < 0 || offset + shiftedText.length > limit) return null;
      final glyphs = <({int start, int end, Offset position})?>[];
      var index = 0;
      while (index < shiftedText.length) {
        final start = index;
        final codeUnit = shiftedText.codeUnitAt(index);
        final isPair = codeUnit >= 0xD800 &&
            codeUnit <= 0xDBFF &&
            index + 1 < shiftedText.length &&
            shiftedText.codeUnitAt(index + 1) >= 0xDC00 &&
            shiftedText.codeUnitAt(index + 1) <= 0xDFFF;
        final end = index + (isPair ? 2 : 1);
        if (codeUnit == 0x000A) {
          glyphs.add(null);
          index = end;
          continue;
        }
        final boxes = activeEditable.getBoxesForSelection(
          TextSelection(baseOffset: offset + start, extentOffset: offset + end),
        );
        if (boxes.isEmpty) return null;
        final box = boxes.first;
        final position = activeEditable.localToGlobal(
          Offset(rtl ? box.right : box.left, box.top),
          ancestor: overlayBox,
        );
        glyphs.add((start: start, end: end, position: position));
        index = end;
      }
      return glyphs;
    }

    List<_InlineTrailingTextFragment> makeFragments(
      List<({int start, int end, Offset position})?> oldGlyphs,
      List<({int start, int end, Offset position})?> newGlyphs,
    ) {
      final fragments = <_InlineTrailingTextFragment>[];
      var start = -1;
      var end = -1;
      Offset? from;
      Offset? to;
      Offset? priorOld;
      Offset? priorNew;
      void flush() {
        if (start >= 0 && from != null && to != null) {
          fragments.add(
            _InlineTrailingTextFragment(
              text: shiftedText.substring(start, end),
              from: from!,
              to: to!,
              crossesLines: (from!.dy - to!.dy).abs() > 0.5,
            ),
          );
        }
        start = -1;
        end = -1;
        from = null;
        to = null;
        priorOld = null;
        priorNew = null;
      }

      for (var index = 0; index < oldGlyphs.length; index++) {
        final oldGlyph = oldGlyphs[index];
        final newGlyph = newGlyphs[index];
        if (oldGlyph == null || newGlyph == null) {
          flush();
          continue;
        }
        final previousOldPosition = priorOld;
        final previousNewPosition = priorNew;
        final lineChanged = previousOldPosition != null &&
            previousNewPosition != null &&
            ((oldGlyph.position.dy - previousOldPosition.dy).abs() > 0.5 ||
                (newGlyph.position.dy - previousNewPosition.dy).abs() > 0.5);
        if (lineChanged) flush();
        if (start < 0) {
          start = oldGlyph.start;
          from = oldGlyph.position;
          to = newGlyph.position;
        }
        end = oldGlyph.end;
        priorOld = oldGlyph.position;
        priorNew = newGlyph.position;
      }
      flush();
      return fragments;
    }

    final oldEditable = currentEditable();
    if (oldEditable == null) return;
    final oldGlyphs = glyphLayout(
      oldEditable,
      oldOffset,
      _previousInlineText.length,
    );
    if (oldGlyphs == null || oldGlyphs.isEmpty) return;
    final oldFragments = makeFragments(oldGlyphs, oldGlyphs);
    if (oldFragments.isEmpty) return;
    final hiddenStart = newOffset.clamp(0, textLength);
    final hiddenEnd = (newOffset + shiftedText.length).clamp(0, textLength);
    final fieldTopLeft = renderEditable.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final fieldRect = fieldTopLeft & renderEditable.size;
    late final AnimationController controller;
    late final OverlayEntry entry;
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    entry = OverlayEntry(
      builder: (context) => AnimatedBuilder(
        animation: controller,
        builder: (context, child) {
          final shift = _inlineTrailingTextShift;
          if (shift == null || !identical(shift.entry, entry)) {
            return const SizedBox.shrink();
          }
          Widget textFor(_InlineTrailingTextFragment fragment, Key key) =>
              IgnorePointer(
                child: ExcludeSemantics(
                  child: Text(
                    fragment.text,
                    key: key,
                    maxLines: 1,
                    softWrap: false,
                    style: renderEditable.text?.style?.copyWith(
                      decoration: TextDecoration.none,
                    ),
                    textDirection: Directionality.of(context),
                  ),
                ),
              );
          Widget positionedText(
            _InlineTrailingTextFragment fragment,
            Offset position,
            Key key, {
            double opacity = 1,
          }) =>
              Positioned(
                left: rtl ? null : position.dx - fieldRect.left,
                right: rtl ? fieldRect.right - position.dx : null,
                top: position.dy - fieldRect.top,
                child: Opacity(opacity: opacity, child: textFor(fragment, key)),
              );
          return Positioned.fromRect(
            rect: fieldRect,
            child: ClipRect(
              child: Stack(
                children: [
                  for (var index = 0; index < shift.fragments.length; index++)
                    Builder(
                      builder: (context) {
                        final fragment = shift.fragments[index];
                        if (fragment.crossesLines) {
                          return Stack(
                            children: [
                              positionedText(
                                fragment,
                                fragment.from,
                                ValueKey(
                                  index == 0
                                      ? 'inline-trailing-text-shift'
                                      : 'inline-trailing-text-shift-from-$index',
                                ),
                                opacity: 1 - controller.value,
                              ),
                              positionedText(
                                fragment,
                                fragment.to,
                                ValueKey(
                                  'inline-trailing-text-shift-to-$index',
                                ),
                                opacity: controller.value,
                              ),
                            ],
                          );
                        }
                        final position = Offset.lerp(
                          fragment.from,
                          fragment.to,
                          controller.value,
                        )!;
                        return positionedText(
                          fragment,
                          position,
                          ValueKey(
                            index == 0
                                ? 'inline-trailing-text-shift'
                                : 'inline-trailing-text-shift-line-$index',
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
    final initial = _InlineTrailingTextShift(
      start: hiddenStart,
      end: hiddenEnd,
      text: shiftedText,
      fragments: oldFragments,
      entry: entry,
      controller: controller,
    );
    final previous = _inlineTrailingTextShift;
    if (previous != null) _finishInlineTrailingTextShift(previous);
    _inlineTrailingTextShift = initial;
    overlay.insert(entry);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_inlineTrailingTextShift, initial)) return;
      final newEditable = currentEditable();
      final newGlyphs = newEditable == null
          ? null
          : glyphLayout(newEditable, newOffset, textLength);
      if (newGlyphs == null) {
        _finishInlineTrailingTextShift(initial);
        return;
      }
      final fragments = makeFragments(oldGlyphs, newGlyphs);
      if (fragments.isEmpty) {
        _finishInlineTrailingTextShift(initial);
        return;
      }
      _inlineTrailingTextShift = _InlineTrailingTextShift(
        start: initial.start,
        end: initial.end,
        text: initial.text,
        fragments: fragments,
        entry: entry,
        controller: controller,
      );
      controller.forward().whenComplete(() {
        _finishInlineTrailingTextShift(initial);
      });
    });
  }

  void _finishInlineTrailingTextShift(_InlineTrailingTextShift shift) {
    if (!identical(_inlineTrailingTextShift?.entry, shift.entry)) return;
    _inlineTrailingTextShift = null;
    shift.controller.stop();
    shift.entry.remove();
    shift.entry.dispose();
    shift.controller.dispose();
    if (mounted) setState(() {});
  }

  void _clearInlineTrailingTextShift() {
    final shift = _inlineTrailingTextShift;
    if (shift == null) return;
    _inlineTrailingTextShift = null;
    shift.controller.stop();
    shift.entry.remove();
    shift.entry.dispose();
    shift.controller.dispose();
  }

  void _animateInlineTokenExit(_ComposerInlineReference reference) {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    if (_inlineTokenExits.any(
      (exit) => exit.motionKey == reference.motionKey,
    )) {
      return;
    }
    final fieldContext = _inputTextFieldKey.currentContext;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject();
    if (fieldContext == null || overlayBox is! RenderBox) return;

    RenderEditable? editable;
    void findEditable(Element element) {
      if (editable != null) return;
      final renderObject = element.renderObject;
      if (renderObject is RenderEditable) {
        editable = renderObject;
        return;
      }
      element.visitChildElements(findEditable);
    }

    if (fieldContext is Element) findEditable(fieldContext);
    final renderEditable = editable;
    if (renderEditable == null || !renderEditable.attached) return;
    final boxes = renderEditable.getBoxesForSelection(
      TextSelection(baseOffset: reference.start, extentOffset: reference.end),
    );
    if (boxes.isEmpty) return;
    final box = boxes.first;
    final topLeft = renderEditable.localToGlobal(
      Offset(box.left, box.top),
      ancestor: overlayBox,
    );
    final bounds = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      box.right - box.left,
      box.bottom - box.top,
    );
    if (bounds.width <= 0 || bounds.height <= 0) return;

    late final AnimationController controller;
    late final OverlayEntry entry;
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 180),
    );
    entry = OverlayEntry(
      builder: (context) {
        final color = reference.skill
            ? Theme.of(context).colorScheme.primary
            : const Color(0xFF16A893);
        final progress = controller;
        final maxNameWidth = (bounds.width - 27).clamp(0.0, 180.0).toDouble();
        return Positioned.fromRect(
          rect: bounds,
          child: IgnorePointer(
            key: ValueKey(
              'inline-reference-exit-pointer-${reference.motionKey}',
            ),
            child: ExcludeSemantics(
              key: ValueKey(
                'inline-reference-exit-semantics-${reference.motionKey}',
              ),
              child: FadeTransition(
                key: ValueKey('inline-reference-exit-${reference.motionKey}'),
                opacity: progress,
                child: AnimatedBuilder(
                  animation: progress,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          reference.skill
                              ? Icons.auto_awesome
                              : Icons.build_outlined,
                          size: 14,
                          color: color,
                        ),
                        const SizedBox(width: 3),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: maxNameWidth),
                          child: Text(
                            reference.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: color,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  builder: (context, child) => ClipRect(
                    child: Align(
                      alignment: Directionality.of(context) == TextDirection.rtl
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      widthFactor: progress.value,
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    _inlineTokenExits.add(
      _InlineTokenExit(
        motionKey: reference.motionKey,
        entry: entry,
        controller: controller,
      ),
    );
    overlay.insert(entry);
    controller.value = 1;
    controller.reverse().whenComplete(() {
      _removeInlineTokenExit(entry);
    });
  }

  void _removeInlineTokenExit(OverlayEntry entry) {
    final index = _inlineTokenExits.indexWhere(
      (exit) => identical(exit.entry, entry),
    );
    if (index < 0) return;
    final exit = _inlineTokenExits.removeAt(index);
    exit.controller.stop();
    exit.entry.remove();
    exit.entry.dispose();
    exit.controller.dispose();
  }

  void _clearInlineTokenExits() {
    for (final exit in _inlineTokenExits.toList()) {
      _removeInlineTokenExit(exit.entry);
    }
  }

  bool _deleteInlineReferenceForKey(LogicalKeyboardKey key) {
    final selection = _textController.selection;
    if (!selection.isValid) return false;
    final start = selection.start;
    final end = selection.end;
    if (start != end) {
      final overlappingReferences = _inlineReferences
          .where((reference) => start < reference.end && end > reference.start)
          .toList();
      if (overlappingReferences.isEmpty) return false;
      for (final reference in overlappingReferences) {
        _animateInlineTokenExit(reference);
      }
      var deleteStart = start;
      var deleteEnd = end;
      for (final reference in overlappingReferences) {
        if (reference.start < deleteStart) deleteStart = reference.start;
        if (reference.end > deleteEnd) deleteEnd = reference.end;
      }
      _textController.value = TextEditingValue(
        text: _textController.text.replaceRange(deleteStart, deleteEnd, ''),
        selection: TextSelection.collapsed(offset: deleteStart),
      );
      _onTextChanged(_textController.text);
      return true;
    }
    final ref = _inlineReferences.where((candidate) {
      if (key == LogicalKeyboardKey.backspace) {
        return start > candidate.start && start <= candidate.end;
      }
      if (key == LogicalKeyboardKey.delete) {
        return start >= candidate.start && start < candidate.end;
      }
      return false;
    }).firstOrNull;
    if (ref == null) return false;
    _animateInlineTokenExit(ref);
    _textController.value = TextEditingValue(
      text: _textController.text.replaceRange(ref.start, ref.end, ''),
      selection: TextSelection.collapsed(offset: ref.start),
    );
    final stillReferenced = _inlineReferences.any(
      (reference) => reference.id == ref.id && reference.skill == ref.skill,
    );
    if (!stillReferenced && ref.skill) {
      _setSelectedSkillIds(
        _selectedSkillIds.where((value) => value != ref.id).toList(),
      );
      _selectedSkillContentSnapshots.remove(ref.id);
    } else if (!stillReferenced) {
      _setSelectedToolNames(
        _selectedToolNames.where((value) => value != ref.id).toList(),
      );
    }
    _onTextChanged(_textController.text);
    return true;
  }

  void _onComposerFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(ChatComposerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId ||
        oldWidget.assistantId != widget.assistantId) {
      _clearInlineTokenExits();
      _clearInlineTrailingTextShift();
      _selectedSkillIds = const [];
      _selectedToolNames = const [];
      if (oldWidget.conversationId == widget.conversationId) {
        _replaceReferencesWithPlainText(List.of(_inlineReferences));
      }
      _undoStack.clear();
      _redoStack.clear();
      _skillNames.clear();
      _selectedSkillContentSnapshots.clear();
      _dismissReferenceChooser();
    } else if (!listEquals(oldWidget.skillIds, widget.skillIds)) {
      _selectedSkillIds =
          _selectedSkillIds.where(widget.skillIds.contains).toList();
      _replaceReferencesWithPlainText(
        _inlineReferences
            .where(
              (reference) =>
                  reference.skill && !widget.skillIds.contains(reference.id),
            )
            .toList(),
      );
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
    final ownReorder = _pendingModelOrder != null &&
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
      _inlineReferences.clear();
      _undoStack.clear();
      _redoStack.clear();
      _cancelDraftSaveTimers();
      if (widget.editingMessageId != null &&
          widget.editingMessageText != null) {
        // Entering edit mode (or switching to a different message)
        if (oldWidget.editingMessageId != null) {
          _discardPendingEditReplacements(
            oldWidget.editingMessageAttachments,
            conversationId: _editSessionConversationId,
          );
        }
        _editSessionConversationId = widget.conversationId ??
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
        _restoreInlineReferenceState(
          widget.editingInlineReferences,
          mergeSelections: true,
        );
        _lastDraftInMemoryInlineReferenceSignature =
            _draftInlineReferenceSignature();
        _lastDraftInMemory = widget.editingMessageText!;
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
        _cancelDraftSaveTimers();
        _textController.clear();
        _selectedSkillContentSnapshots.clear();
        _lastDraftInMemory = '';
        _lastDraftInMemoryAttSignature = const [];
        _lastDraftInMemoryInlineReferenceSignature = '[]';
        _lastHadText = false;
        _discardPendingEditReplacements(
          oldWidget.editingMessageAttachments,
          conversationId: _editSessionConversationId,
        );
        _editSessionConversationId = null;
        _clearPendingAttachments();
        _disarmEditWarning();
        _restoreEditorTextWithReferences(
          widget.initialDraftText,
          widget.initialDraftInlineReferences,
        );
        _lastDraftInMemory = widget.initialDraftText;
        _lastDraftInMemoryInlineReferenceSignature =
            _draftInlineReferenceSignature();
        _lastHadText = _textController.text.trim().isNotEmpty;
        _restoreDraftAttachments(widget.initialDraftAttachments);
        _lastDraftInMemoryAttSignature = _draftAttSignature();
        _lastDraftMemoryRevision = widget.conversationId == null
            ? 0
            : _conversationsNotifier.draftRevision(widget.conversationId!);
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
        _cameraCapturePreview = null;
        _cameraCapturePreviewSaving = false;
        _cameraPreviewAttachmentKeys.clear();
        _pendingAttachmentImports.clear();
        _savingImages.clear();
      }
      // The warning refers to the previous conversation's messages — a
      // stale pill would be misleading after switching conversations.
      _disarmEditWarning();
      // Cancel any pending debounced save to avoid it firing with a stale
      // text value for the wrong conversation after the switch.
      _cancelDraftSaveTimers();
      // 编辑中切换对话：不保存、不恢复草稿——页面清除编辑态是异步的
      // （历史加载完成后），此帧 editingMessageId 仍非空，保存会把
      // "正在编辑的消息内容"当成旧对话草稿写进去；恢复会把编辑文本
      // 冲掉。页面清除编辑态后由下面的取消分支统一恢复当前对话草稿。
      if (oldWidget.editingMessageId == null) {
        // 保存旧对话草稿（文字 + 附件快照）。必须在恢复新对话**之前**
        // 快照旧内容；且不能在 didUpdateWidget（构建阶段）同步修改
        // provider（Riverpod 调试断言），推迟到帧后执行。
        final oldConvId = oldWidget.conversationId;
        final oldDraftRevision = _lastDraftMemoryRevision;
        final oldTextSnapshot = _serializedEditorText;
        final oldAttsSnapshot = _draftAttachmentSnapshot(oldWidget);
        final oldInlineReferences = _draftInlineReferenceSnapshot;
        _inlineReferences.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (oldConvId == null) return;
          try {
            ref.read(conversationsProvider.notifier).saveDraftIfRevision(
                  oldConvId,
                  oldDraftRevision,
                  oldTextSnapshot,
                  draftAttachments: oldAttsSnapshot,
                  draftInlineReferences: oldInlineReferences,
                );
          } catch (e) {
            // 帧后组件可能已销毁：草稿保存 best-effort
            debugPrint(
              '[ChatComposer] failed to save old-conversation draft: $e',
            );
          }
        });

        // Restore draft for the new conversation
        _restoreEditorTextWithReferences(
          widget.initialDraftText,
          widget.initialDraftInlineReferences,
        );
        _lastDraftInMemory = widget.initialDraftText;
        _lastDraftInMemoryInlineReferenceSignature =
            _draftInlineReferenceSignature();
        _lastHadText = widget.initialDraftText.trim().isNotEmpty;
        // 附件草稿同样按对话隔离：切走时已保存旧对话快照，切回时
        // 加载新对话的草稿附件（替换当前 pending）。
        _restoreDraftAttachments(widget.initialDraftAttachments);
        _lastDraftInMemoryAttSignature = _draftAttSignature();
        _lastDraftMemoryRevision = widget.conversationId == null
            ? 0
            : _conversationsNotifier.draftRevision(widget.conversationId!);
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
    _clearInlineTokenExits();
    _clearInlineTrailingTextShift();
    _dismissOwnedPanels();
    _dismissReferenceChooser(immediate: true);
    WidgetsBinding.instance.removeObserver(this);
    _cancelDraftSaveTimers();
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
    _addButtonFocusNode.removeListener(_onComposerFocusChanged);
    _composerFocusScopeNode.removeListener(_onComposerFocusChanged);
    _textController.removeListener(_syncInlineReferenceRanges);
    _textController.removeListener(_syncMentionPanelFromController);
    _textController.removeListener(_trackDraftComposition);
    _textController.dispose();
    _focusNode.dispose();
    _composerFocusScopeNode.dispose();
    _addButtonFocusNode.dispose();
    _mentionListScrollController.dispose();
    _mentionTransitionController.dispose();
    HardwareKeyboard.instance.removeHandler(_handleComposerGlobalKey);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Save draft immediately when the app goes to background, is hidden,
    // or is about to be terminated. This ensures unsent text is preserved
    // even if dispose() never runs (e.g. app was killed by OS).
    if (state == AppLifecycleState.resumed) {
      _flushedDraftForBackground = false;
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      if (_flushedDraftForBackground) return;
      _flushedDraftForBackground = true;
      _cancelDraftSaveTimers();
      // Flush the provider's own 500ms timer too. The composer may already
      // regard this exact snapshot as saved even though it is not durable yet.
      unawaited(
        _flushDraftForLifecycle(widget).then((saved) {
          if (!saved) {
            _flushedDraftForBackground = false;
            debugPrint('[ChatComposer] lifecycle draft save failed');
          }
        }).catchError((Object e) {
          _flushedDraftForBackground = false;
          debugPrint('[ChatComposer] lifecycle draft save failed: $e');
        }),
      );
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
          widget.editingMessageId != event.messageId) return;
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
        if (event.messageId == null) {
          _lastDraftInMemoryAttSignature = _draftAttSignature();
          _lastDraftMemoryRevision = _conversationsNotifier.draftRevision(
            event.conversationId,
          );
        }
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
      if (event.messageId == null) {
        _lastDraftInMemoryAttSignature = _draftAttSignature();
        _lastDraftMemoryRevision = _conversationsNotifier.draftRevision(
          event.conversationId,
        );
      }
      if (!updated.missingOriginal) {
        unawaited(_restoreDraftAttachmentPayload(updated));
      }
    });
    final streamingConvs = ref.watch(streamingConversationsProvider);
    final isStreaming = widget.conversationId != null &&
        streamingConvs.contains(widget.conversationId);
    final hasText = _textController.text.trim().isNotEmpty;
    final hasAttachments = _pendingAttachments.isNotEmpty;
    // Keep the animated composer open when keyboard focus moves between any
    // of its controls, including the model and reasoning chips.
    final composerDescendantHasFocus = _composerFocusScopeNode.hasFocus &&
        !_composerFocusScopeNode.hasPrimaryFocus;
    final expanded = composerDescendantHasFocus ||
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
        final pinEditWarning = shortHeightViewport &&
            widget.editingMessageId != null &&
            _editWarningVisible;
        final warningTextMaxHeight = pinEditWarning
            ? (constraints.maxHeight - 96).clamp(20.0, double.infinity)
            : null;
        if (!pinEditWarning && _editWarningTimerPausedForScrollableText) {
          _updateEditWarningScrollableText(false);
        }
        final reducedMotion = MediaQuery.disableAnimationsOf(context);
        final composerContents = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Pending attachments row (reorderable) ──
            _buildPendingAttachmentsRow(),

            // Keep the safety note separate from the edit controls so the
            // user can read it and still cancel editing from this row.
            if (widget.editingMessageId != null &&
                _editWarningVisible &&
                !pinEditWarning)
              _buildEditWarningPill(cs: cs, fadingOut: _editWarningFadingOut),
            if (widget.editingMessageId != null) _buildEditModeCapsule(cs: cs),
            // ── Input row ──
            _buildInputRow(
              cs: cs,
              expanded: expanded,
              isStreaming: isStreaming,
              hasText: hasText,
              hasAttachments: hasAttachments,
              reducedMotion: reducedMotion,
            ),
          ],
        );
        final composerContent = composerContents;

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
                        // The 0.5 dp border completes the 4 dp inset.
                        padding: const EdgeInsets.all(3.5),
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
      child: PopScope(
        canPop: !_mentionPanelOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _mentionPanelOpen) _dismissReferenceChooser();
        },
        child: SizeChangedLayoutNotifier(child: composer),
      ),
    );
  }
}

/// A small chip button for the settings row above the composer input.
typedef _SettingsChip = SettingsChip;
