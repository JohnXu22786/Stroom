import '../models/chat_message.dart';

import 'package:dio/dio.dart';

import '../providers/chat_api_shared.dart';
import 'attachment_storage.dart';

/// Process-local cache: IDs are deliberately absent from message serialization.
class ProviderFileReferenceCache {
  ProviderFileReferenceCache._();

  static const _largePdfThreshold = 8 * 1024 * 1024;
  static const _cacheLifetime = Duration(days: 6);
  static final Map<String, ({String id, DateTime expiresAt})> _references = {};
  static DateTime Function() _now = DateTime.now;

  static bool supportsEndpoint(String? endpoint, String protocol) {
    final uri = Uri.tryParse(
      endpoint?.contains('://') == true ? endpoint! : 'https://$endpoint',
    );
    final host = uri?.host.toLowerCase();
    return protocol == 'anthropic'
        ? host == 'api.anthropic.com'
        : (protocol == 'openai' || protocol == 'responses') &&
            host == 'api.openai.com';
  }

  static bool isPdf(Attachment attachment) =>
      attachment.fileType != 'image' &&
      (attachment.mimeType.split(';').first.trim().toLowerCase() ==
              'application/pdf' ||
          attachment.fileName.toLowerCase().endsWith('.pdf'));

  static Future<Map<String, String>> prepare({
    required BaseChatProvider provider,
    required List<ChatMessage> history,
    required String? endpoint,
    required String protocol,
    required CancelToken? cancelToken,
  }) async {
    if (!supportsEndpoint(endpoint, protocol)) return const {};
    final refs = <String, String>{};
    var currentIndex = -1;
    for (var i = history.length - 1; i >= 0; i--) {
      if (history[i].role == 'user') {
        currentIndex = i;
        break;
      }
    }
    final orderedMessages = <ChatMessage>[
      if (currentIndex >= 0) history[currentIndex],
      for (var i = history.length - 1; i >= 0; i--)
        if (i != currentIndex && history[i].role == 'user') history[i],
    ];
    const openAiRequestFileLimit = 50 * 1000 * 1000;
    const openAiUploadFileLimit = 512 * 1000 * 1000;
    const anthropicFileLimit = 500 * 1000 * 1000;
    var openAiRequestFileBytes = 0;
    for (final message in orderedMessages) {
      if (cancelToken?.isCancelled == true) return refs;
      for (final attachment in message.attachments) {
        if (cancelToken?.isCancelled == true) return refs;
        if (attachment.missingOriginal || !isPdf(attachment)) continue;
        final path = await AttachmentStorage.nativeFilePath(
          attachment.storagePath,
        );
        if (cancelToken?.isCancelled == true) return refs;
        if (path == null) continue;
        final fileSize = await AttachmentStorage.nativeFileSize(
          attachment.storagePath,
        );
        if (cancelToken?.isCancelled == true) return refs;
        if (fileSize == null) continue;
        if (fileSize <= _largePdfThreshold) {
          if (protocol != 'anthropic' &&
              openAiRequestFileBytes + fileSize <= openAiRequestFileLimit) {
            openAiRequestFileBytes += fileSize;
          }
          continue;
        }
        final maxFileBytes = protocol == 'anthropic'
            ? anthropicFileLimit
            : openAiUploadFileLimit;
        if (fileSize > maxFileBytes) continue;
        if (protocol != 'anthropic' &&
            openAiRequestFileBytes + fileSize > openAiRequestFileLimit) {
          continue;
        }
        final cacheIdentity = attachment.hash.isEmpty
            ? 'attachment:${attachment.id}'
            : 'hash:${attachment.hash}';
        final key = '${provider.fileUploadCacheNamespace}:$cacheIdentity';
        final cached = _references[key];
        if (cached != null && cached.expiresAt.isAfter(_now())) {
          refs[attachment.id] = cached.id;
          if (protocol != 'anthropic') {
            openAiRequestFileBytes += fileSize;
          }
          continue;
        }
        if (cancelToken?.isCancelled == true) return refs;
        try {
          final id = await provider.uploadPdfFile(
            path,
            attachment.fileName,
            cancelToken: cancelToken,
          );
          if (id == null || id.isEmpty) continue;
          _references[key] = (id: id, expiresAt: _now().add(_cacheLifetime));
          refs[attachment.id] = id;
          if (protocol != 'anthropic') {
            openAiRequestFileBytes += fileSize;
          }
        } catch (_) {
          // A failed current attachment is surfaced below by protocol assembly;
          // historical attachments remain placeholders.
        }
      }
    }
    return refs;
  }

  static void clearForTesting() {
    _references.clear();
    _now = DateTime.now;
  }

  static set nowForTesting(DateTime Function() now) => _now = now;
}
