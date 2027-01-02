import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:stroom/widgets/island_feedback.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../pages/assistant_selection_page.dart';
import '../models/assistant.dart';
import '../providers/assistant_provider.dart';
import '../providers/conversation_provider.dart';
import '../providers/chat_stream_provider.dart';
import '../providers/chat_manager_provider.dart';
import '../providers/provider_config.dart';
import '../services/assistant_catalog_service.dart';
import '../services/assistant_prompt_safety_review.dart';
import '../services/assistant_update_service.dart';
import '../widgets/llm/assistant_avatar.dart';
import '../widgets/search_panel.dart';
import '../widgets/topic_item.dart';
import '../services/attachment_storage.dart';

import '../widgets/constrained_text.dart';

/// Merged page: after selecting an assistant, choose or create a conversation.
/// Features: card-based UI, selection mode, pin, rename, reorder, search panel.
class TopicSelectionPage extends ConsumerStatefulWidget {
  const TopicSelectionPage({super.key, this.returnToChat = false});

  final bool returnToChat;

  @override
  ConsumerState<TopicSelectionPage> createState() => _TopicSelectionPageState();
}

/// Shared by the chat shell and standalone topic selection. Keep pending
/// prompt review, remote update policy and safety checks on both paths.
class AssistantEntryUpdate {
  AssistantEntryUpdate(this.context, this.ref,
      {this.stillSelected, this.onDeferred});
  final VoidCallback? onDeferred;
  final BuildContext context;
  final WidgetRef ref;
  final bool Function()? stillSelected;
  bool get mounted => context.mounted && (stillSelected?.call() ?? true);

  // The provider replaces immutable assistant records on every edit. Only
  // apply the prompt and version reviewed for the exact original record.
  bool _unchanged(Assistant assistant) =>
      mounted &&
      ref.read(assistantProvider).any((item) => identical(item, assistant));

