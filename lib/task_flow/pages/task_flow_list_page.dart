import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';

import '../../l10n/app_localizations.dart';
import '../../pages/unified_task_list/task_utils.dart';
import '../models/block_type_definition.dart';
import '../models/io_type.dart';
import '../models/task_flow_definition.dart';
import '../models/task_flow_templates.dart';
import '../providers/task_flow_provider.dart';
import 'task_flow_builder_page.dart';

/// Page that lists all saved task flows.
///
/// Shows each flow with its name, description, block count, and last update.
/// Long-press for context menu (edit, duplicate, delete).
/// Tap to go to the execution page.
class TaskFlowListPage extends ConsumerWidget {
  const TaskFlowListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flows = ref.watch(taskFlowListProvider);
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          strings.taskFlowPageTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () => _showTemplates(context),
            tooltip: strings.taskFlowSampleTemplatesTooltip,
            icon: const Icon(Icons.auto_awesome_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _createNewFlow(context, ref),
        child: const Icon(Icons.add),
      ),
      body: flows.isEmpty
          ? _buildEmptyState(cs, context)
          : _buildFlowList(flows, cs, context, ref),
    );
  }

  Widget _buildEmptyState(ColorScheme cs, BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.account_tree_outlined,
            size: 72,
            color: cs.onSurfaceVariant.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 16),
          Text(
            AppLocalizations.of(context)!.taskFlowEmptyState,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => _showTemplates(context),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: ConstrainedText(
              AppLocalizations.of(context)!.taskFlowStartFromTemplate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFlowList(
    List<TaskFlowDefinition> flows,
    ColorScheme cs,
    BuildContext context,
    WidgetRef ref,
  ) {
    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(taskFlowListProvider.notifier).restoreFromPersistence();
      },
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
        itemCount: flows.length,
        itemBuilder: (_, i) {
          final flow = flows[i];
          return _buildFlowCard(flow, cs, context, ref);
        },
      ),
    );
  }

  Widget _buildFlowCard(
    TaskFlowDefinition flow,
    ColorScheme cs,
    BuildContext context,
    WidgetRef ref,
  ) {
    final strings = AppLocalizations.of(context)!;
    final defs = flow.blocks.map((block) {
      final definition = block.getDefinition();
      if (definition == null) return block.typeKey.name;
      return switch (block.typeKey) {
        BlockType.ocr => strings.taskFlowBlockOcr,
        BlockType.asr => strings.taskFlowBlockAsr,
        BlockType.audioSeparation => strings.taskFlowBlockAudioSeparation,
        BlockType.catcatch => strings.taskFlowBlockCatCatch,
        BlockType.tts => strings.taskFlowBlockTts,
        BlockType.chat => strings.taskFlowBlockChat,
        BlockType.custom => definition.label,
      };
    }).join(' → ');

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant, width: 0.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  TaskFlowBuilderPage(flowId: flow.id, startInRunMode: true),
            ),
          );
        },
        onLongPress: () => _showContextMenu(context, ref, flow),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.account_tree,
                      size: 20,
                      color: cs.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedText(
                          flow.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (flow.description.isNotEmpty)
                          ConstrainedText(
                            flow.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_vert),
                    tooltip: AppLocalizations.of(context)!.taskFlowActions,
                    onPressed: () => _showContextMenu(context, ref, flow),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Block chain preview
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.layers,
                          size: 14,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final count = strings.taskFlowBlockCount(
                                flow.blocks.length,
                              );
                              final updated = formatRelativeTime(
                                flow.updatedAt,
                                strings,
                              );
                              final defaultStyle =
                                  DefaultTextStyle.of(context).style;
                              final countStyle = defaultStyle.merge(
                                TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                ),
                              );
                              final updatedStyle = defaultStyle.merge(
                                TextStyle(
                                  fontSize: 10,
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              );
                              final direction = Directionality.of(context);
                              final scaler = MediaQuery.textScalerOf(context);
                              final locale = Localizations.maybeLocaleOf(
                                context,
                              );
                              double measure(String text, TextStyle style) =>
                                  (TextPainter(
                                    text: TextSpan(text: text, style: style),
                                    textDirection: direction,
                                    textScaler: scaler,
                                    locale: locale,
                                  )..layout())
                                      .width;

                              final countWidth = measure(count, countStyle);
                              final updatedWidth =
                                  measure(updated, updatedStyle);
                              final countLabel = ConstrainedText(
                                count,
                                style: countStyle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              );
                              final updatedLabel = ConstrainedText(
                                updated,
                                style: updatedStyle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                              );

                              if (countWidth + updatedWidth <=
                                  constraints.maxWidth) {
                                return Row(
                                  children: [
                                    countLabel,
                                    const Spacer(),
                                    updatedLabel,
                                  ],
                                );
                              }

                              final gap = constraints.maxWidth >= 8 ? 8.0 : 0.0;
                              final labelWidth = constraints.maxWidth - gap;
                              final updatedSlotWidth =
                                  updatedWidth <= labelWidth / 2
                                      ? updatedWidth
                                      : labelWidth / 2;
                              return Row(
                                children: [
                                  Expanded(child: countLabel),
                                  SizedBox(width: gap),
                                  SizedBox(
                                    width: updatedSlotWidth,
                                    child: Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: updatedLabel,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    if (defs.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      ConstrainedText(
                        defs,
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.primary,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showContextMenu(
    BuildContext context,
    WidgetRef ref,
    TaskFlowDefinition flow,
  ) {
    showModalBottomSheet(
      context: context,
      constraints: modalBottomSheetWidthConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .onSurfaceVariant
                    .withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: const Icon(Icons.edit, size: 22),
              title: Text(AppLocalizations.of(context)!.taskFlowEdit),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TaskFlowBuilderPage(flowId: flow.id),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.content_copy, size: 22),
              title: Text(AppLocalizations.of(context)!.taskFlowCopy),
              onTap: () async {
                Navigator.pop(ctx);
                final copy = await ref
                    .read(taskFlowListProvider.notifier)
                    .duplicateFlow(flow.id);
                if (copy == null || !context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(AppLocalizations.of(context)!.taskFlowCopied),
                  ),
                );
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                size: 22,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                AppLocalizations.of(context)!.taskFlowDelete,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () {
                Navigator.pop(ctx);
                showDialog(
                  context: context,
                  builder: (dCtx) => AlertDialog(
                    title: ConstrainedText(
                      AppLocalizations.of(context)!.taskFlowConfirmDelete,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    content: Text(
                      AppLocalizations.of(context)!
                          .taskFlowConfirmDeleteBody(flow.name),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx),
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.systemAssistantCancel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(dCtx);
                          ref
                              .read(taskFlowListProvider.notifier)
                              .removeFlow(flow.id);
                        },
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.taskFlowDelete,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _createNewFlow(BuildContext context, WidgetRef ref) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const TaskFlowBuilderPage()),
    );
  }

  void _showTemplates(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      constraints: modalBottomSheetWidthConstraints(context),
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        final height = MediaQuery.sizeOf(sheetContext).height;
        final isPhone = MediaQuery.sizeOf(sheetContext).width < 600;
        final strings = AppLocalizations.of(sheetContext)!;
        final templates = localizedTaskFlowTemplates(strings);

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height * 0.86),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.onSurfaceVariant.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (isPhone) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.taskFlowChooseTemplate,
                            style: Theme.of(sheetContext)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: strings.builtInPromptClose,
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            strings.taskFlowTemplateIntroduction,
                            style: Theme.of(sheetContext)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          strings.taskFlowTemplateCount(templates.length),
                          style: Theme.of(sheetContext)
                              .textTheme
                              .labelMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ] else
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.taskFlowChooseTemplate,
                                style: Theme.of(sheetContext)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                strings.taskFlowTemplateIntroduction,
                                style: Theme.of(sheetContext)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          strings.taskFlowTemplateCount(templates.length),
                          style: Theme.of(sheetContext)
                              .textTheme
                              .labelMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        IconButton(
                          tooltip: strings.builtInPromptClose,
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: templates.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (_, index) {
                        final template = templates[index];
                        return _buildTemplateCard(
                          sheetContext,
                          template,
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => TaskFlowBuilderPage(
                                  initialDraft: template.createDraft(),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            strings.taskFlowTemplateDraftHint,
                            style: Theme.of(sheetContext)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTemplateCard(
    BuildContext context,
    TaskFlowTemplate template, {
    required VoidCallback onPressed,
  }) {
    final colors = Theme.of(context).colorScheme;

    final icon = switch (template.inputType) {
      IOType.audio => Icons.mic_none_rounded,
      IOType.image => Icons.image_outlined,
      IOType.text => Icons.text_fields_rounded,
      IOType.video => Icons.video_library_outlined,
      IOType.url => Icons.link_rounded,
      IOType.file => Icons.insert_drive_file_outlined,
      IOType.any => Icons.input_rounded,
    };

    final isPhone = MediaQuery.sizeOf(context).width < 600;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: isPhone
          ? InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onPressed,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(icon, color: colors.onPrimaryContainer),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            template.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      template.description,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 16,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            template.requirements,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonal(
                        onPressed: onPressed,
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.taskFlowUseTemplate,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              onTap: onPressed,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: colors.onPrimaryContainer),
              ),
              title: Text(
                template.name,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      template.description,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 16,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            template.requirements,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              trailing: FilledButton.tonal(
                onPressed: onPressed,
                child: ConstrainedText(
                  AppLocalizations.of(context)!.taskFlowUseTemplate,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
    );
  }
}
