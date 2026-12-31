import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/task_flow_definition.dart';
import '../models/flow_temporary_output.dart';
import '../utils/task_flow_localization.dart';
import '../../l10n/app_localizations.dart';

import '../../widgets/constrained_text.dart';

/// A card representing a single block in the task flow builder.
///
/// Shows the block's icon, localized label, and input/output types. Tap opens
/// the parameter editor; the overflow menu contains insertion, replacement,
/// temporary-output, duplication, movement, and deletion actions.
///
/// When [readOnly] is true, the settings, replace and delete buttons are
/// hidden.
class FlowBlockCard extends ConsumerWidget {
  final TaskFlowBlock block;
  final int index;
  final bool isFirst;
  final bool isLast;
  final bool readOnly;
  final VoidCallback? onTap;
  final VoidCallback? onSettings;
  final VoidCallback? onReplace;
  final VoidCallback? onDelete;
  final VoidCallback? onDuplicate;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onInsertBefore;
  final VoidCallback? onInsertAfter;
  final String? validationMessage;
  final bool selected;
  final ValueChanged<bool>? onTemporaryOutputChanged;

  const FlowBlockCard({
    super.key,
    required this.block,
    required this.index,
    this.isFirst = false,
    this.isLast = false,
    this.readOnly = false,
    this.onTap,
    this.onSettings,
    this.onReplace,
    this.onDelete,
    this.onDuplicate,
    this.onMoveUp,
    this.onMoveDown,
    this.onInsertBefore,
    this.onInsertAfter,
    this.validationMessage,
    this.selected = false,
    this.onTemporaryOutputChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final def = block.getDefinition();
    final temporaryOutput =
        !isLast && hasFileOutput(block) && isFlowTemporaryOutputEnabled(block);

    if (def == null) {
      return _buildUnknownBlock(context, cs);
    }

    final localizedInput = localizedIoTypeLabel(def.inputType, strings);
    final localizedOutput = block.followsDownstreamOutput
        ? strings.taskFlowOutputVideoAudioDownstream
        : localizedIoTypeDisplayLabel(block.outputTypeLabel, strings);

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: validationMessage != null
              ? cs.error
              : selected
                  ? cs.primary
                  : Colors.transparent,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: def.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(def.icon, size: 20, color: def.color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ConstrainedText(
                      localizedBlockTypeLabel(def, strings),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: cs.onSurface,
                          ),
                    ),
                  ),
                  if (!readOnly)
                    IconButton(
                      icon: const Icon(Icons.tune),
                      onPressed: onSettings ?? onTap,
                      tooltip: strings.taskFlowUiSetParameters,
                    ),
                  if (!readOnly) _buildMenu(context, temporaryOutput),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                strings.taskFlowUiInputOutput(localizedInput, localizedOutput),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (validationMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  validationMessage!,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnknownBlock(BuildContext context, ColorScheme cs) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isFirst) ...[
          Icon(Icons.arrow_downward, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(height: 4),
        ],
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.error.withValues(alpha: 0.4), width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.warning_amber, size: 20, color: cs.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.of(context)!
                            .taskFlowUiUnknownBlockType(block.typeKey.name),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: cs.error,
                        ),
                      ),
                      Text(
                        validationMessage ??
                            AppLocalizations.of(context)!
                                .taskFlowUiBlockUnregistered,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!readOnly) _buildMenu(context, false),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMenu(BuildContext context, bool temporaryOutput) {
    final canChangeTemporary = !readOnly && onTemporaryOutputChanged != null;
    final callbacks = <int, VoidCallback?>{
      0: onInsertBefore,
      1: onInsertAfter,
      2: onDuplicate,
      3: onMoveUp,
      4: onMoveDown,
      5: onReplace,
      6: onDelete,
      7: canChangeTemporary
          ? () => onTemporaryOutputChanged!(!temporaryOutput)
          : null,
    };
    return PopupMenuButton<int>(
      tooltip: AppLocalizations.of(context)!.taskFlowUiStepActions(index),
      icon: const Icon(Icons.more_vert),
      onSelected: (action) => callbacks[action]?.call(),
      itemBuilder: (_) => [
        if (callbacks[0] != null || callbacks[1] != null) ...[
          _menuItem(
            0,
            AppLocalizations.of(context)!.taskFlowUiInsertBefore,
            callbacks[0],
          ),
          _menuItem(
            1,
            AppLocalizations.of(context)!.taskFlowUiInsertAfter,
            callbacks[1],
          ),
        ],
        _menuItem(
          2,
          AppLocalizations.of(context)!.taskFlowUiCopyBlock,
          callbacks[2],
        ),
        _menuItem(
          3,
          isFirst
              ? AppLocalizations.of(context)!.taskFlowUiMoveUpDisabled
              : AppLocalizations.of(context)!.taskFlowUiMoveUp,
          callbacks[3],
        ),
        _menuItem(
          4,
          isLast
              ? AppLocalizations.of(context)!.taskFlowUiMoveDownDisabled
              : AppLocalizations.of(context)!.taskFlowUiMoveDown,
          callbacks[4],
        ),
        _menuItem(
          5,
          AppLocalizations.of(context)!.taskFlowUiReplaceBlock,
          callbacks[5],
        ),
        if (canChangeTemporary)
          CheckedPopupMenuItem<int>(
            value: 7,
            checked: temporaryOutput,
            child: ConstrainedText(
              AppLocalizations.of(context)!.taskFlowUiTemporary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (callbacks[6] != null) const PopupMenuDivider(),
        _menuItem(
          6,
          AppLocalizations.of(context)!.taskFlowUiDeleteBlock,
          callbacks[6],
        ),
      ],
    );
  }

  PopupMenuItem<int> _menuItem(
    int action,
    String label,
    VoidCallback? callback,
  ) =>
      PopupMenuItem(
        value: action,
        enabled: callback != null,
        child: ConstrainedText(label,
            maxLines: 1, overflow: TextOverflow.ellipsis),
      );
}
