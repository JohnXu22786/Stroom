part of 'chat_composer_widget.dart';

extension _ChatComposerBuildSectionsExt on ChatComposerWidgetState {
  /// ── Pending attachments row (reorderable) ──
  Widget _buildPendingAttachmentsRow() {
    final l10n = AppLocalizations.of(context)!;
    final attachmentCount = _pendingAttachments.length;
    final hasCameraPreview = _cameraCapturePreview != null;
    final previewOffset = hasCameraPreview ? 1 : 0;
    return Container(
      height: 56 + MediaQuery.textScalerOf(context).scale(40),
      padding: const EdgeInsets.only(left: 12, top: 8),
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        itemCount:
            attachmentCount + previewOffset + _pendingAttachmentImports.length,
        onReorderItem: (oldIndex, newIndex) {
          if (oldIndex < attachmentCount) {
            _onReorderPendingAttachment(
              oldIndex,
              (hasCameraPreview && newIndex > attachmentCount
                      ? newIndex - previewOffset
                      : newIndex)
                  .clamp(0, attachmentCount),
            );
          }
        },
        itemBuilder: (ctx, i) {
          if (hasCameraPreview && i == attachmentCount) {
            return Padding(
              key: const ValueKey('camera_capture_preview_item'),
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox.square(
                key: _cameraPreviewDestinationKey,
                dimension: 56,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    _cameraCapturePreview!,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            );
          }
          if (i >= attachmentCount + previewOffset) {
            final pending =
                _pendingAttachmentImports[i - attachmentCount - previewOffset];
            final cs = Theme.of(ctx).colorScheme;
            return Container(
              key: ValueKey('pending_import_${pending.id}'),
              constraints: const BoxConstraints(maxWidth: 300),
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 24,
                    child: pending.saving
                        ? CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: l10n.chatLoadingConversation,
                          )
                        : Icon(
                            Icons.insert_drive_file_outlined,
                            color: cs.error,
                          ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 128,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedText(
                          pending.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (pending.error != null)
                          Text(
                            l10n.chatAttachmentImportFailed(
                              l10n.chatCannotLoadFile,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: cs.error, fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: pending.error != null
                        ? l10n.actionRetry
                        : MaterialLocalizations.of(ctx).deleteButtonTooltip,
                    onPressed: () => pending.error != null
                        ? _retryPendingAttachmentImport(pending.id)
                        : _removePendingAttachmentImport(pending.id),
                    icon: Icon(
                      pending.error != null ? Icons.refresh : Icons.close,
                      color: pending.error != null
                          ? cs.error
                          : cs.onSurfaceVariant,
                    ),
                  ),
                  if (pending.error != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: MaterialLocalizations.of(ctx)
                          .deleteButtonTooltip,
                      onPressed: () =>
                          _removePendingAttachmentImport(pending.id),
                      icon: Icon(Icons.close, color: cs.onSurfaceVariant),
                    ),
                ],
              ),
            );
          }
          final att = _pendingAttachments[i];
          return _PendingAttachmentDragStartListener(
            key: ValueKey('pending_att_${att.id}'),
            index: i,
            child: ImageSaveProgress(
              saving: _savingImages.containsKey(att.id),
              child: FilePreviewChip(
                attachment: att,
                imageBytes:
                    _savingImages[att.id]?.bytes ?? _pendingImageBytes[att.id],
                onRemove: () => _removePendingAttachment(i),
                onTap: () => _onTapPendingAttachment(i),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildChipsSettingsRow({
    required ColorScheme cs,
    required bool isStreaming,
    required bool hasText,
    required bool hasAttachments,
  }) {
    final reasoningEnabled = ref.watch(reasoningEnabledProvider);
    final reasoningEffortEnabled = ref.watch(reasoningEffortEnabledProvider);
    final reasoningParamValues = ref.watch(reasoningParamValuesProvider);

    // Find the effort param (推理力度) from widget.reasoningParams.
    // Legacy models without the isEffortParam flag fall back to the first
    // non-toggle param (pre-flag semantics).
    final effortParam = findEffortParam(widget.reasoningParams);
    final hasUsableReasoningToggle = widget.reasoningParams.any(
      (param) => param.isReasoningToggle && param.isFilledToggle,
    );

    // Show the selected effort whenever its independent control is enabled.
    // Custom reasoning selections can activate the chip color independently
    // from the global reasoning switch.
    final hasActiveEffort =
        reasoningEffortEnabled && effortParam?.isUsable == true;
    final String reasoningLabel;
    if (hasActiveEffort &&
        effortParam != null &&
        effortParam.paramName.trim().isNotEmpty &&
        (reasoningParamValues[effortParam.paramName]?.isNotEmpty ?? false)) {
      reasoningLabel = reasoningParamValues[effortParam.paramName]!;
    } else {
      reasoningLabel = AppLocalizations.of(context)!.chatReasoning;
    }

    // ═══════════════════════════════════════════════════════════
    // Tool chip: accent color (indigo) when tools enabled, grey when disabled
    // ═══════════════════════════════════════════════════════════
    const Color toolAccentColor = Color(0xFF6366F1);
    // 徽标只统计当前可选择（显示）的工具：MCP 总开关关闭时，
    // 已启用但被隐藏的 MCP 工具不计入（运行时启用集保留保存的偏好，这里
    // 仅做展示层过滤，避免把隐藏的工具从对话偏好中抹掉）。
    final visibleEnabledTools = pruneUnselectableToolNames(
      enabledNames: widget.enabledTools,
      selectableTools: widget.mcpTools,
    );
    final bool noToolsEnabled = visibleEnabledTools.isEmpty;
    final Color toolColor = noToolsEnabled ? Colors.grey : toolAccentColor;
    final int? toolBadgeCount = noToolsEnabled
        ? null
        : visibleEnabledTools.length;

    // ═══════════════════════════════════════════════════════════
    // Custom params chip reflects both configured CustomParam values and
    // reasoning extras, which remain available in this same panel.
    // ═══════════════════════════════════════════════════════════
    final customParamValues = ref.watch(customParamValuesProvider);
    final activeConfiguredCustomParamsCount = widget.customParams.where((
      param,
    ) {
      final selected = customParamValues != null
          ? customParamValues.containsKey(param.paramName)
                ? param.type == 'json'
                      ? param.defaultValue
                      : customParamValues[param.paramName] ?? ''
                : ''
          : param.type == 'json'
          ? param.defaultValue
          : param.options.isNotEmpty
          ? param.options.first
          : param.optionOrder.isEmpty && param.defaultValue.trim().isNotEmpty
          ? param.defaultValue
          : param.type == 'boolean'
          ? 'true'
          : '';
      final isSelectable =
          param.options.isNotEmpty ||
          param.optionOrder.isNotEmpty ||
          param.type == 'boolean' ||
          (param.optionOrder.isEmpty && param.defaultValue.trim().isNotEmpty);
      return param.paramName.trim().isNotEmpty &&
          isSelectable &&
          selected.isNotEmpty;
    }).length;
    final activeReasoningCustomParamsCount = widget.reasoningParams
        .where(
          (param) =>
              !param.isReasoningToggle &&
              !param.isEffortParam &&
              param.paramName.trim().isNotEmpty &&
              param.isUsable &&
              (reasoningParamValues[param.paramName]?.isNotEmpty ?? false),
        )
        .length;
    final hasActiveReasoningCustomParams = activeReasoningCustomParamsCount > 0;
    final hasActiveReasoningToggle =
        reasoningEnabled && hasUsableReasoningToggle;
    final reasoningColor =
        (hasActiveReasoningToggle ||
            hasActiveEffort ||
            hasActiveReasoningCustomParams)
        ? Colors.purple
        : Colors.grey;
    final activeCustomParamsCount =
        activeConfiguredCustomParamsCount + activeReasoningCustomParamsCount;
    final bool hasActiveCustomParams = activeCustomParamsCount > 0;
    final Color customParamsColor = hasActiveCustomParams
        ? toolAccentColor
        : Colors.grey;
    final int? customParamsBadgeCountOrNull = hasActiveCustomParams
        ? activeCustomParamsCount
        : null;

    final l = AppLocalizations.of(context)!;
    final index = widget.selectedModelIndex;
    final selected = index >= 0 && index < widget.modelNames.length
        ? widget.modelNames[index]
        : '';
    final model = widget.availableModels.elementAtOrNull(index);
    final label = model == null ? selected : _modelLabel(model);
    // Rebuild the menu from the current provider values after Back so the
    // tools count and reasoning status reflect changes made in subpanels.
    _openAddMenu = () => _showAttachmentPicker((ctx) {
      void open(VoidCallback panel) {
        Navigator.pop(ctx);
        panel();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SettingsChip(
            icon: Icons.psychology_outlined,
            label: l.chatReasoningSettings,
            status: hasActiveReasoningToggle
                ? l.providerEnabled
                : l.providerDisabled,
            color: hasActiveReasoningToggle ? Colors.purple : Colors.grey,
            onTap: () =>
                open(() => _showReasoningPanel(back: () => _openAddMenu())),
          ),
          const SizedBox(height: 8),
          _SettingsChip(
            icon: Icons.tune,
            label: l.chatCustomParameters,
            color: customParamsColor,
            onTap: () =>
                open(() => _showCustomParamsPanel(back: () => _openAddMenu())),
            badgeCount: customParamsBadgeCountOrNull,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _SettingsChip(
                  icon: Icons.auto_awesome_outlined,
                  label: l.chatSkills,
                  color: _selectedSkillIds.isEmpty ? cs.outline : cs.primary,
                  badgeCount: _selectedSkillIds.isEmpty
                      ? null
                      : _selectedSkillIds.length,
                  status: _selectedSkillIds.isEmpty
                      ? null
                      : l.chatSkillsSizeEstimate(_selectedSkillSizeEstimate),
                  enabled: widget.skillIds.isNotEmpty,
                  onTap: () => open(() async {
                    final selected = await SkillPicker.show(
                      context,
                      _selectedSkillIds,
                      allowedIds: widget.skillIds.toSet(),
                    );
                    if (selected != null) {
                      final selectedIds = selected
                          .where(widget.skillIds.contains)
                          .toList();
                      try {
                        final skills = await SkillToolService.availableSkills();
                        if (!mounted) return;
                        final estimate = skills
                            .where((skill) => selectedIds.contains(skill.id))
                            .fold<int>(
                              0,
                              (size, skill) =>
                                  size + SkillToolService.bodyFor(skill).length,
                            );
                        _setSelectedSkillIds(
                          selectedIds,
                          sizeEstimate: estimate,
                        );
                      } catch (_) {
                        if (mounted) {
                          _setSelectedSkillIds(selectedIds);
                        }
                      }
                    }
                  }),
                ),
              ),
              if (_selectedSkillIds.isNotEmpty)
                IconButton(
                  tooltip: l.chatSkillsClear,
                  onPressed: () {
                    _dismissOwnedPanels();
                    _clearSelectedSkillIds();
                  },
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _SettingsChip(
            icon: Icons.build_outlined,
            label: l.chatTools,
            color: toolColor,
            onTap: () =>
                open(() => _showToolsPanel(back: () => _openAddMenu())),
            badgeCount: toolBadgeCount,
          ),
        ],
      );
    });
    return Row(
      children: [
        IconButton.filledTonal(
          focusNode: _addButtonFocusNode,
          style: IconButton.styleFrom(
            backgroundColor: cs.onSurface.withValues(alpha: .055),
            foregroundColor: cs.primary,
          ),
          key: const ValueKey('chat-add'),
          tooltip: l.chatAddMenu,
          icon: const Icon(Icons.add),
          onPressed: _openAddMenu,
        ),
        Expanded(
          child: Row(
            children: [
              Flexible(
                flex: 3,
                child: ModelNameChip(
                  key: const ValueKey('chat-model'),
                  displayName: label,
                  color: cs.primary,
                  onTap: _showModelPanel,
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                flex: 2,
                child: _SettingsChip(
                  icon: Icons.expand_more,
                  label: reasoningLabel,
                  color: reasoningColor,
                  dropdown: true,
                  onTap:
                      hasActiveEffort &&
                          effortParam != null &&
                          effortParam.options.length > 1
                      ? () => _showEffortSlider(effortParam, reasoningLabel)
                      : _showReasoningPanel,
                ),
              ),
            ],
          ),
        ),
        if (isStreaming)
          _buildCompactSendStop(cs, true)
        else
          IconButton.filled(
            icon: const Icon(Icons.arrow_upward_rounded, size: 21),
            style: IconButton.styleFrom(
              disabledBackgroundColor: cs.primary.withValues(alpha: .58),
              disabledForegroundColor: cs.onPrimary,
            ),
            tooltip: AppLocalizations.of(context)!.actionSend,
            onPressed:
                widget.canSubmit?.call() != false &&
                    _savingImages.isEmpty &&
                    _pendingAttachmentImports.isEmpty &&
                    (hasText || hasAttachments)
                ? () => _handleSubmitted(_textController.text)
                : null,
          ),
      ],
    );
  }

  /// ── Edit mode row ──
  /// Keeps the edit action and its cancel control visible under the warning.
  Widget _buildEditModeCapsule({required ColorScheme cs}) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 12, top: 6, bottom: 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: ChatComposerWidgetState._editWarningFadeOutDuration,
            builder: (context, value, child) =>
                Opacity(opacity: value, child: child),
            child: Container(
              key: const Key('editModeCapsule'),
              width: constraints.maxWidth,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Row(
                children: [
                  Icon(Icons.edit_outlined, size: 20, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ConstrainedText(
                      AppLocalizations.of(context)!.chatEditMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: cs.primary,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('editModeCancelButton'),
                    onPressed: widget.onEditCancel,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (constraints.maxWidth * .35).clamp(
                          48.0,
                          140.0,
                        ),
                      ),
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.actionCancel,
                        maxLines: 1,
                        style: TextStyle(color: cs.primary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// ── Edit data-loss warning pill ──
  /// Replaces the edit capsule in its row while visible: re-sending the
  /// edit deletes this message and everything below it. Shown immediately
  /// on edit entry when the warning is armed, centered in the capsule's
  /// row, fading in on entry. Dismissed by the auto-hide countdown or the
  /// close button — both set [fadingOut], which fades the pill out first;
  /// the edit capsule fades back in once the pill is removed.
  Widget _buildEditWarningPill({
    required ColorScheme cs,
    required bool fadingOut,
    double? maxTextHeight,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (maxTextHeight != null) {
          final textPainter =
              TextPainter(
                text: TextSpan(
                  text: AppLocalizations.of(context)!.chatEditWarning,
                  style: DefaultTextStyle.of(context).style.merge(
                    TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout(
                maxWidth: (constraints.maxWidth - 96).clamp(
                  1.0,
                  double.infinity,
                ),
              );
          _updateEditWarningScrollableText(textPainter.height > maxTextHeight);
        }
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: Padding(
              padding: const EdgeInsets.only(
                left: 12,
                right: 12,
                top: 4,
                bottom: 0,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: IgnorePointer(
                      ignoring: fadingOut,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: fadingOut ? 1 : 0,
                          end: fadingOut ? 0 : 1,
                        ),
                        duration: fadingOut
                            ? ChatComposerWidgetState
                                  ._editWarningFadeOutDuration
                            : ChatComposerWidgetState
                                  ._editWarningFadeInDuration,
                        builder: (context, value, child) =>
                            Opacity(opacity: value, child: child),
                        child: Container(
                          key: const Key('editWarningPill'),
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.max,
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 16,
                                color: cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: maxTextHeight == null
                                    ? Text(
                                        AppLocalizations.of(context)!
                                            .chatEditWarning,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: cs.onSurface,
                                        ),
                                      )
                                    : ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxHeight: maxTextHeight,
                                        ),
                                        child: SingleChildScrollView(
                                          key: const Key(
                                            'editWarningTextScrollView',
                                          ),
                                          child: Text(
                                            AppLocalizations.of(context)!
                                                .chatEditWarning,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                              color: cs.onSurface,
                                            ),
                                          ),
                                        ),
                                      ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: AppLocalizations.of(context)!
                                    .actionClose,
                                child: GestureDetector(
                                  onTap: _dismissEditWarning,
                                  // Small padding around the close icon (see the
                                  // capsule's comment).
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.close,
                                      key: const Key('editWarningCloseButton'),
                                      size: 16,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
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

  /// ── Input row ──
  Widget _buildInputRow({
    required ColorScheme cs,
    required bool compact,
    required bool isStreaming,
  }) {
    if (compact) {
      final inputHeight = MediaQuery.textScalerOf(context)
          .scale(48)
          .clamp(48.0, 96.0)
          .toDouble();
      return Row(
        children: [
          IconButton.filledTonal(
            key: const ValueKey('chat-add'),
            focusNode: _addButtonFocusNode,
            tooltip: AppLocalizations.of(context)!.chatAddMenu,
            onPressed: _openAddMenu,
            icon: const Icon(Icons.add),
          ),
          Expanded(
            child: SizedBox(
              key: const ValueKey('chat-input-hit-target'),
              height: inputHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _focusNode.requestFocus,
                child: Center(
                  child: TextField(
                    key: _inputTextFieldKey,
                    controller: _textController,
                    focusNode: _focusNode,
                    readOnly: _sendingSkillMessage,
                    groupId: chatComposerTapRegionGroupId,
                    textInputAction: _isMobile(context)
                        ? TextInputAction.newline
                        : TextInputAction.send,
                    textAlign: TextAlign.start,
                    textAlignVertical: TextAlignVertical.center,
                    onChanged: _onTextChanged,
                    minLines: 1,
                    maxLines: 1,
                    decoration: InputDecoration(
                      isCollapsed: true,
                      hintText: AppLocalizations.of(context)!.chatMessageHint,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _buildCompactSendStop(cs, isStreaming),
        ],
      );
    }
    return TextField(
      key: _inputTextFieldKey,
      controller: _textController,
      focusNode: _focusNode,
      readOnly: _sendingSkillMessage,
      // Part of the chat-composer tap region group: taps on the
      // message list (grouped via [TextFieldTapRegion] on the page)
      // are treated as inside the input, so they do not blur the
      // composer while the user reads/scrolls the list.
      groupId: chatComposerTapRegionGroupId,
      textInputAction: _isMobile(context)
          ? TextInputAction.newline
          : TextInputAction.send,
      onSubmitted: null,
      onChanged: _onTextChanged,
      minLines: 1,
      maxLines: 4,
      decoration: InputDecoration(
        hintText: AppLocalizations.of(context)!.chatMessageHint,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
        filled: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 10,
        ),
        suffixIcon: IconButton(
          icon: Icon(Icons.fullscreen, size: 20, color: cs.primary),
          tooltip: AppLocalizations.of(context)!.chatFullscreenEdit,
          onPressed: _showComposerFullscreenEditor,
        ),
        suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 0),
      ),
    );
  }

  Widget _buildCompactSendStop(ColorScheme cs, bool isStreaming) {
    final l10n = AppLocalizations.of(context)!;
    final enabled =
        widget.canSubmit?.call() != false &&
        _savingImages.isEmpty &&
        _pendingAttachmentImports.isEmpty &&
        (_textController.text.trim().isNotEmpty ||
            _pendingAttachments.isNotEmpty);
    final label = isStreaming ? l10n.chatStopGeneration : l10n.actionSend;
    const stopCircle = Color(0xFF99B4EF);
    const stopSquare = Color(0xFF111E39);
    return Semantics(
      button: true,
      enabled: isStreaming ? widget.onStop != null : enabled,
      label: label,
      child: Tooltip(
        message: label,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey(isStreaming ? 'chat-stop' : 'chat-send'),
              customBorder: const CircleBorder(),
              onTap: isStreaming
                  ? widget.onStop
                  : enabled
                  ? () => _handleSubmitted(_textController.text)
                  : null,
              child: Center(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isStreaming
                        ? stopCircle
                        : enabled
                        ? cs.primary
                        : cs.surfaceContainerHighest,
                  ),
                  child: Center(
                    child: isStreaming
                        ? Container(
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(
                              color: stopSquare,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          )
                        : Icon(
                            Icons.arrow_upward_rounded,
                            size: 21,
                            color: enabled ? cs.onPrimary : cs.onSurfaceVariant,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 待发附件芯片的拖拽启动监听器：长按 [kDragSortDelay]（280ms）即开始
/// 拖拽。
///
/// Flutter 自带的 [ReorderableDelayedDragStartListener] 固定使用
/// kLongPressTimeout（500ms），长按体感偏慢且与全应用其余拖拽排序的
/// 手感不一致（DragSortArea 胶囊/行/网格 280ms、OCR 页 300ms）——发送顺序
/// 对 API 请求有意义，用户需要能快速重排附件，因此改用全应用统一的
/// 短延迟。
class _PendingAttachmentDragStartListener
    extends ReorderableDelayedDragStartListener {
  const _PendingAttachmentDragStartListener({
    super.key,
    required super.index,
    required super.child,
  });

  @override
  MultiDragGestureRecognizer createRecognizer() {
    return DelayedMultiDragGestureRecognizer(
      debugOwner: this,
      delay: kDragSortDelay,
    );
  }
}
