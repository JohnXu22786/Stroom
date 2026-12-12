part of 'chat_page.dart';

class _ChatPageSearchField extends StatefulWidget {
  const _ChatPageSearchField({
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  State<_ChatPageSearchField> createState() => _ChatPageSearchFieldState();
}

class _ChatPageSearchFieldState extends State<_ChatPageSearchField> {
  late final FocusNode _focusNode = FocusNode()
    ..addListener(_handleFocusChange);
  bool _isHovered = false;

  void _handleFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseHintStyle =
        (theme.useMaterial3
            ? theme.textTheme.bodyLarge
            : theme.textTheme.titleMedium) ??
        theme.textTheme.bodyMedium ??
        const TextStyle();
    final hintStyle = baseHintStyle
        .merge(const TextStyle(fontSize: 13))
        .copyWith(
          color: theme.useMaterial3
              ? theme.colorScheme.onSurfaceVariant
              : theme.hintColor,
        )
        .merge(
          WidgetStateProperty.resolveAs(
            InputDecorationTheme.of(context).hintStyle,
            <WidgetState>{
              if (_focusNode.hasFocus) WidgetState.focused,
              if (_isHovered) WidgetState.hovered,
            },
          ),
        );
    final tickerMode = TickerMode.valuesOf(context);

    return TickerMode(
      enabled: tickerMode.enabled && ChatTabVisibility.of(context),
      forceFrames: tickerMode.forceFrames,
      child: MouseRegion(
        onEnter: (_) {
          if (!_isHovered) setState(() => _isHovered = true);
        },
        onExit: (_) {
          if (_isHovered) setState(() => _isHovered = false);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: TextField(
            controller: widget.controller,
            focusNode: _focusNode,
            autofocus: true,
            // Same tap-region group as the message list: tapping a search
            // result must not blur the search field while browsing matches.
            groupId: chatComposerTapRegionGroupId,
            onChanged: widget.onChanged,
            decoration: InputDecoration(
              hint: ConstrainedText(
                widget.hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: hintStyle,
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              border: OutlineInputBorder(),
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ),
    );
  }
}

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageSearchExt on _ChatPageState {
  void _includeSelectedGlobalSearchTarget(
    List<SearchMatch> matches,
    List<ChatMessage> messages,
    String query,
  ) {
    final messageId = _globalSearchTargetMessageId;
    if (_globalSearchTargetQuery != query || messageId == null) return;
    final selectedMatchIndex = matches.indexWhere(
      (match) => match.messageId == messageId,
    );
    if (selectedMatchIndex >= 0) {
      if (selectedMatchIndex > 0) {
        matches.insert(0, matches.removeAt(selectedMatchIndex));
      }
      return;
    }

    final target = messages
        .where((message) => message.id == messageId)
        .firstOrNull;
    if (target == null) return;
    final offsets = caseInsensitiveMatchOffsets(target.content, query);
    if (offsets.isEmpty) return;
    matches.insert(
      0,
      SearchMatch(messageId, offsets.first.$1, offsets.first.$2),
    );
  }

  void _performSearch(String query) {
    _invalidateCurrentSearch();
    final generation = _searchGeneration;
    final conversationId = ref.read(activeConversationIdProvider);
    final notifier = ref.read(conversationsProvider.notifier);
    final needsFullHistory =
        query.isNotEmpty &&
        conversationId != null &&
        _searchHistoryConversationId != conversationId &&
        (notifier.hasEarlierRepositoryMessages(conversationId) ||
            notifier.hasLaterRepositoryMessages(conversationId));
    if (!needsFullHistory) {
      final matches = query.isEmpty
          ? const <SearchMatch>[]
          : _findCurrentSearchMatches(_history, query);
      _includeSelectedGlobalSearchTarget(matches, _history, query);
      setState(() {
        _searchQuery = query;
        _searchMatches
          ..clear()
          ..addAll(matches);
        _currentMatchIndex = 0;
        _rebuildSearchMatchFirstIndex();
      });
      if (matches.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_isCurrentSearch(query, conversationId, generation)) {
            _scrollToCurrentMatch();
          }
        });
      }
      return;
    }

    setState(() {
      _searchQuery = query;
      _searchMatches.clear();
      _searchMatchFirstIndexByMessageId.clear();
      _currentMatchIndex = 0;
    });
    if (query.isEmpty) return;

    unawaited(
      _completeCurrentConversationSearch(
        query,
        conversationId: conversationId,
        generation: generation,
      ),
    );
  }

  void _invalidateCurrentSearch() {
    _searchGeneration++;
    final scrollController = _chatScrollController;
    if (_pendingSearchScroll != null &&
        scrollController.hasClients &&
        scrollController.position.isScrollingNotifier.value) {
      // The chat controller's observer scroll has no cancellation API. A
      // position jump at the current offset cancels its active animation
      // without moving the viewport, and the generation guard prevents it
      // from being restarted by a deferred callback.
      final position = scrollController.position;
      position.jumpTo(position.pixels);
    }
  }

  Future<void> _completeCurrentConversationSearch(
    String query, {
    required String? conversationId,
    required int generation,
  }) async {
    var messages = List<ChatMessage>.from(_history);
    if (conversationId != null &&
        _searchHistoryConversationId != conversationId) {
      final notifier = ref.read(conversationsProvider.notifier);
      final hasUnloadedMessages =
          notifier.hasEarlierRepositoryMessages(conversationId) ||
          notifier.hasLaterRepositoryMessages(conversationId);
      if (hasUnloadedMessages) {
        try {
          messages = await _loadFullHistoryForCurrentSearch(
            notifier,
            conversationId,
          );
          if (!_isCurrentSearch(query, conversationId, generation)) return;

          final persistedIndexes = {
            for (var index = 0; index < messages.length; index++)
              messages[index].id: index,
          };
          final unpersistedMessages = <ChatMessage>[];
          for (final message in _history) {
            final index = persistedIndexes[message.id];
            if (index == null) {
              unpersistedMessages.add(message);
            } else {
              messages[index] = message;
            }
          }
          if (unpersistedMessages.isNotEmpty) {
            messages = [...messages, ...unpersistedMessages]
              ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
          }

          // The controller still displays the latest page. Retain a complete
          // history in memory so the existing load-more path can page older
          // messages into the controller when navigating to a search match.
          final loadedStart = _history.isEmpty
              ? -1
              : messages.indexWhere(
                  (message) => message.id == _history.first.id,
                );
          var loadedWindowMatches =
              loadedStart >= 0 &&
              loadedStart + _history.length <= messages.length;
          for (
            var index = 0;
            loadedWindowMatches && index < _history.length;
            index++
          ) {
            loadedWindowMatches =
                messages[loadedStart + index].id == _history[index].id;
          }
          if (loadedWindowMatches) {
            _history
              ..clear()
              ..addAll(messages);
            _hasFullHistoryLoadedInMemory = true;
            _fullHistoryConversationId = conversationId;
            _fullHistoryMessageCount = messages.length;
            _loadedUpToIndex = loadedStart;
            _searchHistoryConversationId = conversationId;
          }
        } catch (error, stackTrace) {
          debugPrint(
            '[ChatPage] full-history search failed: $error\n$stackTrace',
          );
          messages = List<ChatMessage>.from(_history);
        }
      } else {
        _searchHistoryConversationId = conversationId;
      }
    }
    if (!_isCurrentSearch(query, conversationId, generation)) return;

    final matches = _findCurrentSearchMatches(messages, query);
    _includeSelectedGlobalSearchTarget(matches, messages, query);
    setState(() {
      _searchMatches
        ..clear()
        ..addAll(matches);
      _currentMatchIndex = 0;
      _rebuildSearchMatchFirstIndex();
    });
    if (matches.isNotEmpty) {
      // Scroll after the rebuild so the message list reflects the new
      // highlight state (lazy items may not be built until then).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isCurrentSearch(query, conversationId, generation)) {
          _scrollToCurrentMatch();
        }
      });
    }
  }

  Future<List<ChatMessage>> _loadFullHistoryForCurrentSearch(
    ConversationsNotifier notifier,
    String conversationId,
  ) async {
    final cachedFuture = _searchHistoryLoadFuture;
    if (_searchHistoryLoadConversationId == conversationId &&
        cachedFuture != null) {
      return await cachedFuture;
    }
    final future = notifier.loadFullMessagesForContext(conversationId);
    _searchHistoryLoadConversationId = conversationId;
    _searchHistoryLoadFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_searchHistoryLoadFuture, future)) {
        _searchHistoryLoadConversationId = null;
        _searchHistoryLoadFuture = null;
      }
    }
  }

  List<SearchMatch> _findCurrentSearchMatches(
    List<ChatMessage> messages,
    String query,
  ) {
    final matches = <SearchMatch>[];
    for (final msg in messages) {
      // AI messages are rendered as markdown: match only their rendered
      // text nodes so code/math and queries crossing formatting boundaries
      // cannot shift the "current" match. User messages are plain text and
      // keep raw offsets (used by the plain-text highlight).
      final matchOffsets = <(int, int)>[];
      if (msg.role == 'user') {
        matchOffsets.addAll(caseInsensitiveMatchOffsets(msg.content, query));
      } else {
        var textNodeOffset = 0;
        for (final node in searchableMarkdownTextNodes(msg.content)) {
          matchOffsets.addAll(
            caseInsensitiveMatchOffsets(node, query).map(
              (match) => (match.$1 + textNodeOffset, match.$2 + textNodeOffset),
            ),
          );
          textNodeOffset += node.length;
        }
      }
      for (final (matchStart, matchEnd) in matchOffsets) {
        matches.add(SearchMatch(msg.id, matchStart, matchEnd));
      }
    }
    return matches;
  }

  bool _isCurrentSearch(String query, String? conversationId, int generation) =>
      mounted &&
      generation == _searchGeneration &&
      query == _searchQuery &&
      conversationId == ref.read(activeConversationIdProvider);

  void _rebuildSearchMatchFirstIndex() {
    _searchMatchFirstIndexByMessageId.clear();
    for (var i = 0; i < _searchMatches.length; i++) {
      _searchMatchFirstIndexByMessageId.putIfAbsent(
        _searchMatches[i].messageId,
        () => i,
      );
    }
  }

  Future<void> _scrollToCurrentMatch() async {
    final searchGeneration = _searchGeneration;
    final searchQuery = _searchQuery;
    final searchConversationId = ref.read(activeConversationIdProvider);
    // Serialize navigations: a rapid second tap must wait for the first
    // one's pagination loads instead of racing them (load-more refuses
    // concurrent runs, which would silently drop the newer navigation).
    final inFlight = _pendingSearchScroll;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {}
      if (!_isCurrentSearch(
        searchQuery,
        searchConversationId,
        searchGeneration,
      )) {
        return;
      }
    }

    if (!_isCurrentSearch(
      searchQuery,
      searchConversationId,
      searchGeneration,
    )) {
      return;
    }

    if (_currentMatchIndex < 0 || _currentMatchIndex >= _searchMatches.length) {
      return;
    }
    final targetIndex = _currentMatchIndex;
    final match = _searchMatches[targetIndex];

    Future<void> navigation() async {
      // The target may still be unloaded: lazy pagination keeps only the
      // latest messages in the chat controller. Load older batches (without
      // the spinner's minimum-display delay) until the message is present.
      var loadGuard = 0;
      var stalledRetries = 0;
      while (mounted) {
        final historyIdx = _history.indexWhere((m) => m.id == match.messageId);
        if (historyIdx == -1 || _loadedUpToIndex <= historyIdx) break;
        final before = _loadedUpToIndex;
        await _loadMoreMessages(skipMinDisplayDelay: true);
        if (!mounted || searchGeneration != _searchGeneration) return;
        if (_loadedUpToIndex < before) {
          // The batch loaded — keep going.
          stalledRetries = 0;
        } else if (_hasMoreMessages && ++stalledRetries <= 10) {
          // _loadMoreMessages refuses concurrent runs (e.g. the user's own
          // scroll already triggered onEndReached). Wait briefly and retry
          // instead of silently dropping the navigation.
          await Future<void>.delayed(const Duration(milliseconds: 50));
          continue;
        } else {
          // Nothing more to load (or retries exhausted): the target message
          // is not in the chat controller.
          if (stalledRetries > 10) {
            debugPrint(
              '[ChatPage] search navigation retries exhausted for '
              'message ${match.messageId}',
            );
          }
          break;
        }
        if (++loadGuard > 100) {
          debugPrint(
            '[ChatPage] search navigation gave up before reaching '
            'message ${match.messageId}',
          );
          break;
        }
      }
      if (!mounted) return;

      // A newer query or navigation superseded this one: never scroll to a
      // stale match.
      if (searchGeneration != _searchGeneration ||
          _currentMatchIndex != targetIndex ||
          _currentMatchIndex >= _searchMatches.length ||
          _searchMatches[_currentMatchIndex].messageId != match.messageId) {
        return;
      }

      final controller = _controller;
      if (controller == null) return;
      await _scrollToLoadedSearchMatch(
        match.messageId,
        controller,
        query: searchQuery,
        conversationId: searchConversationId,
        generation: searchGeneration,
      );
    }

    final future = navigation();
    _pendingSearchScroll = future;
    try {
      await future;
    } finally {
      if (identical(_pendingSearchScroll, future)) _pendingSearchScroll = null;
    }
  }

  Future<void> _scrollToLoadedSearchMatch(
    String messageId,
    ChatController controller, {
    required String query,
    required String? conversationId,
    required int generation,
  }) async {
    final targetIndex = controller.messages.indexWhere(
      (message) => message.id == messageId,
    );
    if (targetIndex == -1) return;

    for (var attempt = 0; attempt < 1000; attempt++) {
      if (!_isCurrentSearch(query, conversationId, generation)) return;

      final targetContext = _messageKeys[messageId]?.currentContext;
      if (targetContext != null) {
        await Scrollable.ensureVisible(
          targetContext,
          alignment: 0.3,
          duration: Duration.zero,
        );
        return;
      }
      if (!_chatScrollController.hasClients) return;
      final position = _chatScrollController.position;

      var firstVisibleIndex = controller.messages.length;
      var lastVisibleIndex = -1;
      for (final entry in _messageKeys.entries) {
        if (entry.value.currentContext == null) continue;
        final index = controller.messages.indexWhere(
          (message) => message.id == entry.key,
        );
        if (index == -1) continue;
        if (index < firstVisibleIndex) firstVisibleIndex = index;
        if (index > lastVisibleIndex) lastVisibleIndex = index;
      }
      if (lastVisibleIndex == -1) return;

      final averageItemExtent =
          position.viewportDimension /
          (lastVisibleIndex - firstVisibleIndex + 1);
      final visibleCenter = (firstVisibleIndex + lastVisibleIndex) / 2;
      final estimatedOffset =
          position.pixels + (targetIndex - visibleCenter) * averageItemExtent;
      final nextOffset = estimatedOffset
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((nextOffset - position.pixels).abs() < 1) return;

      // Jumping in cancellable, frame-sized steps avoids the observer's
      // long-running scrollToMessage operation. A newer query can stop this
      // loop at its next frame check without moving to the old target.
      position.jumpTo(nextOffset);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _previousMatch() {
    if (_searchMatches.isEmpty) return;
    setState(() {
      _currentMatchIndex =
          (_currentMatchIndex - 1 + _searchMatches.length) %
          _searchMatches.length;
    });
    _scrollToCurrentMatch();
  }

  void _nextMatch() {
    if (_searchMatches.isEmpty) return;
    setState(() {
      _currentMatchIndex = (_currentMatchIndex + 1) % _searchMatches.length;
    });
    _scrollToCurrentMatch();
  }

  void _closeSearch() {
    _invalidateCurrentSearch();
    _searchHistoryConversationId = null;
    _globalSearchTargetMessageId = null;
    _globalSearchTargetQuery = null;
    _liveMarkdownSearchPreviews.clear();
    setState(() {
      _isSearching = false;
      _searchMode = SearchMode.current;
      _searchQuery = '';
      _searchMatches.clear();
      _searchMatchFirstIndexByMessageId.clear();
      _currentMatchIndex = 0;
      _searchTextController.clear();
    });
  }

  Widget _buildModeChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? cs.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? cs.primary : cs.outlineVariant,
            width: selected ? 1.0 : 0.5,
          ),
        ),
        child: ConstrainedText(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  void _openGlobalSearch() {
    Navigator.of(context, rootNavigator: true)
        .push<Map<String, dynamic>>(
          MaterialPageRoute(builder: (_) => const MessageSearchPage()),
        )
        .then((result) async {
          if (!mounted || result == null) return;
          final conversationId = result['conversationId'] as String?;
          final query = result['query'] as String?;
          final messageId = result['messageId'] as String?;
          if (conversationId == null || query == null || query.isEmpty) return;

          // Step 1: Save current conversation's messages first (before switching)
          await _saveMessages();
          if (!mounted) return;

          // Step 2: If switching to a different conversation, select it.
          // The activeConversationIdProvider listener schedules
          // _loadConversationMessages in a post-frame callback, which clears
          // search state. Schedule search activation in a subsequent
          // post-frame callback so it runs AFTER that load completes.
          final activeId = ref.read(activeConversationIdProvider);
          if (conversationId != activeId) {
            ref
                .read(conversationsProvider.notifier)
                .selectConversation(conversationId);
          }
          // Step 2b: Sync the session assistant selection to the opened
          // conversation's bound assistant. Global search can open ANY
          // conversation (not only the session assistant's), so the session
          // selection would otherwise drift from what the chat actually uses —
          // the topic page (which filters by the session selection) would then
          // hide this conversation when navigating back. The conversation's
          // binding is the source of truth; the session selection follows it.
          // Guard: only sync when the binding still resolves to an existing
          // assistant. A conversation whose assistant was deleted must NOT
          // clobber the user's current selection with a dead id (the send path
          // already falls back gracefully for such bindings).
          final openedConv = ref
              .read(conversationsProvider)
              .where((c) => c.id == conversationId)
              .firstOrNull;
          final openedAssistantId = openedConv?.assistantId;
          if (openedAssistantId != null &&
              openedAssistantId.isNotEmpty &&
              ref
                  .read(assistantProvider)
                  .any((a) => a.id == openedAssistantId)) {
            ref.read(selectedAssistantIdProvider.notifier).state =
                openedAssistantId;
          }

          // Step 3: Schedule search activation for the next frame, after
          // _loadConversationMessages has completed its synchronous part.
          // Note: Setting _searchTextController.text triggers onChanged →
          // _performSearch internally via the controller listener, so the
          // explicit _performSearch call below is redundant but kept for
          // safety in case the listener doesn't fire as expected.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _globalSearchTargetMessageId = messageId;
            _globalSearchTargetQuery = query;
            setState(() {
              _searchMode = SearchMode.current;
              _searchTextController.text = query;
              _isSearching = true;
            });
            _performSearch(query);
          });
        });
  }

  Widget _buildHighlightedText(
    String text,
    String messageId, {
    Color? textColor,
  }) {
    if (_searchQuery.isEmpty) {
      return SelectableText(
        text,
        style: textColor != null ? TextStyle(color: textColor) : null,
      );
    }
    final matches = _searchMatches
        .where((m) => m.messageId == messageId)
        .toList();
    if (matches.isEmpty) {
      return SelectableText(
        text,
        style: textColor != null ? TextStyle(color: textColor) : null,
      );
    }
    final spans = <TextSpan>[];
    int lastEnd = 0;
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      if (match.matchStart > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.matchStart)));
      }
      final matchText = text.substring(match.matchStart, match.matchEnd);
      final isCurrent = _searchMatches.indexOf(match) == _currentMatchIndex;
      spans.add(
        TextSpan(
          text: matchText,
          style: TextStyle(
            backgroundColor: isCurrent ? Colors.orangeAccent : Colors.yellow,
            color: Colors.black87,
            fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      );
      lastEnd = match.matchEnd;
    }
    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }
    return SelectableText.rich(
      TextSpan(style: DefaultTextStyle.of(context).style, children: spans),
    );
  }

  /// Search bar with input field, match navigation and mode toggle chips.
  ///
  /// Part of the chat-composer tap region group
  /// ([chatComposerTapRegionGroupId], shared with the message list): with
  /// the app-wide tap-outside blur, tapping a search result (in the list)
  /// or the prev/next-match buttons must NOT blur the search field — the
  /// keyboard stays up while browsing results, matching the pre-fix
  /// behavior the chat page deliberately preserves.
  Widget _buildSearchBar() {
    final isCurrentSearch = _searchMode == SearchMode.current;
    final currentSearchHint = AppLocalizations.of(context)!.chatSearchCurrent;
    final allSearchHint = AppLocalizations.of(context)!.chatSearchAll;
    final hint = isCurrentSearch ? currentSearchHint : allSearchHint;

    return TextFieldTapRegion(
      groupId: chatComposerTapRegionGroupId,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: 0.5,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Row 1: Search field + nav controls
            Row(
              children: [
                Icon(
                  Icons.search,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ChatPageSearchField(
                    controller: _searchTextController,
                    hint: hint,
                    onChanged: (query) {
                      if (_searchMode == SearchMode.current) {
                        _performSearch(query);
                      } else if (query.isNotEmpty) {
                        // Global mode: defer to full search page
                        _openGlobalSearch();
                      }
                    },
                  ),
                ),
                if (_searchMode == SearchMode.current &&
                    _searchMatches.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    '${_currentMatchIndex + 1}/${_searchMatches.length}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_searchMode == SearchMode.current) ...[
                  IconButton(
                    icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                    tooltip: AppLocalizations.of(context)!.searchPrevious,
                    onPressed: _previousMatch,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                    tooltip: AppLocalizations.of(context)!.searchNext,
                    onPressed: _nextMatch,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                  ),
                ],
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: AppLocalizations.of(context)!.searchClose,
                  onPressed: _closeSearch,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
              ],
            ),
            // Row 2: Mode toggle chips
            const SizedBox(height: 4),
            Row(
              children: [
                Flexible(
                  child: _buildModeChip(
                    label: AppLocalizations.of(context)!
                        .searchCurrentConversation,
                    selected: _searchMode == SearchMode.current,
                    onTap: () {
                      if (_searchMode != SearchMode.current) {
                        setState(() {
                          _searchMode = SearchMode.current;
                          _searchTextController.clear();
                          _performSearch('');
                        });
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: _buildModeChip(
                    label: AppLocalizations.of(context)!.searchAllConversations,
                    selected: _searchMode == SearchMode.global,
                    onTap: () {
                      if (_searchMode != SearchMode.global) {
                        setState(() => _searchMode = SearchMode.global);
                        _openGlobalSearch();
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
