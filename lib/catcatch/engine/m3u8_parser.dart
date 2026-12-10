import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;

typedef M3U8PlaylistResource = ({
  String url,
  int? rangeStart,
  int? rangeLength,
});
typedef M3U8HeadersForUrl = Map<String, String> Function(String url);

/// M3U8 / HLS 播放列表解析器
///
/// 支持：
/// - 单码率播放列表 (#EXTINF)
/// - 多码率播放列表 (#EXT-X-STREAM-INF)，自动选择最高码率
/// - HLS 加密检测
/// - 相对路径 → 绝对 URL 转换
class M3U8Parser {
  M3U8Parser._();

  // ===========================================================================
  // 公共 API
  // ===========================================================================

  /// 解析 m3u8 内容，返回初始化资源和媒体分段 URL 列表
  ///
  /// [content] M3U8 文本内容
  /// [baseUrl] 用于将相对路径拼装为绝对 URL
  ///
  /// 如果遇到多码率播放列表，递归解析最高码率的子播放列表。
  static Future<List<String>> parsePlaylist(
    String content,
    String baseUrl, {
    M3U8HeadersForUrl? headersForUrl,
    Future<void>? cancellationSignal,
  }) async {
    final parsed = await parsePlaylistWithDetails(
      content,
      baseUrl,
      headersForUrl: headersForUrl,
      cancellationSignal: cancellationSignal,
    );
    return parsed.resources;
  }

  /// Parses playlist resources and reports the media-fragment count separately
  /// from initialization resources such as `#EXT-X-MAP`.
  static Future<
      ({
        List<String> resources,
        List<M3U8PlaylistResource> playlistResources,
        int mediaSegmentCount,
        bool hasInitializationMap,
      })> parsePlaylistWithDetails(
    String content,
    String baseUrl, {
    M3U8HeadersForUrl? headersForUrl,
    Future<void>? cancellationSignal,
  }) async {
    return _parsePlaylistWithDetails(
      content,
      baseUrl,
      headersForUrl: headersForUrl,
      cancellationSignal: cancellationSignal,
      visitedUrls: {_playlistUrlKey(baseUrl)},
      variantDepth: 0,
    );
  }

  static const _maxVariantDepth = 8;
  static const _playlistFetchTimeout = Duration(seconds: 30);

