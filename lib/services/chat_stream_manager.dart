import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:flutter_riverpod/legacy.dart'
    show StateProvider, StateProviderFamily;
import '../models/chat_event.dart';
import '../models/chat_message.dart';
import '../models/assistant.dart' show Assistant;
import '../models/built_in_assistants.dart';
import '../models/message_block.dart';
import '../models/tool_call.dart';
import '../pages/chat/chat_types.dart';
import '../pages/chat/utils/format_chat_error.dart' show formatChatErrorMessage;
import '../providers/chat_stream_provider.dart';
import '../providers/context_management_provider.dart';
import '../providers/conversation_provider.dart';
import '../providers/system_assistant_provider.dart';
import '../providers/locale_provider.dart'
    show appLocalizationsForLocale, localeProvider;
import '../providers/provider_config.dart';
import '../ai_gateway/ai_gateway.dart' show AiGateway;
import 'app_log_service.dart';
import 'operation_log.dart';
import 'chat_adapter.dart';
import 'chat_protocol.dart' show rebuildToolResultText;
import 'attachment_storage.dart';
import 'chat_service.dart' show ChatService;
import 'skill_tool_service.dart' show kLoadSkillToolName;
import 'package:stroom/feedback/stroom_feedback.dart';
import 'context_manager.dart';
import 'chat_retry_policy.dart'
    show
        TransportRetryPolicy,
        isRetryableTransportFailure,
        shouldAutoContinueStream,
        waitForRetryOrCancellation;

// ============================================================================
// ChatStreamManager — 对话流式请求管理器
// ============================================================================
//
// 职责：
// - 持有 [ChatAdapter] 实例，管理其生命周期
// - 独立于页面 Widget 运行流式请求循环
// - 支持每条对话独立跟踪流式状态，最多一个流在运行（adapter 限制）
// - 通过 Riverpod providers 向页面暴露当前活跃对话的流式状态
// - 在流式过程中定期持久化部分结果，防止应用中断丢失
// - 在流式完成后自动持久化完整消息
// - 支持取消和销毁
//
// 与 ChatPage 的关系：
// - ChatStreamManager 是 app 级单例，不依赖任何页面 Widget
// - ChatPage 通过 chatStreamManagerProvider 获取管理器引用
// - ChatPage 将发送请求、取消等操作委托给管理器
// - ChatPage 通过 watch providers 获取实时流式状态
// - ChatPage 调用 activateConversation 切换 providers 输出到指定对话
// ============================================================================

part 'chat_stream_manager_state.dart';
part 'chat_stream_manager_events.dart';
part 'chat_stream_manager_providers.dart';
part 'chat_stream_manager_persist.dart';
part 'chat_stream_manager_compaction.dart';
part 'chat_stream_manager_title.dart';
part 'chat_stream_manager_finalize.dart';

// ============================================================================
// ChatStreamManager
// ============================================================================

class ChatStreamManager {
  final Ref? _ref;
  final TransportRetryPolicy _transportRetryPolicy;
  final Future<void> Function(Duration duration)? _retryDelay;
  late final ChatAdapter _adapter;

  // ── Per-conversation stream states ──
  final Map<String, _ConversationStreamState> _streams = {};
  final Map<String, Object> _latestStreamGeneration = {};
  final Map<String, Future<bool> Function(ChatMessage)>
      _pendingContinuationHandlers = {};
  final Map<String, int> _titleGenerationByConversation = {};
  final Map<String, int> _latestCommittedTitleGenerationByConversation = {};

  /// Pages currently displaying a specific stream. A completed stream only
  /// needs its provider buffers retained while at least one page is attached.
  final Map<String, Map<Object, String>> _streamPageOwners = {};

  // ── Throttle constants ──
  static const Duration _textThrottle = Duration(milliseconds: 32);
  static const Duration _reasoningThrottle = Duration(milliseconds: 200);

  /// Public constant for testing / verification.
  static const int textThrottleMs = 32;

  // ── Periodic persistence interval ──
  static const Duration _persistInterval = Duration(seconds: 5);

  // ── 上下文管理常量 ──
  /// 压缩请求的最大输出 token 数。
  static const int _compactionMaxTokens = 4096;

  /// Whether the partial streaming state contains anything worth
  /// persisting during periodic saves: visible text, any reasoning
  /// section content (including a reasoning round whose buffer was just
  /// reset by ReasoningSectionEndEvent), or tool calls.
  ///
  /// Pure and testable; used as the single source of truth by both the
  /// periodic-persist guard and the partial-message builder so they can
  /// never disagree.
  @visibleForTesting
  static bool partialPersistHasContent({
    List<String>? textSections,
    String? fullReply,
    required List<String> reasoningSections,
    required bool hasAccumulatedToolCalls,
  }) {
    return (textSections?.any((section) => section.isNotEmpty) ??
            (fullReply?.isNotEmpty ?? false)) ||
        reasoningSections.any((s) => s.isNotEmpty) ||
        hasAccumulatedToolCalls;
  }

