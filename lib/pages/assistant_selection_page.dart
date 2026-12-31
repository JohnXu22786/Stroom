import '../services/builtin_skills.dart';
import '../services/assistant_tool_policy.dart'
    show reconcileAssistantSkillSelection;
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/assistant.dart';
import '../models/local_skill.dart';
import '../providers/assistant_provider.dart';
import '../providers/chat_manager_provider.dart';
import '../providers/provider_config.dart';
import '../services/chat_adapter.dart' show resolveModelRef;
import '../services/capability_permissions.dart';
import '../services/skill_library.dart';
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
class ConversationRouteObserver extends RouteObserver<ModalRoute<dynamic>> {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) return;
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) return;
    super.didPop(route, previousRoute);
  }
}

final rootRouteObserver = ConversationRouteObserver();

/// Provides the observer that owns the nearest conversation navigator.
/// Standalone chat routes use the app's root navigator observer.
class ConversationRouteObserverScope extends InheritedWidget {
  const ConversationRouteObserverScope({
    required this.observer,
    required super.child,
    super.key,
  });

  final ConversationRouteObserver observer;

  static ConversationRouteObserver of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ConversationRouteObserverScope>()
          ?.observer ??
      rootRouteObserver;

  @override
  bool updateShouldNotify(ConversationRouteObserverScope oldWidget) =>
      !identical(observer, oldWidget.observer);
}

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
Future<void> showCreateAssistantDialog(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<Assistant>? onCreated,
}) async {
  final permissions = await CapabilityPermissionStore.instance.read();
  final skills = permissions.skillsEnabled
      ? const <LocalSkill>[]
      : await SkillLibrary.instance.list();
  if (!context.mounted) return;
  final lockedSkillIds = permissions.skillsEnabled
      ? Set<String>.from(permissions.disabledSkillIds)
      : skills.map((skill) => skill.id).toSet();
  final nameController = TextEditingController();
  final initialPrompt = AppLocalizations.of(context)!.assistantDefaultPrompt;
  final promptController = TextEditingController(text: initialPrompt);
  String selectedEmoji = '🤖';
  List<String> selectedSkillIds = const [];
  final descriptionController = TextEditingController();
  bool isSaving = false;
  bool allowPop = false;
  String? nameError;
  String? defaultModelName;
  String? defaultModelId;
  String? defaultProviderName;
  Set<String>? defaultToolNames;
  bool defaultsModelEngaged = false;
  bool defaultsToolsEngaged = false;
  final initialSettings = AssistantSettings.defaults();
  final params = _EditDialogVars(
    temperature: initialSettings.temperature,
    enableTemperature: initialSettings.enableTemperature,
    topP: initialSettings.topP,
    enableTopP: initialSettings.enableTopP,
    maxTokens: initialSettings.maxTokens,
    enableMaxTokens: initialSettings.enableMaxTokens,
    maxToolCalls: initialSettings.maxToolCalls,
    enableMaxToolCalls: initialSettings.enableMaxToolCalls,
    maxToolOutputChars: initialSettings.maxToolOutputChars,
    enableMaxToolOutputChars: initialSettings.enableMaxToolOutputChars,
    streamOutput: initialSettings.streamOutput,
    enableWebSearch: initialSettings.enableWebSearch,
    frequencyPenalty: initialSettings.frequencyPenalty,
    enableFrequencyPenalty: initialSettings.enableFrequencyPenalty,
    presencePenalty: initialSettings.presencePenalty,
    enablePresencePenalty: initialSettings.enablePresencePenalty,
    seed: initialSettings.seed,
    enableSeed: initialSettings.enableSeed,
    customParameters: List.from(initialSettings.customParameters),
  );
  final seedController = TextEditingController(
    text: params.seed?.toString() ?? '',
  );

  AssistantSettings makeSettings() => initialSettings.copyWith(
        temperature: params.temperature,
        enableTemperature: params.enableTemperature,
        topP: params.topP,
        enableTopP: params.enableTopP,
        maxTokens: params.maxTokens,
        enableMaxTokens: params.enableMaxTokens,
        maxToolCalls: params.maxToolCalls,
        enableMaxToolCalls: params.enableMaxToolCalls,
        maxToolOutputChars: params.maxToolOutputChars,
        enableMaxToolOutputChars: params.enableMaxToolOutputChars,
        streamOutput: params.streamOutput,
        enableWebSearch: params.enableWebSearch,
        frequencyPenalty: params.frequencyPenalty,
        enableFrequencyPenalty: params.enableFrequencyPenalty,
        presencePenalty: params.presencePenalty,
        enablePresencePenalty: params.enablePresencePenalty,
        seed: int.tryParse(seedController.text.trim()),
        clearSeed: seedController.text.trim().isEmpty,
        enableSeed: params.enableSeed,
        customParameters: params.customParameters,
      );

  void disposeControllers() {
    nameController.dispose();
    promptController.dispose();
    descriptionController.dispose();
    seedController.dispose();
    params.seedHintStates.dispose();
  }

  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) {
        Future<void> openDefaults() {
          var draftModelName = defaultModelName;
          var draftModelId = defaultModelId;
          var draftProviderName = defaultProviderName;
          var draftToolNames = defaultToolNames == null
              ? null
              : Set<String>.from(defaultToolNames!);
          var draftModelEngaged = defaultsModelEngaged;
          var draftToolsEngaged = defaultsToolsEngaged;
          var draftMaxToolOutputChars = params.maxToolOutputChars;
          var draftEnableMaxToolOutputChars = params.enableMaxToolOutputChars;
          return showDialog<void>(
            context: ctx,
            builder: (dialogContext) => StatefulBuilder(
              builder: (dialogContext, setDefaultsState) => AlertDialog(
                constraints: const BoxConstraints(
                  maxWidth: 600,
                  maxHeight: 680,
                ),
                title: Text(
                    AppLocalizations.of(dialogContext)!.assistantDefaultsTab),
                content: SizedBox(
                  width: 560,
                  height: math.min(
                    520,
                    MediaQuery.sizeOf(dialogContext).height * 0.65,
                  ),
                  child: AssistantDefaultsTab(
                    defaultModelName: draftModelName,
                    defaultModelId: draftModelId,
                    defaultProviderName: draftProviderName,
                    defaultToolNames: draftToolNames,
                    maxToolOutputChars: draftMaxToolOutputChars,
                    enableMaxToolOutputChars: draftEnableMaxToolOutputChars,
                    onDefaultModelChanged: (model) => setDefaultsState(() {
                      draftModelName = model?.displayName;
                      draftModelId = model?.modelId;
                      draftProviderName = model?.providerName;
                      draftModelEngaged = true;
                    }),
                    onDefaultToolsChanged: (next) => setDefaultsState(() {
                      draftToolNames =
                          next == null ? null : Set<String>.from(next);
                      draftToolsEngaged = true;
                    }),
                    onEnableMaxToolOutputCharsChanged: (value) =>
                        setDefaultsState(
                      () => draftEnableMaxToolOutputChars = value,
                    ),
                    onMaxToolOutputCharsChanged: (value) => setDefaultsState(
                      () => draftMaxToolOutputChars = value,
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text(
                      AppLocalizations.of(dialogContext)!.batchDlgCancel,
                    ),
                  ),
                  FilledButton(
                    onPressed: () {
                      setDlgState(() {
                        defaultModelName = draftModelName;
                        defaultModelId = draftModelId;
                        defaultProviderName = draftProviderName;
                        defaultToolNames = draftToolNames;
                        defaultsModelEngaged = draftModelEngaged;
                        defaultsToolsEngaged = draftToolsEngaged;
                        params.maxToolOutputChars = draftMaxToolOutputChars;
                        params.enableMaxToolOutputChars =
                            draftEnableMaxToolOutputChars;
                      });
                      Navigator.pop(dialogContext);
                    },
                    child: Text(
                      AppLocalizations.of(dialogContext)!.batchDlgSave,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return _assistantFormDialog(
          context: ctx,
          title: AppLocalizations.of(ctx)!.assistantCreateNew,
          allowPop: allowPop,
          content: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AssistantEditorFields(
              nameController: nameController,
              descriptionController: descriptionController,
              promptController: promptController,
              selectedEmoji: selectedEmoji,
              onEmojiSelected: (e) => setDlgState(() => selectedEmoji = e),
              skillIds: selectedSkillIds,
              lockedSkillIds: lockedSkillIds,
              onSkillIdsChanged: (ids) =>
                  setDlgState(() => selectedSkillIds = ids),
              nameError: nameError,
              onNameChanged: (_) {
                if (nameError != null) setDlgState(() => nameError = null);
              },
              autofocusName: true,
              nameHint: AppLocalizations.of(ctx)!.assistantNewNameHint,
              descriptionHint:
                  AppLocalizations.of(ctx)!.assistantNewDescriptionHint,
              defaultModelSummary: defaultModelName ??
                  AppLocalizations.of(ctx)!.assistantNoDefault,
              toolsSummary: defaultsToolsEngaged && defaultToolNames != null
                  ? AppLocalizations.of(ctx)!.assistantEnabledToolCount(
                      '${defaultToolNames!.length}',
                      '${defaultToolNames!.length}',
                    )
                  : AppLocalizations.of(ctx)!.assistantUnconfiguredToolsHelp,
              onDefaultsTap: openDefaults,
              advancedContent: _buildEditParamsTab(
                context: ctx,
                setDlgState: setDlgState,
                vars: params,
                seedController: seedController,
              ),
            ),
          ),
          onCancel: () async {
            final confirmed = await _confirmAssistantEditorExit(
              ctx,
              dirty: nameController.text.trim().isNotEmpty ||
                  promptController.text != initialPrompt ||
                  descriptionController.text.trim().isNotEmpty ||
                  selectedEmoji != '🤖' ||
                  selectedSkillIds.isNotEmpty ||
                  defaultsModelEngaged ||
                  defaultsToolsEngaged ||
                  jsonEncode(makeSettings().toMap()) !=
                      jsonEncode(initialSettings.toMap()),
            );
            if (!confirmed || !ctx.mounted) return;
            setDlgState(() => allowPop = true);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted) Navigator.pop(ctx);
            });
          },
          submit: FilledButton(
            onPressed: isSaving
                ? null
                : () async {
                    final name = nameController.text.trim();
                    if (name.isEmpty) {
                      setDlgState(() => nameError =
                          AppLocalizations.of(ctx)!.chatFilenameRequired);
                      return;
                    }
                    setDlgState(() => isSaving = true);
                    final created = Assistant(
                      name: name,
                      prompt: promptController.text.trim(),
                      emoji: selectedEmoji,
                      description: descriptionController.text.trim(),
                      skillIds: selectedSkillIds,
                      defaultModelName:
                          defaultsModelEngaged ? defaultModelName : null,
                      defaultModelId:
                          defaultsModelEngaged ? defaultModelId : null,
                      defaultProviderName:
                          defaultsModelEngaged ? defaultProviderName : null,
                      defaultToolNames:
                          defaultsToolsEngaged ? defaultToolNames : null,
                      settings: makeSettings(),
                    );
                    final saved = await ref
                        .read(assistantProvider.notifier)
                        .saveAssistantDraft(created);
                    if (!ctx.mounted) return;
                    if (!saved) {
                      setDlgState(() => isSaving = false);
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                            content: Text(
                          AppLocalizations.of(ctx)!.batchDlgSaveFailed(''),
                        )),
                      );
                      return;
                    }
                    onCreated?.call(created);
                    setDlgState(() => allowPop = true);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (ctx.mounted) Navigator.pop(ctx);
                    });
                  },
            child: isSaving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : ConstrainedText(
                    AppLocalizations.of(ctx)!.mermaidSaveButton,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
        );
      },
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
