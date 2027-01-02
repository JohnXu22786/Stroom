part of 'chat_stream_manager.dart';

extension _ChatStreamManagerFinalizeExt on ChatStreamManager {
  /// Post-stream processing: captures raw request/response data, updates
  /// usage metrics, marks interrupted tools, builds and persists the
  /// assistant message, completes the result, and cleans up stream state.
  ///
  /// Called once at the end of [ChatStreamManager.startStreaming] after the
  /// stream loop has finished (including the finally-block flush).
  Future<StreamResult> _completeStream({
    required _ConversationStreamState state,
    required String convId,
    required Object? streamError,
    required ChatService? snappedChatService,
    required List<String> finalTextChunks,
    required Stopwatch operationClock,
  }) async {
    // Deliver any sub-throttle reasoning tail before the stream state is
    // cleared. Normal section-end events flush this same delta earlier.
    final reasoningTail = state.takeReasoningAppend();
    if (reasoningTail != null) {
      _pushToProvider(convId, streamingReasoningAppendProvider, reasoningTail);
    }

    // The final segments are already public. Remember a visible frame even
    // if the page goes away while the last checkpoint is being written.
    var seenBeforeSave = false;
    final replyId = state.streamingMsgId;
    final hasLiveText = finalTextChunks.any((chunk) => chunk.isNotEmpty);
    if (replyId != null &&
        _streams[convId] == state &&
        streamError == null &&
        !state.cancelledByUser &&
        state.generatedImages.isEmpty &&
        (hasLiveText ||
            state.accumulatedToolCalls.isNotEmpty ||
            state.reasoningSections.any((section) => section.isNotEmpty))) {
      _setProvider(finishingReplyProvider(convId), (
        messageId: replyId,
        hasText: hasLiveText,
        acknowledge: () {
          seenBeforeSave = true;
        },
      ));
    }

    // Timer cancellation prevents future callbacks but does not wait for a
    // partial write already in progress. Let it finish before building the
    // full-history snapshot so the two large saves do not overlap.
    try {
      await state._periodicPersistFuture;
    } catch (e) {
      _logSafeWarning(e, OperationLogStage.writing);
    }

    // Capture request/response raw data from the ChatService instance
    // that was active when this stream started (snapped above). Using
    // the snapped reference is critical: adapter.currentChatService may
    // have been replaced mid-stream by a page re-entry calling configure()
    // or selectModel(). Reading through the replaced service returns null.
    Map<String, dynamic>? rawRequestCapture;
    Map<String, dynamic>? rawResponseCapture;
    try {
      final reqBody = state.requestBodySnapshot;
      final headers = snappedChatService?.lastRequestHeaders;
      final url = snappedChatService?.lastRequestUrl;
      if (reqBody != null || headers != null || url != null) {
        rawRequestCapture = {};
        if (url != null) rawRequestCapture['url'] = url;
        if (headers != null) rawRequestCapture['headers'] = headers;
        if (reqBody != null) rawRequestCapture['body'] = reqBody;
      }
      if (rawRequestCapture != null) {
        rawRequestCapture = ChatMessage.compactRawRequest(
          rawRequestCapture,
          compactText: false,
        );
      }
      snappedChatService?.releaseLastRequestBody(reqBody);
      state.requestBodySnapshot = null;
      final respData = snappedChatService?.lastResponseData;
      final statusCode = snappedChatService?.lastResponseStatusCode;
      final respHeaders = snappedChatService?.lastResponseHeaders;
      if (respData != null || statusCode != null || respHeaders != null) {
        rawResponseCapture = {};
        if (statusCode != null) {
          rawResponseCapture['statusCode'] = statusCode;
        }
        if (respHeaders != null) {
          rawResponseCapture['headers'] = respHeaders;
        }
        if (respData != null) rawResponseCapture['data'] = respData;
      } else if (streamError is Object) {
        rawResponseCapture = {'error': streamError.toString()};
      }
    } catch (_) {}
    // ── 实际 token 计量与花费（来自 API usage，非估算） ──
    // 对话级计费累计已由 per-request 事件驱动完成（_commitUsage：
    // 每次请求的完整 usage 数据返回时立即增量累加，含压缩/标题内部
    // 任务请求）。这里不再整次发送一次性提交——避免 service 复用/
    // 异常清理路径把旧请求 usage 重复提交（双计）。
    final wasCancelled = state.cancelledByUser;

    // Do NOT overwrite state.reasoningSections or state.reasoningBuffer
    // from _adapter.reasoningContent. The manager already correctly
    // accumulates reasoning sections event-by-event (ReasoningEvent +
    // ReasoningSectionEndEvent), and _adapter.reasoningContent is a
    // cumulative buffer from the ChatService that is never reset per-round.
    // Overwriting would merge all reasoning into the last section.

    // ── Post-stream processing ──
    ChatMessage? assistantMessage;
    // Align with the catch clause in startStreaming, which folds the error
    // text into fullReply for ANY thrown object (not just Exception/Error).
    final hadStreamError = streamError != null;
    // Edit/retry flows provide an explicit replacement history. Edits only
    // replace the old turn on success; retries also replace it on errors so a
    // failed regeneration appears in place. Ordinary sends provide no
    // replacement history and retain earlier failed replies.
    if (!wasCancelled &&
        state.historyOnSuccess != null &&
        (!hadStreamError || state.replaceHistoryOnError)) {
      final storedMessagesById = <String, ChatMessage>{};
      for (final storedMessage in state.history) {
        storedMessagesById.putIfAbsent(storedMessage.id, () => storedMessage);
      }
      state.history = state.historyOnSuccess!
          .map((message) => storedMessagesById[message.id] ?? message)
          .toList();
    }

    // 中断工具标记：取消或流错误时，把仍未完成的工具结果标记为中断占位，
    // 避免 UI 与持久化中工具永远停留在 running 状态。
    // 必须保证不抛异常：此段在 try 外，一旦抛出 completer 永不完成
    // （页面 await 永久挂起、service 残留、下一条消息被去重丢弃）。
    try {
      if (wasCancelled || hadStreamError) {
        for (var i = 0; i < state.toolCalls.length; i++) {
          final tc = state.toolCalls[i];
          if (tc.status == ToolCallStatus.running ||
              tc.status == ToolCallStatus.pending) {
            state.toolCalls[i] = tc.copyWith(
              status: ToolCallStatus.completed,
              result: ChatService.kToolInterruptedPlaceholder,
            );
          }
        }
        for (var i = 0; i < state.accumulatedToolCalls.length; i++) {
          final tc = state.accumulatedToolCalls[i];
          if (tc.status == ToolCallStatus.running ||
              tc.status == ToolCallStatus.pending) {
            state.accumulatedToolCalls[i] = tc.copyWith(
              status: ToolCallStatus.completed,
              result: ChatService.kToolInterruptedPlaceholder,
            );
          }
        }
      }
    } catch (e) {
      _logSafeWarning(e, OperationLogStage.validating);
    }

    // Keep ordinary stream text section-backed. The persisted message and UI
    // can materialize content when needed, while TaskFlow's fullReply getter
    // joins only when that consumer explicitly asks for a String. Synthetic
    // error replies are not represented by text sections and stay explicit.
    final fullReply = state.hasSyntheticErrorReply ? state.fullReply : null;
    final textChunks = state.hasSyntheticErrorReply
        ? <String>[]
        : List<String>.from(finalTextChunks);
    final imageAttachments = <Attachment>[...state.mediaAttachments];
    var imageSaveFailed = false;
    for (final image in state.generatedImages) {
      try {
        final bytes = base64Decode(image.base64Data);
        if (bytes.isEmpty) throw const FormatException('Empty image output');
        final extension = switch (image.mimeType.toLowerCase()) {
          'image/jpeg' => 'jpg',
          'image/webp' => 'webp',
          'image/gif' => 'gif',
          _ => 'png',
        };
        final fileName =
            'generated-${DateTime.now().microsecondsSinceEpoch}.$extension';
        final storagePath = await AttachmentStorage.saveFile(fileName, bytes);
        imageAttachments.add(
          Attachment(
            fileName: fileName,
            mimeType: image.mimeType,
            fileType: 'image',
            hash: AttachmentStorage.computeHash(bytes),
            storagePath: storagePath,
            fileSize: bytes.length,
            conversationId: convId,
          ),
        );
      } catch (e) {
        imageSaveFailed = true;
        _logSafeWarning(e, OperationLogStage.writing);
      }
    }
    if (imageSaveFailed) {
      if (textChunks.isEmpty) {
        textChunks.add('[生成的图片未能保存，请重试]');
      } else {
        textChunks[textChunks.length - 1] += '\n[生成的图片未能保存，请重试]';
      }
    }
    final hasTextContent = textChunks.any((chunk) => chunk.isNotEmpty);
    try {
      // 纯工具轮取消时 fullReply 为空但 accumulatedToolCalls 非空：
      // 仍要持久化 assistant 消息，否则中断标记（[工具执行被中断]）
      // 从 UI 与存储中丢失。同理，纯推理轮取消（fullReply 与工具
      // 均空但 reasoningSections 非空）：已流出的推理内容也要落库，
      // 否则用户看到的思考过程在崩溃/重进后消失。
      final hasContent = wasCancelled ||
          imageAttachments.isNotEmpty ||
          (fullReply?.isNotEmpty ?? hasTextContent) ||
          state.accumulatedToolCalls.isNotEmpty ||
          state.reasoningSections.any((s) => s.isNotEmpty);
      if (hasContent) {
        // 用显式错误标志而非文本前缀判断：模型正常回复以"错误:"开头
        // 时不应被误标为错误消息。
        final isError = hadStreamError || wasCancelled;
        final blocks = legacyToBlocks(
          reasoningSections: state.reasoningSections,
          textChunks: textChunks,
          toolCalls: state.accumulatedToolCalls,
          toolCallRoundStarts: state.toolCallRoundStarts,
        );
        if (wasCancelled) {
          final cancelledMessage = appLocalizationsForLocale(
            _ref?.read(localeProvider),
          ).chatErrorCancelled;
          blocks.add(ErrorBlock(message: cancelledMessage));
        } else if (hadStreamError &&
            (textChunks.any((chunk) => chunk.isNotEmpty) ||
                state.reasoningSections.any((section) => section.isNotEmpty))) {
          final errorMessage = _ref == null
              ? formatChatErrorMessage(streamError)
              : formatChatErrorMessage(
                  streamError,
                  locale: _ref?.read(localeProvider),
                );
          blocks.add(ErrorBlock(message: errorMessage));
        }
        final msg = ChatMessage(
          role: 'assistant',
          content: fullReply ?? '',
          contentFromTextSections:
              !state.hasSyntheticErrorReply && hasTextContent,
          id: state.streamingMsgId ?? '',
          isError: isError,
          attachments: imageAttachments,
          rawRequest: rawRequestCapture,
          rawResponse: rawResponseCapture,
          toolCalls: state.accumulatedToolCalls.isNotEmpty
              ? List<ToolCallData>.from(state.accumulatedToolCalls)
              : null,
          reasoningSections: state.reasoningSections.isNotEmpty
              ? List<String>.from(state.reasoningSections)
              : null,
          textSections: textChunks.any((c) => c.isNotEmpty)
              ? List<String>.from(textChunks)
              : null,
          toolCallRoundStarts: state.toolCallRoundStarts.isNotEmpty
              ? List<int>.from(state.toolCallRoundStarts)
              : (state.accumulatedToolCalls.isNotEmpty ? [0] : null),
          blocks: blocks,
          loadedSkillIds: state.loadedSkillIds.toList(),
        );
        state.history.add(msg);
        assistantMessage = msg;
      }
    } catch (e) {
      _logSafeWarning(e, OperationLogStage.validating);
    }

    // ── Persist BEFORE cleaning up stream state ──
    // This guard ensures save always runs, even if the code below throws.
    // It's the single persistence path for all streaming results.
    // Identity guard：Stop→re-Send 时旧流的 finalize 可能晚于新流的
    // 保存执行——若 _streams[convId] 已指向新 state，旧历史（不含
    // 新用户消息）不得覆盖新流已持久化的数据。
    var persisted = false;
    try {
      if (state.history.isNotEmpty && _streams[convId] == state) {
        await AppLogService.info(
          'ChatStreamManager',
          '[STREAM-MGR] startStreaming: persisting historyLen=${state.history.length}',
        );
        persisted = await _saveMessages(convId: convId, history: state.history);
        // 保存 await 期间新流可能已注册（Stop→re-Send）：此时本次
        // 保存已把旧历史写入（updateMessages 全量替换），若新流已
        // 持久化过数据，重新保存最新 _streams[convId] 的历史覆盖回来。
        // （防御 TOCTOU：保存前检查 + 保存后检查双保险）
        if (_streams[convId] != state &&
            _streams[convId]?.history.isNotEmpty == true) {
          await _saveMessages(
            convId: convId,
            history: List<ChatMessage>.from(_streams[convId]!.history),
          );
        }
      }
    } catch (e) {
      _logSafeWarning(e, OperationLogStage.writing);
    }

    if (_streams[convId] == state) {
      _setProvider(finishingReplyProvider(convId), null);
      if (seenBeforeSave &&
          assistantMessage != null &&
          !assistantMessage.isError &&
          !state.cancelledByUser) {
        _ref?.read(conversationsProvider.notifier).markReplyRead(
              convId,
              messageId: assistantMessage.id,
            );
      }
    }

    if (_streams[convId] == state &&
        state.userInitiated &&
        persisted &&
        !wasCancelled &&
        (hadStreamError ||
            (assistantMessage != null &&
                !assistantMessage.isError &&
                (hasTextContent || assistantMessage.attachments.isNotEmpty)))) {
      unawaited(StroomFeedback.notify(
        target: NoticeTarget(source: NoticeSource.conversation, id: convId),
        id: 'reply:${assistantMessage?.id ?? state.streamingMsgId ?? convId}',
        isEventCurrent: () => identical(
          _latestStreamGeneration[convId],
          state.generationToken,
        ),
        title: hadStreamError
            ? appLocalizationsForLocale(_ref?.read(localeProvider))
                .notificationConversationReplyFailed
            : appLocalizationsForLocale(_ref?.read(localeProvider))
                .notificationConversationReplySuccess,
        typeLabel: appLocalizationsForLocale(_ref?.read(localeProvider))
            .conversationsTitle,
        taskKind: NoticeTaskKind.conversation,
        kind: hadStreamError ? NoticeKind.taskFailed : NoticeKind.taskCompleted,
      ));
    }

    final streamStatus = wasCancelled
        ? 'cancelled'
        : hadStreamError
            ? 'failed'
            : 'completed';
    final replyChars = finalTextChunks.fold<int>(
      0,
      (sum, chunk) => sum + chunk.length,
    );
    await AppLogService.info(
      'ChatStreamManager',
      '[STREAM-MGR] startStreaming: $streamStatus, convId=$convId, '
          'replyChars=$replyChars, toolCalls=${state.accumulatedToolCalls.length}, '
          'historyLen=${state.history.length}, '
          'elapsedMs=${operationClock.elapsedMilliseconds}',
    );

    // Build the result and complete the resultCompleter AFTER save.
    // 注意：标题生成等 LLM 回环任务绝不能阻塞这里 —— 否则页面
    // _startStreaming 的 await 被拖住（秒级），且此窗口内用户的再次
    // 发送会命中 _streams 去重而丢失新消息。
    // 结果构造必须保证不抛异常：completer 一旦不 complete，页面
    // await 永久挂起、service 残留（下一条消息复用旧 service 拿到
    // 过期配置/请求体快照）。计费不受影响——usage 已按请求事件
    // 驱动即时累计，与 finalize 是否执行无关。
    StreamResult result;
    try {
      result = StreamResult(
        history: List.from(state.history),
        assistantMessage: assistantMessage,
        fullReply: fullReply,
        reasoningBuffer: state.reasoningBuffer,
        reasoningSections: List.from(state.reasoningSections),
        textSections: List.from(textChunks),
        toolCalls: List.from(state.accumulatedToolCalls),
        toolCallRoundStarts: List.from(state.toolCallRoundStarts),
        blocks: legacyToBlocks(
          reasoningSections: state.reasoningSections,
          textChunks: textChunks,
          toolCalls: state.accumulatedToolCalls,
          toolCallRoundStarts: state.toolCallRoundStarts,
        ),
        cancelled: wasCancelled,
        failed: hadStreamError,
      );
    } catch (e) {
      _logSafeWarning(e, OperationLogStage.validating);
      result = StreamResult(
        history: List.from(state.history),
        fullReply: fullReply ?? finalTextChunks.join(),
        cancelled: wasCancelled,
        failed: hadStreamError,
      );
    }

    // Complete the result completer so duplicate startStreaming calls
    // await the same future and get the final result.
    if (!state.resultCompleter!.isCompleted) {
      state.resultCompleter!.complete(result);
    }

    // Clean up this conversation's stream.
    // Identity guard: if _streams[convId] no longer references THIS state
    // object, a new stream was already started for the same convId (via the
    // Stop→re-Send path). In that case, skip removal and provider cleanup
    // to avoid destroying the new stream's state.
    if (_streams[convId] == state) {
      _streams.remove(convId);
    }
    state.resultCompleter = null;

    // Only clear per-conversation providers if no new stream replaced
    // this one. If a new stream is active for the same convId, its own
    // provider state should be left untouched.
    final replaced = _streams.containsKey(convId) && _streams[convId] != state;
    if (!replaced) {
      _setProvider(isStreamingProvider(convId), false);
      _setProvider(streamingMsgIdProvider(convId), null);
      _setProvider(streamingHasFirstTokenProvider(convId), false);
      _setProvider(streamingReasoningProvider(convId), '');
      _setProvider(streamingReasoningAppendProvider(convId), null);
    }

    // Remove this conversation from the streaming set ONLY if no new
    // stream replaced this one. If _streams still contains convId (pointing
    // to a different state object), keep it in the streaming set.
    if (!_streams.containsKey(convId)) {
      final activeSet = <String>{
        ..._ref?.read(streamingConversationsProvider) ?? const {},
      };
      activeSet.remove(convId);
      _setProvider(streamingConversationsProvider, activeSet);
      // Dispose the per-conversation ChatService so a subsequent
      // startStreaming for the same convId creates a fresh service
      // with the latest config (from forceService / selectModel).
      _adapter.cancelService(convId);

      // ── 自动标题（fire-and-forget，不阻塞结果返回） ──
      // 放在 cancelService 之后：_maybeGenerateTitle 内部用
      // createTransientService 创建一次性 service，不会与已 dispose
      // 的旧 service 冲突。失败静默（保留截断标题）。
      if (!wasCancelled && !hadStreamError && state.history.isNotEmpty) {
        // ignore: discarded_futures
        unawaited(
          _maybeGenerateTitle(
            convId: convId,
            history: List<ChatMessage>.from(state.history),
          ),
        );
      }
    }

    // Keep segment providers while any page is displaying this completed
    // message: its post-stream path builds finalized segments before clearing
    // them, and a re-entered page reloads the saved message on completion.
    // If the originating page was disposed and no page re-entered, release
    // the large stream buffers now instead of retaining them indefinitely.
    final streamingMsgId = state.streamingMsgId;
    if (!replaced &&
        (streamingMsgId == null ||
            !_hasAttachedStreamPage(convId, streamingMsgId))) {
      _clearCompletedSegmentProviders(convId);
    }

    return result;
  }
}
