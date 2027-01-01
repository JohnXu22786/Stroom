part of 'chat_composer_widget.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatComposerDraftExt on ChatComposerWidgetState {
  /// 草稿 JSON 携带 base64 的总预算（按原始字节计）。
  ///
  /// 超过预算的图片放弃携带压缩 base64（恢复时从磁盘压缩缓存/重新
  /// 压缩取回，见 [_restoreDraftAttachmentPayload]）——保护 Web 端
  /// localStorage（约 5MB）不被草稿撑爆：一旦爆掉，**整个对话持久化
  /// 都会静默失败**（不止草稿）。桌面端无硬限，但预算也能避免每次
  /// 防抖持久化编码数 MB 字符串。
  static const int _kDraftB64BudgetBytes = 1500 * 1024;

  /// 当前 pending 附件的草稿快照签名：文字未变但附件变了时也要保存。
  /// 含 base64Data 长度——预压缩完成（base64 从原始大字节变为压缩
  /// 产物）也会触发一次保存，把可零等待的载荷落进草稿。
  List<String> _draftAttSignature([List<Attachment>? attachments]) =>
      (attachments ?? _pendingAttachments)
          .map(
            (a) => jsonEncode([
              a.id,
              a.hash,
              a.fileType,
              a.base64Data?.length,
              a.fileName,
              a.mimeType,
              a.storagePath,
              a.fileSize,
              a.createdAt.toIso8601String(),
              a.thumbnailPath,
              a.missingOriginal,
              a.conversationId,
            ]),
          )
          .toList();

  /// Stable signature for occurrence metadata that can change while its
  /// serialized `@name` text stays the same.
  String _draftInlineReferenceSignature([
    List<InlineMessageReference>? references,
  ]) => jsonEncode(
    (references ?? _draftInlineReferenceSnapshot)
        .map((reference) => reference.toMap())
        .toList(),
  );

  /// 生成待保存的附件草稿快照（深拷贝，与 pending 列表无引用共享）。
  ///
  /// 仅图片附件携带 base64Data，且必须是"已压缩完成/小图"的可直接
  /// 发送载荷（≤ 阈值）——未压缩完的原始大 base64 不携带（体积无谓
  /// 膨胀），恢复时重新读文件并触发预压缩。文件附件只存引用，
  /// 恢复时重新读取编码。总携带量受 [_kDraftB64BudgetBytes] 预算约束。
  List<Attachment> _draftAttachmentSnapshot([ChatComposerWidget? ownerWidget]) {
    final conversationId = (ownerWidget ?? widget).conversationId;
    var budget = _kDraftB64BudgetBytes;
    return _pendingAttachments.map((a) {
      var includeB64 = false;
      if (a.fileType == 'image' &&
          attachmentHasReadyPayload(a, maxBytes: imageCompressThresholdBytes)) {
        // base64 体积 ≈ 4/3 × 原始字节；预算内才携带
        final payloadLen = a.base64Data!.length * 3 ~/ 4;
        if (payloadLen <= budget) {
          includeB64 = true;
          budget -= payloadLen;
        }
      }
      final copy = Attachment.fromMap(a.toMap(includeBase64Data: includeB64));
      // 草稿归属当前对话：恢复后的清理/缓存定位使用
      copy.conversationId ??= conversationId;
      return copy;
    }).toList();
  }

  /// Persist the latest provider-owned snapshot when the app backgrounds.
  /// Dirty composer input is copied only while the provider still matches the
  /// last value this composer saved, so a stale composer cannot undo a newer
  /// clear, send, or draft update.
  Future<bool> _flushDraftForLifecycle(ChatComposerWidget w) async {
    final convId = w.conversationId;
    if (convId == null || w.editingMessageId != null) {
      return _conversationsNotifier.persistSnapshotForAttachmentCleanup();
    }
    final references = _draftInlineReferenceSnapshot;
    final referenceSignature = _draftInlineReferenceSignature(references);
    final attachments = _draftAttachmentSnapshot(w);
    final attachmentSignature = _draftAttSignature(attachments);
    final isDirty =
        _lastDraftInMemory != _serializedEditorText ||
        _lastDraftInMemoryAttSignature.toString() !=
            attachmentSignature.toString() ||
        _lastDraftInMemoryInlineReferenceSignature != referenceSignature;
    final providerRevision = _conversationsNotifier.draftRevision(convId);
    final durableRevision = _lastDurableDraftConversationId == convId
        ? _lastDurableDraftRevision
        : -1;
    if (providerRevision == _lastDraftMemoryRevision &&
        (isDirty || providerRevision > durableRevision)) {
      return _persistDraftSnapshotImmediately(w);
    }
    return _conversationsNotifier.persistSnapshotForAttachmentCleanup();
  }

  /// Capture the draft while this State is still alive, then update Riverpod
  /// after widget teardown has left the build/finalize lifecycle. Riverpod
  /// rejects synchronous provider notifications from State.dispose().
  void _saveDraftAfterDispose(ChatComposerWidget w) {
    final convId = w.conversationId;
    if (convId == null || w.editingMessageId != null) {
      return;
    }
    final draftInlineReferences = _draftInlineReferenceSnapshot;
    final draftAttachments = _draftAttachmentSnapshot(w);
    final textToSave = _serializedEditorText;
    final token = _conversationsNotifier.stageDraftForTeardown(
      convId,
      textToSave,
      draftAttachments: draftAttachments,
      draftInlineReferences: draftInlineReferences,
      expectedDraftRevision: _lastDraftMemoryRevision,
    );
    if (token == null) return;
    scheduleMicrotask(() {
      unawaited(
        _conversationsNotifier.flushStagedDraft(convId, token).catchError((
          Object e,
        ) {
          debugPrint('[ChatComposer] failed to save draft after dispose: $e');
        }),
      );
    });
  }

  /// Persists the current draft snapshot and reports whether it reached
  /// storage. File cleanup must wait for this before deleting a referenced path.
  Future<bool> _persistDraftSnapshotImmediately(
    ChatComposerWidget w, {
    int? expectedGeneration,
  }) async {
    final convId = w.conversationId;
    if (w.editingMessageId != null) return false;
    // Attachments in a composer without a conversation cannot be referenced by
    // a persisted draft, so their files are safe to clean up immediately.
    if (convId == null) return true;
    final textToSave = _serializedEditorText;
    final draftAttachments = _draftAttachmentSnapshot(w);
    final attachmentSignature = _draftAttSignature(draftAttachments);
    final draftInlineReferences = _draftInlineReferenceSnapshot;
    final inlineReferenceSignature = _draftInlineReferenceSignature(
      draftInlineReferences,
    );
    // Only scheduled writes can wait. Lifecycle and attachment callers
    // must hand off their snapshot synchronously, even during IME composition.
    if (expectedGeneration != null) {
      final expectedRevision = _lastDraftMemoryRevision;
      await _conversationsNotifier.ready;
      if (!_isCurrentDraftSave(expectedGeneration, convId) ||
          _conversationsNotifier.draftRevision(convId) != expectedRevision) {
        return false;
      }
    }
    final save = _conversationsNotifier.saveDraftAndWait(
      convId,
      textToSave,
      draftAttachments: draftAttachments,
      draftInlineReferences: draftInlineReferences,
    );
    // saveDraftAndWait updates provider memory synchronously before starting
    // persistence. Record that ownership now; the Future<bool> below remains
    // the separate durability acknowledgement.
    final memoryRevision = _conversationsNotifier.draftRevision(convId);
    _lastDraftInMemory = textToSave;
    _lastDraftInMemoryAttSignature = attachmentSignature;
    _lastDraftInMemoryInlineReferenceSignature = inlineReferenceSignature;
    _lastDraftMemoryRevision = memoryRevision;
    // The memory baseline was recorded before the await. The result is only
    // the durable-storage acknowledgement; there is no state access after it.
    final saved = await save;
    if (saved && _lastDraftMemoryRevision == memoryRevision) {
      _lastDurableDraftConversationId = convId;
      _lastDurableDraftRevision = memoryRevision;
    }
    return saved;
  }

  Future<void> _queueDraftAttachmentFileDelete(
    String storagePath, {
    String? attachmentConversationId,
  }) async {
    final convId = attachmentConversationId ?? widget.conversationId;
    if (convId == null) {
      await _deletePendingAttachmentFile(storagePath);
      return;
    }
    _conversationsNotifier.queueDraftAttachmentFileDelete(storagePath);
  }

  /// 附件变化（添加/移除/编辑）后调度一次草稿保存（防抖，与文字
  /// 共用同一计时器）。文字未变时原有 skip 逻辑会拦下冗余保存，
  /// 因此这里不能只依赖文字——见 [_draftAttSignature]。
  void _scheduleDraftSave() {
    if (widget.editingMessageId != null ||
        widget.conversationId == null ||
        _isDraftComposing) {
      return;
    }
    _draftRetryCount = 0;
    _draftRetryTimer?.cancel();
    _draftRetryTimer = null;
    _draftTimer?.cancel();
    final generation = _draftSaveGeneration;
    final conversationId = widget.conversationId!;
    _draftTimer = Timer(const Duration(milliseconds: 500), () {
      _draftTimer = null;
      if (!_isCurrentDraftSave(generation, conversationId)) return;
      _draftMaxTimer?.cancel();
      _draftMaxTimer = null;
      if (_draftSnapshotIsDirty(widget)) {
        _requestScheduledDraftPersist(
          widget,
          generation: generation,
          conversationId: conversationId,
        );
      }
    });
    _scheduleDraftMaximum(generation, conversationId);
  }

  void _scheduleDraftMaximum(int generation, String conversationId) {
    if (_draftMaxTimer != null ||
        !_isCurrentDraftSaveContext(generation, conversationId)) {
      return;
    }
    final delay = _draftMaximumDue ? Duration.zero : const Duration(seconds: 3);
    _draftMaximumDue = false;
    _draftMaxTimer = Timer(delay, () {
      _draftMaxTimer = null;
      if (_isDraftComposing) {
        // Wait for commit without giving each new syllable a fresh 3s.
        _draftMaximumDue = true;
        return;
      }
      if (!_isCurrentDraftSaveContext(generation, conversationId)) return;
      if (_draftSnapshotIsDirty(widget)) {
        _requestScheduledDraftPersist(
          widget,
          generation: generation,
          conversationId: conversationId,
        );
        _scheduleDraftMaximum(generation, conversationId);
      }
    });
  }

  bool get _isDraftComposing =>
      _textController.value.composing.isValid &&
      !_textController.value.composing.isCollapsed;

  bool _isCurrentDraftSaveContext(int generation, String conversationId) =>
      mounted &&
      generation == _draftSaveGeneration &&
      widget.conversationId == conversationId &&
      widget.editingMessageId == null;

  bool _isCurrentDraftSave(int generation, String conversationId) =>
      _isCurrentDraftSaveContext(generation, conversationId) &&
      !_isDraftComposing;

  bool _draftSnapshotIsDirty(ChatComposerWidget w) {
    final conversationId = w.conversationId;
    if (conversationId == null) return false;
    final providerRevision = _conversationsNotifier.draftRevision(
      conversationId,
    );
    if (providerRevision != _lastDraftMemoryRevision) return false;
    return _lastDraftInMemory != _serializedEditorText ||
        _lastDraftInMemoryAttSignature.toString() !=
            _draftAttSignature().toString() ||
        _lastDraftInMemoryInlineReferenceSignature !=
            _draftInlineReferenceSignature() ||
        providerRevision >
            (_lastDurableDraftConversationId == conversationId
                ? _lastDurableDraftRevision
                : -1);
  }

  void _cancelDraftSaveTimers() {
    _draftSaveGeneration++;
    _draftMaximumDue = false;
    _draftTimer?.cancel();
    _draftTimer = null;
    _draftMaxTimer?.cancel();
    _draftMaxTimer = null;
    _draftRetryTimer?.cancel();
    _draftRetryTimer = null;
    _draftPersistPending.clear();
  }

  void _requestScheduledDraftPersist(
    ChatComposerWidget w, {
    required int generation,
    required String conversationId,
  }) {
    if (!_isCurrentDraftSave(generation, conversationId) ||
        !_draftSnapshotIsDirty(w)) {
      return;
    }
    if (!_draftPersistInFlightConversations.add(conversationId)) {
      _draftPersistPending[conversationId] = (
        generation: generation,
        conversationId: conversationId,
      );
      return;
    }
    unawaited(() async {
      var saved = false;
      try {
        saved = await _persistDraftSnapshotImmediately(
          w,
          expectedGeneration: generation,
        );
      } catch (error) {
        debugPrint('[ChatComposer] draft autosave failed: $error');
      } finally {
        _draftPersistInFlightConversations.remove(conversationId);
      }

      final pending = _draftPersistPending.remove(conversationId);
      if (pending != null &&
          _isCurrentDraftSave(pending.generation, pending.conversationId) &&
          _draftSnapshotIsDirty(widget)) {
        _requestScheduledDraftPersist(
          widget,
          generation: pending.generation,
          conversationId: pending.conversationId,
        );
        return;
      }
      if (!_isCurrentDraftSave(generation, conversationId)) return;
      if (saved) {
        _draftRetryCount = 0;
      } else {
        _scheduleDraftRetry(generation, conversationId);
      }
    }());
  }

  void _scheduleDraftRetry(int generation, String conversationId) {
    if (!_isCurrentDraftSave(generation, conversationId) ||
        _draftRetryCount > 0) {
      return;
    }
    _draftRetryCount++;
    _draftRetryTimer?.cancel();
    _draftRetryTimer = Timer(const Duration(milliseconds: 500), () {
      _draftRetryTimer = null;
      if (_isCurrentDraftSave(generation, conversationId) &&
          _draftSnapshotIsDirty(widget)) {
        _requestScheduledDraftPersist(
          widget,
          generation: generation,
          conversationId: conversationId,
        );
      }
    });
  }

  void _trackDraftComposition() {
    final composing =
        _textController.value.composing.isValid &&
        !_textController.value.composing.isCollapsed;
    if (!_wasDraftComposing && composing) {
      _draftTimer?.cancel();
      _draftTimer = null;
      _draftRetryTimer?.cancel();
      _draftRetryTimer = null;
      final conversationId = widget.conversationId;
      if (widget.editingMessageId == null && conversationId != null) {
        _scheduleDraftMaximum(_draftSaveGeneration, conversationId);
      }
    } else if (_wasDraftComposing &&
        !composing &&
        widget.editingMessageId == null) {
      _scheduleDraftSave();
    }
    _wasDraftComposing = composing;
  }

  /// 恢复该对话的附件草稿（替换当前 pending）。
  ///
  /// - 图片附件：base64Data 为预压缩产物时直接可用（发送零等待，
  ///   无需读文件）；否则先查磁盘压缩缓存，再读原文件重新预压缩。
  /// - 文件附件：异步读原文件并重新 base64 编码。
  /// - 预览字节（原始图）异步从 storagePath 读取。
  ///
  /// **深拷贝**：草稿附件是对话持有的对象，恢复进 pending 后会被
  /// 预压缩/文件编码就地修改——直接引用会把大体积 base64 写回
  /// 对话状态，撑爆持久化。
  void _restoreDraftAttachments(List<Attachment> attachments) {
    _pendingAttachmentDraftGeneration++;
    _cameraCapturePreview = null;
    _cameraCapturePreviewSaving = false;
    _cameraPreviewAttachmentKeys.clear();
    _cameraCapturePreviewMotionKey = null;
    _pendingAttachmentImports.clear();
    _pendingAttachmentEditRequests.clear();
    _savingImages.clear();
    final copies = attachments
        .map((a) => Attachment.fromMap(a.toMap(includeBase64Data: true)))
        .toList();
    _removedEditAttachments.clear();
    setState(() {
      _pendingAttachments.clear();
      _pendingImageBytes.clear();
      if (copies.isNotEmpty) {
        _pendingAttachments.addAll(copies);
      }
    });
    for (final att in copies) {
      unawaited(_restoreDraftAttachmentPayload(att));
    }
  }

  /// 恢复单个草稿附件的载荷（base64Data/预览字节），并重新触发
  /// 未完成的后台预压缩。
  Future<void> _restoreDraftAttachmentPayload(Attachment att) async {
    if (att.missingOriginal) return;
    // 图片且已有可直接发送的压缩载荷：零 IO 恢复
    if (att.fileType == 'image' &&
        attachmentHasReadyPayload(att, maxBytes: imageCompressThresholdBytes)) {
      await _loadDraftPreviewFromDisk(att);
      return;
    }
    if (att.fileType == 'image') {
      // 磁盘压缩缓存优先（选中时预压缩/发送时压缩的产物）：
      // 避免每次重进对话都重新压缩；缓存命中即零等待。
      final cached = await AttachmentStorage.readCompressedImage(
        conversationId: att.conversationId ?? widget.conversationId,
        hash: att.hash,
      );
      if (!mounted || !_pendingAttachments.contains(att)) return;
      if (cached != null &&
          cached.bytes.length <= imageCompressThresholdBytes) {
        att.base64Data = base64Encode(cached.bytes);
        att.compressedCachePersisted = true;
        await _loadDraftPreviewFromDisk(att);
        return;
      }
    }
    if (att.storagePath.isEmpty) {
      // 无法读取（理论上草稿总是带 storagePath）：发送路径兜底
      if (att.fileType == 'image' && att.base64Data != null) {
        await _loadDraftPreviewFromDisk(att);
      }
      return;
    }
    // An old restore must not cancel cache cleanup or replace a newer preview.
    final bytes = await AttachmentStorage.readFile(att.storagePath);
    if (bytes == null || !mounted || !_pendingAttachments.contains(att)) return;
    if (att.fileType == 'image') {
      // 重新触发后台预压缩（结果写回 base64Data + 磁盘缓存）
      await _preCompressPendingImage(
        att,
        bytes,
        conversationId: att.conversationId ?? widget.conversationId,
      );
      if (!mounted || !_pendingAttachments.contains(att)) return;
      setState(() {
        _pendingImageBytes[att.id] = bytes;
      });
    } else {
      // 文件：重新 base64 编码（发送载荷）
      att.base64Data = base64Encode(bytes);
      if (!mounted) return;
      setState(() {
        _pendingImageBytes[att.id] = bytes;
      });
    }
  }

  /// 从磁盘读取原始字节作为预览（不覆盖已就绪的发送载荷）。
  Future<void> _loadDraftPreviewFromDisk(Attachment att) async {
    if (att.storagePath.isEmpty) return;
    final bytes = await AttachmentStorage.readFile(att.storagePath);
    if (bytes == null || !mounted || !_pendingAttachments.contains(att)) return;
    setState(() {
      _pendingImageBytes[att.id] = bytes;
    });
  }

  /// Pre-populates the pending attachments area with the original message's
  /// attachments when entering edit mode. For image attachments, loads the
  /// bytes from storage so the preview chip can display the thumbnail.
  void _loadEditingAttachments(List<Attachment>? attachments) {
    _pendingAttachmentDraftGeneration++;
    _cameraCapturePreview = null;
    _cameraCapturePreviewSaving = false;
    _cameraPreviewAttachmentKeys.clear();
    _cameraCapturePreviewMotionKey = null;
    _pendingAttachmentImports.clear();
    _pendingAttachmentEditRequests.clear();
    _savingImages.clear();
    // 新的编辑会话：无论目标消息有没有附件，都先重置本会话状态——
    // 1) 清空上一会话遗留的 pending 附件：切换编辑目标到无附件消息
    //    时若不清理，陈旧附件芯片仍显示且可移除，其移除会误删仍被
    //    原消息引用图片的压缩缓存（编辑会话外移除 = 立即清理）；
    // 2) 清空"待重发时清理"记录：避免在无附件消息上提交时，误删
    //    上一会话推迟清理的缓存。
    _removedEditAttachments.clear();
    setState(() {
      _pendingAttachments.clear();
      _pendingImageBytes.clear();
      if (attachments != null && attachments.isNotEmpty) {
        _pendingAttachments.addAll(attachments);
      }
    });
    if (attachments == null || attachments.isEmpty) return;
    // Load image bytes asynchronously for preview
    for (final att in attachments) {
      if (!att.missingOriginal &&
          att.fileType == 'image' &&
          att.storagePath.isNotEmpty) {
        AttachmentStorage.readFile(att.storagePath).then((bytes) {
          if (bytes != null && mounted && _pendingAttachments.contains(att)) {
            setState(() {
              _pendingImageBytes[att.id] = bytes;
            });
          }
        });
      }
    }
  }

  /// Debounced draft save triggered by text changes.
  /// Only calls setState when send-button enabled state transitions
  /// (empty ↔ non-empty) to avoid rebuilding the entire composer
  /// widget tree on every keystroke.
  void _onTextChanged(String text) {
    if (_textController.value.composing.isValid &&
        !_textController.value.composing.isCollapsed) {
      return;
    }
    // The same live panel serves @ mentions and the Skill / Tools entries in
    // the add menu. The controller listener tracks caret movement; email and
    // embedded literal @ signs never open it.
    _syncMentionPanelFromController();
    // Only rebuild when send-button enabled state changes
    final hasTextNow = text.trim().isNotEmpty;
    if (_lastHadText == null || _lastHadText != hasTextNow) {
      _lastHadText = hasTextNow;
      setState(() {});
    }
    // Skip draft saving in edit mode — the text is for editing a sent
    // message, not composing a new one.
    if (widget.editingMessageId != null) return;
    _scheduleDraftSave();
  }

  void _handleSubmitted(String text) async {
    _clearInlineTokenExits();
    if (_sendingSkillMessage) return;
    if (widget.canSubmit?.call() == false) return;
    if (_savingImages.isNotEmpty ||
        _pendingAttachmentImports.isNotEmpty ||
        _cameraCapturePreview != null)
      return;
    if (text.trim().isEmpty && _pendingAttachments.isEmpty) return;
    if (_pendingAttachments.any((a) => a.missingOriginal)) {
      final s = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${s.attachmentMissing} · ${s.attachmentHealth}'),
        ),
      );
      return;
    }

    // 流式守卫（与 Enter 键路径一致）：流式期间发送按钮被替换为停止
    // 按钮，但全屏编辑器的发送路径没有按钮级保护——chat_page 的
    // _onMessageSend 对流式中的对话静默 return，不清空这里会导致
    // 用户输入被静默丢弃。守卫：流式中不发送、保留输入。
    final streamingConvs = ref.read(streamingConversationsProvider);
    if (widget.conversationId != null &&
        streamingConvs.contains(widget.conversationId)) {
      return;
    }

    if (widget.editingMessageId != null) {
      // Edit mode: call onEditSend with the message id, edited text,
      // and all pending attachments (original + newly added, minus removed).
      final attachments = [..._pendingAttachments];
      // 确定重发：清理编辑期间被移除图片的压缩缓存。移除时推迟
      // （用户可能取消编辑，见 _removePendingAttachment），此刻才
      // 确认删除；同一张图（同 hash）在发送前又被加回时不删——
      // 新消息仍需要它的缓存。等待在途预压缩完成后删除。
      final removed = [..._removedEditAttachments];
      if (widget.onEditSendWithReferences != null) {
        widget.onEditSendWithReferences!(
          widget.editingMessageId!,
          text.trim(),
          attachments,
          List.unmodifiable(_selectedSkillIds),
          Map.unmodifiable(_skillNames),
          List.unmodifiable(_selectedToolNames),
          Map.unmodifiable(_selectedSkillContentSnapshots),
          _inlineReferenceSnapshot,
        );
      } else {
        widget.onEditSend?.call(
          widget.editingMessageId!,
          text.trim(),
          attachments,
        );
      }
      for (final a in removed) {
        if (attachments.any((n) => n.hash == a.hash)) continue;
        unawaited(
          _deleteCompressedCacheAfterPreCompress(
            a,
            conversationId: _editSessionConversationId,
          ),
        );
      }
      _clearPendingAttachments();
      _textController.clear();
      // Cancel any pending draft timer in edit mode
      _cancelDraftSaveTimers();
      _lastDraftInMemory = '';
      _lastDraftInMemoryAttSignature = const [];
      _lastDraftInMemoryInlineReferenceSignature = '[]';
      return;
    }

    if ((_selectedSkillIds.isNotEmpty || _selectedToolNames.isNotEmpty) &&
        (widget.onSendWithReferences != null ||
            widget.onSendWithSkillIds != null)) {
      final sendConversationId = widget.conversationId;
      final sendAssistantId = widget.assistantId;
      setState(() => _sendingSkillMessage = true);
      bool accepted = false;
      try {
        accepted = widget.onSendWithReferences != null
            ? await widget.onSendWithReferences!(
                text.trim(),
                [..._pendingAttachments],
                List.unmodifiable(_selectedSkillIds),
                List.unmodifiable(_selectedToolNames),
                _inlineReferenceSnapshot,
              )
            : await widget.onSendWithSkillIds!(text.trim(), [
                ..._pendingAttachments,
              ], List.unmodifiable(_selectedSkillIds));
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.chatSkillsFailed),
            ),
          );
        }
        return;
      } finally {
        if (mounted) setState(() => _sendingSkillMessage = false);
      }
      if (!mounted ||
          widget.conversationId != sendConversationId ||
          widget.assistantId != sendAssistantId) {
        return;
      }
      if (!accepted) return;
    } else {
      widget.onSend(text.trim(), [..._pendingAttachments]);
    }
    _selectedSkillIds = const [];
    _selectedToolNames = const [];
    _selectedSkillContentSnapshots.clear();
    _dismissReferenceChooser();
    _clearPendingAttachments();
    _textController.clear();

    // Clear the draft (text + attachments) for this conversation after
    // sending
    final convId = widget.conversationId;
    if (convId != null) {
      _cancelDraftSaveTimers();
      ref
          .read(conversationsProvider.notifier)
          .saveDraft(
            convId,
            '',
            draftAttachments: const [],
            draftInlineReferences: const [],
          );
      _lastDraftInMemory = '';
      _lastDraftInMemoryAttSignature = const [];
      _lastDraftInMemoryInlineReferenceSignature = '[]';
      _lastDraftMemoryRevision = _conversationsNotifier.draftRevision(convId);
    }
  }

  /// Clear all pending attachments.
  ///
  /// 注意：发送后**不删除** temp_edited 文件——消息已持久化引用该文件，
  /// 删除会让发送后的气泡预览/加载失败（“无法加载文件”）。
  /// 未被发送的编辑产物由 _removePendingAttachment 在用户移除时清理；
  /// 消息删除时由 _deleteMessage 的 isReferencedElsewhere 检查清理；
  /// 编辑提交后未被引用的孤儿文件由删除整个对话时的附件清理兜底。
  void _clearPendingAttachments() {
    _pendingAttachmentDraftGeneration++;
    _cameraCapturePreview = null;
    _cameraCapturePreviewSaving = false;
    _cameraPreviewAttachmentKeys.clear();
    _cameraCapturePreviewMotionKey = null;
    _pendingAttachmentImports.clear();
    _pendingAttachmentEditRequests.clear();
    _savingImages.clear();
    _pendingAttachments.clear();
    _pendingImageBytes.clear();
    // 编辑会话结束（提交或取消）：不再有"待重发时清理"的附件。
    // 提交路径已在 _handleSubmitted 中完成清理；取消路径原消息仍
    // 引用这些附件，缓存本来就不该删。
    _removedEditAttachments.clear();
  }

  void _restoreFullscreenEditorValue(TextEditingValue value) {
    final references = _mapInlineReferencesThroughEdit(
      _serializedEditorText,
      value.text,
      _untrimmedInlineReferenceRanges,
    );
    final wasRestoringEditorSnapshot = _restoringEditorSnapshot;
    _restoringEditorSnapshot = true;
    try {
      _textController.value = value;
      _restoreInlineReferenceState(references);
      _textController.value = TextEditingValue(
        text: _textController.text,
        selection: _editorSelectionFromSerialized(
          value.selection,
          value.text,
          references,
        ),
      );
    } finally {
      _restoringEditorSnapshot = wasRestoringEditorSnapshot;
    }
    _previousInlineText = _textController.text;
    _previousInlineSelection = _textController.selection;
    _onTextChanged(value.text);
  }

  void _showComposerFullscreenEditor() {
    // The editor lives on the root navigator and can outlive a temporary
    // topic. Preserve its text for copying without writing to a new topic.
    if (_fullscreenInvalidation != null) return;
    final invalidation = _fullscreenInvalidation = Completer<void>();
    final initialValue = TextEditingValue(
      text: _serializedEditorText,
      selection: _serializedEditorSelection(_textController.selection),
    );
    // No new image edits can start while this modal is open.
    final pending = _savingImages.isEmpty
        ? null
        : Future.wait(_savingImages.values.map((save) => save.token.future));
    showDialog(
      context: context,
      builder: (ctx) => _FullscreenComposerEditorDialog(
        pending: pending,
        invalidation: invalidation,
        initialValue: initialValue,
        onClose: (value) {
          if (!mounted) return;
          // Preserve content back to the main input field
          // instead of discarding it.
          _restoreFullscreenEditorValue(value);
        },
        onSend: (value) {
          if (!mounted) return;
          // 流式守卫（_handleSubmitted 内）可能提前 return：
          // 先把对话框文本回写主输入框，守卫拦截时不丢输入
          // （否则用户刚编辑的文本永久丢失，保留的是打开
          // 对话框前的旧文本）。程序化赋值不触发 onChanged，
          // 需显式调用 _onTextChanged（与关闭按钮路径一致）
          // 以调度防抖草稿保存。
          if (_textController.value != value) {
            _restoreFullscreenEditorValue(value);
          }
          _handleSubmitted(_serializedEditorText);
        },
      ),
    ).whenComplete(() {
      if (_fullscreenInvalidation == invalidation)
        _fullscreenInvalidation = null;
    });
  }
}

