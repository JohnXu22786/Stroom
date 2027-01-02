import 'dart:async';
import 'dart:convert';
import 'dart:ui' show ImageFilter;
import 'dart:ui' as ui show Image;
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, listEquals, visibleForTesting;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import '../utils/chat_thumbnail_loader.dart';

import 'home_navigation_modal_scope.dart';

import 'package:gpt_markdown/gpt_markdown.dart'
    show
        HtmlTagSyntax,
        HtmlElementData,
        MdBlockQuote,
        MdBold,
        MdCheckbox,
        MdCustomBlock,
        MdFootnoteDefinitions,
        MdFootnoteReference,
        MdHeading,
        MdHighlight,
        MdImage,
        MdInlineCode,
        MdInlineLatex,
        MdItalic,
        MdLineBreak,
        MdLink,
        MdNode,
        MdOrderedList,
        MdParagraph,
        MdRadio,
        MdSourceTag,
        MdStrike,
        MdSubscript,
        MdSuperscript,
        MdText,
        MdUnderline,
        MdUnorderedList,
        MarkdownHtml,
        htmlElementType,
        Plusparse;
import 'package:flutter_svg/flutter_svg.dart';

import '../l10n/app_localizations.dart';
import '../widgets/notification_ball_avoidance.dart';

import 'package:flutter/rendering.dart'
    show
        RenderBox,
        RenderParagraph,
        RenderRepaintBoundary,
        RenderTable,
        ScrollCacheExtent,
        ScrollDirection;
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cross_cache/cross_cache.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart' hide ChatMessage;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'chat/render/chat_markdown.dart';
import 'chat/render/source_atom.dart';
import 'chat/render/source_selection.dart' show SourceProjection;
import 'chat/render/intelligent_ui_scope.dart';
import 'chat/chat_action_surface.dart';
import 'chat/render/live_markdown_preview.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:stroom/widgets/island_feedback.dart';

import '../widgets/markdown_extensions.dart';
import '../widgets/constrained_text.dart';
import '../widgets/contextual_action_menu.dart';
import '../widgets/message_attachment_preview.dart';
import '../widgets/sent_media_strip.dart';
import '../widgets/sent_file_card.dart';
import '../widgets/temporary_countdown_capsule.dart';
import '../widgets/science/scientific_diagram.dart';
import '../widgets/chat_conversation_state.dart';
import '../widgets/transform_stretch_overscroll.dart';
import '../services/attachment_storage.dart';
import '../utils/attachment_preview_path.dart';
import '../utils/attachment_preview_lifecycle.dart';
import '../utils/file_picker_utils.dart';
import '../utils/system_pick_utils.dart';
import '../utils/provider_model_identity.dart';
import '../utils/text_manifest.dart';

import '../models/chat_event.dart';
import '../models/chat_message.dart';
import '../models/message_block.dart'
    show ErrorBlock, MessageBlock, ReasoningBlock, TextBlock, ToolCallBlock;
import '../models/tool_call.dart' show ToolCallData, ToolCallStatus;
import '../models/assistant.dart' show Assistant, AssistantSettings;
import '../services/chat_parameter_state.dart';
import '../services/app_log_service.dart';
import '../services/chat_adapter.dart';
import '../services/skill_tool_service.dart';
import '../services/assistant_tool_policy.dart';
import '../services/assistant_update_service.dart';
import '../services/capability_permissions.dart';
import '../providers/capability_permissions_provider.dart';
import '../providers/conversation_provider.dart';
import '../providers/temporary_conversation_settings_provider.dart';
import '../providers/chat_stream_provider.dart';
import '../providers/notification_provider.dart';
import '../services/notification_service.dart' show NotificationSource;
import '../providers/chat_manager_provider.dart';
import '../services/chat_stream_manager.dart'
    show ChatStreamManager, StreamResult;
import '../providers/provider_config.dart';
import '../providers/assistant_provider.dart'
    show
        assistantProvider,
        assistantInitialLoadProvider,
        resolveAssistantForSend,
        selectedAssistantIdProvider,
        selectedAssistantProvider;
import '../providers/text_provider.dart';
import '../widgets/llm/jumping_dots.dart';
import '../widgets/llm/process_row.dart';
import '../widgets/llm/tool_call_card.dart';
import '../widgets/file_manager_utils.dart' show sanitizeFileName;
import '../widgets/folder_picker_dialog.dart';
import 'files_page_shared.dart' show filesRefreshSignalProvider;
import 'chat/dialogs/message_save_destination_dialog.dart'
    show MessageSaveDestination, showMessageSaveDestinationDialog;
import 'message_search_page.dart';
import 'assistant_selection_page.dart'
    show
        ChatTabVisibility,
        ConversationRouteObserver,
        ConversationRouteObserverScope,
        RootRouteVisibilityScope,
        showAssistantFullEditDialog,
        showCreateAssistantDialog,
        showDeleteAssistantConfirmation;
import 'topic_selection_page.dart';
import 'assistant/built_in_prompt_selector.dart';
import 'home_page.dart' show AppPage, selectedPageProvider;
import 'provider_config_page.dart';

import 'chat/chat_types.dart';
import 'chat/chat_initial_scroll.dart';
import 'chat/utils/message_save_plan.dart';

export 'chat/utils/format_chat_error.dart' show formatChatErrorMessage;
import 'chat/utils/format_chat_error.dart' show formatErrorValueForDisplay;
import 'chat/widgets/message_action_row.dart';
import 'chat/widgets/reply_footnote.dart';
import 'chat/widgets/reasoning_section.dart';
import 'chat/widgets/turn_process.dart';
import 'chat/dialogs/error_detail_dialog.dart' show showDataDetailDialog;
import 'chat/dialogs/confirm_dialog.dart';
import 'chat/dialogs/image_preview_dialog.dart';
import 'chat/dialogs/file_info_dialog.dart';
import 'chat/dialogs/json_inspection_dialog.dart';
import 'chat/dialogs/audio_preview_dialog.dart';
import 'chat/dialogs/video_preview_dialog.dart';
import 'chat/composer/chat_composer_widget.dart';
import 'chat/dialogs/chat_account_override_dialog.dart';
import 'chat/chat_overlay_buttons.dart';

part 'chat_page_streaming.dart';
part 'chat_page_editing.dart';
part 'chat_page_messages.dart';
part 'chat_page_persistence.dart';
part 'chat_page_attachments.dart';
part 'chat_page_search.dart';
part 'chat_page_models.dart';
part 'chat_page_ui.dart';
part 'chat_page_sidebar.dart';
part 'chat_page_listeners.dart';
part 'chat_page_builders.dart';
part 'chat_page_bubbles.dart';

