part of 'assistant_selection_page.dart';

Widget _assistantFormDialog({
  required BuildContext context,
  required String title,
  TabBar? tabs,
  required Widget content,
  required VoidCallback onCancel,
  required Widget submit,
  VoidCallback? onRestore,
}) {
  final media = MediaQuery.of(context);
  final compact = media.size.width < 600;
  // Leave room for the active field and tabs above a landscape keyboard.
  final height =
      media.size.height - media.viewInsets.vertical - media.padding.vertical;
  final short = height < 320 * media.textScaler.scale(1);
  final inlineTabs = short && height < 200 && tabs != null;
  final cancelLabel = AppLocalizations.of(context)!.batchDlgCancel;
  const restoreLabel = 'Restore previous prompt';
  final heading = ConstrainedText(
    title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
  final margin = compact ? 8.0 : 24.0;
  // Apply the current keyboard inset directly. Animating from the old portrait
  // inset after rotation can temporarily leave no space for the dialog.
  final dialog = Padding(
    padding: media.viewInsets,
    child: MediaQuery.removeViewInsets(
      context: context,
      removeTop: true,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: AlertDialog(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 840),
        insetPadding: EdgeInsets.symmetric(
          horizontal: margin,
          vertical: short ? 0 : margin,
        ),
        titlePadding: short
            ? const EdgeInsetsDirectional.only(end: 8)
            : const EdgeInsets.fromLTRB(16, 16, 16, 0),
        title: short
            ? Row(
                children: [
                  IconButton(
                    tooltip: cancelLabel,
                    onPressed: onCancel,
                    icon: const Icon(Icons.close),
                  ),
                  Expanded(
                    child: DefaultTextStyle(
                      style: Theme.of(context).textTheme.titleMedium!,
                      child: heading,
                    ),
                  ),
                  if (inlineTabs) Expanded(flex: 3, child: tabs),
                  if (onRestore != null)
                    IconButton(
                      tooltip: restoreLabel,
                      onPressed: onRestore,
                      icon: const Icon(Icons.restore),
                    ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 112),
                    child: submit,
                  ),
                ],
              )
            : heading,
        // Each tab and the create form already inset their own content.
        contentPadding: EdgeInsets.zero,
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!inlineTabs && tabs != null) tabs,
              Expanded(child: content),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        actions: short
            ? null
            : [
                if (onRestore != null)
                  TextButton(
                    onPressed: onRestore,
                    child: const ConstrainedText(
                      restoreLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                TextButton(
                  onPressed: onCancel,
                  child: ConstrainedText(
                    cancelLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                submit,
              ],
      ),
    ),
  );
  return tabs == null
      ? dialog
      : DefaultTabController(length: tabs.tabs.length, child: dialog);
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
/// of an assistant. Used from both [AssistantSelectionPage] and
/// [TopicSelectionPage].
void showAssistantFullEditDialog(
  BuildContext context,
  WidgetRef ref,
  Assistant assistant,
) {
  final nameController = TextEditingController(text: assistant.name);
  final promptController = TextEditingController(text: assistant.prompt);
  String selectedEmoji = assistant.emoji;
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

  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => _assistantFormDialog(
        context: ctx,
        title: AppLocalizations.of(context)!.assistantEditTitle,
        tabs: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.center,
          labelPadding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(ctx).width < 600 ? 8 : 24,
          ),
          indicatorSize: TabBarIndicatorSize.label,
          tabs: [
            Tab(
              child: ConstrainedText(
                AppLocalizations.of(context)!.assistantBasicTab,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tab(
              child: ConstrainedText(
                AppLocalizations.of(context)!.assistantParametersTab,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tab(
              child: ConstrainedText(
                AppLocalizations.of(context)!.assistantDefaultsTab,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: TabBarView(
          children: [
            // ============ Tab 1: 基本设置 ============
            // Emoji is picked through a small square that opens a
            // picker panel, and the prompt editor fills all the
            // remaining height (see [AssistantEditorFields]).
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AssistantEditorFields(
                nameController: nameController,
                descriptionController: descriptionController,
                promptController: promptController,
                selectedEmoji: selectedEmoji,
                onEmojiSelected: (e) => setDlgState(() => selectedEmoji = e),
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
                Navigator.pop(ctx);
              },
        onCancel: () => Navigator.pop(ctx),
        submit: FilledButton(
          onPressed: () {
            final name = nameController.text.trim();
            if (name.isEmpty) return;

            // Update basic info
            ref.read(assistantProvider.notifier).updateAssistant(
                  id: assistant.id,
                  name: name,
                  prompt: promptController.text.trim(),
                  emoji: selectedEmoji,
                  description: descriptionController.text.trim(),
                );

            // Update settings
            ref.read(assistantProvider.notifier).updateAssistantSettings(
                  assistantId: assistant.id,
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
                  reasoningParams: vars.reasoningParams,
                  llmParamOverrides: vars.llmParamOverrides,
                );

            // Update conversation defaults (default model + default tools).
            // Only parts the user actually engaged in the 默认设置 tab are
            // written back: a save that never touched that tab (e.g. a
            // rename) must not silently convert an unconfigured assistant
            // into "configured-empty" (which would switch new topics from
            // auto-enable-all to all-tools-OFF).
            //
            // 记录的默认模型已失效（从供应商配置中删除）时，保存自动清空：
            // 与 tab 的"暂不设置"退化显示保持一致，避免同名模型
            // 重新添加后旧的默认值悄悄复活。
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
            ref.read(assistantProvider.notifier).updateAssistantDefaults(
                  id: assistant.id,
                  defaultModelName: vars.defaultsModelEngaged
                      ? vars.defaultModelName
                      : modelStale
                          ? null
                          : assistant.defaultModelName,
                  defaultModelId: vars.defaultsModelEngaged
                      ? vars.defaultModelId
                      : modelStale
                          ? null
                          : assistant.defaultModelId,
                  defaultProviderName: vars.defaultsModelEngaged
                      ? vars.defaultProviderName
                      : modelStale
                          ? null
                          : assistant.defaultProviderName,
                  // 默认工具集合：仅在用户改过（engaged）时写入；
                  // 从未配置的助手保持 null（新话题自动启用全部工具）。
                  // "恢复未配置"入口（clearDefaultToolNames）已随
                  // 取消配置按钮移除，UI 不再产生 null 回调。
                  defaultToolNames: vars.defaultsToolsEngaged
                      ? vars.defaultToolNames
                      : assistant.defaultToolNames,
                );

            Navigator.pop(ctx);
          },
          child: ConstrainedText(
            AppLocalizations.of(context)!.mermaidSaveButton,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    ),
  );
}
