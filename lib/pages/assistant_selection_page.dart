import '../services/builtin_skills.dart';
import '../services/assistant_tool_policy.dart'
    show reconcileAssistantSkillSelection;
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/feedback/stroom_feedback.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:stroom/widgets/island_feedback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/assistant.dart';
import '../providers/assistant_provider.dart';
import '../providers/chat_manager_provider.dart';
import '../providers/provider_config.dart';
import '../services/chat_adapter.dart' show AvailableModel, resolveModelRef;
import '../services/llm_parameter_resolution.dart' show resolveLlmParameter;
import '../services/capability_permissions.dart';
import '../services/skill_library.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/drag_sort_area.dart';
import 'assistant/assistant_defaults_tab.dart';
import 'assistant/assistant_shared.dart';
import 'capabilities_page.dart';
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
  var permissions = await CapabilityPermissionStore.instance.read();
  var localSkills = await SkillLibrary.instance.list();
  var skills = [...BuiltinSkills.listings, ...localSkills];
  if (!context.mounted) return;
  var lockedSkillIds = permissions.skillsEnabled
      ? Set<String>.from(permissions.disabledSkillIds)
      : skills.map((skill) => skill.id).toSet();
  final nameController = TextEditingController();
  final initialPrompt = AppLocalizations.of(context)!.assistantDefaultPrompt;
  final promptController = TextEditingController(text: initialPrompt);
  String selectedEmoji = '🤖';
  final initialDefaultSkillIds = <String>{
    ...BuiltinSkills.listings.map((skill) => skill.id),
    ...localSkills
        .where((skill) => skill.defaultAllAssistants)
        .map((skill) => skill.id),
  };
  final initialSkillInventoryIds = skills.map((skill) => skill.id).toSet();
  List<String> selectedSkillIds = initialDefaultSkillIds.toList();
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
    reasoningParams:
        initialSettings.reasoningParams.map((p) => p.copy()).toList(),
    inheritedReasoningParams: <ReasoningParam>[],
    inheritedParameterDefaults: <String, Map<String, dynamic>>{},
    llmParamOverrides: <String, Map<String, dynamic>>{},
  );
  final seedController = TextEditingController(
    text: params.seedText,
  );

  AssistantSettings makeSettings() => initialSettings.copyWith(
        temperature: params.temperature,
        enableTemperature:
            params.llmParamOverrides['temperature']?['enabled'] == true,
        topP: params.topP,
        enableTopP: params.llmParamOverrides['top_p']?['enabled'] == true,
        maxTokens: params.maxTokens,
        enableMaxTokens:
            params.llmParamOverrides['max_tokens']?['enabled'] == true,
        maxToolCalls: params.maxToolCalls,
        enableMaxToolCalls: params.enableMaxToolCalls,
        maxToolOutputChars: params.maxToolOutputChars,
        enableMaxToolOutputChars: params.enableMaxToolOutputChars,
        streamOutput: params.streamOutput,
        enableWebSearch: params.enableWebSearch,
        frequencyPenalty: params.frequencyPenalty,
        enableFrequencyPenalty:
            params.llmParamOverrides['frequency_penalty']?['enabled'] == true,
        presencePenalty: params.presencePenalty,
        enablePresencePenalty:
            params.llmParamOverrides['presence_penalty']?['enabled'] == true,
        seed: int.tryParse(seedController.text.trim()),
        clearSeed: seedController.text.trim().isEmpty,
        enableSeed: params.llmParamOverrides['seed']?['enabled'] == true,
        customParameters: params.customParameters,
        reasoningParams: params.reasoningParams,
        llmParamOverrides: params.llmParamOverrides,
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
        Future<Set<String>> openGlobalSkillSettings() async {
          await Navigator.of(ctx).push<void>(
            MaterialPageRoute(builder: (_) => const CapabilitiesPage()),
          );
          permissions = await CapabilityPermissionStore.instance.read();
          localSkills = await SkillLibrary.instance.list();
          skills = [...BuiltinSkills.listings, ...localSkills];
          lockedSkillIds = permissions.skillsEnabled
              ? Set<String>.from(permissions.disabledSkillIds)
              : skills.map((skill) => skill.id).toSet();
          if (ctx.mounted) setDlgState(() {});
          return lockedSkillIds;
        }

        Future<void> openDefaults() {
          var draftModelName = defaultModelName;
          var draftModelId = defaultModelId;
          var draftProviderName = defaultProviderName;
          AvailableModel? draftModel;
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
                      draftModel = model;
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
                        if (draftModelEngaged) {
                          params.inheritedReasoningParams =
                              _assistantInheritedReasoning(ref, draftModel);
                          params.inheritedParameterDefaults =
                              _assistantInheritedParams(ref, draftModel);
                          seedController.text = params.seedText;
                        }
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
              effectiveSkillCount: selectedSkillIds
                  .where(
                    (id) =>
                        !lockedSkillIds.contains(id) &&
                        skills.any((skill) => skill.id == id),
                  )
                  .length,
              onOpenGlobalSkillSettings: openGlobalSkillSettings,
              assistantName: nameController.text.trim(),
              onSkillIdsChanged: (ids) async {
                localSkills = await SkillLibrary.instance.list();
                skills = [...BuiltinSkills.listings, ...localSkills];
                initialDefaultSkillIds.addAll(
                  localSkills
                      .where((skill) =>
                          skill.defaultAllAssistants &&
                          ids.contains(skill.id) &&
                          !initialSkillInventoryIds.contains(skill.id))
                      .map((skill) => skill.id),
                );
                initialSkillInventoryIds.addAll(
                  localSkills.map((skill) => skill.id),
                );
                permissions = await CapabilityPermissionStore.instance.read();
                if (!ctx.mounted) return;
                lockedSkillIds = permissions.skillsEnabled
                    ? Set<String>.from(permissions.disabledSkillIds)
                    : skills.map((skill) => skill.id).toSet();
                setDlgState(() => selectedSkillIds = ids);
              },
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
                  !setEquals(
                      selectedSkillIds.toSet(), initialDefaultSkillIds) ||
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
                    localSkills = await SkillLibrary.instance.list();
                    skills = [...BuiltinSkills.listings, ...localSkills];
                    permissions =
                        await CapabilityPermissionStore.instance.read();
                    lockedSkillIds = permissions.skillsEnabled
                        ? Set<String>.from(permissions.disabledSkillIds)
                        : skills.map((skill) => skill.id).toSet();
                    final skillSelection = reconcileAssistantSkillSelection(
                      assistant: Assistant(
                          name: name, prompt: promptController.text.trim()),
                      skills: skills,
                      selectedSkillIds: selectedSkillIds,
                      lockedSkillIds: lockedSkillIds,
                    );
                    final created = Assistant(
                      name: name,
                      prompt: promptController.text.trim(),
                      emoji: selectedEmoji,
                      description: descriptionController.text.trim(),
                      skillIds: skillSelection.skillIds,
                      deniedSkillIds: skillSelection.deniedSkillIds,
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
                      StroomFeedback.showText(
                        ctx,
                        AppLocalizations.of(ctx)!.batchDlgSaveFailed(''),
                        kind: IslandFeedbackKind.error,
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