/// Scroll controller for the chat list that can swallow library-initiated
/// scrolls while a keyboard session is open.
///
/// flutter_chat_ui drives the same controller from its own debounced
/// keyboard handler (onKeyboardHeightChanged → controller.animateTo/jumpTo,
/// 100ms after the insets settle). That second scroll visibly fought the
/// page's own keyboard scroll — the user saw two scrolls per keyboard
/// open, the second one overshooting. While [swallowScrolls] is set the
/// library's calls become no-ops; the page's own scrolls go through
/// [ScrollPosition] directly (position.animateTo / position.jumpTo) and
/// are unaffected.
class _KeyboardAwareScrollController extends ScrollController {
  bool swallowScrolls = false;

  @override
  Future<void> animateTo(
    double to, {
    required Duration duration,
    required Curve curve,
  }) {
    if (swallowScrolls) return Future.value();
    return super.animateTo(to, duration: duration, curve: curve);
  }

  @override
  void jumpTo(double value) {
    if (swallowScrolls) return;
    super.jumpTo(value);
  }
}

class ChatPage extends ConsumerStatefulWidget {
  /// Optional search query to auto-activate search mode with.
  /// When provided, the page will open in search mode with the query
  /// pre-filled and matching text highlighted. Used by [MessageSearchPage].
  final String? initialSearchQuery;

  const ChatPage({
    super.key,
    this.initialSearchQuery,
    this.ensureTopic = false,
  });

  /// The main tab needs a real topic before the first draft can be entered.
  final bool ensureTopic;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

/// Combines the last persisted history with the in-memory history owned by an
/// active background stream. The live snapshot wins for an existing message,
/// while newly sent messages that have not reached persistence are appended.
List<ChatMessage> mergeStreamingHistory(
  List<ChatMessage> persisted,
  List<ChatMessage> live,
) {
  final merged = List<ChatMessage>.from(persisted);
  final indexById = <String, int>{};
  for (var i = 0; i < merged.length; i++) {
    indexById[merged[i].id] = i;
  }
  for (final message in live) {
    final index = indexById[message.id];
    if (index == null) {
      indexById[message.id] = merged.length;
      merged.add(message);
    } else {
      merged[index] = message;
    }
  }
  return merged;
}

class _ChatPageState extends ConsumerState<ChatPage>
    with WidgetsBindingObserver, RouteAware {
  // The keyed Chat child is replaced during the first history load. Keep its
  // web cache alive across those replacements. CrossCache starts an unawaited
  // IndexedDB open in its constructor, so it is shared for the app lifetime.
  static final CrossCache _webChatCrossCache = CrossCache();

  final _parameterEdits = ChatParameterEdits();
  SharedPreferences? _parameterPrefs;
  ({String conversationId, String messageId})? _pendingReplyRead;
  final Object _visibleConversationOwner = Object();
  late final VisibleChatConversationOwnersNotifier _visibleConversationOwners;
  String? _registeredVisibleConversationId;
  bool _visibleConversationSyncScheduled = false;
  bool _chatTabVisible = true;
  bool _rootRouteVisible = true;
  bool _routeCurrent = true;

  /// A widget test or early startup may not have received a lifecycle event
  /// yet. Treat that unknown state as resumed, matching the pre-merge chat
  /// visibility defaults; explicit background states still hide the chat.
  bool get _isAppLifecycleResumed {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  void _setVisibleConversation(String? conversationId) {
    if (_registeredVisibleConversationId == conversationId) return;
    _registeredVisibleConversationId = conversationId;
    _visibleConversationOwners.set(_visibleConversationOwner, conversationId);
  }

  void _syncVisibleConversationRegistration() {
    final isVisible = !_isDeactivated &&
        _chatTabVisible &&
        _rootRouteVisible &&
        _routeCurrent &&
        ref.read(selectedPageProvider) == AppPage.chat &&
        _isAppLifecycleResumed;
    final activeId = isVisible ? ref.read(activeConversationIdProvider) : null;
    final conversationId = activeId != null &&
            ref
                .read(conversationsProvider)
                .any((conversation) => conversation.id == activeId)
        ? activeId
        : null;
    final becameVisible = conversationId != null &&
        conversationId != _registeredVisibleConversationId;
    _setVisibleConversation(conversationId);
    if (becameVisible) {
      unawaited(ref
          .read(notificationInboxProvider.notifier)
          .removeTarget(NotificationSource.conversation, conversationId));
    }
  }

  void _scheduleVisibleConversationSync() {
    if (_visibleConversationSyncScheduled) return;
    _visibleConversationSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleConversationSyncScheduled = false;
      if (!mounted || _isDeactivated) {
        _registeredVisibleConversationId = null;
        if (_visibleConversationOwners.mounted) {
          _visibleConversationOwners.set(_visibleConversationOwner, null);
        }
        return;
      }
      _syncVisibleConversationRegistration();
    });
  }

  bool _replyAvailableInChat(
    Conversation conversation,
    String id,
    FinishingReply? finishing,
  ) {
    final saved = conversation.completedReplyId == id;
    if (!saved && finishing?.messageId != id) return false;
    // Attachments need page history. Text, reasoning and tool cards can
    // already be visible in live segments while persistence is pending.
    final displayed = _history.lastOrNull;
    if (saved && displayed?.id == id && displayed?.isStreaming == false) {
      return true;
    }
    final segments = _chatSegments[id];
    if (segments == null) return false;
    final reply = saved ? conversation.messages.last : null;
    if (reply != null && reply.attachments.isNotEmpty) return false;
    if (reply?.content.isNotEmpty ?? finishing!.hasText) {
      return segments.any((segment) => segment is TextSegment);
    }
    return segments.any(
      (segment) => segment is ReasoningSegment || segment is ToolCallSegment,
    );
  }

