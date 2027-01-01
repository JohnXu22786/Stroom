import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../services/attachment_storage.dart';

/// Shared bounded thumbnail cache for chat attachment previews.
class ChatThumbnailLoader {
  ChatThumbnailLoader._();
  static const int _maxMemoryBytes = 12 * 1024 * 1024;
  static const int _maxMemoryEntries = 160;
  static const int _maxDiskBytes = 48 * 1024 * 1024;
  static const int _parallelLimit = 3;
  static const int _maxQueued = 48;
  static final LinkedHashMap<String, Uint8List> _memory = LinkedHashMap();
  static final Map<String, Future<Uint8List?>> _inflight = {};
  static final LinkedHashMap<String, int> _negative = LinkedHashMap();
  static final Map<String, _LoadWaiter> _queuedWaitersByKey = {};
  static final LinkedHashMap<String, String> _identityByStoragePath =
      LinkedHashMap();
  static final Map<String, int> _epochs = {};
  static final Map<String, int> _activeByIdentity = {};
  static bool _deleteListenerRegistered = false;
  static int _memoryBytes = 0;
  static int _active = 0;
  static DateTime? _lastDiskTrim;
  static bool _diskTrimScheduled = false;
  static final List<_LoadWaiter> _waiters = [];

  static Future<Uint8List?> Function(String key)? diskReadForTesting;
  static Future<void> Function(String key, Uint8List bytes)?
  diskWriteForTesting;

  static String _key(String identity, int size) =>
      '${sha256.convert(utf8.encode(identity))}@$size';

  /// Synchronously peeks warm bytes to preserve visible tile continuity.
  static Uint8List? peek(String identity, {int size = 256}) {
    final key = _key(identity, size);
    final value = _memory.remove(key);
    if (value != null) _memory[key] = value;
    return value;
  }

  static void seedForTesting(
    String identity,
    Uint8List bytes, {
    int size = 256,
  }) {
    _put(_key(identity, size), bytes);
  }

