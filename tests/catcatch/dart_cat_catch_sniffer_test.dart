import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';

import 'package:stroom/catcatch/engine/dart_cat_catch_sniffer.dart';

// ============================================================================
// Mock helpers
// ============================================================================

/// Creates a mock [Response] with given status code and body.
Response _mockResponse({
  required int statusCode,
  required dynamic data,
  Map<String, List<String>>? headers,
}) {
  return Response(
    requestOptions: RequestOptions(path: 'http://example.com'),
    statusCode: statusCode,
    data: data,
    headers: Headers.fromMap(headers ??
        {
          'content-type': ['text/html']
        }),
  );
}

/// A mock [HttpClientAdapter] that returns pre-configured responses.
class MockHttpClientAdapter implements HttpClientAdapter {
  final Map<String, Response Function()> _handlers = {};
  final requests = <RequestOptions>[];

  void onGet(String url, Response Function() responseBuilder) {
    _handlers[url] = responseBuilder;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final handler = _handlers[options.path];
    if (handler == null) {
      return ResponseBody.fromString(
        'Not found',
        404,
        headers: {
          'content-type': ['text/plain']
        },
      );
    }
    final response = handler();
    final bodyStr = response.data is String ? response.data as String : '';
    // Convert Dio Headers to plain Map for ResponseBody
    final plainHeaders = <String, List<String>>{};
    response.headers.forEach((name, values) {
      plainHeaders[name] = values;
    });
    return ResponseBody.fromString(
      bodyStr,
      response.statusCode ?? 200,
      headers: plainHeaders,
    );
  }

  @override
  void close({bool force = false}) {
    _handlers.clear();
  }
}

