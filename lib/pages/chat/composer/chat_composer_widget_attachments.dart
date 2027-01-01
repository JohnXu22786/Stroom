part of 'chat_composer_widget.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatComposerAttachmentsExt on ChatComposerWidgetState {
  _PendingAttachmentOrigin _capturePendingAttachmentOrigin() => (
        conversationId: widget.conversationId,
        draftGeneration: _pendingAttachmentDraftGeneration,
      );

  // ═══════════════════════════════════════════════════════════════
  // Attachment / File pickers
  // ═══════════════════════════════════════════════════════════════

  void _showAttachmentPicker(WidgetBuilder settings) {
    showChatAttachmentPanel(
      context: context,
      settings: settings,
      present: _showFloatingPanel,
      onPickFromCamera: _pickFromCamera,
      // 设备相册直接打开（不再弹出中间选择对话框）
      onPickFromGallery: _pickFromGallery,
      onPickFromFilePicker: _pickFromFilePicker,
      onPickFromAppFiles: _pickFromAppFiles,
    );
  }

  /// Pick from app internal files (images, documents, etc.).
  /// Uses the new unified file picker with folder hierarchy, multi-select,
  /// cross-folder selection, and preview bar.
  Future<void> _pickFromAppFiles() async {
    final origin = _capturePendingAttachmentOrigin();
    try {
      final result = await showAppFilePickerDialog(context);
      if (result == null || result.isEmpty) return;
      for (final entry in result) {
        await _addPendingAttachment(
          entry.key,
          entry.value,
          origin: origin,
          showImportedSnackBar: false,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .chatAttachmentImportFailed(e.toString()),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _cancelCameraPreview() {
    setState(() {
      _cameraCapturePreviewMotionKey = null;
      _cameraCapturePreview = null;
      _cameraCapturePreviewSaving = false;
    });
  }

  Future<void> _pickFromCamera() async {
    final origin = _capturePendingAttachmentOrigin();
    if (_cameraCaptureActive) return;
    _cameraCaptureActive = true;
    final key = 'camera_capture_preview_item_${UniqueKey()}';
    bool active() =>
        mounted &&
        _cameraCapturePreviewMotionKey == key &&
        _capturePendingAttachmentOrigin() == origin;
    setState(() {
      _cameraCapturePreviewMotionKey = key;
      _cameraCapturePreviewSaving = false;
    });
    final restoreFocus = _focusNode.hasFocus;
    if (restoreFocus) _focusNode.unfocus();
    try {
      final picker = ImagePicker();
      final file = widget.testCameraPicker != null
          ? await widget.testCameraPicker!.call()
          : await pickPhotoWithStroomCamera(
              context,
              systemPicker: () => picker.pickImage(source: ImageSource.camera),
              originKey: _cameraOriginKey,
              isCaptureCurrent: active,
              captureDestinationKey: _cameraPreviewDestinationKey,
              onCapturedPreview: (bytes) async {
                if (!mounted || !active()) return;
                setState(() {
                  _cameraCapturePreview = bytes;
                  _cameraCapturePreviewSaving = false;
                });
                await WidgetsBinding.instance.endOfFrame;
                if (!mounted || !active()) return;
                final destination = _cameraPreviewDestinationKey.currentContext;
                if (destination != null && destination.mounted) {
                  await Scrollable.ensureVisible(
                    destination,
                    alignment: 1,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                  );
                }
              },
              onCapturedPreviewLanded: () {
                if (!mounted || !active()) return;
                setState(() => _cameraCapturePreviewSaving = true);
              },
              onCapturedPreviewUpdated: (bytes) async {
                if (!mounted || !active()) return;
                setState(() {
                  _cameraCapturePreview = bytes;
                  _cameraCapturePreviewSaving = true;
                });
                await WidgetsBinding.instance.endOfFrame;
              },
              testCameraSessions: widget.testCameraSessions,
            );
      if (file == null) return;
      try {
        if (!mounted || !active()) return;
        final bytes = await file.readAsBytes();
        if (!mounted || !active()) return;
        await _addPendingAttachment(
          _cameraCaptureFileName(file),
          bytes,
          origin: origin,
          clearCameraPreview: true,
          showImportedSnackBar: false,
        );
      } finally {
        try {
          await cleanupCameraPhotoFile(file);
        } catch (_) {
          // Attachment import already owns the copied bytes; cleanup is best effort.
        }
      }
    } catch (e) {
      if (mounted && active()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .chatAttachmentCameraFailed(e.toString()),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } finally {
      _cameraCaptureActive = false;
      if (active() && restoreFocus) _focusNode.requestFocus();
      if (active() && _cameraCapturePreview != null) {
        setState(() {
          _cameraCapturePreview = null;
          _cameraCapturePreviewSaving = false;
        });
      }
    }
  }

  /// 从设备相册选取图片
  ///
  /// 支持多选图片，自动适配不同平台：
  /// - Android/iOS: 微信风格的应用内相册选择器；移动 Web: image_picker
  /// - 桌面原生/桌面 Web: file_picker 文件选择器
  /// 不支持时显示清晰的错误信息。
  Future<void> _pickFromGallery() async {
    final origin = _capturePendingAttachmentOrigin();
    try {
      final files = await pickGalleryMedia(
        GalleryMediaKind.image,
        context: context,
      );
      if (files.isEmpty) return;
      for (final file in files) {
        final bytes = await file.readAsBytes();
        await _addPendingAttachment(
          file.name,
          bytes,
          origin: origin,
          showImportedSnackBar: false,
        );
      }
    } on UnsupportedError catch (e) {
      // 平台不支持当前设备的媒体选择能力（极少数情况）
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        final platform = kIsWeb
            ? l10n.chatAttachmentWebPlatform
            : l10n.chatAttachmentCurrentPlatform;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.chatAttachmentGalleryUnsupportedPlatform(
                platform,
                e.toString(),
              ),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final errorMsg = e.toString();
        final l10n = AppLocalizations.of(context)!;
        // 提供更友好的平台相关错误提示
        String userHint;
        if (errorMsg.contains('permission') ||
            errorMsg.contains('denied') ||
            errorMsg.contains('权限')) {
          userHint = l10n.chatAttachmentGalleryPermissionHint;
        } else if (errorMsg.contains('cancelled') ||
            errorMsg.contains('cancel')) {
          return; // 用户取消操作，不显示错误
        } else if (kIsWeb &&
            (errorMsg.contains('NotAllowedError') ||
                errorMsg.contains('not allowed'))) {
          userHint = l10n.chatAttachmentBrowserPermissionHint;
        } else {
          userHint = l10n.chatAttachmentGalleryFallbackHint;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.chatAttachmentImageImportFailed(e.toString(), userHint),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 从设备文件系统选取文件（系统 API）
  ///
  /// 支持所有平台，自动适配不同操作系统：
  /// - Android/iOS: 系统文件选择器
  /// - Web (桌面/移动): 浏览器文件选择器
  /// - 桌面原生: 原生系统文件对话框（定位到系统"文档"目录）
  Future<void> _pickFromFilePicker() async {
    final origin = _capturePendingAttachmentOrigin();
    try {
      final file = await FilePicker.pickFile(
        type: FileType.any,
        initialDirectory: SystemPickDirectories.documents(),
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      await _addPendingAttachment(file.name, bytes, origin: origin);
    } on UnsupportedError catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        final platform = kIsWeb
            ? l10n.chatAttachmentWebPlatform
            : l10n.chatAttachmentCurrentPlatform;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.chatAttachmentFileUnsupportedPlatform(
                platform,
                e.toString(),
              ),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final errorMsg = e.toString();
        final l10n = AppLocalizations.of(context)!;
        String userHint;
        if (errorMsg.contains('permission') ||
            errorMsg.contains('denied') ||
            errorMsg.contains('权限')) {
          userHint = l10n.chatAttachmentFilePermissionHint;
        } else if (errorMsg.contains('cancelled') ||
            errorMsg.contains('cancel')) {
          return; // 用户取消操作，不显示错误
        } else if (kIsWeb &&
            (errorMsg.contains('NotAllowedError') ||
                errorMsg.contains('not allowed'))) {
          userHint = l10n.chatAttachmentBrowserPermissionHint;
        } else {
          userHint = l10n.chatAttachmentFileFallbackHint;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.chatAttachmentFileImportFailed(e.toString(), userHint),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _addPendingAttachment(
    String fileName,
    Uint8List bytes, {
    _PendingAttachmentOrigin? origin,
    bool scheduleDraftSave = true,
    bool clearCameraPreview = false,
    bool showImportedSnackBar = true,
  }) async {
    if (!mounted) return;
    final attachmentOrigin = origin ?? _capturePendingAttachmentOrigin();
    final pending = _PendingAttachmentImport(
      id: UniqueKey().toString(),
      fileName: fileName,
      bytes: bytes,
      origin: attachmentOrigin,
      previewBytes: clearCameraPreview ? _cameraCapturePreview : null,
      previewMotionKey:
          clearCameraPreview ? _cameraCapturePreviewMotionKey : null,
    );
    setState(() {
      _pendingAttachmentImports.add(pending);
      if (clearCameraPreview) {
        _cameraCapturePreview = null;
        _cameraCapturePreviewSaving = false;
      }
    });
    await _savePendingAttachmentImport(
      pending,
      scheduleDraftSave: scheduleDraftSave,
      showImportedSnackBar: showImportedSnackBar,
    );
  }

  Future<void> _retryPendingAttachmentImport(String id) async {
    _PendingAttachmentImport? pending;
    for (final item in _pendingAttachmentImports) {
      if (item.id == id) {
        pending = item;
        break;
      }
    }
    final current = pending;
    if (current == null || current.saving) return;
    setState(() {
      current.saving = true;
      current.error = null;
    });
    await _savePendingAttachmentImport(current);
  }

  void _removePendingAttachmentImport(String id) {
    final index = _pendingAttachmentImports.indexWhere((item) => item.id == id);
    if (index < 0) return;
    setState(() => _pendingAttachmentImports.removeAt(index));
  }

  Future<void> _savePendingAttachmentImport(
    _PendingAttachmentImport pending, {
    bool scheduleDraftSave = true,
    bool showImportedSnackBar = true,
  }) async {
    final fileName = pending.fileName;
    final bytes = pending.bytes;
    final attachmentOrigin = pending.origin;
    final mimeType = lookupMimeType(fileName) ?? 'application/octet-stream';
    final fileType = mimeType.startsWith('image/')
        ? 'image'
        : mimeType.startsWith('video/')
            ? 'video'
            : mimeType.startsWith('audio/')
                ? 'audio'
                : 'document';
    String storagePath;
    try {
      storagePath = await AttachmentStorage.saveFile(fileName, bytes);
    } catch (error) {
      if (mounted && _pendingAttachmentImports.contains(pending)) {
        if (widget.conversationId != attachmentOrigin.conversationId ||
            _pendingAttachmentDraftGeneration !=
                attachmentOrigin.draftGeneration) {
          setState(() => _pendingAttachmentImports.remove(pending));
        } else {
          setState(() {
            pending.saving = false;
            pending.error = error;
          });
        }
      }
      return;
    }
    if (!mounted ||
        !_pendingAttachmentImports.contains(pending) ||
        widget.conversationId != attachmentOrigin.conversationId ||
        _pendingAttachmentDraftGeneration != attachmentOrigin.draftGeneration) {
      // A conversation/draft switch may have completed while the file was
      // being saved. Its unique storage path is not referenced by any draft.
      try {
        await AttachmentStorage.deleteFile(storagePath);
      } catch (_) {
        // Stale-import cleanup is best-effort and must not surface as an error.
      }
      if (mounted && _pendingAttachmentImports.contains(pending)) {
        setState(() => _pendingAttachmentImports.remove(pending));
      }
      return;
    }
    setState(() => _pendingAttachmentImports.remove(pending));
    final hash = AttachmentStorage.computeHash(bytes);

    // Immediately compute base64 for the attachment so it's cached
    // and ready to send without waiting for conversion.
    // Cache for images, audio, video which need base64 for API calls
    // (image_url, input_audio, video_url formats respectively).
    // Also cache text files which may be sent inline.
    final String? base64Data;
    if (fileType == 'image' || fileType == 'audio' || fileType == 'video') {
      base64Data = base64Encode(bytes);
    } else {
      // For document files, base64 may not be needed for API calls
      base64Data = null;
    }

    final att = Attachment(
      fileName: fileName,
      // The picker keeps the original name even if editing changed the format.
      mimeType: fileType == 'image'
          ? _detectEditedImageMimeType(bytes, mimeType)
          : mimeType,
      fileType: fileType,
      hash: hash,
      storagePath: storagePath,
      fileSize: bytes.length,
      base64Data: base64Data,
    );
    if (fileType == 'image') {
      _pendingImageBytes[att.id] = bytes;
      // 选中即后台预压缩：发送时不再等待（isolate 中执行，不阻塞 UI）
      unawaited(
        _preCompressPendingImage(
          att,
          bytes,
          conversationId: attachmentOrigin.conversationId,
        ),
      );
    }
    if (pending.previewBytes != null) {
      _cameraPreviewAttachmentKeys[att.id] = _CameraPreviewHandoff(
        motionKey:
            pending.previewMotionKey ?? 'camera_capture_preview_item_${att.id}',
        finalHash: hash,
        previewBytes: pending.previewBytes!,
      );
    }
    setState(() {
      _pendingAttachments.add(att);
    });
    if (widget.editingMessageId == null && widget.conversationId != null) {
      final draftAttachments = _draftAttachmentSnapshot();
      _conversationsNotifier.updateDraftInMemory(
        widget.conversationId!,
        _serializedEditorText,
        draftAttachments: draftAttachments,
        draftInlineReferences: _draftInlineReferenceSnapshot,
      );
      _lastDraftInMemory = _serializedEditorText;
      _lastDraftInMemoryAttSignature = _draftAttSignature(draftAttachments);
      _lastDraftInMemoryInlineReferenceSignature =
          _draftInlineReferenceSignature();
      _lastDraftMemoryRevision = _conversationsNotifier.draftRevision(
        widget.conversationId!,
      );
    }
    // 附件变化触发草稿保存（文字未变时原有 skip 逻辑靠签名识别）
    if (scheduleDraftSave) _scheduleDraftSave();
    if (mounted) {
      if (showImportedSnackBar) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatAttachmentImported(fileName),
            ),
            behavior: SnackBarBehavior.floating,
            margin: EdgeInsets.only(
              top: 8,
              left: 16,
              right: 16,
              bottom: MediaQuery.of(context).padding.top + 48,
            ),
            duration: const Duration(seconds: 2),
            dismissDirection: DismissDirection.up,
          ),
        );
      }
    }
  }

  /// 图片选中后立即后台预压缩（isolate 执行，不占用前台资源）。
  ///
  /// 结果写入 [Attachment.base64Data]（内存）与磁盘缓存
  /// （`temp_compressed/<conversationId>/<hash>`，按对话隔离），发送路径
  /// 直接复用、发送时零压缩等待；用户未发出即移除时由
  /// [_removePendingAttachment] 清理缓存文件。压缩结果只作用于"选中
  /// 时的那一份字节"：附件随后被编辑（hash 变化）时旧结果自然失效，
  /// 编辑产物会由 [_updatePendingAttachmentAfterEdit] 重新触发预压缩。
  /// 失败静默忽略（发送路径会按需重新压缩兜底）。
  ///
  /// 同名 hash 的多次调用（重复选中同一张图）会被串成链条：地图里的
  /// 条目永远代表"该 hash 最后一次写入"之前的全部任务，清理路径
  /// await 它即保证先于所有在途写入执行。
  Future<void> _preCompressPendingImage(
    Attachment att,
    Uint8List bytes, {
    required String? conversationId,
  }) async {
    final convIdAtStart = conversationId;
    final cacheConversationId = convIdAtStart ?? att.conversationId;
    if (cacheConversationId != null) {
      // A same-hash attachment may be re-added while its prior removal save
      // is in flight. Its new compression must cancel that stale cleanup.
      _conversationsNotifier.cancelDraftAttachmentCacheDelete(
        conversationId: cacheConversationId,
        hash: att.hash,
      );
    }
    final task = _preCompressImage(att, bytes, convIdAtStart);
    final prev = _preCompressFutures[att.hash];
    final chained = (prev ?? Future<void>.value()).then((_) => task);
    _preCompressFutures[att.hash] = chained;
    try {
      await chained;
    } finally {
      // 仅当仍指向本次链条时移除，避免清除后续同名 hash 的任务
      if (identical(_preCompressFutures[att.hash], chained)) {
        _preCompressFutures.remove(att.hash);
      }
    }
  }

  Future<void> _preCompressImage(
    Attachment att,
    Uint8List bytes,
    String? convIdAtStart,
  ) async {
    try {
      await preCompressImageForPendingAttachment(
        att,
        bytes,
        maxBytes: imageCompressThresholdBytes,
        conversationId: convIdAtStart,
        // 压缩耗时期间附件可能已被移除/编辑/对话已切换/对话已删除：
        // 写入磁盘缓存前再次确认，避免复活已被清理的缓存。
        isStillRelevant: () =>
            mounted &&
            _pendingAttachments.contains(att) &&
            widget.conversationId == convIdAtStart &&
            // 对话已不存在（删除对话时缓存目录整目录清理）→ 不再写盘
            (convIdAtStart == null ||
                ref
                    .read(conversationsProvider)
                    .any((c) => c.id == convIdAtStart)),
      );
    } catch (e) {
      debugPrint('[ChatComposer] 图片后台预压缩失败: $e');
    }
  }

  /// 等该 hash 的在途预压缩完成后删除其磁盘压缩缓存。
  ///
  /// 防止竞态：移除/编辑触发的清理若先于在途压缩执行，缓存文件会被
  /// 压缩任务重新创建（在对话已删除时成为永久孤儿）。
  Future<void> _deleteCompressedCacheAfterPreCompress(
    Attachment att, {
    required String? conversationId,
  }) async {
    await _waitForPreCompress(att.hash);
    await _deleteCompressedCache(att, conversationId: conversationId);
  }

  Future<void> _waitForPreCompress(String hash) async {
    final inflight = _preCompressFutures[hash];
    if (inflight != null) {
      try {
        await inflight;
      } catch (_) {
        // 预压缩失败也会完成（内部已兜底），这里仅需等待时序
      }
    }
  }

  /// Best-effort 删除附件的磁盘压缩缓存（派生缓存，删除永远安全）。
  Future<void> _deleteCompressedCache(
    Attachment att, {
    required String? conversationId,
  }) async {
    try {
      await AttachmentStorage.deleteCompressedImage(
        conversationId: conversationId,
        hash: att.hash,
      );
    } catch (_) {
      // 非关键清理
    }
  }

  Future<void> _removePendingAttachment(int index) async {
    final composerAtStart = widget;
    final conversationId = composerAtStart.conversationId;
    final editingMessageId = composerAtStart.editingMessageId;
    final att = _pendingAttachments[index];
    _cameraPreviewAttachmentKeys.remove(att.id);
    final cacheConversationId = att.conversationId ?? conversationId;
    _pendingImageBytes.remove(att.id);
    _pendingAttachmentEditRequests.remove(att.id);
    _savingImages.remove(att.id);
    // 磁盘压缩缓存清理时机：
    // - 普通模式：成功保存草稿并确认无人引用后清理。
    // - 编辑模式 + 本次新加的附件：与普通发送一致，检查持久快照后清理。
    // - 编辑模式 + 原消息附件：**不立即清理**——用户可能取消编辑，
    //   原消息仍引用该附件；确定重发时（_handleSubmitted 编辑分支）
    //   再统一清理。
    final isOriginalEditFile = editingMessageId != null &&
        (composerAtStart.editingMessageAttachments?.any(
              (a) => a.storagePath == att.storagePath,
            ) ??
            false);
    final originalEditUsesHash = editingMessageId != null &&
        (composerAtStart.editingMessageAttachments?.any(
              (a) => a.hash == att.hash,
            ) ??
            false);
    final editCacheStillReferenced = isOriginalEditFile || originalEditUsesHash;
    if (editCacheStillReferenced) {
      _removedEditAttachments.add(att);
    } else if (cacheConversationId == null) {
      unawaited(
        _deleteCompressedCacheAfterPreCompress(att, conversationId: null),
      );
    } else {
      _conversationsNotifier.queueDraftAttachmentCacheDelete(
        conversationId: cacheConversationId,
        hash: att.hash,
        waitFor: _waitForPreCompress(att.hash),
      );
    }
    setState(() {
      _pendingAttachments.removeAt(index);
    });
    // Persist the draft removal before deleting bytes that its previous saved
    // snapshot still referenced. Preserve files used by the edited message.
    if (!isOriginalEditFile) {
      if (editingMessageId == null) {
        final queuedFileDelete = _queueDraftAttachmentFileDelete(
          att.storagePath,
          attachmentConversationId: att.conversationId,
        );
        final persistDraft = _persistDraftSnapshotImmediately(composerAtStart);
        await queuedFileDelete;
        await persistDraft;
        if (conversationId == null && cacheConversationId != null) {
          await _conversationsNotifier.persistSnapshotForAttachmentCleanup();
        }
      } else {
        unawaited(_deletePendingAttachmentFile(att.storagePath));
        if (!editCacheStillReferenced && cacheConversationId != null) {
          await _conversationsNotifier.persistSnapshotForAttachmentCleanup();
        }
      }
    }
    // 附件变化触发草稿保存（文字未变时原有 skip 逻辑靠签名识别）
    if (!mounted || widget.conversationId != conversationId) return;
    _scheduleDraftSave();
  }

  void _clearCameraPreviewHandoff(String attachmentId) {
    final handoff = _cameraPreviewAttachmentKeys[attachmentId];
    if (handoff == null || handoff.previewBytes == null) return;
    _cameraPreviewAttachmentKeys[attachmentId] = _CameraPreviewHandoff(
      motionKey: handoff.motionKey,
      finalHash: handoff.finalHash,
      previewBytes: null,
    );
    if (mounted) setState(() {});
  }

  /// Delete an unreferenced composer attachment file from storage.
  Future<bool> _deletePendingAttachmentFile(String storagePath) async {
    try {
      await AttachmentStorage.deleteFile(storagePath);
      return true;
    } catch (_) {
      // Non-critical cleanup can be retried after the next successful save.
      return false;
    }
  }

  /// Discard pending files that were only owned by a canceled edit.
  void _discardPendingEditReplacements(
    List<Attachment>? originalAttachments, {
    required String? conversationId,
  }) {
    var cacheDeleteQueued = false;
    for (final att in _pendingAttachments) {
      final originalFileStillReferenced = originalAttachments?.any(
            (original) => original.storagePath == att.storagePath,
          ) ??
          false;
      if (originalFileStillReferenced) continue;

      unawaited(_deletePendingAttachmentFile(att.storagePath));
      final originalCacheStillReferenced =
          originalAttachments?.any((original) => original.hash == att.hash) ??
              false;
      if (!originalCacheStillReferenced) {
        if (conversationId == null) {
          unawaited(
            _deleteCompressedCacheAfterPreCompress(att, conversationId: null),
          );
        } else {
          _conversationsNotifier.queueDraftAttachmentCacheDelete(
            conversationId: conversationId,
            hash: att.hash,
            waitFor: _waitForPreCompress(att.hash),
          );
          cacheDeleteQueued = true;
        }
      }
    }
    if (cacheDeleteQueued) {
      // This method also runs from didUpdateWidget and dispose, where a
      // synchronous provider update is unsafe. Persist after teardown/build so
      // the notifier can flush queued cache deletes against the saved snapshot.
      scheduleMicrotask(() {
        unawaited(_conversationsNotifier.persistSnapshotForAttachmentCleanup());
      });
    }
  }

  /// Reorder handler for [ReorderableListView].
  /// onReorderItem 的 newIndex 已是移除 oldIndex 项之后调整过的索引，
  /// 不能再做 `if (newIndex > oldIndex) newIndex--;`（那是旧 onReorder
  /// 回调的写法，双重调整会导致向下拖动一格无效）。
  void _onReorderPendingAttachment(int oldIndex, int newIndex) {
    final item = _pendingAttachments.removeAt(oldIndex);
    setState(() {
      _pendingAttachments.insert(newIndex, item);
    });
    // 草稿快照保留列表顺序：重排后必须保存，否则恢复时顺序复原
    _scheduleDraftSave();
  }

  /// Called when a pending attachment chip is tapped.
  /// Image edits apply to the pending attachment only.
  /// For non-image attachments: delegates to [widget.onPreviewAttachment].
  Future<void> _onTapPendingAttachment(int index) async {
    if (index < 0 || index >= _pendingAttachments.length) return;
    final att = _pendingAttachments[index];
    final isImage = att.fileType == 'image';

    if (!isImage) {
      final preview = widget.onPreviewAttachment;
      final isVideo = att.fileType == 'video';
      final icon = switch (att.fileType) {
        'audio' => Icons.audiotrack_outlined,
        'document' => Icons.insert_drive_file_outlined,
        _ => Icons.attach_file,
      };
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title:
              Text(AppLocalizations.of(dialogContext)!.chatAttachmentDetails),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isVideo)
                  SizedBox.square(
                    dimension: 96,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: PendingVideoThumbnail(
                        attachment: att,
                        compact: false,
                      ),
                    ),
                  )
                else
                  SizedBox.square(
                    dimension: 52,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(dialogContext)
                            .colorScheme
                            .surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon),
                    ),
                  ),
                const SizedBox(height: 12),
                SelectableText(att.fileName),
                const SizedBox(height: 8),
                Text(formatFileSize(att.fileSize)),
              ],
            ),
          ),
          actions: [
            if (preview != null)
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  preview(att);
                },
                child: Text(AppLocalizations.of(dialogContext)!.mediaPreview),
              ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                MaterialLocalizations.of(dialogContext).closeButtonLabel,
              ),
            ),
          ],
        ),
      );
      return;
    }

    // For images: show preview dialog with edit button
    final imageBytes = _pendingImageBytes[att.id];
    if (imageBytes == null) return;
    if (!mounted) return;

    if (_savingImages.containsKey(att.id)) return;
    final token = Completer<void>();
    final generation = _pendingAttachmentDraftGeneration;
    bool current() =>
        mounted &&
        generation == _pendingAttachmentDraftGeneration &&
        _pendingAttachments.contains(att);
    final thumbnailIdentity = att.hash.isNotEmpty ? att.hash : att.storagePath;
    try {
      final edited = await previewAndEditImage(
        context,
        imageBytes: imageBytes,
        fileName: att.fileName,
        sourceHeroTag: ValueKey('chat-composer-image-preview-${att.id}'),
        sourceImage: ChatThumbnailLoader.peek(thumbnailIdentity, size: 256) ??
            ChatThumbnailLoader.peek(thumbnailIdentity, size: 768),
        onSaving: () {
          if (current()) {
            setState(
              () => _savingImages[att.id] = (token: token, bytes: imageBytes),
            );
          }
        },
      );
      if (edited == null || !current()) return;
      setState(() => _savingImages[att.id] = (token: token, bytes: edited));
      await _updatePendingAttachmentAfterEdit(
        _pendingAttachments.indexOf(att),
        edited,
      );
    } finally {
      if (mounted &&
          generation == _pendingAttachmentDraftGeneration &&
          _savingImages[att.id]?.token == token) {
        setState(() => _savingImages.remove(att.id));
      }
      token.complete();
    }
  }

  /// Updates the pending attachment at [index] with [editedBytes].
  /// Saves the edited file into the attachment storage with a
  /// `temp_edited/` marker (does NOT overwrite the original).
  /// Updates both [_pendingAttachments] and [_pendingImageBytes].
  Future<void> _updatePendingAttachmentAfterEdit(
    int index,
    Uint8List editedBytes,
  ) async {
    if (index >= _pendingAttachments.length) return;
    final composerAtStart = widget;
    final oldAtt = _pendingAttachments[index];
    final editSessionGeneration = _pendingAttachmentDraftGeneration;
    final editConversationId = widget.editingMessageId == null
        ? widget.conversationId
        : _editSessionConversationId;
    final oldCacheConversationId = oldAtt.conversationId ?? editConversationId;
    final editRequestId = ++_pendingAttachmentEditRequestId;
    _pendingAttachmentEditRequests[oldAtt.id] = editRequestId;

    try {
      // 编辑后的文件存入附件存储目录（与未编辑附件同一位置），
      // storagePath 保留 temp_edited/ 标记，供移除/清理逻辑识别。
      // 修复前：文件被写入系统临时目录但 storagePath 记为
      // temp_edited/xxx —— AttachmentStorage.readFile 解析到附件目录，
      // 文件不存在 → 发送后的消息气泡显示“无法加载文件”。
      final metadata = await prepareEditedImageMetadata(
        editedBytes,
        includeBase64: true,
      );
      final newHash = metadata.hash;
      final tempStoragePath = await AttachmentStorage.saveEditedFile(
        oldAtt.fileName,
        editedBytes,
        contentHash: newHash,
      );

      // Update attachment with new temp-stored properties
      final updatedAtt = oldAtt.copyWith(
        hash: newHash,
        storagePath: tempStoragePath,
        conversationId: editConversationId,
        fileSize: editedBytes.length,
        mimeType: _detectEditedImageMimeType(editedBytes, oldAtt.mimeType),
        base64Data: metadata.base64Data,
      );

      // The attachment may have been removed, reordered, superseded by a
      // newer edit request, or the composer disposed while the file was
      // being written. Publish only if this is still the latest request for
      // the attachment; otherwise its file has no owner and must be cleaned up.
      final currentIndex = mounted
          ? _pendingAttachments.indexWhere(
              (attachment) => attachment.id == oldAtt.id,
            )
          : -1;
      if (currentIndex < 0 ||
          editSessionGeneration != _pendingAttachmentDraftGeneration ||
          _pendingAttachmentEditRequests[oldAtt.id] != editRequestId) {
        await _deletePendingAttachmentFile(tempStoragePath);
        return;
      }

      final replacedAtt = _pendingAttachments[currentIndex];

      // Commit the new file reference before awaiting old-file cleanup.
      // If the attachment is removed during cleanup, its removal handler now
      // owns the new path; if the list is reordered, the updated attachment
      // moves with its stable id.
      setState(() {
        _pendingAttachments[currentIndex] = updatedAtt;
        _pendingImageBytes[updatedAtt.id] = editedBytes;
      });
      unawaited(
        _preCompressPendingImage(
          updatedAtt,
          editedBytes,
          conversationId: editConversationId,
        ),
      );
      _scheduleDraftSave();

      // 清理旧文件：普通模式的附件不再被消息引用；编辑模式只保留原
      // 消息仍引用的源路径。按 hash 共享的压缩缓存则等确定重发后再清。
      if (widget.editingMessageId == null) {
        // Keep the old path available for draft restore until the new path is
        // durable. A failed save leaves the old file in place.
        final fileDelete = _queueDraftAttachmentFileDelete(
          replacedAtt.storagePath,
          attachmentConversationId: replacedAtt.conversationId,
        );
        if (replacedAtt.hash != updatedAtt.hash) {
          if (oldCacheConversationId == null) {
            unawaited(
              _deleteCompressedCacheAfterPreCompress(
                replacedAtt,
                conversationId: null,
              ),
            );
          } else {
            _conversationsNotifier.queueDraftAttachmentCacheDelete(
              conversationId: oldCacheConversationId,
              hash: replacedAtt.hash,
              waitFor: _waitForPreCompress(replacedAtt.hash),
            );
          }
        }
        // Publish before yielding, just as removal does. Waiting for old
        // compression first could replay this draft over newer user input.
        final persistDraft = _persistDraftSnapshotImmediately(composerAtStart);
        await fileDelete;
        if (!await persistDraft) return;
        if (composerAtStart.conversationId == null &&
            replacedAtt.conversationId != null) {
          await _conversationsNotifier.persistSnapshotForAttachmentCleanup();
        }
      } else {
        final isOriginalEditFile = widget.editingMessageAttachments?.any(
              (a) =>
                  a.id == replacedAtt.id &&
                  a.storagePath == replacedAtt.storagePath,
            ) ??
            false;
        final originalEditUsesHash = widget.editingMessageAttachments?.any(
              (a) => a.hash == replacedAtt.hash,
            ) ??
            false;
        if (!isOriginalEditFile) {
          if (replacedAtt.storagePath.startsWith('temp_edited/')) {
            await _deletePendingAttachmentFile(replacedAtt.storagePath);
          } else {
            try {
              await AttachmentStorage.deleteFile(replacedAtt.storagePath);
            } catch (_) {
              // Non-fatal cleanup
            }
          }
        }
        if (isOriginalEditFile || originalEditUsesHash) {
          if (replacedAtt.hash != updatedAtt.hash) {
            _removedEditAttachments.add(replacedAtt);
          }
        } else if (replacedAtt.hash != updatedAtt.hash) {
          if (editConversationId == null) {
            await _deleteCompressedCacheAfterPreCompress(
              replacedAtt,
              conversationId: null,
            );
          } else {
            _conversationsNotifier.queueDraftAttachmentCacheDelete(
              conversationId: editConversationId,
              hash: replacedAtt.hash,
              waitFor: _waitForPreCompress(replacedAtt.hash),
            );
            await _conversationsNotifier.persistSnapshotForAttachmentCleanup();
          }
        }
      }
    } catch (e) {
      debugPrint('[ChatComposer] _updatePendingAttachmentAfterEdit error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .chatAttachmentEditedImageSaveFailed(e.toString()),
            ),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  /// 根据编辑后的实际字节推断 mimeType（PNG/JPEG 魔数），
  /// 无法识别时保留原 mimeType。
  String _detectEditedImageMimeType(Uint8List bytes, String fallback) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return 'image/jpeg';
    }
    return fallback;
  }
}

String _cameraCaptureFileName(XFile file) {
  final name = file.name.trim();
  if (name.isNotEmpty) return name;
  return switch (file.mimeType?.toLowerCase()) {
    'image/png' => 'camera.png',
    'image/webp' => 'camera.webp',
    'image/heic' => 'camera.heic',
    'image/heif' => 'camera.heif',
    _ => 'camera.jpg',
  };
}

typedef _PendingAttachmentOrigin = ({
  String? conversationId,
  int draftGeneration,
});
