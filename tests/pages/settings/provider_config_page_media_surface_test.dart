import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/provider_config_page.dart';
import 'package:stroom/pages/provider_config_detail_page.dart';
import 'package:stroom/pages/asr_model_config_page.dart';
import 'package:stroom/widgets/provider_surfaces/provider_surfaces.dart';
import 'package:stroom/providers/provider_config.dart';

class _MediaEntriesNotifier extends ProviderEntriesNotifier {
  _MediaEntriesNotifier({
    List<ProviderConfigItem>? configs,
    List<ProviderCredentialCandidate> candidates = const [],
    bool entryEnabled = true,
  }) : _candidates = candidates {
    state = ProviderEntriesState(
      isLoaded: true,
      entries: [
        ProviderEntry(
          id: 'builtin_asr',
          type: 'asr',
          name: 'ASR',
          enabled: entryEnabled,
          configs:
              configs ??
              [
                ProviderConfigItem(
                  id: 'account-1',
                  providerName: 'Transcriber',
                  host: 'https://speech.example.test/v1',
                  models: [
                    ModelConfig(name: 'Quick Speech', modelId: 'quick-speech'),
                  ],
                ),
              ],
        ),
      ],
    );
  }
  final List<ProviderCredentialCandidate> _candidates;

  @override
  Future<void> update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = false,
  }) async {
    state = ProviderEntriesState(
      isLoaded: true,
      entries: state.entries
          .map((entry) => entry.id == id ? updated : entry)
          .toList(),
    );
  }

  @override
  Future<List<ProviderCredentialCandidate>>
  eligibleServiceCredentialCandidates({
    required String entryId,
    required ProviderConfigItem target,
    required String targetConnectorType,
  }) async => _candidates;

  @override
  Future<ProviderConfigItem> addServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String connectorType,
    required String secret,
    required bool allowUntrustedDestination,
  }) async {
    final saved = config.copy()
      ..credentialRef = 'test-credential-reference'
      ..key = '';
    final entry = state.entries.singleWhere((item) => item.id == entryId);
    await update(
      entryId,
      ProviderEntry(
        id: entry.id,
        type: entry.type,
        name: entry.name,
        enabled: entry.enabled,
        configs: [saved, ...entry.configs],
        legacyFields: entry.legacyFields,
      ),
      requirePersistence: true,
    );
    return saved;
  }

  @override
  Future<ProviderConfigItem> linkServiceCredentialCandidate({
    required String entryId,
    required ProviderConfigItem config,
    required String credentialReference,
    required String targetConnectorType,
    required bool allowDifferentOrigin,
    bool createIfMissing = false,
  }) async {
    final saved = config.copy()
      ..credentialRef = credentialReference
      ..key = '';
    final entry = state.entries.singleWhere((item) => item.id == entryId);
    await update(
      entryId,
      ProviderEntry(
        id: entry.id,
        type: entry.type,
        name: entry.name,
        enabled: entry.enabled,
        configs: [saved, ...entry.configs],
        legacyFields: entry.legacyFields,
      ),
      requirePersistence: true,
    );
    return saved;
  }
}