  ChatStreamManager([this._ref])
      : _transportRetryPolicy = const TransportRetryPolicy(),
        _retryDelay = null {
    _adapter = ChatAdapter(
      routingRuntime: _ref == null ? null : AiGateway.sharedPlatform(),
      localeOverride: () => _ref?.read(localeProvider),
    );
  }

  @visibleForTesting
  ChatStreamManager.withRetryPolicy({
    Ref? ref,
    TransportRetryPolicy transportRetryPolicy = const TransportRetryPolicy(),
    Future<void> Function(Duration duration)? retryDelay,
  })  : _ref = ref,
        _transportRetryPolicy = transportRetryPolicy,
        _retryDelay = retryDelay {
    _adapter = ChatAdapter(
      routingRuntime: _ref == null ? null : AiGateway.sharedPlatform(),
      localeOverride: () => _ref?.read(localeProvider),
    );
  }

  // ── 公开 getter ──

  ChatAdapter get adapter => _adapter;

  /// Whether ANY conversation is currently streaming.
  bool get isStreaming => _streams.isNotEmpty;

  /// Returns the first active streaming conversation ID, or null if none.
  /// (Legacy getter; with family providers, _activeConvId no longer exists.)
  String? get activeStreamingConvId =>
      _streams.isNotEmpty ? _streams.keys.first : null;

  // ── Legacy getters (operate on the first active conversation) ──

  /// The streaming conversation ID (first active).
  String? get streamingConvId => activeStreamingConvId;

  /// The streaming message ID for the first active conversation.
  String? get streamingMsgId {
    final first = activeStreamingConvId;
    return first != null ? _streams[first]?.streamingMsgId : null;
  }

  /// The full reply for the first active conversation.
  String get fullReply {
    final first = activeStreamingConvId;
    return first != null ? (_streams[first]?.fullReply ?? '') : '';
  }

  /// The reasoning buffer for the first active conversation.
  String get reasoningBuffer {
    final first = activeStreamingConvId;
    return first != null ? (_streams[first]?.reasoningBuffer ?? '') : '';
  }

  /// Reasoning sections for the first active conversation.
  List<String> get reasoningSections {
    final first = activeStreamingConvId;
    return first != null
        ? List.unmodifiable(_streams[first]?.reasoningSections ?? [])
        : const [];
  }

  /// Number of active-section characters waiting for the next throttled delta.
  int pendingReasoningDeltaLengthFor(String convId) =>
      _streams[convId]?._pendingReasoningDelta.length ?? 0;

  /// Tool calls for the first active conversation.
  List<ToolCallData> get toolCalls {
    final first = activeStreamingConvId;
    return first != null
        ? List.unmodifiable(_streams[first]?.toolCalls ?? [])
        : const [];
  }

  /// Message history for the first active conversation.
  List<ChatMessage> get history {
    final first = activeStreamingConvId;
    return first != null
        ? List.unmodifiable(_streams[first]?.history ?? [])
        : const [];
  }

  bool get hasReceivedFirstToken {
    final first = activeStreamingConvId;
    return first != null && (_streams[first]?.hasReceivedFirstToken ?? false);
  }

  // ── Per-conversation queries ──

  /// Whether [convId] is currently streaming.
  bool isStreamingFor(String convId) => _streams.containsKey(convId);

  /// Records that a chat page is displaying [streamingMsgId] for [convId].
  void attachStreamPage(String convId, String streamingMsgId, Object owner) {
    (_streamPageOwners[convId] ??= {})[owner] = streamingMsgId;
  }

  /// Removes a page's stream attachment. A disposed page can arrive just
  /// after finalization, so clear its completed buffers here when no page
  /// remains attached to that message.
  void detachStreamPage(
    String convId,
    String streamingMsgId,
    Object owner, {
    bool clearIfCompleted = false,
  }) {
    final owners = _streamPageOwners[convId];
    owners?.remove(owner);
    if (owners?.isEmpty == true) _streamPageOwners.remove(convId);
    if (clearIfCompleted &&
        !_streams.containsKey(convId) &&
        !_hasAttachedStreamPage(convId, streamingMsgId)) {
      _clearCompletedSegmentProviders(convId);
    }
  }

  bool _hasAttachedStreamPage(String convId, String streamingMsgId) =>
      _streamPageOwners[convId]?.containsValue(streamingMsgId) ?? false;

