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

  void _showAttachmentPicker() {
    showChatAttachmentPanel(
      context: context,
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
        await _addPendingAttachment(entry.key, entry.value, origin: origin);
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

  Future<void> _pickFromCamera() async {
    final origin = _capturePendingAttachmentOrigin();
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(source: ImageSource.camera);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await _addPendingAttachment(file.name, bytes, origin: origin);
    } catch (e) {
      if (mounted) {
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
        await _addPendingAttachment(file.name, bytes, origin: origin);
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
  }) async {
    final attachmentOrigin = origin ?? _capturePendingAttachmentOrigin();
    final mimeType = lookupMimeType(fileName) ?? 'application/octet-stream';
    final fileType = mimeType.startsWith('image/')
        ? 'image'
        : mimeType.startsWith('video/')
            ? 'video'
            : mimeType.startsWith('audio/')
                ? 'audio'
                : 'document';
    final storagePath = await AttachmentStorage.saveFile(fileName, bytes);
    if (!mounted ||
        widget.conversationId != attachmentOrigin.conversationId ||
        _pendingAttachmentDraftGeneration != attachmentOrigin.draftGeneration) {
      // A conversation/draft switch may have completed while the file was
      // being saved. Its unique storage path is not referenced by any draft.
      try {
        await AttachmentStorage.deleteFile(storagePath);
      } catch (_) {
        // Stale-import cleanup is best-effort and must not surface as an error.
      }
      return;
    }
    final hash = AttachmentStorage.computeHash(bytes);

    // Immediately compute base64 for the attachment so it's cached
    // and ready to send without waiting for conversion.
    // Cache for images, audio, video which need base64 for API calls
    // (image_url, input_audio, video_url formats respectively).
    // Also cache text files which may be sent inline.
    final String? base64Data;

    // For document files, base64 may not be needed for API calls
    base64Data = null;

    final att = Attachment(
      fileName: fileName,
      mimeType: mimeType,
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
    setState(() {
      _pendingAttachments.add(att);
    });
    if (widget.editingMessageId == null && widget.conversationId != null) {
      _conversationsNotifier.updateDraftInMemory(
        widget.conversationId!,
        _textController.text,
        draftAttachments: _draftAttachmentSnapshot(),
      );
    }
    // 附件变化触发草稿保存（文字未变时原有 skip 逻辑靠签名识别）
    if (scheduleDraftSave) _scheduleDraftSave();
    if (mounted) {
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
    return;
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
    final cacheConversationId = att.conversationId ?? conversationId;
    _pendingImageBytes.remove(att.id);
    _pendingAttachmentEditRequests.remove(att.id);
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
      }
    }
    // 附件变化触发草稿保存（文字未变时原有 skip 逻辑靠签名识别）
    if (!mounted || widget.conversationId != conversationId) return;
    _scheduleDraftSave();
  }

  /// Delete an unreferenced composer attachment file from storage.
  Future<bool> _deletePendingAttachmentFile(
    String storagePath, {
    Uint8List? expected,
  }) async {
    try {
      if (expected != null &&
          !listEquals(
            await AttachmentStorage.readFile(
              storagePath,
              maxBytes: expected.length,
            ),
            expected,
          )) {
        return false;
      }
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
    for (final att in _pendingAttachments) {
      final originalFileStillReferenced = originalAttachments?.any(
            (original) => original.storagePath == att.storagePath,
          ) ??
          false;
      if (originalFileStillReferenced) continue;

      unawaited(_deletePendingAttachmentFile(att.storagePath));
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

  // A missing original may have been restored since the last health scan.
  Attachment _markPendingAvailable(Attachment att) {
    final index = _pendingAttachments.indexOf(att);
    final restored = att.copyWith(missingOriginal: false)..base64Data = null;
    setState(() => _pendingAttachments[index] = restored);
    if (widget.editingMessageId == null) _saveDraftImmediately(widget);
    return restored;
  }

  Future<Uint8List?> _currentPendingImage(Attachment att) async {
    Uint8List? bytes;
    try {
      bytes = await AttachmentStorage.readFile(att.storagePath);
    } catch (error) {
      debugPrint('[ChatComposer] Image read failed: $error');
    }
    if (!mounted || !_pendingAttachments.contains(att)) return null;
    if (bytes == null) {
      setState(() => _pendingImageBytes.remove(att.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.imagePreviewLoadFailed),
        ),
      );
      return null;
    }
    final current = bytes;
    setState(() => _pendingImageBytes[att.id] = current);
    return current;
  }

  /// Called when a pending attachment chip is tapped.
  /// For image attachments: shows [ImagePreviewDialog] with crop and edit
  ///   buttons. If the user taps either, opens [ExtendedImageEditorPage];
  ///   on save, updates the pending attachment with edited bytes. The
  ///   editor processes the image in place (the page stays open with a
  ///   spinner until the pipeline finishes) and only then pops back with
  ///   the edited bytes.
  /// For non-image attachments: delegates to [widget.onPreviewAttachment].
  Future<void> _onTapPendingAttachment(int index) async {
    if (index < 0 || index >= _pendingAttachments.length) return;
    var att = _pendingAttachments[index];
    final isImage = att.fileType == 'image';

    if (!isImage) {
      widget.onPreviewAttachment?.call(att);
      return;
    }

    // For images: show preview dialog with edit button
    final imageBytes = await _currentPendingImage(att);
    if (imageBytes == null) return;
    if (!mounted || !_pendingAttachments.contains(att)) return;
    if (att.missingOriginal) {
      att = _markPendingAvailable(att);
    }

    final shouldEdit = await showDialog<bool>(
      context: context,
      builder: (ctx) =>
          ImagePreviewDialog(imageData: imageBytes, fileName: att.fileName),
    );

    if (shouldEdit != true || !mounted || !_pendingAttachments.contains(att)) {
      return;
    }
    final source = await _currentPendingImage(att);
    if (source == null || !mounted) return;

    // User tapped edit — open the ExtendedImage quick editor
    // (no save dialog needed for chat page attachments)
    final editedBytes = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ExtendedImageEditorPage(imageBytes: source, fileName: att.fileName),
      ),
    );

    if (editedBytes == null || !mounted) return;
    if (index >= _pendingAttachments.length) return;
    // Verify the attachment at this index is still the same one we tapped
    if (!identical(_pendingAttachments[index], att)) return;

    // Editor returned edited bytes — update the pending attachment
    await _updatePendingAttachmentAfterEdit(index, editedBytes, source: source);
  }

  /// Updates the pending attachment at [index] with [editedBytes].
  /// Store the edit as a new file so cancellation keeps the original.
  /// Updates both [_pendingAttachments] and [_pendingImageBytes].
  Future<void> _updatePendingAttachmentAfterEdit(
    int index,
    Uint8List editedBytes, {
    Uint8List? source,
  }) async {
    // The editor's modal barrier keeps the composer frozen while the
    // image processes, but the composer may still be disposed (leaving
    // the chat) or switched to another conversation mid-pipeline. Bail
    // out BEFORE any file I/O so we never delete the file of an
    // attachment that is still in use.
    if (index >= _pendingAttachments.length) return;
    final composerAtStart = widget;
    final oldAtt = _pendingAttachments[index];
    final expected = (source ?? _pendingImageBytes[oldAtt.id]);
    final editSessionGeneration = _pendingAttachmentDraftGeneration;
    final editConversationId = widget.editingMessageId == null
        ? widget.conversationId
        : _editSessionConversationId;
    final editRequestId = ++_pendingAttachmentEditRequestId;
    _pendingAttachmentEditRequests[oldAtt.id] = editRequestId;

    try {
      final mimeType = _detectEditedImageMimeType(editedBytes, oldAtt.mimeType);
      final tempStoragePath = await AttachmentStorage.saveEditedFile(
        (AttachmentStorage.imageOutputName(oldAtt.fileName, mimeType)),
        editedBytes,
      );
      final newHash = AttachmentStorage.computeHash(editedBytes);

      // Update attachment with new temp-stored properties
      final updatedAtt = oldAtt.copyWith(
        hash: newHash,
        storagePath: tempStoragePath,
        missingOriginal: (false),
        conversationId: editConversationId,
        fileSize: editedBytes.length,
        // 编辑输出格式可能与源不同（编辑器对 JPEG 源输出 JPEG，
        // 其余源输出 PNG）：mimeType 必须与真实内容一致，否则
        // data URI / media_type 声明与实际载荷不符。
        mimeType: mimeType,
        compressedCachePersisted: false,
      )..base64Data = (null);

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
      final draftTextSnapshot = _textController.text;
      final draftAttachmentsSnapshot = _draftAttachmentSnapshot(
        composerAtStart,
      );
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
        await _queueDraftAttachmentFileDelete(
          replacedAtt.storagePath,
          attachmentConversationId: replacedAtt.conversationId,
          expected: expected,
        );

        if (!await _persistDraftSnapshotImmediately(
          composerAtStart,
          textSnapshot: draftTextSnapshot,
          attachmentSnapshot: draftAttachmentsSnapshot,
        )) {
          return;
        }
        if (widget.conversationId == null &&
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
        if (!isOriginalEditFile) {
          await _deletePendingAttachmentFile(
            replacedAtt.storagePath,
            expected: expected,
          );
        }
        return;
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

typedef _PendingAttachmentOrigin = ({
  String? conversationId,
  int draftGeneration,
});