/// 全屏编辑消息对话框。
///
/// 点击右上角叉叉与按系统返回键/导航键（[PopScope]）走同一条
/// [_closePreservingContent] 路径：都把编辑内容回写到主输入框，而不是
/// 直接丢弃。点击遮罩（barrier）/桌面 Esc 也会被 [PopScope] 拦截并走
/// 同一条保留路径。输入控制器由本组件持有并在组件销毁（对话框退出动画
/// 结束、路由被移除）时才 dispose，避免在退出动画期间仍被 TextField
/// 引用时触发 "A TextEditingController was used after being disposed"。
class _FullscreenComposerEditorDialog extends StatefulWidget {
  const _FullscreenComposerEditorDialog({
    required this.invalidation,
    required this.pending,
    required this.initialValue,
    required this.onClose,
    required this.onSend,
  });

  final Completer<void> invalidation;
  final TextEditingValue initialValue;
  final Future<List<void>>? pending;

  /// Called when the user closes the dialog (X button or back key).
  /// Receives the final edited text so the caller can preserve it.
  final ValueChanged<TextEditingValue> onClose;

  /// Called when the user sends. Receives the final edited text.
  final ValueChanged<TextEditingValue> onSend;

  @override
  State<_FullscreenComposerEditorDialog> createState() =>
      _FullscreenComposerEditorDialogState();
}

