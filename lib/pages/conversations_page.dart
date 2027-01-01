import 'package:flutter/material.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../l10n/app_localizations.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/widgets/island_feedback.dart';
import '../widgets/notification_ball_avoidance.dart';

import '../providers/conversation_provider.dart';
import '../providers/temporary_conversation_settings_provider.dart';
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
  final TextEditingController _renameController = TextEditingController();
  final _searchHintStates = WidgetStatesController();
  final _renameHintStates = WidgetStatesController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    _renameController.dispose();
    _searchHintStates.dispose();
    _renameHintStates.dispose();
    super.dispose();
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
      result = result.where((c) {
        // Check title match
        final displayTitle = c.title.isEmpty
            ? AppLocalizations.of(context)!.conversationNew
            : c.title;
        if (displayTitle.toLowerCase().contains(query)) return true;
        // Check message content match
        if (countMessageMatches(c, query) > 0) return true;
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
    final deleted = await notifier.batchDelete(selectedIds.toList());
    if (deleted) {
      final deletedConversations =
          convs.where((conv) => selectedIds.contains(conv.id)).toList();
      final currentConversations = notifier.mounted
          ? notifier.currentConversations
          : fallbackCurrentConversations;
      final retainedPaths = currentConversations
          .expand(_conversationAttachmentPaths)
          .expand(AttachmentStorage.deletionIdentities)
          .toSet();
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
          StroomFeedback.show(context,
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerBatchDeleteFailed(failedPaths.join(', ')),
              ),
              kind: IslandFeedbackKind.error);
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
    final deleted = await notifier.deleteConversation(id);
    if (deleted) {
      final currentConversations = notifier.mounted
          ? notifier.currentConversations
          : fallbackCurrentConversations;
      final retainedPaths = currentConversations
          .expand(_conversationAttachmentPaths)
          .expand(AttachmentStorage.deletionIdentities)
          .toSet();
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
          StroomFeedback.show(context,
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerDeleteFailed(failedPaths.join(', ')),
              ),
              kind: IslandFeedbackKind.error);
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
    _renameController.text = currentTitle;
    showDialog(
      context: context,
      builder: (_) => _ConversationRenameDialog(
        controller: _renameController,
        hintStates: _renameHintStates,
        onRename: (value) => ref
            .read(conversationsProvider.notifier)
            .renameConversation(id, value),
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
                  setState(() {
                    _showSearch = false;
                    _searchController.clear();
                  });
                },
              ),
              title: TextField(
                controller: _searchController,
                statesController: _searchHintStates,
                autofocus: true,
                decoration: InputDecoration(
                  hint: ConstrainedInputHint(
                    AppLocalizations.of(context)!.conversationSearchHint,
                    statesController: _searchHintStates,
                    hintStyle: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  border: InputBorder.none,
                ),
                onChanged: (value) => setState(() {}),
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
      body: filtered.isEmpty
          ? _buildEmptyState(cs)
          : _searchController.text.trim().isNotEmpty
              ? ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: filtered.length,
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
                    final realOld = convs.indexWhere((c) => c.id == item.id);
                    final target = filtered[newIndex];
                    final realNew = convs.indexWhere((c) => c.id == target.id);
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
          ? NotificationAvoidanceObstacle(
              child: FloatingActionButton.extended(
                onPressed: _batchDelete,
                backgroundColor: cs.error,
                foregroundColor: cs.onError,
                icon: const Icon(Icons.delete),
                label: ConstrainedBox(
                  constraints: BoxConstraints(
                    // Leave room for the FAB's 32 dp outer inset, 32 dp label
                    // padding, icon, and icon-label gap.
                    maxWidth: (MediaQuery.sizeOf(context).width - 100)
                        .clamp(0.0, double.infinity)
                        .toDouble(),
                  ),
                  child: ConstrainedText(
                    AppLocalizations.of(context)!
                        .conversationDeleteCount(_selectedIds.length),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                  ),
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
    final temporaryDuration = conv.isTemporary
        ? ref.watch(temporaryConversationDurationProvider)
        : null;
    final leading = _selectionMode
        ? Checkbox(
            value: _selectedIds.contains(conv.id),
            onChanged: (_) => _toggleSelection(conv.id),
          )
        : conv.isTemporary
            ? Icon(Icons.mark_chat_read_outlined, color: cs.primary)
            : ReorderableDragStartListener(
                index: index,
                child: Icon(Icons.drag_handle, color: cs.onSurfaceVariant),
              );
    final trailing = _selectionMode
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
          );
    final countdownText = conv.temporaryPausedRemainingMilliseconds == null
        ? formatTemporaryCountdown(
            conv.temporaryExpiresAt?.difference(DateTime.now()) ??
                temporaryDuration ?? Duration.zero,
          )
        : formatTemporaryCountdown(
            Duration(milliseconds: conv.temporaryPausedRemainingMilliseconds!),
          );
    return LayoutBuilder(
      key: ValueKey('tile_${conv.id}'),
      builder: (context, constraints) {
        final leadingWidth = _selectionMode ? 48.0 : 40.0;
        final trailingWidth = trailing == null ? 0.0 : 96.0;
        final inlineWidth = constraints.maxWidth -
            32 -
            leadingWidth -
            16 -
            (trailing == null ? 0 : trailingWidth + 16);
        final stackCountdown = conv.isTemporary &&
            TemporaryCountdownCapsule.measuredWidth(context, countdownText) +
                    48 >
                inlineWidth;

        Widget conversationTitle({bool includeCountdown = true}) => Row(
              children: [
                if (conv.isPinned)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(Icons.push_pin, size: 14, color: cs.primary),
                  ),
                if (includeCountdown &&
                    conv.isTemporary)
                  TemporaryCountdownCapsule(
                    expiresAt: conv.temporaryExpiresAt,
                    staticRemaining: conv.temporaryExpiresAt == null
                        ? temporaryDuration ?? Duration.zero
                        : null,
                    pausedRemainingMilliseconds:
                        conv.temporaryPausedRemainingMilliseconds,
                  ),
                Expanded(
                  child: ConstrainedText(
                    conv.title.isEmpty
                        ? AppLocalizations.of(context)!.conversationNew
                        : conv.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          isActive ? FontWeight.w600 : FontWeight.normal,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                if (_searchQuery.isNotEmpty) _buildMatchBadge(conv, cs),
              ],
            );

        final subtitle = Text(
          _formatDate(conv.updatedAt),
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        );
        return ListTile(
          selected: isActive,
          selectedTileColor: cs.primaryContainer.withValues(alpha: 0.3),
          leading: stackCountdown ? null : leading,
          title: stackCountdown
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        leading,
                        Expanded(
                            child: conversationTitle(includeCountdown: false)),
                        if (trailing case final Widget trailingWidget)
                          trailingWidget,
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (conv.isTemporary)
                      TemporaryCountdownCapsule(
                        expiresAt: conv.temporaryExpiresAt,
                        staticRemaining: conv.temporaryExpiresAt == null
                            ? temporaryDuration ?? Duration.zero
                            : null,
                        pausedRemainingMilliseconds:
                            conv.temporaryPausedRemainingMilliseconds,
                      ),
                  ],
                )
              : conversationTitle(),
          subtitle: subtitle,
          trailing: stackCountdown ? null : trailing,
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
      },
    );
  }

  Widget _buildMatchBadge(Conversation conv, ColorScheme cs) {
    final matchCount = countMessageMatches(conv, _searchQuery);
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

class _ConversationRenameDialog extends StatelessWidget {
  const _ConversationRenameDialog({
    required this.controller,
    required this.hintStates,
    required this.onRename,
  });

  final TextEditingController controller;
  final WidgetStatesController hintStates;
  final ValueChanged<String> onRename;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    void submit(String value) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) onRename(trimmed);
      Navigator.of(context).pop();
    }

    return AlertDialog(
      title: ConstrainedText(
        l10n.conversationRename,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: TextField(
        controller: controller,
        statesController: hintStates,
        autofocus: true,
        decoration: InputDecoration(
          hint: ConstrainedInputHint(
            l10n.conversationRenameHint,
            statesController: hintStates,
          ),
          border: OutlineInputBorder(),
        ),
        onSubmitted: submit,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: ConstrainedText(
            l10n.actionCancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: () => submit(controller.text),
          child: ConstrainedText(
            l10n.actionConfirm,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
