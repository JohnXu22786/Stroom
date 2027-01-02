import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

enum ChatConversationState { loading, empty, noConversation, loadFailed }

class ChatConversationStateView extends StatelessWidget {
  const ChatConversationStateView({
    super.key,
    required this.state,
    this.onRetry,
    this.assistantEmoji,
    this.assistantName,
    this.assistantIntro,
  });

  final ChatConversationState state;
  final VoidCallback? onRetry;
  final String? assistantEmoji;
  final String? assistantName;
  final String? assistantIntro;

  Widget _scrollableCenteredContent(
    BuildContext context,
    List<Widget> children,
  ) =>
      LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          key: const ValueKey('chat-conversation-state-scroll'),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  constraints.hasBoundedHeight ? constraints.maxHeight : 0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: children,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (state == ChatConversationState.loading) {
      return _scrollableCenteredContent(
        context,
        [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 40, maxHeight: 40),
            child: const AspectRatio(
              aspectRatio: 1,
              child: CircularProgressIndicator(),
            ),
          ),
          const SizedBox(height: 12),
          Text(l10n.chatLoadingConversation),
        ],
      );
    }

    if (state == ChatConversationState.loadFailed) {
      return _scrollableCenteredContent(
        context,
        [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(
                color:
                    Theme.of(context).colorScheme.error.withValues(alpha: .6),
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  color: Theme.of(context).colorScheme.error,
                  size: 24,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.chatConversationLoadError,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.chatRetryLoadConversation),
          ),
        ],
      );
    }

    return _scrollableCenteredContent(context, [
      if (state == ChatConversationState.empty &&
          (assistantEmoji?.isNotEmpty == true ||
              assistantName?.isNotEmpty == true ||
              assistantIntro?.isNotEmpty == true)) ...[
        if (assistantEmoji?.isNotEmpty == true)
          Text(assistantEmoji!, style: const TextStyle(fontSize: 60)),
        if (assistantName?.isNotEmpty == true) ...[
          const SizedBox(height: 12),
          Text(
            assistantName!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
          ),
        ],
        if (assistantIntro?.isNotEmpty == true) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              assistantIntro!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ] else
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            state == ChatConversationState.noConversation
                ? l10n.chatNoActiveConversation
                : l10n.chatEmptyConversation,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
    ]);
  }
}
