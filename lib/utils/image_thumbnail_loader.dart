import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'byte_lru_cache.dart';
import 'image_manifest.dart';
import 'file_record.dart';

/// Legacy backup filename, never used to cache live previews.
String imageThumbFileName(String hash) => '${hash}_thumb_v2.png';

abstract final class ImageThumbnailLoader {
  static final _cache = ByteLruCache(
    maxBytes: 16 * 1024 * 1024,
    maxEntries: 200,
  );
  static final _inflight = <String, Future<Uint8List?>>{};
  @visibleForTesting
  static int generationCount = 0;

  static int _generation = 0;

  static Future<Uint8List?> loadThumbnail(ImageRecord record) async {
    final key = '$_generation\x00${record.id}\x00${record.fileVersion}';
    final cached = _cache.get(key);
    if (cached != null) return cached;
    return _inflight.putIfAbsent(
      key,
      () => _generate(record, key).whenComplete(() {
        _inflight.remove(key);
      }),
    );
  }

  static Future<Uint8List?> _generate(ImageRecord record, String key) async {
    try {
      final bytes = await ImageManifest.library.readSelected(record);
      if (bytes == null || bytes.isEmpty) return null;
      final thumb = await generateThumbnail(bytes);
      if (thumb != null && _inflight.containsKey(key)) _cache.put(key, thumb);
      return thumb;
    } catch (_) {
      return null;
    }
  }

  static void clear() {
    _generation++;
    _cache.clear();
    _inflight.clear();
  }

  /// Scale the longest side while preserving the original aspect ratio.
  static Future<Uint8List?> generateThumbnail(
    Uint8List imageData, {
    int maxDimension = 256,
  }) async {
    ui.Codec? codec;
    ui.Image? image;
    ui.ImmutableBuffer? buffer;
    try {
      generationCount++;
      if (maxDimension <= 0) return null;
      buffer = await ui.ImmutableBuffer.fromUint8List(imageData);
      // 传入的 buffer 由 instantiateImageCodecWithSize 负责释放
      // （两端实现均在 finally 中 dispose），调用方不得重复释放。
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (int intrinsicWidth, int intrinsicHeight) {
          if (intrinsicWidth <= 0 || intrinsicHeight <= 0) {
            return ui.TargetImageSize();
          }
          // 最大边缩放到 maxDimension（小图保持原尺寸，不放大）。
          // 两个目标尺寸均按原图宽高比计算：比例一致时引擎不会变形。
          final scale =
              maxDimension /
              (intrinsicWidth > intrinsicHeight
                  ? intrinsicWidth
                  : intrinsicHeight);
          if (scale >= 1) {
            return ui.TargetImageSize(
              width: intrinsicWidth,
              height: intrinsicHeight,
            );
          }
          return ui.TargetImageSize(
            width: math.max(1, (intrinsicWidth * scale).round()),
            height: math.max(1, (intrinsicHeight * scale).round()),
          );
        },
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      return byteData.buffer.asUint8List();
    } catch (e) {
      return null;
    } finally {
      // Codec 持有解码缓冲，Image 持有解码后的原生内存：
      // 两条路径都必须释放，否则网格批量生成时内存持续累积。
      image?.dispose();
      codec?.dispose();
      // buffer 由 instantiateImageCodecWithSize 释放，这里不能再调
      // dispose()（调试模式下会触发 assert）。极端情况（原始字节无法
    }
  }
}
