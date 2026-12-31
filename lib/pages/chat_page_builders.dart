part of 'chat_page.dart';

extension _ChatPageBuildersExt on _ChatPageState {
  /// Builds the [Chat] widget with its message builders.
  Widget _buildChatWidget({
    required Color canvas,
    required bool isDark,
    required bool isStreaming,
    required String? streamingMsgId,
    required String? activeId,
    required InMemoryChatController controller,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final chatTheme = isDark ? ChatTheme.dark() : ChatTheme.light();
    return NotificationListener<ScrollMetricsNotification>(
      // The metrics notification fires for every scroll frame AND when the
      // content grows (streaming message, mermaid auto-fit, sliver extent
      // estimate corrections) AND when the viewport resizes (keyboard,
      // composer, window). _followContentGrowth re-pins when auto-scroll is
      // engaged, deferring growth consumed by an active programmatic scroll
      // animation until it settles; the overlay
      // buttons recompute their visibility from the CURRENT metrics on
      // every notification — a viewport-only change moves the at-bottom
      // relationship without firing a scroll event, and only this
      // notification carries it (an idle ScrollPosition does not notify
      // its controller listeners).
      onNotification: (_) {
        // Re-pin first: when the list is idle, the follow's post-frame jump
        // runs BEFORE the overlay recompute, otherwise content growth would
        // read as "not at the bottom" and flash the button until the follow
        // lands. During a scroll animation the follow defers its jump until
        // settling; in that case the overlay reads the current metrics and
        // will be recomputed after the eventual jump as usual.
        _followContentGrowth();
        _overlayMetricsTick.value++;
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _onChatScrollNotification,
        child: Chat(
          key: ValueKey(controller.hashCode),
          crossCache: kIsWeb ? _ChatPageState._webChatCrossCache : null,
          currentUserId: _currentUser.id,
          resolveUser: (id) async {
            if (id == _currentUser.id) return _currentUser;
            if (id == _aiUser.id) return _aiUser;
            return null;
          },
          chatController: controller,
          backgroundColor: canvas,
          onMessageSend: (text) => _onMessageSend(text, []),
          theme: chatTheme.copyWith(
            colors: chatTheme.colors.copyWith(
              primary: scheme.primary,
              onPrimary: scheme.onPrimary,
              surface: scheme.surfaceContainerLowest,
              onSurface: scheme.onSurface,
              surfaceContainerLow: scheme.surfaceContainerLow,
              surfaceContainer: scheme.surfaceContainer,
              surfaceContainerHigh: scheme.surfaceContainerHigh,
            ),
          ),
          timeFormat: DateFormat('yyyy-MM-dd HH:mm'),
          builders: Builders(
            chatAnimatedListBuilder: (context, itemBuilder) =>
                _buildChatAnimatedList(context, itemBuilder),
            // Suppress the built-in scroll-to-bottom
            // button — we provide our own overlay below.
            scrollToBottomBuilder: (context, animation, onPressed) =>
                const SizedBox.shrink(),
            // Custom load-more indicator driven by the page's own load
            // state: the spinner is mounted ONLY while a pagination load
            // is actually running. The library's default indicator is kept
            // mounted while hidden and its visibility is driven by the
            // library's internal notifier rather than the real load state,
            // so a stuck notifier leaves a spinner spinning after the load
            // finished.
            loadMoreBuilder: (context) => _buildLoadMoreIndicator(),
            // Empty composer builder — the actual composer is
            // rendered below the Chat widget so it participates
            // in the Column layout flow instead of overlaying
            // the message list via the internal Stack. This
            // ensures the scroll area auto-adjusts as the
            // composer height changes (e.g. multi-line input).
            composerBuilder: (_) => const SizedBox.shrink(),
            textMessageBuilder:
                (
                  context,
                  message,
                  index, {
                  required bool isSentByMe,
                  MessageGroupStatus? groupStatus,
                }) => _buildStreamingMessage(
                  context,
                  message,
                  index,
                  isSentByMe: isSentByMe,
                  groupStatus: groupStatus,
                  isDark: isDark,
                  isStreaming: isStreaming,
                  activeId: activeId,
                  controller: controller,
                ),
            textStreamMessageBuilder:
                (
                  context,
                  message,
                  index, {
                  required bool isSentByMe,
                  MessageGroupStatus? groupStatus,
                }) => _buildStreamingMessage(
                  context,
                  message,
                  index,
                  isSentByMe: isSentByMe,
                  groupStatus: groupStatus,
                  isDark: isDark,
                  isStreaming: isStreaming,
                  activeId: activeId,
                  controller: controller,
                ),
          ),
        ),
      ),
    );
  }

  /// Keeps live updates inside the active message's subtree. ChatAnimatedList
  /// updates its indexed message data without rebuilding that item.
  Widget _buildStreamingMessage(
    BuildContext context,
    Message initialMessage,
    int index, {
    required bool isSentByMe,
    MessageGroupStatus? groupStatus,
    required bool isDark,
    required bool isStreaming,
    required String? activeId,
    required InMemoryChatController controller,
  }) {
    TextMessage? cachedActionMessage;
    MessageActionRow? cachedActionRow;
    bool? cachedActionStreaming;
    late final activeHistoryMessage = _history
        .where((message) => message.id == initialMessage.id)
        .firstOrNull;

    Widget buildContents(Message message) {
      if (message is TextMessage) {
        return _buildTextMessage(
          context,
          message,
          index,
          isSentByMe: isSentByMe,
          groupStatus: groupStatus,
          isDark: isDark,
          isStreaming: isStreaming,
          activeId: activeId,
          savedMessage: message.authorId == _aiUser.id
              ? message.id == _streamingMsgId
                    ? activeHistoryMessage
                    : _historyMessageById(message.id)
              : null,
          cachedActions:
              identical(cachedActionMessage, message) &&
                  cachedActionStreaming == isStreaming
              ? cachedActionRow
              : null,
        );
      }
      if (message is TextStreamMessage) {
        return _buildTextStreamMessage(
          context,
          message,
          index,
          isSentByMe: isSentByMe,
          groupStatus: groupStatus,
          isStreaming: isStreaming,
          activeId: activeId,
          streamingMsgId: _streamingMsgId,
          isDark: isDark,
        );
      }
      return const SizedBox.shrink();
    }

    // The same turn can expose process rows before and after the first
    // text token replaces TextStreamMessage with TextMessage.
    Widget buildMessage(Message message) {
      if (message is TextMessage) {
        final hasVisibleText =
            _chatSegments[message.id]?.whereType<TextSegment>().any(
              (segment) => segment.hasVisibleText,
            ) ==
            true;
        if (message.id == _streamingMsgId && hasVisibleText) {
          if (!identical(cachedActionMessage, message) ||
              cachedActionStreaming != isStreaming ||
              cachedActionRow == null) {
            cachedActionRow = _buildMessageActionButtons(
              context: context,
              message: message,
              isAi: message.authorId == _aiUser.id,
              isStreaming: isStreaming,
            );
            cachedActionMessage = message;
            cachedActionStreaming = isStreaming;
          }
        } else {
          cachedActionMessage = null;
          cachedActionRow = null;
          cachedActionStreaming = null;
        }
      }
      final bubble = NotificationListener<ReadingSelectionStarted>(
        onNotification: (selection) {
          _readingSelections.add(selection);
          selection.onEnd = () => _readingSelections.remove(selection);
          return _onProcessExpansion(message.id);
        },
        child: buildContents(message),
      );
      final highlighted = message.id == _jumpTargetMessageId
          ? DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: bubble,
            )
          : bubble;
      if (isSentByMe) return highlighted;
      return NotificationListener<ProcessExpansionNotification>(
        onNotification: (_) => _onProcessExpansion(message.id),
        child: highlighted,
      );
    }

    // The provider-backed ID can lag the local ID when the placeholder is
    // inserted, so use page state to attach the notifier on its first build.
    if (initialMessage.id != _streamingMsgId) {
      return buildMessage(initialMessage);
    }
    return ValueListenableBuilder<int>(
      valueListenable: _streamingBubbleRevision,
      builder: (context, _, __) {
        final latestMessage =
            index < controller.messages.length &&
                controller.messages[index].id == initialMessage.id
            ? controller.messages[index]
            : controller.messages
                      .where((message) => message.id == initialMessage.id)
                      .firstOrNull ??
                  initialMessage;
        return buildMessage(latestMessage);
      },
    );
  }

