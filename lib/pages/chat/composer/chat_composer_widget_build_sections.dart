part of 'chat_composer_widget.dart';

extension _ChatComposerBuildSectionsExt on ChatComposerWidgetState {
  /// ── Pending attachments row (reorderable) ──
  Widget _buildPendingAttachmentsRow() {
    final l10n = AppLocalizations.of(context)!;
    final attachmentCount = _pendingAttachments.length;
    final hasCameraPreview = _cameraCapturePreview != null;
    final previewOffset = hasCameraPreview ? 1 : 0;
    final itemCount =
        attachmentCount + previewOffset + _pendingAttachmentImports.length;
    Widget buildItem(BuildContext ctx, int i) {
      if (hasCameraPreview && i == attachmentCount) {
        return Padding(
          key: ValueKey(
            _cameraCapturePreviewMotionKey ?? 'camera_capture_preview_item',
          ),
          padding: const EdgeInsets.only(right: 8),
          child: AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(ctx)
                ? Duration.zero
                : const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            alignment: Alignment.centerLeft,
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: SizedBox.square(
                key: _cameraPreviewDestinationKey,
                dimension: 56,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        _cameraCapturePreview!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                      if (_cameraCapturePreviewSaving)
                        const Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: EdgeInsets.all(5),
                              child: SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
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
        );
      }
      if (i >= attachmentCount + previewOffset) {
        final pending =
            _pendingAttachmentImports[i - attachmentCount - previewOffset];
        final cs = Theme.of(ctx).colorScheme;
        final pendingTile = Container(
          key: pending.previewBytes == null
              ? ValueKey('pending_import_${pending.id}')
              : ValueKey(
                  pending.previewMotionKey ??
                      'camera_capture_preview_item_${pending.id}',
                ),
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
                dimension: pending.previewBytes == null ? 24 : 56,
                child: pending.previewBytes == null
                    ? pending.saving
                          ? CircularProgressIndicator(
                              strokeWidth: 2,
                              semanticsLabel: l10n.chatLoadingConversation,
                            )
                          : Icon(
                              Icons.insert_drive_file_outlined,
                              color: cs.error,
                            )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              pending.previewBytes!,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            ),
                          ),
                          if (pending.saving)
                            const Center(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: Padding(
                                  padding: EdgeInsets.all(5),
                                  child: SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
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
                  color: pending.error != null ? cs.error : cs.onSurfaceVariant,
                ),
              ),
              if (pending.error != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: MaterialLocalizations.of(ctx).deleteButtonTooltip,
                  onPressed: () => _removePendingAttachmentImport(pending.id),
                  icon: Icon(Icons.close, color: cs.onSurfaceVariant),
                ),
            ],
          ),
        );
        if (pending.previewBytes == null) return pendingTile;
        return Padding(
          key: ValueKey(
            pending.previewMotionKey ??
                'camera_capture_preview_item_${pending.id}',
          ),
          padding: const EdgeInsets.only(right: 8),
          child: AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(ctx)
                ? Duration.zero
                : const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            alignment: Alignment.centerLeft,
            child: pendingTile,
          ),
        );
      }
      final att = _pendingAttachments[i];
      final cameraPreviewHandoff = _cameraPreviewAttachmentKeys[att.id];
      final cameraPreviewMotionKey = cameraPreviewHandoff?.motionKey;
      final isCameraPreviewAttachment = cameraPreviewHandoff != null;
      final transitionPreviewBytes = cameraPreviewHandoff?.finalHash == att.hash
          ? cameraPreviewHandoff?.previewBytes
          : null;
      final attachmentChip = _PendingAttachmentDragStartListener(
        key: ValueKey('pending_att_${att.id}'),
        index: i,
        child: ImageSaveProgress(
          saving: _savingImages.containsKey(att.id),
          child: FilePreviewChip(
            attachment: att,
            previewHeroTag: ValueKey('chat-composer-image-preview-${att.id}'),
            imageBytes:
                _savingImages[att.id]?.bytes ?? _pendingImageBytes[att.id],
            immediateImage: isCameraPreviewAttachment,
            transitionImageBytes: transitionPreviewBytes,
            onTransitionImageConsumed: cameraPreviewHandoff == null
                ? null
                : () => _clearCameraPreviewHandoff(att.id),
            onRemove: () => _removePendingAttachment(i),
            onTap: () => _onTapPendingAttachment(i),
          ),
        ),
      );
      if (cameraPreviewMotionKey == null) return attachmentChip;
      return Padding(
        key: ValueKey(cameraPreviewMotionKey),
        padding: const EdgeInsets.only(right: 8),
        child: AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(ctx)
              ? Duration.zero
              : const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          alignment: Alignment.centerLeft,
          child: attachmentChip,
        ),
      );
    }

    return _AnimatedPendingAttachmentList(
      children: List.generate(itemCount, (i) => buildItem(context, i)),
      draggableCount: attachmentCount,
      transitionScope: (
        widget.conversationId,
        _pendingAttachmentDraftGeneration,
      ),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 350),
      onReorderItem: _onReorderPendingAttachment,
    );
  }

  Widget _buildChipsSettingsRow({
    required ColorScheme cs,
    required bool isStreaming,
    required bool hasText,
    required bool hasAttachments,
    required bool expanded,
    required double motionProgress,
  }) {
    final l = AppLocalizations.of(context)!;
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
    final effortOptions = effortParam?.options ?? const <String>[];
    final configuredEffort = effortParam == null
        ? null
        : reasoningParamValues[effortParam.paramName];
    final selectedEffort =
        configuredEffort != null &&
            (effortOptions.isEmpty || effortOptions.contains(configuredEffort))
        ? configuredEffort
        : effortOptions.firstOrNull;
    final reasoningLabel =
        !reasoningEffortEnabled ||
            (hasUsableReasoningToggle && !reasoningEnabled)
        ? 'off'
        : hasActiveEffort && selectedEffort != null
        ? selectedEffort
        : effortParam?.isUsable == true
        ? l.chatReasoningEffort
        : l.chatReasoning;

    // ═══════════════════════════════════════════════════════════
    // ═══════════════════════════════════════════════════════════
    const Color toolAccentColor = Color(0xFF6366F1);

    // ═══════════════════════════════════════════════════════════
    // The custom params chip counts only configured CustomParam values.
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
    final bool hasActiveCustomParams = activeConfiguredCustomParamsCount > 0;
    final Color customParamsColor = hasActiveCustomParams
        ? toolAccentColor
        : Colors.grey;
    final int? customParamsBadgeCountOrNull = hasActiveCustomParams
        ? activeConfiguredCustomParamsCount
        : null;

    final index = widget.selectedModelIndex;
    final selected = index >= 0 && index < widget.modelNames.length
        ? widget.modelNames[index]
        : '';
    final model = widget.availableModels.elementAtOrNull(index);
    final label = model == null ? selected : _modelLabel(model);
    final sendEnabled =
        widget.canSubmit?.call() != false &&
        _savingImages.isEmpty &&
        _pendingAttachmentImports.isEmpty &&
        _cameraCapturePreview == null &&
        (hasText || hasAttachments);
    // Rebuild the menu from the current provider values after Back so the
    // tools count and reasoning status reflect changes made in subpanels.
    _openAddMenu = () => _showAttachmentPicker((_) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SettingsChip(
            key: const ValueKey('chat-custom-parameters-open'),
            icon: Icons.tune,
            label: l.chatCustomParameters,
            color: customParamsColor,
            onTap: () => _showCustomParamsPanel(back: () => _openAddMenu()),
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
                      : '${_selectedSkillIds.length}',
                  enabled: widget.skillIds.isNotEmpty,
                  onTap: () =>
                      _showReferencePanel('skill', back: () => _openAddMenu()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _SettingsChip(
            key: const ValueKey('chat-tools-open'),
            icon: Icons.build_outlined,
            label: l.chatTools,
            color: _selectedToolNames.isEmpty
                ? cs.outline
                : const Color(0xFF16A893),
            onTap: () =>
                _showReferencePanel('tool', back: () => _openAddMenu()),
            badgeCount: _selectedToolNames.isEmpty
                ? null
                : _selectedToolNames.length,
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
          child: motionProgress <= 0
              ? const SizedBox.shrink()
              : IgnorePointer(
                  ignoring: motionProgress < .98,
                  child: ExcludeFocus(
                    excluding: motionProgress < .98,
                    child: ExcludeSemantics(
                      excluding: motionProgress < .98,
                      child: Opacity(
                        key: const ValueKey('chat-composer-settings-motion'),
                        opacity: ((motionProgress - .2) / .8).clamp(0.0, 1.0),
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
                                key: const ValueKey('chat-reasoning-chip'),
                                icon: Icons.expand_more,
                                label: reasoningLabel,
                                color: reasoningColor,
                                dropdown: true,
                                onTap: _showReasoningPanel,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        if (isStreaming)
          _buildCompactSendStop(cs, true)
        else if (expanded)
          IconButton.filled(
            key: const ValueKey('chat-send'),
            icon: const Icon(Icons.arrow_upward_rounded, size: 21),
            style: IconButton.styleFrom(
              disabledBackgroundColor: cs.primary.withValues(alpha: .58),
              disabledForegroundColor: cs.onPrimary,
            ),
            tooltip: l.actionSend,
            onPressed: sendEnabled
                ? () => _handleSubmitted(_serializedEditorText)
                : null,
          )
        else
          _buildCompactSendStop(cs, false),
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
    required bool expanded,
    required bool isStreaming,
    required bool hasText,
    required bool hasAttachments,
    required bool reducedMotion,
  }) {
    final l = AppLocalizations.of(context)!;
    final inputHeight = MediaQuery.textScalerOf(context)
        .scale(48)
        .clamp(48.0, 96.0)
        .toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: expanded ? 1 : 0),
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, progress, _) {
        final horizontalInset = 52 - 40 * progress;
        return Stack(
          key: const ValueKey('chat-composer-motion-layout'),
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: EdgeInsets.only(
                left: horizontalInset,
                right: horizontalInset,
                bottom: 60 * progress,
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => _focusNode.requestFocus(),
                child: SizedBox(
                  key: const ValueKey('chat-input-hit-target'),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: inputHeight),
                    child: Align(
                      alignment: progress <= 0
                          ? Alignment.center
                          : Alignment(0, -progress),
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          progress <= 0 ? (inputHeight - 48) / 2 : 0,
                        ),
                        child: TextField(
                          key: _inputTextFieldKey,
                          contextMenuBuilder: _buildInlineMentionContextMenu,
                          controller: _textController,
                          focusNode: _focusNode,
                          readOnly: _sendingSkillMessage,
                          groupId: chatComposerTapRegionGroupId,
                          textInputAction: _isMobile(context)
                              ? TextInputAction.newline
                              : TextInputAction.send,
                          onSubmitted: null,
                          onChanged: _onTextChanged,
                          minLines: 1,
                          maxLines: 4,
                          decoration: InputDecoration(
                            isCollapsed: true,
                            hintText: l.chatMessageHint,
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8 + 8 * progress,
                              vertical: 8 * progress,
                            ),
                            suffixIcon: progress <= 0
                                ? null
                                : IgnorePointer(
                                    ignoring: progress < .98,
                                    child: ExcludeSemantics(
                                      excluding: progress < .98,
                                      child: Opacity(
                                        opacity: progress,
                                        child: IconButton(
                                          icon: Icon(
                                            Icons.fullscreen,
                                            size: 20,
                                            color: cs.primary,
                                          ),
                                          tooltip: l.chatFullscreenEdit,
                                          onPressed:
                                              _showComposerFullscreenEditor,
                                        ),
                                      ),
                                    ),
                                  ),
                            suffixIconConstraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 0,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 48,
              child: _buildChipsSettingsRow(
                cs: cs,
                isStreaming: isStreaming,
                hasText: hasText,
                hasAttachments: hasAttachments,
                expanded: expanded,
                motionProgress: progress,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCompactSendStop(ColorScheme cs, bool isStreaming) {
    final l10n = AppLocalizations.of(context)!;
    final enabled =
        widget.canSubmit?.call() != false &&
        _savingImages.isEmpty &&
        _pendingAttachmentImports.isEmpty &&
        _cameraCapturePreview == null &&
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
                  ? () => _handleSubmitted(_serializedEditorText)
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

class _AnimatedPendingAttachmentList extends StatefulWidget {
  const _AnimatedPendingAttachmentList({
    required this.children,
    required this.draggableCount,
    required this.transitionScope,
    required this.duration,
    required this.onReorderItem,
  });

  final List<Widget> children;
  final int draggableCount;
  final Object transitionScope;
  final Duration duration;
  final void Function(int oldIndex, int newIndex) onReorderItem;

  @override
  State<_AnimatedPendingAttachmentList> createState() =>
      _AnimatedPendingAttachmentListState();
}

class _AnimatedPendingAttachmentExit {
  _AnimatedPendingAttachmentExit({
    required this.id,
    required this.key,
    required this.child,
    required this.beforeKey,
    required this.afterKey,
    required this.oldIndex,
    required this.resize,
  });

  final int id;
  final Key key;
  final Widget child;
  final Key? beforeKey;
  final Key? afterKey;
  final int oldIndex;
  final bool resize;
  Timer? timer;
  int insertionIndex = 0;
}

class _AnimatedPendingAttachmentListState
    extends State<_AnimatedPendingAttachmentList> {
  final List<_AnimatedPendingAttachmentExit> _exits = [];
  final Set<Key> _enteringKeys = {};
  final Map<Key, Timer> _enteringTimers = {};
  int _nextExitId = 0;

  @override
  void didUpdateWidget(covariant _AnimatedPendingAttachmentList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.transitionScope != oldWidget.transitionScope) {
      for (final exit in _exits) {
        exit.timer?.cancel();
      }
      for (final timer in _enteringTimers.values) {
        timer.cancel();
      }
      _exits.clear();
      _enteringKeys.clear();
      _enteringTimers.clear();
      return;
    }
    final currentKeys = widget.children
        .map((child) => child.key)
        .whereType<Key>()
        .toSet();
    _exits.removeWhere((exit) {
      if (!currentKeys.contains(exit.key)) return false;
      exit.timer?.cancel();
      return true;
    });
    if (widget.duration > Duration.zero) {
      final removedEnteringKeys = _enteringKeys.difference(currentKeys);
      final wasEnteringKeys = Set<Key>.of(removedEnteringKeys);
      for (final key in removedEnteringKeys) {
        _enteringTimers.remove(key)?.cancel();
      }
      _enteringKeys.removeAll(removedEnteringKeys);
      final oldKeySet = oldWidget.children
          .map((child) => child.key)
          .whereType<Key>()
          .toSet();
      for (var index = 0; index < oldWidget.children.length; index++) {
        final child = oldWidget.children[index];
        final key = child.key;
        if (key == null ||
            (key is ValueKey<String> &&
                key.value.startsWith('pending_import_')) ||
            currentKeys.contains(key) ||
            _exits.any((exit) => exit.key == key)) {
          continue;
        }
        Key? beforeKey;
        Key? afterKey;
        for (var i = index - 1; i >= 0; i--) {
          final candidate = oldWidget.children[i].key;
          if (candidate != null && currentKeys.contains(candidate)) {
            beforeKey = candidate;
            break;
          }
        }
        for (var i = index + 1; i < oldWidget.children.length; i++) {
          final candidate = oldWidget.children[i].key;
          if (candidate != null && currentKeys.contains(candidate)) {
            afterKey = candidate;
            break;
          }
        }
        final exit = _AnimatedPendingAttachmentExit(
          id: _nextExitId++,
          key: key,
          child: child,
          beforeKey: beforeKey,
          afterKey: afterKey,
          oldIndex: index,
          resize: !wasEnteringKeys.contains(key),
        );
        _exits.add(exit);
        exit.timer = Timer(widget.duration, () {
          if (!mounted) return;
          setState(() => _exits.removeWhere((item) => item.id == exit.id));
        });
      }
      final addedKeys = currentKeys.difference(oldKeySet);
      _enteringKeys
        ..retainAll(currentKeys)
        ..addAll(addedKeys);
      for (final key in addedKeys) {
        _enteringTimers[key]?.cancel();
        _enteringTimers[key] = Timer(widget.duration, () {
          _enteringTimers.remove(key);
          if (mounted) setState(() => _enteringKeys.remove(key));
        });
      }
    } else {
      for (final exit in _exits) {
        exit.timer?.cancel();
      }
      for (final timer in _enteringTimers.values) {
        timer.cancel();
      }
      _exits.clear();
      _enteringKeys.clear();
      _enteringTimers.clear();
    }
    for (final exit in _exits) {
      final afterIndex = widget.children.indexWhere(
        (child) => child.key == exit.afterKey,
      );
      final beforeIndex = widget.children.indexWhere(
        (child) => child.key == exit.beforeKey,
      );
      exit.insertionIndex = afterIndex >= 0
          ? afterIndex
          : beforeIndex >= 0
          ? beforeIndex + 1
          : exit.oldIndex.clamp(0, widget.children.length).toInt();
    }
  }

  @override
  void dispose() {
    for (final exit in _exits) {
      exit.timer?.cancel();
    }
    for (final timer in _enteringTimers.values) {
      timer.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.children.isEmpty && _exits.isEmpty)
      return const SizedBox.shrink();
    final entries = <({Widget child, Key key, int? actualIndex})>[];
    for (var index = 0; index <= widget.children.length; index++) {
      final exits =
          _exits.where((exit) => exit.insertionIndex == index).toList()
            ..sort((a, b) => a.oldIndex.compareTo(b.oldIndex));
      for (final exit in exits) {
        final motionKey = ValueKey('pending-attachment-motion-${exit.key}');
        entries.add((
          child: _PendingAttachmentMotion(
            key: motionKey,
            duration: widget.duration,
            exiting: true,
            resize: exit.resize,
            exitDebugKey: ValueKey('pending-attachment-exit-${exit.id}'),
            child: exit.child,
          ),
          key: motionKey,
          actualIndex: null,
        ));
      }
      if (index < widget.children.length) {
        final child = widget.children[index];
        final key = child.key ?? ValueKey('pending-item-$index');
        final motionKey = ValueKey('pending-attachment-motion-$key');
        entries.add((
          child: _enteringKeys.contains(key) && widget.duration > Duration.zero
              ? _PendingAttachmentMotion(
                  key: motionKey,
                  duration: widget.duration,
                  resize: false,
                  child: child,
                )
              : child,
          key: key,
          actualIndex: index < widget.draggableCount ? index : null,
        ));
      }
    }
    return Container(
      height: 56 + MediaQuery.textScalerOf(context).scale(40),
      padding: const EdgeInsets.only(left: 12, top: 8),
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        itemCount: entries.length,
        onReorderItem: (oldIndex, newIndex) {
          final oldActualIndex = entries[oldIndex].actualIndex;
          if (oldActualIndex == null) return;
          final newActualIndex = entries
              .take(newIndex.clamp(0, entries.length).toInt())
              .where((entry) => entry.actualIndex != null)
              .length;
          widget.onReorderItem(oldActualIndex, newActualIndex);
        },
        itemBuilder: (context, index) => entries[index].child,
      ),
    );
  }
}

class _PendingAttachmentMotion extends StatefulWidget {
  const _PendingAttachmentMotion({
    super.key,
    required this.child,
    required this.duration,
    this.resize = true,
    this.exiting = false,
    this.exitDebugKey,
  });

  final Widget child;
  final Duration duration;
  final bool resize;
  final bool exiting;
  final Key? exitDebugKey;

  @override
  State<_PendingAttachmentMotion> createState() =>
      _PendingAttachmentMotionState();
}

class _PendingAttachmentMotionState extends State<_PendingAttachmentMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.exiting ? 1 : 0,
  );
  late final Animation<double> _motion = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void initState() {
    super.initState();
    _animateToTarget();
  }

  @override
  void didUpdateWidget(covariant _PendingAttachmentMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
    if (oldWidget.exiting != widget.exiting ||
        oldWidget.duration != widget.duration) {
      _animateToTarget();
    }
  }

  void _animateToTarget() {
    if (widget.duration == Duration.zero) {
      _controller.value = widget.exiting ? 0 : 1;
    } else if (widget.exiting) {
      unawaited(_controller.reverse());
    } else {
      unawaited(_controller.forward());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    builder: (context, _) => ClipRect(
      key: widget.exitDebugKey,
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: widget.resize
            ? widget.exiting
                  ? _motion.value
                  : _motion.value.clamp(.01, 1).toDouble()
            : 1,
        child: Opacity(
          opacity: _motion.value,
          child: IgnorePointer(
            ignoring: widget.exiting,
            child: widget.exiting
                ? ExcludeSemantics(child: widget.child)
                : widget.child,
          ),
        ),
      ),
    ),
  );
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