  void _clearCompletedSegmentProviders(String convId) {
    final ref = _ref;
    if (ref == null) return;
    ref.read(streamingFullReplyProvider(convId).notifier).state = '';
    ref.read(streamingReasoningProvider(convId).notifier).state = '';
    ref.read(streamingReasoningAppendProvider(convId).notifier).state = null;
    ref.read(streamingReasoningSectionsProvider(convId).notifier).state = [];
    ref.read(streamingTextSectionsProvider(convId).notifier).state = [''];
    ref.read(streamingTextAppendProvider(convId).notifier).state = null;
    ref.read(streamingToolCallsProvider(convId).notifier).state = [];
    ref.read(streamingToolCallRoundStartsProvider(convId).notifier).state = [];
  }

  /// Skill IDs activated in the active response, including manual selections.
  List<String> loadedSkillIdsFor(String convId) =>
      List.unmodifiable(_streams[convId]?.loadedSkillIds ?? const <String>{});

  /// The streaming message ID for a specific conversation.
  String? streamingMsgIdFor(String convId) => _streams[convId]?.streamingMsgId;

  /// The full reply for a specific conversation.
  String fullReplyFor(String convId) => _streams[convId]?.fullReply ?? '';

  /// The history for a specific conversation.
  List<ChatMessage> historyFor(String convId) =>
      List.unmodifiable(_streams[convId]?.history ?? []);

  /// Reasoning sections for a specific conversation.
  List<String> reasoningSectionsFor(String convId) =>
      List.unmodifiable(_streams[convId]?.reasoningSections ?? []);

  /// Tool calls for a specific conversation.
  List<ToolCallData> toolCallsFor(String convId) =>
      List.unmodifiable(_streams[convId]?.toolCalls ?? []);

  /// Whether the first token has been received for a specific conversation.
  bool hasFirstTokenFor(String convId) =>
      _streams[convId]?.hasReceivedFirstToken ?? false;

  /// Text chunks for a specific conversation.
  List<String> textChunksFor(String convId) =>
      _streams[convId]?.textChunks ?? const [];

  /// Text chunks whose append events have already been drained to consumers.
  /// Reattached page snapshots use this view so pending throttled bytes are
  /// added exactly once when their append event is published.
  List<String> publishedTextChunksFor(String convId) =>
      _streams[convId]?.publishedTextChunks ?? const [];

  /// Published character count for a chunk, without materializing its text.
  int publishedTextChunkLengthFor(String convId, int chunkIndex) =>
      _streams[convId]?.publishedTextChunkLength(chunkIndex) ?? 0;

  List<String>? publishedTextChunkExcerptFor(
    String convId,
    int chunkIndex,
    int maxLength,
  ) =>
      _streams[convId]?.publishedTextChunkExcerpt(chunkIndex, maxLength);

  /// Published text for a specific chunk, excluding any currently buffered
  /// delta that has not yet been sent to append-event consumers.
  String? publishedTextChunkFor(String convId, int chunkIndex) =>
      _streams[convId]?.publishedTextChunk(chunkIndex);

  /// Number of nonempty text deltas already published for the current chunk.
  /// Used to preserve the Markdown live-preview budget when a ChatPage
  /// reattaches to a stream that continued in the background.
  int textChunkAppendCountFor(String convId) =>
      _streams[convId]?.currentTextChunkAppendCount ?? 0;

  /// Tool call round starts for a specific conversation.
  List<int> toolCallRoundStartsFor(String convId) =>
      List.unmodifiable(_streams[convId]?.toolCallRoundStarts ?? []);

  /// The in-progress reasoning buffer for a specific conversation.
  /// Returns the content of the currently-accumulating reasoning section,
  /// or an empty string if no reasoning stream is active for this convId.
  String reasoningBufferFor(String convId) =>
      _streams[convId]?.reasoningBuffer ?? '';

  // ── 公共 API ──

  /// Pushes the streaming state of [convId] to its per-conversation
  /// family provider instances. If the conversation has no active stream,
  /// clears the provider for this conversation.
  void activateConversation(String convId) {
    final state = _streams[convId];
    if (state != null) {
      _pushStateToProviders(state);
    } else {
      _clearProvidersFor(convId);
    }
  }