class _FullscreenComposerEditorDialogState
    extends State<_FullscreenComposerEditorDialog> {
  late final TextEditingController _editingController =
      TextEditingController.fromValue(widget.initialValue);

  /// Guards against double-invocation (e.g. X tapped while back key is
  /// pressed during the exit animation, or a rapid double-tap).
  bool _closed = false;
  bool get _unavailable => widget.invalidation.isCompleted;

  @override
  void initState() {
    super.initState();
    widget.invalidation.future.then((_) {
      if (mounted && !_closed) setState(() {});
    });
  }

  @override
  void dispose() {
    _editingController.dispose();
    super.dispose();
  }

  /// Close the dialog while preserving the edited content back to the main
  /// input field. Shared by the top-right X button, the system back key,
  /// barrier taps and desktop Esc (all flow through [PopScope]).
  /// Pop first: the dialog closes even if the callback throws, and the
  /// State stays mounted through the exit animation so the callback still
  /// runs safely.
  void _closePreservingContent() {
    if (_closed) return;
    _closed = true;
    Navigator.pop(context);
    if (!_unavailable) widget.onClose(_editingController.value);
  }

  void _send() {
    if (_closed || _unavailable) return;
    _closed = true;
    Navigator.pop(context);
    widget.onSend(_editingController.value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final media = MediaQuery.of(context);
    final availableHeight =
        (media.size.height -
                media.viewInsets.bottom -
                media.padding.vertical -
                16)
            .clamp(0.0, 640.0);
    Widget editorField({required bool expands, required double padding}) =>
        TextField(
          controller: _editingController,
          minLines: expands ? null : 1,
          maxLines: null,
          expands: expands,
          textAlignVertical: TextAlignVertical.top,
          autofocus: true,
          decoration: InputDecoration(
            hintText: l10n.chatMessageHint,
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.all(padding),
          ),
        );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _unavailable) return;
        _closePreservingContent();
      },
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        constraints: BoxConstraints(maxWidth: 800, maxHeight: availableHeight),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 240;
            final textScale = MediaQuery.textScalerOf(context).scale(18) / 18;
            final ultraCompact =
                constraints.maxHeight < 112 ||
                (constraints.maxHeight < 320 && textScale > 1.3);
            final ultraCompactFieldHeight = (64 * textScale)
                .clamp(64.0, 192.0)
                .toDouble();
            final header = Row(
              children: [
                Expanded(
                  child: ConstrainedText(
                    _unavailable
                        ? l10n.chatDraftUnavailable
                        : l10n.chatEditMessage,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _closePreservingContent,
                  tooltip: l10n.actionClose,
                  style: compact
                      ? IconButton.styleFrom(
                          minimumSize: Size.square(ultraCompact ? 32 : 40),
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                        )
                      : null,
                ),
              ],
            );
            final editor = ultraCompact
                ? SizedBox(
                    height: ultraCompactFieldHeight,
                    child: editorField(expands: false, padding: 4),
                  )
                : Expanded(
                    child: editorField(
                      expands: true,
                      padding: compact ? 8 : 12,
                    ),
                  );
            final action = Align(
              alignment: Alignment.centerRight,
              child: _unavailable
                  ? FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: Size(
                          48,
                          ultraCompact
                              ? 28
                              : compact
                              ? 36
                              : 40,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 12 : 16,
                          vertical: ultraCompact ? 0 : 8,
                        ),
                      ),
                      icon: Icon(Icons.copy, size: ultraCompact ? 16 : 18),
                      label: ConstrainedText(l10n.chatCopy, maxLines: 1),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await Clipboard.setData(
                            ClipboardData(text: _editingController.text),
                          );
                          if (mounted)
                            messenger.showSnackBar(
                              SnackBar(content: Text(l10n.chatCopied)),
                            );
                        } catch (error) {
                          if (mounted)
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  l10n.codeCopyFailed(error.toString()),
                                ),
                              ),
                            );
                        }
                      },
                    )
                  : FutureBuilder<List<void>>(
                      future: widget.pending,
                      builder: (_, snapshot) => FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: Size(
                            48,
                            ultraCompact
                                ? 28
                                : compact
                                ? 36
                                : 40,
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 12 : 16,
                            vertical: ultraCompact ? 0 : 8,
                          ),
                        ),
                        icon: Icon(
                          Icons.arrow_upward_rounded,
                          size: ultraCompact ? 16 : 18,
                        ),
                        label: ConstrainedText(
                          l10n.actionSend,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed:
                            snapshot.connectionState == ConnectionState.waiting
                            ? null
                            : _send,
                      ),
                    ),
            );
            final verticalGap = ultraCompact
                ? 2.0
                : compact
                ? 4.0
                : 12.0;
            final content = Padding(
              padding: EdgeInsets.all(
                ultraCompact
                    ? 2
                    : compact
                    ? 8
                    : 16,
              ),
              child: Column(
                mainAxisSize: ultraCompact
                    ? MainAxisSize.min
                    : MainAxisSize.max,
                children: [
                  header,
                  SizedBox(height: verticalGap),
                  editor,
                  SizedBox(height: verticalGap),
                  action,
                ],
              ),
            );
            if (!ultraCompact) {
              return SizedBox(
                width: constraints.maxWidth,
                height: constraints.maxHeight,
                child: content,
              );
            }
            return SizedBox(
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            header,
                            SizedBox(height: verticalGap),
                            editor,
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: verticalGap),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 2),
                    child: action,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
