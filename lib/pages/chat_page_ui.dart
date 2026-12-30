part of 'chat_page.dart';

typedef _MarkdownJumpEntry = ({
  String label,
  String needle,
  String kind,
  int depth,
  int occurrence,
  int? tableIndex,
});

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageUiExt on _ChatPageState {
  Future<void> _showChatJumpPanel({required bool wide}) async {
    var section = 0;
    var roleFilter = 0;
    var selectedMessageId = _currentlyVisibleMessageId();
    var selectedReplyId =
        _currentlyVisibleMessageId(assistantOnly: true) ?? _streamingMsgId;
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final viewport = MediaQuery.sizeOf(context);
    final viewportHeight = viewport.height;
    final availableViewportHeight =
        (viewportHeight - MediaQuery.viewInsetsOf(context).bottom).clamp(
          0.0,
          viewportHeight,
        );
    final panelHeightFraction = viewport.width < 360 ? .95 : .8;
    final maxPanelHeight = (availableViewportHeight * panelHeightFraction)
        .clamp(0.0, 640.0);
    final compactPanel = maxPanelHeight < 280;
    final constrainedSheetWidth = (viewport.width - 48).clamp(0.0, 640.0);
    final activeId = ref.read(activeConversationIdProvider);
    final activeConversation = ref
        .read(conversationsProvider)
        .where((item) => item.id == activeId)
        .firstOrNull;
    final assistant = ref
        .read(assistantProvider)
        .where((item) => item.id == activeConversation?.assistantId)
        .firstOrNull;
    List<ChatMessage> jumpMessages() {
      final result = List<ChatMessage>.of(_history);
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
        final value = () {
          if (segment.liveTextFragments != null) {
            return segment.liveTextFragments!.join();
          }
          if (segment.liveMarkdownAppend != null) {
            final published =
                conversationId != null && segment.chunkIndex != null
                ? ref
                      .read(chatStreamManagerProvider)
                      .publishedTextChunkFor(
                        conversationId,
                        segment.chunkIndex!,
                      )
                : null;
            return published ??
                '${segment.liveMarkdownSeed ?? ''}${segment.liveMarkdownAppend}';
          }
          return segment.text;
        }();
        if (segment.liveMarkdownAppend != null ||
            segment.liveTextFragments != null) {
          flushAdjacentText();
          if (value.trim().isNotEmpty) textRuns.add(value);
        } else {
          adjacentText.write(value);
        }
      }
      flushAdjacentText();
      final text = textRuns.join('\n\n');
      final existing = result.indexWhere((message) => message.id == id);
      if (text.trim().isNotEmpty) {
        if (existing >= 0) {
          result[existing] = result[existing].copyWith(content: text);
        } else {
          result.add(ChatMessage(id: id, role: 'assistant', content: text));
        }
      } else if (existing < 0) {
        result.add(ChatMessage(id: id, role: 'assistant', content: ''));
      }
      return result;
    }

    Widget contents(BuildContext panelContext, StateSetter update) {
      final availableMessages = jumpMessages();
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
      Future<void> navigateToIndex(int index) async {
        if (index < 0 || index >= messages.length) return;
        final message = messages[index];
        final panelRoute = ModalRoute.of(panelContext);
        if (!await _jumpToChatMessage(message.id)) {
          _showJumpRetry(message.id, panelRoute: panelRoute);
          return;
        }
        if (panelContext.mounted) {
          update(() => selectedMessageId = message.id);
        }
        if (!wide && panelContext.mounted && panelRoute?.isCurrent == true) {
          Navigator.of(panelContext).pop();
        }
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
            selectedMessageId = nearest.first.message.id;
          }
        });
      }

      return RepaintBoundary(
        key: const ValueKey('chat-jump-panel'),
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: wide ? 640 : maxPanelHeight),
            child: SizedBox(
              width: wide
                  ? 420
                  : viewport.width >= 600
                  ? constrainedSheetWidth
                  : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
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
                    if (!wide)
                      Container(
                        key: const ValueKey('chat-jump-sheet-handle'),
                        width: 32,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: cs.onSurfaceVariant.withValues(alpha: .45),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    SegmentedButton<int>(
                      segments: [
                        ButtonSegment(
                          value: 0,
                          label: Text(l.chatJumpMessages),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: Text(l.chatJumpParagraphs),
                        ),
                      ],
                      selected: {section},
                      onSelectionChanged: (selection) =>
                          update(() => section = selection.first),
                    ),
                    if (section == 0) ...[
                      if (!compactPanel) const SizedBox(height: 8),
                      if (compactPanel)
                        Row(
                          children: [
                            PopupMenuButton<int>(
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
                            const Spacer(),
                            IconButton(
                              tooltip: l.chatJumpFirst,
                              onPressed: messages.isEmpty
                                  ? null
                                  : () => navigateToIndex(0),
                              icon: const Icon(Icons.first_page),
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints.tightFor(
                                width: 36,
                                height: 36,
                              ),
                              padding: EdgeInsets.zero,
                            ),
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
                            IconButton(
                              tooltip: l.chatJumpLast,
                              onPressed: messages.isEmpty
                                  ? null
                                  : () => navigateToIndex(messages.length - 1),
                              icon: const Icon(Icons.last_page),
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints.tightFor(
                                width: 36,
                                height: 36,
                              ),
                              padding: EdgeInsets.zero,
                            ),
                          ],
                        )
                      else ...[
                        SegmentedButton<int>(
                          segments: [
                            ButtonSegment(value: 0, label: Text(l.chatJumpAll)),
                            ButtonSegment(
                              value: 1,
                              label: Text(l.chatJumpUser),
                            ),
                            ButtonSegment(
                              value: 2,
                              label: Text(l.chatJumpAssistant),
                            ),
                          ],
                          selected: {roleFilter},
                          onSelectionChanged: (selection) =>
                              selectRoleFilter(selection.first),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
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
                    ],
                    if (!compactPanel) const SizedBox(height: 8),
                    Flexible(
                      child: section == 0
                          ? (messages.isEmpty
                                ? Center(child: Text(l.chatEmptyConversation))
                                : ListView.builder(
                                    itemCount: messages.length,
                                    itemBuilder: (context, index) {
                                      final message = messages[index];
                                      final user = message.role == 'user';
                                      final content = _messageTextForJump(
                                        message,
                                      ).trim();
                                      final summary = content.isNotEmpty
                                          ? _jumpReplyLabel(message)
                                          : message.attachments.isNotEmpty
                                          ? message.attachments
                                                .map(
                                                  (attachment) =>
                                                      attachment.fileName,
                                                )
                                                .where(
                                                  (name) => name.isNotEmpty,
                                                )
                                                .join(', ')
                                          : message.toolCalls?.isNotEmpty ==
                                                true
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
                                      return ListTile(
                                        dense: true,
                                        selected:
                                            message.id == selectedMessageId ||
                                            message.id == _jumpTargetMessageId,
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
                                        onTap: () => navigateToIndex(index),
                                      );
                                    },
                                  ))
                          : _buildJumpParagraphs(
                              availableMessages,
                              selectedReplyId,
                              (id) => update(() => selectedReplyId = id),
                              (id, entry) async {
                                final panelRoute = ModalRoute.of(panelContext);
                                if (!await _jumpToChatMessage(id)) {
                                  _showJumpRetry(
                                    id,
                                    entry: entry,
                                    panelRoute: panelRoute,
                                  );
                                  return;
                                }
                                if (!await _jumpToMarkdownBlock(
                                  id,
                                  entry,
                                  messageAlreadyPositioned: true,
                                )) {
                                  _showJumpRetry(
                                    id,
                                    entry: entry,
                                    panelRoute: panelRoute,
                                  );
                                  return;
                                }
                                if (!wide &&
                                    panelContext.mounted &&
                                    panelRoute?.isCurrent == true) {
                                  Navigator.of(panelContext).pop();
                                }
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
        barrierColor: cs.scrim.withValues(alpha: .12),
        builder: (ctx) => Dialog(
          alignment: Alignment.centerRight,
          insetPadding: const EdgeInsets.all(24),
          child: panelContent(ctx),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: cs.surfaceContainerHigh,
        constraints: viewport.width >= 600
            ? BoxConstraints(maxWidth: constrainedSheetWidth)
            : null,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (ctx) => panelContent(ctx),
      );
    }
  }

  void _showJumpRetry(
    String messageId, {
    _MarkdownJumpEntry? entry,
    Route<dynamic>? panelRoute,
  }) {
    final l = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l.chatJumpLoadFailed),
        action: SnackBarAction(
          label: l.actionRetry,
          onPressed: () async {
            if (!await _jumpToChatMessage(messageId) || !mounted) return;
            if (entry != null &&
                !await _jumpToMarkdownBlock(
                  messageId,
                  entry,
                  messageAlreadyPositioned: true,
                )) {
              return;
            }
            if (panelRoute?.isCurrent == true && mounted) {
              Navigator.of(context).pop();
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
    String? closest;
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
      final nextDistance = (rect.center.dy - (top + bottom) / 2).abs();
      if (nextDistance < distance) {
        closest = message.id;
        distance = nextDistance;
      }
    }
    return closest ??
        liveMessageId ??
        _history.reversed
            .where((message) => !assistantOnly || message.role != 'user')
            .firstOrNull
            ?.id;
  }

  Widget _buildJumpParagraphs(
    List<ChatMessage> messages,
    String? selectedReplyId,
    ValueChanged<String> onReplySelected,
    Future<void> Function(String messageId, _MarkdownJumpEntry entry) onJump,
  ) {
    final replies = messages
        .where((message) => message.role != 'user')
        .toList();
    final reply =
        replies.where((message) => message.id == selectedReplyId).firstOrNull ??
        replies.lastOrNull;
    final replyText = reply == null ? '' : _messageTextForJump(reply);
    if (reply == null) {
      return Center(
        child: Text(
          messages.isEmpty
              ? AppLocalizations.of(context)!.chatEmptyConversation
              : AppLocalizations.of(context)!.chatNoTextMessage,
        ),
      );
    }
    if (replyText.trim().isEmpty) {
      return Center(
        child: Text(AppLocalizations.of(context)!.chatNoTextMessage),
      );
    }
    final entries = _markdownJumpEntries(replyText);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButton<String>(
          isExpanded: true,
          value: reply.id,
          dropdownColor: StroomMenuStyle.surface(context),
          borderRadius: StroomMenuStyle.borderRadius,
          items: [
            for (final item in replies)
              DropdownMenuItem(
                value: item.id,
                child: ConstrainedText(
                  _jumpReplyLabel(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) onReplySelected(value);
          },
        ),
        Expanded(
          child: ListView.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return ListTile(
                key: ValueKey('chat-jump-block-$index'),
                dense: true,
                leading: Icon(_jumpKindIcon(entry.kind)),
                title: ChatJumpSummary(
                  '${entry.kind.startsWith('H') ? '${entry.kind}  ' : ''}${'  ' * entry.depth}${entry.label}',
                  maxLines: 1,
                ),
                onTap: () => onJump(reply.id, entry),
              );
            },
          ),
        ),
      ],
    );
  }

  List<_MarkdownJumpEntry> _markdownJumpEntries(String markdown) {
    final codeSources = _markdownCodeSources(markdown);
    var codeSourceIndex = 0;
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    String? matchingRenderedCodeSource(String fallback) {
      final parsed = codeSources.elementAtOrNull(codeSourceIndex);
      if (parsed != null &&
          _plainJumpText(parsed) == _plainJumpText(fallback)) {
        codeSourceIndex++;
        return parsed;
      }
      return null;
    }

    bool hasRenderedIndentedCodeAt(int start) {
      final code = <String>[];
      var cursor = start;
      while (cursor < lines.length) {
        final candidate = _stripMarkdownContainerPrefixes(lines[cursor]);
        if (candidate.startsWith('    ') || candidate.startsWith('\t')) {
          code.add(candidate.replaceFirst(RegExp(r'^(?:    |\t)'), ''));
          cursor++;
          continue;
        }
        if (candidate.trim().isEmpty && code.isNotEmpty) {
          var next = cursor + 1;
          while (next < lines.length &&
              _stripMarkdownContainerPrefixes(lines[next]).trim().isEmpty) {
            next++;
          }
          if (next < lines.length) {
            final nextLine = _stripMarkdownContainerPrefixes(lines[next]);
            if (nextLine.startsWith('    ') || nextLine.startsWith('\t')) {
              code.add('');
              cursor++;
              continue;
            }
          }
        }
        break;
      }
      final parsed = codeSources.elementAtOrNull(codeSourceIndex);
      return parsed != null &&
          _plainJumpText(parsed) == _plainJumpText(code.join('\n'));
    }

    final entries = <_MarkdownJumpEntry>[];
    final occurrences = <String, int>{};
    var tableOrdinal = 0;
    var headingDepth = 0;
    var i = 0;
    while (i < lines.length) {
      var raw = lines[i];
      var containerRaw = _stripMarkdownContainerPrefixes(raw);
      final mathPrefix = _singleLineMathPrefix(containerRaw);
      final trimmedContainer = containerRaw.trim();
      if (mathPrefix != null && mathPrefix.length < trimmedContainer.length) {
        final prefixIndex = raw.indexOf(containerRaw);
        final containerPrefix = prefixIndex < 0
            ? ''
            : raw.substring(0, prefixIndex);
        lines[i] = '$containerPrefix$mathPrefix';
        lines.insert(
          i + 1,
          '$containerPrefix${trimmedContainer.substring(mathPrefix.length).trim()}',
        );
        raw = lines[i];
        containerRaw = _stripMarkdownContainerPrefixes(raw);
      }
      final line = containerRaw.trim();
      if (line.isEmpty) {
        i++;
        continue;
      }
      final depth = headingDepth <= 1 ? 0 : headingDepth - 1;
      var entryDepth = depth;
      String kind;
      String needle;
      String? display;
      int? tableIndex;
      final containerLine = line;
      if (RegExp(r'^#{1,6}\s+').hasMatch(containerLine)) {
        final level = RegExp(r'^#+')
            .firstMatch(containerLine)!
            .group(0)!
            .length;
        kind = 'H$level';
        headingDepth = level;
        entryDepth = level - 1;
        needle = containerLine
            .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
            .replaceFirst(RegExp(r'\s+#+\s*$'), '')
            .trim();
        i++;
      } else if (i + 1 < lines.length &&
          RegExp(r'^ {0,3}(?:=+|-+)\s*$')
              .hasMatch(_stripMarkdownContainerPrefixes(lines[i + 1]))) {
        kind =
            _stripMarkdownContainerPrefixes(lines[i + 1].trim()).startsWith('=')
            ? 'H1'
            : 'H2';
        headingDepth = kind == 'H1' ? 1 : 2;
        entryDepth = headingDepth - 1;
        needle = containerLine;
        i += 2;
      } else if ((containerRaw.startsWith('    ') ||
              containerRaw.startsWith('\t')) &&
          hasRenderedIndentedCodeAt(i)) {
        final code = <String>[];
        while (i < lines.length) {
          final codeLine = _stripMarkdownContainerPrefixes(lines[i]);
          if (codeLine.startsWith('    ') || codeLine.startsWith('\t')) {
            code.add(codeLine.replaceFirst(RegExp(r'^(?:    |\t)'), ''));
            i++;
            continue;
          }
          if (codeLine.trim().isEmpty) {
            var next = i + 1;
            while (next < lines.length &&
                _stripMarkdownContainerPrefixes(lines[next]).trim().isEmpty) {
              next++;
            }
            if (next < lines.length) {
              final nextLine = _stripMarkdownContainerPrefixes(lines[next]);
              if (nextLine.startsWith('    ') || nextLine.startsWith('\t')) {
                code.add('');
                i++;
                continue;
              }
            }
          }
          break;
        }
        final fallbackCode = code.join('\n');
        final parsedCode = matchingRenderedCodeSource(fallbackCode);
        kind = parsedCode == null ? 'Paragraph' : 'Code';
        needle = parsedCode ?? fallbackCode;
        display = parsedCode == null
            ? null
            : fallbackCode.split('\n').firstOrNull;
      } else if (containerLine.startsWith('```') ||
          containerLine.startsWith('~~~')) {
        final opening = RegExp(r'^(`{3,}|~{3,})').firstMatch(containerLine);
        final fence = opening?.group(0) ?? containerLine.substring(0, 3);
        final code = <String>[];
        bool isClosingFence(String sourceLine) {
          final candidate = _stripMarkdownContainerPrefixes(sourceLine)
              .trimLeft();
          var runLength = 0;
          while (runLength < candidate.length &&
              candidate[runLength] == fence[0]) {
            runLength++;
          }
          return runLength >= fence.length &&
              candidate.substring(runLength).trim().isEmpty;
        }

        i++;
        while (i < lines.length && !isClosingFence(lines[i])) {
          code.add(_stripMarkdownContainerPrefixes(lines[i]));
          i++;
        }
        final fallbackCode = code.join('\n');
        final parsedCode = matchingRenderedCodeSource(fallbackCode);
        kind = parsedCode == null ? 'Paragraph' : 'Code';
        needle = parsedCode ?? fallbackCode;
        display = parsedCode == null
            ? null
            : fallbackCode.split('\n').firstOrNull;
        if (i < lines.length) i++;
      } else if (containerLine.startsWith(r'$$') ||
          containerLine.startsWith(r'\[')) {
        final close = containerLine.startsWith(r'$$') ? r'$$' : r'\]';
        final formula = <String>[];
        final closedOnOpeningLine = containerLine.indexOf(close, 2) >= 2;
        final remainder = containerLine
            .substring(2)
            .replaceAll(close, '')
            .trim();
        if (remainder.isNotEmpty) formula.add(remainder);
        i++;
        if (!closedOnOpeningLine) {
          while (i < lines.length &&
              !_stripMarkdownContainerPrefixes(lines[i])
                  .trim()
                  .contains(close)) {
            final formulaLine = _stripMarkdownContainerPrefixes(lines[i])
                .trim();
            if (formulaLine.isNotEmpty) formula.add(formulaLine);
            i++;
          }
          if (i < lines.length) {
            final end = _stripMarkdownContainerPrefixes(lines[i])
                .trim()
                .replaceAll(close, '')
                .trim();
            if (end.isNotEmpty) formula.add(end);
            i++;
          }
        }
        kind = 'Formula';
        needle = formula.join(' ');
      } else if (containerLine.startsWith(r'\begin{')) {
        final formula = <String>[];
        var source = '';
        while (i < lines.length) {
          final sourceLine = _stripMarkdownContainerPrefixes(lines[i]);
          final combined = source.isEmpty ? sourceLine : '$source\n$sourceLine';
          final closeEnd = _matchingEnvironmentClose(combined);
          if (closeEnd != null) {
            final lineStart = source.isEmpty ? 0 : source.length + 1;
            final lineEnd = (closeEnd - lineStart)
                .clamp(0, sourceLine.length)
                .toInt();
            formula.add(sourceLine.substring(0, lineEnd).trim());
            final suffix = sourceLine.substring(lineEnd).trim();
            if (suffix.isNotEmpty) lines.insert(i + 1, suffix);
            i++;
            break;
          }
          formula.add(sourceLine.trim());
          source = combined;
          i++;
        }
        kind = 'Formula';
        needle = formula.join(' ');
      } else if (RegExp(r'^(?:[-+*]|\d+[.)])\s+').hasMatch(containerLine)) {
        kind = 'Paragraph';
        needle = containerLine
            .replaceFirst(RegExp(r'^(?:[-+*]|\d+[.)])\s+'), '')
            .replaceFirst(RegExp(r'^(?:\[[xX ]\]|\([xX ]\))\s+'), '');
        i++;
      } else if (containerLine.contains('|') &&
          i + 1 < lines.length &&
          _stripMarkdownContainerPrefixes(lines[i + 1]).contains('|') &&
          RegExp(r'^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$')
              .hasMatch(_stripMarkdownContainerPrefixes(lines[i + 1]))) {
        final cells = containerLine
            .split('|')
            .map((cell) => cell.trim())
            .where(
              (cell) => cell.isNotEmpty && !RegExp(r'^:?-+:?$').hasMatch(cell),
            )
            .toList();
        kind = 'Table';
        tableIndex = tableOrdinal++;
        needle = cells.firstOrNull ?? '';
        display = cells.join(' · ');
        i++;
        while (i < lines.length &&
            _stripMarkdownContainerPrefixes(lines[i]).contains('|')) {
          i++;
        }
      } else {
        final block = <String>[];
        while (i < lines.length && lines[i].trim().isNotEmpty) {
          final candidate = lines[i].trim();
          final candidateContent = _stripMarkdownContainerPrefixes(candidate);
          final candidateAfterQuote = candidate.replaceFirst(
            RegExp(r'^(?:>\s*)+'),
            '',
          );
          if (block.isNotEmpty &&
              (RegExp(r'^#{1,6}\s+').hasMatch(candidateContent) ||
                  candidateContent.startsWith('```') ||
                  candidateContent.startsWith('|') ||
                  candidateContent.startsWith(r'\begin{') ||
                  hasRenderedIndentedCodeAt(i) ||
                  candidateContent.startsWith(r'$$') ||
                  candidateContent.startsWith(r'\[') ||
                  RegExp(r'^(?:[-+*]|\d+[.)])\s+')
                      .hasMatch(candidateAfterQuote)))
            break;
          block.add(
            _stripMarkdownContainerPrefixes(candidate)
                .replaceFirst(RegExp(r'^(?:\[[xX ]\]|\([xX ]\))\s+'), ''),
          );
          i++;
        }
        kind = 'Paragraph';
        needle = block.join(' ');
      }
      if (needle.isNotEmpty) {
        final matchGroup =
            kind == 'Table' || kind == 'Formula' || kind == 'Code'
            ? kind
            : 'Text';
        final normalizedText = matchGroup == 'Text'
            ? _normalizeJumpText(SourceProjection(needle).plain)
            : _plainJumpText(needle);
        final normalized = '$matchGroup:$normalizedText';
        final occurrence = occurrences[normalized] ?? 0;
        occurrences[normalized] = occurrence + 1;
        entries.add((
          label: display ?? _plainJumpText(needle),
          needle: needle,
          kind: kind,
          depth: entryDepth,
          occurrence: occurrence,
          tableIndex: tableIndex,
        ));
      }
    }
    return entries;
  }

  List<String> _markdownCodeSources(String markdown) {
    final code = <String>[];
    void visit(List<MdNode> nodes) {
      for (final node in nodes) {
        switch (node) {
          case MdCodeBlock(code: final source):
            code.add(source);
          case MdBlockQuote(:final children):
            visit(children);
          case MdUnorderedList(:final items):
            for (final item in items) {
              visit(item.children);
            }
          case MdOrderedList(:final items):
            for (final item in items) {
              visit(item.children);
            }
          case MdCheckbox(:final children):
            visit(children);
          case MdRadio(:final children):
            visit(children);
          default:
            break;
        }
      }
    }

    visit(Plusparse.parse(ChatMarkdown.prepareSource(markdown)).children);
    return code;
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

  String? _singleLineMathPrefix(String raw) {
    final line = raw.trim();
    int? end;
    if (line.startsWith(r'$$')) {
      final close = line.indexOf(r'$$', 2);
      if (close >= 2) end = close + 2;
    } else if (line.startsWith(r'\[')) {
      final close = line.indexOf(r'\]', 2);
      if (close >= 2) end = close + 2;
    } else if (line.startsWith(r'\begin{')) {
      end = _matchingEnvironmentClose(line);
    }
    if (end == null || line.substring(end).trim().isEmpty) return null;
    return line.substring(0, end).trimRight();
  }

  int? _matchingEnvironmentClose(String source) {
    final tokens = RegExp(r'\\(begin|end)\{([^}]+)\}').allMatches(source);
    final stack = <String>[];
    for (final token in tokens) {
      final environment = token.group(2)!;
      if (token.group(1) == 'begin') {
        stack.add(environment);
      } else if (stack.isNotEmpty && stack.last == environment) {
        stack.removeLast();
        if (stack.isEmpty) return token.end;
      }
    }
    return null;
  }

  IconData _jumpKindIcon(String kind) => switch (kind) {
    'Code' => Icons.code,
    'Table' => Icons.table_chart_outlined,
    'Formula' => Icons.functions,
    'Paragraph' => Icons.short_text,
    _ => Icons.title,
  };

  String _normalizeJumpText(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').trim();

  String _plainJumpText(String value) => _normalizeJumpText(
    value
        .replaceAll(RegExp(r'!?(\[([^\]]*)\])\([^)]*\)'), r'$2')
        .replaceAll(RegExp(r'`{1,3}'), '')
        .replaceAll(RegExp(r'\*{1,3}|_{1,3}|~~'), ''),
  );

  Future<bool> _jumpToMarkdownBlock(
    String messageId,
    _MarkdownJumpEntry entry, {
    bool messageAlreadyPositioned = false,
  }) async {
    final generation = _conversationLoadGeneration;
    final wasStreamingTarget = _streamingMsgId == messageId;
    void clearFailedMessageHighlight() {
      if (mounted && _jumpTargetMessageId == messageId) {
        setState(() => _jumpTargetMessageId = null);
      }
    }

    if ((!messageAlreadyPositioned && !await _jumpToChatMessage(messageId)) ||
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
    final paragraphNeedle = _normalizeJumpText(
      SourceProjection(entry.needle).plain,
    );
    final matches = paragraphCandidates
        .where(
          (paragraph) =>
              _normalizeJumpText(paragraph.text.toPlainText()) ==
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
        : (entry.occurrence < matches.length
              ? matches[entry.occurrence]
              : null);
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
    await _chatScrollController.position.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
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
      setState(() => _jumpTargetBlockRect = rect);
      _jumpBlockClearTimer?.cancel();
      _jumpBlockClearTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted && _jumpTargetBlockRect == rect) {
          setState(() => _jumpTargetBlockRect = null);
        }
      });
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

  Future<bool> _jumpToChatMessage(String messageId) async {
    final generation = _conversationLoadGeneration;
    final targetConversationId = ref.read(activeConversationIdProvider);
    bool isCurrentTarget() =>
        mounted &&
        generation == _conversationLoadGeneration &&
        ref.read(activeConversationIdProvider) == targetConversationId;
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
    _autoScrollEnabled = false;
    _pendingContentGrowthFollow = false;
    setState(() => _jumpTargetMessageId = messageId);
    void clearFailedTarget() {
      if (mounted && _jumpTargetMessageId == messageId) {
        setState(() => _jumpTargetMessageId = null);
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
        await Scrollable.ensureVisible(
          target,
          alignment: .25,
          duration: const Duration(milliseconds: 220),
        );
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
              alignment: .25,
              duration: const Duration(milliseconds: 220),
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
            await Scrollable.ensureVisible(
              loadedTarget,
              alignment: .25,
              duration: const Duration(milliseconds: 220),
            );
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
  /// fling's ballistic phase and every programmatic scroll (animateTo /
  /// jumpTo — the chat library's own keyboard handling, this page's
  /// keyboard-follow scroll) carry null and are ignored. [_userIsDragging]
  /// (instant, for the content-growth follow) stays true until the scroll
  /// ends.
  bool _onChatScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _userIsDragging = true;
        // A drag takes control away from a content-growth follow that was
        // waiting for a programmatic animation to settle.
        _pendingContentGrowthFollow = false;
      } else {
        _userIsDragging = false;
      }
    } else if (notification is ScrollEndNotification) {
      _userIsDragging = false;
    } else if (notification is UserScrollNotification) {
      if (notification.depth == 0 &&
          notification.direction == ScrollDirection.forward &&
          _streamingMsgId != null) {
        _keptOpenTurnId = _streamingMsgId;
      }
      if (notification.direction != ScrollDirection.idle) {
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
      setState(() => _jumpTargetBlockRect = null);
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

  /// Top bar with title, temporary-conversation toggle and search toggle.
  Widget _buildTopBar({
    required bool wide,
    required String title,
    Conversation? conversation,
    required bool showAssistant,
    Assistant? assistant,
  }) {
    final cs = Theme.of(context).colorScheme;
    final statusText = conversation == null
        ? ''
        : _contextStatusText(conversation.id);
    double headerWidth = 0;
    bool wideTitleFits(double width) {
      if (!wide || _isSearching) return false;
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      double measure(String text, TextStyle style) {
        if (text.isEmpty) return 0;
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        return painter.width;
      }

      final titleStyle = Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600);
      final assistantStyle = Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: cs.onSurfaceVariant);
      final statusStyle = const TextStyle(
        fontSize: 11,
        fontFamily: 'monospace',
      );
      final requiredWidth = <double>[
        measure(title, titleStyle ?? const TextStyle()),
        if (showAssistant && assistant != null)
          measure(
            '${assistant.emoji} ${assistant.name}',
            assistantStyle ?? const TextStyle(),
          ),
        if (conversation != null) measure(statusText, statusStyle),
      ].reduce((a, b) => a > b ? a : b);
      return width - (193 * 2) - 12 >= requiredWidth + 40;
    }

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
          onTap: () => revealTitle(anchor),
          onLongPress: () => setState(() => _developerMode = !_developerMode),
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                ConstrainedText(
                  '${assistant.emoji} ${assistant.name}',
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              if (wide && conversation != null)
                ConstrainedText(
                  statusText,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ).copyWith(color: cs.onSurfaceVariant),
                ),
            ],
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
      onPressed: () => _showChatJumpPanel(wide: wide),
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
          if (back)
            IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: l.actionBack,
              onPressed: () => Navigator.pop(context),
            ),
          if (wide)
            Semantics(
              expanded: _railVisible,
              child: IconButton(
                key: const ValueKey('chat-toggle-rail'),
                icon: const Icon(CupertinoIcons.person_crop_circle),
                isSelected: _railVisible,
                tooltip: l.chatAssistants,
                onPressed: () => setState(() => _railVisible = !_railVisible),
              ),
            ),
          IconButton(
            isSelected: wide ? _topicsVisible : null,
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
    final right = Builder(
      builder: (_) {
        final showWideSearch = wideTitleFits(headerWidth);
        return pill(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showWideSearch)
                IconButton(
                  key: const ValueKey('chat-wide-search'),
                  tooltip: l.chatSearchMessages,
                  icon: const Icon(Icons.search),
                  onPressed: () => setState(() {
                    _isSearching = true;
                    _searchMode = SearchMode.current;
                  }),
                ),
              IconButton(
                key: const ValueKey('chat-temporary-toggle'),
                isSelected: isTemporary,
                icon: temporaryIcon,
                tooltip: isTemporary
                    ? l.conversationKeep
                    : l.conversationTemporary,
                onPressed: conversation == null ? null : toggleTemporary,
              ),
              if (conversation == null)
                PopupMenuButton<String>(
                  key: const ValueKey('chat-more'),
                  tooltip: l.assistantMoreActions,
                  iconColor: cs.primary,
                  icon: const Icon(Icons.more_horiz),
                  onSelected: (action) {
                    if (action == 'new') {
                      _newTopic(assistant);
                    } else if (action == 'search') {
                      setState(() {
                        _isSearching = true;
                        _searchMode = SearchMode.current;
                      });
                    }
                  },
                  itemBuilder: (_) => [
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
                        onPressed: () =>
                            _confirmDeleteConversation(conversation),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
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
        child: LayoutBuilder(
          builder: (context, constraints) {
            headerWidth = constraints.maxWidth;
            final side = wide
                ? 193.0
                : back
                ? 145.0
                : 97.0;
            final stacked = constraints.maxWidth < side * 2 + 76;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (stacked) ...[
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [left, right],
                  ),
                  titleWidget,
                ] else
                  Row(
                    children: [
                      SizedBox(
                        width: side,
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
                        width: side,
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
            );
          },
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
    final index = _history.indexWhere((m) => m.id == message.id);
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
  const ChatJumpSummary(this.text, {super.key, this.maxLines = 2});

  final String text;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || constraints.maxWidth <= 0) {
          return Text(
            text,
            maxLines: maxLines,
            softWrap: true,
            overflow: TextOverflow.clip,
          );
        }
        final direction = Directionality.of(context);
        final defaultStyle = DefaultTextStyle.of(context);
        var textStyle = defaultStyle.style;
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