  /// 启动流式请求，独立于页面 Widget 在后台运行。
  ///
  /// [text] 用户消息文本
  /// [convId] 当前对话 ID
  /// [history] 当前对话的消息历史（不包含新创建的消息）
  /// [tools] 启用的工具列表
  /// [reasoning] 是否启用推理
  /// [entriesStateOverride] task-flow's resolved configuration snapshot;
  /// ordinary chat sends continue using the current provider entries.
  ///
  /// 返回 [StreamResult]，包含最终的对话历史和助手消息。
  Future<StreamResult> startStreaming({
    required String text,
    required String convId,
    required List<ChatMessage> history,
    List<ChatMessage>? requestHistoryOverride,
    List<ChatMessage>? historyOnSuccess,
    bool replaceHistoryOnError = false,
    List<ToolDefinition> tools = const [],
    List<String> manualSkillIds = const [],
    Map<String, String> manualSkillNames = const {},
    Set<String>? authorizedSkillIds,
    String skillPrompt = '',
    bool reasoning = false,
    String reasoningEffort = '',
    Map<String, String> reasoningParamValues = const {},
    Map<String, String>? customParamValues,
    String? streamingMsgId,
    bool userInitiated = false,
    Assistant? assistant,
    ProviderEntriesState? entriesStateOverride,
    String? selectedAccountId,
  }) async {
    final operation = OperationLog.start(
      OperationLogModule.chat,
      OperationLogAction.request,
    );
    // If this conversation already has a stream running, return the
    // pending future so the caller awaits the same result.
    if (_streams.containsKey(convId)) {
      final existing = _streams[convId]!;
      // If the existing stream was cancelled (user tapped Stop), clean
      // up immediately and allow a fresh stream. Without this, a
      // Stop→re-Send sequence would return the cancelled stream's stale
      // result, losing the new user message from history.
      if (existing.cancelledByUser) {
        existing.persistTimer?.cancel();
        existing.persistTimer = null;
        existing.textFlushTimer?.cancel();
        existing.textFlushTimer = null;
        _streams.remove(convId);
        // Fall through to start a new stream below.
      } else {
        operation.cancel();
        return _streams[convId]!.resultCompleter!.future;
      }
    }

    final operationClock = Stopwatch()..start();

    // Each conversation gets its own ChatService via the adapter, so
    // multiple conversations can stream concurrently. No need to
    // abandon other conversations' streams.
    // Create per-conversation state and its result completer.
    // ALL synchronous setup must happen BEFORE the first await so
    // that isStreaming / isStreamingFor are correct immediately.
    final resultCompleter = Completer<StreamResult>();
    final generationToken = Object();
    _latestStreamGeneration[convId] = generationToken;
    final state = _ConversationStreamState(
      convId: convId,
      generationToken: generationToken,
    )
      ..resultCompleter = resultCompleter
      ..userInitiated = userInitiated;
    state.onContinuation = _pendingContinuationHandlers.remove(convId);
    state.history = List.from(history);
    state.loadedSkillIds.addAll(manualSkillIds);
    for (final id in manualSkillIds.toSet()) {
      final name = manualSkillNames[id] ?? id;
      final manualSkillCall = ToolCallData(
        id: 'manual_skill_$id',
        name: kLoadSkillToolName,
        arguments: {'id': id},
        status: ToolCallStatus.completed,
        loadedSkillId: id,
        loadedSkillName: name,
        presentationOnly: true,
      );
      state.toolCalls.add(manualSkillCall);
      state.addAccumulatedToolCall(manualSkillCall);
    }
    if (state.toolCalls.isNotEmpty) state.toolCallRoundStarts.add(0);
    state.historyOnSuccess =
        historyOnSuccess == null
            ? null
            : List<ChatMessage>.from(historyOnSuccess);
    state.replaceHistoryOnError = replaceHistoryOnError;
    state.lastTextUpdate = DateTime.now();
    state.lastReasoningUpdate = DateTime.now();

    // ── 上下文管理：请求前检查工具输出累计是否达到 prune 阈值 ──
    // 依据保护阈值与最小压缩量（40K / 20K）：
    // 从新到旧累计工具输出 token，超过保护窗后开始收集，
    // 可 prune 量超 20K 才执行；执行 = 软删除标记（compactedAt，
    // 数据保留），此后每次请求渲染占位符释放上下文。
    // 阈值基于"工具输出累计"而非模型 context——1M 模型在 100k+
    // 上下文时工具输出也早已超阈值，符合当前压缩策略。
    // 可在设置页"上下文管理"关闭（上下文压缩设置）。
    final ctxSettings = _ref?.read(contextManagementSettingsProvider) ??
        const ContextManagementSettings();
    if (ctxSettings.pruneEnabled) {
      // 压缩边界（摘要边界）：有摘要时扫描到
      // 尾部起点即停止（其之前 = 已压缩内容）
      final tailStartId = _ref
          ?.read(conversationsProvider)
          .where((c) => c.id == convId)
          .firstOrNull
          ?.compactionTailStartId;
      final pruned = ContextManager.pruneToolResults(
        state.history,
        stopAtMessageId: tailStartId,
      );
      if (!identical(pruned, state.history)) {
        AppLogService.info(
            'ChatStreamManager', '[CTX-MGR] 工具结果 prune 执行完成, convId=$convId');
      }
      state.history = pruned;
    }

    final aiMsgId =
        streamingMsgId ?? 'a${DateTime.now().microsecondsSinceEpoch}';
    state.streamingMsgId = aiMsgId;

    _streams[convId] = state;

    // Track this conversation in the streaming set so the page can detect
    // completion (see streamingConversationsProvider docs).
    _setProvider(streamingConversationsProvider, <String>{
      ..._ref?.read(streamingConversationsProvider) ?? const {},
      convId,
    });

    // Push initial state to this conversation's family providers
    _pushStateToProviders(state);

    // Start periodic persistence timer
    state.persistTimer = Timer.periodic(_persistInterval, (_) {
      unawaited(_doPeriodicPersist(state));
    });

    // Snapshot the ChatService instance BEFORE the first await so that
    // Snapshot this conversation's ChatService before any await.
    // The adapter creates a per-conversation service on demand, so
    // capture it here for raw data (lastRequestBody etc.) in finally.
    // The assistant (and entries) are passed so the snapshot itself
    // resolves the assistant's model — otherwise the pre-stream snapshot
    // would cache a global-config service and the send below would
    // silently ignore the assistant binding (putIfAbsent first-writer
    // wins).
    final snappedChatService = _adapter.getOrCreateService(
      convId,
      assistant: assistant,
      entriesState: entriesStateOverride ?? _ref?.read(providerEntriesProvider),
      selectedAccountId: selectedAccountId,
      updateAccountOverride: true,
    );

    // ── 对话级计费累计（per-request 事件驱动） ──
    // 每次请求的 usage 数据返回时（包含流中间观察到的快照）
    // **立即**增量累加到对话，而非整次发送攒到流结束一次性提交：
    // - 重发/重试/编辑只会在累计值上继续增加，绝不重置、不从头重算；
    // - 每请求提交一次，service 复用/异常清理也不会重复提交（双计）。
    // 压缩请求运行在独立的瞬时 service 上（chat_stream_manager_
    // compaction.dart 中显式接线 _commitUsage），此回调只覆盖主请求。
    snappedChatService?.onUsageEvent = (
      usage, {
      required bool recordInput,
      double? costIncrement,
    }) {
      _commitUsage(
        convId,
        usage,
        recordInput: recordInput,
        costIncrementOverride: costIncrement,
      );
    };

    // ── 上下文管理：摘要注入 + 发送量过滤 + 超限自动压缩 ──
    // 1. 每次请求都注入对话已有的压缩摘要（如有）
    // 2. 发送历史 = 有摘要时从"压缩时记录的尾部起点"起（固定快照，
    //    尾部起点标记），无摘要时全量——这就是
    //    "上下文显示越来越少、存储还在"的机制
    // 3. 压缩触发基于**发送量**（非存储总量），超限时把
    //    [快照之后 .. 新尾部起点] 压缩为锚定摘要
    final conv = _ref
        ?.read(conversationsProvider)
        .where((c) => c.id == convId)
        .firstOrNull;
    snappedChatService?.setContextSummary(conv?.contextSummary);

    // 发送历史过滤（过滤已压缩结果）：
    // 有摘要时从 compactionTailStartId（固定快照）起发送，
    // 快照之前 = 已压缩内容，存储保留但不发送。
    // 快照消息不在历史中（被删）时安全回退为全量。
    final tailStartId = conv?.compactionTailStartId;
    final hasSummary = conv?.contextSummary?.trim().isNotEmpty ?? false;
    final historyForRequest = requestHistoryOverride == null
        ? state.history
        : requestHistoryOverride
            .map((message) =>
                state.history
                    .where((stored) => stored.id == message.id)
                    .firstOrNull ??
                message)
            .toList();
    List<ChatMessage> requestHistory;
    if (hasSummary && tailStartId != null) {
      final idx = historyForRequest.indexWhere((m) => m.id == tailStartId);
      requestHistory =
          idx >= 0 ? historyForRequest.sublist(idx) : historyForRequest;
    } else {
      requestHistory = historyForRequest;
    }
    final requestContentCache = RequestContentCache();

    try {
      final compacted = await _compactIfNeeded(
        state: state,
        convId: convId,
        tools: tools,
        requestHistory: requestHistory,
        contentCache: requestContentCache,
      );
      // 压缩成功：tail 快照已更新，重新计算发送历史
      // （从新尾部起点起，头部被摘要替代）
      if (compacted) {
        final newConv = _ref
            ?.read(conversationsProvider)
            .where((c) => c.id == convId)
            .firstOrNull;
        final newTailStartId = newConv?.compactionTailStartId;
        if (newTailStartId != null) {
          final postCompactionHistory = requestHistoryOverride == null
              ? state.history
              : requestHistoryOverride
                  .map((message) =>
                      state.history
                          .where((stored) => stored.id == message.id)
                          .firstOrNull ??
                      message)
                  .toList();
          final idx =
              postCompactionHistory.indexWhere((m) => m.id == newTailStartId);
          if (idx >= 0) {
            requestHistory = postCompactionHistory.sublist(idx);
          }
        }
        requestContentCache.retainOnly(requestHistory);
      }
      // 压缩期间用户取消：不发起主请求（空流走正常清理路径，
      // 结果标记为 cancelled）
      if (state.cancelledByUser) {
        operation.cancel();
      }
    } catch (e) {
      operation.warn(OperationLogStage.preparing, error: e);
    }

    // Start the provider stream BEFORE yielding to the event loop so
    // that the ChatService is guaranteed to be the one we just created.
    // The stream controller will buffer any events produced before the
    // await-for loop subscribes below.
    //
    // requestHistory 已在上方上下文管理块计算（有摘要时 = 尾部快照起）。
    Stream<ChatEvent> createStream(List<ChatMessage> streamHistory) =>
        state.cancelledByUser
            ? const Stream<ChatEvent>.empty()
            : _adapter.sendStreamWithTools(
                text,
                history: streamHistory,
                contentCache: requestContentCache,
                reasoning: reasoning,
                reasoningEffort: reasoningEffort,
                reasoningParamValues: reasoningParamValues,
                customParamValues: customParamValues,
                tools: tools,
                manualSkillIds: manualSkillIds,
                authorizedSkillIds: authorizedSkillIds,
                skillPrompt: skillPrompt,
                convId: convId,
                assistant: assistant,
                entriesState:
                    entriesStateOverride ?? _ref?.read(providerEntriesProvider),
                onToolCallIntent: () => state.toolCallStarted = true,
                onTextDelta: state.appendText,
                onRequestBody: (body) => state.requestBodySnapshot = body,
                takeCompletedToolCallRound: state.takeCompletedToolCallRound,
                takeCompletedToolCallReasoning:
                    state.takeCompletedToolCallReasoning,
              );

    // Now safe to yield to event loop — all state is established and the
    // provider stream is already created.

    Object? streamError;
    late final List<String> finalTextChunks;

    try {
      try {
        await AppLogService.info(
          'ChatStreamManager',
          '[STREAM-MGR] startStreaming: begin, convId=$convId, '
              'historyLen=${history.length}, requestHistoryLen=${requestHistory.length}, '
              'toolCount=${tools.length}, reasoning=$reasoning',
        );
      } catch (_) {
        // 日志失败不能误判为流错误（否则主请求已发出但响应
        // 永不被消费，回复丢失）
      }

      var streamHistory = List<ChatMessage>.from(requestHistory);
      var transportRetries = 0;
      var replyLengthAtLastContinuation = 0;
      while (true) {
        try {
          await for (final event in createStream(streamHistory)) {
            if (state.cancelledByUser) break;
            _handleStreamEvent(event, state, convId);
          }
          break;
        } catch (e) {
          final fullReplySnapshot = state.fullReply;
          final hasPartialOutput = fullReplySnapshot.isNotEmpty;
          final hasVisibleReasoning = state.reasoningBuffer.isNotEmpty ||
              state.reasoningSections.any((section) => section.isNotEmpty);
          final canContinuePartial = shouldAutoContinueStream(
            error: e,
            hasPartialOutput: hasPartialOutput,
            hasToolHistory: state.toolCalls.isNotEmpty || state.toolCallStarted,
          );
          if (state.cancelledByUser ||
              state.toolCalls.isNotEmpty ||
              state.toolCallStarted ||
              hasVisibleReasoning ||
              transportRetries >= _transportRetryPolicy.maxRetries ||
              !isRetryableTransportFailure(e) ||
              (hasPartialOutput && !canContinuePartial)) {
            rethrow;
          }

          transportRetries++;
          final wait = _transportRetryPolicy.delayForRetry(transportRetries);
          await AppLogService.info(
            'ChatStreamManager',
            '[STREAM-MGR] transport retry scheduled, convId=$convId, '
                'attempt=$transportRetries/${_transportRetryPolicy.maxRetries}, '
                'delayMs=${wait.inMilliseconds}, partialReply=$hasPartialOutput',
          );
          await waitForRetryOrCancellation(
            wait,
            delay: _retryDelay,
            cancellation: state.cancellationSignal.future,
          );
          if (state.cancelledByUser) rethrow;

          if (hasPartialOutput) {
            final continuation = ChatMessage(
              role: 'user',
              content: appLocalizationsForLocale(_ref?.read(localeProvider))
                  .chatAutoContinuePrompt,
            );
            state.history.add(continuation);
            state.historyOnSuccess?.add(continuation);
            state.pendingContinuations.add(continuation);
            try {
              final handler = state.onContinuation;
              if (handler != null) {
                await _deliverContinuation(state, continuation, handler);
              }
            } catch (callbackError) {
              _logSafeWarning(callbackError, OperationLogStage.retry);
            }

            final replyDelta = fullReplySnapshot.substring(
              replyLengthAtLastContinuation,
            );
            replyLengthAtLastContinuation = fullReplySnapshot.length;
            streamHistory = [
              ...streamHistory,
              ChatMessage(role: 'assistant', content: replyDelta),
              continuation,
            ];
            state.markToolCallTextBoundary();
          }
          operation.warn(OperationLogStage.retry);
        }
      }
    } catch (e) {
      streamError = e;
      if (!state.cancelledByUser) {
        operation.fail(e);
        // 用友好错误格式化（分类中文提示 + 保留原始异常）：
        // 未配置供应商/网络失败/超时等给出可操作的提示。
        // 保留已经流出的正文或思考内容，并把错误作为独立尾部块显示。
        final errorText = _ref == null
            ? formatChatErrorMessage(e)
            : formatChatErrorMessage(e, locale: _ref.read(localeProvider));
        if (!state.hasTextContent) {
          state.fullReply = errorText;
          state.hasSyntheticErrorReply = true;
        }
        state.toolCalls.clear();
        _pushToProvider(convId, streamingToolCallsProvider, <ToolCallData>[]);
      }
    } finally {
      // Stop periodic persistence
      state.persistTimer?.cancel();
      state.persistTimer = null;
      state.textFlushTimer?.cancel();
      state.textFlushTimer = null;
      if (identical(_streams[convId], state)) {
        this._flushTextDelta(state, convId);
      }

      // Materialize the current text chunk once, then reuse this snapshot for
      // both the final provider flush and result/persistence construction.
      finalTextChunks = List<String>.from(state.textChunks);
      _pushToProvider(
        convId,
        streamingTextSectionsProvider,
        List<String>.from(finalTextChunks),
      );
    }

    final result = await _completeStream(
      state: state,
      convId: convId,
      streamError: streamError,
      snappedChatService: snappedChatService,
      finalTextChunks: finalTextChunks,
      operationClock: operationClock,
    );
    if (state.cancelledByUser) {
      operation.cancel();
    } else if (streamError == null) {
      operation.success();
    } else {
      operation.fail(streamError);
    }
    return result;
  }

