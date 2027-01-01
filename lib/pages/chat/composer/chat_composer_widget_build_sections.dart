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
    Widget buildItem(BuildContext ctx, int i, {required bool compact}) {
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
                      Align(
                        alignment: Alignment.topRight,
                        child: IconButton(
                          key: const ValueKey('cancel-camera-preview'),
                          tooltip: MaterialLocalizations.of(ctx).deleteButtonTooltip,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.square(28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () => setState(() {
                            _cameraCapturePreviewMotionKey = null;
                            _cameraCapturePreview = null;
                            _cameraCapturePreviewSaving = false;
                          }),
                          icon: const Icon(Icons.close, size: 16),
                        ),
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
          constraints: const BoxConstraints(maxWidth: 300, minHeight: 52),
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: pending.previewBytes == null ? 24 : 44,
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
      final attachmentContent = _buildPendingAttachmentTrayItem(
        ctx,
        att,
        index: i,
        compact: compact,
        saving: _savingImages.containsKey(att.id),
        imageBytes: _savingImages[att.id]?.bytes ?? _pendingImageBytes[att.id],
        immediateImage: isCameraPreviewAttachment,
        transitionImageBytes: transitionPreviewBytes,
        onTransitionImageConsumed: cameraPreviewHandoff == null
            ? null
            : () => _clearCameraPreviewHandoff(att.id),
      );
      final attachmentChip = compact
          ? _PendingAttachmentDragStartListener(
              key: ValueKey('reorder_pending_${att.id}'),
              index: i,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: KeyedSubtree(
                    key: ValueKey('pending_att_${att.id}'),
                    child: attachmentContent,
                  ),
                ),
              ),
            )
          : Padding(
              key: ValueKey('pending_att_${att.id}'),
              padding: EdgeInsets.zero,
              child: KeyedSubtree(
                key: ValueKey('pending_att_content_${att.id}'),
                child: attachmentContent,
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

    final transitionScope = (
      widget.conversationId,
      _pendingAttachmentDraftGeneration,
    );
    return _PendingAttachmentTray(
      compactChildren: List.generate(
        itemCount,
        (i) => buildItem(context, i, compact: true),
      ),
      expandedChildren: List.generate(
        itemCount,
        (i) => buildItem(context, i, compact: false),
      ),
      attachments: _pendingAttachments,
      draggableCount: attachmentCount,
      pendingImportFileNames: _pendingAttachmentImports
          .map((pending) => pending.fileName)
          .toList(growable: false),
      hasPendingImportError: _pendingAttachmentImports.any(
        (pending) => pending.error != null,
      ),
      hasPendingImportSaving: _pendingAttachmentImports.any(
        (pending) => pending.saving,
      ),
      cameraPreviewIndex: hasCameraPreview ? attachmentCount : null,
      compactHeight: 64,
      transitionScope: transitionScope,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 350),
      onReorderItem: _onReorderPendingAttachment,
      collapsedPreviews: _pendingAttachments.take(3).map((attachment) {
        final cs = Theme.of(context).colorScheme;
        final bytes = _pendingImageBytes[attachment.id];
        final preview = attachment.fileType == 'image' && bytes != null
            ? Image.memory(bytes, fit: BoxFit.cover)
            : attachment.fileType == 'video'
                ? PendingVideoThumbnail(attachment: attachment, compact: true)
                : ColoredBox(
                    color: cs.surfaceContainerHighest,
                    child: Icon(
                      attachment.fileType == 'audio'
                          ? Icons.audiotrack_outlined
                          : Icons.insert_drive_file_outlined,
                      size: 17,
                      color: cs.onSurfaceVariant,
                    ),
                  );
        return ClipOval(child: SizedBox.square(dimension: 32, child: preview));
      }).toList(growable: false),
    );
  }

  Widget _buildPendingAttachmentTrayItem(
    BuildContext context,
    Attachment attachment, {
    required int index,
    required bool compact,
    required bool saving,
    Uint8List? imageBytes,
    bool immediateImage = false,
    Uint8List? transitionImageBytes,
    VoidCallback? onTransitionImageConsumed,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isMedia =
        attachment.fileType == 'image' || attachment.fileType == 'video';
    final previewTag = ValueKey('chat-composer-image-preview-${attachment.id}');
    final size = 52.0;
    final fileRowHeight = compact
        ? 52.0
        : (48 + MediaQuery.textScalerOf(context).scale(28))
            .clamp(64.0, 180.0)
            .toDouble();
    final preview = attachment.fileType == 'image' && imageBytes != null
        ? Hero(
            tag: previewTag,
            child: ChatThumbnailPreview(
              identity: attachment.hash.isNotEmpty
                  ? attachment.hash
                  : attachment.storagePath,
              bytes: imageBytes,
              size: 256,
              immediate: immediateImage,
              fallbackImageBytes: transitionImageBytes,
              onFallbackImageConsumed: onTransitionImageConsumed,
              fit: BoxFit.cover,
            ),
          )
        : attachment.fileType == 'video'
            ? PendingVideoThumbnail(attachment: attachment, compact: false)
            : ColoredBox(
                color: cs.surfaceContainerHigh,
                child: Icon(
                  attachment.fileType == 'audio'
                      ? Icons.audiotrack_outlined
                      : Icons.insert_drive_file_outlined,
                  color: cs.onSurfaceVariant,
                ),
              );

    final tile = isMedia
        ? SizedBox.square(
            dimension: size,
            child: Material(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _onTapPendingAttachment(index),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    preview,
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: MaterialLocalizations.of(context)
                            .deleteButtonTooltip,
                        onPressed: () => _removePendingAttachment(index),
                        icon: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: .9),
                              width: 1,
                            ),
                          ),
                          child: const SizedBox.square(
                            dimension: 20,
                            child: Icon(
                              Icons.close,
                              size: 12,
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
          )
        : Material(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _onTapPendingAttachment(index),
              child: SizedBox(
                width: compact ? 212 : double.infinity,
                height: compact ? 52 : fileRowHeight,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    Icon(Icons.insert_drive_file_outlined,
                        color: cs.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (compact)
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final style = DefaultTextStyle.of(context)
                                    .style
                                    .copyWith(color: cs.onSurface);
                                return Text(
                                  _middleEllipsizeToFit(
                                    attachment.fileName,
                                    constraints.maxWidth,
                                    style,
                                    Directionality.of(context),
                                    MediaQuery.textScalerOf(context),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: style,
                                );
                              },
                            )
                          else
                            Tooltip(
                              message: attachment.fileName,
                              child: Text(
                                attachment.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: cs.onSurface),
                              ),
                            ),
                          if (!compact)
                            Text(
                              formatFileSize(attachment.fileSize),
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip:
                          MaterialLocalizations.of(context).deleteButtonTooltip,
                      onPressed: () => _removePendingAttachment(index),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
              ),
            ),
          );
    return ImageSaveProgress(saving: saving, child: tile);
  }

  String _middleEllipsizeToFit(
    String value,
    double maxWidth,
    TextStyle style,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final runes = value.runes.toList();
    if (_textWidth(value, style, textDirection, textScaler) <= maxWidth) {
      return value;
    }
    final dot = value.lastIndexOf('.');
    final hasExtension = dot > 0 && value.length - dot <= 12;
    final extension =
        hasExtension ? value.substring(dot).runes.toList() : <int>[];
    final stem = hasExtension ? value.substring(0, dot).runes.toList() : runes;
    final maxKept = stem.length - 1 < 32 ? stem.length - 1 : 32;
    for (var kept = maxKept; kept >= 2; kept--) {
      final suffixLength = kept ~/ 2 < 3 ? kept : kept ~/ 2;
      final prefixLength = kept - suffixLength;
      final suffix = stem.skip(stem.length - suffixLength);
      final candidate =
          '${String.fromCharCodes(stem.take(prefixLength))}…${String.fromCharCodes(suffix)}${String.fromCharCodes(extension)}';
      if (_textWidth(candidate, style, textDirection, textScaler) <= maxWidth) {
        return candidate;
      }
    }
    return '…${String.fromCharCodes(extension.isEmpty ? stem.take(2) : extension)}';
  }

  double _textWidth(
    String value,
    TextStyle style,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: style),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    );
    try {
      painter.layout();
      return painter.width;
    } finally {
      painter.dispose();
    }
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
    final selectedEffort = configuredEffort != null &&
            (effortOptions.isEmpty || effortOptions.contains(configuredEffort))
        ? configuredEffort
        : effortOptions.firstOrNull;
    final reasoningLabel = !reasoningEffortEnabled ||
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
    final bool hasActiveCustomParams = activeConfiguredCustomParamsCount > 0;
    final Color customParamsColor =
        hasActiveCustomParams ? toolAccentColor : Colors.grey;
    final int? customParamsBadgeCountOrNull =
        hasActiveCustomParams ? activeConfiguredCustomParamsCount : null;

    final index = widget.selectedModelIndex;
    final selected = index >= 0 && index < widget.modelNames.length
        ? widget.modelNames[index]
        : '';
    final model = widget.availableModels.elementAtOrNull(index);
    final label = model == null ? selected : _modelLabel(model);
    final sendEnabled = widget.canSubmit?.call() != false &&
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
                      color:
                          _selectedSkillIds.isEmpty ? cs.outline : cs.primary,
                      badgeCount: _selectedSkillIds.isEmpty
                          ? null
                          : _selectedSkillIds.length,
                      status: _selectedSkillIds.isEmpty
                          ? null
                          : '${_selectedSkillIds.length}',
                      enabled: widget.skillIds.isNotEmpty,
                      onTap: () => _showReferencePanel('skill',
                          back: () => _openAddMenu()),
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
          final textPainter = TextPainter(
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
    required bool expanded,
    required bool isStreaming,
    required bool hasText,
    required bool hasAttachments,
    required bool reducedMotion,
  }) {
    final l = AppLocalizations.of(context)!;
    final inputHeight =
        MediaQuery.textScalerOf(context).scale(48).clamp(48.0, 96.0).toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: expanded ? 1 : 0),
      duration:
          reducedMotion ? Duration.zero : const Duration(milliseconds: 220),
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
    final enabled = widget.canSubmit?.call() != false &&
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

