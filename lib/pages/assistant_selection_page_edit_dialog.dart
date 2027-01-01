part of 'assistant_selection_page.dart';

Future<bool> _confirmAssistantEditorExit(
  BuildContext context, {
  required bool dirty,
}) async {
  if (!dirty) {
    return true;
  }
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(AppLocalizations.of(dialogContext)!.taskFlowUiDiscardTitle),
      content: Text(AppLocalizations.of(dialogContext)!.taskFlowUiDiscardBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(AppLocalizations.of(dialogContext)!.batchDlgCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(AppLocalizations.of(dialogContext)!.taskFlowUiDiscard),
        ),
      ],
    ),
  );
  return discard == true;
}

Widget _assistantFormDialog({
  required BuildContext context,
  required String title,
  TabBar? tabs,
  required Widget content,
  required VoidCallback onCancel,
  required Widget submit,
  required bool allowPop,
  VoidCallback? onRestore,
}) {
  final media = MediaQuery.of(context);
  final height =
      media.size.height - media.viewInsets.vertical - media.padding.vertical;
  final compact = media.size.width < 600 || height < 420;
  final cancelLabel = AppLocalizations.of(context)!.batchDlgCancel;
  const restoreLabel = 'Restore previous prompt';
  final heading = Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
  final body = PopScope(
    canPop: allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onCancel();
    },
    child: SafeArea(
      child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.0,
            child: Row(
            children: [
              IconButton(
                tooltip: cancelLabel,
                onPressed: onCancel,
                icon: const Icon(Icons.close),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
              ),
              Expanded(
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.titleMedium!,
                  textAlign: TextAlign.center,
                  child: heading,
                ),
              ),
              if (onRestore != null)
                IconButton(
                  tooltip: restoreLabel,
                  onPressed: onRestore,
                  icon: const Icon(Icons.restore),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 40),
                child: FilledButtonTheme(
                  data: FilledButtonThemeData(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(40, 40),
                    ),
                  ),
                  child: submit,
                ),
              ),
            ],
            ),
          ),
        ),
        if (tabs != null) tabs,
        Expanded(child: content),
      ],
      ),
    ),
  );
  if (tabs == null) return compact ? Dialog.fullscreen(child: body) : Dialog(
    insetPadding: const EdgeInsets.all(24),
    child: SizedBox(
      width: math.min(600, media.size.width - 48),
      height: math.min(840, height - 48),
      child: body,
    ),
  );
  return DefaultTabController(
    length: tabs.tabs.length,
    child: compact
        ? Dialog.fullscreen(child: body)
        : Dialog(
            insetPadding: const EdgeInsets.all(24),
            child: SizedBox(
              width: math.min(600, media.size.width - 48),
              height: math.min(840, height - 48),
              child: body,
            ),
          ),
  );
}

Map<String, Map<String, dynamic>> _assistantInheritedParams(
  WidgetRef ref,
  AvailableModel? model,
) {
  if (model == null) return const {};
  final config = ref
      .read(providerEntriesProvider)
      .entries
      .where((e) => e.type == 'llm')
      .expand((e) => e.configs)
      .where((c) => c.id == model.providerConfigId)
      .firstOrNull;
  if (config == null ||
      model.modelIndex < 0 ||
      model.modelIndex >= config.models.length) {
    return const {};
  }
  final modelConfig = config.models[model.modelIndex].typeConfig;
  const definitions = <String, (String, String, Object?)>{
    'temperature': ('enableTemperature', 'temperature', 0.7),
    'top_p': ('enableTopP', 'topP', 1.0),
    'max_tokens': ('enableMaxTokens', 'maxTokens', 65536),
    'frequency_penalty': ('enableFrequencyPenalty', 'frequencyPenalty', 0.0),
    'presence_penalty': ('enablePresencePenalty', 'presencePenalty', 0.0),
    'seed': ('enableSeed', 'seed', null),
  };
  final extra = mergeCustomParams(
      config.customParams, config.models[model.modelIndex].customParams);
  return {
    for (final p in extra)
      if (!definitions.containsKey(p.paramName))
        p.paramName: () {
          final initial = p.options.firstOrNull ??
              (p.defaultValue.isNotEmpty
                  ? p.defaultValue
                  : p.type == 'boolean'
                      ? 'true'
                      : '');
          final state = resolveLlmParameter(
              parameter: p.paramName,
              layers: [
                {
                  'llmParamOverrides': {
                    p.paramName: {
                      'enabled': initial.isNotEmpty,
                      'value': initial
                    }
                  }
                },
                config.typeConfig,
                modelConfig
              ],
              enabledKey: '',
              valueKey: '');
          return <String, dynamic>{
            'type': p.type,
            'value': state.value,
            'enabled': state.enabled
          };
        }(),
    for (final entry in definitions.entries)
      entry.key: () {
        final r = resolveLlmParameter(
          parameter: entry.key,
          layers: [
            {
              'llmParamOverrides': config.typeConfig['llmParamOverrides'],
              entry.value.$1: config.typeConfig[entry.value.$1],
              entry.value.$2: config.typeConfig[entry.value.$2],
            },
            {
              'llmParamOverrides': modelConfig['llmParamOverrides'],
              entry.value.$1: modelConfig[entry.value.$1],
              entry.value.$2: modelConfig[entry.value.$2],
            },
          ],
          enabledKey: entry.value.$1,
          valueKey: entry.value.$2,
        );
        return {
          'enabled': r.enabled ?? false,
          'value': num.tryParse(
                  (r.value ?? config.typeConfig[entry.value.$2])?.toString() ??
                      '') ??
              entry.value.$3,
        };
      }(),
  };
}