  Future<void> check(Assistant assistant, {bool manual = false}) async {
    try {
      if (!AssistantUpdateService.shouldCheckOnOpen(assistant,
          manual: manual)) {
        return;
      }
      if (assistant.pendingOfficialPrompt != null &&
          assistant.pendingOfficialVersion != null) {
        final isZh = Localizations.localeOf(context).languageCode == 'zh';
        final pendingSkills = assistant.pendingOfficialSkills;
        final pendingSkillsChanged = pendingSkills != null &&
            AssistantUpdateService.skillsChanged(
                assistant.skills, pendingSkills);
        final applyPending = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(isZh ? '官方助手有更新' : 'Official assistant update'),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    assistant.remoteSecurityReview
                        ? (isZh
                            ? '来源版本 ${assistant.pendingOfficialVersion} 需要安全审查。请审阅提示词差异并通过安全审查后再更新。'
                            : 'The bundled version ${assistant.pendingOfficialVersion} requires a safety review. Review the prompt diff and pass the safety review before updating.')
                        : (isZh
                            ? '旧版本缺少可验证的提示词基线。请审阅来源版本 ${assistant.pendingOfficialVersion} 后确认更新。'
                            : 'This older assistant has no trusted prompt baseline. Review the bundled version ${assistant.pendingOfficialVersion} before applying it.'),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    '--- ${isZh ? '本地' : 'Local'} ---\n${assistant.prompt}\n\n+++ ${isZh ? '来源' : 'Source'} +++\n${assistant.pendingOfficialPrompt}',
                  ),
                  if (pendingSkillsChanged) ...[
                    const SizedBox(height: 12),
                    Text(
                      isZh
                          ? '助手技能已更改，请审阅差异后再更新。'
                          : 'Assistant skills changed. Review the differences before applying the update.',
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      '--- ${isZh ? '本地技能' : 'Local skills'} ---\n${assistant.skills.map((skill) => '${skill.name}\n${skill.description}\n${skill.body}').join('\n\n')}\n\n+++ ${isZh ? '来源技能' : 'Source skills'} +++\n${pendingSkills.map((skill) => '${skill.name}\n${skill.description}\n${skill.body}').join('\n\n')}',
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(isZh ? '稍后' : 'Later'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(isZh ? '更新' : 'Update'),
              ),
            ],
          ),
        );
        if (applyPending == true && mounted) {
          final prompt = assistant.pendingOfficialPrompt!;
          final approved = await _reviewPromptIfRequired(
            assistant,
            assistantId: assistant.officialCatalogId ??
                assistant.remoteAssistantId ??
                assistant.id,
            prompt: AssistantUpdateService.safetyReviewContent(
              prompt,
              pendingSkills,
            ),
            settings: assistant.settings.toMap(),
          );
          if (!approved || !_unchanged(assistant)) return;
          final saved = await ref
              .read(assistantProvider.notifier)
              .applyPendingOfficialUpdate(assistant.id);
          if (!saved) throw StateError('Could not save assistant update.');
        }
        return;
      }
      if (assistant.remoteAssistantId == null) return;
      final update = await AssistantUpdateService.checkForUpdate(assistant);
      if (update == null) return;
      if (!mounted) {
        onDeferred?.call();
        return;
      }
      if (!_unchanged(assistant)) return;
      final promptEdited = AssistantUpdateService.promptWasEdited(assistant);
      final promptChanged =
          promptEdited || update.definition.prompt != assistant.prompt;
      final skillsChanged = AssistantUpdateService.skillsChanged(
        assistant.skills,
        update.definition.skills,
      );
      final officialVersionIsHigher = assistant.official &&
          AssistantUpdateService.isHigherVersion(
            assistant.remoteVersion,
            update.definition.version,
          );
      if (AssistantUpdateService.shouldAutoApply(
        assistant: assistant,
        officialVersionIsHigher: officialVersionIsHigher,
        promptEdited: promptEdited,
        promptChanged: promptChanged,
        skillsChanged: skillsChanged,
        manual: manual,
      )) {
        await _applyRemoteUpdate(assistant, update);
        return;
      }
      final isZh = Localizations.localeOf(context).languageCode == 'zh';
      final apply = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: ConstrainedText(
            isZh ? '助手有更新' : 'Assistant update available',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isZh
                      ? '${assistant.name} 有新版本 ${update.definition.version}。现在查看并更新吗？'
                      : '${assistant.name} has version ${update.definition.version}. Review and update now?',
                ),
                if (promptChanged || skillsChanged) ...[
                  const SizedBox(height: 12),
                  if (promptChanged) ...[
                    Text(
                      isZh
                          ? '提示词已更改，请审阅差异后再更新。'
                          : 'The prompt changed. Review the differences before applying the update.',
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      '--- ${isZh ? '本地' : 'Local'} ---\n${assistant.prompt}\n\n+++ ${isZh ? '来源' : 'Source'} +++\n${update.definition.prompt}',
                    ),
                  ],
                  if (skillsChanged) ...[
                    const SizedBox(height: 8),
                    Text(
                      isZh
                          ? '助手技能已更改，请审阅差异后再更新。'
                          : 'Assistant skills changed. Review the differences before applying the update.',
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      '--- ${isZh ? '本地技能' : 'Local skills'} ---\n${assistant.skills.map((skill) => '${skill.name}\n${skill.description}\n${skill.body}').join('\n\n')}\n\n+++ ${isZh ? '来源技能' : 'Source skills'} +++\n${update.definition.skills.map((skill) => '${skill.name}\n${skill.description}\n${skill.body}').join('\n\n')}',
                    ),
                  ],
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: ConstrainedText(
                isZh ? '稍后' : 'Later',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: ConstrainedText(
                isZh ? '更新' : 'Update',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
      if (apply == true && mounted) {
        await _applyRemoteUpdate(assistant, update);
      }
    } catch (error) {
      if (mounted) {
        StroomFeedback.show(context,
            content: Text(
              AppLocalizations.of(context)!
                  .topicAssistantUpdateCheckFailed(error.toString()),
            ),
            kind: IslandFeedbackKind.error);
      }
    }
  }

  Future<void> _applyRemoteUpdate(
    Assistant assistant,
    DownloadedRemoteAssistant update,
  ) async {
    final definition = update.definition;
    final approved = await _reviewPromptIfRequired(
      assistant,
      assistantId: definition.id,
      prompt: AssistantUpdateService.safetyReviewContent(
        definition.prompt,
        definition.skills,
      ),
      settings: assistant.settings.toMap(),
    );
    if (!approved || !_unchanged(assistant)) return;

    final replacement = AssistantUpdateService.replacementFromDefinition(
      definition,
    );
    final saved =
        await ref.read(assistantProvider.notifier).updateRemoteAssistant(
              localId: assistant.id,
              replacement: replacement,
              remoteVersion: definition.version,
              remoteFileUrl: update.fileUrl,
              remoteFormat: update.format,
              remoteSha256: update.sha256,
              remoteExtensions: definition.extensions,
            );
    if (!saved) throw StateError('Could not save assistant update.');
    if (mounted) {
      final isZh = Localizations.localeOf(context).languageCode == 'zh';
      StroomFeedback.show(context,
          content: Text(isZh ? '助手已更新' : 'Assistant updated'),
          kind: IslandFeedbackKind.success);
    }
  }

  Future<bool> _reviewPromptIfRequired(
    Assistant assistant, {
    required String assistantId,
    required String prompt,
    required Map<String, dynamic> settings,
  }) async {
    if (!assistant.remoteSecurityReview) return true;
    final review = await AssistantPromptSafetyReview.review(
      adapter: ref.read(chatStreamManagerProvider).adapter,
      entriesState: ref.read(providerEntriesProvider),
      assistantId: assistantId,
      prompt: prompt,
      settings: settings,
    );
    if (review.approved) return true;
    if (mounted) {
      final isZh = Localizations.localeOf(context).languageCode == 'zh';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: ConstrainedText(
            isZh ? '安全审查未通过' : 'Safety review rejected update',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          content: Text(review.reason),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: ConstrainedText(
                isZh ? '关闭' : 'Close',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }
    return false;
  }
}

class _TopicSelectionPageState extends ConsumerState<TopicSelectionPage> {
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};
  final _renameHintStates = WidgetStatesController();
  final _renameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.returnToChat) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await ref.read(assistantInitialLoadProvider.future);
      if (!mounted) return;
      final assistant = ref.read(selectedAssistantProvider);
      if (assistant != null)
        await AssistantEntryUpdate(context, ref).check(assistant);
    });
  }

  @override
  void dispose() {
    _renameController.dispose();
    _renameHintStates.dispose();
    super.dispose();
  }

  /// 置顶优先、块内保持原有顺序（稳定排序——Dart 的 List.sort 在元素
  /// 超过 33 个时使用不稳定快排，会任意重排等键元素，导致对话多时
  /// 顺序"自动乱掉"）。
  List<Conversation> _sortedConversations(List<Conversation> conversations) {
    return pinnedFirstStable(conversations);
  }

  List<Conversation> _getAssistantTopics(List<Conversation> allConversations) {
    final assistantId = ref.watch(selectedAssistantIdProvider);
    return allConversations
        .where((c) => c.assistantId == assistantId || c.assistantId == null)
        .toList();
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
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          l10n.conversationDeleteTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(l10n.conversationDeleteMany(_selectedIds.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: ConstrainedText(
              l10n.actionCancel,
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
              l10n.actionDelete,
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
                l10n.fileManagerBatchDeleteFailed(failedPaths.join(', ')),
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

  void _deleteTopic(Conversation topic) async {
    final l10n = AppLocalizations.of(context)!;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          l10n.conversationDeleteTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          l10n.conversationDeleteNamed(
            topic.title.isEmpty ? l10n.conversationNew : topic.title,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              l10n.actionCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx, true);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: ConstrainedText(
              l10n.actionDelete,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final convs = ref.read(conversationsProvider);
    final conv = convs.where((c) => c.id == topic.id).firstOrNull;
    if (conv == null) return;
    final notifier = ref.read(conversationsProvider.notifier);
    final fallbackCurrentConversations =
        convs.where((conversation) => conversation.id != topic.id).toList();
    final activeConversationId = ref.read(activeConversationIdProvider);
    final deleted = await notifier.deleteConversation(topic.id);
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
                l10n.fileManagerDeleteFailed(failedPaths.join(', ')),
              ),
              kind: IslandFeedbackKind.error);
        }
      }
    }
  }

  Iterable<String> _conversationAttachmentPaths(Conversation conversation) => [
        ...conversation.messages.expand(
          (message) =>
              message.attachments.map((attachment) => attachment.storagePath),
        ),
        ...conversation.draftAttachments.map(
          (attachment) => attachment.storagePath,
        ),
      ];

  void _renameTopic(String id, String currentTitle) {
    final l10n = AppLocalizations.of(context)!;
    _renameController.text = currentTitle;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          l10n.conversationRename,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Semantics(
          hint: l10n.conversationRenameHint,
          child: TextField(
            controller: _renameController,
            statesController: _renameHintStates,
            autofocus: true,
            decoration: InputDecoration(
              hint: ExcludeSemantics(
                child: ConstrainedInputHint(
                  l10n.conversationRenameHint,
                  statesController: _renameHintStates,
                ),
              ),
              border: OutlineInputBorder(),
            ),
            onSubmitted: (value) {
              if (value.trim().isNotEmpty) {
                ref
                    .read(conversationsProvider.notifier)
                    .renameConversation(id, value.trim());
              }
              Navigator.of(ctx).pop();
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
            },
            child: ConstrainedText(
              l10n.actionCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () {
              final value = _renameController.text.trim();
              if (value.isNotEmpty) {
                ref
                    .read(conversationsProvider.notifier)
                    .renameConversation(id, value);
              }
              Navigator.of(ctx).pop();
            },
            child: ConstrainedText(
              l10n.actionConfirm,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  void _createNewTopic() {
    final assistantId = ref.read(selectedAssistantIdProvider);
    if (assistantId == null) return;

    ref
        .read(conversationsProvider.notifier)
        .createConversation(assistantId: assistantId);

    if (widget.returnToChat) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushNamed('/chat');
    }
  }

  void _onTopicSelected(Conversation topic) {
    ref.read(conversationsProvider.notifier).selectConversation(topic.id,
        bindIfUnassigned: ref.read(selectedAssistantProvider)?.id);
    if (widget.returnToChat) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushNamed('/chat');
    }
  }

  void _showSearchPanel() {
    final conversations = ref.read(conversationsProvider);
    final assistantTopics = _getAssistantTopics(conversations);

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      constraints: modalBottomSheetWidthConstraints(context),
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SearchPanel(
        conversations: assistantTopics,
        onConversationSelected: (conv) {
          Navigator.of(ctx).pop();
          _onTopicSelected(conv);
        },
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme cs) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.chat_bubble_outline,
            size: 48,
            color: cs.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.topicSelectionEmptyTitle,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.topicSelectionEmptyMessage,
            style: TextStyle(
              fontSize: 13,
              color: cs.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final selectedAssistant = ref.watch(selectedAssistantProvider);
    final conversations = ref.watch(conversationsProvider);
    final isLoading = ref.watch(conversationsInitialLoadProvider).isLoading;
    final streamingConversations = ref.watch(streamingConversationsProvider);
    final activeConversationId = ref.watch(activeConversationIdProvider);
    final cs = Theme.of(context).colorScheme;

    final assistantTopics = _getAssistantTopics(conversations);
    final sorted = _sortedConversations(assistantTopics);

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: ConstrainedText(
          _selectionMode
              ? l10n.conversationSelected(_selectedIds.length)
              : l10n.conversationSelectTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: false,
        elevation: 0,
        backgroundColor: cs.surface,
        actions: [
          if (!_selectionMode)
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: l10n.conversationSearch,
              onPressed: _showSearchPanel,
            ),
          if (_selectionMode)
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: l10n.conversationDeleteSelected,
              onPressed: _selectedIds.isNotEmpty ? _batchDelete : null,
            ),
          IconButton(
            icon: Icon(_selectionMode ? Icons.close : Icons.checklist),
            tooltip: _selectionMode ? l10n.actionUnselect : l10n.actionSelect,
            onPressed: _toggleSelectionMode,
          ),
        ],
      ),
      body: selectedAssistant == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 48,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.topicSelectionNoAssistant,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () {
                      ref.read(selectedAssistantIdProvider.notifier).state =
                          null;
                      Navigator.pop(context);
                    },
                    child: ConstrainedText(
                      l10n.topicSelectionBackToAssistants,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                // Selected assistant info bar
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: cs.primaryContainer, width: 0.5),
                  ),
                  child: Row(
                    children: [
                      AssistantAvatar(
                        assistant: selectedAssistant,
                        size: 40,
                        borderRadius: 12,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              selectedAssistant.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                            if (selectedAssistant.description.isNotEmpty)
                              ConstrainedText(
                                selectedAssistant.description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.tune, size: 20),
                        tooltip: l10n.topicSelectionEditAssistant,
                        onPressed: () {
                          showAssistantFullEditDialog(
                            context,
                            ref,
                            selectedAssistant,
                          );
                        },
                      ),
                    ],
                  ),
                ),

                // Fixed hint: long-press drag to reorder
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 4,
                  ),
                  child: Text(
                    l10n.topicSelectionReorderHint,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ),

                // Conversation list
                Expanded(
                  child: isLoading
                      ? TickerMode(
                          enabled: TickerMode.of(context) &&
                              ChatTabVisibility.of(context),
                          child: const Center(
                            child: CircularProgressIndicator(),
                          ),
                        )
                      : sorted.isEmpty
                          ? _buildEmptyState(cs)
                          : ReorderableListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              itemCount: sorted.length,
                              buildDefaultDragHandles: false,
                              onReorderItem: (oldIndex, newIndex) {
                                final convs = ref.read(conversationsProvider);
                                final item = sorted[oldIndex];
                                final realOld = convs.indexWhere(
                                  (c) => c.id == item.id,
                                );
                                // onReorderItem 的 newIndex 已是移除后的索引
                                // （框架会先移除 oldIndex 再计算插入位置），
                                // 不需要再手动减一。
                                final target = sorted[newIndex];
                                final realNew = convs.indexWhere(
                                  (c) => c.id == target.id,
                                );
                                if (realOld >= 0 && realNew >= 0) {
                                  ref
                                      .read(conversationsProvider.notifier)
                                      .reorderConversation(realOld, realNew);
                                }
                              },
                              proxyDecorator: (child, index, animation) =>
                                  Material(
                                elevation: 2,
                                color: cs.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(16),
                                child: child,
                              ),
                              itemBuilder: (context, index) {
                                final topic = sorted[index];
                                final isRunning =
                                    streamingConversations.contains(
                                  topic.id,
                                );
                                final latestMessage = topic.messages.isEmpty
                                    ? null
                                    : topic.messages.last;
                                final isFailed = !isRunning &&
                                    latestMessage?.role == 'assistant' &&
                                    latestMessage?.isError == true;
                                final isUnread =
                                    topic.isUnread(isRunning: isRunning);
                                final itemWidget = TopicItem(
                                  key: ValueKey('topic_${topic.id}'),
                                  topic: topic,
                                  selectionMode: _selectionMode,
                                  isSelected: _selectedIds.contains(topic.id),
                                  isActive: topic.id == activeConversationId,
                                  isRunning: isRunning,
                                  isFailed: isFailed,
                                  isUnread: isUnread,
                                  onTap: () {
                                    if (_selectionMode) {
                                      _toggleSelection(topic.id);
                                    } else {
                                      _onTopicSelected(topic);
                                    }
                                  },
                                  onDelete: () => _deleteTopic(topic),
                                  onPinToggle: () {
                                    ref
                                        .read(conversationsProvider.notifier)
                                        .togglePin(topic.id);
                                  },
                                  onRename: () =>
                                      _renameTopic(topic.id, topic.title),
                                  onAutoRename: () {
                                    ref
                                        .read(conversationsProvider.notifier)
                                        .autoRenameConversation(topic.id);
                                  },
                                  onReadStateToggle: () {
                                    ref
                                        .read(conversationsProvider.notifier)
                                        .toggleConversationReadState(
                                          topic.id,
                                          isUnread: isUnread,
                                        );
                                  },
                                  onSelectionToggle: () =>
                                      _toggleSelection(topic.id),
                                  onTemporaryToggle: () => ref
                                      .read(conversationsProvider.notifier)
                                      .toggleTemporary(topic.id),
                                );
                                // When NOT in selection mode, wrap in long-press drag listener
                                if (!_selectionMode) {
                                  return ReorderableDelayedDragStartListener(
                                    index: index,
                                    key: ValueKey('drag_${topic.id}'),
                                    child: itemWidget,
                                  );
                                }
                                return itemWidget;
                              },
                            ),
                ),

                // Bottom: create new conversation button
                if (!_selectionMode)
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.add),
                          label: ConstrainedText(
                            l10n.topicSelectionNewTopic,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: _createNewTopic,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