  static Future<
      ({
        List<String> resources,
        List<M3U8PlaylistResource> playlistResources,
        int mediaSegmentCount,
        bool hasInitializationMap,
      })> _parsePlaylistWithDetails(
    String content,
    String baseUrl, {
    M3U8HeadersForUrl? headersForUrl,
    Future<void>? cancellationSignal,
    required Set<String> visitedUrls,
    required int variantDepth,
  }) async {
    final lines = _normalizeLines(content);
    if (lines.isEmpty || lines.first.trim() != '#EXTM3U') {
      throw FormatException('Invalid HLS playlist: missing #EXTM3U header');
    }
    if (isEncrypted(content)) {
      throw UnsupportedError('Encrypted HLS playlists are not supported');
    }

    final segments = <M3U8PlaylistResource>[];
    var mediaSegmentCount = 0;
    var hasInitializationMap = false;
    var pendingExtInf = false;
    ({int length, int? offset})? pendingByteRange;
    String? previousRangeUri;
    int? previousRangeEnd;
    String? previousMapRangeUri;
    int? previousMapRangeEnd;

    if (_hasStreamInf(lines)) {
      debugPrint('[M3U8Parser] Detected multi-bitrate playlist');
      final variants = _parseStreamInf(lines);
      if (variants.isEmpty) {
        throw FormatException(
          'Invalid HLS master playlist: no playable variants found',
        );
      }
      // 按带宽降序排序，选最高码率
      variants.sort((a, b) => (b.bandwidth ?? 0).compareTo(a.bandwidth ?? 0));
      final selectedUrl = _resolveUrl(variants.first.url, baseUrl);
      if (variantDepth >= _maxVariantDepth) {
        throw FormatException(
            'Invalid HLS master playlist: nesting is too deep');
      }
      if (!visitedUrls.add(_playlistUrlKey(selectedUrl))) {
        throw FormatException(
            'Invalid HLS master playlist: cyclic variant URL');
      }
      debugPrint(
          '[M3U8Parser] Selected variant: bandwidth=${variants.first.bandwidth}');
      final subPlaylist = await _fetchUrl(
        selectedUrl,
        headersForUrl,
        cancellationSignal: cancellationSignal,
      );
      return _parsePlaylistWithDetails(
        subPlaylist.content,
        subPlaylist.url,
        headersForUrl: headersForUrl,
        cancellationSignal: cancellationSignal,
        visitedUrls: visitedUrls,
        variantDepth: variantDepth + 1,
      );
    }

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.startsWith('#EXT-X-MAP:')) {
        final attributes = _parseTagParams(
          line.substring('#EXT-X-MAP:'.length),
        );
        final initializationUrl = attributes['URI'];
        if (initializationUrl == null || initializationUrl.trim().isEmpty) {
          throw FormatException('Invalid HLS initialization map: missing URI');
        }
        hasInitializationMap = true;
        final range = _parseByteRange(attributes['BYTERANGE']);
        final resolvedUrl = _resolveUrl(initializationUrl, baseUrl);
        int? rangeStart;
        if (range != null) {
          rangeStart = range.offset ??
              (previousMapRangeUri == resolvedUrl ? previousMapRangeEnd : null);
          if (rangeStart == null) {
            throw FormatException(
              'Implicit EXT-X-MAP byte-range offset has no preceding range for $resolvedUrl',
            );
          }
          previousMapRangeUri = resolvedUrl;
          previousMapRangeEnd = rangeStart + range.length;
        } else {
          previousMapRangeUri = null;
          previousMapRangeEnd = null;
        }
        segments.add((
          url: resolvedUrl,
          rangeStart: rangeStart,
          rangeLength: range?.length,
        ));
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        pendingByteRange = _parseByteRange(
          line.substring('#EXT-X-BYTERANGE:'.length),
        );
      } else if (line.startsWith('#EXTINF:')) {
        pendingExtInf = true;
      } else if (!line.startsWith('#') && pendingExtInf) {
        final resolvedUrl = _resolveUrl(line, baseUrl);
        int? rangeStart;
        int? rangeLength;
        final byteRange = pendingByteRange;
        if (byteRange != null) {
          rangeLength = byteRange.length;
          rangeStart = byteRange.offset ??
              (previousRangeUri == resolvedUrl ? previousRangeEnd : null);
          if (rangeStart == null) {
            throw FormatException(
              'Implicit EXT-X-BYTERANGE offset has no preceding range for $resolvedUrl',
            );
          }
          previousRangeUri = resolvedUrl;
          previousRangeEnd = rangeStart + rangeLength;
        } else {
          previousRangeUri = null;
          previousRangeEnd = null;
        }
        final segment = (
          url: resolvedUrl,
          rangeStart: rangeStart,
          rangeLength: rangeLength,
        );
        segments.add(segment);
        mediaSegmentCount++;
        pendingByteRange = null;
        pendingExtInf = false;
      }
    }

    if (mediaSegmentCount == 0) {
      throw FormatException('Invalid HLS media playlist: no media resources');
    }
    debugPrint('[M3U8Parser] Parsed ${segments.length} media resources');
    return (
      resources: segments.map((resource) => resource.url).toList(),
      playlistResources: segments,
      mediaSegmentCount: mediaSegmentCount,
      hasInitializationMap: hasInitializationMap,
    );
  }

  /// Selects a container extension matching the concatenated HLS resources.
  static String mergedFileExtension({required bool hasInitializationMap}) =>
      hasInitializationMap ? 'mp4' : 'ts';

  /// 获取所有分段的时长信息（秒），用于 ±2s 时长筛选
  ///
  /// 如果是多码率播放列表（#EXT-X-STREAM-INF），自动选择最高码率的子播放列表并递归解析。
  static Future<List<({String url, double duration})>> parseSegments(
    String content,
    String baseUrl, {
    M3U8HeadersForUrl? headersForUrl,
    Future<void>? cancellationSignal,
  }) async {
    return _parseSegments(
      content,
      baseUrl,
      headersForUrl: headersForUrl,
      cancellationSignal: cancellationSignal,
      visitedUrls: {_playlistUrlKey(baseUrl)},
      variantDepth: 0,
    );
  }

  static Future<List<({String url, double duration})>> _parseSegments(
    String content,
    String baseUrl, {
    M3U8HeadersForUrl? headersForUrl,
    Future<void>? cancellationSignal,
    required Set<String> visitedUrls,
    required int variantDepth,
  }) async {
    // 检测多码率播放列表
    if (content.contains('#EXT-X-STREAM-INF:')) {
      final lines = _normalizeLines(content);
      String? bestUrl;
      int bestBandwidth = 0;

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.startsWith('#EXT-X-STREAM-INF:')) {
          final bandwidthMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
          final bandwidth =
              bandwidthMatch != null ? int.parse(bandwidthMatch.group(1)!) : 0;

          if (i + 1 < lines.length && bandwidth > bestBandwidth) {
            final subUrl = _resolveUrl(lines[i + 1].trim(), baseUrl);
            bestUrl = subUrl;
            bestBandwidth = bandwidth;
          }
        }
      }

      if (bestUrl != null) {
        if (variantDepth >= _maxVariantDepth) {
          throw FormatException(
              'Invalid HLS master playlist: nesting is too deep');
        }
        if (!visitedUrls.add(_playlistUrlKey(bestUrl))) {
          throw FormatException(
              'Invalid HLS master playlist: cyclic variant URL');
        }
        debugPrint(
            '[M3U8Parser] parseSegments selected variant: bandwidth=$bestBandwidth');
        final subPlaylist = await _fetchUrl(
          bestUrl,
          headersForUrl,
          cancellationSignal: cancellationSignal,
        );
        return _parseSegments(
          subPlaylist.content,
          subPlaylist.url,
          headersForUrl: headersForUrl,
          cancellationSignal: cancellationSignal,
          visitedUrls: visitedUrls,
          variantDepth: variantDepth + 1,
        );
      }
      return [];
    }

    final lines = _normalizeLines(content);
    final result = <({String url, double duration})>[];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.startsWith('#EXTINF:')) {
        final duration = _parseExtinfDuration(line);
        if (i + 1 < lines.length) {
          final urlLine = lines[i + 1].trim();
          if (!urlLine.startsWith('#')) {
            result.add((
              url: _resolveUrl(urlLine, baseUrl),
              duration: duration,
            ));
          }
        }
      }
    }
    return result;
  }

  /// 检测是否启用了 HLS 加密。
  static bool isEncrypted(String content) {
    for (final line in _normalizeLines(content)) {
      final trimmed = line.trim();
      final tag = trimmed.startsWith('#EXT-X-KEY:')
          ? '#EXT-X-KEY:'
          : trimmed.startsWith('#EXT-X-SESSION-KEY:')
              ? '#EXT-X-SESSION-KEY:'
              : null;
      if (tag == null) continue;
      final attributes = _parseTagParams(trimmed.substring(tag.length));
      if (attributes['METHOD']?.toUpperCase() != 'NONE') return true;
    }
    return false;
  }

  /// 提取 AES-128 密钥 URL
  static String? extractKeyUrl(String content, String baseUrl) {
    final match = RegExp(
      r'#EXT-X-KEY:.*?URI\s*=\s*"([^"]+)"',
      caseSensitive: false,
    ).firstMatch(content);
    if (match == null) return null;
    return _resolveUrl(match.group(1)!, baseUrl);
  }

  // ===========================================================================
  // 内部方法
  // ===========================================================================

  /// 标准化行：统一换行、过滤空白
  static List<String> _normalizeLines(String content) {
    final normalized =
        content.startsWith('\uFEFF') ? content.substring(1) : content;
    return normalized
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
  }

  static bool _hasStreamInf(List<String> lines) {
    return lines.any((l) => l.trim().startsWith('#EXT-X-STREAM-INF:'));
  }

  /// 解析 #EXTINF 时长，格式: `#EXTINF:<duration>,[<title>]`
  static double _parseExtinfDuration(String line) {
    final raw = line.substring('#EXTINF:'.length).trim();
    final comma = raw.indexOf(',');
    final numStr = comma >= 0 ? raw.substring(0, comma) : raw;
    return double.tryParse(numStr.trim()) ?? 0.0;
  }

  /// 解析多码率变体
  static List<_StreamVariant> _parseStreamInf(List<String> lines) {
    final variants = <_StreamVariant>[];
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
      final params = _parseTagParams(
        line.substring('#EXT-X-STREAM-INF:'.length),
      );
      final bw = int.tryParse(params['BANDWIDTH'] ?? '');
      if (i + 1 < lines.length) {
        final url = lines[i + 1].trim();
        if (!url.startsWith('#')) {
          variants.add(_StreamVariant(url: url, bandwidth: bw));
        }
      }
    }
    return variants;
  }

  /// 解析标签参数 key=value
  static Map<String, String> _parseTagParams(String raw) {
    final map = <String, String>{};
    final re = RegExp(r'(\w+)\s*=\s*"([^"]*)"|(\w+)\s*=\s*([^,"\s]+)');
    for (final m in re.allMatches(raw)) {
      map[(m.group(1) ?? m.group(3) ?? '').toUpperCase()] =
          m.group(2) ?? m.group(4) ?? '';
    }
    return map;
  }

  static ({int length, int? offset})? _parseByteRange(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^(\d+)(?:@(\d+))?$').firstMatch(value.trim());
    if (match == null) {
      throw FormatException('Invalid EXT-X-BYTERANGE value: $value');
    }
    final length = int.parse(match.group(1)!);
    if (length == 0) {
      throw FormatException('Invalid EXT-X-BYTERANGE value: $value');
    }
    return (
      length: length,
      offset: match.group(2) == null ? null : int.parse(match.group(2)!),
    );
  }

  /// 相对路径 → 绝对 URL
  static String _resolveUrl(String url, String baseUrl) {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null) return url;
    return uri.resolve(url).toString();
  }

  static String _playlistUrlKey(String url) {
    final uri = Uri.tryParse(url);
    return uri == null
        ? url
        : uri.replace(fragment: '').normalizePath().toString();
  }

  /// 通过 HTTP 获取 URL 内容（用于递归解析子播放列表）
  static Future<({String content, String url})> _fetchUrl(
    String url,
    M3U8HeadersForUrl? headersForUrl, {
    Future<void>? cancellationSignal,
  }) async {
    final client = HttpClient();
    try {
      var requestUri = Uri.parse(url);
      var redirectCount = 0;
      Future<({String content, String url})> fetch() async {
        while (true) {
          final request = await client.getUrl(requestUri);
          // Re-check URL-specific headers on redirects instead of forwarding
          // the previous request's headers to the new destination.
          request.followRedirects = false;
          request.headers.set('User-Agent',
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36');
          headersForUrl?.call(requestUri.toString()).forEach((name, value) {
            request.headers.set(name, value);
          });
          final response = await request.close();
          if (response.isRedirect) {
            final location = response.headers.value(HttpHeaders.locationHeader);
            await response.drain<void>();
            if (location == null) {
              throw HttpException(
                'Failed to fetch playlist: redirect is missing a location',
                uri: requestUri,
              );
            }
            if (redirectCount >= 5) {
              throw HttpException(
                'Failed to fetch playlist: too many redirects',
                uri: requestUri,
              );
            }
            requestUri = requestUri.resolve(location);
            redirectCount++;
            continue;
          }
          if (response.statusCode != 200) {
            throw HttpException(
              'Failed to fetch playlist: HTTP ${response.statusCode}',
              uri: requestUri,
            );
          }
          return (
            content: await response.transform(utf8.decoder).join(),
            url: requestUri.toString(),
          );
        }
      }

      final operation = fetch().timeout(_playlistFetchTimeout);
      final cancellation =
          cancellationSignal?.then<({String content, String url})>((_) {
        client.close(force: true);
        throw StateError('HLS playlist fetch cancelled');
      });
      return await (cancellation == null
          ? operation
          : Future.any([operation, cancellation]));
    } finally {
      client.close(force: true);
    }
  }
}

/// 多码率变体
class _StreamVariant {
  final String url;
  final int? bandwidth;
  const _StreamVariant({required this.url, this.bandwidth});
}
