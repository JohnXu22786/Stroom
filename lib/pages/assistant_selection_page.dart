import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/assistant.dart';
import '../providers/assistant_provider.dart';
import '../providers/chat_manager_provider.dart';
import '../providers/provider_config.dart';
import '../services/chat_adapter.dart' show resolveModelRef;
import '../widgets/code_editor_field.dart';
import '../widgets/drag_sort_area.dart';
import 'assistant/assistant_defaults_tab.dart';
import 'assistant/assistant_shared.dart';
import 'assistant/built_in_prompt_selector.dart';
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

/// First page in the chat flow: select an assistant.
/// Displays assistants in a grid of cards, similar to Cherry Studio's design.
class AssistantSelectionPage extends ConsumerWidget {
  const AssistantSelectionPage({super.key, this.onSelect});

  final ValueChanged<Assistant>? onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assistants = ref.watch(assistantProvider);
    final isLoading = ref.watch(assistantInitialLoadProvider).isLoading;
    final cs = Theme.of(context).colorScheme;
    final pressHighlightColor = cs.primary.withValues(alpha: 0.02);
    final dragHighlightColor = cs.primary.withValues(alpha: 0.06);

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: ConstrainedText(
          AppLocalizations.of(context)!.taskFlowUiChooseAssistant,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: cs.surface,
        actions: [
          IconButton(
            // A storefront icon conveys that this entry opens the
            // built-in assistant "market".
            icon: const Icon(Icons.storefront),
            tooltip: AppLocalizations.of(context)!.builtInPromptMarketTitle,
            onPressed: () => showBuiltInPromptSelector(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: AppLocalizations.of(context)!.assistantCreateNew,
            onPressed: () => showCreateAssistantDialog(context, ref),
          ),
        ],
      ),
      body: isLoading
          ? TickerMode(
              enabled: TickerMode.of(context) && ChatTabVisibility.of(context),
              child: const Center(child: CircularProgressIndicator()),
            )
          : assistants.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.smart_toy_outlined,
                        size: 64,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context)!.assistantEmptyState,
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        icon: const Icon(Icons.add),
                        label: ConstrainedText(
                          AppLocalizations.of(context)!.assistantCreate,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () =>
                            showCreateAssistantDialog(context, ref),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 与话题页一致的提示文案：新加入的长按拖拽手势需要被发现
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Center(
                          child: Text(
                            AppLocalizations.of(context)!.assistantReorderHint,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                      ),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          const maxCrossAxisExtent = 220.0;
                          const crossAxisSpacing = 12.0;
                          const defaultAspectRatio = 0.85;
                          final columns = math.max(
                            1,
                            (constraints.maxWidth /
                                    (maxCrossAxisExtent + crossAxisSpacing))
                                .ceil(),
                          );
                          final cellWidth = (constraints.maxWidth -
                                  (columns - 1) * crossAxisSpacing) /
                              columns;
                          final textScaler = MediaQuery.textScalerOf(context);
                          final scaledContentHeight = 56 +
                              12 +
                              textScaler.scale(15) * 1.2 +
                              4 +
                              textScaler.scale(12) * 1.2 * 2 +
                              32 +
                              28 * (textScaler.scale(1) - 1).clamp(0, 1);
                          final cellHeight = math.max(
                            cellWidth / defaultAspectRatio,
                            scaledContentHeight,
                          );

                          return DragSortArea(
                            // Keep the familiar grid proportions at 1× while
                            // making enough vertical room for enlarged text.
                            wrap: false,
                            grid: true,
                            gridMaxCrossAxisExtent: maxCrossAxisExtent,
                            gridCrossAxisSpacing: crossAxisSpacing,
                            gridMainAxisSpacing: 12,
                            gridChildAspectRatio: cellWidth / cellHeight,
                            dragDelay: const Duration(milliseconds: 600),
                            dragHighlightColor: dragHighlightColor,
                            draggedItemOpacity: 0.88,
                            values: [for (final a in assistants) a.id],
                            onReorder: (from, to) => ref
                                .read(assistantProvider.notifier)
                                .reorderAssistant(from, to),
                            itemBuilder: (context, index, id) {
                              final assistant = assistants[index];
                              return AssistantCard(
                                assistant: assistant,
                                pressHighlightColor: pressHighlightColor,
                                onTap: () => _onAssistantSelected(
                                  context,
                                  ref,
                                  assistant,
                                ),
                                // 长按已让给拖拽排序，编辑/删除入口移到卡片右上角 ⋮
                                onMenu: () => _showAssistantMenu(
                                  context,
                                  ref,
                                  assistant,
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ),
    );
  }

  void _onAssistantSelected(
    BuildContext context,
    WidgetRef ref,
    Assistant assistant,
  ) {
    if (onSelect != null) {
      onSelect!(assistant);
      return;
    }
    // Set the selected assistant
    ref.read(selectedAssistantIdProvider.notifier).state = assistant.id;
    // Navigate to topic selection within the chat tab's nested navigator
    Navigator.of(context).pushNamed('/topic-selection');
  }

  static void showCreateAssistantDialog(
    BuildContext context,
    WidgetRef ref, {
    ValueChanged<Assistant>? onCreated,
  }) {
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
              toolsSummary:
                  defaultsToolsEngaged && defaultToolNames != null
                      ? AppLocalizations.of(ctx)!.assistantEnabledToolCount(
                          '${defaultToolNames!.length}',
                          '${defaultToolNames!.length}',
                        )
                      : AppLocalizations.of(ctx)!
                          .assistantUnconfiguredToolsHelp,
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
            onPressed: isSaving ? null : () async {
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
              final saved = await ref.read(assistantProvider.notifier)
                  .saveAssistantDraft(created);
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

  void _showAssistantMenu(
    BuildContext context,
    WidgetRef ref,
    Assistant assistant,
  ) {
    showModalBottomSheet(
      context: context,
      constraints: modalBottomSheetWidthConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(AppLocalizations.of(context)!.imagePreviewEdit),
              onTap: () {
                Navigator.pop(ctx);
                showAssistantFullEditDialog(context, ref, assistant);
              },
            ),
            if (!assistant.official)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(
                  AppLocalizations.of(context)!.fileManagerDelete,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showDeleteAssistantConfirmation(context, ref, assistant);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showDeleteAssistantConfirmation(
    BuildContext context,
    WidgetRef ref,
    Assistant assistant,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.assistantDeleteTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          AppLocalizations.of(context)!
              .assistantDeleteConfirmation(assistant.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              AppLocalizations.of(context)!.batchDlgCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () {
              ref
                  .read(assistantProvider.notifier)
                  .deleteAssistant(assistant.id);
              Navigator.pop(ctx);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerDelete,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
