import 'package:flutter/material.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';

import '../models/block_type_definition.dart';
import '../models/io_type.dart';
import '../models/task_flow_definition.dart';
import '../models/task_flow_chain_editor.dart';
import '../models/flow_temporary_output.dart';
import '../utils/task_flow_localization.dart';
import 'flow_block_card.dart';
import '../../l10n/app_localizations.dart';

import '../../widgets/constrained_text.dart';

class BlockChainEditor extends StatelessWidget {
  final List<TaskFlowBlock> blocks;
  final IOType inputType;
  final void Function(IOType type) onInputTypeChanged;
  final void Function(BlockType typeKey) onAddBlock;
  final void Function(int index) onEditBlock;
  final void Function(int index) onDeleteBlock;
  final void Function(int index, BlockType typeKey) onReplaceBlock;
  final void Function(int index, BlockType typeKey)? onInsertBlock;
  final void Function(int index)? onDuplicateBlock;
  final void Function(int index, int destination)? onMoveBlock;
  final String? selectedBlockId;
  final ValueChanged<bool>? onTemporaryOutputsChanged;
  final void Function(int index, bool enabled)? onTemporaryOutputChanged;
  final Widget? editorHeader;

  const BlockChainEditor({
    super.key,
    required this.blocks,
    required this.inputType,
    required this.onInputTypeChanged,
    required this.onAddBlock,
    required this.onEditBlock,
    required this.onDeleteBlock,
    required this.onReplaceBlock,
    this.onInsertBlock,
    this.onDuplicateBlock,
    this.onMoveBlock,
    this.selectedBlockId,
    this.onTemporaryOutputsChanged,
    this.onTemporaryOutputChanged,
    this.editorHeader,
  });