  /// Chat animated list with lazy pagination and auto-scroll control.
  ///
  /// On Android (Material 3) the default overscroll indicator is a
  /// shader-based stretch that does NOT affect platform views (the mermaid
  /// WebView stays rigid while the rest of the content stretches). The
  /// default indicator is replaced with a matrix-based stretch
  /// ([TransformStretchOverscroll]) so the mermaid area stretches together
  /// with the rest of the message content.
  Widget _buildChatAnimatedList(BuildContext context, ChatItem itemBuilder) {
    final list = ChatAnimatedList(
      itemBuilder: itemBuilder,
      // Short transcripts still need a user scroll notification when the
      // reader pulls at the top. Replies no longer contain a nested list.
      physics: const AlwaysScrollableScrollPhysics(),
      onEndReached: _loadMoreMessages,
      scrollController: _chatScrollController,
      // 顶部"没有更多内容了"提示（用户滚到顶部且无更早历史消息时显示）。
      topSliver: _buildNoMoreMessagesSliver(),
      // The shell consumes the keyboard inset. Listen to the actual view
      // only inside this spacer so keyboard frames never rebuild messages.
      bottomSliver: SliverToBoxAdapter(
        child: MediaQuery.fromView(
          view: View.of(context),
          child: Builder(
            builder: (context) {
              final keyboard =
                  MediaQuery.viewInsetsOf(context).bottom >
                  ChatOverlayButtons.keyboardVisibleThreshold;
              // The list already leaves 20 dp below the last message.
              return SizedBox(
                height: keyboard ? ChatOverlayButtons.overlayButtonSize : 0,
              );
            },
          ),
        ),
      ),
      // Scrolling the list must NOT dismiss the soft keyboard — the
      // keyboard stays up while the user reads/scrolls; it is dismissed
      // via the keyboard's own close key or the page's dismiss button.
      // (The library defaults to onDrag, which hides the keyboard on any
      // drag — exactly what the user reported as unwanted.)
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
      // The library's own debounced keyboard scroll (100ms debounce +
      // 250ms animation) runs alongside this page's keyboard-appear
      // scroll. Its animation is smooth (NOT Duration.zero — an instant
      // jump there cancelled this page's scroll mid-flight, which looked
      // like the animation disappearing); when it takes over mid-scroll
      // it continues toward the same bottom and the two read as one
      // continuous slide. The follow-up closes any small gap it leaves.
      // While the initial positioning pass runs (entry / conversation
      // switch), suppress the built-in jump-to-bottom — the page positions
      // the list at the last user message itself. Same-conversation reloads
      // keep the built-in jump so their behavior is unchanged.
      initialScrollToEndMode: _pendingInitialScrollAdjustment
          ? InitialScrollToEndMode.none
          : InitialScrollToEndMode.jump,
      // Initially disable auto-scroll. User must
      // tap the scroll-to-bottom button to enable.
      shouldScrollToEndWhenAtBottom: _autoScrollEnabled,
      shouldScrollToEndWhenSendingMessage: _autoScrollEnabled,
    );
    final useMatrixStretch =
        defaultTargetPlatform == TargetPlatform.android &&
        Theme.of(context).useMaterial3;
    if (!useMatrixStretch) return list;
    return ScrollConfiguration(
      // Disable the default (shader-based) stretch indicator so the
      // matrix-based one below is the only stretch applied.
      behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
      child: TransformStretchOverscroll(
        axisDirection: AxisDirection.down,
        child: list,
      ),
    );
  }

