part of 'chat_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageStreamingExt on _ChatPageState {
  void _resetNextRequestAccount() {
    _nextRequestAccountId = null;
    _nextRequestAccountName = null;
    _nextRequestAccountConversationId = null;
    _nextRequestAccountModelIdentity = null;
  }

  void _clearNextRequestAccountId() {
    if (_nextRequestAccountId == null &&
        _nextRequestAccountName == null &&
        _nextRequestAccountConversationId == null &&
        _nextRequestAccountModelIdentity == null) {
      return;
    }
    if (mounted) {
      setState(_resetNextRequestAccount);
    } else {
      _resetNextRequestAccount();
    }
  }

  void _attachStreamPage(
    ChatStreamManager manager,
    String convId,
    String msgId,
  ) {
    _detachStreamPage();
    manager.attachStreamPage(convId, msgId, _streamPageOwner);
    _attachedStreamManager = manager;
    _attachedStreamConvId = convId;
    _attachedStreamMsgId = msgId;
    // Keep the identity through cleanup, including streams resumed on re-entry.
    _pendingReplyRead = (conversationId: convId, messageId: msgId);
  }

  void _registerContinuationHandler(
    ChatStreamManager manager,
    String convId,
    String msgId,
  ) {
    manager.setContinuationHandler(convId, (continuation) async {
      if (!mounted || ref.read(activeConversationIdProvider) != convId) {
        return false;
      }
      final pendingLoad = _messageLoadCompleter;
      if (pendingLoad != null) await pendingLoad.future;
      if (!mounted || ref.read(activeConversationIdProvider) != convId) {
        return false;
      }

      final streamController = _controller;
      if (streamController == null) return false;
      final continuationAlreadyVisible = streamController.messages.any(
        (message) => message.id == continuation.id,
      );
      final assistantPlaceholder = streamController.messages
          .where((message) => message.id == msgId)
          .firstOrNull;
      if (assistantPlaceholder != null) {
        await streamController.removeMessage(assistantPlaceholder);
      }
      if (!continuationAlreadyVisible) {
        await streamController.insertMessage(
          Message.text(
            id: continuation.id,
            authorId: _currentUser.id,
            text: continuation.content,
            createdAt: continuation.createdAt,
          ),
        );
      }
      await streamController.insertMessage(
        assistantPlaceholder ??
            Message.text(
              id: msgId,
              authorId: _aiUser.id,
              text: manager.fullReplyFor(convId),
              createdAt: DateTime.now(),
            ),
      );
      return true;
    });
  }

  void _detachStreamPageFor(String convId, String msgId) {
    if (_attachedStreamConvId == convId && _attachedStreamMsgId == msgId) {
      _detachStreamPage();
    }
  }

  void _detachStreamPage({bool clearIfCompleted = false}) {
    final manager = _attachedStreamManager;
    final convId = _attachedStreamConvId;
    final msgId = _attachedStreamMsgId;
    if (manager != null && convId != null && msgId != null) {
      _streamingMarkdownCache.removeWhere(
        (key, _) => key.startsWith('$msgId:'),
      );
      _streamingSearchOccurrenceCache.removeWhere(
        (key, _) => key.startsWith('$msgId:'),
      );
      _livePlainTextFragments.removeWhere(
        (key, _) => key.startsWith('$msgId:'),
      );
      _liveMarkdownSearchPreviews.removeWhere(
        (key, _) => key.startsWith('$msgId:'),
      );
      _liveMarkdownAppendCounts.removeWhere(
        (key, _) => key.startsWith('$msgId:'),
      );
      _legacyFullReplySnapshots.remove('$convId:$msgId');
      _legacyFullReplySequences.remove('$convId:$msgId');
      _legacyFullReplyGenerations.remove('$convId:$msgId');
      manager.detachStreamPage(
        convId,
        msgId,
        _streamPageOwner,
        clearIfCompleted: clearIfCompleted,
      );
    }
    _attachedStreamManager = null;
    _attachedStreamConvId = null;
    _attachedStreamMsgId = null;
  }

  /// Restores the streaming message UI when the page is re-initialized after
  /// having been disposed during active streaming (user navigated away during
  /// generation and came back). Uses per-conversation state from the manager
  /// to restore the correct conversation's streaming content.
  void _restoreStreamingState() {
    final activeConvId = ref.read(activeConversationIdProvider);
    if (activeConvId == null) return;

    final manager = ref.read(chatStreamManagerProvider);
    if (!manager.isStreamingFor(activeConvId)) return;

    final msgId = manager.streamingMsgIdFor(activeConvId);
    if (msgId == null) return;
    _attachStreamPage(manager, activeConvId, msgId);
    _registerContinuationHandler(manager, activeConvId, msgId);

    final fullReply = manager.fullReplyFor(activeConvId);
    final reasoningSections = manager.reasoningSectionsFor(activeConvId);

    AppLogService.info(
        'ChatPage',
        '[STREAM-RESTORE] _restoreStreamingState: conv=$activeConvId msgId=$msgId '
          'fullReplyLen=${fullReply.length} reasoningSectionsLen=${reasoningSections.length}',
    );

    // ── SYNCHRONOUS: immediately set streaming state so that any
    // provider listeners firing during pending async work (e.g. MCP
    // init) do NOT bail out via _rebuildLiveSegments' guard.
    // This prevents the "one-frame render then freeze" re-entry bug.
    _isStreamingActive = true;
    _streamingMsgId = msgId;
    try {
      final restoredTextChunks = manager.publishedTextChunksFor(activeConvId);
      final restoredChunkIndex = restoredTextChunks.length - 1;
      final restoredAppendCount = manager.textChunkAppendCountFor(activeConvId);
      final appendCountKey = '$msgId:$restoredChunkIndex';
      final priorAppendCount = _liveMarkdownAppendCounts[appendCountKey] ?? 0;
      if (restoredAppendCount > priorAppendCount) {
        _liveMarkdownAppendCounts[appendCountKey] = restoredAppendCount;
      }
      ref.read(isStreamingProvider(activeConvId).notifier).state = true;
      ref.read(streamingMsgIdProvider(activeConvId).notifier).state = msgId;
      ref
          .read(streamingReasoningSectionsProvider(activeConvId).notifier)
          .state = List<String>.from(
        reasoningSections,
      );
      // Also restore the remaining segment providers to prevent
      // cross-contamination with stale data from another conversation.
      // roundStarts is set BEFORE toolCalls so that the toolCalls listener's
      // synchronous _rebuildLiveSegments reads the fresh round boundary.
      ref.read(streamingTextSectionsProvider(activeConvId).notifier).state =
          List<String>.from(restoredTextChunks);
      ref
              .read(streamingToolCallRoundStartsProvider(activeConvId).notifier)
          .state = List<int>.from(
        ref
              .read(chatStreamManagerProvider)
            .toolCallRoundStartsFor(activeConvId),
      );
      ref
          .read(streamingToolCallsProvider(activeConvId).notifier)
          .state = List<ToolCallData>.from(
        ref.read(chatStreamManagerProvider).toolCallsFor(activeConvId),
      );
      ref.read(streamingHasFirstTokenProvider(activeConvId).notifier).state =
          ref.read(chatStreamManagerProvider).hasFirstTokenFor(activeConvId);
      ref.read(streamingReasoningProvider(activeConvId).notifier).state = ref
          .read(chatStreamManagerProvider)
          .reasoningBufferFor(activeConvId);
    } catch (e) {
      debugPrint('[ChatPage] _restoreStreamingState provider set failed: $e');
    }

    // Restore reasoning sections map for backward compatibility
    if (reasoningSections.isNotEmpty) {
      _reasoningContents[msgId] = List.of(reasoningSections);
    }
    if (reasoningSections.isNotEmpty) {
      _isReasoningCompletedForMsg[msgId] = _restoredThoughtComplete(
        activeConvId,
        reasoningSections,
      );
    }

    // ── POST-FRAME: deferred controller + UI work
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Wait for the initial history load to finish before touching the
      // controller. Otherwise the streaming message could be inserted
      // into the pre-load controller, which _loadConversationMessages is
      // about to replace and dispose — losing the message entirely if the
      // background stream completes in the meantime.
      final pendingLoad = _messageLoadCompleter;
      if (pendingLoad != null) await pendingLoad.future;

      if (!mounted ||
          ref.read(activeConversationIdProvider) != activeConvId ||
          _streamingMsgId != msgId ||
          !manager.isStreamingFor(activeConvId) ||
          manager.streamingMsgIdFor(activeConvId) != msgId) {
        return;
      }
      // Also activate the conversation in the manager so provider updates
      // from the manager's throttle loop reach this page's listeners.
      manager.activateConversation(activeConvId);

      // Check if _loadConversationMessages' primary restore path already
      // inserted this message into the new controller. If so, keep the
      // already-built segments and skip inserting a duplicate — which
      // would create two Message widgets with the same id, doubling the
      // streaming bubble. (While the stream is live, the load loop always
      // skips the streaming message's DB copy, so any existing instance
      // in the controller is the live Message.text from the restore path.)
      final restoreController = _controller;
      final alreadyInController =
          restoreController?.messages.any((m) => m.id == msgId) ?? false;

      if (!alreadyInController) {
        // Ensure a segments entry exists for the bubble, but keep any
        // segments a build() listener already rebuilt while the message
        // was absent from the controller.
        _chatSegments.putIfAbsent(msgId, () => []);
        // Insert directly as Message.text so it renders through the
        // normal textMessageBuilder (gray bubble + segments) instead of
        // textStreamMessageBuilder (raw white-background Markdown).
        // This fallback insertion happens only when async restore left the
        // message out of the replacement controller. Seed the restored text
        // so the re-entry bubble is immediately complete.
        final latestFullReply = manager.fullReplyFor(activeConvId);
        restoreController
            ?.insertMessage(
          Message.text(
            id: msgId,
            authorId: _aiUser.id,
            text: latestFullReply,
            createdAt: DateTime.now(),
          ),
        )
            .then((_) {
          if (!mounted ||
              _controller != restoreController ||
              ref.read(activeConversationIdProvider) != activeConvId ||
              !manager.isStreamingFor(activeConvId) ||
              manager.streamingMsgIdFor(activeConvId) != msgId) {
            return;
          }
          _rebuildLiveSegments(msgId);
          setState(() {});
        });
      } else {
        AppLogService.info(
          'ChatPage',
          '[STREAM-RESTORE] msgId=$msgId already in controller (loaded from DB by _loadConversationMessages), skipping duplicate insert',
        );
        _rebuildLiveSegments(msgId);
        setState(() {});
      }
    });
  }

  /// Handles the case where a background stream completes while this page
  /// instance is showing it (e.g. the user navigated away during streaming
  /// and came back — the original [_startStreaming] future belongs to the
  /// disposed page instance and never runs its post-stream cleanup here).
  ///
  /// Detected via [streamingConversationsProvider]: when the current
  /// conversation leaves the streaming set, the stream is done. This method
  /// clears local streaming state + providers and reloads the finalized
  /// message from the DB (which now carries [toolCallRoundStarts] for
  /// correct multi-tool grouping).
  Future<void> _handleStreamCompletion() async {
    if (!mounted) return;
    // Guard: in the NORMAL (non-re-entry) case, _startStreaming's post-stream
    // code runs synchronously after the manager returns and sets
    // _isStreamingActive = false BEFORE this post-frame callback fires. So if
    // it's already false, the normal path handled cleanup — skip to avoid a
    // wasteful DB reload + visual flicker. In the RE-ENTRY case, no
    // _startStreaming ran for this page instance, so _isStreamingActive stays
    // true and we run the cleanup here.
    if (!_isStreamingActive) return;
    final msgId = _streamingMsgId;
    final convId = ref.read(activeConversationIdProvider);
    AppLogService.info(
      'ChatPage',
      '[STREAM-COMPLETION] _handleStreamCompletion: detected background stream completion for msgId=$msgId',
    );

    _isStreamingActive = false;
    _settlingTurnId = msgId;
    _streamingMsgId = null;
    if (msgId != null) _convertedStreamingPlaceholderIds.remove(msgId);
    _detachStreamPage();
    try {
      if (convId != null) {
        ref.read(isStreamingProvider(convId).notifier).state = false;
        ref.read(streamingMsgIdProvider(convId).notifier).state = null;
        ref.read(streamingFullReplyProvider(convId).notifier).state = '';
        ref.read(streamingHasFirstTokenProvider(convId).notifier).state = false;
        ref.read(streamingReasoningProvider(convId).notifier).state = '';
        ref.read(streamingReasoningAppendProvider(convId).notifier).state =
            null;
        ref.read(streamingReasoningSectionsProvider(convId).notifier).state =
            [];
        ref.read(streamingToolCallsProvider(convId).notifier).state = [];
        ref.read(streamingTextSectionsProvider(convId).notifier).state = [''];
        ref.read(streamingTextAppendProvider(convId).notifier).state = null;
        ref.read(streamingToolCallRoundStartsProvider(convId).notifier).state =
            [];
      }
    } catch (e) {
      debugPrint('[ChatPage] _handleStreamCompletion provider cleanup: $e');
    }
    // Keep the finalized message visible while the reload happens; the
    // reload will replace _chatSegments from the persisted message (which
    // carries toolCallRoundStarts, so multi-tool grouping is correct).
    if (msgId != null) _finalizedMessages.add(msgId);
    if (msgId != null) {
      _liveMarkdownSearchPreviews.removeWhere(
        (key, _) => key.startsWith('$msgId:'),
      );
      _liveMarkdownAppendCounts.removeWhere(
        (key, _) => key.startsWith('$msgId:'),
      );
      if (convId != null) {
        _legacyFullReplySnapshots.remove('$convId:$msgId');
        _legacyFullReplySequences.remove('$convId:$msgId');
        _legacyFullReplyGenerations.remove('$convId:$msgId');
      }
    }
    // Reload from DB. _loadConversationMessages is now unguarded because
    // _isStreamingActive is false. It clears _chatSegments / _finalizedMessages
    // and rebuilds from the persisted message (including toolCallRoundStarts).
    await _loadConversationMessages();
    if (mounted) setState(() {});
  }

  Future<StreamResult?> _startStreaming(
    String text, {
    VoidCallback? onRegistered,
    String? capturedConvId,
    List<ChatMessage>? historyOverride,
    List<ChatMessage>? requestHistoryOverride,
    List<ChatMessage>? historyOnSuccess,
    bool replaceHistoryOnError = false,
    List<String> manualSkillIds = const [],
    Map<String, String> manualSkillContentSnapshots = const {},
    String manualSkillPrompt = '',
    Map<String, String> manualSkillNames = const {},
  }) async {
    final effectiveConvId =
        capturedConvId ?? ref.read(activeConversationIdProvider) ?? '';
    final manager = ref.read(chatStreamManagerProvider);
    // 解析本次发送实际使用的助手：对话绑定的助手优先（创建时按
    // assistantId 绑定并持久化；全局搜索等入口可能绕过"选择助手"页面
    // 直接打开其它助手的对话，此时对话的绑定才是权威），其次回退到
    // 会话当前选择的助手（旧数据中未绑定助手的对话语义），最后兜底
    // 默认助手——绝不静默退化为"无系统提示词"的请求。
    final assistants = ref.read(assistantProvider);
    final conv = ref
        .read(conversationsProvider)
        .where((c) => c.id == effectiveConvId)
        .firstOrNull;
    final selectedAssistant = resolveAssistantForSend(
      conversationAssistantId: conv?.assistantId,
      sessionAssistant: ref.read(selectedAssistantProvider),
      assistants: assistants,
    );
    if (selectedAssistant != null) {
      _adapter.setAssistantPrompt(
        selectedAssistant.prompt,
        convId: effectiveConvId,
      );
      _adapter.setAssistantSettings(
        selectedAssistant.settings,
        convId: effectiveConvId,
      );
      _adapter.setAssistantCustomParams(
        selectedAssistant.settings.customParameters,
        convId: effectiveConvId,
      );
    } else {
      _adapter.setAssistantPrompt(null, convId: effectiveConvId);
      _adapter.setAssistantSettings(null, convId: effectiveConvId);
      _adapter.setAssistantCustomParams(null, convId: effectiveConvId);
    }
    final entriesState = ref.read(providerEntriesProvider);
    final allTools = _adapter.getAllToolDefinitions();
    var availableTools = allTools
        .where((tool) {
          final configId =
              _adapter.mcpConfigIdForToolName(tool.name) ??
          mcpConfigIdForToolName(tool.name, entriesState);
      return assistantAllowsTool(
            selectedAssistant,
            tool.name,
            mcpConfigId: configId,
          ) &&
          toolIsGloballyAvailable(
            tool.name,
            entriesState,
            mcpConfigId: configId,
          );
        })
        .toList(growable: false);
    final authorizedSkillIds = selectedAssistant == null
        ? const <String>{}
        : await CapabilityPermissionStore.instance.allowedSkillIdsFor(
            selectedAssistant,
          );
    final canOfferSkillTool =
        selectedAssistant != null &&
        authorizedSkillIds.isNotEmpty &&
        assistantAllowsTool(selectedAssistant, kLoadSkillToolName) &&
        toolIsGloballyAvailable(kLoadSkillToolName, entriesState) &&
        availableTools.every((tool) => tool.name != kLoadSkillToolName);
    if (canOfferSkillTool) {
      try {
        final allowedIds = authorizedSkillIds;
        final skills = (await SkillToolService.availableSkillCatalog(
          assistantSkills: selectedAssistant.skills,
        ))
            .where((skill) => allowedIds.contains(skill.id))
            .toList(growable: false);
        if (skills.isNotEmpty) {
          final skillTool = SkillToolService.definitionForCatalog(skills);
          if (manualSkillPrompt.length + skillTool.description.length <=
              SkillToolService.maxManualPromptChars) {
            availableTools = [...availableTools, skillTool];
          }
        }
      } catch (_) {
        // Keep manual selection available when the library cannot be read.
      }
    }
    final filteredTools = availableTools.where((tool) {
      final configId =
          _adapter.mcpConfigIdForToolName(tool.name) ??
              mcpConfigIdForToolName(tool.name, entriesState);
          return assistantAllowsTool(
                selectedAssistant,
                tool.name,
                mcpConfigId: configId,
              ) &&
              toolIsGloballyAvailable(
                tool.name,
                entriesState,
                mcpConfigId: configId,
              );
    }).toList();
    final manualSkillIdsAllowed = manualSkillIds
        .where(authorizedSkillIds.contains)
        .toSet();
    // Treat the manual prompt and its receipts atomically if access changed.
    if (manualSkillIdsAllowed.length != manualSkillIds.toSet().length ||
        manualSkillIdsAllowed.any(
          (id) => manualSkillContentSnapshots[id]?.isNotEmpty != true,
        )) {
      manualSkillIdsAllowed.clear();
    }
    final scopedManualSkillPrompt = manualSkillIdsAllowed.isEmpty
        ? ''
        : manualSkillPrompt;
    final reasoning = ref.read(reasoningEnabledProvider);
    final reasoningEffort = ref.read(reasoningEffortProvider);
    final reasoningParamValues = ref.read(reasoningParamValuesProvider);
    final storedCustomParamValues = ref.read(customParamValuesProvider);
    final customParamValues = storedCustomParamValues == null
        ? null
        : Map<String, String>.from(storedCustomParamValues);
    if (customParamValues != null) {
      for (final param in _adapter.customParams.where(
        (p) => p.type == 'json',
      )) {
        if (!customParamValues.containsKey(param.paramName)) continue;
        if (param.defaultValue.trim().isEmpty) {
          customParamValues.remove(param.paramName);
        } else {
          customParamValues[param.paramName] = param.defaultValue;
        }
      }
    }
    final histBefore = historyOverride ?? List<ChatMessage>.from(_history);
    // Guard: only block if THIS conversation is streaming, not another.
    if (ref.read(streamingConversationsProvider).contains(effectiveConvId)) {
      return null;
    }

    await AppLogService.info(
      'ChatPage',
      '开始流式请求, capturedConvId=$capturedConvId',
    );
    if (mounted && ref.read(activeConversationIdProvider) != effectiveConvId) {
      return null;
    }
    final aiMsgId = 'a${DateTime.now().microsecondsSinceEpoch}';
    _keptOpenTurnId = null;
    _settlingTurnId = null;
    _streamingMsgId = aiMsgId;
    _chatSegments[aiMsgId] = [];
    _reasoningContents[aiMsgId] = [];

    // 1. Insert streaming placeholder message into the controller
    final streamController = _controller;
    final placeholder = Message.textStream(
      id: aiMsgId,
      authorId: _aiUser.id,
      createdAt: DateTime.now(),
      streamId: aiMsgId,
    );
    if (mounted) {
      await streamController?.insertMessage(placeholder);
    }
    if (mounted && ref.read(activeConversationIdProvider) != effectiveConvId) {
      await streamController?.removeMessage(placeholder);
      if (_streamingMsgId == aiMsgId) {
        _isStreamingActive = false;
        _streamingMsgId = null;
      }
      ref.read(isStreamingProvider(effectiveConvId).notifier).state = false;
      return null;
    }

    // Delegate streaming to ChatStreamManager (runs background loop).
    // Uses effectiveConvId (declared above) for the guard + manager call.
    await AppLogService.info(
      'ChatPage',
      '[STREAM-SEND] _startStreaming: sending to manager, historyLen=${histBefore.length}, convId=$effectiveConvId',
    );
    if (mounted && ref.read(activeConversationIdProvider) != effectiveConvId) {
      await streamController?.removeMessage(placeholder);
      if (_streamingMsgId == aiMsgId) {
        _isStreamingActive = false;
        _streamingMsgId = null;
      }
      ref.read(isStreamingProvider(effectiveConvId).notifier).state = false;
      return null;
    }
    // Advertise a stoppable stream immediately before manager registration.
    // startStreaming registers its state synchronously before its first await,
    // so Stop can never race ahead of the state that cancel() needs to mark.
    ref.read(isStreamingProvider(effectiveConvId).notifier).state = true;
    _isStreamingActive = true;
    if (mounted) setState(() {});
    _registerContinuationHandler(manager, effectiveConvId, aiMsgId);

    final requestModelIdentity = _adapter.routedModelIdentityForAssistant(
      selectedAssistant,
      entriesState,
    );
    final selectedAccountId =
        _nextRequestAccountConversationId == effectiveConvId &&
                _nextRequestAccountModelIdentity == requestModelIdentity
            ? _nextRequestAccountId
            : null;
    _clearNextRequestAccountId();

    late final StreamResult result;
    try {
      final streamFuture = manager.startStreaming(
        text: text,
        convId: effectiveConvId,
        history: histBefore,
        requestHistoryOverride: requestHistoryOverride,
        historyOnSuccess: historyOnSuccess,
        replaceHistoryOnError: replaceHistoryOnError,
        tools: filteredTools,
        manualSkillIds: manualSkillIdsAllowed.toList(),
        manualSkillNames: manualSkillNames,
        authorizedSkillIds: authorizedSkillIds,
        skillPrompt: scopedManualSkillPrompt,
        assistant: selectedAssistant,
        selectedAccountId: selectedAccountId,
        reasoning: reasoning,
        reasoningEffort: reasoningEffort,
        reasoningParamValues: reasoningParamValues,
        customParamValues: customParamValues,
        streamingMsgId: aiMsgId,
        userInitiated: true,
      );
      _attachStreamPage(manager, effectiveConvId, aiMsgId);
      onRegistered?.call();
      result = await streamFuture;
    } catch (_) {
      _detachStreamPageFor(effectiveConvId, aiMsgId);
      if (_streamingMsgId == aiMsgId) {
        _streamingMsgId = null;
        _isStreamingActive = false;
      }
      _convertedStreamingPlaceholderIds.remove(aiMsgId);
      try {
        await streamController?.removeMessage(placeholder);
        await _removeMessageFromController(aiMsgId);
      } catch (cleanupError) {
        debugPrint(
          '[ChatPage] failed stream placeholder cleanup: $cleanupError',
        );
      }
      try {
        manager.recoverUnexpectedStreamFailure(effectiveConvId, aiMsgId);
      } catch (cleanupError) {
        debugPrint('[ChatPage] failed manager stream cleanup: $cleanupError');
      }
      if (mounted) setState(() {});
      rethrow;
    }
    final finalMsg = result.assistantMessage;
    _detachStreamPageFor(effectiveConvId, aiMsgId);

    if (!mounted) return result;

    // ── Post-stream completion ──
    // CRITICAL: Update _history FIRST, before any debug/log calls that
    // could throw and prevent the update. Without this, the next message
    // sees stale _history missing previous assistant messages.
    // Guard: only update if the user is still viewing this conversation.
    // If they switched away mid-stream, _history now holds the OTHER
    // conversation's data and overwriting it would corrupt the display.
    final pageOwnedStream =
        _streamingMsgId == aiMsgId &&
        ref.read(activeConversationIdProvider) == effectiveConvId;
    // Stop clears the page-owned id immediately so an aborted manager result
    // cannot overwrite the live partial response with an incomplete result.
    // Once the real manager returns its persisted cancellation message, apply
    // that result too; otherwise edit/regenerate leaves _history stale after
    // the stop and subsequent actions cannot find the newly saved message.
    final finalizedStoppedStream =
        _streamingMsgId == null &&
        result.assistantMessage?.isError == true &&
        ref.read(activeConversationIdProvider) == effectiveConvId;
    final shouldApplyStreamResult = pageOwnedStream || finalizedStoppedStream;
    if (shouldApplyStreamResult) {
      _history.clear();
      _history.addAll(result.history);
      await _removeOrphanMessagesFromController();
    }

    // Clear the local streaming flag IMMEDIATELY (before any await below)
    // so the streamingConversationsProvider listener's post-frame callback
    // (_handleStreamCompletion, guard: `if (!_isStreamingActive) return;`)
    // sees false and skips — avoiding a wasteful DB reload + visual flicker
    // in the normal (non-re-entry) completion path.
    if (shouldApplyStreamResult) {
      _settlingTurnId = _streamingMsgId;
      _streamingMsgId = null;
      _isStreamingActive = false;
      _convertedStreamingPlaceholderIds.remove(aiMsgId);
    }

    // Clean up local streaming state and providers. Do not clear providers
    // belonging to a replacement stream for the same conversation.
    final currentStreamMsgId = manager.streamingMsgIdFor(effectiveConvId);
    final canClearProviders =
        currentStreamMsgId == null || currentStreamMsgId == aiMsgId;
    if (canClearProviders) {
      try {
        ref.read(isStreamingProvider(effectiveConvId).notifier).state = false;
        ref.read(streamingMsgIdProvider(effectiveConvId).notifier).state = null;
        ref.read(streamingFullReplyProvider(effectiveConvId).notifier).state =
            '';
        ref
            .read(streamingHasFirstTokenProvider(effectiveConvId).notifier)
                .state =
            false;
        ref.read(streamingReasoningProvider(effectiveConvId).notifier).state =
            '';
        ref
                .read(
                  streamingReasoningAppendProvider(effectiveConvId).notifier,
                )
                .state =
            null;
        ref
                .read(
                  streamingReasoningSectionsProvider(effectiveConvId).notifier,
                )
                .state =
            [];
        ref.read(streamingToolCallsProvider(effectiveConvId).notifier).state =
            [];
        ref
            .read(streamingTextSectionsProvider(effectiveConvId).notifier)
            .state = [
          '',
        ];
        ref
            .read(
                  streamingToolCallRoundStartsProvider(effectiveConvId)
                      .notifier,
                )
                .state =
            [];
      } catch (e) {
        debugPrint('[ChatPage] post-stream provider cleanup failed: $e');
      }
    }

    // Log stream completion for diagnostics
    try {
      await AppLogService.info(
          'ChatPage',
          '[STREAM-END] _startStreaming completed: result.history.length=${result.history.length}, '
            'toolCalls=${result.toolCalls.length}, roundStarts=${result.toolCallRoundStarts}',
      );
    } catch (_) {}

    // Update the controller: replace streaming placeholder with final message
    if (shouldApplyStreamResult &&
        mounted &&
        ref.read(activeConversationIdProvider) == effectiveConvId) {
      if (finalMsg != null) {
        // Round boundaries are persisted on finalMsg.toolCallRoundStarts
        // (set by the manager during streaming). _buildFinalSegments reads
        // them from the message directly — no local map needed.

        // Update the streaming placeholder to show the final text
        _controller?.updateMessage(
          placeholder,
          Message.text(
            id: finalMsg.id,
            authorId: _aiUser.id,
            text: finalMsg.content,
            createdAt: finalMsg.createdAt,
          ),
        );

        // Build a unified segments list representing the full Agent chain:
        // Reasoning → ToolCall → Reasoning → ... → Text (answer)
        // This preserves reasoning visibility alongside tool calls and text.
        _buildFinalSegments(finalMsg);
      } else {
        // 无任何内容产出（如纯思考期取消、空回复）：移除流式占位符，
        // 否则 spinner 气泡会残留到下次重新加载；同时清理本次会话
        // 内的分段/推理缓存条目（切换对话时会统一清除）。
        await _controller?.removeMessage(placeholder);
        _chatSegments.remove(aiMsgId);
        _streamingMarkdownCache.removeWhere(
          (key, _) => key.startsWith('$aiMsgId:'),
        );
        _streamingSearchOccurrenceCache.removeWhere(
          (key, _) => key.startsWith('$aiMsgId:'),
        );
        _livePlainTextFragments.removeWhere(
          (key, _) => key.startsWith('$aiMsgId:'),
        );
        _reasoningContents.remove(aiMsgId);
        _isReasoningCompletedForMsg.remove(aiMsgId);
      }
      setState(() {});
    }
    return result;
  }

  /// Builds the final [_chatSegments] entry for a completed assistant message.
  void _buildFinalSegments(ChatMessage msg) {
    _streamingMarkdownCache.removeWhere(
      (key, _) => key.startsWith('${msg.id}:'),
    );
    _streamingSearchOccurrenceCache.removeWhere(
      (key, _) => key.startsWith('${msg.id}:'),
    );
    _livePlainTextFragments.removeWhere(
      (key, _) => key.startsWith('${msg.id}:'),
    );
    _liveMarkdownSearchPreviews.removeWhere(
      (key, _) => key.startsWith('${msg.id}:'),
    );
    _liveMarkdownAppendCounts.removeWhere(
      (key, _) => key.startsWith('${msg.id}:'),
    );
    _legacyFullReplySnapshots.removeWhere(
      (key, _) => key.endsWith(':${msg.id}'),
    );
    _legacyFullReplySequences.removeWhere(
      (key, _) => key.endsWith(':${msg.id}'),
    );
    _legacyFullReplyGenerations.removeWhere(
      (key, _) => key.endsWith(':${msg.id}'),
    );
    _chatSegments[msg.id] = _restoreSegments(msg, _reasoningContents);
    _finalizedMessages.add(msg.id);
    _isReasoningCompletedForMsg[msg.id] = true;
  }

  // An earlier tool round may already have published intermediate text.
  // Only the active round's own text seals its thought on re-entry.
  bool _restoredThoughtComplete(String convId, List<String> sections) {
    if (sections.isEmpty || sections.last.isEmpty) return true;
    final index = sections.length - 1;
    if (index == 0 && ref.read(streamingHasFirstTokenProvider(convId)))
      return true;
    final chunks = ref.read(streamingTextSectionsProvider(convId));
    final delta = ref.read(streamingTextAppendProvider(convId));
    return (index < chunks.length && chunks[index].isNotEmpty) ||
        (delta != null && delta.chunkIndex >= index && delta.text.isNotEmpty);
  }

  /// Rebuilds the live [_chatSegments] for [msgId] by reading current
  /// provider state and using the same interleaving logic as post-stream.
  void _rebuildLiveSegments(String msgId) {
    if (!_isStreamingActive) return;
    if (_finalizedMessages.contains(msgId)) return;

    final convId = ref.read(activeConversationIdProvider);
    if (convId == null) return;

    final segments = buildAgentChainSegments(
      reasoningSections:
          _reasoningContents[msgId] ??
          ref.read(streamingReasoningSectionsProvider(convId)),
      textChunks: ref.read(streamingTextSectionsProvider(convId)),
      toolCalls: ref.read(streamingToolCallsProvider(convId)),
      isLastReasoningStreaming: !(_isReasoningCompletedForMsg[msgId] ?? false),
      toolCallRoundStarts: ref.read(
        streamingToolCallRoundStartsProvider(convId),
      ),
    );

    // Markdown updates arrive as deltas without publishing a full text-section
    // snapshot on every throttle tick. Preserve the active renderer segment
    // when unrelated reasoning/tool providers trigger a segment rebuild.
    final activeMarkdown = (_chatSegments[msgId] ?? const <MessageSegment>[])
        .whereType<TextSegment>()
        .where((segment) => segment.liveMarkdownAppend != null);
    for (final liveSegment in activeMarkdown) {
      final index = segments.lastIndexWhere(
        (segment) =>
            segment is TextSegment &&
            segment.chunkIndex == liveSegment.chunkIndex,
      );
      if (index >= 0) {
        segments[index] = liveSegment;
      } else {
        segments.add(liveSegment);
      }
    }

    _chatSegments[msgId] = segments;
  }

  /// Replaces only the final growing text section after a throttled text
  /// update. The sealed reasoning, text, and tool segments keep their object
  /// identity so their Markdown widgets can reuse the existing parse tree.
  bool _updateLiveTextSegment(String msgId, List<String> textChunks) {
    if (textChunks.isEmpty) return false;
    final segments = _chatSegments[msgId];
    if (segments == null) return false;
    final chunkIndex = textChunks.length - 1;
    final segmentIndex = segments.lastIndexWhere(
      (segment) => segment is TextSegment && segment.chunkIndex == chunkIndex,
    );
    if (segmentIndex == -1) return false;

    final updated = List<MessageSegment>.of(segments);
    updated[segmentIndex] = TextSegment(
      textChunks[chunkIndex],
      chunkIndex: chunkIndex,
    );
    _chatSegments[msgId] = updated;
    return true;
  }

  void _stopStreaming() {
    final stoppedMsgId = _streamingMsgId;
    final convId = ref.read(activeConversationIdProvider);
    // Stop can be the only transition out of a restored live thought.
    // Capture the manager's pending deltas before cancel detaches it.
    if (stoppedMsgId != null && convId != null) {
      _sealReasoning(stoppedMsgId, convId);
    }
    _isStreamingActive = false;
    _streamingMsgId = null;
    if (stoppedMsgId != null) {
      _convertedStreamingPlaceholderIds.remove(stoppedMsgId);
    }
    try {
      ref.read(chatStreamManagerProvider).cancel(convId);
      // Render the partial response and interruption error immediately. The
      // manager finalizes persistence independently; clearing the page-owned
      // id leaves the normal history reload to read that saved result instead
      // of replacing this live message with an incomplete result object.
      if (stoppedMsgId != null && convId != null && _controller != null) {
        final partial = ref
            .read(chatStreamManagerProvider)
            .fullReplyFor(convId);
        final textChunks = ref
            .read(chatStreamManagerProvider)
            .textChunksFor(convId);
        final segments = List<MessageSegment>.from(
          _chatSegments[stoppedMsgId] ?? const [],
        );
        // Stop can precede the next throttled delta, including the first
        // one after a tool. Keep the rendered reply and its actions in sync.
        for (var i = 0; i < segments.length; i++) {
          final segment = segments[i];
          if (segment is! TextSegment) continue;
          final index = segment.chunkIndex;
          if (index != null && index < textChunks.length) {
            segments[i] = TextSegment(textChunks[index], chunkIndex: index);
          }
        }
        if (textChunks.isNotEmpty &&
            textChunks.last.isNotEmpty &&
            !segments.whereType<TextSegment>().any(
              (s) => s.chunkIndex == textChunks.length - 1,
            )) {
          segments.add(
            TextSegment(textChunks.last, chunkIndex: textChunks.length - 1),
          );
        }
        final legacyKey = '$convId:$stoppedMsgId';
        final legacySnapshot = _legacyFullReplySnapshots[legacyKey];
        if (legacySnapshot != null) {
          final textIndex = segments.lastIndexWhere(
            (segment) => segment is TextSegment && segment.chunkIndex == 0,
          );
          final canonicalSegment = TextSegment(legacySnapshot, chunkIndex: 0);
          if (textIndex >= 0) {
            segments[textIndex] = canonicalSegment;
          } else {
            segments.add(canonicalSegment);
          }
          _legacyFullReplySnapshots.remove(legacyKey);
          _legacyFullReplySequences.remove(legacyKey);
          _legacyFullReplyGenerations.remove(legacyKey);
        }
        _chatSegments[stoppedMsgId] = segments;
        _liveMarkdownSearchPreviews.removeWhere(
          (key, _) => key.startsWith('$stoppedMsgId:'),
        );
        _liveMarkdownAppendCounts.removeWhere(
          (key, _) => key.startsWith('$stoppedMsgId:'),
        );
        if (!segments.any((segment) => segment is ErrorSegment)) {
          segments.add(
            ErrorSegment(AppLocalizations.of(context)!.chatErrorCancelled),
          );
        }
        _chatSegments[stoppedMsgId] = segments;
        _controller?.updateMessage(
          Message.textStream(
            id: stoppedMsgId,
            authorId: _aiUser.id,
            streamId: stoppedMsgId,
          ),
          Message.text(id: stoppedMsgId, authorId: _aiUser.id, text: partial),
        );
        if (mounted) setState(() {});
      }
      // Keep the manager's streaming set entry until its cancelled result is
      // persisted. The send guard uses this set and prevents a fast resend
      // from replacing the cancelled state before its partial/error is saved.
    } catch (e) {
      debugPrint('[ChatPage] _stopStreaming cancel error: $e');
    }
    try {
      final convId = ref.read(activeConversationIdProvider);
      if (convId != null) {
        ref.read(isStreamingProvider(convId).notifier).state = false;
        ref.read(streamingMsgIdProvider(convId).notifier).state = null;
        ref.read(streamingFullReplyProvider(convId).notifier).state = '';
        ref.read(streamingHasFirstTokenProvider(convId).notifier).state = false;
        ref.read(streamingReasoningProvider(convId).notifier).state = '';
        ref.read(streamingReasoningAppendProvider(convId).notifier).state =
            null;
        ref.read(streamingReasoningSectionsProvider(convId).notifier).state =
            [];
        ref.read(streamingToolCallsProvider(convId).notifier).state = [];
        ref.read(streamingTextSectionsProvider(convId).notifier).state = [''];
        ref.read(streamingTextAppendProvider(convId).notifier).state = null;
        ref.read(streamingToolCallRoundStartsProvider(convId).notifier).state =
            [];
      }
    } catch (e) {
      debugPrint('[ChatPage] _stopStreaming provider cleanup error: $e');
    }
  }
}
