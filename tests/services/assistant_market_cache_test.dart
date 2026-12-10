import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/services/assistant_catalog_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('built-in catalog URL defaults to the official release', () {
    expect(
      kDefaultAssistantCatalogUrl,
      'https://raw.githubusercontent.com/JohnXu22786/stroom-prompts/main/official_assistants/catalog.json',
    );
  });

  test(
    'successful catalog fetch is cached and survives an offline failure',
    () async {
      const url = 'https://catalog.example/catalog.json';
      const body =
          '{"schemaVersion":1,"catalogId":"known-good","assistants":[]}';
      final first = AssistantCatalogService.testing(
        client: MockClient((_) async => http.Response(body, 200)),
        addressLookup: _publicAddressLookup,
      );
      expect((await first.fetchCatalog(url)).catalogId, 'known-good');
      first.close();

      final offline = AssistantCatalogService.testing(
        client: MockClient((_) async => throw http.ClientException('offline')),
        addressLookup: _publicAddressLookup,
      );
      await expectLater(
        offline.fetchCatalog(url),
        throwsA(isA<http.ClientException>()),
      );
      expect((await offline.loadCachedCatalog(url))?.catalogId, 'known-good');
      offline.close();
    },
  );

  test('coalesces concurrent same-source requests', () async {
    const url = 'https://coalesce.example/catalog.json';
    const body = '{"schemaVersion":1,"catalogId":"shared","assistants":[]}';
    final response = Completer<http.Response>();
    var count = 0;
    final service = AssistantCatalogService.testing(
      client: MockClient((_) {
        count++;
        return response.future;
      }),
      addressLookup: _publicAddressLookup,
    );
    final one = service.fetchCatalog(url);
    final two = service.fetchCatalog(url);
    await Future<void>.delayed(Duration.zero);
    expect(count, 1);
    response.complete(http.Response(body, 200));
    expect((await Future.wait([one, two])).map((item) => item.catalogId), [
      'shared',
      'shared',
    ]);
    service.close();
  });

  test(
    'catalog request timeout reports a retryable error and permits retry',
    () async {
      const url = 'https://timeout.example/catalog.json';
      const body = '{"schemaVersion":1,"catalogId":"retry-ok","assistants":[]}';
      const lateBody =
          '{"schemaVersion":1,"catalogId":"late-old","assistants":[]}';
      var count = 0;
      final abortTriggered = Completer<void>();
      final lateResponse = Completer<http.StreamedResponse>();
      final service = AssistantCatalogService.testing(
        client: _AbortAwareClient((request) {
          count++;
          if (count == 1) {
            final abortableRequest = request as http.AbortableRequest;
            unawaited(
              abortableRequest.abortTrigger!.then((_) {
                abortTriggered.complete();
              }),
            );
            return lateResponse.future;
          }
          return Future.value(
            http.StreamedResponse(
              Stream<List<int>>.value(body.codeUnits),
              200,
              request: request,
            ),
          );
        }),
        addressLookup: _publicAddressLookup,
        requestTimeout: const Duration(milliseconds: 10),
      );
      await expectLater(
        service.fetchCatalog(url),
        throwsA(
          isA<TimeoutException>().having(
            (error) => error.message,
            'message',
            contains('retry'),
          ),
        ),
      );
      await abortTriggered.future;
      expect((await service.fetchCatalog(url)).catalogId, 'retry-ok');
      expect(count, 2);
      lateResponse.complete(
        http.StreamedResponse(
          Stream<List<int>>.value(lateBody.codeUnits),
          200,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await service.loadCachedCatalog(url))?.catalogId, 'retry-ok');
      service.close();
    },
  );

  test('assistant source identity includes the catalog or direct-file URL', () {
    final fromCatalog = Assistant(
      name: 'catalog',
      prompt: 'p',
      remoteAssistantId: 'same-id',
      remoteCatalogUrl: 'https://catalog-a.example/catalog.json',
    );
    expect(
      isSameRemoteAssistantSource(
        fromCatalog,
        assistantId: 'same-id',
        catalogUrl: 'https://catalog-a.example/catalog.json',
      ),
      isTrue,
    );
    expect(
      isSameRemoteAssistantSource(
        fromCatalog,
        assistantId: 'same-id',
        catalogUrl: 'https://catalog-b.example/catalog.json',
      ),
      isFalse,
    );

    final fromFile = Assistant(
      name: 'direct',
      prompt: 'p',
      remoteAssistantId: 'same-id',
      remoteFileUrl: 'https://one.example/assistant',
    );
    expect(
      isSameRemoteAssistantSource(
        fromFile,
        assistantId: 'same-id',
        catalogUrl: null,
        fileUrl: 'https://one.example/assistant',
      ),
      isTrue,
    );
    expect(
      isSameRemoteAssistantSource(
        fromFile,
        assistantId: 'same-id',
        catalogUrl: null,
        fileUrl: 'https://two.example/assistant',
      ),
      isFalse,
    );
  });
}

Future<List<String>> _publicAddressLookup(String _) async => const [
      '93.184.216.34',
    ];

class _AbortAwareClient extends http.BaseClient {
  _AbortAwareClient(this._send);

  final Future<http.StreamedResponse> Function(http.BaseRequest request) _send;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _send(request);
}