  /// Registers a conversation-scoped handler for displaying an automatically
  /// sent continuation. Call immediately before [startStreaming].
  void setContinuationHandler(
    String convId,
    Future<bool> Function(ChatMessage continuation) handler,
  ) {
    final activeState = _streams[convId];
    if (activeState != null && !activeState.cancelledByUser) {
      activeState.onContinuation = handler;
      for (final pending in List<ChatMessage>.from(
        activeState.pendingContinuations,
      )) {
        unawaited(_deliverContinuation(activeState, pending, handler));
      }
    } else {
      _pendingContinuationHandlers[convId] = handler;
    }
  }

  Future<void> _deliverContinuation(
    _ConversationStreamState state,
    ChatMessage continuation,
    Future<bool> Function(ChatMessage continuation) handler,
  ) async {
    if (!state.pendingContinuations.contains(continuation) ||
        !state.deliveringContinuations.add(continuation)) {
      return;
    }
    try {
      final displayed = await handler(continuation);
      if (displayed) state.pendingContinuations.remove(continuation);
    } catch (callbackError) {
      _logSafeWarning(callbackError, OperationLogStage.retry);
    } finally {
      state.deliveringContinuations.remove(continuation);
      final replacementHandler = state.onContinuation;
      if (!state.cancelledByUser &&
          state.pendingContinuations.contains(continuation) &&
          replacementHandler != null &&
          !identical(replacementHandler, handler)) {
        unawaited(
          _deliverContinuation(state, continuation, replacementHandler),
        );
      }
    }
  }

