import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';

import '../../models/assistant.dart';
import 'skill_picker.dart';
import '../../utils/emojis.dart';
import '../../widgets/llm/assistant_avatar.dart';

import '../../widgets/constrained_text.dart';

class AssistantCard extends StatelessWidget {
  final Assistant assistant;
  final VoidCallback onTap;

  /// 卡片右上角 ⋮ 按钮按下回调：打开编辑/删除菜单。
  /// （长按手势已让给拖拽排序，见 AssistantSelectionPage。）
  final VoidCallback onMenu;

  /// 卡片按下时使用的淡色高亮，并由拖拽占位/浮层延续。
  final Color? pressHighlightColor;

  const AssistantCard({
    super.key,
    required this.assistant,
    required this.onTap,
    required this.onMenu,
    this.pressHighlightColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      elevation: 0,
      color: isDark ? cs.surfaceContainerHigh : cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: cs.outlineVariant.withValues(alpha: 0.5),
          width: 0.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        highlightColor: pressHighlightColor,
        child: Stack(
          // Keep the card content bounded by the full card size so the
          // centered column retains the grid cell's vertical constraints.
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AssistantAvatar(assistant: assistant, size: 56),
                  const SizedBox(height: 12),
                  ConstrainedText(
                    assistant.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (assistant.description.isNotEmpty)
                    ConstrainedText(
                      assistant.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            // 右上角菜单按钮：内部的点击优先于卡片 InkWell 的 onTap
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                icon: Icon(
                  Icons.more_vert,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
                tooltip: AppLocalizations.of(context)!.assistantMoreActions,
                onPressed: onMenu,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small square showing the current emoji. Tapping it opens the emoji
/// picker panel ([CategorizedEmojiPicker]). Replaces the
/// always-visible inline picker in the assistant editors so the dialog can
/// give more space to the system prompt field.
class EmojiAvatarButton extends StatelessWidget {
  final String selectedEmoji;
  final ValueChanged<String> onEmojiSelected;
  final double size;

  const EmojiAvatarButton({
    super.key,
    required this.selectedEmoji,
    required this.onEmojiSelected,
    this.size = 48,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Tooltip(
      message: AppLocalizations.of(context)!.assistantChooseEmoji,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _showPickerPanel(context),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: cs.primaryContainer.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                selectedEmoji,
                style: TextStyle(fontSize: size * 0.5),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showPickerPanel(BuildContext context) {
    final isPhone = MediaQuery.sizeOf(context).shortestSide < 600;
    if (isPhone) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        builder: (ctx) {
          final height = (MediaQuery.sizeOf(ctx).height * 0.78)
              .clamp(0.0, 600.0)
              .toDouble();
          return SizedBox(
            height: height,
            child: _EmojiPickerPanel(
              selectedEmoji: selectedEmoji,
              onClose: () => Navigator.pop(ctx),
              onEmojiSelected: (emoji) {
                onEmojiSelected(emoji);
                Navigator.pop(ctx);
              },
            ),
          );
        },
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: SizedBox(
          width: 400,
          height: 360,
          child: _EmojiPickerPanel(
            selectedEmoji: selectedEmoji,
            onClose: () => Navigator.pop(ctx),
            onEmojiSelected: (emoji) {
              onEmojiSelected(emoji);
              Navigator.pop(ctx);
            },
          ),
        ),
      ),
    );
  }
}

class _EmojiPickerPanel extends StatelessWidget {
  final String selectedEmoji;
  final VoidCallback onClose;
  final ValueChanged<String> onEmojiSelected;

  const _EmojiPickerPanel({
    required this.selectedEmoji,
    required this.onClose,
    required this.onEmojiSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: ConstrainedText(
                  l10n.assistantChooseEmoji,
                  style: theme.textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: l10n.batchDlgCancel,
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: CategorizedEmojiPicker(
              selectedEmoji: selectedEmoji,
              onEmojiSelected: onEmojiSelected,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared form for the assistant create/edit dialogs: emoji square + name
/// row, description, and the system prompt editor.
///
/// Keep the same scroll view and fields mounted when the keyboard opens.
/// The prompt fills spare height and the form scrolls at its minimum height.
class AssistantEditorFields extends StatelessWidget {
  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final TextEditingController promptController;
  final String selectedEmoji;
  final ValueChanged<String> onEmojiSelected;
  final bool autofocusName;
  final String? nameHint;
  final String? descriptionHint;
  final String? nameError;
  final ValueChanged<String>? onNameChanged;
  final List<String> skillIds;
  final ValueChanged<List<String>>? onSkillIdsChanged;
  final String? defaultModelSummary;
  final String? toolsSummary;
  final VoidCallback? onDefaultsTap;
  final Widget? advancedContent;

  const AssistantEditorFields({
    super.key,
    required this.nameController,
    required this.descriptionController,
    required this.promptController,
    required this.selectedEmoji,
    required this.onEmojiSelected,
    this.autofocusName = false,
    this.nameHint,
    this.descriptionHint,
    this.nameError,
    this.onNameChanged,
    this.skillIds = const [],
    this.onSkillIdsChanged,
    this.defaultModelSummary,
    this.toolsSummary,
    this.onDefaultsTap,
    this.advancedContent,
  });

  Widget _promptField(BuildContext context, AppLocalizations strings) => TextField(
        controller: promptController,
        decoration: InputDecoration(
          label: ConstrainedText(
            strings.builtInPromptSystemPromptHeading,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
          ),
          alignLabelWithHint: true,
        ),
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        keyboardType: TextInputType.multiline,
      );

  @override
  Widget build(BuildContext context) {
    final fields = <Widget>[
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmojiAvatarButton(
            selectedEmoji: selectedEmoji,
            onEmojiSelected: onEmojiSelected,
            size: 64,
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.assistantChooseEmoji,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
      const SizedBox(height: 16),
      _AssistantEditorHintField(
        controller: nameController,
        hint: nameHint,
        autofocus: autofocusName,
        decoration: InputDecoration(
          label: ConstrainedText(
            AppLocalizations.of(context)!.assistantNameLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          border: const OutlineInputBorder(),
          errorText: nameError,
        ),
        onChanged: onNameChanged,
      ),
      const SizedBox(height: 12),
      _AssistantEditorHintField(
        controller: descriptionController,
        hint: descriptionHint,
        maxLines: 2,
        decoration: InputDecoration(
          label: ConstrainedText(
            AppLocalizations.of(context)!.assistantDescriptionOptional,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 12),
    ];

    return LayoutBuilder(
      builder: (context, bounds) {
        // Rotation can shrink the viewport while the keyboard inset decreases.
        // In that case EditableText does not automatically reveal the caret.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          final focus = FocusManager.instance.primaryFocus?.context;
          if (focus?.findAncestorWidgetOfExactType<AssistantEditorFields>() !=
              this) {
            return;
          }
          final input = focus?.findAncestorStateOfType<EditableTextState>();
          if (input != null && input.widget.controller.selection.isValid) {
            input.bringIntoView(input.widget.controller.selection.extent);
          }
        });
        // Scroll the vertical insets away before clipping a scaled input line.
        const padding = EdgeInsets.only(top: 12, bottom: 16);
        return SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
                  ...fields,
                  SizedBox(
                    height: 142,
                    child: _promptField(
                      context,
                      AppLocalizations.of(context)!,
                    ),
                  ),
                  if (onSkillIdsChanged != null ||
                      (defaultModelSummary != null && toolsSummary != null)) ...[
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: const EdgeInsets.only(left: 8, right: 4),
                      title: Text(
                        AppLocalizations.of(context)!.assistantCapabilitiesTitle,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: Theme.of(context).colorScheme.primary,
                            ),
                      ),
                      trailing: const Icon(Icons.tune),
                    ),
                    Card(
                      margin: EdgeInsets.zero,
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      child: Column(
                        children: [
                          if (onSkillIdsChanged != null)
                            ListTile(
                              minTileHeight: 54,
                              title: Text(AppLocalizations.of(context)!
                                  .assistantSkillsTitle),
                              subtitle: Text(
                                skillIds.isEmpty
                                    ? AppLocalizations.of(context)!
                                        .assistantNoDefault
                                    : AppLocalizations.of(context)!
                                        .assistantSelectedSkillCount(
                                        '${skillIds.length}',
                                      ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                final selected = await SkillPicker.show(
                                  context,
                                  skillIds,
                                );
                                if (selected != null) {
                                  onSkillIdsChanged!(selected);
                                }
                              },
                            ),
                          if (defaultModelSummary != null &&
                              toolsSummary != null) ...[
                            ListTile(
                              minTileHeight: 54,
                              title: Text(AppLocalizations.of(context)!
                                  .assistantDefaultModelTitle),
                              subtitle: Text(
                                defaultModelSummary!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: onDefaultsTap,
                            ),
                            ListTile(
                              minTileHeight: 54,
                              title: Text(AppLocalizations.of(context)!
                                  .assistantDefaultToolsTitle),
                              subtitle: Text(
                                toolsSummary!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: onDefaultsTap,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (advancedContent != null)
                    ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                      title: Text(
                        AppLocalizations.of(context)!.assistantParametersTab,
                      ),
                      children: [advancedContent!],
                    ),
            ],
          ),
        );
      },
    );
  }
}

class _AssistantEditorHintField extends StatefulWidget {
  final TextEditingController controller;
  final String? hint;
  final InputDecoration decoration;
  final int? maxLines;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  const _AssistantEditorHintField({
    required this.controller,
    required this.hint,
    required this.decoration,
    this.maxLines,
    this.autofocus = false,
    this.onChanged,
  });

  @override
  State<_AssistantEditorHintField> createState() =>
      _AssistantEditorHintFieldState();
}

class _AssistantEditorHintFieldState extends State<_AssistantEditorHintField> {
  final _hintStates = MaterialStatesController();

  @override
  void dispose() {
    _hintStates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hint = widget.hint;
    return Semantics(
      hint: hint,
      child: TextField(
        controller: widget.controller,
        onChanged: widget.onChanged,
        statesController: _hintStates,
        decoration: widget.decoration.copyWith(
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.primary,
              width: 1,
            ),
          ),
          hint: hint == null
              ? null
              : ExcludeSemantics(
                  child: ConstrainedInputHint(
                    hint,
                    statesController: _hintStates,
                    maxLines: widget.maxLines ?? 1,
                  ),
                ),
        ),
        maxLines: widget.maxLines,
        autofocus: widget.autofocus,
      ),
    );
  }
}

class CategorizedEmojiPicker extends StatelessWidget {
  final String selectedEmoji;
  final ValueChanged<String> onEmojiSelected;

  const CategorizedEmojiPicker({
    super.key,
    required this.selectedEmoji,
    required this.onEmojiSelected,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final categories = EmojiCategories.categories;

    return DefaultTabController(
      length: categories.length,
      child: Column(
        children: [
          SizedBox(
            height: 44,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelPadding: const EdgeInsets.symmetric(horizontal: 10),
              indicatorSize: TabBarIndicatorSize.label,
              tabs: categories.map((cat) {
                return Tab(
                  child: ConstrainedText(
                    _emojiCategoryLabel(l10n, cat.type),
                    style: const TextStyle(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: TabBarView(
              children: categories.map((cat) {
                return GridView.builder(
                  padding: const EdgeInsets.only(top: 4),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 8,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                    childAspectRatio: 1,
                  ),
                  itemCount: cat.emojis.length,
                  itemBuilder: (ctx, index) {
                    final e = cat.emojis[index];
                    final isSelected = e == selectedEmoji;
                    return Semantics(
                      button: true,
                      selected: isSelected,
                      label: e,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onEmojiSelected(e),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isSelected ? cs.primaryContainer : null,
                            borderRadius: BorderRadius.circular(8),
                            border: isSelected
                                ? Border.all(color: cs.primary)
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              e,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

String _emojiCategoryLabel(AppLocalizations l10n, EmojiCategoryType category) =>
    switch (category) {
      EmojiCategoryType.smileys => l10n.emojiCategorySmileys,
      EmojiCategoryType.people => l10n.emojiCategoryPeople,
      EmojiCategoryType.animals => l10n.emojiCategoryAnimals,
      EmojiCategoryType.food => l10n.emojiCategoryFood,
      EmojiCategoryType.activities => l10n.emojiCategoryActivities,
      EmojiCategoryType.travel => l10n.emojiCategoryTravel,
      EmojiCategoryType.objects => l10n.emojiCategoryObjects,
      EmojiCategoryType.symbols => l10n.emojiCategorySymbols,
      EmojiCategoryType.flags => l10n.emojiCategoryFlags,
    };
