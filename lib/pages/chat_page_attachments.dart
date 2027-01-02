part of 'chat_page.dart';

extension _ChatPageAttachmentsExt on _ChatPageState {
  bool get _supportsSystemFileShare =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  Widget _buildMessageAttachmentPreview(Attachment att) {
    final identity = att.hash.isNotEmpty ? att.hash : att.storagePath;
    final heroTag = ValueKey('chat-message-image-preview-${att.id}-$identity');
    return MessageAttachmentPreview(
      attachment: att,
      previewHeroTag: att.fileType == 'image' ? heroTag : null,
      onTap: () => _showAttachmentPreview(
        att,
        sourceImage: att.fileType == 'image'
            ? ChatThumbnailLoader.peek(identity, size: 768) ??
                ChatThumbnailLoader.peek(identity, size: 256)
            : null,
        sourceHeroTag: att.fileType == 'image' ? heroTag : null,
      ),
      onMore: () => _showAttachmentActions(att),
    );
  }

  void _showAttachmentActions(Attachment attachment) {
    final l10n = AppLocalizations.of(context)!;
    Widget actions(BuildContext panelContext) => SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.chatAttachmentDetails,
                            style: Theme.of(panelContext)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: MaterialLocalizations.of(panelContext)
                              .closeButtonLabel,
                          onPressed: () => Navigator.of(panelContext).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: ConstrainedText(
                      attachment.fileName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          Theme.of(panelContext).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(panelContext)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.visibility_outlined),
                    title: Text(l10n.mediaPreview),
                    onTap: () {
                      Navigator.of(panelContext).pop();
                      _showAttachmentPreview(attachment);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: Text(l10n.actionSave),
                    onTap: () {
                      Navigator.of(panelContext).pop();
                      _saveAttachmentToDevice(attachment);
                    },
                  ),
                  if (_supportsSystemFileShare) ...[
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.share_outlined),
                      title: Text(
                        MaterialLocalizations.of(panelContext).shareButtonLabel,
                      ),
                      onTap: () {
                        final box =
                            panelContext.findRenderObject() as RenderBox?;
                        final origin = box != null && box.hasSize
                            ? box.localToGlobal(Offset.zero) & box.size
                            : null;
                        Navigator.of(panelContext).pop();
                        _shareAttachment(attachment,
                            sharePositionOrigin: origin);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
    final viewportWidth = MediaQuery.sizeOf(context).width;
    if (viewportWidth >= 600) {
      showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierColor:
            Theme.of(context).colorScheme.scrim.withValues(alpha: 0.23),
        builder: (dialogContext) => Dialog(
          constraints: BoxConstraints(
            maxWidth: 448,
            maxHeight: (MediaQuery.sizeOf(dialogContext).height * 0.8)
                .clamp(0.0, 640.0)
                .toDouble(),
          ),
          backgroundColor: chatActionSurfaceColor(
            Theme.of(dialogContext).colorScheme,
          ),
          surfaceTintColor: Colors.transparent,
          child: actions(dialogContext),
        ),
      );
    } else {
      final viewport = MediaQuery.sizeOf(context);
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        constraints: BoxConstraints(
          maxWidth: double.infinity,
          maxHeight: (viewport.height * 0.8).clamp(0.0, 640.0).toDouble(),
        ),
        useSafeArea: true,
        backgroundColor: chatActionSurfaceColor(Theme.of(context).colorScheme),
        barrierColor:
            Theme.of(context).colorScheme.scrim.withValues(alpha: 0.23),
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        isScrollControlled: true,
        builder: actions,
      );
    }
  }

  Future<void> _shareAttachment(
    Attachment attachment, {
    Rect? sharePositionOrigin,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final data = await AttachmentStorage.readFile(attachment.storagePath);
      if (data == null || data.isEmpty) {
        throw StateError(l10n.chatCannotLoadFile);
      }
      if (!mounted) return;
      final safeName = p.basename(sanitizeFileName(attachment.fileName)).trim();
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              data,
              name: safeName.isEmpty ? 'attachment' : safeName,
              mimeType: attachment.mimeType.isEmpty
                  ? 'application/octet-stream'
                  : attachment.mimeType,
            ),
          ],
          fileNameOverrides: [safeName.isEmpty ? 'attachment' : safeName],
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
      if (result.status == ShareResultStatus.unavailable && mounted) {
        StroomFeedback.showText(
          context,
          l10n.chatCannotLoadFile,
          kind: IslandFeedbackKind.error,
        );
      }
    } catch (_) {
      if (mounted) {
        StroomFeedback.showText(
          context,
          l10n.chatCannotLoadFile,
          kind: IslandFeedbackKind.error,
        );
      }
    }
  }

  Future<void> _saveAttachmentToDevice(Attachment attachment) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final data = await AttachmentStorage.readFile(attachment.storagePath);
      if (data == null || data.isEmpty) {
        throw StateError(l10n.chatCannotLoadFile);
      }
      final extension = p.extension(attachment.fileName).replaceFirst('.', '');
      final output = await saveFileWithType(
        fileName: attachment.fileName,
        bytes: data,
        extensions: extension.isEmpty ? const [] : [extension],
        mimeType: attachment.mimeType,
        initialDirectory: SystemPickDirectories.documents(),
      );
      if (output != null && mounted) {
        StroomFeedback.showText(
          context,
          l10n.chatSavedToPath(filePickerLocationLabel(output)),
          kind: IslandFeedbackKind.success,
        );
      }
    } catch (error) {
      if (mounted) {
        StroomFeedback.showText(
          context,
          l10n.chatSaveFailed(error.toString()),
          kind: IslandFeedbackKind.error,
        );
      }
    }
  }

  /// Returns true if the attachment is a text-based file that can be
  /// previewed by reading its content as UTF-8 text.
  bool _isTextAttachment(Attachment att) {
    // Check mime type for text
    if (att.mimeType.startsWith('text/')) return true;
    // Check common text file extensions
    final ext = p.extension(att.fileName).toLowerCase();
    const textExtensions = {
      '.txt',
      '.md',
      '.json',
      '.xml',
      '.csv',
      '.html',
      '.htm',
      '.css',
      '.js',
      '.ts',
      '.dart',
      '.py',
      '.yaml',
      '.yml',
      '.toml',
      '.ini',
      '.cfg',
      '.conf',
      '.log',
      '.sh',
      '.bat',
      '.ps1',
      '.sql',
      '.rb',
      '.php',
      '.java',
      '.cpp',
      '.c',
      '.h',
      '.hpp',
      '.rs',
      '.go',
      '.swift',
      '.kt',
      '.gradle',
      '.properties',
      '.env',
      '.gitignore',
      '.dockerfile',
      '.makefile',
    };
    if (textExtensions.contains(ext)) return true;
    return false;
  }

  /// Returns true if the attachment is a PDF file.
  bool _isPdfAttachment(Attachment att) {
    if (att.mimeType == 'application/pdf') return true;
    return p.extension(att.fileName).toLowerCase() == '.pdf';
  }

  void _showAttachmentPreview(
    Attachment att, {
    Uint8List? sourceImage,
    Object? sourceHeroTag,
  }) async {
    // 图片附件：立即弹出预览对话框，字节由 dataLoader 在对话框内异步
    // 加载 —— 大图（数 MB）不再阻塞弹窗前读盘，这是预览卡顿的来源
    if (att.fileType == 'image') {
      showImagePreviewDialog(
        context: context,
        fileName: att.fileName,
        sourceImage: sourceImage,
        sourceHeroTag: sourceHeroTag,
        dataLoader: () => AttachmentStorage.readFile(att.storagePath),
      );
      return;
    }

    final data = await AttachmentStorage.readFile(att.storagePath);
    if (data == null || data.isEmpty) {
      if (mounted) {
        StroomFeedback.show(context,
            content: Text(AppLocalizations.of(context)!.chatCannotLoadFile),
            kind: IslandFeedbackKind.error);
      }
      return;
    }
    if (!mounted) return;
    final isText = _isTextAttachment(att);
    final isPdf = _isPdfAttachment(att);
    final isAudio = att.fileType == 'audio';
    final isVideo = att.fileType == 'video';

    if (isText) {
      _showTextPreview(att, data);
    } else if (isPdf) {
      _showPdfPreview(att, data);
    } else if (isAudio) {
      _showAudioPreview(att, data);
    } else if (isVideo) {
      _showVideoPreview(att, data);
    } else {
      _showFileInfoPreview(att);
    }
  }

  /// Full-screen dark preview for non-image files (documents, audio, video).
  /// Shows file icon, name, type, size, and action buttons.
  void _showFileInfoPreview(Attachment att) {
    showFileInfoPreviewDialog(context: context, attachment: att);
  }

  /// Text content preview — shows the full file content in a scrollable
  /// dialog with selectable text. Supports all common text-based formats
  /// (txt, md, json, code files, etc.).
  void _showTextPreview(Attachment att, Uint8List data) {
    String content;
    try {
      content = utf8.decode(data);
    } catch (e) {
      debugPrint('[ChatPage] Text preview decode failed: $e');
      _showFileInfoPreview(att);
      return;
    }
    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header with file name
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.description_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ConstrainedText(
                      att.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            // Scrollable text content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  content,
                  style: const TextStyle(
                    fontSize: 13,
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// PDF preview — attempts to open the PDF using the system's default
  /// PDF viewer via [url_launcher]. Falls back to file info dialog if
  /// the launcher is unavailable.
  Future<void> _showPdfPreview(Attachment att, Uint8List data) async {
    String? tempFilePath;
    try {
      // Try to save to a temp file and open with system handler
      final tempDir = await getTemporaryDirectory();
      final previewPath = attachmentPreviewPathForPreview(
        tempDir.path,
        att.id,
        att.fileName,
      );
      tempFilePath = previewPath;
      await writeAttachmentPreviewFile(
        previewPath,
        (file) => file.writeAsBytes(data),
      );
      final uri = Uri.file(previewPath);
      if (await canLaunchUrl(uri)) {
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (launched) {
          unawaited(deleteAttachmentPreviewFileAfterDelay(previewPath));
          return;
        }
      }
    } catch (e) {
      debugPrint('[ChatPage] PDF preview failed: $e');
    }
    if (tempFilePath != null) {
      await deleteAttachmentPreviewFile(tempFilePath);
    }
    // Fallback: show file info
    if (mounted) _showFileInfoPreview(att);
  }

  /// Audio preview — opens a dialog with an audio player powered by
  /// [just_audio]. The user can play/pause the audio file.
  Future<void> _showAudioPreview(Attachment att, Uint8List data) async {
    // Save bytes to a temp file for the audio player
    String? filePath;
    try {
      final tempDir = await getTemporaryDirectory();
      filePath = attachmentPreviewPathForPreview(
        tempDir.path,
        att.id,
        att.fileName,
      );
      await writeAttachmentPreviewFile(
        filePath,
        (file) => file.writeAsBytes(data),
      );
    } catch (e) {
      debugPrint('[ChatPage] Audio preview temp file failed: $e');
      if (mounted) _showFileInfoPreview(att);
      return;
    }

    final previewPath = filePath;
    if (!mounted) {
      await deleteAttachmentPreviewFile(previewPath);
      return;
    }
    // Show audio player dialog
    await showAttachmentPreviewDialog(
      context: context,
      filePath: previewPath,
      builder: (ctx) =>
          AudioPreviewDialog(filePath: previewPath, fileName: att.fileName),
    );
  }

  /// Video preview — opens a dialog with a Chewie + fvp video player.
  Future<void> _showVideoPreview(Attachment att, Uint8List data) async {
    // Save bytes to a temp file for the video player
    String? filePath;
    try {
      final tempDir = await getTemporaryDirectory();
      filePath = attachmentPreviewPathForPreview(
        tempDir.path,
        att.id,
        att.fileName,
      );
      await writeAttachmentPreviewFile(
        filePath,
        (file) => file.writeAsBytes(data),
      );
    } catch (e) {
      debugPrint('[ChatPage] Video preview temp file failed: $e');
      if (mounted) _showFileInfoPreview(att);
      return;
    }

    final previewPath = filePath;
    if (!mounted) {
      await deleteAttachmentPreviewFile(previewPath);
      return;
    }
    // Show video player dialog
    await showAttachmentPreviewDialog(
      context: context,
      filePath: previewPath,
      builder: (ctx) =>
          VideoPreviewDialog(filePath: previewPath, fileName: att.fileName),
    );
  }
}
