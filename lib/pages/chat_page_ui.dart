part of 'chat_page.dart';

typedef _MarkdownJumpEntry = ({
  String label,
  String needle,
  String kind,
  int depth,
  int occurrence,
  int? tableIndex,
});

final _outlineParseHtml = MarkdownHtml.defaults.extend({
  for (var level = 1; level <= 6; level++)
    'h$level': HtmlTagSyntax.blockElement,
});

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageUiExt on _ChatPageState {
  void _clearJumpPanelSelection() {
    _jumpPanelSelectedConversationId = null;
    _jumpPanelSelectedMessageId = null;
    _jumpPanelSelectedHeadingKey = null;
  }

  Future<void> _showChatJumpPanel({required bool wide}) async {
    var roleFilter = 0;
    var narrowMessagePaneFraction = .4;
    var jumpInProgress = false;
    var didRevealInitialSelection = false;
    final messageTileKeys = <String, GlobalKey>{};
    var headingTileKeys = <String, GlobalKey>{};
    String? renderedOutline;
    final messageListController = ScrollController();
    final headingListControllers = <String, ScrollController>{};
    final activeId = ref.read(activeConversationIdProvider);
    final activeConversation = ref
        .read(conversationsProvider)
        .where((item) => item.id == activeId)
        .firstOrNull;
    final retainedMessageId =
        _jumpPanelSelectedConversationId == activeId &&
            (_history.any(
                  (message) => message.id == _jumpPanelSelectedMessageId,
                ) ||
                _streamingMsgId == _jumpPanelSelectedMessageId)
        ? _jumpPanelSelectedMessageId
        : null;
    var selectedMessageId =
        retainedMessageId ??
        _currentlyVisibleMessageId() ??
        activeConversation?.messages.lastOrNull?.id ??
        _history.lastOrNull?.id;
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final viewport = MediaQuery.sizeOf(context);
    final viewportHeight = viewport.height;
    final availableViewportHeight =
        (viewportHeight - MediaQuery.viewInsetsOf(context).bottom).clamp(
          0.0,
          viewportHeight,
        );
    final panelHeightFraction = .8;
    final maxPanelHeight = (availableViewportHeight * panelHeightFraction)
        .clamp(0.0, 640.0);
    final compactPanel = maxPanelHeight < 280;
    final assistant = ref
        .read(assistantProvider)
        .where((item) => item.id == activeConversation?.assistantId)
        .firstOrNull;
    List<ChatMessage> jumpMessages() {
      final result = List<ChatMessage>.of(
        activeConversation?.messages ?? const [],
      );
      for (final loaded in _history) {
        final existing = result.indexWhere(
          (message) => message.id == loaded.id,
        );
        if (existing < 0) {
          result.add(loaded);
        } else {
          result[existing] = loaded;
        }
      }
      final id = _streamingMsgId;
      if (id == null) return result;
      final conversationId = ref.read(activeConversationIdProvider);
      final textRuns = <String>[];
      var adjacentText = StringBuffer();
      void flushAdjacentText() {
        if (adjacentText.isNotEmpty) {
          textRuns.add(adjacentText.toString());
          adjacentText = StringBuffer();
        }
      }

      for (final segment in _chatSegments[id] ?? const <MessageSegment>[]) {
        if (segment is! TextSegment) {
          flushAdjacentText();
          continue;
        }
        final value = _streamTextSegmentForJump(segment, conversationId);
        if (segment.liveMarkdownAppend != null ||
            segment.liveTextFragments != null) {
          flushAdjacentText();
          if (value.trim().isNotEmpty) textRuns.add(value);
        } else {
          adjacentText.write(value);
        }
      }
      flushAdjacentText();
      final text = textRuns.isEmpty
          ? _legacyReplyForJump(id, conversationId)
          : textRuns.join('\n\n');
      final existing = result.indexWhere((message) => message.id == id);
      if (existing >= 0) {
        result[existing] = result[existing].copyWith(
          content: text,
          blocks: text.trim().isNotEmpty ? [TextBlock(text: text)] : const [],
        );
      } else if (text.trim().isNotEmpty) {
        result.add(ChatMessage(id: id, role: 'assistant', content: text));
      } else if (existing < 0) {
        result.add(ChatMessage(id: id, role: 'assistant', content: ''));
      }
      return result;
    }

    var selectedHeadingKey =
        _jumpPanelSelectedHeadingKey ??
        _headingKeyAtReadingPosition(
          selectedMessageId,
          message: jumpMessages()
              .where((message) => message.id == selectedMessageId)
              .firstOrNull,
        );

    Widget contents(BuildContext panelContext, StateSetter update) {
      final panelViewportWidth = MediaQuery.sizeOf(panelContext).width;
      final constrainedSheetWidth = (panelViewportWidth - 48).clamp(0.0, 640.0);
      final availableMessages = jumpMessages();
      if (!availableMessages.any(
        (message) => message.id == selectedMessageId,
      )) {
        selectedMessageId = availableMessages.lastOrNull?.id;
        selectedHeadingKey = _headingKeyAtReadingPosition(
          selectedMessageId,
          message: availableMessages.lastOrNull,
        );
      }
      // Outgoing and incoming outlines coexist during the fade, even on A → B → A.
      if (renderedOutline != selectedMessageId) {
        renderedOutline = selectedMessageId;
        headingTileKeys = <String, GlobalKey>{};
      }
      final selectedOutlineMessage = availableMessages
          .where((message) => message.id == selectedMessageId)
          .firstOrNull;
      if (selectedHeadingKey != null && selectedOutlineMessage != null) {
        final entries = _markdownJumpEntriesForMessage(selectedOutlineMessage);
        final retainedKeyExists = entries.any(
          (entry) =>
              '$selectedMessageId\u0000${entry.needle}\u0000${entry.occurrence}' ==
              selectedHeadingKey,
        );
        if (!retainedKeyExists) {
          selectedHeadingKey = _headingKeyAtReadingPosition(
            selectedMessageId,
            message: selectedOutlineMessage,
          );
          if (_jumpPanelSelectedMessageId == selectedMessageId) {
            _jumpPanelSelectedHeadingKey = selectedHeadingKey;
          }
        }
      }
      List<ChatMessage> filteredMessages(int filter) => availableMessages
          .where(
            (message) =>
                filter == 0 ||
                (filter == 1 && message.role == 'user') ||
                (filter == 2 && message.role != 'user'),
          )
          .toList(growable: false);
      final messages = filteredMessages(roleFilter);
      final selectedIndex = messages.indexWhere(
        (message) => message.id == selectedMessageId,
      );
      Future<void> jump(String id, _MarkdownJumpEntry? entry) async {
        if (jumpInProgress) return;
        jumpInProgress = true;
        try {
          final panelRoute = ModalRoute.of(panelContext);
          final succeeded = entry == null
              ? await _jumpToChatMessage(id, alignment: 0)
              : await _jumpToMarkdownBlock(id, entry);
          if (!mounted ||
              !panelContext.mounted ||
              panelRoute?.isCurrent != true)
            return;
          if (!succeeded) {
            _showJumpRetry(
              id,
              entry: entry,
              panelRoute: panelRoute,
              selectionContext: panelContext,
              onSelectionChanged: (key) =>
                  update(() => selectedHeadingKey = key),
            );
            return;
          }
          _jumpPanelSelectedConversationId = activeId;
          _jumpPanelSelectedMessageId = id;
          _jumpPanelSelectedHeadingKey = entry == null
              ? null
              : '$id\u0000${entry.needle}\u0000${entry.occurrence}';
          Navigator.of(panelContext).pop();
        } finally {
          jumpInProgress = false;
        }
      }

      void revealMessage(String id, int index, [int attempt = 0]) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!panelContext.mounted || !messageListController.hasClients) {
            return;
          }
          final tileContext = messageTileKeys[id]?.currentContext;
          if (tileContext != null) {
            Scrollable.ensureVisible(
              tileContext,
              alignment: .5,
              duration: MediaQuery.disableAnimationsOf(panelContext)
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
            );
            return;
          }
          if (attempt >= 8 || messages.isEmpty) return;
          final position = messageListController.position;
          var nearestIndex = -1;
          var nearestHeight = 64.0;
          var nearestDistance = messages.length + 1;
          for (final entry in messages.asMap().entries) {
            final anchorContext =
                messageTileKeys[entry.value.id]?.currentContext;
            final object = anchorContext?.findRenderObject();
            if (object is! RenderBox || !object.hasSize) continue;
            final distance = (entry.key - index).abs();
            if (distance < nearestDistance) {
              nearestDistance = distance;
              nearestIndex = entry.key;
              nearestHeight = object.size.height;
            }
          }
          final divisor = messages.length > 1 ? messages.length - 1 : 1;
          final averageExtent = (position.maxScrollExtent / divisor).clamp(
            48.0,
            112.0,
          );
          final estimate = nearestIndex < 0
              ? position.maxScrollExtent * index / divisor
              : position.pixels +
                    (index - nearestIndex) *
                        ((nearestHeight + averageExtent) / 2);
          messageListController.jumpTo(
            estimate.clamp(0.0, position.maxScrollExtent),
          );
          revealMessage(id, index, attempt + 1);
        });
      }

      void revealHeading(String id, String? headingKey, [int attempt = 0]) {
        final controller = headingListControllers.putIfAbsent(
          id,
          ScrollController.new,
        );
        final message = availableMessages
            .where((item) => item.id == id)
            .firstOrNull;
        if (message == null) return;
        final entries = _markdownJumpEntriesForMessage(message);
        final entryIndex = headingKey == null
            ? -1
            : entries.indexWhere(
                (entry) =>
                    '$id\u0000${entry.needle}\u0000${entry.occurrence}' ==
                    headingKey,
              );
        final targetIndex = entryIndex;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!panelContext.mounted || !controller.hasClients) {
            return;
          }
          if (entryIndex < 0) {
            if (controller.positions.length == 1 && controller.offset != 0) {
              controller.jumpTo(0);
            }
            return;
          }
          final key = headingKey!;
          final tileContext = headingTileKeys[key]?.currentContext;
          if (tileContext != null) {
            Scrollable.ensureVisible(
              tileContext,
              alignment: .5,
              duration: MediaQuery.disableAnimationsOf(panelContext)
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
            );
            return;
          }
          if (attempt >= 8 || controller.positions.length != 1) return;
          final position = controller.position;
          final divisor = entries.length > 1 ? entries.length - 1 : 1;
          controller.jumpTo(
            (position.maxScrollExtent * targetIndex / divisor).clamp(
              0.0,
              position.maxScrollExtent,
            ),
          );
          revealHeading(id, headingKey, attempt + 1);
        });
      }

      if (!didRevealInitialSelection && selectedIndex >= 0) {
        didRevealInitialSelection = true;
        revealMessage(selectedMessageId!, selectedIndex);
        revealHeading(selectedMessageId!, selectedHeadingKey);
      }
      void navigateToIndex(int index) {
        if (index < 0 || index >= messages.length) return;
        final message = messages[index];
        update(() {
          selectedMessageId = message.id;
          selectedHeadingKey = _headingKeyAtReadingPosition(
            message.id,
            message: message,
          );
          _jumpPanelSelectedConversationId = activeId;
          _jumpPanelSelectedMessageId = message.id;
          _jumpPanelSelectedHeadingKey = selectedHeadingKey;
        });
        revealMessage(message.id, index);
        revealHeading(message.id, selectedHeadingKey);
      }

      void selectRoleFilter(int nextFilter) {
        final candidates = filteredMessages(nextFilter);
        int positionOf(String id) {
          final position = _history.indexWhere((message) => message.id == id);
          return position < 0 && id == _streamingMsgId
              ? _history.length
              : position;
        }

        final current = positionOf(selectedMessageId ?? '');
        final nearest =
            candidates
                .map(
                  (message) => (
                    message: message,
                    distance: (positionOf(message.id) - current).abs(),
                  ),
                )
                .toList()
              ..sort((a, b) => a.distance.compareTo(b.distance));
        update(() {
          roleFilter = nextFilter;
          if (candidates.isNotEmpty &&
              !candidates.any((message) => message.id == selectedMessageId)) {
            final message = nearest.first.message;
            selectedMessageId = message.id;
            selectedHeadingKey = _headingKeyAtReadingPosition(
              message.id,
              message: message,
            );
            _jumpPanelSelectedConversationId = activeId;
            _jumpPanelSelectedMessageId = message.id;
            _jumpPanelSelectedHeadingKey = selectedHeadingKey;
          }
        });
        final selected = candidates.indexWhere(
          (message) => message.id == selectedMessageId,
        );
        if (selected >= 0) revealMessage(selectedMessageId!, selected);
        if (selected >= 0) {
          revealHeading(selectedMessageId!, selectedHeadingKey);
        }
      }

      final scale = MediaQuery.textScalerOf(panelContext);
      final roles = [l.chatJumpAll, l.chatJumpUser, l.chatJumpAssistant];
      final showSegments =
          wide ||
          (!compactPanel &&
              panelViewportWidth >= 380 &&
              scale.scale(14) <= 15 &&
              roles.every((label) => label.runes.length <= 9));
      Widget roleSegments() => SegmentedButton<int>(
        showSelectedIcon: wide,
        style: wide
            ? null
            : const ButtonStyle(
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 4),
                ),
              ),
        segments: [
          for (final (index, label) in roles.indexed)
            ButtonSegment(
              value: index,
              label: ConstrainedText(label, maxLines: 1),
            ),
        ],
        selected: {roleFilter},
        onSelectionChanged: (selection) => selectRoleFilter(selection.first),
      );
      return RepaintBoundary(
        key: const ValueKey('chat-jump-panel'),
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: wide ? 460 : maxPanelHeight),
            child: SizedBox(
              width: wide
                  ? (panelViewportWidth - 48).clamp(552.0, 580.0)
                  : panelViewportWidth >= 600
                  ? constrainedSheetWidth
                  : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!wide)
                      Container(
                        key: const ValueKey('chat-jump-sheet-handle'),
                        width: 32,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: cs.onSurfaceVariant.withValues(alpha: .45),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(child: Text(l.chatJumpTitle)),
                        IconButton(
                          tooltip: l.actionClose,
                          onPressed: () => Navigator.pop(panelContext),
                          icon: const Icon(Icons.close),
                          visualDensity: compactPanel
                              ? VisualDensity.compact
                              : VisualDensity.standard,
                          constraints: compactPanel
                              ? const BoxConstraints.tightFor(
                                  width: 36,
                                  height: 36,
                                )
                              : null,
                          padding: compactPanel ? EdgeInsets.zero : null,
                        ),
                      ],
                    ),
                    if (!compactPanel) const SizedBox(height: 8),
                    if (!wide)
                      Row(
                        children: [
                          if (showSegments)
                            Expanded(child: roleSegments())
                          else
                            PopupMenuButton<int>(
                              useRootNavigator: true,
                              clipBehavior: Clip.antiAlias,
                              tooltip: l.chatJumpMessages,
                              initialValue: roleFilter,
                              onSelected: selectRoleFilter,
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: 0,
                                  child: Text(l.chatJumpAll),
                                ),
                                PopupMenuItem(
                                  value: 1,
                                  child: Text(l.chatJumpUser),
                                ),
                                PopupMenuItem(
                                  value: 2,
                                  child: Text(l.chatJumpAssistant),
                                ),
                              ],
                              child: SizedBox(
                                height: 36,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(switch (roleFilter) {
                                        1 => l.chatJumpUser,
                                        2 => l.chatJumpAssistant,
                                        _ => l.chatJumpAll,
                                      }),
                                      const Icon(Icons.arrow_drop_down),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (!showSegments) const Spacer(),
                          IconButton(
                            tooltip: l.chatJumpPrevious,
                            onPressed: selectedIndex <= 0
                                ? null
                                : () => navigateToIndex(selectedIndex - 1),
                            icon: const Icon(Icons.chevron_left),
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 36,
                              height: 36,
                            ),
                            padding: EdgeInsets.zero,
                          ),
                          IconButton(
                            tooltip: l.chatJumpNext,
                            onPressed:
                                selectedIndex < 0 ||
                                    selectedIndex >= messages.length - 1
                                ? null
                                : () => navigateToIndex(selectedIndex + 1),
                            icon: const Icon(Icons.chevron_right),
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 36,
                              height: 36,
                            ),
                            padding: EdgeInsets.zero,
                          ),
                          PopupMenuButton<int>(
                            tooltip: l.chatJumpMessages,
                            enabled: messages.isNotEmpty,
                            onSelected: (edge) => navigateToIndex(
                              edge == 0 ? 0 : messages.length - 1,
                            ),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 0,
                                child: Text(l.chatJumpFirst),
                              ),
                              PopupMenuItem(
                                value: 1,
                                child: Text(l.chatJumpLast),
                              ),
                            ],
                            icon: const Icon(Icons.more_horiz),
                          ),
                        ],
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(child: roleSegments()),
                          IconButton(
                            tooltip: l.chatJumpFirst,
                            onPressed: messages.isEmpty
                                ? null
                                : () => navigateToIndex(0),
                            icon: const Icon(Icons.first_page),
                          ),
                          IconButton(
                            tooltip: l.chatJumpPrevious,
                            onPressed: selectedIndex <= 0
                                ? null
                                : () => navigateToIndex(selectedIndex - 1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            tooltip: l.chatJumpNext,
                            onPressed:
                                selectedIndex < 0 ||
                                    selectedIndex >= messages.length - 1
                                ? null
                                : () => navigateToIndex(selectedIndex + 1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                          IconButton(
                            tooltip: l.chatJumpLast,
                            onPressed: messages.isEmpty
                                ? null
                                : () => navigateToIndex(messages.length - 1),
                            icon: const Icon(Icons.last_page),
                          ),
                        ],
                      ),
                    ],
                    if (wide) const SizedBox(height: 8),
                    Flexible(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final dividerHeight = constraints.maxHeight < 240
                              ? 20.0
                              : 40.0;
                          final listSpace =
                              (constraints.maxHeight - dividerHeight).clamp(
                                0.0,
                                constraints.maxHeight,
                              );
                          final minimum =
                              (96.0 / (listSpace == 0 ? 1 : listSpace)).clamp(
                                .2,
                                .5,
                              );
                          final fraction = narrowMessagePaneFraction.clamp(
                            minimum,
                            1 - minimum,
                          );
                          final messagePaneHeight = listSpace * fraction;
                          final messagesList = messages.isEmpty
                              ? Center(child: Text(l.chatEmptyConversation))
                              : ListView.builder(
                                  controller: messageListController,
                                  primary: false,
                                  itemCount: messages.length,
                                  itemBuilder: (context, index) {
                                    final message = messages[index];
                                    final user = message.role == 'user';
                                    final content = _messageTextForJump(message)
                                        .trim();
                                    final summary = content.isNotEmpty
                                        ? _jumpReplyLabel(message)
                                        : message.attachments.isNotEmpty
                                        ? message.attachments
                                              .map(
                                                (attachment) =>
                                                    attachment.fileName,
                                              )
                                              .where((name) => name.isNotEmpty)
                                              .join(', ')
                                        : message.toolCalls?.isNotEmpty == true
                                        ? message.toolCalls!
                                              .map((tool) => tool.name)
                                              .join(', ')
                                        : message.reasoningContent
                                                  ?.trim()
                                                  .isNotEmpty ==
                                              true
                                        ? l.chatReasoning
                                        : message.isError
                                        ? l.chatErrorPrefix
                                        : l.chatNoTextMessage;
                                    return Material(
                                      key: messageTileKeys.putIfAbsent(
                                        message.id,
                                        GlobalKey.new,
                                      ),
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                      clipBehavior: Clip.antiAlias,
                                      child: ListTile(
                                        key: ValueKey(
                                          'chat-jump-message-${message.id}',
                                        ),
                                        dense: true,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        selected:
                                            message.id == selectedMessageId,
                                        selectedTileColor:
                                            cs.secondaryContainer,
                                        leading: user
                                            ? const Icon(Icons.person_outline)
                                            : Text(
                                                assistant?.emoji.isNotEmpty ==
                                                        true
                                                    ? assistant!.emoji
                                                    : '✨',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium,
                                              ),
                                        title: ChatJumpSummary(
                                          summary.replaceAll(
                                            RegExp(r'\s+'),
                                            ' ',
                                          ),
                                        ),
                                        trailing:
                                            !user &&
                                                _markdownJumpEntriesForMessage(
                                                  message,
                                                ).isNotEmpty
                                            ? IconButton(
                                                key: ValueKey(
                                                  'chat-jump-outline-${message.id}',
                                                ),
                                                tooltip: l.chatJumpParagraphs,
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: () {
                                                  update(() {
                                                    selectedMessageId =
                                                        message.id;
                                                    selectedHeadingKey =
                                                        _headingKeyAtReadingPosition(
                                                          message.id,
                                                          message: message,
                                                        );
                                                    _jumpPanelSelectedConversationId =
                                                        activeId;
                                                    _jumpPanelSelectedMessageId =
                                                        message.id;
                                                    _jumpPanelSelectedHeadingKey =
                                                        selectedHeadingKey;
                                                  });
                                                  revealHeading(
                                                    message.id,
                                                    selectedHeadingKey,
                                                  );
                                                },
                                                icon: const Icon(
                                                  Icons.format_list_bulleted,
                                                ),
                                              )
                                            : null,
                                        onTap: () => jump(message.id, null),
                                      ),
                                    );
                                  },
                                );
                          final headingsList = AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, .025),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: _buildJumpParagraphs(
                              availableMessages,
                              selectedMessageId,
                              selectedHeadingKey,
                              scrollController: selectedMessageId == null
                                  ? null
                                  : headingListControllers.putIfAbsent(
                                      selectedMessageId!,
                                      ScrollController.new,
                                    ),
                              itemKeys: headingTileKeys,
                              wide
                                  ? 260
                                  : panelViewportWidth >= 600
                                  ? (panelViewportWidth - 48).clamp(0.0, 640.0)
                                  : panelViewportWidth,
                              jump,
                            ),
                          );
                          void adjustMessagePane(double delta) => update(() {
                            narrowMessagePaneFraction = (fraction + delta)
                                .clamp(minimum, 1 - minimum);
                          });
                          final paneDivider = wide
                              ? const SizedBox(width: 1)
                              : Focus(
                                  skipTraversal: false,
                                  onKeyEvent: (_, event) {
                                    if (event is! KeyDownEvent) {
                                      return KeyEventResult.ignored;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowUp) {
                                      adjustMessagePane(-.05);
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowDown) {
                                      adjustMessagePane(.05);
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: Semantics(
                                    key: const ValueKey(
                                      'chat-jump-pane-resize',
                                    ),
                                    slider: true,
                                    focusable: true,
                                    label:
                                        '${l.chatJumpMessages}, ${l.chatJumpParagraphs}',
                                    value: '${(fraction * 100).round()}%',
                                    increasedValue:
                                        '${((fraction + .05).clamp(minimum, 1 - minimum) * 100).round()}%',
                                    decreasedValue:
                                        '${((fraction - .05).clamp(minimum, 1 - minimum) * 100).round()}%',
                                    onIncrease: () => adjustMessagePane(.05),
                                    onDecrease: () => adjustMessagePane(-.05),
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onVerticalDragUpdate: (details) =>
                                          adjustMessagePane(
                                            details.delta.dy / listSpace,
                                          ),
                                      child: SizedBox(
                                        height: dividerHeight,
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Divider(
                                                color: cs.outlineVariant,
                                              ),
                                            ),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                              child: Icon(
                                                Icons.drag_handle,
                                                size: 18,
                                                color: cs.primary,
                                              ),
                                            ),
                                            Expanded(
                                              child: Divider(
                                                color: cs.outlineVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                          Widget pane(
                            String title,
                            Widget list, {
                            required double height,
                            Widget? trailing,
                          }) => SizedBox(
                            height: height,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start: 8,
                                    bottom: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: ConstrainedText(
                                          title,
                                          maxLines: 1,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall
                                              ?.copyWith(color: cs.primary),
                                        ),
                                      ),
                                      ?trailing,
                                    ],
                                  ),
                                ),
                                Expanded(child: list),
                              ],
                            ),
                          );
                          final counter = Text(
                            '${selectedIndex < 0 ? 0 : selectedIndex + 1} / ${messages.length}',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(color: cs.onSurfaceVariant),
                          );
                          final iconOnly =
                              compactPanel ||
                              scale.scale(14) > 18 ||
                              (!wide && panelViewportWidth < 360);
                          void startMessage() =>
                              jump(messages[selectedIndex].id, null);
                          const startKey = ValueKey('chat-jump-message-start');
                          final startAction = selectedIndex < 0
                              ? null
                              : iconOnly
                              ? IconButton(
                                  key: startKey,
                                  tooltip: l.chatJumpMessageStart,
                                  onPressed: startMessage,
                                  icon: const Icon(
                                    Icons.vertical_align_top,
                                    size: 20,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                )
                              : Flexible(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    widthFactor: 1,
                                    child: TextButton.icon(
                                      key: startKey,
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      icon: const Icon(
                                        Icons.vertical_align_top,
                                        size: 18,
                                      ),
                                      label: ConstrainedText(
                                        l.chatJumpMessageStart,
                                        maxLines: 1,
                                      ),
                                      onPressed: startMessage,
                                    ),
                                  ),
                                );
                          if (wide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: pane(
                                    l.chatJumpMessages,
                                    messagesList,
                                    trailing: counter,
                                    height: constraints.maxHeight,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: VerticalDivider(
                                    width: 1,
                                    color: cs.outlineVariant,
                                  ),
                                ),
                                Expanded(
                                  child: pane(
                                    l.chatJumpParagraphs,
                                    headingsList,
                                    height: constraints.maxHeight,
                                    trailing: startAction,
                                  ),
                                ),
                              ],
                            );
                          }
                          final messageHeight = messagePaneHeight;
                          return Column(
                            children: [
                              pane(
                                l.chatJumpMessages,
                                messagesList,
                                trailing: counter,
                                height: messageHeight,
                              ),
                              paneDivider,
                              Expanded(
                                child: pane(
                                  l.chatJumpParagraphs,
                                  headingsList,
                                  height:
                                      constraints.maxHeight -
                                      messageHeight -
                                      dividerHeight,
                                  trailing: startAction,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget panelContent(BuildContext panelContext) =>
        ValueListenableBuilder<int>(
          valueListenable: _streamingBubbleRevision,
          builder: (context, _, _) => StatefulBuilder(builder: contents),
        );

    if (wide) {
      await showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierColor: cs.scrim.withValues(alpha: .32),
        animationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (ctx) => Dialog(
          alignment: Alignment.center,
          insetPadding: const EdgeInsets.all(24),
          child: panelContent(ctx),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        useSafeArea: true,
        barrierColor: cs.scrim.withValues(alpha: .32),
        backgroundColor: cs.surfaceContainerHigh,
        constraints: const BoxConstraints(maxWidth: 640),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (ctx) => panelContent(ctx),
      );
    }
    messageListController.dispose();
    for (final controller in headingListControllers.values) {
      controller.dispose();
    }
  }

  void _showJumpRetry(
    String messageId, {
    _MarkdownJumpEntry? entry,
    Route<dynamic>? panelRoute,
    BuildContext? selectionContext,
    ValueChanged<String?>? onSelectionChanged,
  }) {
    final l = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l.chatJumpLoadFailed),
        action: SnackBarAction(
          label: l.actionRetry,
          onPressed: () async {
            final succeeded = entry == null
                ? await _jumpToChatMessage(messageId, alignment: 0)
                : await _jumpToMarkdownBlock(messageId, entry);
            if (!succeeded || !mounted) {
              return;
            }
            _jumpPanelSelectedConversationId = ref.read(
              activeConversationIdProvider,
            );
            _jumpPanelSelectedMessageId = messageId;
            _jumpPanelSelectedHeadingKey = entry == null
                ? null
                : '$messageId\u0000${entry.needle}\u0000${entry.occurrence}';
            if (panelRoute?.isCurrent == true &&
                selectionContext?.mounted == true &&
                mounted) {
              onSelectionChanged?.call(_jumpPanelSelectedHeadingKey);
            }
            if (panelRoute?.isCurrent == true && mounted) {
              panelRoute?.navigator?.pop();
            }
          },
        ),
      ),
    );
  }

  String _messageTextForJump(ChatMessage message) {
    final blockText = <String>[];
    var consecutiveText = StringBuffer();
    for (final block in message.blocks ?? const <MessageBlock>[]) {
      if (block is TextBlock) {
        consecutiveText.write(block.text);
      } else if (consecutiveText.isNotEmpty) {
        blockText.add(consecutiveText.toString());
        consecutiveText = StringBuffer();
      }
    }
    if (consecutiveText.isNotEmpty) blockText.add(consecutiveText.toString());
    if (blockText.isNotEmpty) return blockText.join('\n\n');
    final sections = message.textSections
        ?.where((section) => section.trim().isNotEmpty)
        .join('\n\n');
    if (sections?.isNotEmpty == true) return sections!;
    return message.content;
  }

  String _streamTextSegmentForJump(
    TextSegment segment,
    String? conversationId,
  ) {
    if (segment.liveTextFragments != null) {
      return segment.liveTextFragments!.join();
    }
    if (segment.liveMarkdownAppend != null) {
      final published = conversationId != null && segment.chunkIndex != null
          ? ref
                .read(chatStreamManagerProvider)
                .publishedTextChunkFor(conversationId, segment.chunkIndex!)
          : null;
      return published ??
          '${segment.liveMarkdownSeed ?? ''}${segment.liveMarkdownAppend}';
    }
    return segment.text;
  }

  // Match _buildTextStreamMessage: only direct legacy writers with no
  // segments and no incremental snapshot render the full reply verbatim.
  String _legacyReplyForJump(String id, String? conversationId) {
    if (conversationId == null ||
        _chatSegments[id]?.isNotEmpty == true ||
        _legacyFullReplySnapshots.containsKey('$conversationId:$id')) {
      return '';
    }
    return ref.read(streamingFullReplyProvider(conversationId));
  }

  List<String> _markdownSectionsForJump(ChatMessage message) {
    final segments = _chatSegments[message.id];
    final conversationId = ref.read(activeConversationIdProvider);
    List<String> sectionsFromSegments(List<MessageSegment> source) => [
      for (final segment in mergeConsecutiveTextSegments(source))
        if (segment is TextSegment)
          _streamTextSegmentForJump(segment, conversationId),
    ].where((section) => section.trim().isNotEmpty).toList(growable: false);

    if (message.id == _streamingMsgId) {
      if (segments == null || segments.isEmpty) {
        final reply = _legacyReplyForJump(message.id, conversationId);
        return reply.trim().isEmpty ? const [] : [reply];
      }
      return sectionsFromSegments(segments);
    }
    final blocks = message.blocks;
    if (blocks != null && blocks.isNotEmpty) {
      final sections = sectionsFromSegments(blocksToSegments(blocks));
      if (sections.isNotEmpty) return sections;
    }

    if (segments != null && segments.isNotEmpty) {
      final sections = sectionsFromSegments(segments);
      if (sections.isNotEmpty) return sections;
    }

    final textSections = message.textSections
        ?.where((section) => section.trim().isNotEmpty)
        .toList(growable: false);
    if (textSections?.isNotEmpty == true) return textSections!;
    return [message.content];
  }

  List<_MarkdownJumpEntry> _markdownJumpEntriesForMessage(
    ChatMessage message,
  ) => _markdownJumpEntriesForSections(_markdownSectionsForJump(message));

  String _jumpReplyLabel(ChatMessage message) => _plainJumpText(
    _messageTextForJump(message)
        .split('\n')
        .map(_stripMarkdownContainerPrefixes)
        .map((line) => line.replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s+'), ''))
        .map((line) => line.replaceFirst(RegExp(r'\s+#+\s*$'), ''))
        .join(' '),
  );

  String? _currentlyVisibleMessageId({bool assistantOnly = false}) {
    final liveMessageId = _streamingMsgId;
    if (!_chatScrollController.hasClients)
      return liveMessageId ?? _history.lastOrNull?.id;
    final viewport =
        _chatScrollController.position.context.notificationContext
                ?.findRenderObject()
            as RenderBox?;
    if (viewport == null || !viewport.attached)
      return liveMessageId ?? _history.lastOrNull?.id;
    final top = viewport.localToGlobal(Offset.zero).dy;
    final bottom = top + viewport.size.height;
    final center = (top + bottom) / 2;
    String? closest;
    String? containingCenter;
    var distance = double.infinity;
    final candidates = List<ChatMessage>.of(_history);
    if (liveMessageId != null &&
        !candidates.any((message) => message.id == liveMessageId)) {
      candidates.add(
        ChatMessage(id: liveMessageId, role: 'assistant', content: ''),
      );
    }
    for (final message in candidates) {
      if (assistantOnly && message.role == 'user') continue;
      final box =
          _messageKeys[message.id]?.currentContext?.findRenderObject()
              as RenderBox?;
      if (box == null || !box.attached) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.bottom <= top || rect.top >= bottom) continue;
      if (rect.top <= center && rect.bottom >= center) {
        containingCenter ??= message.id;
      }
      final nextDistance = (rect.center.dy - center).abs();
      if (nextDistance < distance) {
        closest = message.id;
        distance = nextDistance;
      }
    }
    return containingCenter ??
        closest ??
        liveMessageId ??
        _history.reversed
            .where((message) => !assistantOnly || message.role != 'user')
            .firstOrNull
            ?.id;
  }

  String? _headingKeyAtReadingPosition(
    String? messageId, {
    ChatMessage? message,
  }) {
    if (messageId == null || !_chatScrollController.hasClients) return null;
    final viewport =
        _chatScrollController.position.context.notificationContext
                ?.findRenderObject()
            as RenderBox?;
    final messageContext = _messageKeys[messageId]?.currentContext;
    final messageRender = messageContext?.findRenderObject();
    if (viewport == null ||
        !viewport.attached ||
        messageRender == null ||
        !messageRender.attached) {
      return null;
    }

    final markdown = _jumpMarkdownKeys[messageId];
    if (markdown == null || markdown.isEmpty) return null;
    final paragraphs = <RenderParagraph>[];
    void visit(RenderObject object) {
      if (object is RenderParagraph) paragraphs.add(object);
      object.visitChildren(visit);
    }

    for (final key in markdown.values) {
      final object = key.currentContext?.findRenderObject();
      if (object != null) visit(object);
    }
    if (paragraphs.isEmpty) return null;
    bool isInsideNonHeadingBlock(RenderObject object) {
      RenderObject? current = object.parent;
      while (current != null && !identical(current, messageRender)) {
        if (current is RenderTable || current is RenderSourceAtom) return true;
        current = current.parent;
      }
      return false;
    }

    final headingParagraphs = paragraphs
        .where((paragraph) => !isInsideNonHeadingBlock(paragraph))
        .toList();

    final targetMessage =
        message ?? _history.where((item) => item.id == messageId).firstOrNull;
    if (targetMessage == null) return null;
    final entries = _markdownJumpEntriesForMessage(targetMessage)
        .where((entry) => entry.kind.startsWith('H'))
        .toList();
    final viewportTop = viewport.localToGlobal(Offset.zero).dy;
    final viewportCenter = viewportTop + viewport.size.height / 2;
    _MarkdownJumpEntry? closestEntry;
    var distance = double.infinity;
    for (final entry in entries) {
      final needle = _normalizedOutlineText(entry.needle);
      final matches = headingParagraphs
          .where(
            (paragraph) =>
                _normalizeJumpText(ChatMarkdown.outlineText(paragraph)) ==
                needle,
          )
          .toList();
      if (entry.occurrence >= matches.length) continue;
      final paragraph = matches[entry.occurrence];
      final top = paragraph.localToGlobal(Offset.zero).dy;
      final candidateDistance = (top - viewportCenter).abs();
      if (candidateDistance < distance) {
        closestEntry = entry;
        distance = candidateDistance;
      }
    }
    if (closestEntry == null) return null;
    return '$messageId\u0000${closestEntry.needle}\u0000${closestEntry.occurrence}';
  }

  Widget _buildJumpParagraphs(
    List<ChatMessage> messages,
    String? selectedMessageId,
    String? selectedHeadingKey,
    double availableWidth,
    Future<void> Function(String messageId, _MarkdownJumpEntry? entry) onJump, {
    Map<String, GlobalKey>? itemKeys,
    ScrollController? scrollController,
  }) {
    final message = messages
        .where((item) => item.id == selectedMessageId)
        .firstOrNull;
    if (message == null) {
      return Center(
        child: Text(AppLocalizations.of(context)!.chatEmptyConversation),
      );
    }
    final entries = message.role == 'user'
        ? const <_MarkdownJumpEntry>[]
        : _markdownJumpEntriesForMessage(message);
    final indent = availableWidth < 360 ? 12.0 : 16.0;
    final l = AppLocalizations.of(context)!;
    return ListView.builder(
      controller: scrollController,
      primary: false,
      key: ValueKey('chat-jump-headings-${message.id}'),
      itemCount: entries.isEmpty ? 1 : entries.length,
      itemBuilder: (context, index) {
        if (entries.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              l.chatJumpNoHeadings,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final entryIndex = index;
        final entry = entries[entryIndex];
        final key =
            '${message.id}\u0000${entry.needle}\u0000${entry.occurrence}';
        final selected = key == selectedHeadingKey;
        final size = (16 - entry.depth).clamp(12, 16).toDouble();
        final weight = switch (entry.depth) {
          0 || 1 => FontWeight.w600,
          2 || 3 => FontWeight.w500,
          _ => FontWeight.w400,
        };
        return Semantics(
          key: ValueKey('chat-jump-block-$entryIndex'),
          selected: selected,
          child: Material(
            key: itemKeys?.putIfAbsent(
              '${message.id}\u0000${entry.needle}\u0000${entry.occurrence}',
              GlobalKey.new,
            ),
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onJump(message.id, entry),
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: selected
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: entry.depth * indent,
                    ),
                    child: Row(
                      children: [
                        if (selected)
                          Container(
                            width: 3,
                            height: 20,
                            margin: const EdgeInsetsDirectional.only(end: 9),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          )
                        else
                          const SizedBox(width: 12),
                        Expanded(
                          child: ChatJumpSummary(
                            entry.label,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: size,
                              fontWeight: weight,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (selected)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 8,
                              end: 10,
                            ),
                            child: Icon(
                              Icons.check,
                              size: 18,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<_MarkdownJumpEntry> _markdownJumpEntriesForSections(
    List<String> markdownSections,
  ) {
    final entries = <_MarkdownJumpEntry>[];
    final renderedTextOccurrences = <String, int>{};
    for (final markdown in markdownSections) {
      if (markdown.trim().isEmpty) continue;
      entries.addAll(
        _markdownJumpEntriesForSection(markdown, renderedTextOccurrences),
      );
    }
    if (entries.isEmpty) return entries;
    final firstDepth = entries
        .map((entry) => entry.depth)
        .reduce((a, b) => a < b ? a : b);
    return entries
        .map(
          (entry) => (
            label: entry.label,
            needle: entry.needle,
            kind: entry.kind,
            depth: entry.depth - firstDepth,
            occurrence: entry.occurrence,
            tableIndex: entry.tableIndex,
          ),
        )
        .toList(growable: false);
  }

  List<_MarkdownJumpEntry> _markdownJumpEntriesForSection(
    String markdown,
    Map<String, int> renderedTextOccurrences,
  ) {
    final document = Plusparse.parse(
      ChatMarkdown.prepareSource(markdown),
      html: _outlineParseHtml,
    );
    final entries = <_MarkdownJumpEntry>[];
    final occurrences = Map<String, int>.of(renderedTextOccurrences);

    String inlineText(
      List<MdNode> nodes, {
      bool renderInlineObjectsAsText = false,
    }) => nodes.map((node) {
      return switch (node) {
        MdText(:final text) => text,
        MdInlineCode(:final text) => text,
        MdInlineLatex(:final tex) => renderInlineObjectsAsText ? tex : '\uFFFC',
        MdImage(:final alt) => renderInlineObjectsAsText ? alt : '\uFFFC',
        MdSourceTag(:final id) => renderInlineObjectsAsText ? id : '\uFFFC',
        MdFootnoteReference(:final number) =>
          renderInlineObjectsAsText ? '$number' : '\uFFFC',
        MdLineBreak() => ' ',
        // Inline HTML headings render as part of the surrounding paragraph.
        // Include their text in duplicate matching without adding an entry.
        MdCustomBlock(
          type: htmlElementType,
          data: HtmlElementData(:final name, :final children, block: false),
        )
            when RegExp(r'^h[1-6]$').hasMatch(name) =>
          inlineText(
            children,
            renderInlineObjectsAsText: renderInlineObjectsAsText,
          ),
        MdBold(:final children) ||
        MdItalic(:final children) ||
        MdStrike(:final children) ||
        MdUnderline(:final children) ||
        MdSuperscript(:final children) ||
        MdSubscript(:final children) ||
        MdHighlight(:final children) ||
        MdLink(:final children) => inlineText(
          children,
          renderInlineObjectsAsText: renderInlineObjectsAsText,
        ),
        _ => '',
      };
    }).join();

    String normalized(String text) => _normalizeJumpText(text);

    String normalizedSourceHeading(String source) {
      final parsed = Plusparse.parse('# $source');
      final heading = parsed.children.whereType<MdHeading>().firstOrNull;
      return normalized(
        heading == null
            ? SourceProjection(source).plain
            : inlineText(heading.children),
      );
    }

    int quoteDepth(String source) {
      var candidate = source.trimLeft();
      var depth = 0;
      while (candidate.startsWith('>')) {
        depth++;
        candidate = candidate.substring(1).trimLeft();
      }
      return depth;
    }

    int indentationColumns(String source) {
      var columns = 0;
      for (final codeUnit in source.codeUnits) {
        if (codeUnit == 0x20) {
          columns++;
        } else if (codeUnit == 0x09) {
          columns += 4 - columns % 4;
        } else {
          break;
        }
      }
      return columns;
    }

    int listContentColumn(String source, int indent, Match marker) {
      final whitespace = marker.group(1)!;
      final markerColumn = indent + marker.end - whitespace.length;
      if (marker.end == source.length) return markerColumn + 1;
      var whitespaceColumns = 0;
      for (final codeUnit in whitespace.codeUnits) {
        if (codeUnit == 0x20) {
          whitespaceColumns++;
        } else if (codeUnit == 0x09) {
          whitespaceColumns += 4 - (markerColumn + whitespaceColumns) % 4;
        }
      }
      return whitespaceColumns > 4
          ? markerColumn + 1
          : markerColumn + whitespaceColumns;
    }

    String stripQuotePrefixes(String source) {
      var result = source;
      while (result.trimLeft().startsWith('>')) {
        final leading = result.length - result.trimLeft().length;
        final quote = result.trimLeft();
        result =
            result.substring(0, leading) +
            quote.replaceFirst(RegExp(r'^>[ \t]?'), '');
      }
      return result;
    }

    bool isSpacedThematicBreak(String source, {bool atBlockBoundary = false}) {
      final compact = source.replaceAll(RegExp(r'\s'), '');
      return RegExp(r'^\*{3,}$').hasMatch(compact) ||
          RegExp(r'^_{3,}$').hasMatch(compact) ||
          ((atBlockBoundary || source.contains(RegExp(r'\s'))) &&
              RegExp(r'^-{3,}$').hasMatch(compact));
    }

    final indentedCodeHeadingCandidates = <String, List<int>>{};
    final sourceHeadingOccurrences = <String, int>{};
    final realSourceHeadingCounts = <String, int>{};
    final indentedCodeTextCounts = <String, int>{};
    final codeTextCountsBeforeHeadings = <String, List<int>>{};
    final indentedCodeParagraphLines = <String>[];
    final listContentColumns = <int>[];
    final sourceLines = markdown.replaceAll('\r\n', '\n').split('\n');
    String? codeFenceCharacter;
    var codeFenceLength = 0;
    var blankBeforeLine = false;
    var insideIndentedCode = false;
    var pendingQuotedThematicBreakDepth = 0;
    String? rawHtmlHeadingTag;
    final unrenderedQuotedSetextOccurrences = <String, Set<int>>{};

    void flushIndentedCodeParagraph() {
      if (indentedCodeParagraphLines.isEmpty) return;
      final text = normalized(indentedCodeParagraphLines.join(' '));
      if (text.isNotEmpty) {
        indentedCodeTextCounts[text] = (indentedCodeTextCounts[text] ?? 0) + 1;
      }
      indentedCodeParagraphLines.clear();
    }

    void recordSourceHeading(String sourceKey, String keyText) {
      (codeTextCountsBeforeHeadings[sourceKey] ??= <int>[]).add(
        indentedCodeTextCounts[keyText] ?? 0,
      );
      sourceHeadingOccurrences[sourceKey] =
          (sourceHeadingOccurrences[sourceKey] ?? 0) + 1;
    }

    for (var sourceIndex = 0; sourceIndex < sourceLines.length; sourceIndex++) {
      final sourceLine = sourceLines[sourceIndex];
      final listSourceLine = stripQuotePrefixes(sourceLine);
      final listSourceTrimmed = listSourceLine.trimLeft();
      final listSourceIndent = indentationColumns(listSourceLine);
      final containerText = _stripMarkdownContainerPrefixes(sourceLine);
      final containerTrimmed = containerText.trimLeft();
      final containerIndent = indentationColumns(containerText);
      if (containerText.trim().isEmpty) {
        flushIndentedCodeParagraph();
        pendingQuotedThematicBreakDepth = 0;
        blankBeforeLine = true;
        continue;
      }
      if (rawHtmlHeadingTag case final tag?) {
        if (RegExp(
          '</${RegExp.escape(tag)}\\s*>',
          caseSensitive: false,
        ).hasMatch(containerText)) {
          rawHtmlHeadingTag = null;
        }
        pendingQuotedThematicBreakDepth = 0;
        blankBeforeLine = false;
        continue;
      }
      if (codeFenceCharacter case final fence?) {
        flushIndentedCodeParagraph();
        insideIndentedCode = false;
        pendingQuotedThematicBreakDepth = 0;
        final run = RegExp('^${RegExp.escape(fence)}+')
            .firstMatch(listSourceTrimmed);
        if (listSourceIndent <= 3 &&
            run != null &&
            run.group(0)!.length >= codeFenceLength &&
            listSourceTrimmed.substring(run.group(0)!.length).trim().isEmpty) {
          codeFenceCharacter = null;
        }
        continue;
      }
      if (isSpacedThematicBreak(
        stripQuotePrefixes(sourceLine).trim(),
        atBlockBoundary: sourceIndex == 0 || blankBeforeLine,
      )) {
        flushIndentedCodeParagraph();
        insideIndentedCode = false;
        pendingQuotedThematicBreakDepth = quoteDepth(sourceLine);
        blankBeforeLine = false;
        continue;
      }
      final opening = RegExp(r'^(`{3,}|~{3,})').firstMatch(listSourceTrimmed);
      if (listSourceIndent <= 3 && opening != null) {
        flushIndentedCodeParagraph();
        insideIndentedCode = false;
        pendingQuotedThematicBreakDepth = 0;
        codeFenceCharacter = opening.group(0)![0];
        codeFenceLength = opening.group(0)!.length;
        blankBeforeLine = false;
        continue;
      }

      while (listContentColumns.isNotEmpty &&
          listSourceIndent < listContentColumns.last) {
        listContentColumns.removeLast();
      }
      final parentListContentColumn = listContentColumns.lastOrNull;
      final listMarker = RegExp(r'^(?:[-+*]|\d{1,9}[.)])([ \t]+)')
          .firstMatch(listSourceTrimmed);
      if (listMarker != null) {
        listContentColumns.add(
          listContentColumn(listSourceTrimmed, listSourceIndent, listMarker),
        );
      }

      final indentedCodeStartColumn = listContentColumns.isEmpty
          ? 4
          : listContentColumns.last + 4;
      final indentedCode =
          containerIndent >= indentedCodeStartColumn &&
          (insideIndentedCode || blankBeforeLine || sourceIndex == 0);
      if (indentedCode) {
        insideIndentedCode = true;
        final codeLine = containerText.trimLeft();
        if (!RegExp(r'^#{1,6}\s+.+$').hasMatch(codeLine)) {
          indentedCodeParagraphLines.add(codeLine);
        }
      } else {
        flushIndentedCodeParagraph();
        insideIndentedCode = false;
      }

      if (!indentedCode) {
        final rawHeading = RegExp(
          r'^<(h[1-6])\b[^>]*>',
          caseSensitive: false,
        ).firstMatch(containerTrimmed);
        if (rawHeading != null) {
          final tag = rawHeading.group(1)!.toLowerCase();
          final closingTag = RegExp(
            '</${RegExp.escape(tag)}\\s*>',
            caseSensitive: false,
          );
          if (!closingTag.hasMatch(
            containerTrimmed.substring(rawHeading.end),
          )) {
            rawHtmlHeadingTag = tag;
          }
          pendingQuotedThematicBreakDepth = 0;
          blankBeforeLine = false;
          continue;
        }
      }

      var headingText = _stripMarkdownContainerPrefixes(sourceLine).trimLeft();
      var heading = RegExp(r'^#{1,6}\s+(.+?)(?:[ \t]+#+)?[ \t]*$')
          .firstMatch(headingText);
      if (heading == null && listMarker != null) {
        final listHeadingText = listSourceTrimmed
            .replaceFirst(RegExp(r'^(?:[-+*]|\d{1,9}[.)])([ \t]+)'), '')
            .trimLeft();
        final listHeading = RegExp(r'^#{1,6}\s+(.+?)(?:[ \t]+#+)?[ \t]*$')
            .firstMatch(listHeadingText);
        if (listHeading != null) {
          headingText = listHeadingText;
          heading = listHeading;
        }
      }
      if ((containerIndent >= 4 || containerText.startsWith('\t')) &&
          heading != null) {
        final listContentColumn = listContentColumns.lastOrNull;
        final nestedInList =
            parentListContentColumn != null &&
            containerIndent >= parentListContentColumn &&
            !(blankBeforeLine &&
                containerIndent >= parentListContentColumn + 4);
        final keyText = normalizedSourceHeading(heading.group(1)!);
        final headingLevel = RegExp(r'^#+')
            .firstMatch(headingText)!
            .group(0)!
            .length;
        final sourceKey = '$keyText|H$headingLevel';
        final occurrence = sourceHeadingOccurrences[sourceKey] ?? 0;
        if (nestedInList) {
          realSourceHeadingCounts[sourceKey] =
              (realSourceHeadingCounts[sourceKey] ?? 0) + 1;
        } else if (blankBeforeLine ||
            sourceIndex == 0 ||
            listContentColumn != null) {
          indentedCodeHeadingCandidates
              .putIfAbsent(sourceKey, () => <int>[])
              .add(occurrence);
        }
        recordSourceHeading(sourceKey, keyText);
      } else if (heading != null) {
        final keyText = normalizedSourceHeading(heading.group(1)!);
        final headingLevel = RegExp(r'^#+')
            .firstMatch(headingText)!
            .group(0)!
            .length;
        final sourceKey = '$keyText|H$headingLevel';
        recordSourceHeading(sourceKey, keyText);
        realSourceHeadingCounts[sourceKey] =
            (realSourceHeadingCounts[sourceKey] ?? 0) + 1;
      } else if ((containerIndent < 4 ||
              (listContentColumns.isNotEmpty &&
                  listSourceIndent >= listContentColumns.last)) &&
          !containerTrimmed.startsWith('#')) {
        final setextLines = <String>[
          _stripMarkdownContainerPrefixes(sourceLine).trim(),
        ];
        final startQuoteDepth = quoteDepth(sourceLine);
        final followsQuotedThematicBreak =
            pendingQuotedThematicBreakDepth > 0 &&
            startQuoteDepth == pendingQuotedThematicBreakDepth;
        var cursor = sourceIndex + 1;
        var foundSetextHeading = false;
        for (; cursor < sourceLines.length; cursor++) {
          final candidate = sourceLines[cursor];
          final candidateListSource = stripQuotePrefixes(candidate);
          final candidateListIndent = indentationColumns(candidateListSource);
          final candidateContainer = _stripMarkdownContainerPrefixes(candidate);
          final candidateContainerIndent = indentationColumns(
            candidateContainer,
          );
          final candidateContinuesList =
              listContentColumns.isNotEmpty &&
              candidateListIndent >= listContentColumns.last;
          if (candidateContainer.trim().isEmpty ||
              (candidateContainerIndent >= 4 && !candidateContinuesList) ||
              quoteDepth(candidate) != startQuoteDepth ||
              isSpacedThematicBreak(stripQuotePrefixes(candidate).trim())) {
            break;
          }
          final clean = candidateContainer.trim();
          if (RegExp(r'^=+\s*$').hasMatch(clean) ||
              RegExp(r'^-+\s*$').hasMatch(clean)) {
            final level = clean.startsWith('=') ? 1 : 2;
            final keyText = normalizedSourceHeading(setextLines.join(' '));
            final sourceKey = '$keyText|H$level';
            if (followsQuotedThematicBreak) {
              (unrenderedQuotedSetextOccurrences[sourceKey] ??= <int>{}).add(
                sourceHeadingOccurrences[sourceKey] ?? 0,
              );
            }
            recordSourceHeading(sourceKey, keyText);
            realSourceHeadingCounts[sourceKey] =
                (realSourceHeadingCounts[sourceKey] ?? 0) + 1;
            sourceIndex = cursor;
            foundSetextHeading = true;
            break;
          }
          if (RegExp(r'^(?:#{1,6}\s+|[-+*]\s+|\d+[.)]\s+|```|~~~|\|)')
              .hasMatch(clean)) {
            break;
          }
          setextLines.add(clean);
        }
        if (!foundSetextHeading) {
          // This lookahead already consumed the remainder of the current
          // paragraph. Resume at its boundary so the next paragraph is
          // scanned once instead of rescanning every suffix.
          sourceIndex = cursor - 1;
        }
      }
      pendingQuotedThematicBreakDepth = 0;
      blankBeforeLine = false;
    }
    final headingOccurrences = <String, int>{};
    final astHeadingCounts = <String, int>{};

    void countHeadings(List<MdNode> nodes) {
      for (final node in nodes) {
        switch (node) {
          case MdHeading(:final level, :final children):
            final key = '${normalized(inlineText(children).trim())}|H$level';
            astHeadingCounts[key] = (astHeadingCounts[key] ?? 0) + 1;
          case MdBlockQuote(:final children):
            countHeadings(children);
          case MdUnorderedList(:final items) || MdOrderedList(:final items):
            for (final item in items) {
              countHeadings(item.children);
            }
          case MdFootnoteDefinitions(:final footnotes):
            for (final footnote in footnotes) {
              countHeadings(footnote.children);
            }
          default:
            break;
        }
      }
    }

    countHeadings(document.children);
    final indentedCodeHeadingOccurrences = <String, Set<int>>{};
    for (final candidateEntry in indentedCodeHeadingCandidates.entries) {
      final extraHeadingCount =
          (astHeadingCounts[candidateEntry.key] ?? 0) -
          (realSourceHeadingCounts[candidateEntry.key] ?? 0);
      if (extraHeadingCount <= 0) continue;
      indentedCodeHeadingOccurrences[candidateEntry.key] = candidateEntry.value
          .take(extraHeadingCount)
          .toSet();
    }

    void countText(String text) {
      final keyText = normalized(text);
      if (keyText.isEmpty) return;
      final key = 'Text:$keyText';
      occurrences[key] = (occurrences[key] ?? 0) + 1;
    }

    void countRenderedHtmlHeadingText(String name, String source) {
      final document = Plusparse.parse('<$name>$source</$name>');
      final heading = document.children.whereType<MdHeading>().firstOrNull;
      final keyText = normalized(
        heading == null ? source : inlineText(heading.children),
      );
      if (keyText.isEmpty) return;
      final key = 'Text:$keyText';
      occurrences[key] = (occurrences[key] ?? 0) + 1;
    }

    bool isInlineNode(MdNode node) => switch (node) {
      MdText() ||
      MdInlineCode() ||
      MdInlineLatex() ||
      MdImage() ||
      MdSourceTag() ||
      MdFootnoteReference() ||
      MdLineBreak() ||
      MdBold() ||
      MdItalic() ||
      MdStrike() ||
      MdUnderline() ||
      MdSuperscript() ||
      MdSubscript() ||
      MdHighlight() ||
      MdLink() => true,
      _ => false,
    };

    void visit(List<MdNode> nodes) {
      for (final node in nodes) {
        switch (node) {
          case MdHeading(:final level, :final children):
            final needle = inlineText(children).trim();
            final keyText = normalized(needle);
            if (keyText.isNotEmpty) {
              final sourceKey = '$keyText|H$level';
              final headingOccurrence = headingOccurrences[sourceKey] ?? 0;
              headingOccurrences[sourceKey] = headingOccurrence + 1;
              if (unrenderedQuotedSetextOccurrences[sourceKey]?.contains(
                    headingOccurrence,
                  ) ==
                  true) {
                break;
              }
              if (indentedCodeHeadingOccurrences[sourceKey]?.contains(
                    headingOccurrence,
                  ) ==
                  true) {
                // The rendered code block is not a paragraph target, so it
                // must not shift the occurrence used by a later real heading.
                break;
              }
              final key = 'Text:$keyText';
              final codeCounts = codeTextCountsBeforeHeadings[sourceKey];
              final codeTextOccurrence =
                  headingOccurrence < (codeCounts?.length ?? 0)
                  ? codeCounts![headingOccurrence]
                  : 0;
              final textOccurrence = occurrences[key] ?? 0;
              final occurrence = textOccurrence > codeTextOccurrence
                  ? textOccurrence - codeTextOccurrence
                  : 0;
              occurrences[key] = textOccurrence + 1;
              entries.add((
                label: _normalizeJumpText(
                  inlineText(children, renderInlineObjectsAsText: true).trim(),
                ),
                needle: inlineText(children).trim(),
                kind: 'H$level',
                depth: level,
                occurrence: occurrence,
                tableIndex: null,
              ));
            }
          case MdParagraph(:final children):
            countText(inlineText(children));
          case MdBlockQuote(:final children):
            visit(children);
          case MdUnorderedList(:final items) || MdOrderedList(:final items):
            for (final item in items) {
              final inlineChildren = item.children
                  .where(isInlineNode)
                  .toList(growable: false);
              if (inlineChildren.isNotEmpty) {
                countText(inlineText(inlineChildren));
              }
              visit(
                item.children.where((node) => !isInlineNode(node)).toList(),
              );
            }
          case MdFootnoteDefinitions(:final footnotes):
            for (final footnote in footnotes) {
              visit(footnote.children);
            }
          case MdCheckbox(:final children) || MdRadio(:final children):
            countText(inlineText(children));
          case MdCustomBlock(
                type: htmlElementType,
                data: HtmlElementData(:final name, :final source),
              )
              when RegExp(r'^h[1-6]$').hasMatch(name):
            // Raw HTML headings are not outline entries. Their visible text
            // still precedes later same-text Markdown targets in the rendered
            // message, so keep paragraph target occurrences aligned.
            countRenderedHtmlHeadingText(name, source);
          default:
            // Tables, code blocks and other non-text blocks do not provide
            // heading targets or consume paragraph occurrences.
            break;
        }
      }
    }

    visit(document.children);
    final occurrenceKeys = <String>{
      ...occurrences.keys,
      for (final keyText in indentedCodeTextCounts.keys) 'Text:$keyText',
    };
    for (final key in occurrenceKeys) {
      final previous = renderedTextOccurrences[key] ?? 0;
      final parsed = occurrences[key] ?? previous;
      final codeText = key.substring('Text:'.length);
      final codeCount = indentedCodeTextCounts[codeText] ?? 0;
      final rendered = parsed - codeCount;
      renderedTextOccurrences[key] = rendered > previous ? rendered : previous;
    }
    return entries;
  }

  String _stripMarkdownContainerPrefixes(String line) {
    var result = line;
    while (true) {
      final previous = result;
      result = result.replaceFirst(RegExp(r'^(?:>[ \t]?)+'), '');
      final listPrefix = RegExp(r'^([-+*]|\d+[.)])([ \t]+)').firstMatch(result);
      if (listPrefix != null) {
        final whitespace = listPrefix.group(2)!;
        result = result.replaceRange(
          0,
          listPrefix.end,
          whitespace.length > 1 ? whitespace.substring(1) : '',
        );
      }
      if (result == previous) return result;
    }
  }

  String _normalizeJumpText(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').trim();

  String _normalizedOutlineText(String value) => _normalizeJumpText(value);

  String _plainJumpText(String value) => _normalizeJumpText(
    value
        .replaceAll(RegExp(r'!?(\[([^\]]*)\])\([^)]*\)'), r'$2')
        .replaceAll(RegExp(r'`{1,3}'), '')
        .replaceAll(RegExp(r'\*{1,3}|_{1,3}|~~'), ''),
  );

  Future<bool> _jumpToMarkdownBlock(
    String messageId,
    _MarkdownJumpEntry entry,
  ) async {
    final generation = _conversationLoadGeneration;
    final wasStreamingTarget = _streamingMsgId == messageId;
    _autoScrollEnabled = false;
    _pendingContentGrowthFollow = false;
    if (mounted && _jumpTargetMessageId != null) {
      setState(() => _jumpTargetMessageId = null);
    }
    void clearFailedMessageHighlight() {
      final snapshot = _jumpViewportSnapshot;
      if (snapshot != null && mounted) {
        setState(() {
          _jumpViewportSnapshot = null;
          _jumpViewportSnapshotVisible = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => snapshot.dispose());
      }
      if (mounted && _jumpTargetMessageId == messageId) {
        setState(() => _jumpTargetMessageId = null);
      }
    }

    final hasAttachedMessage =
        _messageKeys[messageId]?.currentContext?.mounted == true;
    if (!hasAttachedMessage) {
      final boundary = _chatContentStackKey.currentContext?.findRenderObject();
      if (boundary is RenderRepaintBoundary && boundary.attached) {
        // Keep lazy-list materialization behind the last painted frame.
        // toImageSync schedules rasterization without waiting for GPU readback.
        try {
          final snapshot = boundary.toImageSync(
            pixelRatio: View.of(context).devicePixelRatio,
          );
          final previous = _jumpViewportSnapshot;
          setState(() {
            _jumpViewportSnapshot = snapshot;
            _jumpViewportSnapshotVisible = true;
          });
          if (previous != null) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => previous.dispose(),
            );
          }
        } on Object {
          // The heading jump still works if the transient viewport capture
          // cannot be produced on a platform without a readable layer.
        }
      }
    }
    if ((!hasAttachedMessage &&
            !await _jumpToChatMessage(
              messageId,
              animate: false,
              highlightMessage: false,
              fadeViewportSnapshot: false,
            )) ||
        !mounted ||
        generation != _conversationLoadGeneration ||
        (wasStreamingTarget && _streamingMsgId != messageId)) {
      clearFailedMessageHighlight();
      return false;
    }
    if (_keptOpenTurnId != messageId) {
      _keptOpenTurnId = messageId;
      setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || generation != _conversationLoadGeneration) {
        clearFailedMessageHighlight();
        return false;
      }
    }
    final messageContext = _messageKeys[messageId]?.currentContext;
    if (messageContext == null || !messageContext.mounted) {
      clearFailedMessageHighlight();
      return false;
    }
    final paragraphs = <RenderParagraph>[];
    final formulas = <RenderSourceAtom>[];
    final tables = <RenderTable>[];
    void visit(RenderObject object) {
      if (object is RenderParagraph) paragraphs.add(object);
      if (object is RenderSourceAtom) formulas.add(object);
      if (object is RenderTable) tables.add(object);
      object.visitChildren(visit);
    }

    final markdownKeys = _jumpMarkdownKeys[messageId];
    if (markdownKeys == null || markdownKeys.isEmpty) {
      clearFailedMessageHighlight();
      return false;
    }
    final orderedMarkdownKeys = markdownKeys.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final segment in orderedMarkdownKeys) {
      final renderObject = segment.value.currentContext?.findRenderObject();
      if (renderObject != null) visit(renderObject);
    }
    if (paragraphs.isEmpty && formulas.isEmpty && tables.isEmpty) {
      clearFailedMessageHighlight();
      return false;
    }
    final needle = _plainJumpText(entry.needle);
    final table =
        entry.kind == 'Table' &&
            entry.tableIndex != null &&
            entry.tableIndex! < tables.length
        ? tables[entry.tableIndex!]
        : null;
    bool insideTargetTable(RenderObject renderObject) {
      RenderObject? current = renderObject.parent;
      while (current != null) {
        if (current is RenderTable) return identical(current, table);
        current = current.parent;
      }
      return false;
    }

    bool insideAnyTable(RenderObject renderObject) {
      RenderObject? current = renderObject.parent;
      while (current != null) {
        if (current is RenderTable) return true;
        current = current.parent;
      }
      return false;
    }

    bool insideSourceAtom(RenderObject renderObject) {
      RenderObject? current = renderObject.parent;
      while (current != null) {
        if (current is RenderSourceAtom) return true;
        current = current.parent;
      }
      return false;
    }

    final paragraphCandidates = entry.kind == 'Table'
        ? table == null
              ? const <RenderParagraph>[]
              : paragraphs.where(insideTargetTable)
        : paragraphs.where(
            (paragraph) =>
                !insideAnyTable(paragraph) && !insideSourceAtom(paragraph),
          );
    // The parser already removed Markdown syntax from heading content. Keep a
    // literal leading hash in the heading's visible text intact.
    final paragraphNeedle = _normalizedOutlineText(entry.needle);
    final matches = paragraphCandidates
        .where(
          (paragraph) =>
              _normalizeJumpText(ChatMarkdown.outlineText(paragraph)) ==
              paragraphNeedle,
        )
        .toList();
    final formulaMatches = formulas
        .where(
          (formula) =>
              formula.isDisplayFormula &&
              (_plainJumpText(_sourceAtomTex(formula.selectedText)) == needle ||
                  (formula.codeSource != null &&
                      _plainJumpText(formula.codeSource!) == needle)),
        )
        .toList();
    final codeMatches = formulas
        .where(
          (atom) =>
              atom.codeSource != null &&
              _plainJumpText(atom.codeSource!) == needle,
        )
        .toList();
    if (!_chatScrollController.hasClients) {
      clearFailedMessageHighlight();
      return false;
    }
    final selectedParagraph = entry.occurrence < matches.length
        ? matches[entry.occurrence]
        : null;
    final RenderBox? targetRender = entry.kind == 'Table'
        ? table
        : entry.kind == 'Formula'
        ? (entry.occurrence < formulaMatches.length
              ? formulaMatches[entry.occurrence]
              : null)
        : entry.kind == 'Code'
        ? (entry.occurrence < codeMatches.length
              ? codeMatches[entry.occurrence]
              : null)
        : selectedParagraph;
    if (targetRender == null) {
      clearFailedMessageHighlight();
      return false;
    }
    final viewport =
        _chatScrollController.position.context.notificationContext
                ?.findRenderObject()
            as RenderBox?;
    if (viewport == null || !viewport.attached || !targetRender.attached) {
      clearFailedMessageHighlight();
      return false;
    }
    final top =
        targetRender.localToGlobal(Offset.zero).dy -
        viewport.localToGlobal(Offset.zero).dy +
        _chatScrollController.position.pixels;
    final target = (top - 12).clamp(
      0.0,
      _chatScrollController.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _chatScrollController.position.jumpTo(target);
    } else {
      await _chatScrollController.position.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
    if (!mounted || generation != _conversationLoadGeneration) {
      clearFailedMessageHighlight();
      return false;
    }
    final stack =
        _chatContentStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stack != null && stack.attached && targetRender.attached && mounted) {
      final origin = stack.globalToLocal(
        targetRender.localToGlobal(Offset.zero),
      );
      final rect = origin & targetRender.size;
      setState(() {
        _jumpTargetBlockRect = rect;
        _jumpTargetBlockVisible = true;
      });
      _jumpBlockClearTimer?.cancel();
      _jumpBlockClearTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted && _jumpTargetBlockRect == rect) {
          setState(() => _jumpTargetBlockVisible = false);
          _jumpBlockClearTimer = Timer(const Duration(milliseconds: 220), () {
            if (!mounted || _jumpTargetBlockRect != rect) return;
            final snapshot = _jumpViewportSnapshot;
            setState(() {
              _jumpTargetBlockRect = null;
              _jumpViewportSnapshot = null;
              _jumpViewportSnapshotVisible = true;
            });
            if (snapshot != null) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => snapshot.dispose(),
              );
            }
          });
        }
      });
      final snapshot = _jumpViewportSnapshot;
      if (snapshot != null) {
        setState(() => _jumpViewportSnapshotVisible = false);
        final fadeDuration = MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
        Future<void>.delayed(fadeDuration, () {
          if (!mounted || !identical(_jumpViewportSnapshot, snapshot)) return;
          setState(() => _jumpViewportSnapshot = null);
          snapshot.dispose();
        });
      }
    }
    return true;
  }

  String _sourceAtomTex(String selectedText) {
    const startMarker = '\uE350';
    const endMarker = '\uE351';
    final start = selectedText.indexOf(startMarker);
    final end = selectedText.indexOf(endMarker, start + startMarker.length);
    if (start < 0 || end < 0) return selectedText;
    try {
      return utf8.decode(
        base64.decode(selectedText.substring(start + startMarker.length, end)),
      );
    } on FormatException {
      return selectedText;
    }
  }

  Future<bool> _jumpToChatMessage(
    String messageId, {
    double alignment = .25,
    bool animate = true,
    bool highlightMessage = true,
    bool fadeViewportSnapshot = true,
  }) async {
    final generation = _conversationLoadGeneration;
    final messageJumpDuration =
        !animate || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final targetConversationId = ref.read(activeConversationIdProvider);
    bool isCurrentTarget() =>
        mounted &&
        generation == _conversationLoadGeneration &&
        ref.read(activeConversationIdProvider) == targetConversationId;
    void jumpToContextImmediately(BuildContext targetContext) {
      final targetBox = targetContext.findRenderObject() as RenderBox?;
      final viewportBox =
          _chatScrollController.position.context.notificationContext
                  ?.findRenderObject()
              as RenderBox?;
      if (targetBox == null ||
          viewportBox == null ||
          !targetBox.attached ||
          !viewportBox.attached) {
        throw StateError('Chat jump target is not attached to its viewport');
      }
      final top =
          targetBox.localToGlobal(Offset.zero).dy -
          viewportBox.localToGlobal(Offset.zero).dy +
          _chatScrollController.position.pixels;
      final alignedTop =
          top - (viewportBox.size.height - targetBox.size.height) * alignment;
      _chatScrollController.position.jumpTo(
        alignedTop.clamp(0.0, _chatScrollController.position.maxScrollExtent),
      );
    }

    final index = _history.indexWhere((message) => message.id == messageId);
    final liveMessage = _streamingMsgId == messageId;
    if (index < 0 && !liveMessage) return false;
    while (!liveMessage && _loadedUpToIndex > index && _hasMoreMessages) {
      if (_isLoadingMore) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (!mounted || generation != _conversationLoadGeneration) return false;
        continue;
      }
      final before = _loadedUpToIndex;
      await _loadMoreMessages(skipMinDisplayDelay: true);
      if (!mounted || generation != _conversationLoadGeneration) return false;
      if (before == _loadedUpToIndex && !_isLoadingMore) return false;
    }
    if (!mounted ||
        generation != _conversationLoadGeneration ||
        (!liveMessage && _loadedUpToIndex > index))
      return false;
    final hasAttachedMessage =
        _messageKeys[messageId]?.currentContext?.mounted == true;
    if (!hasAttachedMessage) {
      final boundary = _chatContentStackKey.currentContext?.findRenderObject();
      if (boundary is RenderRepaintBoundary && boundary.attached) {
        try {
          final snapshot = boundary.toImageSync(
            pixelRatio: View.of(context).devicePixelRatio,
          );
          final previous = _jumpViewportSnapshot;
          setState(() {
            _jumpViewportSnapshot = snapshot;
            _jumpViewportSnapshotVisible = true;
          });
          if (previous != null) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => previous.dispose(),
            );
          }
        } on Object {
          // Navigation remains available when a platform cannot capture layers.
        }
      }
    }
    _autoScrollEnabled = false;
    _pendingContentGrowthFollow = false;
    setState(() => _jumpTargetMessageId = highlightMessage ? messageId : null);
    void clearFailedTarget() {
      if (mounted && _jumpTargetMessageId == messageId) {
        setState(() => _jumpTargetMessageId = null);
      }
      final snapshot = _jumpViewportSnapshot;
      if (snapshot != null && mounted) {
        setState(() {
          _jumpViewportSnapshot = null;
          _jumpViewportSnapshotVisible = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => snapshot.dispose());
      }
    }

    await WidgetsBinding.instance.endOfFrame;
    if (!isCurrentTarget()) {
      clearFailedTarget();
      return false;
    }
    final target = _messageKeys[messageId]?.currentContext;
    if (target != null && target.mounted && mounted) {
      try {
        if (_jumpViewportSnapshot != null ||
            messageJumpDuration == Duration.zero) {
          jumpToContextImmediately(target);
        } else {
          await Scrollable.ensureVisible(
            target,
            alignment: alignment,
            duration: messageJumpDuration,
          );
        }
      } on Object {
        clearFailedTarget();
        return false;
      }
      if (!isCurrentTarget()) {
        clearFailedTarget();
        return false;
      }
    } else {
      final controller = _controller;
      if (controller != null) {
        final scrolled = Completer<void>();
        final wasSwallowingScrolls = _chatScrollController.swallowScrolls;
        _chatScrollController.swallowScrolls = false;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          try {
            await controller.scrollToMessage(
              messageId,
              alignment: alignment,
              duration:
                  _jumpViewportSnapshot != null ||
                      messageJumpDuration == Duration.zero
                  ? const Duration(milliseconds: 1)
                  : messageJumpDuration,
            );
          } catch (error, stack) {
            if (!scrolled.isCompleted) scrolled.completeError(error, stack);
          } finally {
            _chatScrollController.swallowScrolls = wasSwallowingScrolls;
            if (!scrolled.isCompleted) scrolled.complete();
          }
        });
        WidgetsBinding.instance.scheduleFrame();
        try {
          await scrolled.future;
        } on Object {
          clearFailedTarget();
          return false;
        }
        if (!isCurrentTarget()) {
          clearFailedTarget();
          return false;
        }
        final loadedTarget = _messageKeys[messageId]?.currentContext;
        if (mounted && loadedTarget != null && loadedTarget.mounted) {
          try {
            if (_jumpViewportSnapshot != null ||
                messageJumpDuration == Duration.zero) {
              jumpToContextImmediately(loadedTarget);
            } else {
              await Scrollable.ensureVisible(
                loadedTarget,
                alignment: alignment,
                duration: messageJumpDuration,
              );
            }
          } on Object {
            clearFailedTarget();
            return false;
          }
          if (!isCurrentTarget()) {
            clearFailedTarget();
            return false;
          }
        }
      }
    }
    if (!isCurrentTarget()) {
      clearFailedTarget();
      return false;
    }
    final snapshot = _jumpViewportSnapshot;
    if (snapshot != null && fadeViewportSnapshot) {
      setState(() => _jumpViewportSnapshotVisible = false);
      final fadeDuration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180);
      Future<void>.delayed(fadeDuration, () {
        if (!mounted || !identical(_jumpViewportSnapshot, snapshot)) return;
        setState(() => _jumpViewportSnapshot = null);
        snapshot.dispose();
      });
    }
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted && _jumpTargetMessageId == messageId)
        setState(() => _jumpTargetMessageId = null);
    });
    return true;
  }

  /// Scrolls the chat list to the bottom-most message immediately when the
  /// keyboard opens, keeping the input area and latest message visible.
  /// Goes through the position directly (not the controller) so it is not
  /// swallowed by the keyboard-session scroll suppression.
  void _scrollToBottom() {
    if (_chatScrollController.hasClients) {
      _chatScrollController.position.jumpTo(
        _chatScrollController.position.maxScrollExtent,
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_chatScrollController.hasClients) {
          _scrollToBottom();
        }
      });
    }
  }

  /// Current soft-keyboard inset in logical pixels, read from the VIEW
  /// (fresh) instead of the inherited [MediaQuery] (which can be one frame
  /// behind inside focus callbacks).
  double _currentKeyboardInset() {
    final view = View.of(context);
    return view.viewInsets.bottom / view.devicePixelRatio;
  }

  // Keep the live turn in place while reading expanded rows or selecting text.
  bool _onProcessExpansion(String messageId) {
    if (messageId == _streamingMsgId) _keptOpenTurnId = _streamingMsgId;
    // Following each expansion frame would scroll the tapped header
    // and the start of the revealed content out of view.
    _pendingContentGrowthFollow = false;
    if (_autoScrollEnabled) setState(() => _autoScrollEnabled = false);
    return true;
  }

  /// Tracks user drags on the chat list via scroll notifications. Only the
  /// drag-initiating [ScrollStartNotification] carries [dragDetails]; a
  /// fling's ballistic phase and programmatic scrolls carry null. A
  /// top-level programmatic scroll also invalidates the sticky outline
  /// selection, since the visible message may have changed outside the
  /// outline. Outline actions set their selection after the scroll completes.
  /// [_userIsDragging] stays true until the scroll ends.
  bool _onChatScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _userIsDragging = true;
        if (notification.depth == 0) _clearJumpPanelSelection();
        // A drag takes control away from a content-growth follow that was
        // waiting for a programmatic animation to settle.
        _pendingContentGrowthFollow = false;
      } else {
        _userIsDragging = false;
        if (notification.depth == 0) _clearJumpPanelSelection();
      }
    } else if (notification is ScrollEndNotification) {
      _userIsDragging = false;
    } else if (notification is UserScrollNotification) {
      if (notification.depth == 0 &&
          notification.direction == ScrollDirection.forward &&
          _streamingMsgId != null) {
        _keptOpenTurnId = _streamingMsgId;
      }
      if (notification.depth == 0 &&
          notification.direction != ScrollDirection.idle) {
        _clearJumpPanelSelection();
        // Wheel and other user scrolls do not carry dragDetails on the
        // ScrollStartNotification. They still take control from a pending
        // follow, which was retained across a programmatic animation.
        _pendingContentGrowthFollow = false;
      }
      if (notification.direction == ScrollDirection.forward &&
          notification.metrics.pixels <= 4.0 &&
          !_hasMoreMessages &&
          !_isLoadingMore) {
        // 用户在顶部继续向下拖动（滚向顶部方向，像素不再变化时
        // _onChatScroll 收不到回调）且没有更早的历史消息：
        // 提示"没有更多内容了"。metrics 判定防止在列表中部滚动时
        // 过早置位（提示会瞬间把内容下推 ~40px）。
        _markNoMoreMessagesReached();
      }
    }
    return false;
  }

  /// Ends the keyboard scroll session: the library's scrolls are
  /// un-swallowed and the session flags are reset. The list itself is NOT
  /// moved on dismiss — the user asked for no keyboard scroll at all —
  /// but the viewport growing back shrinks maxScrollExtent, so an offset
  /// left past it (e.g. the user scrolled to the bottom while the
  /// keyboard was up) would hang with blank space below; that overflow is
  /// snapped back with a single instant correction.
  void _restoreScrollPositionAfterKeyboard() {
    _keyboardFollowUpPending = false;
    _chatScrollController.swallowScrolls = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_chatScrollController.hasClients) return;
      final pos = _chatScrollController.position;
      final max = pos.maxScrollExtent;
      if (pos.pixels > max + 0.5) pos.jumpTo(max);
    });
  }

  /// Follows content growth while auto-scroll is engaged, mirroring the
  /// reasoning panel's button behavior: once the user is following (at the
  /// bottom, or just tapped the scroll-to-bottom button), the list must
  /// keep its bottom edge pinned to the newest content.
  ///
  /// [ScrollMetricsNotification] is dispatched — via a microtask, after the
  /// frame in which the metrics changed — whenever ANY scroll metric moves,
  /// pixels included. Three cases reach this hook:
  ///  1. Content growth (streaming message, mermaid auto-fit, image load):
  ///     `controller.updateMessage` never triggers the library's
  ///     insert-follow, so growth silently strands the viewport above the
  ///     true bottom unless something re-scrolls.
  ///  2. The sliver correcting its unbuilt-tail extent estimate after a
  ///     jump: the scroll-to-bottom button's `jumpTo(maxScrollExtent)`
  ///     lands short when the tail is unbuilt, and only the estimate
  ///     corrections converge it to the true bottom.
  ///  3. Anything else — ordinary scrolls (pixels moving), viewport-only
  ///     changes (composer growing, window resize): ignored. A user
  ///     scrolling up, even one stopping within the 80px at-bottom window,
  ///     must never be yanked back.
  ///
  /// The cases are told apart by the CONTENT extent (maxScrollExtent +
  /// viewportDimension — the list's total content height): cases 1 and 2
  /// strictly grow it, case 3 leaves it unchanged. User drags and
  /// keyboard-session scrolls are ignored because they steer the list
  /// themselves. A non-user animation can consume the growth notification;
  /// that case retains a pending follow and retries after the activity ends.
  ///
  /// (The keyboard-dismiss restore used to run an animation guarded by a
  /// "restoring" flag here; the per-frame keyboard pinning that introduced
  /// it was reverted — the restore is a single jump now, which the
  /// auto-scroll state bookkeeping already tolerates.)
  ///
  /// The extent record is updated on every notification — it tracks the
  /// LAST OBSERVED extent, so a content shrink (message removed, a reload
  /// landing on a shorter list, an estimate correction down) re-arms the
  /// gate instead of permanently suppressing the follow — while the strict
  /// growth comparison keeps pixels-only and viewport-only notifications
  /// inert. Since a later pixels-only notification cannot rediscover growth
  /// consumed during an animation, that case uses the pending retry above.
  ///
  /// The jump runs in a post-frame callback so it targets the final
  /// post-layout extent and coalesces to at most one jump per frame. Within
  /// the 80px "at bottom" window used by [_onChatScroll] a growth snaps to
  /// the exact bottom — the same semantics as the reasoning panel's 50px
  /// window.
  void _followContentGrowth() {
    if (_pendingInitialScrollAdjustment) return;
    // While a keyboard session is open the list is being scrolled by the
    // keyboard-appear animation and its follow-up; the lazy list building
    // the lower messages during that scroll makes maxScrollExtent grow,
    // and an instant jump here read as a sudden far "hop" on device. The
    // keyboard session's own follow-up closes the gap smoothly instead.
    if (_keyboardFollowUpPending) return;
    if (!_chatScrollController.hasClients) return;
    final pos = _chatScrollController.position;
    final contentExtent = pos.maxScrollExtent + pos.viewportDimension;
    final previous = _lastFollowContentExtent;
    _lastFollowContentExtent = contentExtent;
    if (previous != null && contentExtent <= previous) return;
    if (!_autoScrollEnabled || _userIsDragging) {
      _pendingContentGrowthFollow = false;
      return;
    }
    _pendingContentGrowthFollow = true;
    _scheduleContentGrowthFollowRetry();
  }

  /// Retries a consumed content-growth follow once the current non-user
  /// scroll activity settles. While scrolling, each metrics notification
  /// updates [_lastFollowContentExtent], so relying on another extent
  /// increase would lose the original follow request.
  void _scheduleContentGrowthFollowRetry() {
    if (!mounted || _contentGrowthFollowRetryScheduled) return;
    _contentGrowthFollowRetryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _contentGrowthFollowRetryScheduled = false;
      if (!mounted || !_pendingContentGrowthFollow) return;
      if (_pendingInitialScrollAdjustment ||
          _keyboardFollowUpPending ||
          !_autoScrollEnabled ||
          _userIsDragging ||
          !_chatScrollController.hasClients) {
        _pendingContentGrowthFollow = false;
        return;
      }
      final pos = _chatScrollController.position;
      if (pos.isScrollingNotifier.value) {
        _scheduleContentGrowthFollowRetry();
        return;
      }
      _pendingContentGrowthFollow = false;
      final target = pos.maxScrollExtent;
      if ((pos.pixels - target).abs() < 1) return;
      _chatScrollController.jumpTo(target);
    });
  }

  /// Handles chat list scroll events to track auto-scroll state.
  ///
  /// The overlay buttons' visibility is NOT touched here: [ChatOverlayButtons]
  /// owns it (recomputed from the current metrics on scroll events, keyboard
  /// metrics changes and the page's ScrollMetricsNotification ticks), so a
  /// button flip rebuilds only the small overlay subtree instead of the
  /// whole message list. This path only tracks the auto-scroll flag the
  /// list needs (shouldScrollToEndWhenAtBottom) and the no-more-messages
  /// hint.
  void _onChatScroll() {
    if (_jumpTargetBlockRect != null) {
      _jumpBlockClearTimer?.cancel();
      _jumpBlockClearTimer = null;
      final snapshot = _jumpViewportSnapshot;
      setState(() {
        _jumpTargetBlockRect = null;
        _jumpTargetBlockVisible = false;
        _jumpViewportSnapshot = null;
        _jumpViewportSnapshotVisible = true;
      });
      if (snapshot != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => snapshot.dispose());
      }
    }
    // While the initial positioning pass runs the list is hidden and all
    // scroll events are programmatic — skip auto-scroll/button bookkeeping
    // so the pass isn't disturbed.
    if (_pendingInitialScrollAdjustment) return;
    if (!_chatScrollController.hasClients) return;
    final maxScroll = _chatScrollController.position.maxScrollExtent;
    final currentScroll = _chatScrollController.position.pixels;
    final isAtBottom =
        (maxScroll - currentScroll) <= _ChatPageState._atBottomWindowPx;

    // 用户滚动到顶部且没有更早的历史消息：提示"没有更多内容了"。
    // 仅在用户滚动活动期间（拖动或惯性滚动）判定——程序化跳转
    // （进场定位、锚点校正、键盘恢复等）以及进场定位完成时的直接
    // 回调不会误触发，短对话进场时不会闪现提示。
    if (currentScroll <= 4.0 &&
        !_hasMoreMessages &&
        !_isLoadingMore &&
        _chatScrollController.position.isScrollingNotifier.value) {
      _markNoMoreMessagesReached();
    }

    if (isAtBottom) {
      // At bottom — user sees latest messages: enable auto-scroll so new
      // messages automatically keep them at the bottom.
      if (!_autoScrollEnabled && _readingSelections.isEmpty) {
        setState(() {
          if (_chatScrollController.hasClients &&
              _chatScrollController.position.maxScrollExtent > 0) {
            _autoScrollEnabled = true;
          }
        });
      }
    } else {
      // Content growth can move the old animation target outside the
      // at-bottom window before the deferred follow runs. Keep the auto
      // scroll intent captured by that growth until the non-user activity
      // settles; drag and wheel notifications clear the pending request.
      if (_pendingContentGrowthFollow &&
          _chatScrollController.position.isScrollingNotifier.value &&
          !_userIsDragging) {
        return;
      }
      // Scrolled up — disable auto-scroll.
      if (_autoScrollEnabled) {
        setState(() => _autoScrollEnabled = false);
      }
    }
  }

  /// Called when the user taps the scroll-to-bottom button.
  /// Enables auto-scroll and scrolls to the bottom. The button's own
  /// visibility hides itself via its scroll listener (the jump lands at
  /// the bottom).
  void _onScrollToBottomTap() {
    _scrollToBottom();
    setState(() {
      _autoScrollEnabled = true;
    });
  }

  /// Maximum number of frames the initial positioning pass may consume
  /// before giving up (defensive against pathological layouts).
  static const int _maxInitialAdjustSteps = 120;

  /// Consecutive frames the pass spends chasing a growing bottom
  /// (maxScrollExtent moving) before giving up and stepping up anyway —
  /// bounds how long a fast background stream can keep the list hidden.
  static const int _maxInitialAdjustChaseFrames = 30;

  /// Schedules the next frame of the initial positioning pass. At most one
  /// step runs per frame.
  void _scheduleInitialAdjustStep() {
    if (!mounted || _initialAdjustStepScheduled) return;
    _initialAdjustStepScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialAdjustStepScheduled = false;
      if (!mounted) return;
      if (_pendingInitialScrollAdjustment) _initialAdjustStep();
    });
  }

  /// One frame of the initial positioning pass, run while the list is
  /// hidden (offstage).
  ///
  /// A freshly loaded list starts at the top, so the last user message is
  /// usually not laid out yet. Each step jumps toward the bottom (where the
  /// latest messages live) until the last user message has a render box,
  /// then jumps to the resolved target — the top of that message, or the
  /// bottom when the remaining content fits in one viewport.
  ///
  /// Wrapped in try/catch: if a step ever throws, the pass must still
  /// terminate and reveal the list — a permanently hidden chat is worse
  /// than any wrong landing position.
  void _initialAdjustStep() {
    try {
      _initialAdjustStepInner();
    } catch (e, s) {
      debugPrint('[ChatPage] initial scroll adjustment failed: $e\n$s');
      _finishInitialScrollAdjustment();
    }
  }

  void _initialAdjustStepInner() {
    final c = _chatScrollController;
    if (!c.hasClients) {
      // List not attached yet — retry on the next frame.
      if (++_initialAdjustStepsTaken <= _maxInitialAdjustSteps) {
        _scheduleInitialAdjustStep();
      } else {
        _finishInitialScrollAdjustment();
      }
      return;
    }
    final pos = c.position;
    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= 0) {
      // Nothing scrollable — no positioning needed.
      _finishInitialScrollAdjustment();
      return;
    }

    final lastUserMsgId = _lastUserMessageId();
    if (lastUserMsgId == null) {
      // Conversation has no user message — settle at the true bottom.
      _settleAtBottomAndFinish();
      return;
    }
    // The target message must be in the chat controller (only the last
    // _pageSize messages are loaded into it). If it isn't, it can never be
    // laid out — settle at the true bottom.
    final targetInController =
        _controller?.messages.any((m) => m.id == lastUserMsgId) ?? false;
    if (!targetInController) {
      _settleAtBottomAndFinish();
      return;
    }
    final box =
        _messageKeys[lastUserMsgId]?.currentContext?.findRenderObject()
            as RenderBox?;
    if (box == null || !box.attached) {
      // Target message not laid out yet. First land at the bottom; while
      // maxScrollExtent is still moving (the sliver estimates it from the
      // built children, so jumping down grows it toward the true value —
      // or a background stream is growing the content), keep re-jumping
      // down. Once the bottom is stable, step UP one viewport per frame
      // until the target message is built. The chase cap makes the pass
      // give up on a fast-growing stream and step up anyway.
      if (++_initialAdjustStepsTaken > _maxInitialAdjustSteps) {
        _finishAtBottom();
        return;
      }
      final double next;
      if (pos.pixels < maxExtent - 1.0) {
        if (++_initialAdjustChaseFrames > _maxInitialAdjustChaseFrames) {
          _initialAdjustChaseFrames = 0;
          next = (pos.pixels - pos.viewportDimension).clamp(0.0, maxExtent);
          if (next >= pos.pixels - 1.0) {
            _finishAtBottom();
            return;
          }
        } else {
          next = maxExtent;
        }
      } else {
        _initialAdjustChaseFrames = 0;
        next = (pos.pixels - pos.viewportDimension).clamp(0.0, maxExtent);
        if (next >= pos.pixels - 1.0) {
          // No progress possible (degenerate viewport) — settle at the
          // bottom.
          _finishAtBottom();
          return;
        }
      }
      c.jumpTo(next);
      _scheduleInitialAdjustStep();
      return;
    }

    // Target message is laid out — resolve the exact scroll offset.
    final viewportBox =
        pos.context.notificationContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null) {
      _finishAtBottom();
      return;
    }
    final targetTop =
        box.localToGlobal(Offset.zero).dy -
        viewportBox.localToGlobal(Offset.zero).dy +
        pos.pixels;
    // Measure the tail from the LAST message's render box (when it is
    // built, the geometry is exact — unlike maxScrollExtent, which the
    // sliver can only estimate while its last child is unbuilt).
    final lastMessageId = _controller?.messages.isNotEmpty == true
        ? _controller!.messages.last.id
        : null;
    final lastBox = lastMessageId == null
        ? null
        : _messageKeys[lastMessageId]?.currentContext?.findRenderObject()
              as RenderBox?;
    if (lastBox == null || !lastBox.attached) {
      // Tail not measurable (e.g. the last message is a streaming
      // placeholder without a key) — assume it does not fit and show the
      // last user message at the top. targetTop is measured from a built
      // box, so it is in-range by construction; the viewport clamps at
      // layout if the estimated maxScrollExtent ever disagrees.
      c.jumpTo(targetTop);
      _finishInitialScrollAdjustment();
      return;
    }
    final tailBottom =
        lastBox.localToGlobal(Offset.zero).dy -
        viewportBox.localToGlobal(Offset.zero).dy +
        pos.pixels +
        lastBox.size.height;
    final target = resolveInitialChatScrollTarget(
      lastUserMessageTop: targetTop,
      tailBottom: tailBottom,
      maxScrollExtent: maxExtent,
      viewportDimension: pos.viewportDimension,
    );
    c.jumpTo(target);
    _finishInitialScrollAdjustment();
  }

  /// Settles at the TRUE bottom: while maxScrollExtent is still moving
  /// (the sliver estimates it from the built children — jumping down grows
  /// it toward the true value), keep re-jumping down; once it stabilizes,
  /// finish the pass at the exact bottom. Used when no meaningful target
  /// can be positioned (no user message, or the target is older than the
  /// loaded controller window).
  void _settleAtBottomAndFinish() {
    final c = _chatScrollController;
    if (!c.hasClients) {
      _finishInitialScrollAdjustment();
      return;
    }
    final pos = c.position;
    if (pos.maxScrollExtent <= 0) {
      _finishInitialScrollAdjustment();
      return;
    }
    if (pos.pixels < pos.maxScrollExtent - 1.0) {
      if (++_initialAdjustStepsTaken > _maxInitialAdjustSteps) {
        _finishInitialScrollAdjustment();
        return;
      }
      c.jumpTo(pos.maxScrollExtent);
      _scheduleInitialAdjustStep();
      return;
    }
    _finishInitialScrollAdjustment();
  }

  /// Gives up the pass at the current bottom position and makes the list
  /// visible.
  void _finishAtBottom() {
    final c = _chatScrollController;
    if (c.hasClients && c.position.maxScrollExtent > 0) {
      c.jumpTo(c.position.maxScrollExtent);
    }
    _finishInitialScrollAdjustment();
  }

  /// Completes the initial positioning pass and makes the list visible.
  void _finishInitialScrollAdjustment() {
    _pendingInitialScrollAdjustment = false;
    _initialAdjustStepsTaken = 0;
    _initialAdjustChaseFrames = 0;
    _initialAdjustStepScheduled = false;
    // Re-run the normal scroll bookkeeping once against the settled
    // position: at the bottom it re-enables auto-scroll. (The overlay
    // buttons' visibility is recomputed by ChatOverlayButtons on the same
    // final jump's scroll events and the reveal frame's metrics
    // notifications.)
    _onChatScroll();
    if (mounted) setState(() {});
  }

  /// ID of the last user message in [_history], or null when the
  /// conversation has no user messages.
  String? _lastUserMessageId() {
    for (var i = _history.length - 1; i >= 0; i--) {
      if (_history[i].role == 'user') return _history[i].id;
    }
    return null;
  }

  void _showJsonInspection(String msgId) {
    final chatMsg = _history.where((m) => m.id == msgId).firstOrNull;
    if (chatMsg == null) return;

    showJsonInspectionDialog(
      context: context,
      rawRequest: chatMsg.rawRequest,
      rawResponse: chatMsg.rawResponse,
    );
  }

  /// 上下文统计行：显示实际 context（API usage）、使用比例、累计花费。
  ///
  /// 与上下文统计一致的三项：
  /// - context：最近一次请求的实际输入 token 数（来自 API usage，不估算）
  /// - 使用比例：context / 模型上下文窗口（模型页"上下文长度"）
  /// - 花费：按模型价格累计的美元
  Widget _buildContextStatusLine(String convId) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        _contextStatusText(convId),
        style: TextStyle(
          fontSize: 11,
          fontFamily: 'monospace',
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  String _contextStatusText(String convId) {
    final conv = ref
        .watch(conversationsProvider)
        .where((c) => c.id == convId)
        .firstOrNull;
    final modelContext = (_adapter.modelConfig?.typeConfig['context'] as num?)
        ?.toInt();
    final inputTokens = conv?.lastInputTokens;
    final cost = conv?.totalCost ?? 0;
    final parts = <String>[];
    if (inputTokens != null) {
      parts.add('ctx ${formatTokenCount(inputTokens)}');
      if (modelContext != null && modelContext > 0) {
        final pct = (inputTokens / modelContext * 100);
        parts.add('${pct.toStringAsFixed(pct >= 10 ? 0 : 1)}%');
      }
    }
    parts.add('\$${formatCost(cost)}');

    return parts.join(' · ');
  }

  /// 上下文压缩 banner：对话被压缩过时显示，点击可展开摘要预览。
  Widget _buildCompactionBanner(String convId) {
    final conv = ref
        .watch(conversationsProvider)
        .where((c) => c.id == convId)
        .firstOrNull;
    final summary = conv?.contextSummary;
    if (summary == null || summary.isEmpty) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.tertiaryContainer.withValues(alpha: 0.4),
      child: InkWell(
        onTap: () =>
            setState(() => _showCompactionSummary = !_showCompactionSummary),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.compress, size: 14, color: cs.tertiary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      (_showCompactionSummary
                          ? AppLocalizations.of(context)!
                                .chatCompactionCollapsed
                          : AppLocalizations.of(context)!
                                .chatCompactionExpanded),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (_showCompactionSummary) ...[
                const SizedBox(height: 4),
                SelectableText(
                  summary,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: cs.onTertiaryContainer.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showErrorDetailDialog(
    BuildContext context,
    String messageId, {
    String? fallbackErrorText,
  }) {
    final chatMsg = _history.where((m) => m.id == messageId).firstOrNull;
    if (chatMsg == null) return;

    showDataDetailDialog(
      context: context,
      rawRequest: chatMsg.rawRequest,
      rawResponse:
          chatMsg.rawResponse ??
          (fallbackErrorText == null ? null : {'error': fallbackErrorText}),
    );
  }

  /// Shows a dialog with raw HTTP request/response data for the given message.
  void _showRawDataDialog(BuildContext context, String messageId) {
    _showErrorDetailDialog(context, messageId);
  }

  /// Top bar with title, temporary-conversation toggle and more actions.
  Widget _buildTopBar({
    required bool desktop,
    required String title,
    Conversation? conversation,
    required bool showAssistant,
    Assistant? assistant,
  }) {
    final cs = Theme.of(context).colorScheme;
    final statusText = conversation == null
        ? ''
        : _contextStatusText(conversation.id);
    final temporaryDuration = ref.watch(temporaryConversationDurationProvider);
    final isTemporary = conversation?.isTemporary ?? false;
    final wasTemporary = conversation == null
        ? null
        : _lastTemporaryModeByConversation[conversation.id];
    if (conversation != null) {
      _lastTemporaryModeByConversation[conversation.id] = isTemporary;
    }
    final activatedTemporary = isTemporary && wasTemporary == false;
    final temporaryExpiresAt = isTemporary
        ? conversation!.temporaryExpiresAt
        : null;
    final temporaryPausedRemaining = isTemporary
        ? conversation!.temporaryPausedRemainingMilliseconds
        : null;
    final l = AppLocalizations.of(context)!;
    final divider = SizedBox(
      height: 18,
      child: VerticalDivider(
        width: 1,
        thickness: .7,
        color: cs.outlineVariant.withValues(alpha: .7),
      ),
    );
    Widget pill(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withValues(alpha: .09),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: cs.brightness == Brightness.light
            ? cs.surfaceContainerLowest
            : cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        child: child,
      ),
    );
    void revealTitle(BuildContext anchor) {
      final box = anchor.findRenderObject() as RenderBox;
      final overlayOwner = Navigator.of(
        context,
        rootNavigator: true,
      ).overlay!.context;
      final overlay = overlayOwner.findRenderObject() as RenderBox;
      final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
      final center = origin.dx + box.size.width / 2;
      final extra = overlay.size.width - 28 - 460;
      final alignment = extra > 0
          ? ((2 * center - overlay.size.width) / extra).clamp(-1.0, 1.0)
          : 0.0;
      final top =
          origin.dy +
          box.size.height -
          MediaQuery.paddingOf(overlayOwner).top +
          14;
      showDialog<void>(
        context: context,
        barrierColor: cs.scrim.withValues(alpha: .12),
        builder: (ctx) => AlertDialog(
          scrollable: true,
          alignment: Alignment(alignment, -1),
          constraints: const BoxConstraints.tightFor(width: 460),
          backgroundColor: cs.brightness == Brightness.light
              ? cs.surfaceContainerLowest
              : cs.surfaceContainerHigh,
          surfaceTintColor: Colors.transparent,
          insetPadding: EdgeInsets.fromLTRB(
            14,
            top.clamp(0.0, overlay.size.height / 4),
            14,
            12,
          ),
          contentPadding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (showAssistant && assistant != null) ...[
                const SizedBox(height: 10),
                Text(
                  '${assistant.emoji} ${assistant.name}',
                  style: Theme.of(ctx).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              ],
              if (conversation != null && statusText.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  statusText,
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
          actions: [
            if (conversation != null)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _showRenameConversationDialog(conversation);
                },
                icon: const Icon(Icons.edit_outlined),
                label: ConstrainedText(
                  l.chatEditConversationTitle,
                  maxLines: 1,
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: ConstrainedText(l.actionClose, maxLines: 1),
            ),
          ],
        ),
      );
    }

    // A moving title distracts from reading the conversation. Deliberately
    // exempt this single line from ConstrainedText's marquee. Tap/click
    // expands the full title; desktop hover also reveals it without a click.
    final titleWidget = Tooltip(
      message: title,
      triggerMode: TooltipTriggerMode.manual,
      child: Builder(
        builder: (anchor) => InkWell(
          key: const ValueKey('chat-title'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => revealTitle(anchor),
          onLongPress: () => setState(() => _developerMode = !_developerMode),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (showAssistant && assistant != null)
                  Text(
                    '${assistant.emoji} ${assistant.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    // A drawer adds a local history entry, not another chat route.
    final back = ModalRoute.of(context)?.impliesAppBarDismissal == true;
    final jumpButton = IconButton(
      key: const ValueKey('chat-jump'),
      icon: const Icon(Icons.menu_book_outlined),
      tooltip: l.chatJumpTitle,
      onPressed: () => _showChatJumpPanel(
        wide: desktop && MediaQuery.sizeOf(context).width >= 600,
      ),
    );
    void toggleTemporary() {
      if (conversation != null) {
        ref
            .read(conversationsProvider.notifier)
            .toggleTemporary(
              conversation.id,
              conversationVisible:
                  ChatTabVisibility.of(context) &&
                  RootRouteVisibilityScope.of(context) &&
                  _appIsResumed,
            );
      }
    }

    final temporaryIcon = SvgPicture.asset(
      'assets/icons/phosphor/detective_${isTemporary ? 'fill' : 'regular'}.svg',
      width: 24,
      height: 24,
      colorFilter: ColorFilter.mode(cs.primary, BlendMode.srcIn),
      excludeFromSemantics: true,
    );

    final left = pill(
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            isSelected: desktop ? _sidebarVisible : null,
            icon: const Icon(Icons.menu),
            tooltip: l.chatTopics,
            onPressed: _toggleNavigation,
          ),
          divider,
          jumpButton,
        ],
      ),
    );
    final status = conversation == null
        ? null
        : _buildContextStatusLine(conversation.id);
    final right = pill(
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('chat-temporary-toggle'),
            isSelected: isTemporary,
            icon: temporaryIcon,
            tooltip: isTemporary ? l.conversationKeep : l.conversationTemporary,
            onPressed: conversation == null ? null : toggleTemporary,
          ),
          if (conversation == null)
            PopupMenuButton<String>(
              useRootNavigator: true,
              clipBehavior: Clip.antiAlias,
              key: const ValueKey('chat-more'),
              tooltip: l.assistantMoreActions,
              iconColor: cs.primary,
              icon: const Icon(Icons.more_horiz),
              onSelected: (action) {
                if (action == 'back') {
                  Navigator.pop(context);
                } else if (action == 'new') {
                  _newTopic(assistant);
                } else if (action == 'search') {
                  setState(() {
                    _isSearching = true;
                    _searchMode = SearchMode.current;
                  });
                }
              },
              itemBuilder: (_) => [
                if (back)
                  PopupMenuItem<String>(
                    value: 'back',
                    child: Row(
                      children: [
                        const Icon(Icons.arrow_back, size: 20),
                        const SizedBox(width: 12),
                        Flexible(
                          child: ConstrainedText(l.actionBack, maxLines: 1),
                        ),
                      ],
                    ),
                  ),
                PopupMenuItem<String>(
                  value: 'new',
                  child: Row(
                    children: [
                      const Icon(CupertinoIcons.square_pencil, size: 20),
                      const SizedBox(width: 12),
                      Flexible(
                        child: ConstrainedText(
                          l.topicSelectionNewTopic,
                          maxLines: 1,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'search',
                  child: Row(
                    children: [
                      const Icon(Icons.search, size: 20),
                      const SizedBox(width: 12),
                      Flexible(
                        child: ConstrainedText(
                          l.chatSearchMessages,
                          maxLines: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          else
            IconButton(
              key: const ValueKey('chat-more'),
              tooltip: l.assistantMoreActions,
              icon: const Icon(Icons.more_horiz, size: 24),
              onPressed: () => showContextualActionMenu(
                context: context,
                title: l.chatManageTopics,
                status: status,
                actions: [
                  if (back)
                    ContextualAction(
                      icon: Icons.arrow_back,
                      label: l.actionBack,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ContextualAction(
                    icon: CupertinoIcons.square_pencil,
                    label: l.topicSelectionNewTopic,
                    onPressed: () => _newTopic(assistant),
                  ),
                  ContextualAction(
                    icon: Icons.search,
                    label: l.chatSearchMessages,
                    onPressed: () => setState(() {
                      _isSearching = true;
                      _searchMode = SearchMode.current;
                    }),
                  ),
                  ContextualAction(
                    icon: Icons.edit_outlined,
                    label: l.chatEditConversationTitle,
                    onPressed: () =>
                        _showRenameConversationDialog(conversation),
                  ),
                  ContextualAction(
                    icon: conversation.isPinned
                        ? Icons.push_pin_outlined
                        : Icons.push_pin,
                    label: conversation.isPinned
                        ? l.conversationUnpin
                        : l.conversationPin,
                    onPressed: () => ref
                        .read(conversationsProvider.notifier)
                        .togglePin(conversation.id),
                  ),
                  ContextualAction(
                    icon: Icons.delete_outline,
                    label: l.actionDelete,
                    destructive: true,
                    onPressed: () => _confirmDeleteConversation(conversation),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    const sideWidth = 96.0;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: cs.primary,
          iconSize: 19,
          minimumSize: const Size(46, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox(
                  width: sideWidth,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: left,
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: titleWidget,
                  ),
                ),
                SizedBox(
                  width: sideWidth,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: right,
                  ),
                ),
              ],
            ),
            if (isTemporary)
              TemporaryCountdownCapsule(
                key: ValueKey(conversation!.id),
                expiresAt: temporaryExpiresAt,
                staticRemaining: temporaryExpiresAt == null
                    ? temporaryDuration
                    : null,
                pausedRemainingMilliseconds: temporaryPausedRemaining,
                animationKey: conversation.temporaryExpiryRevision,
                animateOnMount: activatedTemporary,
                animateOnChange: true,
              ),
          ],
        ),
      ),
    );
  }

  void _showRenameConversationDialog(Conversation conversation) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _RenameConversationDialog(
        conversation: conversation,
        onSave: _saveConversationTitle,
      ),
    );
  }

  Future<void> _confirmDeleteConversation(Conversation conversation) async {
    final l = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: ConstrainedText(l.conversationDeleteTitle, maxLines: 1),
        content: Text(
          l.conversationDeleteNamed(
            conversation.title.isEmpty ? l.conversationNew : conversation.title,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: ConstrainedText(l.actionCancel, maxLines: 1),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: ConstrainedText(l.actionDelete, maxLines: 1),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref
          .read(conversationsProvider.notifier)
          .deleteConversation(conversation.id);
    }
  }

  void _saveConversationTitle(
    BuildContext dialogContext,
    Conversation conversation,
    TextEditingController controller,
  ) {
    final title = controller.text.trim();
    if (title.isNotEmpty) {
      ref
          .read(conversationsProvider.notifier)
          .renameConversation(conversation.id, title);
    }
    Navigator.of(dialogContext).pop();
  }

  /// Banner shown when no chat API is configured.
  Widget _buildUnconfiguredBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: Theme.of(context).colorScheme.errorContainer
          .withValues(alpha: 0.3),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.chatApiMissingSettings,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: _navigateToProviderConfig,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: ConstrainedText(
              AppLocalizations.of(context)!.appSettings,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// Action buttons beneath a message bubble (copy / save / retry or edit /
  /// raw data / JSON / delete), rendered by the shared [MessageActionRow].
  MessageActionRow _buildMessageActionButtons({
    required BuildContext context,
    required TextMessage message,
    required bool isAi,
    required bool isStreaming,
  }) {
    final index = _history.lastIndexWhere((m) => m.id == message.id);
    final stored = index < 0 ? null : _history[index];
    // Retry resends the immediately preceding message. A deleted prompt or
    // stopped placeholder must not leave a dead button or resend a reply.
    bool hasPrompt(int i) =>
        i > 0 &&
        _history[i].role == 'assistant' &&
        _history[i - 1].role == 'user';
    bool latestRetry() {
      for (var i = _history.length - 1; i >= index && i > 0; i--) {
        if (hasPrompt(i)) return i == index;
      }
      return false;
    }

    final hasRawData =
        stored?.rawRequest != null || stored?.rawResponse != null;
    final hasErrorBubble =
        (stored?.isError ?? false) || message.text.startsWith('错误:');
    final busy =
        _isStreamingActive || isStreaming || _streamingMsgId == message.id;
    String currentText() {
      if (!isAi) return message.text;
      // The sheet may stay open through completion. Read the latest segments
      // at invocation, including intermediate output omitted from content.
      if (_streamingMsgId == message.id) {
        final id = ref.read(activeConversationIdProvider);
        if (id != null) {
          final manager = ref.read(chatStreamManagerProvider);
          if (manager.isStreamingFor(id)) {
            final chunks = manager
                .textChunksFor(id)
                .where((text) => text.trim().isNotEmpty);
            return chunks.isEmpty
                ? manager.fullReplyFor(id)
                : chunks.join('\n\n');
          }
          final snapshot = _legacyFullReplySnapshots['$id:${message.id}'];
          if (snapshot != null) return snapshot;
        }
      }
      final parts =
          mergeConsecutiveTextSegments(
                _chatSegments[message.id] ?? const <MessageSegment>[],
              )
              .whereType<TextSegment>()
              .map((s) => s.liveTextFragments?.join() ?? s.text)
              .where((text) => text.trim().isNotEmpty);
      if (parts.isNotEmpty) return parts.join('\n\n');
      return _controller?.messages
              .whereType<TextMessage>()
              .where((m) => m.id == message.id)
              .firstOrNull
              ?.text ??
          message.text;
    }

    final hasSegments =
        isAi &&
        (_chatSegments[message.id]?.whereType<TextSegment>().any(
              (s) => s.hasVisibleText,
            ) ??
            false);
    return MessageActionRow(
      messageText: message.text,
      readText: isAi ? currentText : null,
      hasSegmentText: hasSegments,
      inlineRetry: isAi && latestRetry() && !hasErrorBubble,
      trailing: isAi && stored != null && _streamingMsgId != message.id
          ? replyFootnote(
              context,
              stored,
              hasRawData ? () => _showRawDataDialog(context, message.id) : null,
            )
          : null,
      isAi: isAi,
      showRawData: isAi && hasRawData,
      showJsonInspection: isAi && hasRawData && _developerMode,
      onCopy: () {
        HapticFeedback.lightImpact();
        Clipboard.setData(ClipboardData(text: currentText()));
        if (isAi) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatCopied),
            duration: Duration(seconds: 1),
          ),
        );
      },
      onRetryOrEdit:
          stored == null ||
              _viewingArchive ||
              busy ||
              (isAi && !hasPrompt(index))
          ? null
          : () => isAi
                ? _confirmRetryOrEdit(message.id)
                : _startEditMessage(message.id),
      // Live text is still held in incremental renderer fragments.
      onSave: isAi && _streamingMsgId != message.id
          ? () => _saveMessageAsMarkdown(context, message)
          : null,
      onViewRawData: isAi && hasRawData
          ? () => _showRawDataDialog(context, message.id)
          : null,
      onJsonInspection: isAi && hasRawData && _developerMode
          ? () => _showJsonInspection(message.id)
          : null,
      onDelete: busy ? null : () => _confirmDeleteMessage(message.id),
    );
  }

  /// 将消息的正式输出保存为 Markdown 文件。
  ///
  /// 先让用户选择保存位置；多步工具调用且步骤间有回复文本时，再选择
  /// 保存完整消息或仅保存最后的回复。
  Future<void> _saveMessageAsMarkdown(
    BuildContext context,
    TextMessage message,
  ) async {
    if (_isSavingMarkdown) return;
    _isSavingMarkdown = true;
    try {
      final plan = buildMessageSavePlan(
        segments: mergeConsecutiveTextSegments(
          _chatSegments[message.id] ?? const <MessageSegment>[],
        ),
        fallbackText: message.text,
      );
      if (plan == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatNoSavableText),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }

      final destination = await _askSaveDestinationDialog(context);
      if (destination == null || !mounted) return;

      if (destination == MessageSaveDestination.appFiles) {
        await _saveMarkdownToAppFiles(plan);
      } else {
        final markdown = await _chooseMarkdownContent(context, plan);
        if (markdown == null || !mounted) return;
        await _saveMarkdownToDevice(markdown);
      }
    } finally {
      _isSavingMarkdown = false;
    }
  }

  /// 首先选择保存位置；应用文件排在第一项。
  Future<MessageSaveDestination?> _askSaveDestinationDialog(
    BuildContext context,
  ) => showMessageSaveDestinationDialog(context);

  /// 多步工具调用且步骤之间有回话反馈时弹出的选择面板：
  /// "保存完整消息" / "保存最后的消息" / 取消。
  Future<MessageSaveOption?> _askSaveScopeDialog(BuildContext context) {
    return showDialog<MessageSaveOption>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.chatSaveMarkdownTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppLocalizations.of(context)!.chatSaveToolCallChoice,
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.article_outlined, size: 18),
              label: ConstrainedText(
                AppLocalizations.of(context)!.chatSaveCompleteMessage,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: () => Navigator.of(ctx).pop(MessageSaveOption.full),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.last_page, size: 18),
              label: Text(AppLocalizations.of(context)!.chatSaveLastMessage),
              onPressed: () => Navigator.of(ctx).pop(MessageSaveOption.last),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Future<String?> _chooseMarkdownContent(
    BuildContext context,
    MessageSavePlan plan,
  ) async {
    if (plan.scope == MessageSaveScope.single) return plan.fullMarkdown;

    final option = await _askSaveScopeDialog(context);
    if (option == null || !mounted) return null;
    return option == MessageSaveOption.full
        ? plan.fullMarkdown
        : plan.lastMarkdown;
  }

  /// 弹出系统保存面板并把 [markdown] 内容写入 .md 文件。
  Future<void> _saveMarkdownToDevice(String markdown) async {
    try {
      final bytes = Uint8List.fromList(utf8.encode(markdown));
      final outputUri = await saveFileWithType(
        dialogTitle: AppLocalizations.of(context)!.chatSaveMarkdownTitle,
        fileName: '${_defaultMarkdownFileName()}.md',
        extensions: ['md'],
        bytes: bytes,
        initialDirectory: SystemPickDirectories.documents(),
      );
      if (outputUri != null && mounted) {
        final outputPath = filePickerLocationLabel(outputUri);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSavedToPath(outputPath),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSaveFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 保存到应用的文本储存区，可选择文件夹并编辑默认的 Markdown 文件名。
  Future<void> _saveMarkdownToAppFiles(MessageSavePlan plan) async {
    if (!mounted) return;
    final recordsNotifier = ref.read(textRecordsProvider.notifier);
    final foldersNotifier = ref.read(textFolderListProvider.notifier);
    final refreshSignal = ref.read(filesRefreshSignalProvider.notifier);

    try {
      final folders = await TextManifest.getAllFolders();
      if (!mounted) return;

      // 控制器由页面持有，在对话框退场动画期间仍保持有效。
      _saveMarkdownFileNameController.text = _defaultMarkdownFileName();
      final selectedFolder = await FolderPickerDialog.show(
        context,
        availableFolders: folders,
        title: AppLocalizations.of(context)!.chatSaveToAppFiles,
        hintText: AppLocalizations.of(context)!.chatSaveFolderHint,
        fileNameController: _saveMarkdownFileNameController,
        fileNameHintText: AppLocalizations.of(context)!.chatSaveFilenameHint,
        onCreateFolder: (name) async {
          await TextManifest.addFolder(name);
          return null;
        },
        onRefreshFolders: TextManifest.getAllFolders,
      );
      if (selectedFolder == null || !mounted) return;

      final enteredName = sanitizeFileName(
        _saveMarkdownFileNameController.text.trim(),
      );
      final fileName = enteredName
          .replaceFirst(RegExp(r'\.md$', caseSensitive: false), '')
          .trim();
      if (fileName.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatFilenameRequired),
          ),
        );
        return;
      }

      // Show the required folder/name panel immediately after the user picks
      // app files; ask about multi-step reply contents only after that panel.
      final markdown = await _chooseMarkdownContent(context, plan);
      if (markdown == null || !mounted) return;

      final records = await TextManifest.loadRecords();
      var finalName = fileName;
      var suffix = 2;
      while (records.any(
        (record) => record.name == finalName && record.folder == selectedFolder,
      )) {
        finalName = '$fileName ($suffix)';
        suffix++;
      }

      final bytes = Uint8List.fromList(utf8.encode(markdown));
      final hash = computeTextHash(bytes);
      await TextManifest.saveTextRecord(
        TextRecord(
          name: finalName,
          hash: hash,
          format: 'md',
          createdAt: DateTime.now(),
          size: bytes.length,
          folder: selectedFolder,
          textLength: markdown.length,
        ),
        markdown,
      );
      await recordsNotifier.loadRecords();
      await foldersNotifier.loadFolders();
      refreshSignal.state++;

      if (mounted) {
        final folderPath = selectedFolder.isEmpty
            ? '$finalName.md'
            : '$selectedFolder/$finalName.md';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSavedToAppFiles(folderPath),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSaveFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 紧凑时间戳（yyyyMMdd_HHmmss），用作默认文件名。
  String _defaultMarkdownFileName() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'chat_message_${now.year}${two(now.month)}${two(now.day)}'
        '_${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }
}

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog({
    required this.conversation,
    required this.onSave,
  });

  final Conversation conversation;
  final void Function(
    BuildContext dialogContext,
    Conversation conversation,
    TextEditingController controller,
  )
  onSave;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _controller;
  final MaterialStatesController _hintStatesController =
      MaterialStatesController();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.conversation.title);
  }

  @override
  void dispose() {
    _controller.dispose();
    _hintStatesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return AlertDialog(
      title: ConstrainedText(
        l.conversationRename,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        statesController: _hintStatesController,
        decoration: InputDecoration(
          hint: ConstrainedInputHint(
            l.conversationRenameHint,
            statesController: _hintStatesController,
          ),
          border: OutlineInputBorder(),
        ),
        onSubmitted: (_) =>
            widget.onSave(context, widget.conversation, _controller),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: ConstrainedText(
            l.actionCancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: () =>
              widget.onSave(context, widget.conversation, _controller),
          child: ConstrainedText(
            l.actionConfirm,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// A compact jump-list summary that fades the clipped edge of its final line.
class ChatJumpSummary extends StatelessWidget {
  const ChatJumpSummary(this.text, {super.key, this.maxLines = 2, this.style});

  final String text;
  final int maxLines;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || constraints.maxWidth <= 0) {
          return Text(
            text,
            style: style,
            maxLines: maxLines,
            softWrap: true,
            overflow: TextOverflow.clip,
          );
        }
        final direction = Directionality.of(context);
        final defaultStyle = DefaultTextStyle.of(context);
        var textStyle = defaultStyle.style.merge(style);
        if (MediaQuery.boldTextOf(context)) {
          textStyle = textStyle.merge(
            const TextStyle(fontWeight: FontWeight.bold),
          );
        }
        textStyle = textStyle.merge(
          TextStyle(
            height: MediaQuery.maybeLineHeightScaleFactorOverrideOf(context),
            letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
            wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
          ),
        );
        final textAlign = defaultStyle.textAlign ?? TextAlign.start;
        final textHeightBehavior =
            defaultStyle.textHeightBehavior ??
            DefaultTextHeightBehavior.maybeOf(context);
        final painter = TextPainter(
          text: TextSpan(text: text, style: textStyle),
          textDirection: direction,
          textAlign: textAlign,
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: maxLines,
          textWidthBasis: defaultStyle.textWidthBasis,
          textHeightBehavior: textHeightBehavior,
        )..layout(maxWidth: constraints.maxWidth);
        final lineMetrics = painter.computeLineMetrics();
        final overflows =
            painter.didExceedMaxLines ||
            lineMetrics.any((line) => line.width > constraints.maxWidth);
        final lastLine = lineMetrics.lastOrNull;
        painter.dispose();

        final label = Text(
          text,
          style: textStyle,
          textAlign: textAlign,
          maxLines: maxLines,
          softWrap: true,
          overflow: TextOverflow.clip,
          textWidthBasis: defaultStyle.textWidthBasis,
          textHeightBehavior: textHeightBehavior,
        );
        if (!overflows || lastLine == null || lastLine.width <= 0) {
          return label;
        }

        final visibleLeft = lastLine.left
            .clamp(0.0, constraints.maxWidth)
            .toDouble();
        final visibleRight = (lastLine.left + lastLine.width)
            .clamp(0.0, constraints.maxWidth)
            .toDouble();
        final visibleLineWidth = visibleRight - visibleLeft;
        if (visibleLineWidth <= 0) return label;

        final fadeWidth = visibleLineWidth < 30 ? visibleLineWidth : 30.0;
        final fadeLeft = direction == TextDirection.ltr
            ? visibleRight - fadeWidth
            : visibleLeft;

        // Keep the dstOut mask inside this subtree so the row surface remains.
        return ClipRect(
          clipBehavior: Clip.antiAliasWithSaveLayer,
          child: Stack(
            children: [
              label,
              Positioned(
                left: fadeLeft,
                top: lastLine.baseline - lastLine.ascent,
                width: fadeWidth,
                height: lastLine.height,
                child: IgnorePointer(
                  child: CustomPaint(
                    key: const ValueKey('chat-jump-summary-fade-mask'),
                    painter: _JumpSummaryFadeMaskPainter(direction),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _JumpSummaryFadeMaskPainter extends CustomPainter {
  const _JumpSummaryFadeMaskPainter(this.direction);

  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final isRtl = direction == TextDirection.rtl;
    final shader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: isRtl
          ? const [Colors.black, Colors.transparent]
          : const [Colors.transparent, Colors.black],
    ).createShader(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_JumpSummaryFadeMaskPainter oldDelegate) =>
      oldDelegate.direction != direction;
}
