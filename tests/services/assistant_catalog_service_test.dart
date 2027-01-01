import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/remote_assistant_catalog.dart';
import 'package:stroom/services/assistant_catalog_service.dart';
import 'package:stroom/services/assistant_catalog_transport_io.dart';

void main() {
  group('AssistantCatalogService', () {
    test(
      'tries later allowed catalog addresses after a connection failure',
      () async {
        final attemptedAddresses = <String>[];

        final connectedAddress = await connectToAllowedAssistantCatalogAddress(
          addresses: ['192.0.2.1', '93.184.216.34'],
          port: 443,
          isBlockedAddress: (_) => false,
          connect: (address, port) async {
            attemptedAddresses.add(address);
            if (address == '192.0.2.1') {
              throw const SocketException('Connection refused');
            }
            return '$address:$port';
          },
        );

        expect(connectedAddress, '93.184.216.34:443');
        expect(attemptedAddresses, ['192.0.2.1', '93.184.216.34']);
      },
    );

    test(
      'rejects empty or mixed blocked DNS results before connecting',
      () async {
        for (final addresses in <List<String>>[
          [],
          ['93.184.216.34', '10.0.0.8'],
        ]) {
          var connectionCount = 0;
          await expectLater(
            connectToAllowedAssistantCatalogAddress(
              addresses: addresses,
              port: 443,
              isBlockedAddress: (address) => address.startsWith('10.'),
              connect: (address, port) async {
                connectionCount++;
                return '$address:$port';
              },
            ),
            throwsA(isA<FormatException>()),
          );
          expect(connectionCount, 0);
        }
      },
    );

    if (kIsWeb) {
      test(
        'rejects non-official web catalog URLs before requesting them',
        () async {
          final service = AssistantCatalogService();

          await expectLater(
            service.fetchCatalog('https://catalog.example/catalog.json'),
            throwsA(isA<FormatException>()),
          );
          service.close();
        },
      );
    }

    test('fetches a direct Stroom JSON assistant over HTTPS', () async {
      final body = _assistantJson(version: '1.0.0');
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://example.com/assistant.json');
        return http.Response.bytes(utf8.encode(body), 200, request: request);
      });
      final service = AssistantCatalogService.testing(
        client: client,
        addressLookup: _publicAddressLookup,
      );

      final result = await service.fetchDirectAssistant(
        'https://example.com/assistant.json',
      );
      service.close();

      expect(result.definition.id, 'stroom.test');
      expect(result.definition.version, '1.0.0');
      expect(result.format, 'stroom-json-v1');
      expect(result.sha256, sha256.convert(utf8.encode(body)).toString());
    });

    test('web requests omit credentials and reject redirects', () async {
      http.Request? captured;
      final service = AssistantCatalogService.testing(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            '',
            302,
            headers: {'location': 'https://catalog.example/next'},
            request: request,
          );
        }),
        addressLookup: _publicAddressLookup,
        enforceOfficialWebSource: true,
      );

      await expectLater(
        service.fetchCatalog(kDefaultAssistantCatalogUrl),
        throwsA(isA<FormatException>()),
      );

      expect(captured?.followRedirects, isFalse);
      expect(
        captured?.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(
        captured?.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')),
      );
      service.close();
    });

    test('web catalog refresh is limited to the official source', () async {
      var requests = 0;
      final service = AssistantCatalogService.testing(
        client: MockClient((request) async {
          requests++;
          return http.Response(
            '{"schemaVersion":1,"catalogId":"official","assistants":[]}',
            200,
            request: request,
          );
        }),
        addressLookup: _publicAddressLookup,
        enforceOfficialWebSource: true,
      );

      await expectLater(
        service.fetchCatalog('https://catalog.example/catalog.json'),
        throwsA(isA<FormatException>()),
      );
      expect(requests, 0);
      expect(
        (await service.fetchCatalog(kDefaultAssistantCatalogUrl)).catalogId,
        'official',
      );
      expect(requests, 1);
      service.close();
    });

    test('web cached catalog cannot expose a third-party source', () async {
      const thirdPartyUrl = 'https://catalog.example/catalog.json';
      SharedPreferences.setMockInitialValues({
        'assistant_catalog_cache_${sha256.convert(utf8.encode(thirdPartyUrl))}':
            '{"schemaVersion":1,"catalogId":"third-party","assistants":[]}',
      });
      final service = AssistantCatalogService.testing(
        client: MockClient((_) async => http.Response('{}', 200)),
        addressLookup: _publicAddressLookup,
        enforceOfficialWebSource: true,
      );

      expect(await service.loadCachedCatalog(thirdPartyUrl), isNull);
      service.close();
    });

    test('detects JSON at an extensionless HTTPS source', () async {
      final body = _assistantJson(version: '1.0.0');
      final service = AssistantCatalogService.testing(
        client: MockClient((request) async => http.Response.bytes(
              utf8.encode(body),
              200,
              request: request,
            )),
        addressLookup: _publicAddressLookup,
      );

      final result = await service.fetchDirectAssistant(
        'https://example.com/prompts/assistant',
      );
      service.close();

      expect(result.definition.id, 'stroom.test');
      expect(result.format, 'stroom-json-v1');
    });

    test('detects extensionless YAML document markers as YAML', () async {
      const body = '''
---
schemaVersion: 1
id: stroom.test
name: Test assistant
version: 1.0.0
prompt: Be helpful.
''';
      final service = AssistantCatalogService.testing(
        client: MockClient((request) async => http.Response.bytes(
              utf8.encode(body),
              200,
              request: request,
            )),
        addressLookup: _publicAddressLookup,
      );

      final result = await service.fetchDirectAssistant(
        'https://example.com/prompts/assistant',
      );
      service.close();

      expect(result.definition.id, 'stroom.test');
      expect(result.format, 'stroom-yaml-v1');
    });

    test(
      'stops reading a successful response after it exceeds the size cap',
      () async {
        const chunkSize = 4096;
        var bytesRead = 0;

        Stream<List<int>> oversizedBody() async* {
          for (var i = 0; i < 512; i++) {
            bytesRead += chunkSize;
            yield List<int>.filled(chunkSize, 0);
          }
        }

        final service = AssistantCatalogService.testing(
          client: _StreamingClient(
            (request) async =>
                http.StreamedResponse(oversizedBody(), 200, request: request),
          ),
          addressLookup: _publicAddressLookup,
        );

        await expectLater(
          service.fetchCatalog('https://catalog.example/catalog.json'),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              'Remote assistant files may not exceed 1 MiB.',
            ),
          ),
        );

        expect(bytesRead, greaterThan(1024 * 1024));
        expect(bytesRead, lessThanOrEqualTo(1024 * 1024 + chunkSize));
        service.close();
      },
    );

    test('accepts a successful response exactly at the size cap', () async {
      const catalogPrefix = '{"schemaVersion":1,"catalogId":"test",'
          '"assistants":[]}';
      final body = '$catalogPrefix'
          '${' ' * (1024 * 1024 - catalogPrefix.length)}';
      final service = AssistantCatalogService.testing(
        client: _StreamingClient(
          (request) async => http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode(body)),
            200,
            request: request,
          ),
        ),
        addressLookup: _publicAddressLookup,
      );

      final catalog = await service.fetchCatalog(
        'https://catalog.example/catalog.json',
      );

      expect(utf8.encode(body), hasLength(1024 * 1024));
      expect(catalog.assistants, isEmpty);
      service.close();
    });

    test(
      'rejects non-HTTPS and private host URLs before making a request',
      () async {
        var requestCount = 0;
        final service = AssistantCatalogService.testing(
          client: MockClient((_) async {
            requestCount++;
            return http.Response('{}', 200);
          }),
          addressLookup: _publicAddressLookup,
        );

        await expectLater(
          service.fetchCatalog('http://example.com/catalog.json'),
          throwsA(isA<FormatException>()),
        );
        await expectLater(
          service.fetchCatalog('https://127.0.0.1/catalog.json'),
          throwsA(isA<FormatException>()),
        );
        for (final host in [
          'service.local.',
          '[::]',
          '[0:0:0:0:0:0:0:0]',
          '[::1]',
          '[0:0:0:0:0:0:0:1]',
          '[fc00::1]',
          '[fd12:3456:789a::1]',
          '[fe80::1]',
          '[fe80:0:0:0:0:0:0:1]',
          '[::ffff:127.0.0.1]',
          '[::ffff:172.16.0.1]',
          '[0:0:0:0:0:ffff:7f00:1]',
          '[0:0:0:0:0:ffff:ac10:1]',
        ]) {
          await expectLater(
            service.fetchCatalog('https://$host/catalog.json'),
            throwsA(isA<FormatException>()),
          );
        }
        expect(requestCount, 0);
        service.close();
      },
    );

    test('allows a public IPv6 HTTPS host', () async {
      final body = _assistantJson(version: '1.0.0');
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://[2001:4860:4860::8888]/assistant.json',
        );
        return http.Response.bytes(utf8.encode(body), 200, request: request);
      });
      final service = AssistantCatalogService.testing(
        client: client,
        addressLookup: _publicAddressLookup,
      );

      final result = await service.fetchDirectAssistant(
        'https://[2001:4860:4860::8888]/assistant.json',
      );
      service.close();

      expect(result.definition.id, 'stroom.test');
      expect(result.definition.version, '1.0.0');
    });

    test(
      'rejects a public hostname resolving to a private IPv4 address',
      () async {
        var requestCount = 0;
        final service = AssistantCatalogService.testing(
          client: MockClient((_) async {
            requestCount++;
            return http.Response('{}', 200);
          }),
          addressLookup: (_) async => ['93.184.216.34', '10.0.0.8'],
        );

        await expectLater(
          service.fetchCatalog('https://catalog.example/catalog.json'),
          throwsA(isA<FormatException>()),
        );
        expect(requestCount, 0);
        service.close();
      },
    );

    test(
      'rejects a public hostname resolving to a private IPv6 address',
      () async {
        var requestCount = 0;
        final service = AssistantCatalogService.testing(
          client: MockClient((_) async {
            requestCount++;
            return http.Response('{}', 200);
          }),
          addressLookup: (_) async => ['2001:4860:4860::8888', 'fd12::1'],
        );

        await expectLater(
          service.fetchCatalog('https://catalog.example/catalog.json'),
          throwsA(isA<FormatException>()),
        );
        expect(requestCount, 0);
        service.close();
      },
    );

    test('rejects IPv6 transition addresses that encode private IPv4',
        () async {
      for (final address in [
        '64:ff9b::a00:1',
        '64:ff9b:1::a00:1',
        '::a00:1',
        '2002:0a00:0001::1',
        '2001:0000:4136:e378:8000:63bf:3fff:fdd2',
        '2002:5db8:d822::1',
        '2001:4860:4860::5efe:a00:1',
      ]) {
        var requestCount = 0;
        final service = AssistantCatalogService.testing(
          client: MockClient((_) async {
            requestCount++;
            return http.Response('{}', 200);
          }),
          addressLookup: (_) async => [address],
        );

        await expectLater(
          service.fetchCatalog('https://catalog.example/catalog.json'),
          throwsA(isA<FormatException>()),
          reason: 'DNS answer $address encodes a private IPv4 endpoint',
        );
        expect(requestCount, 0, reason: 'DNS answer $address was requested');
        service.close();
      }
    });

    test('rejects IPv6 special-purpose addresses from DNS', () async {
      for (final address in [
        '100::1',
        '2001:2::1',
        '3fff::1',
        '5f00::1',
        '4000::1',
      ]) {
        var requestCount = 0;
        final service = AssistantCatalogService.testing(
          client: MockClient((_) async {
            requestCount++;
            return http.Response('{}', 200);
          }),
          addressLookup: (_) async => [address],
        );

        await expectLater(
          service.fetchCatalog('https://catalog.example/catalog.json'),
          throwsA(isA<FormatException>()),
          reason: 'DNS answer $address is a special-purpose destination',
        );
        expect(requestCount, 0, reason: 'DNS answer $address was requested');
        service.close();
      }
    });

    test('does not follow a redirect to a private address', () async {
      final requests = <Uri>[];
      var lookupCount = 0;
      final service = AssistantCatalogService.testing(
        client: MockClient((request) async {
          requests.add(request.url);
          return http.Response(
            '',
            302,
            headers: {'location': 'https://catalog.example/private'},
            request: request,
          );
        }),
        addressLookup: (_) async =>
            lookupCount++ == 0 ? ['93.184.216.34'] : ['10.0.0.8'],
      );

      await expectLater(
        service.fetchCatalog('https://catalog.example/catalog.json'),
        throwsA(isA<FormatException>()),
      );
      expect(requests, [Uri.parse('https://catalog.example/catalog.json')]);
      expect(lookupCount, 2);
      service.close();
    });

    test(
      'loads catalog files without a digest and computes a local hash',
      () async {
        final file = _assistantJson(version: '2.0.0');
        final digest = sha256.convert(utf8.encode(file)).toString();
        final client = MockClient((request) async {
          expect(
            request.url.toString(),
            'https://example.com/assistants/test.json',
          );
          return http.Response.bytes(utf8.encode(file), 200, request: request);
        });
        final service = AssistantCatalogService.testing(
          client: client,
          addressLookup: _publicAddressLookup,
        );
        final entry = RemoteAssistantCatalogEntry.fromMap({
          'id': 'stroom.test',
          'name': 'Test assistant',
          'description': 'A test prompt',
          'emoji': '🤖',
          'version': '2.0.0',
          'file': 'assistants/test.json',
          'format': 'stroom-json-v1',
        });

        final result = await service.fetchCatalogEntry(
          catalogUrl: 'https://example.com/catalog.json',
          entry: entry,
        );

        expect(result.definition.version, '2.0.0');
        expect(result.catalogEntry, same(entry));
        expect(result.sha256, digest);
        service.close();
      },
    );

    test('catalog skill identity survives versioned file path changes',
        () async {
      final service = AssistantCatalogService.testing(
        client: MockClient((request) async {
          final version = request.url.path.contains('v1') ? '1.0.0' : '2.0.0';
          return http.Response(
            _assistantJsonWithSkill(version: version),
            200,
            request: request,
          );
        }),
        addressLookup: _publicAddressLookup,
      );
      final first = RemoteAssistantCatalogEntry.fromMap({
        'id': 'stroom.test',
        'name': 'Test assistant',
        'version': '1.0.0',
        'file': 'assistants/v1/test.json',
        'format': 'stroom-json-v1',
      });
      final second = RemoteAssistantCatalogEntry.fromMap({
        'id': 'stroom.test',
        'name': 'Test assistant',
        'version': '2.0.0',
        'file': 'assistants/v2/test.json',
        'format': 'stroom-json-v1',
      });

      final v1 = await service.fetchCatalogEntry(
        catalogUrl: 'https://example.com/catalog.json',
        entry: first,
      );
      final v2 = await service.fetchCatalogEntry(
        catalogUrl: 'https://example.com/catalog.json',
        entry: second,
      );

      expect(v1.definition.skills.single.id, v2.definition.skills.single.id);
      service.close();
    });

    test(
      'ignores legacy hashes and rejects catalog paths outside the origin',
      () async {
        var requestCount = 0;
        final service = AssistantCatalogService.testing(
          client: MockClient((request) async {
            requestCount++;
            return http.Response.bytes(
              utf8.encode(_assistantJson(version: '2.0.0')),
              200,
              request: request,
            );
          }),
          addressLookup: _publicAddressLookup,
        );
        final entry = RemoteAssistantCatalogEntry.fromMap({
          'id': 'stroom.test',
          'name': 'Test assistant',
          'version': '2.0.0',
          'file': 'https://other.example/test.json',
          'format': 'stroom-json-v1',
          'sha256': List.filled(64, 'a').join(),
        });

        await expectLater(
          service.fetchCatalogEntry(
            catalogUrl: 'https://example.com/catalog.json',
            entry: entry,
          ),
          throwsA(isA<FormatException>()),
        );
        expect(requestCount, 0);

        final sameOriginEntry = RemoteAssistantCatalogEntry.fromMap({
          'id': 'stroom.test',
          'name': 'Test assistant',
          'description': 'A test prompt',
          'emoji': '🤖',
          'version': '2.0.0',
          'file': 'test.json',
          'format': 'stroom-json-v1',
          'sha256': List.filled(64, 'a').join(),
        });
        final downloaded = await service.fetchCatalogEntry(
          catalogUrl: 'https://example.com/catalog.json',
          entry: sameOriginEntry,
        );
        expect(downloaded.definition.version, '2.0.0');
        expect(requestCount, 1);
        service.close();
      },
    );
  });
}

String _assistantJson({required String version}) => '''
{
  "schemaVersion": 1,
  "id": "stroom.test",
  "name": "Test assistant",
  "description": "A test prompt",
  "emoji": "🤖",
  "version": "$version",
  "prompt": "Be helpful."
}
''';

String _assistantJsonWithSkill({required String version}) => '''
{
  "schemaVersion": 1,
  "id": "stroom.test",
  "name": "Test assistant",
  "version": "$version",
  "prompt": "Be helpful.",
  "skills": [{"id": "research", "name": "Research", "description": "Research sources", "body": "Check sources."}]
}
''';

Future<List<String>> _publicAddressLookup(String _) async =>
    const ['93.184.216.34'];

class _StreamingClient extends http.BaseClient {
  _StreamingClient(this._send);

  final Future<http.StreamedResponse> Function(http.BaseRequest request) _send;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _send(request);
}
