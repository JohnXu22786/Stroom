part of 'chat_stream_manager.dart';

extension _ChatStreamManagerEventsExt on ChatStreamManager {
  void _flushTextDelta(_ConversationStreamState state, String convId) {
    state.textFlushTimer?.cancel();
    state.textFlushTimer = null;
    final textDelta = state.takeTextDelta();
    if (textDelta.isEmpty) return;
    state.lastTextUpdate = DateTime.now();
    _pushToProvider(
      convId,
      streamingTextAppendProvider,
      StreamingTextAppend(
        sequence: state.nextTextUpdateSequence,
        chunkIndex: state.currentTextChunkIndex,
        text: textDelta,
        hasMarkdownSyntax: state.currentChunkHasMarkdownSyntax,
      ),
    );
  }

  void _scheduleTextFlush(_ConversationStreamState state, String convId) {
    if (state.textFlushTimer != null) return;
    final remaining = ChatStreamManager._textThrottle -
        DateTime.now().difference(state.lastTextUpdate);
    state.textFlushTimer = Timer(
      remaining.isNegative ? Duration.zero : remaining,
      () {
        state.textFlushTimer = null;
        if (!identical(_streams[convId], state)) return;
        _flushTextDelta(state, convId);
      },
    );
  }

  /// Dispatches a single stream [event] into [state], updating the
  /// per-conversation accumulators and pushing throttled provider updates.
  void _handleStreamEvent(
    ChatEvent event,
    _ConversationStreamState state,
    String convId,
  ) {
    switch (event) {
      case InputTranscriptEvent e:
        final target = state.historyOnSuccess ?? state.history;
        final index = target.lastIndexWhere((message) => message.role == 'user');
        if (index >= 0) {
          final updated = target[index].withInputTranscript(e.text);
          target[index] = updated;
          final historyIndex = state.history.indexWhere(
            (message) => message.id == updated.id,
          );
          if (historyIndex >= 0) state.history[historyIndex] = updated;
        }
        break;
      case MediaAttachmentsEvent e:
        state.mediaAttachments.addAll(
          e.attachments.map((item) => item.copyWith(conversationId: convId)),
        );
        break;
      case TextEvent e:
        if (!state.hasReceivedFirstToken) {
          state.hasReceivedFirstToken = true;
          _pushToProvider(convId, streamingHasFirstTokenProvider, true);
        }
        if (!e.alreadyAccumulated) state.appendText(e.text);
        // Flush the first text immediately, then coalesce with a short
        // cadence and a trailing timer so a quiet tail is still visible.
        final now = DateTime.now();
        if (state._currentTextAppendCount == 0 ||
            now.difference(state.lastTextUpdate) >=
            ChatStreamManager._textThrottle) {
          _flushTextDelta(state, convId);
        } else {
          _scheduleTextFlush(state, convId);
        }

      case GeneratedImageEvent e:
        state.generatedImages.add(e);

      case ReasoningEvent e:
        // Mount each thought before its first answer token or a stop.
        // Throttle subsequent deltas, including the final buffered tail.
        final first = state._reasoningBuffer.isEmpty;
        state.appendReasoning(e.text);
        final now = DateTime.now();
        if (first ||
            now.difference(state.lastReasoningUpdate) >=
                ChatStreamManager._reasoningThrottle) {
          state.lastReasoningUpdate = now;
          final append = state.takeReasoningAppend();
          if (append != null) {
            _pushToProvider(convId, streamingReasoningAppendProvider, append);
          }
        }

      case ReasoningSectionEndEvent e:
        // Drain the last visible text delta before sealing this round. The
        // service waits for this event before building the tool-chain message
        // or requesting the next round.
        final hadPendingText = state._pendingTextDelta.isNotEmpty;
        final pendingHadMarkdown = state.currentChunkHasMarkdownSyntax;
        _flushTextDelta(state, convId);
        if (hadPendingText) {
          if (pendingHadMarkdown) {
            // The text-section snapshot includes this drained tail. Publish
            // the delta first so the live segment cannot append it twice.
            _pushToProvider(
              convId,
              streamingTextSectionsProvider,
              state.textChunks,
            );
          }
        }
        state.startTextChunkFromService();
        // Preserve the sub-throttle tail before publishing the boundary.
        final append = state.takeReasoningAppend();
        if (append != null) {
          _pushToProvider(convId, streamingReasoningAppendProvider, append);
        }
        final completedReasoning = state.reasoningBuffer;
        state.setCompletedToolCallReasoning(completedReasoning);
        state.endReasoningSection();
        final sections = state.reasoningSections;
        _pushToProvider(convId, streamingReasoningProvider, completedReasoning);
        // The service emits one ReasoningSectionEndEvent per tool round,
        // right before that round's ToolCallStartEvents. Mark that the
        // next tool call begins a new round: the reasoning-section
        // boundary is authoritative even when the round starts with
        // reasoning and no visible text (the standard reasoning-model
        // agent pattern). Without this, such rounds were merged into the
        // previous round and their reasoning section was rendered at the
        // bottom of the message by _buildWithRounds' trailing loop.
        state.pendingRoundStart = true;
        _pushToProvider(convId, streamingReasoningSectionsProvider, sections);
        e.onDelivered?.call();

      case ToolCallStartEvent e:
        _flushTextDelta(state, convId);
        final toolCallData = ToolCallData(
          id: e.toolCall.id,
          name: e.toolCall.name,
          arguments: Map<String, dynamic>.from(e.toolCall.arguments),
          status: ToolCallStatus.running,
        );
        state.toolCalls.add(toolCallData);
        state.addAccumulatedToolCall(toolCallData);
        // Start a new text chunk at tool call boundary so that
        // assistant speech is interleaved between tool call rounds
        // rather than all appearing at the end.
        // A new round starts when:
        // 1. the reasoning-section boundary says so (pendingRoundStart —
        //    the previous round sealed its reasoning section), or
        // 2. the last text chunk is non-empty (speech preceded this
        //    tool call), or
        // 3. this is the very first tool call.
        // Consecutive tool calls within the same assistant step (parallel
        // tools emitted in one response) don't satisfy any condition and
        // stay grouped in the same round.
        final serviceStartedTextChunk = state.takeServiceStartedTextChunk();
        if (serviceStartedTextChunk ||
            state.pendingRoundStart ||
            state.currentTextChunkIsNotEmpty ||
            state.textChunks.length == 1) {
          if (!serviceStartedTextChunk) state.startTextChunk();
          // Record that this tool call starts a new round.
          state.toolCallRoundStarts.add(state.toolCalls.length - 1);
        }
        state.pendingRoundStart = false;
        // Push order matters: the textSections and toolCalls listeners call
        // _rebuildLiveSegments synchronously (Riverpod fires listeners on
        // state change), which reads ALL segment providers. roundStarts must
        // therefore be pushed BEFORE toolCalls — otherwise the rebuild
        // triggered by the toolCalls push reads the stale round boundary and
        // renders the new round's reasoning at the bottom until the first
        // complete event of the round.
        _pushToProvider(
          convId,
          streamingTextSectionsProvider,
          state.textChunks,
        );
        _pushToProvider(
          convId,
          streamingToolCallRoundStartsProvider,
          List<int>.from(state.toolCallRoundStarts),
        );
        _pushToProvider(
          convId,
          streamingToolCallsProvider,
          List<ToolCallData>.from(state.toolCalls),
        );

      case ToolCallCompleteEvent e:
        for (var i = 0; i < state.toolCalls.length; i++) {
          if (state.toolCalls[i].id == e.toolCallId) {
            state.toolCalls[i] = state.toolCalls[i].copyWith(
              status: e.isError
                  ? ToolCallStatus.error
                  : ToolCallStatus.completed,
              result: e.result,
              loadedSkillId: e.loadedSkillId,
              loadedSkillName: e.loadedSkillName,
              skillContentSnapshot: e.skillContentSnapshot,
            );
            break;
          }
        }
        state.updateAccumulatedToolCall(
          e.toolCallId,
          (call) => call.copyWith(
            status: e.isError ? ToolCallStatus.error : ToolCallStatus.completed,
            result: e.result,
            loadedSkillId: e.loadedSkillId,
            loadedSkillName: e.loadedSkillName,
            skillContentSnapshot: e.skillContentSnapshot,
          ),
        );
        if (e.loadedSkillId != null) state.loadedSkillIds.add(e.loadedSkillId!);
        _pushToProvider(
          convId,
          streamingToolCallsProvider,
          List<ToolCallData>.from(state.toolCalls),
        );
    }
  }
}