  static Future<Uint8List?> load({
    required String identity,
    required Future<Uint8List?> Function() readSource,
    int size = 256,
    bool visible = true,
    String? storagePath,
  }) async {
    if (identity.isEmpty || size <= 0) return null;
    if (!_deleteListenerRegistered) {
      AttachmentStorage.addDeleteListener(invalidateStoragePath);
      _deleteListenerRegistered = true;
    }
    if (storagePath != null && storagePath.isNotEmpty) {
      _identityByStoragePath.remove(storagePath);
      _identityByStoragePath[storagePath] = identity;
      if (_identityByStoragePath.length > _maxMemoryEntries) {
        _identityByStoragePath.remove(_identityByStoragePath.keys.first);
      }
    }
    final key = _key(identity, size);
    final cached = peek(identity, size: size);
    if (cached != null) return cached;
    if (_negative.containsKey(key)) return null;
    final pending = _inflight[key];
    if (pending != null) {
      if (visible) _promote(_queuedWaitersByKey[key]);
      return pending;
    }
    final epoch = _epochs[identity] ?? 0;
    _activeByIdentity.update(identity, (count) => count + 1, ifAbsent: () => 1);
    late final Future<Uint8List?> future;
    future = _load(
      key,
      readSource,
      size,
      visible,
      () => (_epochs[identity] ?? 0) == epoch,
    );
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[key], future)) _inflight.remove(key);
      final remaining = (_activeByIdentity[identity] ?? 1) - 1;
      if (remaining <= 0) {
        _activeByIdentity.remove(identity);
        _epochs.remove(identity);
      } else {
        _activeByIdentity[identity] = remaining;
      }
    }
  }

  static Future<Uint8List?> _load(
    String key,
    Future<Uint8List?> Function() readSource,
    int size,
    bool visible,
    bool Function() isCurrent,
  ) async {
    if (!await _acquire(key, visible)) return null;
    try {
      if (!isCurrent()) return null;
      final disk = await _readDisk(key);
      if (!isCurrent()) return null;
      if (disk != null && disk.isNotEmpty) {
        if (await _isDecodable(disk, size)) {
          if (!isCurrent()) return null;
          _put(key, disk);
          return disk;
        }
        await _deleteDisk('$key.png');
      }
      final source = await readSource();
      if (!isCurrent() || source == null || source.isEmpty) return null;
      final thumbnail = await _decodeBounded(source, size);
      if (!isCurrent()) return null;
      if (thumbnail == null || thumbnail.isEmpty) {
        _markNegative(key);
        return null;
      }
      _put(key, thumbnail);
      unawaited(_writeDisk(key, thumbnail, isCurrent));
      return thumbnail;
    } catch (_) {
      return null;
    } finally {
      _release();
    }
  }

  static Future<Uint8List?> _decodeBounded(Uint8List bytes, int size) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          if (width <= 0 || height <= 0) return const ui.TargetImageSize();
          final scale = math.min(1.0, size / math.max(width, height));
          return ui.TargetImageSize(
            width: math.max(1, (width * scale).round()),
            height: math.max(1, (height * scale).round()),
          );
        },
      );
      image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  static Future<bool> _isDecodable(Uint8List bytes, int size) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          if (width <= 0 || height <= 0) return const ui.TargetImageSize();
          final scale = math.min(1.0, size / math.max(width, height));
          return ui.TargetImageSize(
            width: math.max(1, (width * scale).round()),
            height: math.max(1, (height * scale).round()),
          );
        },
      );
      image = (await codec.getNextFrame()).image;
      return image.width > 0 && image.height > 0;
    } catch (_) {
      return false;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  static void _put(String key, Uint8List value) {
    final old = _memory.remove(key);
    if (old != null) _memoryBytes -= old.length;
    if (value.length > _maxMemoryBytes) return;
    _memory[key] = value;
    _memoryBytes += value.length;
    while (_memoryBytes > _maxMemoryBytes ||
        _memory.length > _maxMemoryEntries) {
      _memoryBytes -= _memory.remove(_memory.keys.first)!.length;
    }
  }

  static void _markNegative(String key) {
    _negative.remove(key);
    _negative[key] = 0;
    if (_negative.length > _maxMemoryEntries) {
      _negative.remove(_negative.keys.first);
    }
  }

  static Future<bool> _acquire(String key, bool visible) async {
    if (_active < _parallelLimit) {
      _active++;
      return true;
    }
    if (_waiters.length >= _maxQueued) {
      final firstPrefetch = _waiters.indexWhere((item) => !item.visible);
      if (!visible || firstPrefetch < 0) return false;
      final displaced = _waiters.removeAt(firstPrefetch);
      _queuedWaitersByKey.remove(displaced.key);
      displaced.completer.complete(false);
    }
    final waiter = _LoadWaiter(key, visible);
    if (visible) {
      final firstPrefetchAfter = _waiters.indexWhere((item) => !item.visible);
      if (firstPrefetchAfter < 0) {
        _waiters.add(waiter);
      } else {
        _waiters.insert(firstPrefetchAfter, waiter);
      }
    } else {
      _waiters.add(waiter);
    }
    _queuedWaitersByKey[key] = waiter;
    return waiter.completer.future;
  }

  static void _promote(_LoadWaiter? waiter) {
    if (waiter == null || waiter.visible) return;
    waiter.visible = true;
    _waiters.remove(waiter);
    final firstPrefetch = _waiters.indexWhere((item) => !item.visible);
    if (firstPrefetch < 0) {
      _waiters.add(waiter);
    } else {
      _waiters.insert(firstPrefetch, waiter);
    }
  }

  static void _release() {
    if (_waiters.isNotEmpty) {
      final waiter = _waiters.removeAt(0);
      _queuedWaitersByKey.remove(waiter.key);
      waiter.completer.complete(true);
    } else {
      _active--;
    }
  }

  static Future<Uint8List?> _readDisk(String key) async {
    final override = diskReadForTesting;
    if (override != null) return override(key);
    if (kIsWeb) return null;
    try {
      final file = File('${(await _cacheDirectory()).path}/$key.png');
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      await file.setLastModified(DateTime.now());
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeDisk(
    String key,
    Uint8List bytes,
    bool Function() isCurrent,
  ) async {
    final override = diskWriteForTesting;
    if (override != null) {
      try {
        await override(key, bytes);
      } catch (_) {}
      return;
    }
    if (kIsWeb) return;
    try {
      if (!isCurrent()) return;
      final dir = await _cacheDirectory();
      final file = File('${dir.path}/$key.png');
      final pending = File(
        '${file.path}.pending.${DateTime.now().microsecondsSinceEpoch}',
      );
      try {
        await pending.writeAsBytes(bytes, flush: true);
        if (await file.exists()) await file.delete();
        await pending.rename(file.path);
      } finally {
        if (await pending.exists()) await pending.delete();
      }
      if (!isCurrent()) {
        await file.delete();
        return;
      }
      final now = DateTime.now();
      if (_lastDiskTrim != null &&
          now.difference(_lastDiskTrim!) < const Duration(seconds: 3)) {
        if (!_diskTrimScheduled) {
          _diskTrimScheduled = true;
          Timer(const Duration(seconds: 3), () {
            _diskTrimScheduled = false;
            _lastDiskTrim = DateTime.now();
            unawaited(_trimDiskCache());
          });
        }
        return;
      }
      _lastDiskTrim = now;
      await _trimDiskCache();
    } catch (_) {}
  }

  static Future<void> _trimDiskCache() async {
    if (kIsWeb) return;
    try {
      final files = await (await _cacheDirectory())
          .list()
          .where((e) => e is File && !e.path.contains('.pending.'))
          .cast<File>()
          .toList();
      final entries = <(File, int, DateTime)>[];
      var total = 0;
      for (final file in files) {
        final stat = await file.stat();
        total += stat.size;
        entries.add((file, stat.size, stat.modified));
      }
      entries.sort((a, b) => a.$3.compareTo(b.$3));
      for (final entry in entries) {
        if (total <= _maxDiskBytes) break;
        await entry.$1.delete();
        total -= entry.$2;
      }
    } catch (_) {}
  }

  static Future<Directory> _cacheDirectory() async {
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}/chat-thumbnails-v1');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static void invalidate(String identity) {
    _epochs[identity] = (_epochs[identity] ?? 0) + 1;
    final prefix = '${sha256.convert(utf8.encode(identity))}@';
    for (final key
        in _memory.keys.where((key) => key.startsWith(prefix)).toList()) {
      _memoryBytes -= _memory.remove(key)!.length;
    }
    _negative.removeWhere((key, _) => key.startsWith(prefix));
    _inflight.removeWhere((key, _) => key.startsWith(prefix));
    for (final key
        in _queuedWaitersByKey.keys
            .where((key) => key.startsWith(prefix))
            .toList()) {
      final waiter = _queuedWaitersByKey.remove(key)!;
      _waiters.remove(waiter);
      waiter.completer.complete(false);
    }
    unawaited(_deleteDisk('${_key(identity, 256)}.png'));
    unawaited(_deleteDisk('${_key(identity, 768)}.png'));
    _identityByStoragePath.removeWhere((_, value) => value == identity);
    if (!_activeByIdentity.containsKey(identity)) _epochs.remove(identity);
  }

  static void invalidateStoragePath(String storagePath) {
    final identity = _identityByStoragePath.remove(storagePath);
    if (identity != null && !_identityByStoragePath.values.contains(identity)) {
      invalidate(identity);
    }
    final name = storagePath.split('/').last;
    final hash = RegExp(r'^([a-f0-9]{32})_').firstMatch(name)?.group(1);
    if (hash != null && hash != identity) invalidate(hash);
    if (identity == null && hash == null) invalidate(storagePath);
  }

  static int get identityMappingCountForTesting =>
      _identityByStoragePath.length;

  static Future<void> _deleteDisk(String fileName) async {
    if (kIsWeb) return;
    try {
      final file = File('${(await _cacheDirectory()).path}/$fileName');
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static void clearMemory() {
    _memory.clear();
    _negative.clear();
    _memoryBytes = 0;
  }

  static void clearForTesting() {
    _memory.clear();
    _inflight.clear();
    _queuedWaitersByKey.clear();
    _negative.clear();
    _identityByStoragePath.clear();
    _epochs.clear();
    _activeByIdentity.clear();
    _memoryBytes = 0;
    _active = 0;
    _waiters.clear();
    diskReadForTesting = null;
    diskWriteForTesting = null;
  }
}

/// Image viewport shared by pending composer chips and sent message tiles.
/// A warm thumbnail is painted synchronously, then replaced when a newer
/// content revision finishes decoding.
class ChatThumbnailPreview extends StatefulWidget {
  const ChatThumbnailPreview({
    super.key,
    required this.identity,
    this.bytes,
    this.storagePath,
    this.size = 256,
    this.immediate = false,
    this.fallbackImageBytes,
    this.onFallbackImageConsumed,
    this.fit = BoxFit.cover,
    this.placeholder = const Icon(Icons.image_outlined),
  });

  final String identity;
  final Uint8List? bytes;
  final String? storagePath;
  final int size;
  final bool immediate;
  final Uint8List? fallbackImageBytes;
  final VoidCallback? onFallbackImageConsumed;
  final BoxFit fit;
  final Widget placeholder;

  @override
  State<ChatThumbnailPreview> createState() => _ChatThumbnailPreviewState();
}

class _ChatThumbnailPreviewState extends State<ChatThumbnailPreview>
    with WidgetsBindingObserver {
  Uint8List? _visible;
  String? _loadedIdentity;
  int _requestGeneration = 0;
  (int, int)? _immediateDecodeSize;
  int _immediateGeneration = 0;
  bool _fallbackConsumedNotified = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startLoad();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() => ChatThumbnailLoader.clearMemory();

  @override
  void didUpdateWidget(covariant ChatThumbnailPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity ||
        oldWidget.bytes != widget.bytes ||
        oldWidget.storagePath != widget.storagePath ||
        oldWidget.size != widget.size ||
        oldWidget.fallbackImageBytes != widget.fallbackImageBytes) {
      _fallbackConsumedNotified = false;
      _startLoad();
    }
  }

  void _startLoad() {
    final generation = ++_requestGeneration;
    _immediateDecodeSize = null;
    if (_loadedIdentity != widget.identity) _visible = null;
    _loadedIdentity = widget.identity;
    if (widget.immediate && widget.bytes != null) {
      unawaited(
        _prepareImmediateDecodeSize(
          widget.identity,
          widget.bytes!,
          widget.size,
        ),
      );
    }
    final warm =
        ChatThumbnailLoader.peek(widget.identity, size: widget.size) ??
        ChatThumbnailLoader.peek(widget.identity, size: 256);
    if (warm != null) {
      _visible = warm;
    }
    if (widget.size <= 256 && widget.bytes != null) {
      final identity = widget.identity;
      final bytes = widget.bytes!;
      unawaited(
        ChatThumbnailLoader.load(
          identity: identity,
          size: 768,
          visible: false,
          storagePath: widget.storagePath,
          readSource: () async => bytes,
        ),
      );
    }
    unawaited(
      _load(
        widget.identity,
        widget.bytes,
        widget.storagePath,
        widget.size,
        generation,
      ),
    );
  }

  Future<void> _prepareImmediateDecodeSize(
    String identity,
    Uint8List bytes,
    int size,
  ) async {
    final generation = ++_immediateGeneration;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 || height <= 0) return;
      final scale = math.min(1.0, size / math.max(width, height));
      final target = (
        math.max(1, (width * scale).round()),
        math.max(1, (height * scale).round()),
      );
      if (!mounted ||
          _loadedIdentity != identity ||
          _immediateGeneration != generation) {
        return;
      }
      setState(() => _immediateDecodeSize = target);
    } catch (_) {
      // Unsupported image headers continue through the normal bounded loader.
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  Future<void> _load(
    String identity,
    Uint8List? sourceBytes,
    String? sourcePath,
    int size,
    int generation,
  ) async {
    final result = await ChatThumbnailLoader.load(
      identity: identity,
      size: size,
      storagePath: sourcePath,
      readSource: () async {
        if (sourceBytes != null) return sourceBytes;
        final path = sourcePath;
        if (path == null || path.isEmpty) return null;
        return AttachmentStorage.readFile(path);
      },
    );
    if (!mounted ||
        _loadedIdentity != identity ||
        _requestGeneration != generation ||
        result == null) {
      return;
    }
    setState(() => _visible = result);
  }

  void _notifyFallbackConsumedAfterDecode(int? frame) {
    final callback = widget.onFallbackImageConsumed;
    if (frame == null || callback == null || _fallbackConsumedNotified) return;
    _fallbackConsumedNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) callback();
    });
  }

  Widget _visibleImage(Uint8List bytes, {int? cacheWidth, int? cacheHeight}) {
    return Image.memory(
      key: ValueKey(widget.identity),
      bytes,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      fit: widget.fit,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        _notifyFallbackConsumedAfterDecode(frame);
        return child;
      },
      errorBuilder: (_, _, _) => widget.placeholder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _visible;
    final fallback = widget.fallbackImageBytes;
    if (bytes == null && fallback != null && fallback.isNotEmpty) {
      // Keep the source image through the cache/decode handoff. This is the
      // same MemoryImage key as the visible camera transition tile.
      return Image.memory(
        key: ValueKey(widget.identity),
        fallback,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => widget.placeholder,
      );
    }
    if (bytes == null &&
        widget.immediate &&
        widget.bytes != null &&
        _immediateDecodeSize != null) {
      final (targetWidth, targetHeight) = _immediateDecodeSize!;
      return _visibleImage(
        widget.bytes!,
        cacheWidth: targetWidth,
        cacheHeight: targetHeight,
      );
    }
    if (bytes == null) return widget.placeholder;
    return _visibleImage(bytes);
  }
}

class _LoadWaiter {
  _LoadWaiter(this.key, this.visible);

  final String key;
  bool visible;
  final Completer<bool> completer = Completer<bool>();
}