double _measureTextWidth(
  String value,
  TextStyle style,
  TextDirection textDirection,
  TextScaler textScaler,
) {
  final painter = TextPainter(
    text: TextSpan(text: value, style: style),
    maxLines: 1,
    textDirection: textDirection,
    textScaler: textScaler,
  );
  try {
    painter.layout();
    return painter.width;
  } finally {
    painter.dispose();
  }
}

class _PendingAttachmentTray extends StatefulWidget {
  const _PendingAttachmentTray({
    required this.compactChildren,
    required this.expandedChildren,
    required this.attachments,
    required this.draggableCount,
    required this.pendingImportFileNames,
    required this.hasPendingImportError,
    required this.hasPendingImportSaving,
    required this.compactHeight,
    required this.cameraPreviewIndex,
    required this.transitionScope,
    required this.duration,
    required this.onReorderItem,
    required this.collapsedPreviews,
  });

  final List<Widget> compactChildren;
  final List<Widget> expandedChildren;
  final List<Attachment> attachments;
  final int draggableCount;
  final List<String> pendingImportFileNames;
  final bool hasPendingImportError;
  final bool hasPendingImportSaving;
  final double compactHeight;
  final int? cameraPreviewIndex;
  final Object transitionScope;
  final Duration duration;
  final void Function(int oldIndex, int newIndex) onReorderItem;
  final List<Widget> collapsedPreviews;