List<ReasoningParam> _assistantInheritedReasoning(
  WidgetRef ref,
  AvailableModel? model,
) {
  if (model == null) return const [];
  final configs = ref
      .read(providerEntriesProvider)
      .entries
      .where((entry) => entry.type == 'llm')
      .expand((entry) => entry.configs);
  final config =
      configs.where((item) => item.id == model.providerConfigId).firstOrNull;
  if (config == null ||
      model.modelIndex < 0 ||
      model.modelIndex >= config.models.length) {
    return const [];
  }
  return mergeReasoningParams(
    config.reasoningParams,
    config.models[model.modelIndex].reasoningParams,
  ).map((param) {
    final effective = resolveLlmParameter(
        parameter: param.paramName,
        layers: [config.typeConfig, config.models[model.modelIndex].typeConfig],
        enabledKey: '',
        valueKey: '');
    final next = param.copy()..enabled = effective.enabled ?? param.enabled;
    if (!param.isEffortParam &&
        !param.isReasoningToggle &&
        effective.value != null) {
      next.options = [effective.value.toString()];
    }
    return next;
  }).toList();
}

/// Shows a combined dialog to edit both basic info and model settings
/// of an assistant. Used from both [chat sidebar assistant list] and
/// [TopicSelectionPage].
Future<void> showAssistantFullEditDialog(
  BuildContext context,
  WidgetRef ref,
  Assistant assistant,
) async {
  var permissions = await CapabilityPermissionStore.instance.read();
  var skills = [
    ...await SkillLibrary.instance.list(),
    ...BuiltinSkills.listings,
    ...assistant.skills,
  ];
  final effectiveSkillIds = await CapabilityPermissionStore.instance
      .allowedSkillIdsFor(assistant);
  if (!context.mounted) return;
  var lockedSkillIds = permissions.skillsEnabled
      ? Set<String>.from(permissions.disabledSkillIds)
      : skills.map((skill) => skill.id).toSet();
  var skillIdsById = {for (final skill in skills) skill.id: skill};
  final initialSkillInventoryIds =
      skills.map((skill) => skill.id).toSet();
  final preservedMissingIds = assistant.skillIds.where(
    (id) => !skillIdsById.containsKey(id),
  );
  final initialSkillIds = <String>{
    ...effectiveSkillIds,
    for (final skill in BuiltinSkills.listings)
      if (!assistant.deniedSkillIds.contains(skill.id)) skill.id,
    for (final skill in skills)
      if (skill.defaultAllAssistants &&
          !assistant.deniedSkillIds.contains(skill.id))
        skill.id,
    ...assistant.skillIds.where(lockedSkillIds.contains),
    ...preservedMissingIds,
  }.toList();
  final nameController = TextEditingController(text: assistant.name);
  final promptController = TextEditingController(text: assistant.prompt);
  String selectedEmoji = assistant.emoji;
  List<String> selectedSkillIds = List<String>.from(initialSkillIds);
  final descriptionController = TextEditingController(
    text: assistant.description,
  );
  final initialModels = ref
      .read(chatStreamManagerProvider)
      .adapter
      .availableModels(ref.read(providerEntriesProvider));
  final initialModel = resolveModelRef(
    models: initialModels,
    modelId: assistant.defaultModelId,
    providerName: assistant.defaultProviderName,
    displayName: assistant.defaultModelName,
  );

  // Settings state, owned by [_EditDialogVars] so the "参数设置" tab can be
  // built by [_buildEditParamsTab] (kept in a separate part file).
  final vars = _EditDialogVars(
    temperature: assistant.settings.temperature,
    enableTemperature: assistant.settings.enableTemperature,
    topP: assistant.settings.topP,
    enableTopP: assistant.settings.enableTopP,
    maxTokens: assistant.settings.maxTokens,
    enableMaxTokens: assistant.settings.enableMaxTokens,
    maxToolCalls: assistant.settings.maxToolCalls,
    enableMaxToolCalls: assistant.settings.enableMaxToolCalls,
    maxToolOutputChars: assistant.settings.maxToolOutputChars,
    enableMaxToolOutputChars: assistant.settings.enableMaxToolOutputChars,
    streamOutput: assistant.settings.streamOutput,
    enableWebSearch: assistant.settings.enableWebSearch,
    frequencyPenalty: assistant.settings.frequencyPenalty,
    enableFrequencyPenalty: assistant.settings.enableFrequencyPenalty,
    presencePenalty: assistant.settings.presencePenalty,
    enablePresencePenalty: assistant.settings.enablePresencePenalty,
    seed: assistant.settings.seed,
    enableSeed: assistant.settings.enableSeed,
    customParameters: List.from(assistant.settings.customParameters),
    reasoningParams:
        assistant.settings.reasoningParams.map((p) => p.copy()).toList(),
    inheritedReasoningParams: _assistantInheritedReasoning(ref, initialModel),
    inheritedParameterDefaults: _assistantInheritedParams(ref, initialModel),
    llmParamOverrides: {
      if (assistant.settings.llmParamOverrides.isEmpty &&
          assistant.settings.enableTemperature)
        'temperature': {
          'enabled': true,
          'value': assistant.settings.temperature
        },
      if (assistant.settings.llmParamOverrides.isEmpty &&
          assistant.settings.enableTopP)
        'top_p': {'enabled': true, 'value': assistant.settings.topP},
      if (assistant.settings.llmParamOverrides.isEmpty &&
          assistant.settings.enableMaxTokens)
        'max_tokens': {'enabled': true, 'value': assistant.settings.maxTokens},
      if (assistant.settings.llmParamOverrides.isEmpty &&
          assistant.settings.enableFrequencyPenalty)
        'frequency_penalty': {
          'enabled': true,
          'value': assistant.settings.frequencyPenalty
        },
      if (assistant.settings.llmParamOverrides.isEmpty &&
          assistant.settings.enablePresencePenalty)
        'presence_penalty': {
          'enabled': true,
          'value': assistant.settings.presencePenalty
        },
      if (assistant.settings.llmParamOverrides.isEmpty &&
          assistant.settings.enableSeed)
        'seed': {'enabled': true, 'value': assistant.settings.seed},
      for (final entry in assistant.settings.llmParamOverrides.entries)
        entry.key: Map<String, dynamic>.from(entry.value),
    },
    defaultModelName: assistant.defaultModelName,
    defaultModelId: assistant.defaultModelId,
    defaultProviderName: assistant.defaultProviderName,
    // null = 从未配置（保持三态语义：新话题自动启用全部工具）。
    defaultToolNames: assistant.defaultToolNames == null
        ? null
        : Set<String>.from(assistant.defaultToolNames!),
  );
  final seedController = TextEditingController(
    text: vars.seedText,
  );
  bool isSaving = false;
  bool allowPop = false;
  String? nameError;

  bool hasChanges() {
    final settings = assistant.settings.copyWith(
      temperature: vars.temperature,
      enableTemperature: vars.enableTemperature,
      topP: vars.topP,
      enableTopP: vars.enableTopP,
      maxTokens: vars.maxTokens,
      enableMaxTokens: vars.enableMaxTokens,
      maxToolCalls: vars.maxToolCalls,
      enableMaxToolCalls: vars.enableMaxToolCalls,
      maxToolOutputChars: vars.maxToolOutputChars,
      enableMaxToolOutputChars: vars.enableMaxToolOutputChars,
      streamOutput: vars.streamOutput,
      enableWebSearch: vars.enableWebSearch,
      frequencyPenalty: vars.frequencyPenalty,
      enableFrequencyPenalty: vars.enableFrequencyPenalty,
      presencePenalty: vars.presencePenalty,
      enablePresencePenalty: vars.enablePresencePenalty,
      seed: vars.seed,
      clearSeed: seedController.text.trim().isEmpty,
      enableSeed: vars.enableSeed,
      customParameters: vars.customParameters,
    );
    return nameController.text.trim() != assistant.name ||
        promptController.text.trim() != assistant.prompt ||
        descriptionController.text.trim() != assistant.description ||
        selectedEmoji != assistant.emoji ||
        !listEquals(selectedSkillIds, initialSkillIds) ||
        jsonEncode(settings.toMap()) != jsonEncode(assistant.settings.toMap()) ||
        vars.defaultModelName != assistant.defaultModelName ||
        vars.defaultModelId != assistant.defaultModelId ||
        vars.defaultProviderName != assistant.defaultProviderName ||
        !setEquals(vars.defaultToolNames, assistant.defaultToolNames);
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
          final currentSkills = await SkillLibrary.instance.list();
          skills = [...currentSkills, ...BuiltinSkills.listings, ...assistant.skills];
          skillIdsById = {for (final skill in skills) skill.id: skill};
          lockedSkillIds = permissions.skillsEnabled
              ? Set<String>.from(permissions.disabledSkillIds)
              : skills.map((skill) => skill.id).toSet();
          if (ctx.mounted) setDlgState(() {});
          return lockedSkillIds;
        }

        Future<void> openDefaults() {
          var draftModelName = vars.defaultModelName;
          var draftModelId = vars.defaultModelId;
          var draftProviderName = vars.defaultProviderName;
          var draftToolNames = vars.defaultToolNames == null
              ? null
              : Set<String>.from(vars.defaultToolNames!);
          var draftModelEngaged = vars.defaultsModelEngaged;
          var draftToolsEngaged = vars.defaultsToolsEngaged;
          var draftMaxToolOutputChars = vars.maxToolOutputChars;
          var draftEnableMaxToolOutputChars = vars.enableMaxToolOutputChars;
          return showDialog<void>(
            context: ctx,
            builder: (dialogContext) => StatefulBuilder(
              builder: (dialogContext, setDefaultsState) => AlertDialog(
                constraints: const BoxConstraints(
                  maxWidth: 600,
                  maxHeight: 680,
                ),
                title: Text(AppLocalizations.of(dialogContext)!
                    .assistantDefaultsTab),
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
                    onMaxToolOutputCharsChanged: (value) =>
                        setDefaultsState(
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
                        vars.defaultModelName = draftModelName;
                        vars.defaultModelId = draftModelId;
                        vars.defaultProviderName = draftProviderName;
                        vars.defaultToolNames = draftToolNames;
                        vars.defaultsModelEngaged = draftModelEngaged;
                        vars.defaultsToolsEngaged = draftToolsEngaged;
                        vars.maxToolOutputChars = draftMaxToolOutputChars;
                        vars.enableMaxToolOutputChars =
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
          title: AppLocalizations.of(ctx)!.assistantEditTitle,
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
                assistantSkills: assistant.skills,
                lockedSkillIds: lockedSkillIds,
                effectiveSkillCount: selectedSkillIds
                    .where((id) =>
                        !lockedSkillIds.contains(id) && skillIdsById.containsKey(id))
                    .length,
                onOpenGlobalSkillSettings: openGlobalSkillSettings,
                assistantName: nameController.text.trim(),
                onSkillIdsChanged: (ids) async {
                  final currentSkills = await SkillLibrary.instance.list();
                  skills = [...currentSkills, ...BuiltinSkills.listings, ...assistant.skills];
                  skillIdsById = {for (final skill in skills) skill.id: skill};
                  permissions = await CapabilityPermissionStore.instance.read();
                  if (!ctx.mounted) return;
                  lockedSkillIds = permissions.skillsEnabled
                      ? Set<String>.from(permissions.disabledSkillIds)
                      : skills.map((skill) => skill.id).toSet();
                  initialSkillIds.addAll(
                    currentSkills
                        .where((skill) =>
                            skill.defaultAllAssistants &&
                            ids.contains(skill.id) &&
                            !initialSkillInventoryIds.contains(skill.id))
                        .map((skill) => skill.id),
                  );
                  initialSkillInventoryIds.addAll(
                    currentSkills.map((skill) => skill.id),
                  );
                  setDlgState(() => selectedSkillIds = ids);
                },
                nameError: nameError,
                onNameChanged: (_) {
                  if (nameError != null) setDlgState(() => nameError = null);
                },
                defaultModelSummary: vars.defaultModelName ??
                    AppLocalizations.of(ctx)!.assistantNoDefault,
                toolsSummary: vars.defaultToolNames == null
                    ? AppLocalizations.of(ctx)!.assistantUnconfiguredToolsHelp
                    : AppLocalizations.of(ctx)!.assistantEnabledToolCount(
                        '${vars.defaultToolNames!.length}',
                        '${vars.defaultToolNames!.length}',
                      ),
                onDefaultsTap: openDefaults,
                advancedContent: SizedBox(
                  height: math.min(
                    520,
                    MediaQuery.sizeOf(ctx).height * 0.65,
                  ),
                  child: _buildEditParamsTab(
                    context: ctx,
                    setDlgState: setDlgState,
                    vars: vars,
                    seedController: seedController,
                  ),
                ),
              ),
            ),

            // ============ Tab 2: 参数设置 ============
            _buildEditParamsTab(
              context: context,
              setDlgState: setDlgState,
              vars: vars,
              seedController: seedController,
            ),

            // ============ Tab 3: 默认设置 ============
            AssistantDefaultsTab(
              defaultModelName: vars.defaultModelName,
              defaultModelId: vars.defaultModelId,
              defaultProviderName: vars.defaultProviderName,
              defaultToolNames: vars.defaultToolNames,
              maxToolOutputChars: vars.maxToolOutputChars,
              enableMaxToolOutputChars: vars.enableMaxToolOutputChars,
              onDefaultModelChanged: (model) => setDlgState(() {
                // 记录显示名 + 绝对身份（模型ID + 供应商名），
                // 重命名后默认模型仍可解析。
                vars.defaultModelName = model?.displayName;
                vars.defaultModelId = model?.modelId;
                vars.defaultProviderName = model?.providerName;
                vars.inheritedReasoningParams = _assistantInheritedReasoning(
                  ref,
                  model,
                );
                vars.inheritedParameterDefaults = _assistantInheritedParams(
                  ref,
                  model,
                );
                seedController.text = vars.seedText;
                vars.defaultsModelEngaged = true;
              }),
              onDefaultToolsChanged: (next) => setDlgState(() {
                // null = 恢复"未配置"（新话题重新自动启用全部工具）。
                vars.defaultToolNames =
                    next == null ? null : Set<String>.from(next);
                vars.defaultsToolsEngaged = true;
              }),
              onEnableMaxToolOutputCharsChanged: (v) =>
                  setDlgState(() => vars.enableMaxToolOutputChars = v),
              onMaxToolOutputCharsChanged: (v) =>
                  setDlgState(() => vars.maxToolOutputChars = v),
            ),
          ],
        ),
        onRestore: assistant.previousPrompt == null
            ? null
            : () async {
                final saved = await ref
                    .read(assistantProvider.notifier)
                    .restoreRemoteAssistant(assistant.id);
                if (!ctx.mounted) return;
                if (!saved) {
                  StroomFeedback.showText(
                    ctx,
                    'Could not restore prompt.',
                    kind: IslandFeedbackKind.error,
                  );
                  return;
                }
                setDlgState(() => allowPop = true);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ctx.mounted) Navigator.pop(ctx);
                });
              },
        onCancel: () async {
          final confirmed = await _confirmAssistantEditorExit(
            ctx,
            dirty: hasChanges(),
          );
          if (!confirmed || !ctx.mounted) return;
          setDlgState(() => allowPop = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (ctx.mounted) Navigator.pop(ctx);
          });
        },
        submit: FilledButton(
          onPressed: isSaving ? null : () async {
            final name = nameController.text.trim();
            if (name.isEmpty) {
              setDlgState(() => nameError =
                  AppLocalizations.of(ctx)!.chatFilenameRequired);
              return;
            }

            final adapter = ref.read(chatStreamManagerProvider).adapter;
            final availableModels = adapter.availableModels(
              ref.read(providerEntriesProvider),
            );
            final defaultRef = resolveModelRef(
              models: availableModels,
              modelId: assistant.defaultModelId,
              providerName: assistant.defaultProviderName,
              displayName: assistant.defaultModelName,
            );
            final modelStale = (assistant.defaultModelName != null ||
                    assistant.defaultModelId != null) &&
                defaultRef == null;
            skills = [
              ...await SkillLibrary.instance.list(),
              ...BuiltinSkills.listings,
              ...assistant.skills,
            ];
            permissions = await CapabilityPermissionStore.instance.read();
            skillIdsById = {for (final skill in skills) skill.id: skill};
            lockedSkillIds = permissions.skillsEnabled
                ? Set<String>.from(permissions.disabledSkillIds)
                : skills.map((skill) => skill.id).toSet();
            final skillSelection = reconcileAssistantSkillSelection(
              assistant: assistant,
              skills: skills,
              selectedSkillIds: selectedSkillIds,
              lockedSkillIds: lockedSkillIds,
            );
            final draft = assistant.copyWith(
              name: name,
              prompt: promptController.text.trim(),
              emoji: selectedEmoji,
              description: descriptionController.text.trim(),
              skillIds: skillSelection.skillIds,
              deniedSkillIds: skillSelection.deniedSkillIds,
              settings: assistant.settings.copyWith(
                  temperature: vars.temperature,
                  enableTemperature:
                      vars.llmParamOverrides['temperature']?['enabled'] == true,
                  topP: vars.topP,
                  enableTopP:
                      vars.llmParamOverrides['top_p']?['enabled'] == true,
                  maxTokens: vars.maxTokens,
                  enableMaxTokens:
                      vars.llmParamOverrides['max_tokens']?['enabled'] == true,
                  maxToolCalls: vars.maxToolCalls,
                  enableMaxToolCalls: vars.enableMaxToolCalls,
                  maxToolOutputChars: vars.maxToolOutputChars,
                  enableMaxToolOutputChars: vars.enableMaxToolOutputChars,
                  streamOutput: vars.streamOutput,
                  enableWebSearch: vars.enableWebSearch,
                  frequencyPenalty: vars.frequencyPenalty,
                  enableFrequencyPenalty:
                      vars.llmParamOverrides['frequency_penalty']?['enabled'] ==
                          true,
                  presencePenalty: vars.presencePenalty,
                  enablePresencePenalty:
                      vars.llmParamOverrides['presence_penalty']?['enabled'] ==
                          true,
                  seed: vars.seed,
                  clearSeed: seedController.text.trim().isEmpty,
                  enableSeed:
                      vars.llmParamOverrides['seed']?['enabled'] == true,
                  customParameters: vars.customParameters,
                ),
              defaultModelName: vars.defaultsModelEngaged
                  ? vars.defaultModelName
                  : modelStale
                      ? null
                      : assistant.defaultModelName,
              clearDefaultModelName: !vars.defaultsModelEngaged && modelStale,
              defaultModelId: vars.defaultsModelEngaged
                  ? vars.defaultModelId
                  : modelStale
                      ? null
                      : assistant.defaultModelId,
              clearDefaultModelId: !vars.defaultsModelEngaged && modelStale,
              defaultProviderName: vars.defaultsModelEngaged
                  ? vars.defaultProviderName
                  : modelStale
                      ? null
                      : assistant.defaultProviderName,
              clearDefaultProviderName:
                  !vars.defaultsModelEngaged && modelStale,
              defaultToolNames: vars.defaultsToolsEngaged
                  ? vars.defaultToolNames
                  : assistant.defaultToolNames,
              updatedAt: DateTime.now(),
            );
            setDlgState(() => isSaving = true);
            final saved = await ref.read(assistantProvider.notifier)
                .saveAssistantDraft(draft,
                    expectedUpdatedAt: assistant.updatedAt,
                    expectedAssistant: assistant);
            if (!ctx.mounted) return;
            if (!saved) {
              setDlgState(() => isSaving = false);
              ScaffoldMessenger.of(ctx).showSnackBar(
                SnackBar(content: Text(
                  AppLocalizations.of(ctx)!.batchDlgSaveFailed(''),
                )),
              );
              return;
            }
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
            AppLocalizations.of(context)!.mermaidSaveButton,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        );
      },
    ),
  );
  navigator.push(route);
  route.completed.whenComplete(() {
    nameController.dispose();
    promptController.dispose();
    descriptionController.dispose();
    seedController.dispose();
    vars.seedHintStates.dispose();
  });
}