  /// Load-more indicator shown above the message list while older messages
  /// are being loaded.
  ///
  /// Returns a zero-size box unless [_isLoadingMore] is true, so the
  /// [CircularProgressIndicator] is not in the widget tree at all when no
  /// pagination load is running — an indeterminate spinner cannot animate
  /// while it is not displayed, and a library notifier stuck in the loading
  /// state cannot keep a phantom spinner visible either.
  Widget _buildLoadMoreIndicator() {
    if (!_isLoadingMore) return const SizedBox.shrink();
    return TickerMode(
      enabled: TickerMode.of(context) && ChatTabVisibility.of(context),
      child: const Padding(
        key: ValueKey('chat-load-more-indicator'),
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
    );
  }

  /// Top sliver with the "没有更多内容了" hint, shown once the user has
  /// reached the top of the list while no older messages remain.
  Widget _buildNoMoreMessagesSliver() {
    if (!_hasReachedTopWithoutMore || _hasMoreMessages) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Text(
            AppLocalizations.of(context)!.chatNoMoreHistory,
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
        ),
      ),
    );
  }

  /// Builds a text message with its bubble and action buttons.
  Widget _buildTextMessage(
    BuildContext context,
    TextMessage message,
    int index, {
    required bool isSentByMe,
    MessageGroupStatus? groupStatus,
    required bool isDark,
    required bool isStreaming,
    required String? activeId,
    required ChatMessage? savedMessage,
    MessageActionRow? cachedActions,
  }) {
    final isAi = message.authorId == _aiUser.id;

    final actions =
        cachedActions ??
        _buildMessageActionButtons(
          context: context,
          message: message,
          isAi: isAi,
          isStreaming: isStreaming,
        );
    Widget? messageBubble;
    if (isAi) {
      final chatMsg = savedMessage;
      final hasStructuredPartialError =
          chatMsg?.isError == true &&
          chatMsg!.blocks?.any((block) => block is ErrorBlock) == true;
      if (!hasStructuredPartialError &&
          ((chatMsg?.isError == true) || message.text.startsWith('错误:'))) {
        messageBubble = _buildErrorMessageBubble(
          context: context,
          message: message,
          chatMsg: chatMsg,
          onRetry: actions.onRetryOrEdit,
        );
      } else {
        messageBubble = _buildAiMessageBubble(
          message: message,
          isDark: isDark,
          isStreaming: isStreaming,
          activeId: activeId,
          savedMessage: savedMessage,
        );
      }
    } else {
      messageBubble = _buildUserMessageBubble(
        message: message,
        index: index,
        isSentByMe: isSentByMe,
      );
    }

    return Container(
      key: _messageKeys.putIfAbsent(message.id, () => GlobalKey()),
      child: isAi
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                messageBubble!,
                Padding(
                  padding: const EdgeInsets.only(left: 4, top: 2, bottom: 4),
                  child: actions,
                ),
              ],
            )
          : Align(
              alignment: AlignmentDirectional.centerEnd,
              child: UserMessageMenu(
                timestamp: DateFormat('yyyy-MM-dd HH:mm').format(
                  (message.createdAt ?? message.resolvedTime ?? DateTime.now())
                      .toLocal(),
                ),
                actions: actions,
                child: messageBubble,
              ),
            ),
    );
  }

  /// Builder for streaming (textStream) messages.
  Widget _buildTextStreamMessage(
    BuildContext context,
    TextStreamMessage message,
    int index, {
    required bool isSentByMe,
    MessageGroupStatus? groupStatus,
    required bool isStreaming,
    required String? activeId,
    required String? streamingMsgId,
    required bool isDark,
  }) {
    Widget withAssistantSpacing(Widget child) => Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      child: child,
    );

    // If the message has accumulated content (e.g.,
    // after page restoration from background streaming),
    // render it as regular text instead of a spinner.
    // Read the latest reply when this message item is rebuilt. The active
    // bubble's notifier triggers that rebuild without rebuilding the page.
    // The legacy full-reply provider remains a fallback for old direct
    // writers. Manager-driven streams render from live segments and do not
    // keep a second growing full-text provider value.
    final streamingFullReply = activeId == null
        ? ''
        : ref.read(streamingFullReplyProvider(activeId));
    final hasIncrementalLegacyReply =
        activeId != null &&
        _legacyFullReplySnapshots.containsKey('$activeId:${message.id}');
    final segments = _chatSegments[message.id];
    if (streamingFullReply.isNotEmpty &&
        !hasIncrementalLegacyReply &&
        (segments == null || segments.isEmpty) &&
        message.id == streamingMsgId) {
      return withAssistantSpacing(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: KeyedSubtree(
            key: _jumpMarkdownKeys
                .putIfAbsent(message.id, () => {})
                .putIfAbsent(0, GlobalKey.new),
            child: ChatMarkdown(data: streamingFullReply, streaming: true),
          ),
        ),
      );
    }
    // Match the text-message subtree before the first answer token.
    // Otherwise the type transition disposes expanded thoughts and
    // their native selections even when the message ID is unchanged.
    if (segments != null && segments.isNotEmpty) {
      return Container(
        key: _messageKeys.putIfAbsent(message.id, () => GlobalKey()),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _buildSegmentWidgets(
                  messageId: message.id,
                  segments: segments,
                  isDark: isDark,
                  isStreaming: isStreaming,
                  hasSearchMatch: false,
                ),
              ),
            ),
          ],
        ),
      );
    }
    // Check if reasoning content exists for this
    // message. If so, render the reasoning button
    // immediately instead of a spinner, even before
    // the first TextEvent converts the message from
    // textStream to text type.
    final reasoningSections = _reasoningContents[message.id];
    if (reasoningSections != null && reasoningSections.isNotEmpty) {
      return withAssistantSpacing(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ReasoningSection(
                sections: ReasoningSectionData(
                  texts: reasoningSections,
                  // During textStream phase, reasoning
                  // events are still being received (no
                  // TextEvent yet), so streaming is
                  // always true. Once TextEvent arrives,
                  // updateMessage() converts the message
                  // to text type and textMessageBuilder
                  // takes over with the correct flag.
                  streaming:
                      isStreaming &&
                      message.id == _streamingMsgId &&
                      _isReasoningCompletedForMsg[message.id] != true,
                ),
                messageId: message.id,
              ),
            ],
          ),
        ),
      );
    }
    return withAssistantSpacing(
      TickerMode(
        enabled: TickerMode.of(context) && ChatTabVisibility.of(context),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
    );
  }
}