  /// 取消指定对话的流式请求。如果 [convId] 为 null，取消所有。
  void cancel([String? convId]) {
    if (convId != null) {
      final state = _streams[convId];
      if (state == null) return;
      state.cancelByUser();
      // Cancel only this conversation's HTTP request.
      _adapter.cancelService(convId);
    } else {
      if (_streams.isEmpty) return;
      for (final s in _streams.values) {
        s.cancelByUser();
      }
      // Cancel all services.
      _adapter.cancelAllServices();
    }
  }

  /// Releases a stream whose result future failed before normal finalization.
  ///
  /// The message ID guard prevents an older failed attempt from clearing a
  /// replacement stream for the same conversation.
  void recoverUnexpectedStreamFailure(String convId, String streamingMsgId) {
    final state = _streams[convId];
    if (state != null && state.streamingMsgId != streamingMsgId) return;
    final providerMsgId = _ref?.read(streamingMsgIdProvider(convId));
    if (providerMsgId != null && providerMsgId != streamingMsgId) return;

    if (state != null) {
      state.persistTimer?.cancel();
      state.persistTimer = null;
      state.textFlushTimer?.cancel();
      state.textFlushTimer = null;
      state.cancelByUser();
      _streams.remove(convId);
      state.resultCompleter = null;
    }
    _clearProvidersFor(convId);
    final activeConversations = <String>{
      ..._ref?.read(streamingConversationsProvider) ?? const {},
    };
    activeConversations.remove(convId);
    _setProvider(streamingConversationsProvider, activeConversations);
    _adapter.cancelService(convId);
  }

