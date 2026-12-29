import 'dart:collection';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/chat_message.dart';
import '../providers/chat_api_shared.dart';
import 'attachment_storage.dart';

/// Request-local upload sizes travel with their provider IDs. A directory
/// file may have changed size since the original message was saved.
class PreparedFileReferences extends MapView<String, String> {
  PreparedFileReferences() : super({});
  // A stale missing marker or a reused message attachment ID must never
  // select a different path's uploaded document.
  final uploads = <(String, String), ({String id, int size})>{};
}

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

  static bool hasPdfHeader(List<int> bytes) =>
      bytes.length >= 5 && String.fromCharCodes(bytes, 0, 5) == '%PDF-';

  static Future<Map<String, String>> prepare({
    required BaseChatProvider provider,
    required List<ChatMessage> history,
    required String? endpoint,
    required String protocol,
    required CancelToken? cancelToken,
  }) async {
    if (!supportsEndpoint(endpoint, protocol)) return const {};
    final now = _now();
    _references
        .removeWhere((_, reference) => !now.isBefore(reference.expiresAt));
    final refs = PreparedFileReferences();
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
        if (!(isPdf(attachment))) {
          continue;
        }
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

        // A directory file may have changed type since it was attached.
        // Inspect only its prefix before budgeting or uploading it.
        if (fileSize < 5) continue;
        try {
          if (!hasPdfHeader(await File(path).openRead(0, 5).first)) continue;
        } on FileSystemException {
          continue;
        } on StateError {
          // The file was truncated during the read.
          continue;
        }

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

        String? contentHash;
        try {
          contentHash = await _hashFile(path, cancelToken);
        } catch (_) {
          if (cancelToken?.isCancelled == true) return refs;
          // A file may disappear after the earlier size and prefix checks.
          // Leave it for protocol assembly so normal missing-file handling runs.
          continue;
        }
        if (cancelToken?.isCancelled == true) return refs;
        if (contentHash == null) continue;
        final key = '${protocol}\n${endpoint}\n${attachment.storagePath}\n'
            '${provider.fileUploadCacheNamespace}\n${fileSize}\n$contentHash';
        final cached = attachment.missingOriginal ? null : _references[key];
        if (cached != null && _now().isBefore(cached.expiresAt)) {
          refs[attachment.id] = cached.id;
          refs.uploads[(attachment.id, attachment.storagePath)] = (
            id: cached.id,
            size: fileSize,
          );
          if (protocol != 'anthropic') {
            openAiRequestFileBytes += fileSize;
          }
          continue;
        }
        // Re-read on send: a file may have been replaced in place.
        if (cancelToken?.isCancelled == true) return refs;
        Directory? uploadDirectory;
        try {
          uploadDirectory = await Directory.systemTemp.createTemp(
            'stroom-provider-upload-',
          );
          final uploadSnapshot = File(
            '${uploadDirectory.path}/attachment.pdf',
          );
          final copied = await _copyForUpload(
            File(path),
            uploadSnapshot,
            cancelToken,
          );
          if (!copied) {
            if (cancelToken?.isCancelled == true) return refs;
            continue;
          }
          final snapshotHash = await _hashFile(
            uploadSnapshot.path,
            cancelToken,
          );
          if (cancelToken?.isCancelled == true) return refs;
          if (snapshotHash != contentHash) continue;
          final id = await provider.uploadPdfFile(
            uploadSnapshot.path,
            attachment.fileName,
            cancelToken: cancelToken,
          );
          if (id == null || id.isEmpty) continue;
          if (cancelToken?.isCancelled == true) return refs;

          refs[attachment.id] = id;
          _references[key] = (
            id: id,
            expiresAt: _now().add(_cacheLifetime),
          );

          refs.uploads[(attachment.id, attachment.storagePath)] = (
            id: id,
            size: fileSize,
          );

          if (protocol != 'anthropic') {
            openAiRequestFileBytes += fileSize;
          }
        } catch (_) {
          // A failed current attachment is surfaced below by protocol assembly;
          // historical attachments remain placeholders.
        } finally {
          if (uploadDirectory != null) {
            try {
              await uploadDirectory.delete(recursive: true);
            } catch (_) {
              // A temporary upload copy is best-effort cleanup after the request.
            }
          }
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

  static Future<String?> _hashFile(
      String path, CancelToken? cancelToken) async {
    final digest =
        await sha256.bind(_readForHash(File(path), cancelToken)).first;
    return cancelToken?.isCancelled == true ? null : digest.toString();
  }

  static Stream<List<int>> _readForHash(
    File file,
    CancelToken? cancelToken,
  ) async* {
    await for (final chunk in file.openRead()) {
      if (cancelToken?.isCancelled == true) return;
      yield chunk;
    }
  }

  static Future<bool> _copyForUpload(
    File source,
    File destination,
    CancelToken? cancelToken,
  ) async {
    final sink = destination.openWrite();
    try {
      await for (final chunk in source.openRead()) {
        if (cancelToken?.isCancelled == true) return false;
        sink.add(chunk);
      }
      await sink.flush();
      return cancelToken?.isCancelled != true;
    } finally {
      await sink.close();
    }
  }
}
