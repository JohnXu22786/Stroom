import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';

import '../models/chat_message.dart';
import '../services/attachment_storage.dart';
import '../utils/pending_video_thumbnail_loader.dart';

/// A square video poster with a play indicator and, when available, duration.
/// The parent supplies the square constraints and handles activation.
class PendingVideoThumbnail extends StatefulWidget {
  const PendingVideoThumbnail({
    super.key,
    required this.attachment,
    required this.compact,
  });

  final Attachment attachment;
  final bool compact;

  static Future<PendingVideoFrame> Function(Attachment)? frameLoaderOverride;

  static void clearCacheForTesting() {
    _PendingVideoFrames._cache.clear();
    _PendingVideoFrames._pending.clear();
    _PendingVideoFrames._storagePathByKey.clear();
    _PendingVideoFrames._epochs.clear();
  }

  @override
  State<PendingVideoThumbnail> createState() => _PendingVideoThumbnailState();
}

class _PendingVideoThumbnailState extends State<PendingVideoThumbnail> {
  Future<PendingVideoFrame>? _frame;
  int _frameRevision = 0;

  @override
  void initState() {
    super.initState();
    _frame = _PendingVideoFrames.load(widget.attachment);
  }

  @override
  void didUpdateWidget(covariant PendingVideoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.storagePath != widget.attachment.storagePath ||
        oldWidget.attachment.hash != widget.attachment.hash) {
      _frame = _PendingVideoFrames.load(widget.attachment);
      _frameRevision++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      image: true,
      label: widget.attachment.fileName,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: colors.surfaceContainerHighest,
              child: FutureBuilder<PendingVideoFrame>(
                key: ValueKey(_frameRevision),
                future: _frame,
                builder: (context, snapshot) {
                  final bytes = snapshot.data?.bytes;
                  if (bytes == null || bytes.isEmpty) {
                    return Center(
                      child: Icon(
                        Icons.videocam_outlined,
                        size: widget.compact ? 15 : 30,
                        color: colors.onSurfaceVariant,
                      ),
                    );
                  }
                  return Image.memory(bytes,
                      fit: BoxFit.cover, gaplessPlayback: true);
                },
              ),
            ),
            if (widget.compact)
              Positioned(
                right: 3,
                bottom: 3,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Color(0xB8000000),
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              )
            else
              Positioned(
                right: 6,
                bottom: 6,
                child: FutureBuilder<PendingVideoFrame>(
                  key: ValueKey(_frameRevision),
                  future: _frame,
                  builder: (context, snapshot) {
                    final duration = snapshot.data?.duration;
                    final isLongDuration =
                        duration != null && duration.inHours > 0;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xCC000000),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isLongDuration ? 3 : 5,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_arrow_rounded,
                              size: isLongDuration ? 11 : 13,
                              color: Colors.white,
                            ),
                            if (duration != null) ...[
                              const SizedBox(width: 1),
                              Text(
                                _formatDuration(duration),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: isLongDuration ? 8 : 10,
                                  height: 1,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _formatDuration(Duration duration) {
  final total = duration.inSeconds;
  final seconds = (total % 60).toString().padLeft(2, '0');
  final minutes = (total ~/ 60) % 60;
  if (total >= 3600) {
    return '${total ~/ 3600}:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

class _PendingVideoFrames {
  static const _maxEntries = 64;
  static const _maxQueued = 48;
  static const _maxBytes = 48 * 1024 * 1024;
  static final LinkedHashMap<String, PendingVideoFrame> _cache =
      LinkedHashMap();
  static final Map<String, Future<PendingVideoFrame>> _pending = {};
  static final Map<String, String> _storagePathByKey = {};
  static final Map<String, int> _epochs = {};
  static int _active = 0;
  static final Queue<Completer<void>> _waiters = Queue();
  static bool _deleteListenerRegistered = false;

  static String _key(Attachment attachment) =>
      attachment.hash.isNotEmpty ? attachment.hash : attachment.storagePath;

  static Future<PendingVideoFrame> load(Attachment attachment) {
    if (!_deleteListenerRegistered) {
      AttachmentStorage.addDeleteListener(invalidate);
      _deleteListenerRegistered = true;
    }
    final key = _key(attachment);
    _storagePathByKey[key] = attachment.storagePath;
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return Future.value(cached);
    }
    return _pending.putIfAbsent(key, () async {
      final epoch = _epochs[key] ?? 0;
      if (!await _acquire()) {
        if ((_epochs[key] ?? 0) == epoch) {
          _pending.remove(key);
          _epochs.remove(key);
          _storagePathByKey.remove(key);
        }
        return const PendingVideoFrame(bytes: null, duration: null);
      }
      try {
        final frame =
            attachment.missingOriginal || attachment.storagePath.isEmpty
                ? const PendingVideoFrame(bytes: null, duration: null)
                : await (PendingVideoThumbnail.frameLoaderOverride?.call(
                          attachment,
                        ) ??
                        loadPendingVideoFrame(
                          storagePath: attachment.storagePath,
                          readBytes: () => AttachmentStorage.readFile(
                            attachment.storagePath,
                            maxBytes: _maxBytes,
                          ).timeout(const Duration(seconds: 12),
                              onTimeout: () => null),
                        ))
                    .timeout(
                    const Duration(seconds: 22),
                    onTimeout: () => const PendingVideoFrame(
                      bytes: null,
                      duration: null,
                    ),
                  );
        if ((_epochs[key] ?? 0) == epoch &&
            (frame.bytes != null || frame.duration != null)) {
          _cache[key] = frame;
          while (_cache.length > _maxEntries) {
            _storagePathByKey.remove(_cache.keys.first);
            _cache.remove(_cache.keys.first);
          }
        }
        return (_epochs[key] ?? 0) == epoch
            ? frame
            : const PendingVideoFrame(bytes: null, duration: null);
      } catch (_) {
        return const PendingVideoFrame(bytes: null, duration: null);
      } finally {
        if ((_epochs[key] ?? 0) == epoch) {
          _pending.remove(key);
          if (!_cache.containsKey(key)) {
            _epochs.remove(key);
            _storagePathByKey.remove(key);
          }
        }
        _release();
      }
    });
  }

  static Future<bool> _acquire() async {
    if (_active < 2) {
      _active++;
      return true;
    }
    if (_waiters.length >= _maxQueued) return false;
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
    return true;
  }

  static void _release() {
    if (_waiters.isEmpty) {
      _active--;
    } else {
      _waiters.removeFirst().complete();
    }
  }

  static void invalidate(String storagePath) {
    final keys = _storagePathByKey.entries
        .where((entry) =>
            entry.value == storagePath ||
            entry.value.split('/').last == storagePath.split('/').last)
        .map((entry) => entry.key)
        .toList();
    for (final key in keys) {
      _epochs[key] = (_epochs[key] ?? 0) + 1;
      _cache.remove(key);
      _pending.remove(key);
      _storagePathByKey.remove(key);
    }
  }
}
