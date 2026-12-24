part of 'chat_page.dart';
// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageEditingExt on _ChatPageState {
  /// Temporarily removes the visible controller suffix while keeping its
  /// history entries and rendering caches available for failure recovery.
  Future<List<Message>> _detachVisibleSuffix(
    String messageId, {
    required InMemoryChatController? controller,
  }) async {
    if (controller == null) return const <Message>[];
    final messages = List<Message>.from(controller.messages);
    final index = messages.indexWhere((message) => message.id == messageId);
    if (index < 0) return const <Message>[];
    final suffix = messages.sublist(index);
    for (final message in suffix.reversed) {
      await controller.removeMessage(message, animated: false);
    }
    if (mounted) setState(() {});
    return suffix;
  }

  /// Restores a detached transcript suffix before [beforeMessageId], or at
  /// the end when the attempted replacement produced no controller item.
  Future<void> _restoreVisibleSuffix(
    List<Message> suffix, {
    required InMemoryChatController? controller,
    required String? conversationId,
    String? beforeMessageId,
  }) async {
    if (!mounted ||
        controller == null ||
        suffix.isEmpty ||
        !identical(_controller, controller) ||
        ref.read(activeConversationIdProvider) != conversationId) {
      return;
    }
    var index = beforeMessageId == null
        ? -1
        : controller.messages.indexWhere(
            (message) => message.id == beforeMessageId,
          );
    if (index < 0) index = controller.messages.length;
    for (final message in suffix) {
      await controller.insertMessage(message, index: index++);
    }
    if (mounted) setState(() {});
  }

  Future<void> _discardReplacedSuffixCaches(
    List<Message> suffix, {
    required InMemoryChatController? controller,
    required String? conversationId,
  }) async {
    if (!mounted ||
        controller == null ||
        !identical(_controller, controller) ||
        ref.read(activeConversationIdProvider) != conversationId) {
      return;
    }
    for (final message in suffix) {
      await _removeMessageFromController(message.id);
    }
  }

  /// Removes [messageId]'s controller item and all per-message caches.
  ///
  /// Shared by the edit / retry truncation loops. The controller removal is
  /// id-based (the message must be looked up at removal time — the loop
  /// mutates the controller list, so positions shift).
  Future<void> _removeMessageFromController(
    String messageId, {
    InMemoryChatController? controller,
  }) async {
    final targetController = controller ?? _controller;
    final ctrlMsg =
        targetController?.messages.where((m) => m.id == messageId).firstOrNull;
    if (ctrlMsg != null) {
      await targetController?.removeMessage(ctrlMsg);
    }
    // Clean up cached maps for removed messages to prevent memory leaks.
    _chatSegments.remove(messageId);
    _reasoningContents.remove(messageId);
    _finalizedMessages.remove(messageId);
    _isReasoningCompletedForMsg.remove(messageId);
    _messageKeys.remove(messageId);
    _streamingMarkdownCache
        .removeWhere((key, _) => key.startsWith('$messageId:'));
    _streamingFenceInfoCaches
        .removeWhere((key, _) => key.startsWith('$messageId:'));
    _streamingSearchOccurrenceCache
        .removeWhere((key, _) => key.startsWith('$messageId:'));
    _liveMarkdownSearchPreviews
        .removeWhere((key, _) => key.startsWith('$messageId:'));
    _liveMarkdownAppendCounts
        .removeWhere((key, _) => key.startsWith('$messageId:'));
    _livePlainTextFragments
        .removeWhere((key, _) => key.startsWith('$messageId:'));
    _legacyFullReplySnapshots
        .removeWhere((key, _) => key.endsWith(':$messageId'));
    _legacyFullReplySequences
        .removeWhere((key, _) => key.endsWith(':$messageId'));
    _legacyFullReplyGenerations
        .removeWhere((key, _) => key.endsWith(':$messageId'));
  }

  /// Removes every controller message that is NOT part of [_history].
  ///
  /// Edit/retry truncation only iterates messages found in [_history], but
  /// a STOPPED partial reply (or any other aborted stream) lives ONLY in the
  /// controller + segment cache — it never entered [_history]. Without this
  /// sweep such a message survives the truncation and its tool call cards /
  /// reasoning buttons linger on screen as ghosts after the edit/regenerate.
  Future<void> _removeOrphanMessagesFromController() async {
    final keptIds = _history.map((m) => m.id).toSet();
    final orphanIds = (_controller?.messages ?? [])
        .where((m) => !keptIds.contains(m.id))
        .map((m) => m.id)
        .toList();
    for (final orphanId in orphanIds) {
      await _removeMessageFromController(orphanId);
    }
  }

  void _confirmRetryOrEdit(String messageId) {
    final index = _history.indexWhere((m) => m.id == messageId);
    if (index == -1) return;
    final activeId = ref.read(activeConversationIdProvider);
    if (activeId != null &&
        ref.read(streamingConversationsProvider).contains(activeId)) {
      return;
    }

    final msg = _history[index];
    final isUser = msg.role == 'user';
    final newerMessagesExist = index < _history.length - 1;

    showRetryEditConfirmDialog(
      context: context,
      isUser: isUser,
      newerMessagesExist: newerMessagesExist,
      onEdit: () => _startEditMessage(messageId),
      onRetry: () => _retryAssistantMessage(messageId),
    );
  }

  void _startEditMessage(String messageId) {
    final index = _history.indexWhere((m) => m.id == messageId);
    if (index == -1) return;
    final activeId = ref.read(activeConversationIdProvider);
    // Check both the provider set AND the local flag — there's a
    // microsecond window between _isStreamingActive=true (set
    // synchronously in _startStreaming) and the
    // streamingConversationsProvider update (pushed by the manager).
    if ((activeId != null &&
            ref.read(streamingConversationsProvider).contains(activeId)) ||
        _isStreamingActive) {
      return;
    }
    final msg = _history[index];

    // Instead of showing a separate dialog, enter edit mode in the composer.
    // The composer will pre-fill with the message text, show the original
    // attachments in the pending area, and show an edit capsule.
    // On send, _handleEditSend is called. On cancel, _handleEditCancel.
    setState(() {
      _editingMessageId = messageId;
      _editingMessageText = msg.content;
      _editingMessageAttachments = msg.attachments;
      // Sending the edit deletes this message and every message below it —
      // arm the composer's data-loss warning when there is anything to lose.
      // The composer shows it immediately on entry in the capsule's row
      // (fade-in), then fades it out after 2s or on close.
      _showEditWarningOnEntry = index < _history.length - 1;
      // Bump so the composer re-arms even for the same message id
      // (re-tap on the message being edited re-shows the warning).
      _editWarningArmCount++;
    });
  }

  void _handleEditSend(
    String messageId,
    String newText,
    List<Attachment> attachments,
  ) {
    if (!mounted) return;
    // Clear edit state
    setState(() {
      _editingMessageId = null;
      _editingMessageText = null;
      _editingMessageAttachments = null;
      _showEditWarningOnEntry = false;
    });
    // Perform the edit with the combined attachments
    _editUserMessageWithText(messageId, newText, attachments);
  }

  void _handleEditCancel() {
    if (!mounted) return;
    setState(() {
      _editingMessageId = null;
      _editingMessageText = null;
      _editingMessageAttachments = null;
      _showEditWarningOnEntry = false;
    });
  }

  Future<void> _editUserMessageWithText(
    String messageId,
    String newText,
    List<Attachment> newAttachments,
  ) async {
    // Re-entrancy guard: prevent concurrent edit operations (e.g.
    // rapid double-tap on "Send" in edit mode).
    if (_isModifyingHistory) return;
    _isModifyingHistory = true;
    try {
      final index = _history.indexWhere((m) => m.id == messageId);
      if (index == -1 || index >= _history.length) return;
      final originalController = _controller;
      final originalConversationId = ref.read(activeConversationIdProvider);
      final conversationsNotifier = ref.read(conversationsProvider.notifier);
      bool isOriginalConversationActive() =>
          mounted &&
          identical(_controller, originalController) &&
          ref.read(activeConversationIdProvider) == originalConversationId;

      late final List<ChatMessage> completeHistory;
      try {
        completeHistory = originalConversationId == null
            ? List<ChatMessage>.from(_history)
            : await conversationsNotifier.loadFullMessagesForContext(
                originalConversationId,
              );
      } catch (error, stackTrace) {
        await AppLogService.error(
          'ChatPage',
          'Failed to load complete conversation history for edit',
          error,
          stackTrace,
        );
        if (isOriginalConversationActive()) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatSendFailed),
            ),
          );
        }
        return;
      }
      final completeIndex = completeHistory.indexWhere(
        (message) => message.id == messageId,
      );
      final historyBeforeAttempt = List<ChatMessage>.from(_history);
      final detachedSuffix = await _detachVisibleSuffix(
        messageId,
        controller: originalController,
      );
      if (!mounted ||
          !identical(_controller, originalController) ||
          ref.read(activeConversationIdProvider) != originalConversationId) {
        return;
      }
      String? replacementUserMessageId;
      // Keep the complete old transcript durable while the replacement is
      // in flight. The request sees only the prefix before the edited turn;
      // only the complete snapshot below may replace the old tail. A stop
      // appends the failed attempt after the untouched transcript.
      StreamResult? result;
      try {
        result = await _onMessageSend(
          newText,
          newAttachments,
          historyForRequestPrefix: List<ChatMessage>.from(
            completeIndex >= 0
                ? completeHistory.take(completeIndex)
                : _history.take(index),
          ),
          historyForPersistencePrefix: completeHistory,
          historyForSuccessPrefix: completeHistory,
          editedMessageId: messageId,
          onUserMessageCreated: (id) => replacementUserMessageId = id,
          allowDuringHistoryModification: true,
        );
      } catch (_) {
        await _restoreVisibleSuffix(
          detachedSuffix,
          controller: originalController,
          conversationId: originalConversationId,
          beforeMessageId: replacementUserMessageId,
        );
        rethrow;
      }
      if (result == null ||
          result.cancelled ||
          result.assistantMessage == null ||
          result.assistantMessage!.isError) {
        await _restoreVisibleSuffix(
          detachedSuffix,
          controller: originalController,
          conversationId: originalConversationId,
          beforeMessageId: replacementUserMessageId,
        );
      } else {
        final replacementUserIndex = replacementUserMessageId == null
            ? -1
            : result.history.indexWhere(
                (message) => message.id == replacementUserMessageId,
              );
        if (originalConversationId != null &&
            completeIndex >= 0 &&
            replacementUserIndex >= 0) {
          var completeSnapshotSaved = false;
          try {
            completeSnapshotSaved = await conversationsNotifier
                .updateMessagesFromCompleteSnapshot(originalConversationId, [
              ...completeHistory.take(completeIndex),
              ...result.history.skip(replacementUserIndex),
            ]);
          } catch (error) {
            await AppLogService.error(
              'ChatPage',
              'Failed to persist edited conversation history',
              error,
            );
          }
          if (!completeSnapshotSaved) {
            var priorHistoryRestored = false;
            try {
              priorHistoryRestored = await conversationsNotifier
                  .updateMessagesFromCompleteSnapshot(
                originalConversationId,
                completeHistory,
              );
            } catch (error) {
              await AppLogService.error(
                'ChatPage',
                'Failed to restore conversation history after edit failure',
                error,
              );
            }
            if (priorHistoryRestored) {
              try {
                final pageLoaded =
                    await conversationsNotifier.loadMessagesAroundMessage(
                  originalConversationId,
                  messageId,
                );
                if (pageLoaded) {
                  await _syncHistoryFromProvider(
                    capturedConvId: originalConversationId,
                  );
                } else if (isOriginalConversationActive()) {
                  _history
                    ..clear()
                    ..addAll(historyBeforeAttempt);
                }
              } catch (error) {
                if (isOriginalConversationActive()) {
                  _history
                    ..clear()
                    ..addAll(historyBeforeAttempt);
                }
                await AppLogService.error(
                  'ChatPage',
                  'Failed to reload restored conversation history',
                  error,
                );
              }
            } else {
              if (isOriginalConversationActive()) {
                _history
                  ..clear()
                  ..addAll(historyBeforeAttempt);
              }
              await AppLogService.error(
                'ChatPage',
                'Failed to persist edited or restored conversation history',
              );
            }
            for (final message in result.history.skip(replacementUserIndex)) {
              if (!isOriginalConversationActive()) break;
              await _removeMessageFromController(
                message.id,
                controller: originalController,
              );
            }
            await _restoreVisibleSuffix(
              detachedSuffix,
              controller: originalController,
              conversationId: originalConversationId,
            );
            if (isOriginalConversationActive()) setState(() {});
            return;
          }
        }
        if (isOriginalConversationActive()) {
          await _syncHistoryFromProvider(
              capturedConvId: originalConversationId);
        }
        await _discardReplacedSuffixCaches(
          detachedSuffix,
          controller: originalController,
          conversationId: originalConversationId,
        );
      }
    } finally {
      _isModifyingHistory = false;
      _scheduleReloadAfterBlockingOperation();
    }
  }

  Future<void> _retryAssistantMessage(String messageId) async {
    if (_isModifyingHistory) return;
    _isModifyingHistory = true;
    final retryConversationId = ref.read(activeConversationIdProvider);
    final originalConversationId = retryConversationId;
    final originalController = _controller;
    final conversationsNotifier = ref.read(conversationsProvider.notifier);
    var countdownPaused = false;
    var countdownResolved = false;
    try {
      var index = _history.indexWhere((m) => m.id == messageId);
      if (index == -1 || index >= _history.length) return;
      // The latest visible page can begin with an assistant message whose
      // preceding user turn is still in the repository. Load older pages
      // until the retry target has its preceding message in local history.
      while (index == 0 && _hasMoreMessages) {
        final previousIndex = index;
        await _loadMoreMessages(skipMinDisplayDelay: true);
        if (!mounted ||
            !identical(_controller, originalController) ||
            ref.read(activeConversationIdProvider) != originalConversationId) {
          return;
        }
        index = _history.indexWhere((message) => message.id == messageId);
        if (index <= previousIndex) break;
      }
      if (index <= 0 || index >= _history.length) return;
      final fullHistory = retryConversationId == null
          ? List<ChatMessage>.from(_history)
          : await conversationsNotifier.loadFullMessagesForContext(
              retryConversationId,
            );
      if (!mounted ||
          !identical(_controller, originalController) ||
          ref.read(activeConversationIdProvider) != originalConversationId) {
        return;
      }
      final fullIndex = fullHistory.indexWhere(
        (message) => message.id == messageId,
      );
      if (retryConversationId != null &&
          ref.read(conversationsProvider).any((conversation) =>
              conversation.id == retryConversationId &&
              conversation.isTemporary)) {
        countdownPaused = true;
        await conversationsNotifier.pauseTemporaryCountdown(
          retryConversationId,
        );
        if (!mounted ||
            !identical(_controller, originalController) ||
            ref.read(activeConversationIdProvider) != originalConversationId) {
          return;
        }
      }
      final historyBeforeAttempt = List<ChatMessage>.from(_history);
      final retryHistory = fullIndex < 0 ? historyBeforeAttempt : fullHistory;
      final retryIndex = fullIndex < 0 ? index : fullIndex;
      final historyForSuccess = retryHistory.sublist(0, retryIndex);
      final detachedSuffix = await _detachVisibleSuffix(
        messageId,
        controller: originalController,
      );
      if (!mounted ||
          !identical(_controller, originalController) ||
          ref.read(activeConversationIdProvider) != originalConversationId) {
        return;
      }
      final userMsg = retryHistory[retryIndex - 1];
      StreamResult? result;
      try {
        result = await _startStreaming(
          userMsg.content,
          historyOverride: historyBeforeAttempt,
          requestHistoryOverride: historyForSuccess,
          historyOnSuccess: historyForSuccess,
          // Keep the prior transcript intact if the retry errors or is
          // cancelled. The replacement prefix is committed only on success.
          replaceHistoryOnError: false,
        );
      } catch (_) {
        await _restoreVisibleSuffix(
          detachedSuffix,
          controller: originalController,
          conversationId: originalConversationId,
        );
        rethrow;
      }
      if (countdownPaused) {
        countdownResolved = true;
        await conversationsNotifier.finishTemporaryCountdown(
          retryConversationId!,
          successful: result != null &&
              !result.cancelled &&
              !result.failed &&
              result.assistantMessage?.isError != true,
        );
      }
      if (result == null ||
          result.cancelled ||
          result.assistantMessage == null ||
          result.assistantMessage!.isError) {
        await _restoreVisibleSuffix(
          detachedSuffix,
          controller: originalController,
          conversationId: originalConversationId,
          beforeMessageId: result?.assistantMessage?.id,
        );
      } else {
        await _discardReplacedSuffixCaches(
          detachedSuffix,
          controller: originalController,
          conversationId: originalConversationId,
        );
        if (retryConversationId != null) {
          final committedMessages = ref
              .read(conversationsProvider)
              .where((conversation) => conversation.id == retryConversationId)
              .firstOrNull
              ?.messages;
          final committedIds =
              committedMessages?.map((message) => message.id).toSet() ??
                  const <String>{};
          if (historyForSuccess.every(
            (message) => committedIds.contains(message.id),
          )) {
            _hasFullHistoryLoadedInMemory = true;
            _fullHistoryConversationId = retryConversationId;
            _fullHistoryMessageCount = committedMessages!.length;
            await _syncHistoryFromProvider(
              capturedConvId: retryConversationId,
            );
          }
        }
      }
    } finally {
      if (countdownPaused && !countdownResolved) {
        countdownResolved = true;
        await conversationsNotifier.finishTemporaryCountdown(
          retryConversationId!,
          successful: false,
        );
      }
      _isModifyingHistory = false;
      _scheduleReloadAfterBlockingOperation();
    }
  }

  Future<void> _deleteMessage(String messageId) async {
    if (_isModifyingHistory) return;
    final activeId = ref.read(activeConversationIdProvider);
    // A send reserves its conversation before its first await. Let an
    // admitted send finish before snapshotting history for deletion rollback.
    if (activeId != null && _pendingSendConvIds.contains(activeId)) return;
    _isModifyingHistory = true;
    try {
      await _deleteMessageWhileModifyingHistory(messageId);
    } finally {
      _isModifyingHistory = false;
      _scheduleReloadAfterBlockingOperation();
    }
  }

  Future<void> _deleteMessageWhileModifyingHistory(String messageId) async {
    // Prevent deleting the currently streaming message — the streaming loop
    // relies on _chatSegments entries for this
    // message, and removing them mid-stream would cause null-assert crashes.
    if (messageId == _streamingMsgId) return;
    final activeId = ref.read(activeConversationIdProvider);
    if (activeId == null ||
        ref.read(streamingConversationsProvider).contains(activeId)) return;
    final index = _history.indexWhere((m) => m.id == messageId);
    // 孤儿消息：只存在于 controller/缓存、不在 _history 中（如 Stop 掉
    // 的部分回复）。直接移除 controller 项与缓存——否则其工具卡片会
    // 一直残留（幽灵卡片）。孤儿本就不在 _history 里，无需 _saveMessages
    // （若其 finalize 延迟落库，下次重载会从 provider 恢复，属正常语义）。
    if (index == -1) {
      await _removeMessageFromController(messageId);
      if (mounted) setState(() {});
      return;
    }
    final msg = _history[index];
    final historyBeforeDelete = List<ChatMessage>.from(_history);

    Future<void> restoreHistory() async {
      var persisted = false;
      try {
        persisted = await ref
            .read(conversationsProvider.notifier)
            .restoreMessagesChecked(
          activeId,
          historyBeforeDelete,
          restoredIds: [messageId],
        );
      } finally {
        if (mounted &&
            ref.read(activeConversationIdProvider) == activeId &&
            !_history.any((message) => message.id == messageId)) {
          setState(() {
            _history.insert(index, msg);
            if (index < _loadedUpToIndex) _loadedUpToIndex++;
          });
        }
      }
      if (!persisted) {
        throw StateError('Failed to persist deleted message restoration');
      }
    }

    Future<void> discardMessageFromView() async {
      if (!mounted || ref.read(activeConversationIdProvider) != activeId)
        return;
      setState(() {
        _chatSegments.remove(messageId);
        _reasoningContents.remove(messageId);
        _finalizedMessages.remove(messageId);
        _isReasoningCompletedForMsg.remove(messageId);
        _messageKeys.remove(messageId);
      });
      final controllerMessage = _controller?.messages
          .where((message) => message.id == messageId)
          .firstOrNull;
      if (controllerMessage != null) {
        await _controller?.removeMessage(controllerMessage);
      }
    }

    final attachmentsToDelete = <Attachment>[];
    final retained = <String>{};
    if (msg.attachments.isNotEmpty) {
      final notifier = ref.read(conversationsProvider.notifier);
      final paths = await notifier.retainedAttachmentPaths(
        notifier.currentConversations,
        excludingMessage: (activeId, messageId),
      );
      if (paths == null) {
        if (mounted && ref.read(activeConversationIdProvider) == activeId) {
          final l10n = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  l10n.fileManagerDeleteFailed(l10n.textStorageReadFailed)),
            ),
          );
        }
        return;
      }
      retained.addAll(paths.expand(AttachmentStorage.deletionIdentities));
      for (final message in _history) {
        if (message.id == messageId) continue;
        for (final attachment in message.attachments) {
          retained.addAll(
              AttachmentStorage.deletionIdentities(attachment.storagePath));
        }
      }
    }
    if (!mounted ||
        ref.read(activeConversationIdProvider) != activeId ||
        index >= _history.length ||
        _history[index] != msg ||
        ref.read(streamingConversationsProvider).contains(activeId)) return;
    for (final att in msg.attachments) {
      if (!AttachmentStorage.deletionIdentities(att.storagePath)
          .any(retained.contains)) {
        attachmentsToDelete.add(att);
      }
    }

    setState(() {
      _history.removeAt(index);
      // Adjust pagination state: if the deleted message was before the loaded
      // region, shift _loadedUpToIndex to keep it pointing at the same messages.
      if (index < _loadedUpToIndex && _loadedUpToIndex > 0) {
        _loadedUpToIndex = _loadedUpToIndex > 0 ? _loadedUpToIndex - 1 : 0;
      }
      // 历史被截断：使进行中的加载失效，并同步清除其加载标志。
      _isLoadingMore = false;
      _loadMoreGeneration++;
    });

    // Commit history before deleting attachment bytes. A crash after the save
    // can leave orphaned files, but persisted messages retain all their files.
    if (!await _saveMessages(
      capturedConvId: activeId,
      requireNotifierPersistence: true,
    )) {
      await restoreHistory();
      throw StateError('Failed to persist message deletion');
    }

    try {
      await AttachmentStorage.deleteFilesWithRollback(
        attachmentsToDelete.map((att) => att.storagePath),
      );
    } on AttachmentDeleteRollbackException {
      // Some attachment bytes could not be restored. Keep the already-persisted
      // history deletion so no message points at missing files.
      await discardMessageFromView();
      rethrow;
    } catch (_) {
      // The storage helper restores any partially deleted files. Restore the
      // original history by conversation ID even if the user switched chats.
      await restoreHistory();
      rethrow;
    }

    for (final att in attachmentsToDelete) {
      // 磁盘压缩缓存一并清理（派生缓存，best-effort：失败不影响
      // 消息删除）。缓存按（对话, hash）定位，isReferencedElsewhere
      // 按 storagePath 判定——字节完全相同（同 hash 不同文件）的
      // 兄弟消息共享同一缓存条目，可能被本删除连带清掉，其下次
      // 发送重新压缩即可（缓存删除永远安全）。
      try {
        await AttachmentStorage.deleteCompressedImage(
          conversationId: att.conversationId,
          hash: att.hash,
        );
      } catch (_) {
        // 非关键清理
      }
    }

    await discardMessageFromView();
  }

  void _confirmDeleteMessage(String messageId) {
    showDeleteConfirmDialog(
      context: context,
      onDelete: () => _deleteMessage(messageId),
    );
  }
}
