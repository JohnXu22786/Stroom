import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:stroom/l10n/app_localizations_en.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/connectivity_test_service.dart';

class _RedirectAdapter implements HttpClientAdapter {
  RequestOptions? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<dynamic>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      '',
      HttpStatus.movedPermanently,
      headers: {
        HttpHeaders.locationHeader: ['https://redirect.example.test/v1/models'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('media connectivity uses a read-only versioned models request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.method, 'GET');
      expect(request.uri.path, '/proxy/v1/models');
      expect(
        request.headers.value(HttpHeaders.authorizationHeader),
        'Bearer test-key',
      );
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
    });

    final result = await ConnectivityTestService.runMediaProviderTest(
      config: ProviderConfigItem(
        providerName: 'ASR fixture',
        host:
            'http://${server.address.address}:${server.port}/proxy/v1/audio/transcriptions',
      ),
      apiKey: 'test-key',
      testContent: '{"method":"GET","path":"/models"}',
      localizations: AppLocalizationsEnUs(),
    );

    expect(result.succeeded, isTrue);
    expect(result.details, contains('GET http://'));
    expect(result.details, contains('HTTP 200'));
  });

  test('media connectivity does not follow credential-bearing redirects', () async {
    final adapter = _RedirectAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final result = await ConnectivityTestService.runMediaProviderTest(
      config: ProviderConfigItem(
        providerName: 'TTS fixture',
        host: 'https://api.example.test/v1/audio/speech',
      ),
      apiKey: 'test-key',
      testContent: '{"method":"GET","path":"/models"}',
      localizations: AppLocalizationsEnUs(),
      dio: dio,
    );

    expect(result.succeeded, isFalse);
    expect(adapter.request?.method, 'GET');
    expect(adapter.request?.uri.toString(), 'https://api.example.test/v1/models');
    expect(adapter.request?.followRedirects, isFalse);
    expect(
      adapter.request?.headers[HttpHeaders.authorizationHeader],
      'Bearer test-key',
    );
  });

  test(
    'MCP connectivity details bound listed tools and report total count',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final toolNames = List.generate(15, (index) => 'tool_${index + 1}');
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        final message = jsonDecode(body) as Map<String, dynamic>;
        final method = message['method'];
        if (method == 'notifications/initialized') {
          request.response.statusCode = HttpStatus.accepted;
          await request.response.close();
          return;
        }

        final result = switch (method) {
          'initialize' => {
            'protocolVersion': '2024-11-05',
            'serverInfo': {'name': 'local fixture'},
          },
          'tools/list' => {
            'tools': [
              for (final name in toolNames)
                {
                  'name': name,
                  'inputSchema': {'type': 'object'},
                },
            ],
          },
          _ => throw StateError('Unexpected MCP request: $method'),
        };
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({'jsonrpc': '2.0', 'id': message['id'], 'result': result}),
        );
        await request.response.close();
      });

      final result = await ConnectivityTestService.runProviderTest(
        config: ProviderConfigItem(
          providerName: 'Local fixture',
          typeConfig: {
            'transport': 'sse',
            'url': 'http://${server.address.address}:${server.port}/mcp',
          },
        ),
        testContent: '{"method":"tools/list"}',
        localizations: AppLocalizationsEnUs(),
        locale: const Locale('en', 'US'),
      );

      expect(result.succeeded, isTrue);
      expect(
        result.details,
        'Connection and tools/list request succeeded; found 15 tools: '
        '${toolNames.take(12).join(', ')}; remaining tools omitted.',
      );
    },
  );

  test(
    'HTTP connectivity test ignores unrelated custom headers as API keys',
    () async {
      final result = await ConnectivityTestService.runProviderTest(
        config: ProviderConfigItem(
          providerName: 'Brave Search',
          host: 'https://api.search.brave.com',
          models: [
            ModelConfig(
              name: 'Brave Search',
              modelId: 'http',
              typeConfig: {
                'transport': 'http',
                'isHttpTool': true,
                'headers': {'X-Custom-Metadata': 'stale-custom-value'},
              },
            ),
          ],
        ),
        testContent: '{"query":""}',
        localizations: AppLocalizationsEnUs(),
        locale: const Locale('en', 'US'),
      );

      expect(result.succeeded, isFalse);
      expect(
        result.details,
        'Error: Brave Search API key is not configured. Configure it in settings.',
      );
    },
  );

  test(
    'HTTP connectivity test uses the stable name after display rename',
    () async {
      final result = await ConnectivityTestService.runProviderTest(
        config: ProviderConfigItem(
          providerName: 'My Brave Search',
          host: 'https://api.search.brave.com',
          models: [
            ModelConfig(
              name: 'Brave Search',
              modelId: 'http',
              typeConfig: {
                'transport': 'http',
                'isHttpTool': true,
                'headers': {'X-Subscription-Token': 'configured-key'},
              },
            ),
          ],
        ),
        testContent: '{"query":""}',
        localizations: AppLocalizationsEnUs(),
        locale: const Locale('en', 'US'),
      );

      expect(result.succeeded, isFalse);
      expect(result.details, 'Error: The search query cannot be empty.');
    },
  );
}
