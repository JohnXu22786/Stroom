part of 'chat_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageMessagesExt on _ChatPageState {
  Future<void> _initialize() async {
    await AppLogService.info('ChatPage', '开始初始化聊天页面');
    // 先加载拖动排序（model_order）：_configureAdapter → 恢复链的
    // "列表第一个"兜底依赖显示顺序，晚加载会导致首帧选错模型再跳变。
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final savedOrder = prefs.getStringList('model_order');
      final savedIdentityOrder = prefs.getStringList('model_order_identities');
      if (savedOrder != null && savedOrder.isNotEmpty) {
        setState(() {
          _savedModelOrder = savedOrder;
          _savedModelIdentityOrder = savedIdentityOrder;
        });
      }
    } catch (e) {
      debugPrint('_initialize load model_order failed: $e');
    }
    _configureAdapter();
    // Initialize built-in tools (HTTP tools) first — independent of MCP
    // server connectivity. Their handlers are registered here, while search
    // definitions follow the MCP master switch in the adapter.
    final entriesState = ref.read(providerEntriesProvider);
    _adapter.initializeBuiltinTools(entriesState);

    // ── Restore streaming state BEFORE MCP server init ──
    // The synchronous part of _restoreStreamingState sets
    // _isStreamingActive=true and streaming providers immediately so
    // that throttled provider updates from the manager (every 200ms)
    // continue to render live segments during the 1–2 s MCP discovery
    // await below. Without this, _rebuildLiveSegments bails out via
    // `if (!_isStreamingActive) return;` and the UI freezes.
    _restoreStreamingState();
    await AppLogService.info(
      'ChatPage',
      '[STREAM-INIT] _initialize: _restoreStreamingState called, _isStreamingActive=$_isStreamingActive _streamingMsgId=$_streamingMsgId',
    );

    // Load conversation messages after restoring a background stream. This
    // lets the loader merge the manager's live history with the persisted
    // snapshot instead of briefly replacing it with stale data.
    try {
      await _loadConversationMessages();
    } finally {
      // If no conversation is active, the empty chat is ready. When an ID is
      // active but its record is not available yet, keep loading visible until
      // the conversations listener retries after provider hydration.
      if (mounted) {
        final activeId = ref.read(activeConversationIdProvider);
        if (activeId == null || _loadedConversationId == activeId) {
          setState(() => _isInitialChatLoadPending = false);
        }
      }
    }

    // Then initialize MCP server placeholders (SSE / stdio) without any
    // network connection — MCP servers are lazy: they connect only when a
    // tool is actually called. Invalid MCP configs don't affect
    // registered local handlers.
    // Re-read the entries state here: the snapshot taken at the top of
    // _initialize may predate ProviderEntriesNotifier.load() completing
    // (async SharedPreferences + migrations). Passing the stale (possibly
    // empty) snapshot would skip MCP discovery entirely and leave the tool
    // list at built-in-only.
    try {
      final freshEntriesState = mounted
          ? ref.read(providerEntriesProvider)
          : null;
      await AppLogService.info(
        'ChatPage',
        '开始初始化 MCP 服务器，当前有 ${freshEntriesState?.entries.length ?? 0} 个供应商配置',
      );
      if (freshEntriesState != null) {
        // initializeMcpServers 只同步发布占位工具定义（不做任何网络连接，
        // 连接在工具被调用时按需建立），立即重解析启用集并重建 UI，让
        // 所有 MCP 供应商的工具马上出现在工具列表中。
        await _adapter.initializeMcpServers(freshEntriesState);
        // MCP tools may have been discovered AFTER _loadConversationMessages
        // resolved the enabled set. Re-resolve so newly discovered MCP tools
        // are auto-enabled for conversations without explicit prefs — this
        // matches resolveEnabledToolNames' contract ("no saved preferences →
        // enable all available tools") and keeps the badge/list at the full
        // count (12) instead of 7 on first entry.
        if (mounted) _resolveEnabledToolsForActiveConversation();
      }
      await AppLogService.info('ChatPage', 'MCP 服务器初始化完成');
    } finally {
      // Rebuild UI so the tool panel reflects the newly discovered MCP tools.
      // Must check mounted because the async gap may outlive the widget.
      if (mounted) setState(() {});
      // 工具启用集已在 MCP 发现完成后重新解析：无显式偏好的新对话默认
      // 启用全部可用工具；有显式偏好（用户手动开关过）的对话保留其
      // 保存的选择。使用 finally 确保 MCP 发现错误不会阻断其余初始化。
    }
    // Restore saved model selection and restore per-model settings
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      _restoreSavedModelSelection(prefs);
    });
    await AppLogService.info('ChatPage', '[STREAM-INIT] _initialize complete');
  }

  /// Marks that the user reached the top of the list with no older messages
  /// left, making the "没有更多内容了" hint appear. Idempotent.
  void _markNoMoreMessagesReached() {
    if (_hasReachedTopWithoutMore) return;
    _hasReachedTopWithoutMore = true;
    if (mounted) setState(() {});
  }

  /// Loads the previous page of older messages and prepends them to the
  /// chat controller. Called by [ChatAnimatedList.onEndReached] when the user
  /// scrolls near the top of the message list.
  Future<void> _loadMoreMessages({bool skipMinDisplayDelay = false}) async {
    if (_isLoadingMore) {
      await _loadMoreCompleter?.future;
      return;
    }
    if (!_hasMoreMessages) {
      // 顶部没有更早的历史消息：提示"没有更多内容了"。
      _markNoMoreMessagesReached();
      return;
    }

    final conversationId = ref.read(activeConversationIdProvider);
    final conversationsNotifier = ref.read(conversationsProvider.notifier);
    final loadFromRepository =
        _loadedUpToIndex == 0 &&
        conversationId != null &&
        conversationsNotifier.hasEarlierRepositoryMessages(conversationId);
    final loadCompleter = Completer<void>();
    _loadMoreCompleter = loadCompleter;
    _isLoadingMore = true;
    if (mounted) setState(() {});
    // 记录加载起点：即使数据瞬间就绪，加载指示器也要至少显示 0.5 秒，
    // 避免动画一闪而过。
    final loadStartedAt = DateTime.now();
    final loadGeneration = ++_loadMoreGeneration;

    try {
      final newStart = _loadedUpToIndex >= _ChatPageState._pageSize
          ? _loadedUpToIndex - _ChatPageState._pageSize
          : 0;
      final fetchedMessages = loadFromRepository
          ? await conversationsNotifier.loadEarlierRepositoryMessages(
              conversationId,
            )
          : _history.sublist(newStart, _loadedUpToIndex);
      final existingIds = loadFromRepository
          ? _history.map((message) => message.id).toSet()
          : const <String>{};
      final batchMessages = loadFromRepository
          ? fetchedMessages
                .where((message) => !existingIds.contains(message.id))
                .toList()
          : fetchedMessages;

      if (loadFromRepository) {
        for (final message in batchMessages) {
          if (message.reasoningSections != null &&
              message.reasoningSections!.isNotEmpty) {
            _reasoningContents[message.id] = List<String>.from(
              message.reasoningSections!,
            );
          } else if (message.reasoningContent != null &&
              message.reasoningContent!.isNotEmpty) {
            _reasoningContents[message.id] = [message.reasoningContent!];
          }
          final rebuiltBlocks = legacyToBlocks(
            reasoningSections: message.reasoningSections ?? [],
            textChunks: message.textSections ?? [],
            toolCalls: message.toolCalls ?? [],
            toolCallRoundStarts: message.toolCallRoundStarts ?? [],
          )..addAll(message.blocks?.whereType<ErrorBlock>() ?? const []);
          final hasCanonicalFields =
              message.toolCallRoundStarts != null ||
              ((message.toolCalls == null || message.toolCalls!.isEmpty) &&
                  !(message.blocks?.any((block) => block is ToolCallBlock) ??
                      false) &&
                  (message.reasoningSections != null ||
                      message.textSections != null));
          final blocks = hasCanonicalFields
              ? rebuiltBlocks
              : (message.blocks ?? rebuiltBlocks);
          final segments = blocksToSegments(blocks);
          if (segments.isEmpty && message.content.isNotEmpty) {
            segments.add(TextSegment(message.content));
          } else if (message.textSections == null &&
              message.content.isNotEmpty &&
              !blocks.any((block) => block is ErrorBlock)) {
            segments.add(TextSegment(message.content));
          }
          if (segments.isNotEmpty) _chatSegments[message.id] = segments;
        }
      }

      // Convert ChatMessage list to flutter_chat_ui Message list
      final msgs = batchMessages
          .map(
            (m) => Message.text(
              id: m.id,
              authorId: m.role == 'user' ? _currentUser.id : _aiUser.id,
              text: m.content,
              createdAt: m.createdAt,
            ),
          )
          .toList();

      // 最少显示时长放在插入之前：本方法同时是库的 onEndReached 回调，
      // 库要等它返回后才执行锚点校正（把视口拉回加载前可见的锚点消息）。
      // 若延迟放在插入之后，快速加载时新插入的旧消息会先闪现 0.5 秒，
      // 再被锚点拉回，产生可见跳动。先转满 0.5 秒再插入，指示器与内容
      // 就位保持同步，锚点校正的时机也与修复前一致。
      final remaining =
          _ChatPageState._loadMoreMinDisplayDuration -
          DateTime.now().difference(loadStartedAt);
      // Search navigation skips the minimum-display delay so jumping to an
      // old match does not stall 500 ms per loaded batch.
      if (remaining > Duration.zero && !skipMinDisplayDelay) {
        await Future<void>.delayed(remaining);
      }
      // 延迟期间可能已切换对话（_loadMoreGeneration 已推进）：放弃本批。
      if (loadGeneration != _loadMoreGeneration ||
          (loadFromRepository &&
              ref.read(activeConversationIdProvider) != conversationId)) {
        return;
      }

      // Guard: controller might have been disposed during the async gap
      // (e.g., conversation switched).
      if (_controller != null) {
        // Prepend all messages at the beginning (index 0) of the controller
        final currentController = _controller!;
        await currentController.insertAllMessages(msgs, index: 0);
        // Re-check after await: conversation might have switched during the
        // insertion.
        if (loadGeneration == _loadMoreGeneration &&
            (!loadFromRepository ||
                ref.read(activeConversationIdProvider) == conversationId)) {
          if (loadFromRepository) {
            _history.insertAll(0, batchMessages);
            conversationsNotifier.commitLoadedRepositoryMessages(
              conversationId!,
              batchMessages,
            );
          } else {
            _loadedUpToIndex = newStart;
          }
        } else if (identical(_controller, currentController)) {
          // A stream completion or conversation change can invalidate the
          // repository request while the controller insertion is pending.
          // Remove its rows if this controller still belongs to the page.
          for (final message in msgs) {
            await currentController.removeMessage(message, animated: false);
          }
        }
      }
    } catch (e, s) {
      debugPrint('[ChatPage] _loadMoreMessages error: $e\n$s');
    } finally {
      // 只清理本代加载的状态：对话切换后新对话的加载可能已在本延迟
      // 期间开始，旧加载的 finally 不能清掉新加载的 _isLoadingMore。
      if (loadGeneration == _loadMoreGeneration) {
        _isLoadingMore = false;
        if (mounted) setState(() {});
      }
      if (identical(_loadMoreCompleter, loadCompleter)) {
        _loadMoreCompleter = null;
      }
      if (!loadCompleter.isCompleted) loadCompleter.complete();
    }
  }

  void _clearConversationView() {
    _invalidateCurrentSearch();
    _searchHistoryConversationId = null;
    _searchHistoryLoadConversationId = null;
    _searchHistoryLoadFuture = null;
    _initialMessageLoadFailed = false;
    // The edit mode and its data-loss warning refer to the previous
    // conversation's messages — stale state would be misleading after the
    // view is cleared. Clearing _editingMessageId makes the composer's
    // didUpdateWidget exit edit mode (and disarm the warning) for the same
    // conversation too (conversationId may not change on an empty reload).
    _editingMessageId = null;
    _editingMessageText = null;
    _editingMessageAttachments = null;
    _showEditWarningOnEntry = false;
    final oldCtrl = _controller;
    _controller = InMemoryChatController();
    _history.clear();
    _hasFullHistoryLoadedInMemory = false;
    _fullHistoryConversationId = null;
    _fullHistoryMessageCount = 0;
    _chatSegments.clear();
    _streamingSearchOccurrenceCache.clear();
    _legacyFullReplySnapshots.clear();
    _legacyFullReplySequences.clear();
    _legacyFullReplyGenerations.clear();
    _reasoningContents.clear();
    _finalizedMessages.clear();
    _convertedStreamingPlaceholderIds.clear();
    _streamingMsgId = null;
    _isStreamingActive = false;
    _messageKeys.clear();
    _expandedErrors.clear();
    _loadedUpToIndex = 0;
    _isLoadingMore = false;
    // 使进行中的加载（可能正卡在 0.5 秒最少显示延迟里）失效：
    // 其插入与 finally 清理都会被 generation 检查跳过。
    _loadMoreGeneration++;
    _hasReachedTopWithoutMore = false;
    // Abort any in-flight initial positioning pass — the view is being
    // cleared, there is nothing left to position.
    _pendingInitialScrollAdjustment = false;
    _initialAdjustStepScheduled = false;
    _initialAdjustChaseFrames = 0;
    // The list is gone — the follow logic's content extent tracker belongs
    // to the previous list.
    _lastFollowContentExtent = null;
    _pendingContentGrowthFollow = false;
    _loadedConversationId = null;
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldCtrl?.dispose();
    });
  }

  Future<void> _retryConversationLoad() async {
    if (!mounted) return;
    setState(() {
      _initialMessageLoadFailed = false;
      _isInitialChatLoadPending = true;
    });
    await _loadConversationMessages();
  }

  void _scheduleReloadAfterBlockingOperation() {
    if (!_reloadAfterLoading || !mounted || _isLoadingMessages) return;
    if (_isModifyingHistory) return;
    _reloadAfterLoading = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadConversationMessages();
    });
  }

  Future<void> _loadConversationMessages() async {
    // Guard: prevent concurrent calls to _loadConversationMessages.
    // Multiple sources can trigger message loading (init, provider
    // listeners for conversationsProvider, activeConversationIdProvider)
    // and without this guard they race — one call might dispose the
    // controller while another is using it, causing null errors.
    if (_isLoadingMessages) {
      _reloadAfterLoading = true;
      await AppLogService.info(
        'ChatPage',
        '[STREAM-LOAD] _loadConversationMessages: already loading, skip',
      );
      final pendingLoad = _messageLoadCompleter;
      if (pendingLoad != null) await pendingLoad.future;
      return;
    }
    // Guard: do NOT reload while editing or retrying — the edit flow
    // truncates _history and would be corrupted by a concurrent reload.
    if (_isModifyingHistory) {
      _reloadAfterLoading = true;
      return;
    }

    // Guard: do NOT reload messages while streaming is active AND history
    // is already populated. The streaming loop relies on _chatSegments and
    // other per-message state that would be cleared by a reload.
    //
    // HOWEVER: if history is empty, the initial load never completed
    // (e.g. conversation data wasn't ready when _initialize ran). In that
    // case we MUST load history now, preserving the streaming state so
    // live segments continue to render while historical messages fill in.
    if (_isStreamingActive && _history.isNotEmpty) {
      await AppLogService.info(
        'ChatPage',
        '[STREAM-LOAD] _loadConversationMessages: streaming active + history has ${_history.length} msgs, skip',
      );
      return;
    }

    _isLoadingMessages = true;
    final loadCompleter = Completer<void>();
    _messageLoadCompleter = loadCompleter;
    final loadGeneration = ++_conversationLoadGeneration;
    String? loadingConversationId;
    try {
      final activeId = ref.read(activeConversationIdProvider);
      loadingConversationId = activeId;
      bool isCurrentLoad() =>
          mounted &&
          loadGeneration == _conversationLoadGeneration &&
          ref.read(activeConversationIdProvider) == activeId;
      final convs = ref.read(conversationsProvider);
      await AppLogService.info(
        'ChatPage',
        '[STREAM-LOAD] _loadConversationMessages: activeId=$activeId convCount=${convs.length}',
      );
      if (activeId == null) {
        await AppLogService.warning(
          'ChatPage',
          '[STREAM-LOAD] activeConversationId is null, skip',
        );
        if (isCurrentLoad()) {
          _clearConversationView();
          if (_isInitialChatLoadPending) {
            setState(() => _isInitialChatLoadPending = false);
          }
        }
        return;
      }
      final conv = convs.where((c) => c.id == activeId).firstOrNull;
      if (conv == null) {
        await AppLogService.warning(
          'ChatPage',
          '未找到 activeConversationId=$activeId 对应的对话',
        );
      }

      final liveHistory = _isStreamingActive
          ? ref.read(chatStreamManagerProvider).historyFor(activeId)
          : const <ChatMessage>[];
      final messages = mergeStreamingHistory(
        conv?.messages ?? const <ChatMessage>[],
        liveHistory,
      );

      if (!isCurrentLoad()) return;
      _initialMessageLoadFailed = false;

      // Restore the active conversation's model selection: the conversation's
      // own record (user choice or seeded assistant default) takes priority,
      // then the assistant's live default, then the first model in the list.
      // 记录可能来自用户在该对话的切换，也可能来自创建时播种的助手默认
      // 模型（[Assistant.defaultModelName]）。
      _restoreActiveConversationModel();

      // Restore per-conversation enabled MCP/built-in tool names.
      // If the conversation has saved tool preferences, use them.
      // Otherwise, default to ALL tools enabled at load time so that
      // built-in remote SSE MCP providers (and user-added MCPs) are
      // immediately visible in the chat page's tool list without
      // requiring the user to manually toggle each one on. Users can
      // still opt-out specific tools via the "工具" panel — the
      // toggled-off state is then persisted into
      // conv.enabledMcpToolNames + conv.hasExplicitEnabledMcpTools on
      // the next save.
      _resolveEnabledToolsForActiveConversation();
      if (messages.isEmpty) {
        if (conv == null && _isInitialChatLoadPending && convs.isEmpty) {
          return;
        }
        _clearConversationView();
        if (_isInitialChatLoadPending && isCurrentLoad()) {
          setState(() => _isInitialChatLoadPending = false);
        }
        return;
      }

      // Save streaming state before clearing, in case we're loading
      // history while a stream is active (_isStreamingActive && _history.isEmpty).
      final savedStreamingMsgId = _isStreamingActive ? _streamingMsgId : null;
      final savedChatSegments = _isStreamingActive
          ? Map<String, List<MessageSegment>>.from(_chatSegments)
          : null;
      final savedFinalizedMessages = _isStreamingActive
          ? Set<String>.from(_finalizedMessages)
          : null;
      final savedReasoningContents = _isStreamingActive
          ? Map<String, List<String>>.from(_reasoningContents)
          : null;
      bool keepLiveStream() =>
          savedStreamingMsgId != null &&
          _isStreamingActive &&
          ref.read(chatStreamManagerProvider).isStreamingFor(activeId);

      // ── Build new controller before swapping to avoid visual flash ──
      // Populate a local controller FIRST with all messages, then atomically
      // swap _controller. The old controller stays alive (and visible) during
      // the entire populate step; the widget only sees the new controller
      // after the final setState() call.
      final newCtrl = InMemoryChatController();
      // Keep oldCtrl for deferred disposal below.
      final loadedHistory = <ChatMessage>[];
      final loadedChatSegments = <String, List<MessageSegment>>{};
      final loadedReasoningContents = <String, List<String>>{};
      // Load all messages into _history (needed for full context in API calls
      // and search), but only insert the last _pageSize messages into the
      // controller for display (lazy loading).
      final msgCount = messages.length;
      await AppLogService.info('ChatPage', '开始加载 $msgCount 条消息到 _history');
      for (final msg in messages) {
        loadedHistory.add(msg);
        // Restore reasoning sections from persisted ChatMessage.
        // Prefer the new multi-section [reasoningSections] field over the
        // legacy single-string [reasoningContent] for backward compatibility.
        if (msg.reasoningSections != null &&
            msg.reasoningSections!.isNotEmpty) {
          loadedReasoningContents[msg.id] = List<String>.from(
            msg.reasoningSections!,
          );
        } else if (msg.reasoningContent != null &&
            msg.reasoningContent!.isNotEmpty) {
          loadedReasoningContents[msg.id] = [msg.reasoningContent!];
        }

        // Build unified segments for the full Agent chain.
        // Build segments from blocks (unified path since v0.4.50).
        // If blocks are absent (periodic persist or old data), build
        // them from legacy fields on the fly.
        // For roundStarts-era messages, REBUILD blocks from the legacy
        // fields instead of trusting the persisted ones: blocks saved
        // before the empty-section fix were built by the empty-skipping
        // legacyToBlocks, whose ordinal ReasoningSegment indices
        // misalign with the raw reasoningSections indices whenever a
        // middle tool round had no reasoning (interior '' placeholder) —
        // the reloaded message then rendered the wrong section (or none).
        // Rebuilding is idempotent for correctly-aligned blocks
        // (compactedAt markers are carried by the legacy toolCalls).
        final rebuiltBlocks = legacyToBlocks(
          reasoningSections: msg.reasoningSections ?? [],
          textChunks: msg.textSections ?? [],
          toolCalls: msg.toolCalls ?? [],
          toolCallRoundStarts: msg.toolCallRoundStarts ?? [],
        );
        rebuiltBlocks.addAll(msg.blocks?.whereType<ErrorBlock>() ?? const []);
        final hasCanonicalFields =
            msg.toolCallRoundStarts != null ||
            ((msg.toolCalls == null || msg.toolCalls!.isEmpty) &&
                !(msg.blocks?.any((block) => block is ToolCallBlock) ??
                    false) &&
                (msg.reasoningSections != null || msg.textSections != null));
        final blocks = hasCanonicalFields
            ? rebuiltBlocks
            : (msg.blocks ?? rebuiltBlocks);
        final segments = blocksToSegments(blocks);
        // Fallback: no textSections, use content as single trailing block
        if (segments.isEmpty && msg.content.isNotEmpty) {
          segments.add(TextSegment(msg.content));
        } else if (msg.textSections == null &&
            msg.content.isNotEmpty &&
            !blocks.any((block) => block is ErrorBlock)) {
          segments.add(TextSegment(msg.content));
        }
        if (segments.isNotEmpty) {
          loadedChatSegments[msg.id] = segments;
        }
      }
      final loadedUpToIndex = loadedHistory.length >= _ChatPageState._pageSize
          ? loadedHistory.length - _ChatPageState._pageSize
          : 0;
      await AppLogService.info(
        'ChatPage',
        '消息加载完成: _history 共 ${loadedHistory.length} 条, '
            'loadedUpToIndex=$loadedUpToIndex',
      );
      for (var i = loadedUpToIndex; i < loadedHistory.length; i++) {
        final msg = loadedHistory[i];
        // When loading during an active stream, skip the streaming
        // message — it is restored separately below as a
        // live Message.text with the current fullReply from the manager.
        if (msg.id == savedStreamingMsgId && keepLiveStream()) continue;
        await newCtrl.insertMessage(
          Message.text(
            id: msg.id,
            authorId: msg.role == 'user' ? _currentUser.id : _aiUser.id,
            text: msg.content,
            createdAt: msg.createdAt,
          ),
        );
      }
      if (!isCurrentLoad()) {
        newCtrl.dispose();
        return;
      }
      await AppLogService.info(
        'ChatPage',
        '控制器消息插入完成，共 ${newCtrl.messages.length} 条',
      );
      if (!isCurrentLoad()) {
        newCtrl.dispose();
        return;
      }
      // ── Atomically swap controllers ──
      final liveStreamStillActive = keepLiveStream();
      if (savedStreamingMsgId != null && !liveStreamStillActive) {
        if (_isStreamingActive) _reloadAfterLoading = true;
        _isStreamingActive = false;
      }
      // Entry or conversation switch: after the swap, position the list so
      // the top of the LAST USER message sits at the top of the viewport
      // (falling back to the bottom when the remaining content fits one
      // screen). Same-conversation reloads (e.g. after a background stream
      // completes) keep the built-in jump-to-bottom, so their behavior is
      // unchanged. A reload landing mid-pass keeps the pass running.
      // (`_history.isEmpty` is defensive: current paths that empty history
      // also reset `_loadedConversationId`, so the first clause already
      // covers them.)
      final isInitialEntryOrSwitch =
          _loadedConversationId != activeId || _history.isEmpty;
      // The stream can finish after topic selection but before this page
      // attaches. Check the history we actually loaded when the list appears.
      final replyId = conv?.completedReplyId;
      if (isInitialEntryOrSwitch &&
          !_isStreamingActive &&
          conv != null &&
          !conv.isManuallyUnread &&
          replyId != null &&
          replyId != conv.lastReadMessageId &&
          loadedHistory.lastOrNull?.id == replyId) {
        _pendingReplyRead = (conversationId: activeId, messageId: replyId);
      }
      _loadedConversationId = activeId;
      _pendingInitialScrollAdjustment =
          isInitialEntryOrSwitch || _pendingInitialScrollAdjustment;
      if (_pendingInitialScrollAdjustment) {
        _initialAdjustStepsTaken = 0;
        _initialAdjustChaseFrames = 0;
        // The list is about to be replaced — the follow logic's content
        // extent tracker belongs to the previous list.
        _lastFollowContentExtent = null;
        _pendingContentGrowthFollow = false;
        // Kick the pass through the scheduler: if a step is already
        // scheduled (reload landing mid-pass), the kick is a no-op and the
        // running chain continues — never two pass frames per frame.
        _scheduleInitialAdjustStep();
      }
      _history
        ..clear()
        ..addAll(loadedHistory);
      final preserveFullHistory =
          _hasFullHistoryLoadedInMemory &&
          _fullHistoryConversationId == activeId &&
          messages.length >= _fullHistoryMessageCount;
      _hasFullHistoryLoadedInMemory = preserveFullHistory;
      if (!preserveFullHistory) {
        _fullHistoryConversationId = null;
        _fullHistoryMessageCount = 0;
      } else {
        _fullHistoryMessageCount = messages.length;
      }
      _chatSegments
        ..clear()
        ..addAll(loadedChatSegments);
      _reasoningContents
        ..clear()
        ..addAll(loadedReasoningContents);
      _finalizedMessages.clear();
      _convertedStreamingPlaceholderIds.clear();
      _legacyFullReplySnapshots.clear();
      _legacyFullReplySequences.clear();
      _legacyFullReplyGenerations.clear();
      _streamingMsgId = null;
      _messageKeys.clear();
      _expandedErrors.clear();
      // 压缩摘要 banner 的展开态是页面级标志：切对话时重置
      // （否则旧对话的展开状态跨对话残留）
      _showCompactionSummary = false;
      // 保留搜索状态（用户正在搜索时后台流完成触发的重载不应
      // 静默关闭搜索）：保留 query 并按新历史重跑匹配；仅当
      // 未在搜索时才清空。
      _searchHistoryConversationId = null;
      _searchHistoryLoadConversationId = null;
      _searchHistoryLoadFuture = null;
      if (_isSearching) {
        final searchQuery = _searchQuery;
        _searchMatches.clear();
        _searchMatchFirstIndexByMessageId.clear();
        _currentMatchIndex = 0;
        if (searchQuery.isNotEmpty) {
          _performSearch(searchQuery);
        }
      } else {
        _liveMarkdownSearchPreviews.clear();
        _searchTextController.clear();
        _isSearching = false;
        _searchQuery = '';
        _searchMatches.clear();
        _searchMatchFirstIndexByMessageId.clear();
        _currentMatchIndex = 0;
      }
      _editingMessageId = null;
      _editingMessageText = null;
      _editingMessageAttachments = null;
      _showEditWarningOnEntry = false;
      _isLoadingMore = false;
      // 使进行中的加载（可能正卡在 0.5 秒最少显示延迟里）失效。
      _loadMoreGeneration++;
      _hasReachedTopWithoutMore = false;
      _loadedUpToIndex = loadedUpToIndex;
      final oldCtrl = _controller;
      _controller = newCtrl;
      // Defer disposing the old controller until after the widget tree
      // has rebuilt (next frame). Between the swap above and setState()
      // below, callbacks may still reference the old controller.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        oldCtrl?.dispose();
      });
      // Restore streaming state that we saved before the clear,
      // so the live streaming UI continues to work while we
      // display the now-loaded historical messages.
      if (savedStreamingMsgId != null && liveStreamStillActive) {
        _streamingMsgId = savedStreamingMsgId;
        _chatSegments.addAll(savedChatSegments!);
        _finalizedMessages.addAll(savedFinalizedMessages!);
        _reasoningContents.addAll(savedReasoningContents!);
        // 从 manager 恢复**最新**推理内容：切换前保存的快照可能过时
        // （切走期间流继续推进），而 provider 推送发生在监听重注册
        // 之前、监听器不会触发——否则推理按钮内容为空/状态错误
        // （按钮显示"思考中"、面板为空），直到流结束重载才恢复。
        final liveReasoning = ref.read(
          streamingReasoningSectionsProvider(activeId),
        );
        if (liveReasoning.isNotEmpty) {
          _reasoningContents[savedStreamingMsgId] = List<String>.from(
            liveReasoning,
          );
          _isReasoningCompletedForMsg[savedStreamingMsgId] = true;
        }

        // Re-insert the streaming placeholder into the new controller.
        // We skipped it during the load loop above (it may not be in DB
        // yet if periodic persist hasn't run), so restore it now as a
        // live Message.text so it renders through the normal textMessageBuilder
        // (gray bubble + segments) instead of textStreamMessageBuilder (raw
        // white-background Markdown). Streaming listeners update segments
        // without copying the full reply into the controller message.
        final inCtrl =
            _controller?.messages.any((m) => m.id == savedStreamingMsgId) ??
            false;
        if (!inCtrl) {
          final restoredFullReply = ref
              .read(chatStreamManagerProvider)
              .fullReplyFor(activeId);
          _controller?.insertMessage(
            Message.text(
              id: savedStreamingMsgId,
              authorId: _aiUser.id,
              text: restoredFullReply,
              createdAt: DateTime.now(),
            ),
          );
        }
        // The persisted copy may contain only an older partial response. Use
        // the restored provider state immediately so the live bubble keeps
        // its complete reasoning/tool/text segments after the controller swap.
        _rebuildLiveSegments(savedStreamingMsgId);
      }
      if (mounted) {
        setState(() {
          if (_isInitialChatLoadPending &&
              ref.read(activeConversationIdProvider) == loadingConversationId) {
            _isInitialChatLoadPending = false;
          }
        });
      }
    } catch (e, s) {
      debugPrint('[ChatPage] _loadConversationMessages error: $e\n$s');
      await AppLogService.error('ChatPage', '加载对话消息失败', e, s);
      if (mounted &&
          loadingConversationId != null &&
          ref.read(activeConversationIdProvider) == loadingConversationId) {
        setState(() {
          _isInitialChatLoadPending = false;
          _initialMessageLoadFailed = true;
        });
      }
    } finally {
      _isLoadingMessages = false;
      if (identical(_messageLoadCompleter, loadCompleter)) {
        _messageLoadCompleter = null;
      }
      if (!loadCompleter.isCompleted) loadCompleter.complete();
      _scheduleReloadAfterBlockingOperation();
    }
  }

  Future<void> _ensureHistoryLoaded(String convId) async {
    final pendingLoad = _messageLoadCompleter;
    if (_isLoadingMessages && pendingLoad != null) {
      await pendingLoad.future;
    }
    if (!mounted || ref.read(activeConversationIdProvider) != convId) return;

    final conversation = ref
        .read(conversationsProvider)
        .where((conversation) => conversation.id == convId)
        .firstOrNull;
    if (conversation != null &&
        conversation.messages.length > _history.length &&
        !_isStreamingActive) {
      await _loadConversationMessages();
    }
  }

  Future<void> _syncHistoryFromProvider({String? capturedConvId}) async {
    if (!mounted) return;
    final convId = capturedConvId ?? ref.read(activeConversationIdProvider);
    if (convId == null || convId.isEmpty) return;
    if (ref.read(activeConversationIdProvider) != convId) return;
    final convs = ref.read(conversationsProvider);
    final conv = convs.where((c) => c.id == convId).firstOrNull;
    if (conv != null && ref.read(activeConversationIdProvider) == convId) {
      final preserveFullHistory =
          _hasFullHistoryLoadedInMemory &&
          _fullHistoryConversationId == convId &&
          conv.messages.length >= _fullHistoryMessageCount;
      final firstVisibleId = _controller?.messages.firstOrNull?.id;
      final firstVisibleIndex = firstVisibleId == null
          ? null
          : conv.messages.indexWhere((message) => message.id == firstVisibleId);
      _history.clear();
      _history.addAll(conv.messages);
      _loadedUpToIndex = firstVisibleIndex != null && firstVisibleIndex > 0
          ? firstVisibleIndex
          : 0;
      _hasFullHistoryLoadedInMemory = preserveFullHistory;
      if (preserveFullHistory) {
        _fullHistoryMessageCount = conv.messages.length;
      } else {
        _fullHistoryConversationId = null;
        _fullHistoryMessageCount = 0;
      }
      // _history 被整体替换：使进行中的加载失效，并同步清除其加载标志。
      _isLoadingMore = false;
      _loadMoreGeneration++;
    }
  }

  /// Resolves the enabled tool names for the active conversation using the
  /// adapter's CURRENT tool definitions (built-in + discovered MCP tools).
  ///
  /// - Conversations with explicit saved prefs keep their saved selection.
  /// - New conversations (no explicit prefs) auto-enable EVERY available
  ///   tool — including MCP tools discovered after the initial message load.
  ///
  /// Called both from [_loadConversationMessages] and after MCP discovery
  /// completes in [_initialize], so that MCP tools discovered asynchronously
  /// are immediately visible and enabled (badge/list show the full count)
  /// instead of staying OFF until the next conversation switch.
  void _resolveEnabledToolsForActiveConversation() {
    final activeId = ref.read(activeConversationIdProvider);
    if (activeId == null) return;
    final convs = ref.read(conversationsProvider);
    final conv = convs.where((c) => c.id == activeId).firstOrNull;
    final convEnabled = (conv != null)
        ? Set<String>.from(conv.enabledMcpToolNames)
        : <String>{};
    final hasExplicitPrefs = conv?.hasExplicitEnabledMcpTools ?? false;
    ref.read(enabledToolNamesProvider.notifier).state = resolveEnabledToolNames(
      allTools: _adapter.getAllToolDefinitions(),
      savedEnabledNames: convEnabled,
      hasExplicitSavedPrefs: hasExplicitPrefs,
    );
  }
}
