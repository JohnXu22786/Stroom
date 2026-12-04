part of 'chat_composer_widget.dart';

extension _ChatComposerBuildSectionsExt on ChatComposerWidgetState {
  /// ── Pending attachments row (reorderable) ──
  Widget _buildPendingAttachmentsRow() {
    return Container(
      height: 80,
      padding: const EdgeInsets.only(left: 12, top: 8),
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        itemCount: _pendingAttachments.length,
        onReorderItem: _onReorderPendingAttachment,
        itemBuilder: (ctx, i) {
          final att = _pendingAttachments[i];
          return _PendingAttachmentDragStartListener(
            key: ValueKey('pending_att_${att.id}'),
            index: i,
            child: FilePreviewChip(
              attachment: att,
              imageBytes: _pendingImageBytes[att.id],
              onRemove: () => _removePendingAttachment(i),
              onTap: () => _onTapPendingAttachment(i),
            ),
          );
        },
      ),
    );
  }

  /// ── Settings row (model, tools, reasoning) ──
  /// Uses Wrap so tags use their natural width and flow to the next
  /// line when they don't fit side-by-side. ModelNameChip is constrained
  /// to at most the full row width; SettingsChip bounds its label within
  /// the chip so model-provided reasoning option values cannot overflow.
  Widget _buildChipsSettingsRow({
    required ColorScheme cs,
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
    final int? toolBadgeCount =
        noToolsEnabled ? null : visibleEnabledTools.length;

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
                  : param.optionOrder.isEmpty &&
                          param.defaultValue.trim().isNotEmpty
                      ? param.defaultValue
                      : param.type == 'boolean'
                          ? 'true'
                          : '';
      final isSelectable = param.options.isNotEmpty ||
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
    final reasoningColor = (hasActiveReasoningToggle ||
            hasActiveEffort ||
            hasActiveReasoningCustomParams)
        ? Colors.purple
        : Colors.grey;
    final activeCustomParamsCount =
        activeConfiguredCustomParamsCount + activeReasoningCustomParamsCount;
    final bool hasActiveCustomParams = activeCustomParamsCount > 0;
    final Color customParamsColor =
        hasActiveCustomParams ? toolAccentColor : Colors.grey;
    final int? customParamsBadgeCountOrNull =
        hasActiveCustomParams ? activeCustomParamsCount : null;

    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: hasAttachments ? 0 : 6,
        bottom: 0,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Leave 4px horizontal margin for "留边" within the settings area.
          final maxTagWidth = constraints.maxWidth - 4;
          return Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxTagWidth),
                child: ModelNameChip(
                  displayName: (widget.modelNames.isNotEmpty &&
                          widget.selectedModelIndex >= 0 &&
                          widget.selectedModelIndex < widget.modelNames.length)
                      ? widget.modelNames[widget.selectedModelIndex]
                      : '',
                  color: Colors.teal,
                  onTap: _showModelPanel,
                ),
              ),
              if (widget.onAccountOverrideTap != null)
                Semantics(
                  selected: widget.accountOverrideName != null,
                  child: SettingsChip(
                    icon: Icons.account_circle_outlined,
                    label: widget.accountOverrideName ??
                        AppLocalizations.of(context)!.llmAccountLabel,
                    color: widget.accountOverrideName == null
                        ? cs.onSurfaceVariant
                        : cs.secondary,
                    onTap: widget.onAccountOverrideTap!,
                  ),
                ),
              _SettingsChip(
                icon: Icons.build_outlined,
                label: AppLocalizations.of(context)!.chatTools,
                color: toolColor,
                onTap: _showToolsPanel,
                badgeCount: toolBadgeCount,
              ),
              _SettingsChip(
                icon: Icons.psychology_outlined,
                label: reasoningLabel,
                color: reasoningColor,
                onTap: _showReasoningPanel,
                enabled: true,
              ),
              // Custom reasoning params button — always visible regardless
              // of whether custom params are configured. When no
              // non-toggle/non-effort params exist, the button opens
              // a panel that explains "当前模型未配置自定义参数".
              _SettingsChip(
                icon: Icons.tune,
                label: AppLocalizations.of(context)!.chatCustomParameters,
                color: customParamsColor,
                onTap: _showCustomParamsPanel,
                enabled: true,
                badgeCount: customParamsBadgeCountOrNull,
              ),
            ],
          );
        },
      ),
    );
  }

  /// ── Edit mode capsule ──
  /// Centered in its row (same position as the warning pill it replaces)
  /// and fades in when it returns after the warning is dismissed.
  Widget _buildEditModeCapsule({required ColorScheme cs}) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 12, top: 6, bottom: 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: ChatComposerWidgetState._editWarningFadeOutDuration,
                  builder: (context, value, child) =>
                      Opacity(opacity: value, child: child),
                  child: Container(
                    key: const Key('editModeCapsule'),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: cs.primary.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.edit, size: 16, color: cs.primary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: ConstrainedText(
                            AppLocalizations.of(context)!.chatEditMessage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: cs.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: AppLocalizations.of(context)!.actionClose,
                          child: GestureDetector(
                            onTap: widget.onEditCancel,
                            // Small padding around the close icon for a slightly
                            // larger touch target on mobile, kept subtle so the
                            // right side does not read as a button next to the
                            // bare left icon.
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                Icons.close,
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
            ],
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
          final textPainter = TextPainter(
            text: TextSpan(
              text: AppLocalizations.of(context)!.chatEditWarning,
              style: DefaultTextStyle.of(context).style.merge(
                    TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: cs.onErrorContainer,
                    ),
                  ),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(
              maxWidth:
                  (constraints.maxWidth - 96).clamp(1.0, double.infinity));
          _updateEditWarningScrollableText(textPainter.height > maxTextHeight);
        }
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: Padding(
              padding: const EdgeInsets.only(
                left: 12,
                right: 12,
                top: 6,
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
                          decoration: BoxDecoration(
                            color: cs.errorContainer.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: cs.error.withValues(alpha: 0.3),
                              width: 1,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: cs.error,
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
                                          color: cs.onErrorContainer,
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
                                              color: cs.onErrorContainer,
                                            ),
                                          ),
                                        ),
                                      ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message:
                                    AppLocalizations.of(context)!.actionClose,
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
    required bool isStreaming,
    required bool hasText,
    required bool hasAttachments,
  }) {
    return Padding(
      padding: EdgeInsets.only(
        left: 4,
        right: 4,
        top: 4,
        bottom: 8 + MediaQuery.of(context).padding.bottom,
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.attach_file_outlined, color: cs.onSurfaceVariant),
            tooltip: AppLocalizations.of(context)!.chatAttachment,
            onPressed: _showAttachmentPicker,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: TextField(
              controller: _textController,
              focusNode: _focusNode,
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
                filled: true,
                fillColor: cs.surfaceContainerHigh.withValues(alpha: 0.8),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                suffixIcon: IconButton(
                  icon: Icon(
                    Icons.fullscreen,
                    size: 20,
                    color: cs.onSurfaceVariant,
                  ),
                  tooltip: AppLocalizations.of(context)!.chatFullscreenEdit,
                  onPressed: _showComposerFullscreenEditor,
                ),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 36,
                  minHeight: 0,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          if (isStreaming)
            IconButton(
              icon: Icon(Icons.stop_circle_outlined, color: Colors.red[400]),
              tooltip: AppLocalizations.of(context)!.chatStopGeneration,
              onPressed: widget.onStop,
            )
          else
            IconButton(
              icon: Icon(Icons.send_rounded, color: cs.primary),
              tooltip: AppLocalizations.of(context)!.actionSend,
              onPressed: (hasText || hasAttachments)
                  ? () => _handleSubmitted(_textController.text)
                  : null,
            ),
        ],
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