  @override
  State<_PendingAttachmentTray> createState() => _PendingAttachmentTrayState();
}

class _PendingAttachmentTrayState extends State<_PendingAttachmentTray> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _PendingAttachmentTray oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transitionScope != widget.transitionScope ||
        widget.attachments.length + widget.pendingImportFileNames.length <= 3) {
      _expanded = widget.hasPendingImportError;
    } else if (widget.hasPendingImportError) {
      _expanded = true;
    }
  }

  void _reorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex || oldIndex < 0 || newIndex < 0) return;
    widget.onReorderItem(oldIndex, newIndex);
  }

  String _countSummary(BuildContext context) {
    final counts = <String, int>{};
    for (final attachment in widget.attachments) {
      final type = attachment.fileType;
      counts[type] = (counts[type] ?? 0) + 1;
    }
    for (final fileName in widget.pendingImportFileNames) {
      final mimeType = lookupMimeType(fileName) ?? '';
      final type = mimeType.startsWith('image/')
          ? 'image'
          : mimeType.startsWith('video/')
              ? 'video'
              : mimeType.startsWith('audio/')
                  ? 'audio'
                  : 'document';
      counts[type] = (counts[type] ?? 0) + 1;
    }
    final l10n = AppLocalizations.of(context)!;
    final typeSummary = <String, String Function(num)>{
      'image': l10n.chatAttachmentTrayImageCount,
      'video': l10n.chatAttachmentTrayVideoCount,
      'audio': l10n.chatAttachmentTrayAudioCount,
      'document': l10n.chatAttachmentTrayFileCount,
    };
    return counts.entries
        .map(
          (entry) =>
              (typeSummary[entry.key] ?? l10n.chatAttachmentTrayFileCount)(
            entry.value,
          ),
        )
        .join(' · ');
  }

  Widget _collapsedButton(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final summary = _countSummary(context);
    final actionLabel = AppLocalizations.of(context)!.chatAttachmentTrayExpand;
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final actionStyle = Theme.of(context).textTheme.labelMedium!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          key: const ValueKey('pending_attachment_tray_expand'),
          borderRadius: BorderRadius.circular(22),
          onTap: () => setState(() => _expanded = true),
          child: Semantics(
            button: true,
            label: AppLocalizations.of(context)!.chatAttachmentTrayExpand,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: widget.cameraPreviewIndex == null ? 62 : 76,
                      height: 36,
                      child: Stack(
                        children: [
                          for (var index = 0;
                              index < widget.collapsedPreviews.length;
                              index++)
                            Positioned(
                              left: index * 14,
                              top: 2,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: cs.surfaceContainerHigh,
                                    width: 2,
                                  ),
                                ),
                                child: widget.collapsedPreviews[index],
                              ),
                            ),
                          if (widget.cameraPreviewIndex case final index?)
                            Positioned(
                              left: 42,
                              top: 2,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: cs.surfaceContainerHigh,
                                    width: 2,
                                  ),
                                ),
                                child: ClipOval(
                                  child: FittedBox(
                                    child: widget.compactChildren[index],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          // Use the space left by the previews, spinner and chevron.
                          final fits = _measureTextWidth(summary, actionStyle,
                                          textDirection, textScaler)
                                      .ceil() +
                                  _measureTextWidth(actionLabel, actionStyle,
                                          textDirection, textScaler)
                                      .ceil() +
                                  4 <=
                              constraints.maxWidth;
                          return Row(
                            children: [
                              Expanded(
                                  child: Text(summary, style: actionStyle)),
                              if (fits) ...[
                                const SizedBox(width: 4),
                                Text(actionLabel, style: actionStyle),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (widget.hasPendingImportSaving) ...[
                      const SizedBox(width: 8),
                      const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ],
                    Icon(Icons.expand_less, color: cs.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _expandedGrid(BuildContext context) {
    final collapseLabel =
        AppLocalizations.of(context)!.chatAttachmentTrayCollapse;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.chatAttachmentTraySelected(
                    widget.attachments.length +
                        widget.pendingImportFileNames.length,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              InkWell(
                key: const ValueKey('pending_attachment_tray_collapse'),
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => _expanded = false),
                child: Semantics(
                  button: true,
                  label: collapseLabel,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (collapseLabel.runes.length <= 10)
                            Text(collapseLabel),
                          const SizedBox(width: 4),
                          const Icon(Icons.expand_more, size: 20),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final preferredColumnCount = constraints.maxWidth < 296
                  ? 4
                  : constraints.maxWidth > 760
                      ? 7
                      : 5;
              const spacing = 9.0;
              final minimumWidthColumnCount =
                  ((constraints.maxWidth + spacing) / (52 + spacing))
                      .floor()
                      .clamp(1, preferredColumnCount)
                      .toInt();
              final columnCount = minimumWidthColumnCount;
              final cellWidth =
                  (constraints.maxWidth - spacing * (columnCount - 1)) /
                      columnCount;
              final fileRowHeight =
                  (48 + MediaQuery.textScalerOf(context).scale(28))
                      .clamp(64.0, 180.0)
                      .toDouble();
              final children = <Widget>[];
              for (var index = 0;
                  index < widget.expandedChildren.length;
                  index++) {
                final child = widget.expandedChildren[index];
                final isAttachment = index < widget.draggableCount;
                final isCameraPreview = index == widget.cameraPreviewIndex;
                final isImport = !isAttachment && !isCameraPreview;
                final fullWidth = isImport ||
                    (isAttachment &&
                        widget.attachments[index].fileType != 'image' &&
                        widget.attachments[index].fileType != 'video');
                final item = KeyedSubtree(
                  key: isAttachment
                      ? ValueKey(
                          'pending_attachment_grid_${widget.attachments[index].id}')
                      : null,
                  child: child,
                );
                final target = isAttachment
                    ? DragTarget<int>(
                        onWillAcceptWithDetails: (details) =>
                            details.data != index,
                        onAcceptWithDetails: (details) {
                          _reorder(details.data, index);
                        },
                        builder: (context, candidates, _) => item,
                      )
                    : item;
                children.add(
                  SizedBox(
                    width: fullWidth ? constraints.maxWidth : cellWidth,
                    height: fullWidth ? fileRowHeight : cellWidth,
                    child: isAttachment
                        ? LongPressDraggable<int>(
                            data: index,
                            delay: kDragSortDelay,
                            feedback: Material(
                              color: Colors.transparent,
                              child: SizedBox(
                                width: fullWidth
                                    ? constraints.maxWidth
                                    : cellWidth,
                                height: fullWidth ? fileRowHeight : cellWidth,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Center(
                                    child: Icon(
                                      fullWidth
                                          ? Icons.insert_drive_file_outlined
                                          : Icons.drag_indicator,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            childWhenDragging: SizedBox(
                              width:
                                  fullWidth ? constraints.maxWidth : cellWidth,
                              height: fullWidth ? fileRowHeight : cellWidth,
                            ),
                            child: target,
                          )
                        : isCameraPreview
                            ? FittedBox(child: target)
                            : target,
                  ),
                );
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 140),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: children,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final automaticallyCollapsed =
        widget.attachments.length + widget.pendingImportFileNames.length >= 4;
    final body = automaticallyCollapsed && !_expanded
        ? _collapsedButton(context)
        : _expanded
            ? _expandedGrid(context)
            : _AnimatedPendingAttachmentList(
                children: widget.compactChildren,
                draggableCount: widget.draggableCount,
                transitionScope: widget.transitionScope,
                duration: widget.duration,
                height: widget.compactHeight,
                onReorderItem: widget.onReorderItem,
              );
    return SizedBox(
      width: double.infinity,
      child: AnimatedSize(
        duration: widget.duration == Duration.zero
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: body,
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
    required this.height,
    required this.onReorderItem,
  });

  final List<Widget> children;
  final int draggableCount;
  final Object transitionScope;
  final Duration duration;
  final double height;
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
    final currentKeys =
        widget.children.map((child) => child.key).whereType<Key>().toSet();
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
      final oldKeySet =
          oldWidget.children.map((child) => child.key).whereType<Key>().toSet();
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
      final exits = _exits
          .where((exit) => exit.insertionIndex == index)
          .toList()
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
      height: widget.height + MediaQuery.textScalerOf(context).scale(8),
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

class _PendingAttachmentDragStartListener
    extends ReorderableDelayedDragStartListener {
  const _PendingAttachmentDragStartListener({
    super.key,
    required super.index,
    required super.child,
  });

  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(
        debugOwner: this,
        delay: kDragSortDelay,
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
