@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/remote_assistant_catalog.dart';
import 'package:stroom/services/assistant_catalog_service.dart';
import 'package:stroom/services/assistant_catalog_transport.dart';

const _origin = 'https://catalog.example:8443';

void main() {
  group('assistant catalog browser transport', () {
    setUp(() async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await _resetStats();
    });

    test('real Chrome fetch omits authorization and cookies', () async {
      final client = _client();
      final request = http.Request('GET', _uri('/echo'))
        ..headers['authorization'] = 'Bearer should-not-leak'
        ..headers['cookie'] = 'session=should-not-leak';
      final response = await client.send(request);
      final observed = jsonDecode(await response.stream.bytesToString());
      client.close();

      expect(response.statusCode, 200);
      expect(observed['authorization'], isNull);
      expect(observed['cookie'], isNull);
    });

    test('web catalog and version source restrictions reject before fetch',
        () async {
      final before = await _stats();
      final service = AssistantCatalogService();
      await expectLater(
        service.fetchCatalog('https://catalog.example/catalog.json'),
        throwsA(isA<FormatException>()),
      );
      const relativeEntry = RemoteAssistantCatalogEntry(
        id: 'chrome-fixture',
        name: 'Chrome fixture',
        description: '',
        emoji: '🧪',
        version: '1.0.0',
        file: 'assistant.json',
        format: 'stroom-json-v1',
        requiresCapabilities: {},
        extensions: {},
      );
      await expectLater(
        service.fetchCatalogEntry(
          catalogUrl: 'https://catalog.example/catalog.json',
          entry: relativeEntry,
        ),
        throwsA(isA<FormatException>()),
      );
      const entry = RemoteAssistantCatalogEntry(
        id: 'chrome-fixture',
        name: 'Chrome fixture',
        description: '',
        emoji: '🧪',
        version: '1.0.0',
        file: 'https://catalog.example/assistant.json',
        format: 'stroom-json-v1',
        requiresCapabilities: {},
        extensions: {},
      );
      await expectLater(
        service.fetchCatalogEntry(
          catalogUrl: kOfficialAssistantCatalogUrl,
          entry: entry,
        ),
        throwsA(isA<FormatException>()),
      );
      service.close();

      final stats = await _stats();
      expect(stats['counts'], before['counts']);
    });

    test('real Chrome fetch rejects catalog and version redirects', () async {
      final before = await _stats();
      final service = _service(timeout: const Duration(seconds: 3));
      await expectLater(service.fetchCatalog('$_origin/redirect/catalog.json'),
          throwsA(anything));
      await expectLater(
        service.fetchCatalogEntry(
          catalogUrl: '$_origin/catalog.json',
          entry: const RemoteAssistantCatalogEntry(
            id: 'chrome-fixture',
            name: 'Chrome fixture',
            description: '',
            emoji: '🧪',
            version: '1.0.0',
            file: 'redirect/assistant.json',
            format: 'stroom-json-v1',
            requiresCapabilities: {},
            extensions: {},
          ),
        ),
        throwsA(anything),
      );
      service.close();

      final stats = await _stats();
      expect(_countDelta(before, stats, '/redirect/catalog.json'), 1);
      expect(_countDelta(before, stats, '/catalog.json'), 0);
      expect(_countDelta(before, stats, '/redirect/assistant.json'), 1);
    });

    test('timeout aborts active browser body and the next request succeeds',
        () async {
      final before = await _stats();
      final service = _service(timeout: const Duration(milliseconds: 250));
      const url = '$_origin/slow/catalog.json';
      await expectLater(
          service.fetchCatalog(url), throwsA(isA<TimeoutException>()));

      final retry = await service.fetchCatalog(url);
      expect(retry.catalogId, 'chrome-fixture');
      final afterTimeout = await _stats();
      expect(afterTimeout['active'], 0);
      expect(_countDelta(before, afterTimeout, '/slow/catalog.json'), 2);
      expect(afterTimeout['closed'], isNotEmpty);
      service.close();
    });

    test('timeout aborts an in-flight browser fetch before response headers',
        () async {
      final before = await _stats();
      final service = _service(timeout: const Duration(milliseconds: 250));
      const url = '$_origin/slow-headers/catalog.json';
      await expectLater(
          service.fetchCatalog(url), throwsA(isA<TimeoutException>()));
      final retry = await service.fetchCatalog(url);
      expect(retry.catalogId, 'chrome-fixture');
      final stats = await _stats();
      expect(_countDelta(before, stats, '/slow-headers/catalog.json'), 2);
      expect(stats['active'], 0);
      service.close();
    });

    test('oversized Chrome response is cancelled at the service byte cap',
        () async {
      final service = _service(timeout: const Duration(seconds: 5));
      await expectLater(
        service.fetchCatalog('$_origin/large/catalog.json'),
        throwsA(isA<FormatException>()),
      );
      service.close();

      final stats = await _stats();
      final close = (stats['closed'] as List).lastWhere(
        (event) => event['path'] == '/large/catalog.json',
      );
      expect(close['sent'], lessThan(64 * 1024 * 1024));
    });

    test('timed-out refresh preserves last verified catalog in cache',
        () async {
      final service = _service(timeout: const Duration(milliseconds: 250));
      const url = '$_origin/flaky/catalog.json';
      final first = await service.fetchCatalog(url);
      expect(first.catalogId, 'chrome-fixture');

      await expectLater(
          service.fetchCatalog(url), throwsA(isA<TimeoutException>()));
      final cached = await service.loadCachedCatalog(url);
      expect(cached?.catalogId, 'chrome-fixture');
      service.close();
    });
  });
}

http.Client _client() => createAssistantCatalogClient(
      lookup: (_) async => const [],
      isBlockedAddress: (_) => false,
    );

AssistantCatalogService _service({required Duration timeout}) =>
    AssistantCatalogService.testing(
      client: _client(),
      addressLookup: (_) async => const ['93.184.216.34'],
      requestTimeout: timeout,
    );

Uri _uri(String path) => Uri.parse('$_origin$path');

Future<Map<String, dynamic>> _stats() async {
  final client = _client();
  final response = await client.get(_uri('/stats'));
  client.close();
  return jsonDecode(response.body) as Map<String, dynamic>;
}

Future<void> _resetStats() async {
  final client = _client();
  await client.get(_uri('/stats?reset=1'));
  client.close();
}

int _countDelta(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
  String path,
) =>
    ((after['counts'][path] as int?) ?? 0) -
    ((before['counts'][path] as int?) ?? 0);
