import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:cross_platform_video_thumbnails/cross_platform_video_thumbnails.dart';
import 'package:get_thumbnail_video/index.dart' show ImageFormat;
import 'package:get_thumbnail_video/video_thumbnail.dart' show VideoThumbnail;

import 'byte_lru_cache.dart';
import 'video_manifest.dart';
import 'file_record.dart';
import 'directory_store.dart';

/// Shared by both the gallery and the chat pickers. Generated previews never
/// create files in the user's video directory.
abstract final class VideoPreview {
  /// Optional deterministic preview loader for widget tests.
  @visibleForTesting
  static Future<Uint8List?> Function(VideoRecord)? testLoad;

  static final _durations = <String, Future<int>>{};
  static int _generation = 0;

  static Future<int> webDuration(VideoRecord record) {
    final key = '$_generation\x00${record.id}\x00${record.fileVersion}';
    if (_durations.length >= 128 && !_durations.containsKey(key)) {
      _durations.remove(_durations.keys.first);
    }
    return _durations.putIfAbsent(key, () async {
      try {
        final store = await VideoManifest.library.store;
        final duration = await store.webVideoDuration(record.id);
        if (await store.version(record.id) == record.fileVersion) {
          return duration;
        }
      } catch (_) {
        // Unavailable and unsupported media have no duration badge.
      }
      _durations.remove(key);
      return 0;
    });
  }

  static final _cache = ByteLruCache(
    maxBytes: 16 * 1024 * 1024,
    maxEntries: 200,
  );
  static final _pending = <String, Future<Uint8List?>>{};
  static Future<Uint8List?> load(VideoRecord record) {
    final testLoader = testLoad;
    if (testLoader != null) return testLoader(record);
    final generation = _generation;
    final key = '$generation\x00${record.id}\x00${record.fileVersion}';
    final hit = _cache.get(key);
    if (hit != null) return Future.value(hit);
    return _pending.putIfAbsent(
      key,
      () => _load(record).then((preview) {
        if (preview != null && generation == _generation) {
          _cache.put(key, preview);
        }
        return preview;
      }).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  static void clear() {
    _generation++;
    _durations.clear();
    _pending.clear();
    _cache.clear();
  }

  /// Generates a preview using the supplied directory root, including the
  /// browser URL path used by web stores.
  static Future<Uint8List?> loadFromStore(
    DirectoryStore store,
    String relativePath,
  ) async {
    if (kIsWeb) {
      return store.withWebFileUrl<Uint8List>(
        relativePath,
        _generateThumbnailFromPath,
      );
    }
    final path = await store.nativePath(relativePath);
    if (path == null) return null;
    return _generateThumbnailFromPath(path);
  }

  static Future<Uint8List?> _load(VideoRecord record) async {
    try {
      final store = await VideoManifest.library.store;
      if (await store.version(record.id) != record.fileVersion) return null;
      final Uint8List? preview;
      if (kIsWeb) {
        preview = await store.withWebFileUrl<Uint8List>(
          record.id,
          _generateThumbnailFromPath,
        );
      } else {
        final path = await VideoManifest.readFilePath(record.id);
        if (path == null) return null;
        preview = await _generateThumbnailFromPath(path);
      }
      return await store.version(record.id) == record.fileVersion
          ? preview
          : null;
    } catch (_) {
      return null;
    }
  }

  static bool _thumbnailInitialized = false;
  static Completer<void>? _initCompleter;

  static Future<void> _ensureThumbnailInitialized() async {
    if (_thumbnailInitialized) return;
    if (_initCompleter != null) return _initCompleter!.future;
    _initCompleter = Completer<void>();
    _initCompleter!.future.ignore();
    try {
      await CrossPlatformVideoThumbnails.initialize();
      _thumbnailInitialized = true;
      _initCompleter!.complete();
    } catch (e) {
      _initCompleter!.completeError(e);
      _initCompleter = null; // Allow retry on failure
      rethrow;
    }
  }

  static Future<Uint8List?> _generateThumbnailFromPath(String videoPath) async {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      try {
        final thumb = await VideoThumbnail.thumbnailData(
          video: videoPath,
          imageFormat: ImageFormat.JPEG,
          maxWidth: 320,
          quality: 80,
        ).timeout(const Duration(seconds: 30));
        if (thumb.isNotEmpty) {
          return thumb;
        }
      } catch (e) {
        debugPrint('_generateThumbnailFromPath (mobile) error: $e');
      }
      return null;
    }
    try {
      await _ensureThumbnailInitialized();
      final result = await CrossPlatformVideoThumbnails.generateThumbnail(
        videoPath,
        ThumbnailOptions(
          timePosition: 1.0,
          width: 320,
          height: 240,
          quality: 0.8,
          format: ThumbnailFormat.jpeg,
        ),
      ).timeout(Duration(seconds: kIsWeb ? 10 : 30));
      if (result.data.isNotEmpty) {
        return Uint8List.fromList(result.data);
      }
    } catch (e) {
      debugPrint('_generateThumbnailFromPath error: $e');
    }
    return null;
  }
}
