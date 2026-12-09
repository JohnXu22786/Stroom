import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/assistant/assistant_remote_source_dialog.dart';
import 'package:stroom/services/assistant_catalog_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows the saved catalog while refreshing and reports timeout', (
    tester,
  ) async {
    const url = 'https://cache-ui-timeout.example/catalog.json';
    const savedBody =
        '{"schemaVersion":1,"catalogId":"saved-catalog","assistants":[]}';
    final seedService = AssistantCatalogService.testing(
      client: MockClient((_) async => http.Response(savedBody, 200)),
      addressLookup: _publicAddressLookup,
    );
    await seedService.fetchCatalog(url);
    seedService.close();

    final pendingResponse = Completer<http.Response>();
    final requestStarted = Completer<void>();
    final container = ProviderContainer();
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
                  initialUrl: url,
                  serviceFactory: () => AssistantCatalogService.testing(
                    client: MockClient((_) {
                      if (!requestStarted.isCompleted)
                        requestStarted.complete();
                      return pendingResponse.future;
                    }),
                    addressLookup: _publicAddressLookup,
                    requestTimeout: const Duration(milliseconds: 50),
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Catalog: saved-catalog'), findsOneWidget);
    expect(requestStarted.isCompleted, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Catalog: saved-catalog'), findsOneWidget);
    expect(find.textContaining('timed out'), findsOneWidget);
    pendingResponse.complete(http.Response('late failure', 503));
    await tester.pump();
    expect(find.text('Catalog: saved-catalog'), findsOneWidget);
  });
}

Future<List<String>> _publicAddressLookup(String _) async => const [
      '93.184.216.34',
    ];