void main() {
  setUpAll(registerBuiltinProviderTypes);

  testWidgets('ASR surface groups providers and exposes cross-account models', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerEntriesProvider.overrideWith(
            (ref) => _MediaEntriesNotifier(),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProviderConfigPage(entryId: 'builtin_asr'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transcriber'), findsWidgets);
    expect(find.text('Quick Speech'), findsNothing);
    await tester.tap(find.text('Models'));
    await tester.pumpAndSettle();
    expect(find.text('Quick Speech'), findsOneWidget);
    expect(find.textContaining('quick-speech'), findsOneWidget);
  });

  testWidgets('disabled accounts retain menu access and can be re-enabled', (
    tester,
  ) async {
    final notifier = _MediaEntriesNotifier(
      entryEnabled: false,
      configs: [
        ProviderConfigItem(
          id: 'disabled-account',
          providerName: 'Disabled ASR',
          host: 'https://speech.example.test/v1/audio/transcriptions',
          enabled: false,
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProviderConfigPage(entryId: 'builtin_asr'),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    final entry = notifier.state.entries.single;
    expect(entry.enabled, isFalse);
    expect(entry.configs.single.enabled, isTrue);
  });

  testWidgets(
    'new ASR accounts with no models remain editable and can add a model',
    (tester) async {
      final notifier = _MediaEntriesNotifier(configs: const []);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const ProviderConfigPage(entryId: 'builtin_asr'),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProviderBrandDirectory)),
      )!;
      await tester.tap(
        find.widgetWithText(ListTile, l10n.providerSetupCustomEndpoint).last,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProviderConfigDetailPage), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'New ASR');
      await tester.enterText(
        find.byType(TextField).at(1),
        'https://speech.example.test/v1/audio/transcriptions',
      );
      await tester.enterText(find.byType(TextField).at(2), 'fake-api-key');
      await tester.tap(find.text(l10n.mermaidSaveButton));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, l10n.mermaidSaveButton),
      );
      await tester.pumpAndSettle();

      expect(notifier.state.entries.single.configs.single.models, isEmpty);
      expect(find.text(l10n.providerNoModels), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      final account = find.text('New ASR').last;
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text(l10n.providerNoModels), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, l10n.builtInPromptAdd));
      await tester.pumpAndSettle();
      expect(find.byType(AsrModelConfigPage), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'Whisper test');
      await tester.enterText(find.byType(TextField).at(1), 'whisper-test');
      await tester.tap(find.text(l10n.mermaidSaveButton).last);
      await tester.pumpAndSettle();

      expect(
        notifier.state.entries.single.configs.single.models.single.modelId,
        'whisper-test',
      );
    },
  );

  testWidgets('new media config links a reused credential when saved', (
    tester,
  ) async {
    final notifier = _MediaEntriesNotifier(
      configs: const [],
      candidates: const [
        ProviderCredentialCandidate(
          reference: 'test-reusable-reference',
          displayName: 'Existing OpenAI account',
          connectorType: 'openai-api',
          origin: 'https://api.openai.com',
          source: ProviderCredentialCandidateSource.llmAccount,
          sourceAccountId: 'source-account',
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProviderConfigPage(entryId: 'builtin_asr'),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'OpenAI'));
    await tester.pumpAndSettle();
    final reuse = find.byType(ProviderAccountReuseEntry);
    expect(reuse, findsOneWidget);
    await tester.tap(reuse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Existing OpenAI account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Reused ASR');
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProviderFormSurface)),
    )!;
    await tester.tap(find.text(l10n.mermaidSaveButton));
    await tester.pumpAndSettle();

    expect(
      notifier.state.entries.single.configs.single.credentialRef,
      'test-reusable-reference',
    );
  });

  testWidgets('editing a legacy key moves it into secure credential storage', (
    tester,
  ) async {
    final notifier = _MediaEntriesNotifier(
      configs: [
        ProviderConfigItem(
          id: 'legacy-media-config',
          providerName: 'Legacy ASR',
          host: 'https://api.openai.com/v1/audio/transcriptions',
          key: 'old-test-key',
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProviderConfigDetailPage(
            entryId: 'builtin_asr',
            configIndex: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'new-test-key');
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProviderFormSurface)),
    )!;
    await tester.tap(find.text(l10n.mermaidSaveButton));
    await tester.pumpAndSettle();

    final saved = notifier.state.entries.single.configs.single;
    expect(saved.id, 'legacy-media-config');
    expect(saved.credentialRef, 'test-credential-reference');
    expect(saved.key, isEmpty);
  });

  testWidgets('models with duplicate upstream IDs route by local model ID', (
    tester,
  ) async {
    final notifier = _MediaEntriesNotifier(
      configs: [
        ProviderConfigItem(
          id: 'same-account',
          providerName: 'Transcriber',
          host: 'https://speech.example.test/v1/audio/transcriptions',
          models: [
            ModelConfig(
              id: 'local-first',
              name: 'First model',
              modelId: 'shared-upstream',
            ),
            ModelConfig(
              id: 'local-second',
              name: 'Second model',
              modelId: 'shared-upstream',
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProviderConfigPage(entryId: 'builtin_asr'),
        ),
      ),
    );
    await tester.tap(find.text('Models'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second model'));
    await tester.pumpAndSettle();

    expect(find.byType(AsrModelConfigPage), findsOneWidget);
    final nameField = tester.widget<TextField>(find.byType(TextField).first);
    expect(nameField.controller?.text, 'Second model');
  });

  testWidgets('duplicate account filters add a model to the selected config', (
    tester,
  ) async {
    final notifier = _MediaEntriesNotifier(
      configs: [
        for (final id in ['duplicate-account-one', 'duplicate-account-two'])
          ProviderConfigItem(
            id: id,
            providerName: 'Shared account label',
            host: 'https://speech.example.test/v1/audio/transcriptions',
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProviderConfigPage(entryId: 'builtin_asr'),
        ),
      ),
    );
    await tester.tap(find.text('Models'));
    await tester.pumpAndSettle();
    final controls = tester.widget<ProviderModelControls>(
      find.byType(ProviderModelControls),
    );
    expect(controls.filterLabels['duplicate-account-two'], contains('· 2'));
    controls.onFilterChanged('duplicate-account-two');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.byType(AsrModelConfigPage), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).at(0),
      'Selected account model',
    );
    await tester.enterText(find.byType(TextField).at(1), 'selected-upstream');
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AsrModelConfigPage)),
    )!;
    await tester.tap(find.text(l10n.mermaidSaveButton));
    await tester.pumpAndSettle();

    final configs = notifier.state.entries.single.configs;
    expect(configs[0].models, isEmpty);
    expect(configs[1].models.single.modelId, 'selected-upstream');
  });
}