void main() {
  group('DartCatCatchSniffer', () {
    late DartCatCatchSniffer sniffer;
    late MockHttpClientAdapter mockAdapter;

    setUp(() {
      mockAdapter = MockHttpClientAdapter();
      sniffer = DartCatCatchSniffer(httpClientAdapter: mockAdapter);
    });

    tearDown(() {
      sniffer.dispose();
    });

    test('sniff() returns MediaResource for direct mp4 URL', () async {
      mockAdapter.onGet(
          'http://example.com/video.mp4',
          () => _mockResponse(
                statusCode: 200,
                data: 'not a real video',
                headers: {
                  'content-type': ['video/mp4']
                },
              ));

      final result = await sniffer.sniff(
        'http://example.com/video.mp4',
        headers: {'User-Agent': 'test-agent'},
      );

      expect(result.resources, isNotEmpty);
      expect(result.resources.first.ext, equals('mp4'));
      expect(result.resources.first.url, contains('video.mp4'));
      expect(result.resources.first.isPlayable, isTrue);
    });

    test('sniff() returns multiple resources for m3u8 playlist', () async {
      final m3u8Content = '''
#EXTM3U
#EXT-X-VERSION:3
#EXTINF:10.0,
segment1.ts
#EXTINF:10.0,
segment2.ts
#EXTINF:10.0,
segment3.ts
#EXT-X-ENDLIST
''';

      mockAdapter.onGet(
          'http://example.com/playlist.m3u8',
          () => _mockResponse(
                statusCode: 200,
                data: m3u8Content,
                headers: {
                  'content-type': ['application/vnd.apple.mpegurl'],
                },
              ));

      final result = await sniffer.sniff(
        'http://example.com/playlist.m3u8',
      );

      // The main playlist is included in resources
      final playlistResources =
          result.resources.where((r) => r.isPlaylist).toList();
      expect(playlistResources, isNotEmpty);
      expect(playlistResources.first.ext, equals('m3u8'));
    });

    test('forwards caller headers to same-origin HLS variants', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final childRequests = <HttpRequest>[];
      final subscription = server.listen((request) async {
        childRequests.add(request);
        if (request.uri.path == '/variant.m3u8') {
          request.response
            ..statusCode = HttpStatus.found
            ..headers
                .set(HttpHeaders.locationHeader, '/protected/variant.m3u8');
          await request.response.close();
          return;
        }
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.text
          ..write('#EXTM3U\n#EXTINF:4.0,\nsegment.ts\n');
        await request.response.close();
      });

      try {
        final masterUrl = 'http://127.0.0.1:${server.port}/master.m3u8';
        final redirectedMasterUrl =
            'http://127.0.0.1:${server.port}/protected-master.m3u8';
        mockAdapter.onGet(
          masterUrl,
          () => _mockResponse(
            statusCode: HttpStatus.found,
            data: '',
            headers: {
              HttpHeaders.locationHeader: [redirectedMasterUrl]
            },
          ),
        );
        mockAdapter.onGet(
          redirectedMasterUrl,
          () => _mockResponse(
            statusCode: HttpStatus.ok,
            data:
                '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nhttp://127.0.0.1:${server.port}/variant.m3u8\n',
            headers: {
              'content-type': ['application/vnd.apple.mpegurl'],
            },
          ),
        );

        final result = await sniffer.sniff(
          masterUrl,
          headers: {
            'Authorization': 'Bearer same-origin',
            'Cookie': 'session=same-origin',
            'Referer': 'https://example.com/watch',
          },
        );

        expect(result.resources, isNotEmpty);
        final redirectedMasterRequest = mockAdapter.requests
            .singleWhere((request) => request.path == redirectedMasterUrl);
        expect(
          redirectedMasterRequest.headers['Authorization'],
          'Bearer same-origin',
        );
        final protectedRequests = childRequests
            .where((request) => request.uri.path == '/protected/variant.m3u8')
            .toList();
        expect(protectedRequests, hasLength(2));
        for (final request in protectedRequests) {
          expect(
            request.headers.value(HttpHeaders.authorizationHeader),
            'Bearer same-origin',
          );
          expect(
            request.headers.value(HttpHeaders.cookieHeader),
            'session=same-origin',
          );
          expect(
            request.headers.value(HttpHeaders.refererHeader),
            'https://example.com/watch',
          );
        }
      } finally {
        await subscription.cancel();
        await server.close(force: true);
      }
    });

    test(
      'does not forward caller headers to cross-origin HLS variants',
      () async {
        final masterServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final childServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final childRequests = <HttpRequest>[];
        final subscription = childServer.listen((request) async {
          childRequests.add(request);
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.text
            ..write('#EXTM3U\n#EXTINF:4.0,\nsegment.ts\n');
          await request.response.close();
        });

        try {
          final masterUrl = 'http://127.0.0.1:${masterServer.port}/master.m3u8';
          final variantUrl =
              'http://127.0.0.1:${childServer.port}/variant.m3u8';
          mockAdapter.onGet(
            masterUrl,
            () => _mockResponse(
              statusCode: HttpStatus.ok,
              data: '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\n$variantUrl\n',
              headers: {
                'content-type': ['application/vnd.apple.mpegurl'],
              },
            ),
          );

          final result = await sniffer.sniff(
            masterUrl,
            headers: {
              'Authorization': 'Bearer cross-origin',
              'Cookie': 'session=cross-origin',
              'Referer': 'https://example.com/watch',
            },
          );

          expect(result.resources, isNotEmpty);
          expect(childRequests, hasLength(2));
          for (final request in childRequests) {
            expect(
              request.headers.value(HttpHeaders.authorizationHeader),
              isNull,
            );
            expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
            expect(request.headers.value(HttpHeaders.refererHeader), isNull);
          }
        } finally {
          await subscription.cancel();
          await masterServer.close(force: true);
          await childServer.close(force: true);
        }
      },
    );

    test('does not forward caller headers through cross-origin redirects',
        () async {
      final masterServer =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final childServer =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final redirectedRequests = <HttpRequest>[];
      final subscription = masterServer.listen((request) async {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader,
              'http://127.0.0.1:${childServer.port}/variant.m3u8');
        await request.response.close();
      });
      final childSubscription = childServer.listen((request) async {
        redirectedRequests.add(request);
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.text
          ..write('#EXTM3U\n#EXTINF:4.0,\nsegment.ts\n');
        await request.response.close();
      });

      try {
        final masterUrl = 'http://127.0.0.1:${masterServer.port}/master.m3u8';
        mockAdapter.onGet(
          masterUrl,
          () => _mockResponse(
            statusCode: HttpStatus.ok,
            data: '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nredirect.m3u8\n',
            headers: {
              'content-type': ['application/vnd.apple.mpegurl'],
            },
          ),
        );

        final result = await sniffer.sniff(
          masterUrl,
          headers: {
            'Authorization': 'Bearer redirect',
            'Cookie': 'session=redirect',
            'Referer': 'https://example.com/watch',
          },
        );

        expect(result.resources, isNotEmpty);
        expect(
          result.resources.map((resource) => resource.url),
          contains('http://127.0.0.1:${childServer.port}/segment.ts'),
        );
        expect(redirectedRequests, hasLength(2));
        for (final request in redirectedRequests) {
          expect(
              request.headers.value(HttpHeaders.authorizationHeader), isNull);
          expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
          expect(request.headers.value(HttpHeaders.refererHeader), isNull);
        }
      } finally {
        await subscription.cancel();
        await childSubscription.cancel();
        await masterServer.close(force: true);
        await childServer.close(force: true);
      }
    });

    test(
        'does not forward caller headers through cross-origin master redirects',
        () async {
      const masterUrl = 'https://example.com/master.m3u8';
      const redirectedUrl = 'https://cdn.example.net/master.m3u8';
      mockAdapter.onGet(
        masterUrl,
        () => _mockResponse(
          statusCode: HttpStatus.found,
          data: '',
          headers: {
            HttpHeaders.locationHeader: [redirectedUrl],
          },
        ),
      );
      mockAdapter.onGet(
        redirectedUrl,
        () => _mockResponse(
          statusCode: HttpStatus.ok,
          data: '#EXTM3U\n#EXTINF:4.0,\nsegment.ts\n',
          headers: {
            'content-type': ['application/vnd.apple.mpegurl'],
          },
        ),
      );

      final result = await sniffer.sniff(
        masterUrl,
        headers: {
          'Authorization': 'Bearer master-redirect',
          'Cookie': 'session=master-redirect',
          'Referer': 'https://example.com/watch',
        },
      );

      expect(result.resources, isNotEmpty);
      final redirectedRequest = mockAdapter.requests
          .singleWhere((request) => request.path == redirectedUrl);
      for (final header in ['authorization', 'cookie', 'referer']) {
        expect(
          redirectedRequest.headers.keys
              .where((name) => name.toLowerCase() == header),
          isEmpty,
        );
      }
    });

    test('sniff() returns empty list for non-media non-HTML URL', () async {
      mockAdapter.onGet(
          'http://example.com/data.json',
          () => _mockResponse(
                statusCode: 200,
                data: '{"status": "ok"}',
                headers: {
                  'content-type': ['application/json']
                },
              ));

      final result = await sniffer.sniff('http://example.com/data.json');

      // No media resources expected from a plain JSON response
      expect(result.resources, isEmpty);
    });

    test('sniff() handles null/empty URL gracefully', () async {
      final result = await sniffer.sniff('');

      expect(result.error, isNotNull);
      expect(result.error, contains('empty'));
    });

    test('sniff() detects media from HTML page via regex', () async {
      final htmlContent = '''
<html>
<body>
  <video src="https://cdn.example.com/movie.mp4"></video>
  <script>
    var config = { url: "https://cdn.example.com/playlist.m3u8" };
  </script>
</body>
</html>
''';

      mockAdapter.onGet(
          'http://example.com/page.html',
          () => _mockResponse(
                statusCode: 200,
                data: htmlContent,
                headers: {
                  'content-type': ['text/html']
                },
              ));

      final result = await sniffer.sniff('http://example.com/page.html');

      // Should find mp4 and m3u8 from HTML content
      expect(result.resources, isNotEmpty);
      final urls = result.resources.map((r) => r.url).toSet();
      expect(urls, contains('https://cdn.example.com/movie.mp4'));
    });

    test('sniff() uses stream-based sniffing for unknown content type',
        () async {
      mockAdapter.onGet(
          'http://example.com/unknown.xyz',
          () => _mockResponse(
                statusCode: 200,
                data: 'some binary content here',
                headers: {
                  'content-type': ['application/octet-stream']
                },
              ));

      final result = await sniffer.sniff('http://example.com/unknown.xyz');

      // Should not crash for unknown content — returns empty
      expect(result.resources, isEmpty);
    });

    test('sniff() handles HTTP errors gracefully', () async {
      mockAdapter.onGet(
          'http://example.com/video.mp4',
          () => _mockResponse(
                statusCode: 404,
                data: 'Not Found',
              ));

      // Even with a 404, the sniffer should return something (URL has media ext)
      final result = await sniffer.sniff('http://example.com/video.mp4');
      expect(result.resources, isNotEmpty);
    });
  });
}