  // Observe the nested route separately so modal transitions don't rebuild
  // the whole chat. A final reply can be visible before the save future ends.
  Widget _buildReplyReadProbe(BuildContext context) {
    final pending = _pendingReplyRead;
    if (pending != null && ModalRoute.isCurrentOf(context) == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final shell = _shellKey.currentState;
        if (!context.mounted ||
            _assistantPreviewVisible ||
            (shell != null && shell.hasDrawer && shell.isDrawerOpen) ||
            _pendingReplyRead != pending ||
            ModalRoute.isCurrentOf(context) != true ||
            !ChatTabVisibility.of(context) ||
            !RootRouteVisibilityScope.of(context) ||
            ref.read(activeConversationIdProvider) != pending.conversationId) {
          return;
        }
        _pendingReplyRead = null;
        final finishing = ref.read(
          finishingReplyProvider(pending.conversationId),
        );
        if (finishing?.messageId == pending.messageId) {
          finishing!.acknowledge();
        }
        ref.read(conversationsProvider.notifier).markReplyRead(
              pending.conversationId,
              messageId: pending.messageId,
            );
      });
    }
    return const SizedBox.shrink();
  }

  InMemoryChatController? _controller;
  late final User _currentUser;
  late final User _aiUser;
  final List<ChatMessage> _history = [];

  /// The message bubble can rebuild once per stream publication. Reuse an
  /// O(1) tail lookup for the active reply; older history keeps its existing
  /// first-match behavior.
  ChatMessage? _historyMessageById(String id) {
    final last = _history.lastOrNull;
    if (last?.id == id) return last;
    return _history.where((message) => message.id == id).firstOrNull;
  }

  /// Shortcut to the app-level [ChatAdapter] managed by [ChatStreamManager].
  /// The manager owns the adapter lifecycle, not the page.
  ChatAdapter get _adapter => ref.read(chatStreamManagerProvider).adapter;
  int _selectedModelIndex = 0;
  String? _nextRequestAccountId;
  String? _nextRequestAccountName;
  String? _nextRequestAccountConversationId;
  (String, String, String)? _nextRequestAccountModelIdentity;

  /// Saved model display name order for drag-sort persistence.
  List<String>? _savedModelOrder;

  /// Saved model identities preserve row order when display names repeat.
  List<String>? _savedModelIdentityOrder;

  /// Tracks streaming state locally so dispose() can check it without
  /// calling ref.read() (which throws after the widget is marked disposed).
  bool _isStreamingActive = false;

  /// A parent may be temporarily removed while its child composer saves a
  /// draft from dispose(). Riverpod listeners can run during that unmount,
  /// after this element is deactivated but before its subscription is closed.
  bool _isDeactivated = false;

  /// Synchronous guard: set of conversation IDs that are currently in the
  /// async gap between passing the streaming guard in _onMessageSend and
  /// the synchronous _streams insertion in ChatStreamManager.startStreaming.
  /// Prevents double-send when the user rapidly presses Enter twice.
  final Set<String> _pendingSendConvIds = {};
  // Only defer navigation until the manager registers this send. Background
  // generation continues after navigation and must never hold this gate.
  Completer<void>? _savingUserMessage;

  // A history change can outlive a switch away and back, particularly
  // during attachment rollback. Keep writes locked by topic until completion,
  // but only defer loading while mutating the original view.
  final Map<String?, int> _historyLocks = {};
  bool get _isModifyingHistory =>
      _historyLocks.containsKey(ref.read(activeConversationIdProvider));
  bool get _isModifyingCurrentView =>
      _historyLocks[ref.read(activeConversationIdProvider)] ==
      _conversationLoadGeneration;

  void _releasePendingSend(String? convId) {
    // Countdown persistence can outlast the final streaming frame. Refresh
    // the send button even if the user has already typed the next draft.
    if (convId != null &&
        _pendingSendConvIds.remove(convId) &&
        mounted &&
        ref.read(activeConversationIdProvider) == convId) {
      setState(() {});
    }
  }

  void _releaseHistoryLock(String? id) {
    final generation = _historyLocks.remove(id);
    if (!mounted || ref.read(activeConversationIdProvider) != id) return;
    setState(() {
      if (generation != _conversationLoadGeneration) _reloadAfterLoading = true;
    });
    _scheduleReloadAfterBlockingOperation();
  }

  final Map<String, List<String>> _reasoningContents = {};

  /// Tracks whether reasoning has completed for a given message.
  /// Set to true when the first [TextEvent] arrives after at least one
  /// [ReasoningEvent] has been received for the same message.
  /// Used to determine the reasoning button label during streaming:
  /// - false + streaming = "推理中" (reasoning still in progress)
  /// - true + streaming = "推理过程" (reasoning done, text being streamed)
  final Map<String, bool> _isReasoningCompletedForMsg = {};

  /// Message IDs whose streaming placeholder has already been converted to a
  /// normal text message by the live text-section listener.
  final Set<String> _convertedStreamingPlaceholderIds = {};

  /// 是否展开"上下文已压缩"banner 的摘要预览。
  bool _showCompactionSummary = false;

  /// Tracks message IDs for which _buildFinalSegments has already run.
  /// Prevents _rebuildLiveSegments from overwriting finalized non-streaming
  /// segments with live streaming=true data, even if a late-arriving
  /// listener fires.
  final Set<String> _finalizedMessages = {};

  final Map<String, List<MessageSegment>> _chatSegments = {};

  /// Widget trees for sealed streaming text sections. Reusing the exact
  /// widget instance lets unchanged Markdown sections keep their parsed tree
  /// while the final section continues to grow.
  final Map<String, _CachedStreamingMarkdown> _streamingMarkdownCache = {};
  final Map<String, _StreamingSearchOccurrenceCount>
      _streamingSearchOccurrenceCache = {};
  final Map<String, LiveMarkdownPreview> _liveMarkdownSearchPreviews = {};
  final Map<String, int> _liveMarkdownAppendCounts = {};
  final Map<String, List<String>> _livePlainTextFragments = {};
  final Map<String, String> _legacyFullReplySnapshots = {};
  final Map<String, int> _legacyFullReplySequences = {};
  final Map<String, int> _legacyFullReplyGenerations = {};

  String? _streamingMsgId;
  final Object _streamPageOwner = Object();
  ChatStreamManager? _attachedStreamManager;
  String? _attachedStreamConvId;
  String? _attachedStreamMsgId;

  /// 防止快速连点保存按钮时弹出多个保存面板。
  bool _isSavingMarkdown = false;
  final TextEditingController _saveMarkdownFileNameController =
      TextEditingController();

  // ── Auto-scroll / scroll-to-bottom state ──
  final _readingSelections = <ReadingSelectionStarted>{};

  /// Whether auto-scrolling is enabled. Initially false — user must click
  /// the scroll-to-bottom button to enable it. Disabled when user scrolls up.
  bool _autoScrollEnabled = false;

  // As in dsh-Go, leave the current turn open until the next send when
  // someone is reading it during completion.
  String? _keptOpenTurnId;
  String? _settlingTurnId;

  /// Scroll controller for the chat message list.
  late _KeyboardAwareScrollController _chatScrollController;

  /// Tracks whether the soft keyboard was visible in the previous metrics
  /// change, so [didChangeMetrics] can detect show/hide transitions for
  /// the keyboard scroll session. The keyboard-dismiss overlay BUTTON's
  /// own visibility is tracked by [ChatOverlayButtons] — this flag only
  /// drives the session, never the UI (a setState here would rebuild the
  /// whole message list on every keyboard transition).
  bool _wasKeyboardVisible = false;

  /// Bumped by the [ScrollMetricsNotification] handler (every frame any
  /// scroll metric moves, viewport-only changes included). [ChatOverlayButtons]
  /// listens to it to recompute its button visibility from the CURRENT
  /// metrics; without it, viewport-only changes (keyboard, composer
  /// growth) would leave the button stale, and recomputing here would
  /// mean a page-level setState (a full message-list rebuild) per flip.
  final ValueNotifier<int> _overlayMetricsTick = ValueNotifier(0);

  /// Whether the chat list is currently being positioned so the top of the
  /// last user message is at the top of the viewport after a conversation
  /// load. While true, the message list is hidden (offstage) so the
  /// positioning pass is never visible to the user.
  bool _pendingInitialScrollAdjustment = false;

  /// Keeps the first chat entry visibly loading until history has been
  /// restored and its initial positioning pass is ready to reveal the list.
  bool _isInitialChatLoadPending = true;
  String? _archivedSearchId;
  String? _lastCheckedAssistant;
  int _assistantCheckGeneration = 0;
  bool get _viewingArchive =>
      _archivedSearchId != null &&
      _archivedSearchId == ref.read(activeConversationIdProvider);
  // The keyboard can move the same transcript between two layout branches.
  // Preserve the mounted list and its scroll position across the transition.
  final _transcriptKey = GlobalKey();
  final _composerStateKey = GlobalKey();
  bool _initialMessageLoadFailed = false;

  /// ID of the conversation whose messages are currently shown in
  /// [_history]. Used to distinguish entry/conversation switches (which
  /// reposition to the last user message) from same-conversation reloads
  /// (which keep the built-in jump-to-bottom behavior).
  String? _loadedConversationId;

  /// Frame counter for the initial positioning pass — guards against
  /// pathological layouts looping forever.
  int _initialAdjustStepsTaken = 0;

  /// Whether the next frame of the initial positioning pass is already
  /// scheduled, so the pass advances at most one step per frame.
  bool _initialAdjustStepScheduled = false;

  /// Consecutive frames the pass has been chasing a growing bottom
  /// (maxScrollExtent still moving); capped by the pass so a fast
  /// background stream cannot keep the list hidden indefinitely.
  int _initialAdjustChaseFrames = 0;

  /// Distance from the bottom within which the list counts as "at the
  /// bottom": auto-scroll stays engaged. Shared with the overlay buttons'
  /// visibility via [ChatOverlayButtons.atBottomWindowPx] (single source).
  static const double _atBottomWindowPx = ChatOverlayButtons.atBottomWindowPx;

  /// True between the keyboard appearing and its dismissal. Used to keep
  /// the content-growth follow ([_followContentGrowth]) inert during the
  /// session — its instant jump would otherwise move the list while the
  /// keyboard is up.
  bool _keyboardFollowUpPending = false;

  /// True while the user is touching/dragging the chat list. Used by the
  /// content-growth follow ([_followContentGrowth]) to keep it from
  /// fighting a finger scroll (the keyboard bottom-pinning that originally
  /// introduced this flag was reverted).
  bool _userIsDragging = false;

  /// Last OBSERVED content extent (maxScrollExtent + viewportDimension —
  /// the list's total content height) from [_followContentGrowth] metrics
  /// notifications. The metrics notification fires for every metric change
  /// (pixels during ordinary scrolls, and maxScrollExtent when the viewport
  /// shrinks too), so the follow only acts when the observed content extent
  /// strictly grows — i.e. the content grew or the sliver corrected its
  /// extent estimate. A pure pixel change (a user scroll, even one stopping
  /// within the at-bottom window) or a viewport-only change (composer
  /// growing, window resize) never re-pins; a content shrink re-arms the
  /// gate for the next growth. Reset when the list is replaced (conversation
  /// switch, view clear) — the extent belongs to the previous list.
  double? _lastFollowContentExtent;

  /// True when content grew and its follow has not landed yet. If the growth
  /// arrives during a non-user scroll animation, later metrics only report
  /// pixels, so this flag carries the consumed request to the idle frame.
  bool _pendingContentGrowthFollow = false;

  /// Ensures pending growth checks run at most once per frame while a scroll
  /// animation is active.
  bool _contentGrowthFollowRetryScheduled = false;
  bool _isSearching = false;
  SearchMode _searchMode = SearchMode.current;
  String _searchQuery = '';
  final List<SearchMatch> _searchMatches = [];
  final Map<String, int> _searchMatchFirstIndexByMessageId = {};
  int _currentMatchIndex = 0;
  final TextEditingController _searchTextController = TextEditingController();
  final Map<String, GlobalKey> _messageKeys = {};
  final Map<String, Map<int, GlobalKey>> _jumpMarkdownKeys = {};
  String? _jumpTargetMessageId;
  String? _jumpPanelSelectedConversationId;
  String? _jumpPanelSelectedMessageId;
  String? _jumpPanelSelectedHeadingKey;
  Rect? _jumpTargetBlockRect;
  bool _jumpTargetBlockVisible = false;
  ui.Image? _jumpViewportSnapshot;
  bool _jumpViewportSnapshotVisible = true;
  final GlobalKey _chatContentStackKey = GlobalKey();
  final GlobalKey<_ChatSidebarState> _compactSidebarKey = GlobalKey();
  Timer? _jumpBlockClearTimer;
  final ValueNotifier<int> _streamingBubbleRevision = ValueNotifier(0);

  /// In-flight search navigation (may be loading older paginated messages).
  /// Serializes rapid up/down taps so a newer tap waits for the previous
  /// one's loads instead of racing them (load-more refuses concurrent runs).
  Future<void>? _pendingSearchScroll;

  final _shellKey = GlobalKey<ScaffoldState>();
  HomeNavigationModalController? _drawerNavigationController;
  bool _assistantPreviewVisible = false;
  final _compactSidebarShowsNames = ValueNotifier(false);
  bool? _lastCompactSidebarLayout;
  bool _sidebarVisible = true;
  int _switchRequest = 0;

  bool _developerMode = false;
  final Map<String, bool> _lastTemporaryModeByConversation = {};
  final Map<String, bool> _expandedErrors = {};

  // ── Edit mode state ──
  /// When set, the composer enters edit mode for this message.
  String? _editingMessageId;

  /// The text of the message being edited.
  String? _editingMessageText;

  /// The original attachments of the message being edited.
  List<Attachment>? _editingMessageAttachments;
  List<String> _editingReferencedSkillIds = const [];
  List<InlineMessageReference> _editingInlineReferences = const [];
  Map<String, String> _editingReferencedSkillNames = const {};
  Map<String, String> _editingManualSkillContentSnapshots = const {};
  List<String> _editingReferencedToolNames = const [];

  /// Whether the composer should arm the "editing will delete all messages
  /// below" warning when entering edit mode. True when the edited message
  /// has newer messages below it; the warning itself (its reveal timing
  /// and auto-hide) is owned by the composer, which shows it in the edit
  /// capsule's row.
  bool _showEditWarningOnEntry = false;

  /// Bumped on every explicit edit entry so the composer can re-arm the
  /// warning even when the same message is edited again (the editingMessageId
  /// alone wouldn't change on a same-message re-entry).
  int _editWarningArmCount = 0;

  // ── Infinite Scroll / Lazy Load pagination state ──
  /// Number of messages to load per page.
  static const int _pageSize = 20;

  /// Index in [_history] pointing to the first message that is loaded into
  /// the chat controller. All messages from [_loadedUpToIndex] to the end of
  /// [_history] are visible. When [_loadedUpToIndex] is 0, all messages are
  /// already loaded.
  int _loadedUpToIndex = 0;

  /// Whether a pagination load is currently in progress.
  bool _isLoadingMore = false;

  /// True once the user has reached the top of the list while no older
  /// messages remain — shows the "没有更多内容了" hint above the first
  /// message. Reset when the conversation view is cleared or reloaded.
  bool _hasReachedTopWithoutMore = false;

  /// Bumped when a pagination load starts. The load's `finally` only clears
  /// [_isLoadingMore] if its captured generation is still current — a stale
  /// load that outlived a conversation switch (its 500ms minimum-display
  /// delay is still pending) must not clear the flag of a load that started
  /// in the new conversation.
  int _loadMoreGeneration = 0;

  /// Minimum display duration of the top load-more indicator. The spinner
  /// must stay up for at least this long even when the page loads
  /// instantly, otherwise it flashes for a single frame.
  static const Duration _loadMoreMinDisplayDuration = Duration(
    milliseconds: 500,
  );

  /// Guards against concurrent calls to [_loadConversationMessages].
  /// Prevents race conditions where message loading is triggered from
  /// multiple sources (init, provider listeners) simultaneously, which
  /// could dispose the chat controller mid-use and cause null errors.
  bool _isLoadingMessages = false;
  Completer<void>? _messageLoadCompleter;

  /// Requests one fresh load after the current load finishes. This prevents a
  /// completion or conversation switch during an async load from being lost
  /// to the in-flight guard.
  bool _reloadAfterLoading = false;

  /// Invalidates a load when the active conversation changes while it is
  /// awaiting persistence/logging/controller work.
  int _conversationLoadGeneration = 0;

  /// Whether there are more older messages to load.
  bool get _hasMoreMessages => _loadedUpToIndex > 0;

  @override
  void initState() {
    super.initState();
    _temporaryConversationNotifier = ref.read(conversationsProvider.notifier);
    _visibleConversationOwners =
        ref.read(visibleChatConversationOwnersProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    _currentUser = User(id: 'user1', name: 'You');
    _aiUser = User(id: 'ai1', name: 'Stroom');
    _controller = InMemoryChatController();
    _chatScrollController = _KeyboardAwareScrollController();
    _chatScrollController.addListener(_onChatScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
    // If initialSearchQuery is provided, activate search mode after init
    if (widget.initialSearchQuery != null &&
        widget.initialSearchQuery!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _searchTextController.text = widget.initialSearchQuery!;
        _isSearching = true;
        _performSearch(widget.initialSearchQuery!);
      });
    }
  }

  @override
  void deactivate() {
    _isDeactivated = true;
    _scheduleVisibleConversationSync();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _isDeactivated = false;
    _scheduleVisibleConversationSync();
  }

  @override
  void dispose() {
    _drawerNavigationController?.unregister(this);
    _drawerNavigationController = null;
    _compactSidebarShowsNames.dispose();
    _jumpBlockClearTimer?.cancel();
    _jumpViewportSnapshot?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (_visibilityRoute != null) {
      _visibilityRouteObserver?.unsubscribe(this);
    }
    final departingConversationId = _trackedTemporaryConversationId;
    if (departingConversationId != null &&
        _trackedTemporaryConversationVisible == true) {
      unawaited(
        _temporaryConversationNotifier?.setTemporaryConversationVisible(
          departingConversationId,
          false,
        ),
      );
    }
    // 使进行中的加载失效：卡在 0.5 秒最少显示延迟里的加载在延迟结束后
    // 不得再向已 dispose 的控制器插入消息。
    _loadMoreGeneration++;
    // The ChatStreamManager owns the adapter lifecycle. We do NOT cancel
    // or dispose it here — if streaming is active, it continues in the
    // background and saves results when complete. The adapter is cleaned
    // up when the manager is disposed (app lifecycle).
    _controller?.dispose();
    _searchTextController.dispose();
    _saveMarkdownFileNameController.dispose();
    _chatScrollController.removeListener(_onChatScroll);
    _chatScrollController.dispose();
    _overlayMetricsTick.dispose();
    _streamingBubbleRevision.dispose();
    _detachStreamPage(clearIfCompleted: true);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!mounted) return;
    // Read the inset from the VIEW, not the inherited MediaQuery: the
    // page sits inside HomePage's Scaffold, which strips
    // viewInsets.bottom from the body's MediaQuery (resizeToAvoidBottom-
    // Inset consumes it), so MediaQuery would always report 0 here and
    // the whole keyboard session would never run on device. The view is
    // fresh even inside this callback.
    final bottomInset = _currentKeyboardInset();
    final isNowVisible =
        bottomInset > ChatOverlayButtons.keyboardVisibleThreshold;
    // While the initial positioning pass runs the list is hidden; keyboard /
    // viewport changes must not fight the pass. Still track the keyboard
    // visibility flag so the post-pass close transition is not missed.
    if (_pendingInitialScrollAdjustment) {
      _wasKeyboardVisible = isNowVisible;
      return;
    }
    // The page stays mounted (IndexedStack keep-alive) while other main
    // pages are shown. Keyboard insets are app-global, so a keyboard that
    // opens on another tab must not hijack the chat scroll session (it would
    // scroll the hidden list to the bottom and corrupt the saved reading
    // position). Only the closing transition is still honored while hidden,
    // so switching away mid-keyboard still restores the reading spot.
    if (!Visibility.of(context) && isNowVisible && !_wasKeyboardVisible) {
      return;
    }

    if (isNowVisible && !_wasKeyboardVisible) {
      // Keyboard just appeared — start the keyboard session. The list is
      // NOT scrolled (the user asked for no keyboard scroll at all): it
      // stays where it is; the Scaffold shrinks the viewport around it.
      // The library's own debounced keyboard scroll is swallowed for the
      // session so it cannot move the list either.
      _keyboardFollowUpPending = true;
      _chatScrollController.swallowScrolls = true;
    } else if (!isNowVisible && _wasKeyboardVisible) {
      // Keyboard just disappeared — end the keyboard session. The list is
      // not moved on dismiss.
      _restoreScrollPositionAfterKeyboard();
    }
    // NO setState here — and no post-frame button recompute. The
    // keyboard-dismiss overlay button tracks the keyboard itself
    // ([ChatOverlayButtons] is a WidgetsBindingObserver), and the scroll-
    // to-bottom button recomputes itself from the current metrics on the
    // same triggers. A page-level setState on the keyboard transition
    // rebuilt the whole chat page — and with it every visible markdown
    // message (MarkdownWidget re-parses the markdown on any rebuild) —
    // which dropped frames during the keyboard open/close animation.
    // The session flags above drive the scroll behavior only.
    _wasKeyboardVisible = isNowVisible;
  }

  bool _appIsResumed = true;
  String? _trackedTemporaryConversationId;
  bool? _trackedTemporaryConversationVisible;
  ConversationsNotifier? _temporaryConversationNotifier;
  ModalRoute<dynamic>? _visibilityRoute;
  ConversationRouteObserver? _visibilityRouteObserver;
  bool _routeIsVisible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final routeObserver = ConversationRouteObserverScope.of(context);
    if (!identical(route, _visibilityRoute) ||
        !identical(routeObserver, _visibilityRouteObserver)) {
      if (_visibilityRoute != null) {
        _visibilityRouteObserver?.unsubscribe(this);
      }
      _visibilityRoute = route;
      _visibilityRouteObserver = routeObserver;
      _routeIsVisible = route?.isCurrent ?? true;
      if (route != null) routeObserver.subscribe(this, route);
    }
    final visible = ChatTabVisibility.of(context);
    // Reordering in Settings only writes preferences. The retained Chat
    // route receives no provider update when just the order changes.
    if (visible && !_chatTabVisible) unawaited(_reloadModelOrder());
    _chatTabVisible = visible;
    _rootRouteVisible = RootRouteVisibilityScope.of(context);
    _routeCurrent = ModalRoute.isCurrentOf(context) == true;
    _scheduleVisibleConversationSync();
  }

  @override
  void didPushNext() => _setChatRouteVisibility(false);

  @override
  void didPopNext() => _setChatRouteVisibility(true);

  void _setChatRouteVisibility(bool visible) {
    if (_routeIsVisible == visible) return;
    _routeIsVisible = visible;
    final activeId = ref.read(activeConversationIdProvider);
    if (activeId != null) {
      unawaited(
        _temporaryConversationNotifier?.setTemporaryConversationVisible(
          activeId,
          visible &&
              _appIsResumed &&
              _chatTabVisible &&
              RootRouteVisibilityScope.of(context),
        ),
      );
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _setVisibleConversation(null);
    } else {
      _scheduleVisibleConversationSync();
    }
    if (state == AppLifecycleState.inactive) return;
    final resumed = state == AppLifecycleState.resumed;
    if (_appIsResumed == resumed) return;
    _appIsResumed = resumed;
    final visible = resumed &&
        _routeIsVisible &&
        ChatTabVisibility.of(context) &&
        RootRouteVisibilityScope.of(context);
    final activeId = ref.read(activeConversationIdProvider);
    final previousId = _trackedTemporaryConversationId;
    _trackedTemporaryConversationId = activeId;
    _trackedTemporaryConversationVisible = visible;
    final notifier = _temporaryConversationNotifier;
    if (previousId != null && previousId != activeId) {
      unawaited(notifier?.setTemporaryConversationVisible(previousId, false));
    }
    if (activeId != null) {
      unawaited(notifier?.setTemporaryConversationVisible(activeId, visible));
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final activeId = ref.watch(activeConversationIdProvider);
    final conversations = ref.watch(conversationsProvider);
    _chatTabVisible = ChatTabVisibility.of(context);
    _rootRouteVisible = RootRouteVisibilityScope.of(context);
    _routeCurrent = ModalRoute.isCurrentOf(context) == true;
    final isChatVisible = _routeIsVisible &&
        _chatTabVisible &&
        _rootRouteVisible &&
        _routeCurrent &&
        _appIsResumed &&
        _isAppLifecycleResumed;
    _scheduleVisibleConversationSync();
    ref.listen(activeConversationIdProvider, (previous, next) {
      _syncVisibleConversationRegistration();
    });
    ref.listen(selectedPageProvider, (previous, next) {
      if (next != AppPage.chat) {
        _setVisibleConversation(null);
      } else {
        _scheduleVisibleConversationSync();
      }
    });
    if (activeId != _trackedTemporaryConversationId ||
        isChatVisible != _trackedTemporaryConversationVisible) {
      final previousId = _trackedTemporaryConversationId;
      _trackedTemporaryConversationId = activeId;
      _trackedTemporaryConversationVisible = isChatVisible;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final notifier = ref.read(conversationsProvider.notifier);
        if (previousId != null && previousId != activeId) {
          unawaited(
            notifier.setTemporaryConversationVisible(previousId, false),
          );
        }
        if (activeId != null) {
          unawaited(
            notifier.setTemporaryConversationVisible(activeId, isChatVisible),
          );
        }
      });
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final streamingConvs = ref.watch(streamingConversationsProvider);
    final isStreaming = activeId != null && streamingConvs.contains(activeId);
    final streamingMsgId =
        activeId != null ? ref.watch(streamingMsgIdProvider(activeId)) : null;

    // ── Streaming listeners (per-conversation via family providers) ──
    // Each listener watches its conversation's family instance. When the
    // user switches conversations, build() re-executes and the listeners
    // automatically re-register on the new conversation's families.
    // No _isStreamingForCurrentConv guard needed — families prevent cross-contamination.
    if (activeId != null) {
      _registerStreamingListeners(activeId);
    }
    // Detect background stream completion: when the current conversation
    // leaves the streaming set, the stream is done — run cleanup + reload
    // the finalized message from DB. This covers the re-entry case where
    // the original _startStreaming future belongs to a disposed page
    // instance and never runs its post-stream code here.
    _registerStreamingCompletionListener();
    // Reactively load messages when the active conversation changes.
    _registerActiveConversationListener();
    // Reactively load messages when conversations data finishes loading.
    _registerConversationsListener();
    // Re-configure adapter when provider entries change.
    _registerProviderEntriesListener();
    // Re-run the model restore chain when the assistant list finishes
    // loading (rules: assistant default / first model fallback).
    _registerAssistantListener();

    final adapterConfigured = _adapter.isConfigured;
    final controller = _controller;

    // Get conversation title
    String title = AppLocalizations.of(context)!.conversationNew;
    String currentDraftText = '';
    List<Attachment> currentDraftAttachments = const [];
    Conversation? currentConversation;
    if (activeId != null) {
      final conv = conversations.where((c) => c.id == activeId).firstOrNull;
      if (conv != null) {
        if (conv.title.isNotEmpty) title = conv.title;
        currentDraftText = conv.draftText;
        currentDraftAttachments = conv.draftAttachments;
        currentConversation = conv;
      }
    }
    final assistant = resolveAssistantForSend(
      conversationAssistantId: currentConversation?.assistantId,
      sessionAssistant: ref.watch(selectedAssistantProvider),
      assistants: ref.watch(assistantProvider),
    );
    // The saved ID can arrive before its record during journal replay.
    // Wait for the authoritative assistant and draft before mounting the
    // composer: an unchanged ID does not trigger a second draft restore.
    if (widget.ensureTopic &&
        (ref.watch(conversationsInitialLoadProvider).isLoading ||
            ref.watch(assistantInitialLoadProvider).isLoading)) {
      return isChatVisible
          ? const Center(child: CircularProgressIndicator())
          : const SizedBox.shrink();
    }
    final binding = currentConversation?.assistantId;
    final missingAssistant =
        binding != null && binding.isNotEmpty && binding != assistant?.id;
    // Global search can deliberately open a saved transcript after the
    // original assistant was deleted. Never use a fallback prompt in it.
    if (_archivedSearchId != activeId || !missingAssistant) {
      _archivedSearchId = null;
    }
    final viewingArchive = _viewingArchive;
    if (widget.ensureTopic &&
        currentConversation != null &&
        !missingAssistant &&
        assistant != null &&
        (binding == null ||
            ref.read(selectedAssistantIdProvider) != assistant.id) &&
        isChatVisible &&
        ModalRoute.isCurrentOf(context) == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_canRestoreTopic ||
            ref.read(activeConversationIdProvider) != activeId) return;
        // A restored temporary topic may expire before any explicit switch.
        // Keep its assistant selected so the replacement stays in context.
        ref.read(selectedAssistantIdProvider.notifier).state = assistant.id;
        if (binding == null) {
          ref
              .read(conversationsProvider.notifier)
              .selectConversation(activeId!, bindIfUnassigned: assistant.id);
        }
      });
    }
    if (widget.ensureTopic &&
        !viewingArchive &&
        (currentConversation == null || missingAssistant)) {
      // History can temporarily clear the active ID while a deletion is
      // pending. Leave it alone until this tab and route are both visible.
      // A deleted assistant's transcript must never inherit another prompt.
      if (!isChatVisible) return const SizedBox.shrink();
      if (ModalRoute.isCurrentOf(context) == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              !_canRestoreTopic ||
              ref.read(activeConversationIdProvider) != activeId) {
            return;
          }
          if (assistant != null) {
            _switchAssistant(assistant, automatic: true);
          } else {
            _newTopic(null);
          }
        });
      }
      return const Center(child: CircularProgressIndicator());
    }
    if (widget.ensureTopic &&
        !viewingArchive &&
        assistant != null &&
        ref.watch(assistantInitialLoadProvider).hasValue &&
        isChatVisible &&
        ModalRoute.isCurrentOf(context) == true &&
        _lastCheckedAssistant != assistant.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_canRestoreTopic ||
            _lastCheckedAssistant == assistant.id ||
            ref.read(activeConversationIdProvider) != activeId) return;
        _lastCheckedAssistant = assistant.id;
        // A → B → A can leave two requests for the same assistant in flight.
        final generation = ++_assistantCheckGeneration;
        unawaited(
          AssistantEntryUpdate(
            context,
            ref,
            stillSelected: () =>
                generation == _assistantCheckGeneration && _canRestoreTopic,
            onDeferred: () {
              // A covered chat cannot prompt for a newly discovered update.
              // Let the next visible build retry unless we've switched away.
              if (mounted && generation == _assistantCheckGeneration) {
                _lastCheckedAssistant = null;
              }
            },
          ).check(assistant),
        );
      });
    }
    final scheme = Theme.of(context).colorScheme;
    final canvas = scheme.brightness == Brightness.light
        ? Color.alphaBlend(
            scheme.onSurface.withValues(alpha: .025),
            scheme.surfaceContainerLowest,
          )
        : scheme.surface;

    Widget buildPageLayout(
      bool shortKeyboardViewport, {
      required bool scrollConstrainedChrome,
      double? headerLimit,
    }) {
      final headerChildren = <Widget>[
        // ── Top bar ──
        RepaintBoundary(
          key: const ValueKey('chat-page-topbar'),
          child: Builder(
            builder: (ctx) {
              final desktop = !Scaffold.hasDrawer(ctx);
              return _buildTopBar(
                desktop: desktop,
                title: title,
                conversation: currentConversation,
                assistant: assistant,
                showAssistant: !shortKeyboardViewport && !viewingArchive,
              );
            },
          ),
        ),
        // ── Search bar ──
        if (_isSearching) _buildSearchBar(),
        // ── Unconfigured banner ──
        if (!adapterConfigured) _buildUnconfiguredBanner(),
        // ── 上下文已压缩 banner（可展开查看摘要） ──
        if (activeId != null) _buildCompactionBanner(activeId),
      ];
      final chatContent = Visibility(
        key: _transcriptKey,
        visible: !(shortKeyboardViewport && _editingMessageId != null),
        maintainState: true,
        child: SizedBox(
          height: shortKeyboardViewport && _editingMessageId != null ? 0 : null,
          child: controller == null
              ? TickerMode(
                  enabled:
                      TickerMode.of(context) && ChatTabVisibility.of(context),
                  child: const ChatConversationStateView(
                    state: ChatConversationState.loading,
                  ),
                )
              : Stack(
                  // The offstage transcript otherwise reports zero width while
                  // positioning, collapsing the loading overlay with it.
                  fit: StackFit.expand,
                  children: [
                    Visibility(
                      // While the initial positioning pass runs the list is
                      // kept mounted and laid out (message positions are
                      // measured from render boxes) but hidden, so the
                      // pass itself is never visible to the user.
                      visible: !_pendingInitialScrollAdjustment,
                      maintainState: true,
                      // The message list is part of the composer's tap
                      // region group ([chatComposerTapRegionGroupId]): with
                      // the app-wide tap-outside blur, touching the list to
                      // scroll while composing must NOT unfocus the
                      // composer — the keyboard stays up while the user
                      // reads/scrolls (dismissed via the keyboard's own
                      // close key or the page's keyboard-dismiss button).
                      child: TextFieldTapRegion(
                        groupId: chatComposerTapRegionGroupId,
                        child: RepaintBoundary(
                          key: _chatContentStackKey,
                          child: Stack(
                            children: [
                              _buildChatWidget(
                                canvas: canvas,
                                isDark: isDark,
                                isStreaming: isStreaming,
                                streamingMsgId: streamingMsgId,
                                activeId: activeId,
                                controller: controller,
                              ),
                              // ── Overlay buttons (scroll-to-bottom +
                              // keyboard-dismiss) ──
                              // A self-contained widget: it owns BOTH
                              // buttons' visibility state (keyboard state
                              // via its own WidgetsBindingObserver reading
                              // the view insets; scroll-button state
                              // recomputed from the current list metrics).
                              // Keyboard transitions and at-bottom flips
                              // therefore rebuild ONLY this small overlay
                              // — never the message list (whose markdown
                              // messages re-parse on every rebuild, which
                              // dropped frames during the keyboard
                              // animation).
                              Positioned.fill(
                                child: ChatOverlayButtons(
                                  scrollController: _chatScrollController,
                                  metricsTick: _overlayMetricsTick,
                                  isDark: isDark,
                                  onScrollToBottomTap: _onScrollToBottomTap,
                                  onKeyboardDismissTap: () =>
                                      FocusScope.of(context).unfocus(),
                                ),
                              ),
                              if (_jumpTargetBlockRect case final rect?)
                                Positioned.fromRect(
                                  key: const ValueKey(
                                    'chat-jump-target-highlight',
                                  ),
                                  rect: rect,
                                  child: IgnorePointer(
                                    child: AnimatedOpacity(
                                      duration: MediaQuery.disableAnimationsOf(
                                        context,
                                      )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      curve: Curves.easeOut,
                                      opacity: _jumpTargetBlockVisible ? 1 : 0,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: .12),
                                          border: Border.all(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            width: 1.5,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_jumpViewportSnapshot case final snapshot?)
                                Positioned.fill(
                                  key: const ValueKey(
                                    'chat-jump-seek-viewport-freeze',
                                  ),
                                  child: IgnorePointer(
                                    child: AnimatedOpacity(
                                      key: ObjectKey(snapshot),
                                      onEnd: () {
                                        if (!_jumpViewportSnapshotVisible) {
                                          _releaseJumpSnapshot(snapshot);
                                        }
                                      },
                                      duration: MediaQuery.disableAnimationsOf(
                                        context,
                                      )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      curve: Curves.easeOutCubic,
                                      opacity:
                                          _jumpViewportSnapshotVisible ? 1 : 0,
                                      child: RawImage(
                                        image: snapshot,
                                        fit: BoxFit.fill,
                                        filterQuality: FilterQuality.low,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_isInitialChatLoadPending ||
                        _pendingInitialScrollAdjustment)
                      Positioned.fill(
                        child: ColoredBox(
                          color: canvas,
                          child: TickerMode(
                            enabled: TickerMode.of(context) &&
                                ChatTabVisibility.of(context),
                            child: const ChatConversationStateView(
                              state: ChatConversationState.loading,
                            ),
                          ),
                        ),
                      )
                    else if (_initialMessageLoadFailed && _history.isEmpty)
                      Positioned.fill(
                        child: ColoredBox(
                          color: canvas,
                          child: ChatConversationStateView(
                            state: ChatConversationState.loadFailed,
                            onRetry: _retryConversationLoad,
                          ),
                        ),
                      )
                    else if (_history.isEmpty && !isStreaming)
                      Positioned.fill(
                        child: ColoredBox(
                          color: canvas,
                          child: ChatConversationStateView(
                            state: currentConversation == null
                                ? ChatConversationState.noConversation
                                : ChatConversationState.empty,
                            assistantEmoji: currentConversation == null
                                ? null
                                : assistant?.emoji,
                            assistantName: currentConversation == null
                                ? null
                                : assistant?.name,
                            assistantIntro: currentConversation == null
                                ? null
                                : assistant?.description,
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      );
      final composer = NotificationAvoidanceObstacle(
        child: viewingArchive
            ? TextButton.icon(
                icon: const Icon(Icons.lock_outline),
                onPressed: _toggleNavigation,
                label: ConstrainedText(
                  AppLocalizations.of(context)!.taskFlowUiAssistantUnavailable,
                  maxLines: 1,
                ),
              )
            : _buildComposer(
                activeId: activeId,
                currentDraftText: currentDraftText,
                currentDraftAttachments: currentDraftAttachments,
              ),
      );

      // Keep the floating chat header at the full page width while the
      // transcript and composer share a readable center column on desktop.
      Widget centeredConversationContent(Widget child) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 864),
              child: child,
            ),
          );

      return RepaintBoundary(
        key: const ValueKey('chat-page-layout'),
        child: Container(
          color: canvas,
          child: scrollConstrainedChrome && !shortKeyboardViewport
              ? Column(
                  children: [
                    Expanded(
                      flex: 4,
                      child: SingleChildScrollView(
                        key: const ValueKey('chat-page-header-scroll'),
                        child: Column(children: headerChildren),
                      ),
                    ),
                    // Keep chat interactions in a bounded, nonzero viewport.
                    Expanded(
                      flex: 3,
                      child: centeredConversationContent(chatContent),
                    ),
                    Expanded(
                      flex: 3,
                      child: centeredConversationContent(
                        SingleChildScrollView(
                          key: const ValueKey('chat-page-composer-scroll'),
                          child: composer,
                        ),
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    if (headerLimit != null)
                      // A wrapped summary, search or temporary timer must
                      // leave room for the transcript and composer.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: headerLimit),
                        child: SingleChildScrollView(
                          child: Column(children: headerChildren),
                        ),
                      )
                    else
                      ...headerChildren,
                    if (shortKeyboardViewport) ...[
                      Flexible(
                        flex: 0,
                        child: centeredConversationContent(chatContent),
                      ),
                      Expanded(child: centeredConversationContent(composer)),
                    ] else
                      Expanded(
                        child: centeredConversationContent(
                          LayoutBuilder(
                            builder: (_, remaining) {
                              // Reserve some space for messages and bound the
                              // composer by the real height left below the toolbar.
                              // Keep chatContent stable as the keyboard animates.
                              final limit = remaining.maxHeight - 40;
                              return Column(
                                children: [
                                  Expanded(child: chatContent),
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: limit < 400
                                          ? limit.clamp(0.0, 400.0)
                                          : double.infinity,
                                    ),
                                    child: composer,
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      );
    }

    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    // Ordinary keyboard inset changes must not rebuild the message list.
    // Reuse the same subtree until a genuinely constrained layout is needed.
    late final standardLayout = buildPageLayout(
      false,
      scrollConstrainedChrome: false,
    );
    final pageLayout = LayoutBuilder(
      builder: (context, constraints) {
        final shortKeyboardViewport =
            _editingMessageId != null && constraints.maxHeight < 450;
        // The enclosing Scaffold has already removed the keyboard inset.
        // Only the visible height can accommodate the header and composer.
        final scrollConstrainedChrome = constraints.maxHeight < 290 ||
            (textScale > 1 && constraints.maxHeight / textScale < 400);
        final expandedSummary = _showCompactionSummary &&
            currentConversation?.contextSummary?.isNotEmpty == true;
        if (!shortKeyboardViewport &&
            !scrollConstrainedChrome &&
            !expandedSummary) {
          return standardLayout;
        }
        return buildPageLayout(
          shortKeyboardViewport,
          scrollConstrainedChrome: scrollConstrainedChrome,
          headerLimit: expandedSummary ||
                  (shortKeyboardViewport && scrollConstrainedChrome)
              ? constraints.maxHeight * (shortKeyboardViewport ? .25 : .4)
              : null,
        );
      },
    );

    final pending = _pendingReplyRead;
    final finishing =
        activeId == null ? null : ref.watch(finishingReplyProvider(activeId));
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: canvas),
        PopScope(
          canPop: true,
          child: SafeArea(
            child: ScienceSession(
              conversation: currentConversation?.id,
              // The previous list can still be mounted during a topic switch.
              // Empty topics have no loaded history ID, even on first send.
              active: !_isInitialChatLoadPending &&
                  (_loadedConversationId == null ||
                      _loadedConversationId == currentConversation?.id),
              temporary: currentConversation?.isTemporary ?? true,
              child: _buildChatShell(pageLayout, assistant),
            ),
          ),
        ),
        if (isChatVisible &&
            !_isInitialChatLoadPending &&
            !_pendingInitialScrollAdjustment &&
            pending != null &&
            pending.conversationId == activeId &&
            currentConversation != null &&
            _replyAvailableInChat(
              currentConversation,
              pending.messageId,
              finishing,
            ))
          Positioned(
            left: 0,
            top: 0,
            child: Builder(builder: _buildReplyReadProbe),
          ),
      ],
    );
  }
}
