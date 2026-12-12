// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/provider_config_detail_page.dart';
import 'package:stroom/pages/provider_connection_setup.dart';
import 'package:stroom/providers/provider_config.dart';

class _ProviderEntriesNotifier extends ProviderEntriesNotifier {
  _ProviderEntriesNotifier() {
    state = ProviderEntriesState(
      entries: [
        ProviderEntry(id: 'llm', type: 'llm', name: 'LLM', configs: const []),
      ],
    );
  }

  @override
  Future<void> update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = false,
  }) async {
    state = ProviderEntriesState(
      entries: [
        for (final entry in state.entries) entry.id == id ? updated : entry,
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'catalog search and protocol filters handle matching and no results',
    () {
      expect(
        filterProviderConnectionPresets(
          '',
          ProviderEndpointFilter.all,
        ).map((preset) => preset.id),
        [
          'qwen',
          'anthropic',
          'custom',
          'deepseek',
          'fireworks',
          'groq',
          'minimax',
          'mistral',
          'moonshot',
          'ollama',
          'openai',
          'openai_responses',
          'openrouter',
          'siliconflow',
          'together',
          'glm',
        ],
      );
      expect(
        filterProviderConnectionPresets(
          '',
          ProviderEndpointFilter.all,
          customEndpointLabel: 'Endpoint personnalisé',
        ).map((preset) => preset.id),
        [
          'qwen',
          'anthropic',
          'deepseek',
          'custom',
          'fireworks',
          'groq',
          'minimax',
          'mistral',
          'moonshot',
          'ollama',
          'openai',
          'openai_responses',
          'openrouter',
          'siliconflow',
          'together',
          'glm',
        ],
      );
      expect(
        filterProviderConnectionPresets(
          'ai',
          ProviderEndpointFilter.all,
        ).map((preset) => preset.id),
        [
          'qwen',
          'deepseek',
          'fireworks',
          'groq',
          'minimax',
          'mistral',
          'moonshot',
          'ollama',
          'openai',
          'openai_responses',
          'openrouter',
          'siliconflow',
          'together',
          'glm',
        ],
      );
      expect(
        filterProviderConnectionPresets(
          'kimi',
          ProviderEndpointFilter.all,
        ).map((preset) => preset.id),
        contains('moonshot'),
      );
      expect(
        filterProviderConnectionPresets(
          'openai',
          ProviderEndpointFilter.all,
        ).map((preset) => preset.id),
        containsAll(['openai', 'openai_responses']),
      );
      expect(
        filterProviderConnectionPresets(
          '',
          ProviderEndpointFilter.anthropic,
        ).map((preset) => preset.id),
        ['anthropic'],
      );
      final openAiProviders = filterProviderConnectionPresets(
        '',
        ProviderEndpointFilter.openAi,
      );
      expect(
        openAiProviders.map((preset) => preset.id),
        containsAll(['openai', 'deepseek', 'moonshot', 'glm', 'ollama']),
      );
      expect(
        filterProviderConnectionPresets(
          'kimi',
          ProviderEndpointFilter.all,
        ).map((preset) => preset.id),
        contains('moonshot'),
      );
      expect(
        providerConnectionPresets
            .singleWhere((preset) => preset.id == 'deepseek')
            .endpoint,
        'https://api.deepseek.com/chat/completions',
      );
      expect(
        providerConnectionPresets
            .singleWhere((preset) => preset.id == 'ollama')
            .requiresApiKey,
        isFalse,
      );
      expect(
        filterProviderConnectionPresets(
          'not-a-provider',
          ProviderEndpointFilter.all,
        ),
        isEmpty,
      );
    },
  );

  testWidgets(
    'French custom endpoint heading follows displayed alphabetical order',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith(
              (ref) => _ProviderEntriesNotifier(),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const ProviderConfigDetailPage(
              entryId: 'llm',
              configIndex: -1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const visibleHeadings = [
        'Alibaba Cloud',
        'Anthropic',
        'DeepSeek',
        'Endpoint personnalisé',
        'Fireworks AI',
      ];
      final headingOffsets = visibleHeadings
          .map((heading) => tester.getTopLeft(find.text(heading).first).dy)
          .toList();
      expect(headingOffsets, orderedEquals(headingOffsets.toList()..sort()));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected preset saves editable endpoint and API key then opens model list',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith(
              (ref) => _ProviderEntriesNotifier(),
            ),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const ProviderConfigDetailPage(
              entryId: 'llm',
              configIndex: -1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final openAiPreset = find.byKey(const ValueKey('provider_preset_openai'));
      await tester.ensureVisible(openAiPreset);
      await tester.pump();
      await tester.tap(openAiPreset);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('provider_setup_api_key')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('provider_setup_endpoint')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('provider_setup_endpoint_type')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('provider_setup_selected_summary')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('provider_logo_openai')),
        findsOneWidget,
      );
      expect(find.byType(SvgPicture), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_api_key')),
        'old-provider-key',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('provider_setup_change_provider')),
      );
      await tester.pumpAndSettle();
      final anthropicPreset = find.byKey(
        const ValueKey('provider_preset_anthropic'),
      );
      await tester.ensureVisible(anthropicPreset);
      await tester.pump();
      await tester.tap(anthropicPreset);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('provider_setup_api_key')),
            )
            .controller!
            .text,
        isEmpty,
      );
      await tester.tap(
        find.byKey(const ValueKey('provider_setup_change_provider')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(openAiPreset);
      await tester.pump();
      await tester.tap(openAiPreset);
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('provider_picker_search')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('provider_setup_api_key')),
        findsNothing,
      );
      await tester.ensureVisible(openAiPreset);
      await tester.pump();
      await tester.tap(openAiPreset);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_api_key')),
        'test-key',
      );
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_endpoint')),
        'not a URL',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider_setup_save')));
      await tester.pumpAndSettle();
      final endpointField = tester.widget<TextField>(
        find.byKey(const ValueKey('provider_setup_endpoint')),
      );
      expect(
        endpointField.decoration!.errorText,
        'Enter the full API endpoint URL',
      );

      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_endpoint')),
        'https://gateway.example/v1',
      );
      await tester.tap(find.byKey(const ValueKey('provider_setup_save')));
      await tester.pumpAndSettle();

      final state = ProviderScope.containerOf(
        tester.element(find.byType(ProviderConfigDetailPage)),
      ).read(providerEntriesProvider);
      final saved = state.entries.single.configs.single;
      expect(saved.providerName, 'OpenAI');
      expect(saved.endpointType, 'openai');
      expect(saved.host, 'https://gateway.example/v1');
      expect(saved.key, 'test-key');
      expect(find.byType(ProviderConfigDetailPage), findsOneWidget);
      expect(find.byKey(const ValueKey('provider_setup_save')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Ollama setup saves without requiring an API key', (
    tester,
  ) async {
    late Future<ProviderConfigItem?> resultFuture;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const ValueKey('open_ollama_setup_test'),
              onPressed: () {
                resultFuture = showProviderConnectionSetup(
                  context: context,
                  config: ProviderConfigItem()
                    ..host = 'http://localhost:11434/v1/chat/completions'
                    ..key = 'old-provider-key',
                );
              },
              child: const Text('Open setup'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_ollama_setup_test')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('provider_preset_ollama')),
    );
    final ollamaPreset = find.byKey(const ValueKey('provider_preset_ollama'));
    await tester.ensureVisible(ollamaPreset);
    await tester.pump();
    await tester.tap(ollamaPreset);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('provider_setup_api_key')), findsNothing);
    final ollamaLogo = tester.widget<Container>(
      find.byKey(const ValueKey('provider_logo_ollama')),
    );
    expect((ollamaLogo.decoration! as BoxDecoration).color, Colors.white);
    await tester.tap(find.byKey(const ValueKey('provider_setup_save')));
    await tester.pumpAndSettle();

    expect((await resultFuture)?.key, isEmpty);
    expect(
      (await resultFuture)?.host,
      'http://localhost:11434/v1/chat/completions',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'blank custom account name saves the localized custom endpoint label',
    (tester) async {
      late Future<ProviderConfigItem?> resultFuture;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de', 'DE'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  key: const ValueKey('open_provider_setup_test'),
                  onPressed: () {
                    resultFuture = showProviderConnectionSetup(
                      context: context,
                      config: ProviderConfigItem(),
                    );
                  },
                  child: const Text('Open setup'),
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_provider_setup_test')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('provider_preset_custom')),
      );
      final customPreset = find.byKey(const ValueKey('provider_preset_custom'));
      await tester.ensureVisible(customPreset);
      await tester.pump();
      await tester.tap(customPreset);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'custom setup layout');
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_endpoint')),
        'https://gateway.example/v1',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'after endpoint input');
      await tester.tap(find.byKey(const ValueKey('provider_setup_save')));
      await tester.pumpAndSettle();

      expect((await resultFuture)?.providerName, 'Eigener Endpunkt');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'setup remains usable at narrow width and large text in both themes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              providerEntriesProvider.overrideWith(
                (ref) => _ProviderEntriesNotifier(),
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: Colors.indigo,
                  brightness: brightness,
                ),
              ),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(1.7)),
                child: child!,
              ),
              home: const ProviderConfigDetailPage(
                entryId: 'llm',
                configIndex: -1,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('provider_picker_search')),
          findsOneWidget,
        );
        expect(find.byType(ChoiceChip), findsNWidgets(4));
        expect(find.text('Anthropic Messages'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.enterText(
          find.byKey(const ValueKey('provider_picker_search')),
          'no-match',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('No providers match your search.'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('provider_picker_clear')),
        );
        await tester.tap(find.byKey(const ValueKey('provider_picker_clear')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('provider_picker_search')),
          'Anthropic',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        final preset = find.byKey(const ValueKey('provider_preset_anthropic'));
        expect(preset, findsOneWidget);
        expect(
          find.byKey(const ValueKey('provider_logo_anthropic')),
          findsOneWidget,
        );
        if (brightness == Brightness.dark) {
          await tester.enterText(
            find.byKey(const ValueKey('provider_picker_search')),
            'Moonshot',
          );
          await tester.pumpAndSettle();
          final moonshotLogo = tester.widget<Container>(
            find.byKey(const ValueKey('provider_logo_moonshot')),
          );
          expect(
            (moonshotLogo.decoration! as BoxDecoration).color,
            Colors.white,
          );
        }
        expect(tester.takeException(), isNull);
      }
    },
  );
}
