import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

enum ChatConversationState { loading, empty, noConversation, loadFailed }

class ChatConversationStateView extends StatelessWidget {
  const ChatConversationStateView({
    super.key,
    required this.state,
    this.onRetry,
  });

  final ChatConversationState state;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (state == ChatConversationState.loading) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 40, maxHeight: 40),
                child: const AspectRatio(
                  aspectRatio: 1,
                  child: CircularProgressIndicator(),
                ),
              ),
              const SizedBox(height: 12),
              Text(l10n.chatLoadingConversation, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    if (state == ChatConversationState.loadFailed) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.error,
                size: 36,
              ),
              const SizedBox(height: 8),
              Text(l10n.chatConversationLoadError, textAlign: TextAlign.center),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.chatRetryLoadConversation),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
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
      ),
    );
  }
}
