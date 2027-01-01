import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/assistant/assistant_remote_source_dialog.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/assistant_catalog_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('reimporting a direct source keeps local identity and settings', (
    tester,
  ) async {
    const sourceUrl = 'https://example.com/assistant';
    const assistantJson = '''
{
  "schemaVersion": 1,
  "id": "shared-id",
  "name": "Remote replacement",
  "version": "2.0.0",
  "prompt": "Remote prompt",
  "settings": {"temperature": 0.9, "enableTemperature": true}
}
''';
    final existing = Assistant(
      id: 'local-uuid',
      name: 'My assistant',
      prompt: 'My prompt',
      settings: AssistantSettings(temperature: 0.2, enableTemperature: true),
      defaultModelName: 'Local model',
      defaultModelId: 'local-model-id',
      defaultProviderName: 'Local provider',
      defaultToolNames: {'web_search'},
      remoteAssistantId: 'shared-id',
      remoteFileUrl: sourceUrl,
    );
    final notifier = AssistantsNotifier()
      ..loadFromJson(jsonEncode([existing.toMap()]));
    final container = ProviderContainer(
      overrides: [
        assistantProvider.overrideWith((ref) => notifier),
        providerEntriesProvider.overrideWith(
          (ref) => ProviderEntriesNotifier(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await notifier.ready;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => showAssistantRemoteSourceDialog(
                  context,
                  ref,
                  mode: AssistantRemoteImportMode.directFile,
                  serviceFactory: () => AssistantCatalogService.testing(
                    client: MockClient(
                      (request) async => http.Response(assistantJson, 200),
                    ),
                    addressLookup: (_) async => const ['93.184.216.34'],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, sourceUrl);
    await tester.pump();
    await tester.tap(find.text('Import file'));
    await tester.pumpAndSettle();

    final imported = container.read(assistantProvider);
    expect(imported, hasLength(1));
    expect(imported.single.id, existing.id);
    expect(imported.single.settings.temperature, 0.2);
    expect(imported.single.name, 'Remote replacement');
    expect(imported.single.prompt, 'Remote prompt');
    expect(imported.single.remoteVersion, '2.0.0');
    expect(imported.single.remoteFileUrl, sourceUrl);
    expect(imported.single.defaultModelName, 'Local model');
    expect(imported.single.defaultModelId, 'local-model-id');
    expect(imported.single.defaultProviderName, 'Local provider');
    expect(imported.single.defaultToolNames, {'web_search'});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'changing catalog source hides entries from a failed prior source',
    (tester) async {
      const urlA = 'https://catalog-a.example/catalog.json';
      const urlB = 'https://catalog-b.example/catalog.json';
      const catalogA = '''
{"schemaVersion":1,"catalogId":"catalog-a","assistants":[
  {"id":"shared","name":"Source A assistant","version":"1.0","file":"assistant.json","format":"stroom-json-v1"}
]}
''';
      var fileRequests = 0;
      final container = ProviderContainer(
        overrides: [
          assistantProvider.overrideWith((ref) => AssistantsNotifier()),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => showAssistantRemoteSourceDialog(
                    context,
                    ref,
                    initialUrl: urlA,
                    serviceFactory: () => AssistantCatalogService.testing(
                      client: MockClient((request) async {
                        if (request.url.toString() == urlA) {
                          return http.Response(catalogA, 200, request: request);
                        }
                        if (request.url.toString() == urlB) {
                          return http.Response(
                            'offline',
                            503,
                            request: request,
                          );
                        }
                        fileRequests++;
                        return http.Response('invalid', 500, request: request);
                      }),
                      addressLookup: (_) async => const ['93.184.216.34'],
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Source A assistant'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, urlB);
      await tester.pump();
      expect(find.text('Source A assistant'), findsNothing);
      await tester.tap(find.text('Read catalog'));
      await tester.pumpAndSettle();

      expect(find.text('Source A assistant'), findsNothing);
      expect(fileRequests, 0);
      expect(container.read(assistantProvider), isEmpty);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );
}