  /// 释放资源。
  void dispose() {
    for (final s in _streams.values) {
      s.persistTimer?.cancel();
      s.persistTimer = null;
      s.textFlushTimer?.cancel();
      s.textFlushTimer = null;
    }
    _streams.clear();
    _setProvider(streamingConversationsProvider, <String>{});
    _adapter.dispose();
  }

  /// 把一次请求的 usage 计量**立即**累加到对话（对话级累计）。
  ///
  /// 由 ChatService.onUsageEvent 回调触发：usage 快照返回时增量提交
  /// （Conversation.totalCost += 新增的 cost），
  /// 绝不从头重算。重发/重试/编辑只会继续累加，不会重置。
  ///
  /// [recordInput] 为 false 时只累计 cost（压缩/标题等内部任务请求的
  /// 输入 ≈ 头部大小/仅一条消息，写入 lastInputTokens 会污染"当前
  /// 上下文大小"：压缩触发判断膨胀、状态行显示虚高）。
  ///
  /// 取消语义：usage 事件在请求正常结束以及错误/取消路径（provider
  /// 已收集到部分计量时也会先产出事件再上抛）都会产出，这里一律按
  /// API 返回的原值提交——cost 是已发生的事实，必须保留累计；tokens
  /// 若因截断而偏小，lastInputTokens 是"最近一次请求"的语义，压缩
  /// 触发另有 max(实际, 估算) 兜底，不会因偏小值漏压缩。
  ///
  /// fire-and-forget（不 await）：幂等的增量累加 + 防抖持久化，
  /// 多请求并发提交安全。
  void _commitUsage(
    String convId,
    Map<String, dynamic> usage, {
    required bool recordInput,
    double? costIncrementOverride,
  }) {
    final ref = _ref;
    if (ref == null) return;
    try {
      final inputTokens = usage['inputTokens'] as int?;
      final outputTokens = usage['outputTokens'] as int?;
      // num 安全取值：cost 以 int（JSON 整数值反序列化）出现时
      // 也能累计——单个字段的类型异常不能把整次计量（含 tokens）丢弃。
      final cost = costIncrementOverride ??
          (usage['cost'] is num ? (usage['cost'] as num).toDouble() : 0.0);
      final hasMetering =
          recordInput && (inputTokens != null || outputTokens != null);
      if (!hasMetering && cost == 0) return;
      unawaited(ref.read(conversationsProvider.notifier).updateUsage(
            conversationId: convId,
            inputTokens: recordInput ? inputTokens : null,
            outputTokens: recordInput ? outputTokens : null,
            costIncrement: cost,
          ));
    } catch (e) {
      _logSafeWarning(e, OperationLogStage.writing);
    }
  }

  void _logSafeWarning(Object error, OperationLogStage stage) {
    final operation = OperationLog.start(
      OperationLogModule.chat,
      OperationLogAction.process,
    );
    operation.warn(stage, error: error);
    operation.success();
  }

  // ── 上下文压缩（compaction） ────────────────────────────────────

  /// 找到尾部起始索引：从末尾数第 [tailUserTurns] 个用户消息。
  /// 尾部 = 从该索引开始的所有消息（保留原文）；
  /// 头部 = 该索引之前的消息（可压缩）。
  static int _findTailStart(
    List<ChatMessage> history, {
    int tailUserTurns = 2,
  }) {
    var turns = 0;
    for (var i = history.length - 1; i >= 0; i--) {
      if (history[i].role == 'user') {
        turns++;
        if (turns >= tailUserTurns) return i;
      }
    }
    return 0;
  }
}
