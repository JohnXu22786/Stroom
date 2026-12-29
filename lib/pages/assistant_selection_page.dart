import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/assistant.dart';
import '../providers/assistant_provider.dart';
import '../providers/chat_manager_provider.dart';
import '../providers/provider_config.dart';
import '../services/chat_adapter.dart' show resolveModelRef;
import '../widgets/code_editor_field.dart';
import 'assistant/assistant_defaults_tab.dart';
import 'assistant/assistant_shared.dart';
import '../widgets/constrained_text.dart';

export 'assistant/assistant_shared.dart';

part 'assistant_selection_page_edit_dialog.dart';
part 'assistant_selection_page_edit_params_tab.dart';
part 'assistant_selection_page_add_custom_param.dart';
part 'assistant_selection_page_edit_custom_param.dart';

/// Carries whether the retained chat tab is currently visible to its routes.
/// Offstage routes stay mounted, so loading animations must pause in the
/// background to let the surrounding UI settle.
final rootRouteObserver = RouteObserver<ModalRoute<dynamic>>();

/// Tracks whether the route containing the app shell is covered by a route in
/// the root navigator. Nested navigators do not receive those route changes.
class RootRouteVisibility extends StatefulWidget {
  const RootRouteVisibility({required this.child, super.key});

  final Widget child;

  @override
  State<RootRouteVisibility> createState() => _RootRouteVisibilityState();
}

class _RootRouteVisibilityState extends State<RootRouteVisibility>
    with RouteAware {
  ModalRoute<dynamic>? _route;
  bool _isVisible = true;
  final ValueNotifier<bool> _visibility = ValueNotifier(true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _route)) return;
    if (_route != null) rootRouteObserver.unsubscribe(this);
    _route = route;
    _isVisible = route?.isCurrent ?? true;
    _visibility.value = _isVisible;
    if (route != null) rootRouteObserver.subscribe(this, route);
  }

  @override
  void didPushNext() => _setVisibility(false);

  @override
  void didPopNext() => _setVisibility(true);

  void _setVisibility(bool visible) {
    if (_isVisible == visible) return;
    _visibility.value = visible;
    setState(() => _isVisible = visible);
  }

  @override
  Widget build(BuildContext context) => RootRouteVisibilityScope(
        isVisible: _isVisible,
        visibility: _visibility,
        child: widget.child,
      );

  @override
  void dispose() {
    rootRouteObserver.unsubscribe(this);
    _visibility.dispose();
    super.dispose();
  }
}

class RootRouteVisibilityScope extends InheritedWidget {
  const RootRouteVisibilityScope({
    required this.isVisible,
    required this.visibility,
    required super.child,
    super.key,
  });

  final bool isVisible;
  final ValueNotifier<bool> visibility;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<RootRouteVisibilityScope>()
          ?.visibility
          .value ??
      true;

  @override
  bool updateShouldNotify(RootRouteVisibilityScope oldWidget) =>
      isVisible != oldWidget.isVisible;
}

class ChatTabVisibility extends InheritedWidget {
  const ChatTabVisibility({
    required this.isVisible,
    required super.child,
    super.key,
  });

  final bool isVisible;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ChatTabVisibility>()
          ?.isVisible ??
      true;

  @override
  bool updateShouldNotify(ChatTabVisibility oldWidget) =>
      isVisible != oldWidget.isVisible;
}

/// Opens the localized create-assistant form.
void showCreateAssistantDialog(BuildContext context, WidgetRef ref) {
  final nameController = TextEditingController();
  final promptController = TextEditingController(
    text: AppLocalizations.of(context)!.assistantDefaultPrompt,
  );
  String selectedEmoji = '🤖';
  final descriptionController = TextEditingController();

  void disposeControllers() {
    nameController.dispose();
    promptController.dispose();
    descriptionController.dispose();
  }

  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => _assistantFormDialog(
        context: ctx,
        title: AppLocalizations.of(ctx)!.assistantCreateNew,
        content: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AssistantEditorFields(
            nameController: nameController,
            descriptionController: descriptionController,
            promptController: promptController,
            selectedEmoji: selectedEmoji,
            onEmojiSelected: (e) => setDlgState(() => selectedEmoji = e),
            autofocusName: true,
            nameHint: AppLocalizations.of(ctx)!.assistantNewNameHint,
            descriptionHint:
                AppLocalizations.of(ctx)!.assistantNewDescriptionHint,
          ),
        ),
        onCancel: () {
          Navigator.pop(ctx);
        },
        submit: FilledButton(
          onPressed: () {
            final name = nameController.text.trim();
            if (name.isEmpty) return;
            ref.read(assistantProvider.notifier).createAssistant(
                  name: name,
                  prompt: promptController.text.trim(),
                  emoji: selectedEmoji,
                  description: descriptionController.text.trim(),
                );
            Navigator.pop(ctx);
          },
          child: ConstrainedText(
            AppLocalizations.of(ctx)!.fileManagerCreate,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    ),
  );
  navigator.push(route);
  // Text fields remain mounted during the reverse transition, including
  // when a resize triggers another dialog build after submission.
  route.completed.whenComplete(disposeControllers);
}

void showDeleteAssistantConfirmation(
    BuildContext context, WidgetRef ref, Assistant assistant) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: ConstrainedText(
        AppLocalizations.of(ctx)!.assistantDeleteTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: Text(AppLocalizations.of(ctx)!
          .assistantDeleteConfirmation(assistant.name)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: ConstrainedText(AppLocalizations.of(ctx)!.batchDlgCancel,
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        TextButton(
          onPressed: () {
            ref.read(assistantProvider.notifier).deleteAssistant(assistant.id);
            Navigator.pop(ctx);
          },
          style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error),
          child: ConstrainedText(AppLocalizations.of(ctx)!.fileManagerDelete,
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );
}