  /// The types users can pick for the initial input — text/audio/image/
  /// video only (URLs are text; the internal file/any markers are not
  /// user-selectable).
  static const List<IOType> _inputTypeOptions = IOType.userSelectable;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final issues = TaskFlowChainEditor.validateConnections(blocks, inputType);
    final markerLabelPainter = TextPainter(
      text: TextSpan(
        text: '${blocks.length}',
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final timelineGutterWidth = markerLabelPainter.width + 12 > 48
        ? markerLabelPainter.width + 12
        : 48.0;
    final temporaryOutputIndices = [
      for (var index = 0; index < blocks.length; index++)
        if (isFlowTemporaryOutputEligible(blocks, index)) index,
    ];
    final temporaryOutputCount = temporaryOutputIndices
        .where((index) => isFlowTemporaryOutputEnabled(blocks[index]))
        .length;
    final bool? allTemporary = temporaryOutputIndices.isEmpty
        ? false
        : temporaryOutputCount == temporaryOutputIndices.length
            ? true
            : temporaryOutputCount == 0
                ? false
                : null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            children: [
              if (editorHeader != null) editorHeader!,
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings.taskFlowUiProcessingSteps,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      '${blocks.length}',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              CustomPaint(
                painter: _TimelineRailPainter(
                  Theme.of(context).colorScheme.outlineVariant,
                  Directionality.of(context),
                  timelineGutterWidth,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildInitialInputCard(context, timelineGutterWidth),
                    if (blocks.isNotEmpty && onInsertBlock != null)
                      _buildInsertControl(context, 0, timelineGutterWidth),
                    ...List.generate(blocks.length, (index) {
                      final block = blocks[index];
                      final displayIndex = index + 1;
                      final isLast = index == blocks.length - 1;
                      return Column(
                        key: ValueKey(block.id),
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: timelineGutterWidth,
                                child: Center(
                                  child: _buildTimelineMarker(
                                    context,
                                    '$displayIndex',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: FlowBlockCard(
                                  block: block,
                                  index: displayIndex,
                                  isFirst: index == 0,
                                  isLast: isLast,
                                  onTemporaryOutputChanged:
                                      isFlowTemporaryOutputEligible(
                                              blocks, index)
                                          ? (enabled) =>
                                              onTemporaryOutputChanged?.call(
                                                  index, enabled)
                                          : null,
                                  selected: selectedBlockId == block.id,
                                  validationMessage: (() {
                                    final issue = issues
                                        .where((issue) =>
                                            issue.blockId == block.id)
                                        .firstOrNull;
                                    return issue == null
                                        ? null
                                        : localizedChainIssueMessage(
                                            issue,
                                            blocks,
                                            inputType,
                                            strings,
                                          );
                                  })(),
                                  onTap: () => onEditBlock(index),
                                  onSettings: () => onEditBlock(index),
                                  onReplace: () =>
                                      _showReplaceBlockSheet(context, index),
                                  onDelete: () => onDeleteBlock(index),
                                  onDuplicate: onDuplicateBlock == null
                                      ? null
                                      : () => onDuplicateBlock!(index),
                                  onMoveUp: index == 0 || onMoveBlock == null
                                      ? null
                                      : () => onMoveBlock!(index, index - 1),
                                  onMoveDown: isLast || onMoveBlock == null
                                      ? null
                                      : () => onMoveBlock!(index, index + 1),
                                  onInsertBefore: onInsertBlock == null
                                      ? null
                                      : () => _showAddBlockSheet(
                                            context,
                                            insertIndex: index,
                                          ),
                                  onInsertAfter: onInsertBlock == null
                                      ? null
                                      : () => _showAddBlockSheet(
                                            context,
                                            insertIndex: index + 1,
                                          ),
                                ),
                              ),
                            ],
                          ),
                          if (onInsertBlock != null && !isLast)
                            _buildInsertControl(
                              context,
                              index + 1,
                              timelineGutterWidth,
                            ),
                        ],
                      );
                    }),
                  ],
                ),
              ),
              if (temporaryOutputIndices.isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildTemporaryOutputControl(context, allTemporary),
              ],
            ],
          ),
        ),
        _buildBottomBar(
          context,
        ),
      ],
    );
  }

  Widget _buildTemporaryOutputControl(
    BuildContext context,
    bool? value,
  ) {
    return Tooltip(
      message: AppLocalizations.of(context)!.taskFlowUiTemporaryCleanupTooltip,
      child: Row(
        children: [
          Checkbox(
            tristate: true,
            value: value,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: onTemporaryOutputsChanged == null
                ? null
                : (_) =>
                    onTemporaryOutputsChanged!(value == true ? false : true),
          ),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.taskFlowUiTemporaryFiles,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }

  double _measureTextWidth(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.localeOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  Widget _buildInitialInputCard(
    BuildContext context,
    double timelineGutterWidth,
  ) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final typeDropdown = DropdownButtonHideUnderline(
      child: DropdownButton<IOType>(
        dropdownColor: StroomMenuStyle.surface(context),
        borderRadius: StroomMenuStyle.borderRadius,
        value: inputType.userFacing,
        isDense: true,
        isExpanded: true,
        icon: Icon(Icons.keyboard_arrow_down, color: cs.primary),
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: cs.primary,
            ),
        onChanged: (type) {
          if (type != null) onInputTypeChanged(type);
        },
        items: _inputTypeOptions.map((type) {
          return DropdownMenuItem(
            value: type,
            child: ConstrainedText(
              localizedIoTypeLabel(type, strings),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }).toList(),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: timelineGutterWidth,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: Center(
                  child: Container(
                    width: 1,
                    color: cs.outlineVariant,
                  ),
                ),
              ),
              _buildTimelineMarker(context, '0'),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final theme = Theme.of(context).textTheme;
                  final label = strings.taskFlowUiInitialInput
                      .replaceFirst(RegExp(r'^0\.?\s*'), '');
                  final labelWidth =
                      _measureTextWidth(context, label, theme.titleSmall!);
                  final optionWidth = _inputTypeOptions
                      .map((type) => _measureTextWidth(
                          context,
                          localizedIoTypeLabel(type, strings),
                          theme.labelLarge!))
                      .reduce((a, b) => a > b ? a : b);
                  final dropdownWidth = (optionWidth + 32).clamp(
                      84.0, constraints.maxWidth.clamp(84.0, double.infinity));
                  final stackType = constraints.maxWidth <
                      52 + labelWidth + 8 + dropdownWidth;
                  final showIcon = !stackType || constraints.maxWidth >= 240;
                  final helper = Text(strings.taskFlowUiUserFlowInput,
                      style: theme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant));
                  final leading = Row(
                    children: [
                      if (showIcon)
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.input,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      if (showIcon) const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            if (!stackType) ...[
                              const SizedBox(height: 2),
                              helper
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                  if (stackType) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        leading,
                        const SizedBox(height: 4),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: SizedBox(
                              width: dropdownWidth, child: typeDropdown),
                        ),
                        const SizedBox(height: 4),
                        helper,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: leading),
                      const SizedBox(width: 4),
                      SizedBox(width: dropdownWidth, child: typeDropdown),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTimelineMarker(BuildContext context, String label) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: Theme.of(context).textTheme.labelLarge,
      ),
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
  ) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;

    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(top: BorderSide(color: cs.outlineVariant, width: 0.5)),
        ),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: () => _showAddBlockSheet(context),
            icon: Icon(Icons.add, color: cs.onSecondaryContainer),
            label: ConstrainedText(
              strings.taskFlowUiAddBlock,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: cs.onSecondaryContainer),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: cs.secondaryContainer,
              foregroundColor: cs.onSecondaryContainer,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInsertControl(
    BuildContext context,
    int index,
    double timelineGutterWidth,
  ) {
    final compatible = _insertionCandidates(index).isNotEmpty;
    return Row(
      children: [
        SizedBox(
          width: timelineGutterWidth,
          child: Column(
            children: [
              Container(
                width: 1,
                height: 8,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              IconButton(
                key: ValueKey('insert-block-$index'),
                onPressed: compatible
                    ? () => _showAddBlockSheet(context, insertIndex: index)
                    : null,
                icon: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: compatible
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.add,
                    size: 16,
                    color: compatible
                        ? Theme.of(context).colorScheme.onPrimaryContainer
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                tooltip: compatible
                    ? AppLocalizations.of(context)!
                        .taskFlowUiInsertBlockBefore(index + 1)
                    : AppLocalizations.of(context)!
                        .taskFlowUiIncompatibleAdjacentBlocks,
                constraints:
                    const BoxConstraints.tightFor(width: 48, height: 48),
                padding: EdgeInsets.zero,
              ),
              Container(
                width: 1,
                height: 8,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(child: SizedBox.shrink()),
      ],
    );
  }

  List<BlockTypeDefinition> _insertionCandidates(int index) {
    final previousBlock = index == 0 ? null : blocks[index - 1];
    final previousTypes = previousBlock?.possibleOutputTypes ??
        (index == 0 ? [inputType] : const <IOType>[]);
    final next = index == blocks.length
        ? null
        : blocks[index].getDefinition()?.inputType;
    if (previousTypes.isEmpty || (index < blocks.length && next == null)) {
      return const [];
    }
    return BlockTypeDefinition.getReplacementCandidatesForOutputs(
      prevOutputs: previousTypes,
      nextInput: next,
    );
  }

  void _showAddBlockSheet(BuildContext context, {int? insertIndex}) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;

    final insertionIndex = insertIndex ?? blocks.length;
    final availableTypes = _insertionCandidates(insertionIndex);
    final previousBlock =
        insertionIndex == 0 ? null : blocks[insertionIndex - 1];
    final previousLabel = insertionIndex == 0
        ? localizedIoTypeLabel(inputType, strings)
        : localizedIoTypeDisplayLabel(
            previousBlock?.outputTypeLabel ?? strings.taskFlowUiUnknown,
            strings,
          );
    final next = insertionIndex == blocks.length
        ? null
        : blocks[insertionIndex].getDefinition()?.inputType;

    showModalBottomSheet(
      context: context,
      constraints: modalBottomSheetWidthConstraints(context),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.45,
        minChildSize: 0.3,
        maxChildSize: 0.7,
        expand: false,
        builder: (scrollCtx, scrollController) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                insertIndex == null
                    ? AppLocalizations.of(context)!.taskFlowUiChooseBlock
                    : AppLocalizations.of(context)!.taskFlowUiInsertBlock,
                style: Theme.of(scrollCtx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                '${insertionIndex == 0 ? strings.taskFlowUiInitialInput : strings.taskFlowUiPreviousOutput}: $previousLabel'
                '${next == null ? '' : strings.taskFlowUiNextStepNeeds(localizedIoTypeLabel(next, strings))}',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              if (availableTypes.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      AppLocalizations.of(context)!.taskFlowUiNoCompatibleBlock,
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    children: availableTypes
                        .map(
                          (type) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _buildBlockTypeOption(
                              type,
                              cs,
                              ctx,
                              null,
                              insertIndex: insertIndex,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Shows the replace-block sheet for the block at [index].
  ///
  /// Only chain-compatible candidates are offered (same or compatible
  /// input/output types) — arbitrary reordering would break the chain.
  void _showReplaceBlockSheet(BuildContext context, int index) {
    final cs = Theme.of(context).colorScheme;
    final block = blocks[index];
    final previousBlock = index == 0 ? null : blocks[index - 1];
    final previousTypes = previousBlock?.possibleOutputTypes ??
        (index == 0 ? [inputType] : const [IOType.any]);
    final nextInput = index == blocks.length - 1
        ? null
        : (blocks[index + 1].getDefinition()?.inputType ?? IOType.any);
    final candidates = BlockTypeDefinition.getReplacementCandidatesForOutputs(
      prevOutputs: previousTypes,
      nextInput: nextInput,
      exclude: block.typeKey,
    );

    showModalBottomSheet(
      context: context,
      constraints: modalBottomSheetWidthConstraints(context),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.45,
        minChildSize: 0.3,
        maxChildSize: 0.7,
        expand: false,
        builder: (scrollCtx, scrollController) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                AppLocalizations.of(context)!.taskFlowUiReplaceBlock,
                style: Theme.of(scrollCtx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                AppLocalizations.of(context)!.taskFlowUiBlockCompatibility,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              if (candidates.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      AppLocalizations.of(context)!.taskFlowUiNoCompatibleBlock,
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    children: candidates
                        .map(
                          (type) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _buildBlockTypeOption(type, cs, ctx, index),
                          ),
                        )
                        .toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBlockTypeOption(
    BlockTypeDefinition type,
    ColorScheme cs,
    BuildContext ctx,
    int? replaceIndex, {
    int? insertIndex,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant, width: 0.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Navigator.pop(ctx);
          if (replaceIndex != null) {
            onReplaceBlock(replaceIndex, type.typeKey);
          } else if (insertIndex != null && onInsertBlock != null) {
            onInsertBlock!(insertIndex, type.typeKey);
          } else {
            onAddBlock(type.typeKey);
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: type.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(type.icon, size: 20, color: type.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      localizedBlockTypeLabel(type, AppLocalizations.of(ctx)!),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${localizedIoTypeLabel(type.inputType, AppLocalizations.of(ctx)!)} → ${type.possibleOutputTypes.map((output) => localizedIoTypeLabel(output, AppLocalizations.of(ctx)!)).join(', ')}',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                replaceIndex != null
                    ? Icons.swap_horiz
                    : Icons.add_circle_outline,
                size: 20,
                color: cs.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineRailPainter extends CustomPainter {
  const _TimelineRailPainter(
    this.color,
    this.textDirection,
    this.gutterWidth,
  );

  final Color color;
  final TextDirection textDirection;
  final double gutterWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final x = textDirection == TextDirection.ltr
        ? gutterWidth / 2
        : size.width - gutterWidth / 2;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
  }

  @override
  bool shouldRepaint(_TimelineRailPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.gutterWidth != gutterWidth;
}
