import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/conversation_provider.dart';
import '../services/attachment_storage.dart';
import '../widgets/temporary_countdown_capsule.dart';
import '../widgets/temporary_conversation_dialog.dart';
import 'conversations_shared.dart';

import '../widgets/constrained_text.dart';

class ConversationsPage extends ConsumerStatefulWidget {
  const ConversationsPage({super.key});

  @override
  ConsumerState<ConversationsPage> createState() => _ConversationsPageState();
}

class _ConversationsPageState extends ConsumerState<ConversationsPage> {
  bool _showSearch = false;
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<Conversation>? _searchConversations;
  bool _searchFailed = false;
  Timer? _searchDebounce;
  int _searchGeneration = 0;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    final query = value.trim().toLowerCase();
    final generation = ++_searchGeneration;
    _searchDebounce?.cancel();
    setState(() {
      _searchQuery = query;
      _searchConversations = null;
      _searchFailed = false;
    });
    if (query.isEmpty) return;
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_loadSearchConversations(query, generation));
    });
  }

  Future<void> _loadSearchConversations(String query, int generation) async {
    try {
      final results = await ref
          .read(conversationsProvider.notifier)
          .loadConversationsForSearch();
      if (!mounted ||
          generation != _searchGeneration ||
          _searchController.text.trim().toLowerCase() != query) {
        return;
      }
      setState(() => _searchConversations = results);
    } catch (_) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _searchFailed = true);
    }
  }

  String _formatDate(DateTime date) {
    // Show detailed date format: yyyy-MM-dd HH:mm
    final y = date.year.toString();
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    final h = date.hour.toString().padLeft(2, '0');
    final min = date.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }

  /// Sorts conversations: pinned items first, then preserves the original list
  /// order for non-pinned items. This ensures:
  ///   - Clicking a conversation does NOT auto-move it to the top
  ///   - User drag-reorder is preserved
  ///   - New conversations (prepended by createConversation) stay at top
  ///
  /// 用稳定的分区实现而非 `sort + return 0`：Dart 的 List.sort 在元素
  /// 超过 33 个时使用不稳定快排，会任意重排等键元素（对话多时顺序
  /// "自动乱掉"的根源）。
  List<Conversation> _sortedConversations(List<Conversation> conversations) {
    return pinnedFirstStable(conversations);
  }

  List<Conversation> _filteredConversations(List<Conversation> conversations) {
    final query = _searchController.text.trim().toLowerCase();
    _searchQuery = query;
    var result = _sortedConversations(conversations);
    if (query.isNotEmpty) {
      // Search both conversation titles AND message content
      final searchById = {
        for (final conversation
            in _searchConversations ?? const <Conversation>[])
          conversation.id: conversation,
      };
      result = result.where((c) {
        // Check title match
        final displayTitle = c.title.isEmpty
            ? AppLocalizations.of(context)!.conversationNew
            : c.title;
        if (displayTitle.toLowerCase().contains(query)) return true;
        // Check message content match
        if (countMessageMatches(searchById[c.id] ?? c, query) > 0) return true;
        return false;
      }).toList();
    }
    return result;
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedIds.clear();
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _selectionMode = false;
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<List<String>> _cleanupConversationFiles(
    List<Conversation> conversations, {
    required ConversationsNotifier notifier,
    required List<Conversation> fallbackCurrentConversations,
    Set<String> retainedPaths = const {},
  }) async {
    final attachmentPaths = conversations
        .expand(_conversationAttachmentPaths)
        .toSet()
        .where(
          (path) => !AttachmentStorage.deletionIdentities(path)
              .any(retainedPaths.contains),
        )
        .toList();
    final failedPaths = <String>{};
    try {
      await AttachmentStorage.deleteFilesWithRollback(
        attachmentPaths,
        onCleanupFailure: failedPaths.add,
        shouldDelete: (path) {
          final currentConversations = notifier.mounted
              ? notifier.currentConversations
              : fallbackCurrentConversations;
          final currentRetainedPaths = currentConversations
              .expand(_conversationAttachmentPaths)
              .expand(AttachmentStorage.deletionIdentities)
              .toSet();
          return !AttachmentStorage.deletionIdentities(path)
              .any(currentRetainedPaths.contains);
        },
      );
    } catch (_) {
      if (failedPaths.isEmpty) {
        final currentConversations = notifier.mounted
            ? notifier.currentConversations
            : fallbackCurrentConversations;
        final currentRetainedPaths = currentConversations
            .expand(_conversationAttachmentPaths)
            .expand(AttachmentStorage.deletionIdentities)
            .toSet();
        failedPaths.addAll(
          attachmentPaths.where(
            (path) => !AttachmentStorage.deletionIdentities(path)
                .any(currentRetainedPaths.contains),
          ),
        );
      }
    }
    if (failedPaths.isNotEmpty) return failedPaths.toList();
    for (final conversation in conversations) {
      try {
        await AttachmentStorage.deleteConversationCompressedImages(
          conversation.id,
        );
      } catch (_) {
        // 非关键清理
      }
    }
    return failedPaths.toList();
  }

  Future<void> _batchDelete() async {
    if (_selectedIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.conversationDeleteTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          AppLocalizations.of(context)!
              .conversationDeleteMany(_selectedIds.length),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionDelete,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final notifier = ref.read(conversationsProvider.notifier);
    final convs = notifier.currentConversations;
    final selectedIds = Set<String>.from(_selectedIds);
    final fallbackCurrentConversations = convs
        .where((conversation) => !selectedIds.contains(conversation.id))
        .toList();
    final activeConversationId = ref.read(activeConversationIdProvider);
    final persistedPaths =
        await notifier.retainedAttachmentPaths(fallbackCurrentConversations);
    if (persistedPaths == null) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  l10n.fileManagerDeleteFailed(l10n.textStorageReadFailed))),
        );
      }
      return;
    }
    final deleted =
        await notifier.batchDelete(selectedIds.toList(), cleanupFiles: false);
    if (deleted) {
      final deletedConversations =
          convs.where((conv) => selectedIds.contains(conv.id)).toList();
      final currentConversations = notifier.mounted
          ? notifier.currentConversations
          : fallbackCurrentConversations;
      final retainedPaths = {
        ...persistedPaths,
        ...currentConversations.expand(_conversationAttachmentPaths),
      }.expand(AttachmentStorage.deletionIdentities).toSet();
      final failedPaths = await _cleanupConversationFiles(
        deletedConversations,
        notifier: notifier,
        fallbackCurrentConversations: fallbackCurrentConversations,
        retainedPaths: retainedPaths,
      );
      if (failedPaths.isNotEmpty) {
        await notifier.restoreDeletedConversations(
          deletedConversations,
          originalOrder: convs,
          previousActiveConversationId: activeConversationId,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerBatchDeleteFailed(failedPaths.join(', ')),
              ),
            ),
          );
        }
      }
    }
    if (mounted) {
      setState(() {
        _selectedIds.clear();
        _selectionMode = false;
      });
    }
  }

  void _deleteConversation(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.conversationDeleteTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(AppLocalizations.of(context)!.conversationDeleteOne),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionDelete,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final convs = ref.read(conversationsProvider);
    final conv = convs.where((c) => c.id == id).firstOrNull;
    if (conv == null) return;
    final notifier = ref.read(conversationsProvider.notifier);
    final fallbackCurrentConversations =
        convs.where((conversation) => conversation.id != id).toList();
    final activeConversationId = ref.read(activeConversationIdProvider);
    final persistedPaths =
        await notifier.retainedAttachmentPaths(fallbackCurrentConversations);
    if (persistedPaths == null) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  l10n.fileManagerDeleteFailed(l10n.textStorageReadFailed))),
        );
      }
      return;
    }
    final deleted = await notifier.deleteConversation(id, cleanupFiles: false);
    if (deleted) {
      final currentConversations = notifier.mounted
          ? notifier.currentConversations
          : fallbackCurrentConversations;
      final retainedPaths = {
        ...persistedPaths,
        ...currentConversations.expand(_conversationAttachmentPaths),
      }.expand(AttachmentStorage.deletionIdentities).toSet();
      final failedPaths = await _cleanupConversationFiles(
        [conv],
        notifier: notifier,
        fallbackCurrentConversations: fallbackCurrentConversations,
        retainedPaths: retainedPaths,
      );
      if (failedPaths.isNotEmpty) {
        await notifier.restoreDeletedConversations(
          [conv],
          originalOrder: convs,
          previousActiveConversationId: activeConversationId,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerDeleteFailed(failedPaths.join(', ')),
              ),
            ),
          );
        }
      }
    }
  }

  Iterable<String> _conversationAttachmentPaths(Conversation conversation) => [
        ...conversation.messages.expand(
          (message) => message.attachments.map(
            (attachment) => attachment.storagePath,
          ),
        ),
        ...conversation.draftAttachments.map(
          (attachment) => attachment.storagePath,
        ),
      ];

  void _renameConversation(String id, String currentTitle) {
    final controller = TextEditingController(text: currentTitle);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.conversationRename,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: AppLocalizations.of(context)!.conversationRenameHint,
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              ref
                  .read(conversationsProvider.notifier)
                  .renameConversation(id, value.trim());
            }
            controller.dispose();
            Navigator.of(ctx).pop();
          },
        ),
        actions: [
          TextButton(
            onPressed: () {
              controller.dispose();
              Navigator.of(ctx).pop();
            },
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) {
                ref
                    .read(conversationsProvider.notifier)
                    .renameConversation(id, value);
              }
              controller.dispose();
              Navigator.of(ctx).pop();
            },
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionConfirm,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  void _navigateToConversation(Conversation conv, String? activeId) {
    if (conv.id != activeId) {
      ref.read(conversationsProvider.notifier).selectConversation(conv.id);
    }
    // Pass the current search query back so the chat page can activate search
    final query = _searchQuery.isNotEmpty ? _searchQuery : null;
    Navigator.of(context).pop(query);
  }

  Widget _buildEmptyState(ColorScheme cs) {
    final query = _searchController.text.trim();
    return Center(
      child: Text(
        query.isNotEmpty
            ? AppLocalizations.of(context)!.conversationNoMatches
            : AppLocalizations.of(context)!.conversationEmpty,
        style: TextStyle(color: cs.onSurfaceVariant),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final conversations = ref.watch(conversationsProvider);
    final activeId = ref.watch(activeConversationIdProvider);
    final filtered = _filteredConversations(conversations);

    return Scaffold(
      appBar: _showSearch
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  _searchGeneration++;
                  _searchDebounce?.cancel();
                  setState(() {
                    _showSearch = false;
                    _searchQuery = '';
                    _searchConversations = null;
                    _searchFailed = false;
                    _searchController.clear();
                  });
                },
              ),
              title: TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText:
                      AppLocalizations.of(context)!.conversationSearchHint,
                  border: InputBorder.none,
                  hintStyle: TextStyle(color: cs.onSurfaceVariant),
                ),
                onChanged: _onSearchChanged,
              ),
            )
          : AppBar(
              title: ConstrainedText(
                _selectionMode
                    ? AppLocalizations.of(context)!
                        .conversationSelected(_selectedIds.length)
                    : AppLocalizations.of(context)!.conversationsTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (!_selectionMode)
                  IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: AppLocalizations.of(context)!.conversationSearch,
                    onPressed: () => setState(() => _showSearch = true),
                  ),
                if (!_selectionMode)
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: AppLocalizations.of(context)!.conversationNew,
                    onPressed: () {
                      ref
                          .read(conversationsProvider.notifier)
                          .createConversation();
                      Navigator.of(context).pop();
                    },
                  ),
                if (_selectionMode)
                  IconButton(
                    icon: const Icon(Icons.delete),
                    tooltip: AppLocalizations.of(context)!
                        .conversationDeleteSelected,
                    onPressed: _selectedIds.isNotEmpty ? _batchDelete : null,
                  ),
                IconButton(
                  icon: Icon(_selectionMode ? Icons.close : Icons.checklist),
                  tooltip: _selectionMode
                      ? AppLocalizations.of(context)!.actionUnselect
                      : AppLocalizations.of(context)!.actionSelect,
                  onPressed: _toggleSelectionMode,
                ),
              ],
            ),
      body: filtered.isEmpty &&
              _searchController.text.trim().isNotEmpty &&
              _searchConversations == null &&
              !_searchFailed
          ? const Center(child: CircularProgressIndicator())
          : filtered.isEmpty && _searchFailed
              ? Center(
                  child: Text('搜索失败，请稍后重试', style: TextStyle(color: cs.error)),
                )
              : filtered.isEmpty
                  ? _buildEmptyState(cs)
                  : _searchController.text.trim().isNotEmpty
                      ? ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: filtered.length + (_searchFailed ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (_searchFailed && index == 0) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '搜索失败，部分消息结果可能未显示',
                                  style: TextStyle(color: cs.error),
                                ),
                              );
                            }
                            final conv =
                                filtered[index - (_searchFailed ? 1 : 0)];
                            final isActive = conv.id == activeId;
                            return _buildConversationItem(
                              conv,
                              isActive,
                              cs,
                              index,
                              activeId,
                            );
                          },
                        )
                      : ReorderableListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: filtered.length,
                          buildDefaultDragHandles: false,
                          onReorderItem: (oldIndex, newIndex) {
                            // onReorderItem 的 newIndex 已是移除 oldIndex 项之后
                            // 调整过的索引（框架保证），直接按显示位置映射回存储
                            // 位置即可（存储与显示同为"置顶在前"的稳定顺序）。
                            final convs = ref.read(conversationsProvider);
                            final item = filtered[oldIndex];
                            final realOld =
                                convs.indexWhere((c) => c.id == item.id);
                            final target = filtered[newIndex];
                            final realNew =
                                convs.indexWhere((c) => c.id == target.id);
                            if (realOld >= 0 && realNew >= 0) {
                              ref
                                  .read(conversationsProvider.notifier)
                                  .reorderConversation(realOld, realNew);
                            }
                          },
                          proxyDecorator: (child, index, animation) => Material(
                            elevation: 2,
                            color: cs.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(8),
                            child: child,
                          ),
                          itemBuilder: (context, index) {
                            final conv = filtered[index];
                            final isActive = conv.id == activeId;
                            return _buildConversationItem(
                              conv,
                              isActive,
                              cs,
                              index,
                              activeId,
                            );
                          },
                        ),
      floatingActionButton: _selectionMode && _selectedIds.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: _batchDelete,
              backgroundColor: cs.error,
              foregroundColor: cs.onError,
              icon: const Icon(Icons.delete),
              label: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (MediaQuery.sizeOf(context).width - 120)
                      .clamp(0.0, double.infinity)
                      .toDouble(),
                ),
                child: ConstrainedText(
                  AppLocalizations.of(context)!
                      .conversationDeleteCount(_selectedIds.length),
                  style: Theme.of(context).textTheme.labelLarge,
                  maxLines: 1,
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildConversationItem(
    Conversation conv,
    bool isActive,
    ColorScheme cs,
    int index,
    String? activeId,
  ) {
    return ListTile(
      key: ValueKey('tile_${conv.id}'),
      selected: isActive,
      selectedTileColor: cs.primaryContainer.withValues(alpha: 0.3),
      leading: _selectionMode
          ? Checkbox(
              value: _selectedIds.contains(conv.id),
              onChanged: (_) => _toggleSelection(conv.id),
            )
          : conv.isTemporary
              // 临时对话：左侧图标换成"虚线气泡 + 打勾"（纯指示，
              // 不是按钮；拖拽把手让位于该图标）。
              ? Icon(Icons.mark_chat_read_outlined, color: cs.primary)
              : ReorderableDragStartListener(
                  index: index,
                  child: Icon(Icons.drag_handle, color: cs.onSurfaceVariant),
                ),
      title: LayoutBuilder(
        builder: (context, constraints) {
          final expiresAt = conv.temporaryExpiresAt;
          final hasCountdown = conv.isTemporary && expiresAt != null;
          final countdown = hasCountdown
              ? TemporaryCountdownCapsule(
                  expiresAt: expiresAt,
                  pausedRemainingMilliseconds:
                      conv.temporaryPausedRemainingMilliseconds,
                )
              : null;
          final countdownText = conv.temporaryPausedRemainingMilliseconds ==
                  null
              ? formatTemporaryCountdown(
                  expiresAt?.difference(DateTime.now()) ?? Duration.zero,
                )
              : formatTemporaryCountdown(
                  Duration(
                    milliseconds: conv.temporaryPausedRemainingMilliseconds!,
                  ),
                );
          final stackCountdown = hasCountdown &&
              TemporaryCountdownCapsule.measuredWidth(context, countdownText) +
                      48 >
                  constraints.maxWidth;
          final titleRow = Row(
            children: [
              if (conv.isPinned)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(Icons.push_pin, size: 14, color: cs.primary),
                ),
              if (countdown != null && !stackCountdown) countdown,
              Expanded(
                child: ConstrainedText(
                  conv.title.isEmpty
                      ? AppLocalizations.of(context)!.conversationNew
                      : conv.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
                    color: cs.onSurface,
                  ),
                ),
              ),
              // Match count badge when searching globally
              if (_searchQuery.isNotEmpty) _buildMatchBadge(conv, cs),
            ],
          );

          return hasCountdown
              ? ResponsiveTemporaryCountdownHeader(
                  row: titleRow,
                  countdown: stackCountdown
                      ? SizedBox(
                          width: constraints.maxWidth,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              alignment: Alignment.centerLeft,
                              fit: BoxFit.scaleDown,
                              child: countdown!,
                            ),
                          ),
                        )
                      : countdown!,
                  stackCountdown: stackCountdown,
                )
              : titleRow;
        },
      ),
      subtitle: Text(
        _formatDate(conv.updatedAt),
        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
      ),
      trailing: _selectionMode
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(
                    conv.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                    size: 18,
                    color: conv.isPinned
                        ? cs.primary
                        : cs.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                  tooltip: conv.isPinned
                      ? AppLocalizations.of(context)!.conversationUnpin
                      : AppLocalizations.of(context)!.conversationPin,
                  onPressed: () {
                    ref.read(conversationsProvider.notifier).togglePin(conv.id);
                  },
                ),
                PopupMenuButton<String>(
                  icon: Icon(
                    Icons.more_vert,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                  onSelected: (value) async {
                    switch (value) {
                      case 'rename':
                        _renameConversation(conv.id, conv.title);
                        break;
                      case 'auto_rename':
                        ref
                            .read(conversationsProvider.notifier)
                            .autoRenameConversation(conv.id);
                        break;
                      case 'toggle_temporary':
                        if (conv.isTemporary ||
                            await showTemporaryConversationEnableDialog(
                              context,
                            )) {
                          if (!mounted) return;
                          ref
                              .read(conversationsProvider.notifier)
                              .toggleTemporary(conv.id);
                        }
                        break;
                      case 'pin':
                        ref
                            .read(conversationsProvider.notifier)
                            .togglePin(conv.id);
                        break;
                      case 'delete':
                        _deleteConversation(conv.id);
                        break;
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'rename',
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.actionRename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'auto_rename',
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.conversationAutoRename,
                        style: TextStyle(color: cs.onSurface),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'toggle_temporary',
                      child: ConstrainedText(
                        conv.isTemporary
                            ? AppLocalizations.of(context)!.conversationKeep
                            : AppLocalizations.of(context)!
                                .conversationSetTemporary,
                        style: TextStyle(color: cs.onSurface),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'pin',
                      child: ConstrainedText(
                        conv.isPinned
                            ? AppLocalizations.of(context)!.conversationUnpin
                            : AppLocalizations.of(context)!.conversationPin,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.actionDelete,
                        style: TextStyle(color: cs.error),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
      onTap: () {
        if (_selectionMode) {
          _toggleSelection(conv.id);
        } else {
          _navigateToConversation(conv, activeId);
        }
      },
      onLongPress: () {
        if (!_selectionMode) {
          _toggleSelectionMode();
          _selectedIds.add(conv.id);
        }
      },
    );
  }

  Widget _buildMatchBadge(Conversation conv, ColorScheme cs) {
    final source = _searchConversations
            ?.where((conversation) => conversation.id == conv.id)
            .firstOrNull ??
        conv;
    final matchCount = countMessageMatches(source, _searchQuery);
    if (matchCount == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '$matchCount',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: cs.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
