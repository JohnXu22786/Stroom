import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/assistant/assistant_official_market_tab.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/services/assistant_catalog_service.dart';

void main() {
  testWidgets('official catalog previews skills before adding', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    AssistantCatalogService serviceFactory() => AssistantCatalogService.testing(
          client: MockClient((request) async {
            if (request.url.path.endsWith('catalog.json')) {
              return http.Response('''
schemaVersion: 1
catalogId: official
assistants:
  - id: stroom.homework
    name: Homework tutor
    description: Guide students through problems
    emoji: books
    version: 1.1.1
    file: homework.md
    format: stroom-markdown-yaml-v1
''', 200);
            }
            return http.Response('''---
schemaVersion: 1
id: stroom.homework
name: Homework tutor
version: 1.1.1
description: Guide students through problems
emoji: books
author: Stroom team
defaultModelName: Unavailable model
defaultModelId: unavailable-model
defaultProviderName: Unavailable provider
defaultToolNames: [web_search]
settings:
  temperature: 1.8
  enableTemperature: true
skills:
  - id: step-guide
    name: Step guide
    description: Guide one step at a time
    body: |
      Explain one step and then wait for the learner.
---
Help students solve the problem one step at a time.''', 200);
          }),
          addressLookup: (_) async => const ['8.8.8.8'],
        );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          assistantProvider.overrideWith((ref) => AssistantsNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: OfficialAssistantMarketTab(serviceFactory: serviceFactory),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Homework tutor'), findsOneWidget);
    await tester.tap(find.text('Homework tutor'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Help students solve'), findsOneWidget);
    expect(find.textContaining('1.1.1'), findsWidgets);
    await tester.tap(find.text('Skills (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Step guide'), findsOneWidget);
    await tester.tap(find.text('Add assistant'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OfficialAssistantMarketTab)),
    );
    final imported = container.read(assistantProvider).single;
    expect(imported.skills.single.name, 'Step guide');
    expect(imported.skillIds, contains(imported.skills.single.id));
    expect(imported.remoteMetadata['author'], 'Stroom team');
    expect(imported.official, isTrue);
    expect(imported.officialCatalogId, 'stroom.homework');
    expect(imported.defaultModelId, isNull);
    expect(imported.defaultProviderName, isNull);
    expect(imported.defaultToolNames, isNull);
    expect(imported.settings.temperature, AssistantSettings().temperature);
    expect(tester.takeException(), isNull);
  });
}
