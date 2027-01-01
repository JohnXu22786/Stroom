/// Web thumbnail generation (web platform).
/// Uses the HTML5 video + canvas pipeline from `cross_platform_video_thumbnails`
/// to extract a frame from a blob URL built from the video bytes.
library;

import 'dart:typed_data';
import 'dart:convert';
import 'dart:math' as math;

// ignore: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

import 'package:cross_platform_video_thumbnails/cross_platform_video_thumbnails.dart';

/// Extracts one poster and its duration from the same browser video element.
Future<({Uint8List? bytes, Duration? duration})> generateVideoFrameData(
  Uint8List videoBytes,
) async {
  if (videoBytes.isEmpty) return (bytes: null, duration: null);
  final blobUrl = await createBlobUrl(videoBytes);
  if (blobUrl == null || blobUrl.isEmpty) return (bytes: null, duration: null);

  final video = html.VideoElement()
    ..preload = 'metadata'
    ..muted = true
    ..src = blobUrl;
  try {
    await video.onLoadedMetadata.first.timeout(const Duration(seconds: 10));
    final rawDuration = video.duration;
    final duration = rawDuration.isFinite && rawDuration > 0
        ? Duration(milliseconds: (rawDuration * 1000).round())
        : null;
    Uint8List? frame;
    if (video.videoWidth > 0 && video.videoHeight > 0) {
      final maxDimension = 320;
      final scale = math.min(
        1.0,
        maxDimension / math.max(video.videoWidth, video.videoHeight),
      );
      final width = math.max(1, (video.videoWidth * scale).round());
      final height = math.max(1, (video.videoHeight * scale).round());
      final seekPosition = math.min(1.0, rawDuration * 0.15);
      if (seekPosition > 0) {
        video.currentTime = seekPosition;
        try {
          await video.onSeeked.first.timeout(const Duration(seconds: 8));
        } catch (_) {}
      }
      final canvas = html.CanvasElement(width: width, height: height);
      final context = canvas.context2D;
      context.drawImageScaled(video, 0, 0, width, height);
      final encoded = canvas.toDataUrl('image/jpeg', 0.78).split(',').last;
      frame = Uint8List.fromList(base64.decode(encoded));
    }
    return (bytes: frame, duration: duration);
  } catch (_) {
    return (bytes: null, duration: null);
  } finally {
    video.pause();
    video.removeAttribute('src');
    video.load();
    revokeBlobUrl(blobUrl);
  }
}

/// Generate a thumbnail from video bytes by creating a blob URL and handing it
/// to the package's web implementation (HTML5 video element + canvas).
///
/// Returns null when generation fails (unsupported codec, empty bytes, ...);
/// callers fall back to a static icon.
Future<Uint8List?> generateThumbnailFromBytes(Uint8List videoBytes) async {
  if (videoBytes.isEmpty) return null;
  try {
    final blobUrl = await createBlobUrl(videoBytes);
    if (blobUrl == null || blobUrl.isEmpty) return null;
    try {
      await CrossPlatformVideoThumbnails.initialize();
      final result = await CrossPlatformVideoThumbnails.generateThumbnail(
        blobUrl,
        const ThumbnailOptions(
          timePosition: 1.0,
          width: 320,
          height: 240,
          quality: 0.8,
          format: ThumbnailFormat.jpeg,
        ),
      ).timeout(const Duration(seconds: 10));
      if (result.data.isNotEmpty) {
        return Uint8List.fromList(result.data);
      }
    } finally {
      revokeBlobUrl(blobUrl);
    }
  } catch (_) {
    // Thumbnail generation failed — caller falls back to a static icon.
  }
  return null;
}

/// Create a blob URL from JS bytes.
Future<String?> createBlobUrl(Uint8List videoBytes) async {
  try {
    final blob = html.Blob([videoBytes]);
    return html.Url.createObjectUrl(blob);
  } catch (_) {
    return null;
  }
}

/// Revoke a blob URL to free memory.
void revokeBlobUrl(String url) {
  html.Url.revokeObjectUrl(url);
}
