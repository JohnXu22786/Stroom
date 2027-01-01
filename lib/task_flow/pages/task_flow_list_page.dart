import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:stroom/widgets/island_feedback.dart';
import 'package:stroom/widgets/notification_ball_avoidance.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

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
        title: null,
        actions: [
          IconButton(
            onPressed: () => _showTemplates(context),
            tooltip: strings.taskFlowSampleTemplatesTooltip,
            icon: const Icon(Icons.auto_awesome_outlined),
          ),
        ],
      ),
      floatingActionButton: NotificationAvoidanceObstacle(
        child: FloatingActionButton.extended(
          onPressed: () => _createNewFlow(context, ref),
          icon: const Icon(Icons.add),
          label: ConstrainedText(
            strings.taskFlowUiCreateTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      body: _buildFlowList(flows, cs, context, ref),
    );
  }

  Widget _buildFlowList(
    List<TaskFlowDefinition> flows,
    ColorScheme cs,
    BuildContext context,
    WidgetRef ref,
  ) {
    final strings = AppLocalizations.of(context)!;
    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(taskFlowListProvider.notifier).restoreFromPersistence();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 112),
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 20),
            child: Text(
              strings.taskFlowPageTitle,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (flows.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 24),
              child: Text(
                strings.taskFlowEmptyState,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            )
          else
            for (final flow in flows) _buildFlowCard(flow, cs, context, ref),
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _showTemplates(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings.taskFlowStartFromTemplate,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
          for (final template in localizedTaskFlowTemplates(strings))
            _buildTemplateListRow(context, template),
        ],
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
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final count = strings.taskFlowBlockCount(
                              flow.blocks.length,
                            );
                            final updated = formatRelativeTime(
                              flow.updatedAt,
                              strings,
                            );
                            final baseStyle =
                                Theme.of(context).textTheme.bodySmall ??
                                    const TextStyle();
                            final metadataStyle = baseStyle.copyWith(
                              color: cs.onSurfaceVariant,
                            );
                            final direction = Directionality.of(context);
                            final scaler = MediaQuery.textScalerOf(context);
                            final locale = Localizations.maybeLocaleOf(context);
                            double measure(String value) => (TextPainter(
                                  text: TextSpan(
                                      text: value, style: metadataStyle),
                                  textDirection: direction,
                                  textScaler: scaler,
                                  locale: locale,
                                )..layout())
                                    .width;

                            final countWidth = measure(count);
                            final updatedWidth = measure(updated);
                            final countLabel = ConstrainedText(
                              count,
                              style: metadataStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            );
                            final updatedLabel = ConstrainedText(
                              updated,
                              style: metadataStyle,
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

                            const gap = 8.0;
                            final labelWidth = (constraints.maxWidth - gap)
                                .clamp(0, double.infinity)
                                .toDouble();
                            final updatedSlotWidth =
                                updatedWidth <= labelWidth / 2
                                    ? updatedWidth
                                    : labelWidth / 2;
                            return Row(
                              children: [
                                Expanded(child: countLabel),
                                const SizedBox(width: gap),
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
                        if (flow.description.isNotEmpty)
                          ConstrainedText(
                            flow.description,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: cs.onSurfaceVariant),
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
              if (flow.blocks.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var index = 0;
                            index < flow.blocks.length;
                            index++) ...[
                          if (index > 0) ...[
                            const SizedBox(width: 8),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                          ],
                          _buildBlockPreview(context, flow.blocks[index]),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBlockPreview(BuildContext context, TaskFlowBlock block) {
    final strings = AppLocalizations.of(context)!;
    final definition = block.getDefinition();
    final label = switch (block.typeKey) {
      BlockType.ocr => strings.taskFlowBlockOcr,
      BlockType.asr => strings.taskFlowBlockAsr,
      BlockType.audioSeparation => strings.taskFlowBlockAudioSeparation,
      BlockType.catcatch => strings.taskFlowBlockCatCatch,
      BlockType.tts => strings.taskFlowBlockTts,
      BlockType.chat => strings.taskFlowBlockChat,
      BlockType.custom => definition?.label ?? strings.taskFlowBlockCustom,
    };
    final icon = definition?.icon ?? Icons.account_tree_outlined;
    final color = definition?.color ?? Theme.of(context).colorScheme.primary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _buildTemplateListRow(
    BuildContext context,
    TaskFlowTemplate template,
  ) {
    final colors = Theme.of(context).colorScheme;
    final visual = _templateVisual(template, colors);
    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      elevation: 0,
      color: Colors.transparent,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: visual.plate,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(visual.icon, color: visual.foreground),
        ),
        title: ConstrainedText(
          template.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: ConstrainedText(
          template.description,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: colors.onSurfaceVariant),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
        onTap: () => _openTemplate(context, template),
      ),
    );
  }

  ({IconData icon, Color plate, Color foreground}) _templateVisual(
    TaskFlowTemplate template,
    ColorScheme colors,
  ) {
    if (template.inputType == IOType.audio) {
      return (
        icon: Icons.mic_none_rounded,
        plate: colors.primaryContainer,
        foreground: colors.onPrimaryContainer,
      );
    }
    if (template.blockTypes.contains(BlockType.tts)) {
      return (
        icon: Icons.volume_up_rounded,
        plate: _templateAccentPlate(BlockTypeDefinition.tts.color, colors),
        foreground: colors.onSurface,
      );
    }
    if (template.blockTypes.contains(BlockType.ocr)) {
      return (
        icon: Icons.document_scanner_outlined,
        plate: _templateAccentPlate(BlockTypeDefinition.ocr.color, colors),
        foreground: colors.onSurface,
      );
    }

    final icon = switch (template.inputType) {
      IOType.audio => Icons.mic_none_rounded,
      IOType.image => Icons.image_outlined,
      IOType.text => Icons.text_fields_rounded,
      IOType.video => Icons.video_library_outlined,
      IOType.url => Icons.link_rounded,
      IOType.file => Icons.insert_drive_file_outlined,
      IOType.any => Icons.input_rounded,
    };
    return (
      icon: icon,
      plate: colors.primaryContainer,
      foreground: colors.onPrimaryContainer,
    );
  }

  Color _templateAccentPlate(Color accent, ColorScheme colors) =>
      Color.alphaBlend(
        accent.withValues(alpha: 0.18),
        colors.surfaceContainerHigh,
      );

  void _openTemplate(BuildContext context, TaskFlowTemplate template) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TaskFlowBuilderPage(initialDraft: template.createDraft()),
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
              onTap: () {
                Navigator.pop(ctx);
                ref.read(taskFlowListProvider.notifier).duplicateFlow(flow.id);
                StroomFeedback.show(context,
                    content: Text(AppLocalizations.of(context)!.taskFlowCopied),
                    kind: IslandFeedbackKind.success);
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        final height = MediaQuery.sizeOf(sheetContext).height;
        final strings = AppLocalizations.of(sheetContext)!;
        final templates = localizedTaskFlowTemplates(strings);

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (height * 0.8).clamp(0, 640)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.onSurfaceVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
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
                Text(
                  strings.taskFlowTemplateDraftHint,
                  style: Theme.of(sheetContext)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                for (final template in templates) ...[
                  _buildTemplateCard(
                    sheetContext,
                    template,
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      _openTemplate(context, template);
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ],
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
    final visual = _templateVisual(template, colors);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: visual.plate,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(visual.icon, color: visual.foreground),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          template.name,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          template.description,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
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
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: onPressed,
                    child: ConstrainedText(
                      AppLocalizations.of(context)!.taskFlowUseTemplate,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
