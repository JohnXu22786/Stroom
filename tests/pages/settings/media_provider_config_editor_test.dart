import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/media_provider_setup_page.dart';
import 'package:stroom/pages/provider_config_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/widgets/provider_surfaces/provider_surfaces.dart';

class _MediaEntriesNotifier extends ProviderEntriesNotifier {
  _MediaEntriesNotifier({
    required String type,
    List<ProviderConfigItem> configs = const [],
    List<ProviderCredentialCandidate> candidates = const [],
  }) : candidates = candidates {
    state = ProviderEntriesState(
      isLoaded: true,
      entries: [
        ProviderEntry(
          id: 'media-entry',
          type: type,
          name: type.toUpperCase(),
          configs: configs,
        ),
      ],
    );
  }

  final List<ProviderCredentialCandidate> candidates;
  final List<ProviderConfigItem> addedConfigs = [];
  final List<ProviderConfigItem> savedCredentials = [];
  final List<({ProviderConfigItem config, String reference, bool create})>
      linkedCredentials = [];
  final List<({String entryId, String configId, String secret})> rotations = [];
  String? revealedSecret;

  ProviderEntry _entry(String id) =>
      state.entries.singleWhere((entry) => entry.id == id);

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
  }) async =>
          candidates
              .where(
                  (candidate) => candidate.connectorType == targetConnectorType)
              .toList();

  @override
  Future<ProviderConfigItem> addServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String connectorType,
    required String secret,
    required bool allowUntrustedDestination,
  }) async {
    final saved = config.copy()
      ..credentialRef = 'secure-${config.id}'
      ..key = ''
      ..typeConfig = {
        ...config.typeConfig,
        'credentialConnector': connectorType,
        'credentialOwnerType': 'service',
      };
    addedConfigs.add(saved.copy());
    final entry = _entry(entryId);
    await update(
      entryId,
      ProviderEntry(
        id: entry.id,
        type: entry.type,
        name: entry.name,
        enabled: entry.enabled,
        configs: [...entry.configs, saved],
        legacyFields: entry.legacyFields,
      ),
      requirePersistence: true,
    );
    return saved;
  }

  @override
  Future<ProviderConfigItem> saveServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String secret,
    required String connectorType,
    required bool allowUntrustedDestination,
  }) async {
    final saved = config.copy()
      ..credentialRef = config.credentialRef ?? 'secure-${config.id}'
      ..key = ''
      ..typeConfig = {
        ...config.typeConfig,
        'credentialConnector': connectorType,
        'credentialOwnerType': 'service',
      };
    savedCredentials.add(saved.copy());
    final entry = _entry(entryId);
    await update(
      entryId,
      ProviderEntry(
        id: entry.id,
        type: entry.type,
        name: entry.name,
        enabled: entry.enabled,
        configs: [
          for (final current in entry.configs)
            if (current.id == saved.id) saved else current,
        ],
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
    linkedCredentials.add((
      config: config.copy(),
      reference: credentialReference,
      create: createIfMissing,
    ));
    final saved = config.copy()
      ..credentialRef = credentialReference
      ..key = ''
      ..typeConfig = {
        ...config.typeConfig,
        'credentialConnector': targetConnectorType,
        'credentialOwnerType': 'account',
      };
    final entry = _entry(entryId);
    await update(
      entryId,
      ProviderEntry(
        id: entry.id,
        type: entry.type,
        name: entry.name,
        enabled: entry.enabled,
        configs: entry.configs.any((item) => item.id == config.id)
            ? [
                for (final current in entry.configs)
                  if (current.id == saved.id) saved else current,
              ]
            : [...entry.configs, saved],
        legacyFields: entry.legacyFields,
      ),
      requirePersistence: true,
    );
    return saved;
  }

  @override
  Future<ProviderConfigItem> resolveServiceCredential(
    String entryId,
    String configId,
  ) async {
    final config =
        _entry(entryId).configs.singleWhere((item) => item.id == configId);
    return config.copy()..key = revealedSecret ?? 'stored-secret';
  }

  @override
  Future<String> resolveServiceCredentialCandidate({
    required String entryId,
    required ProviderConfigItem target,
    required ProviderCredentialCandidate candidate,
    required String targetConnectorType,
    bool allowDifferentOrigin = false,
  }) async =>
      revealedSecret ?? 'candidate-secret';

  @override
  Future<void> rotateServiceCredential({
    required String entryId,
    required String configId,
    required String secret,
    required bool confirmSharedRotation,
  }) async {
    rotations.add((entryId: entryId, configId: configId, secret: secret));
  }
}

Widget _app(_MediaEntriesNotifier notifier) => ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue)),
        home: const ProviderConfigPage(entryId: 'media-entry'),
      ),
    );

Widget _editorApp(
  _MediaEntriesNotifier notifier, {
  required String providerType,
  String? configId,
  MediaProviderPreset? preset,
}) =>
    ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue)),
        home: MediaProviderConfigEditorPage(
          entryId: 'media-entry',
          providerType: providerType,
          configId: configId,
          preset: preset ??
              (configId == null
                  ? MediaProviderPreset(
                      id: 'openai-api',
                      name: 'OpenAI',
                      host:
                          'https://api.openai.com${mediaModuleEndpointPath(providerType)}',
                      endpointType: 'openai',
                      credentialConnector: 'openai-api',
                    )
                  : null),
        ),
      ),
    );

Future<void> _openOfficialForm(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.add));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, 'OpenAI'));
  await tester.pumpAndSettle();
}

void _setPortraitViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1728);
  tester.view.devicePixelRatio = 2;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  setUpAll(registerBuiltinProviderTypes);

  for (final (type, endpointPath) in [
    ('ocr', '/v1/chat/completions'),
    ('asr', '/v1/audio/transcriptions'),
    ('tts', '/v1/audio/speech'),
  ]) {
    testWidgets('$type add uses its native OpenAI route and one A form', (
      tester,
    ) async {
      _setPortraitViewport(tester);
      final notifier = _MediaEntriesNotifier(type: type);
      await tester.pumpWidget(_editorApp(notifier, providerType: type));
      await tester.pumpAndSettle();
      final pageFinder = find.byType(
        MediaProviderConfigEditorPage,
        skipOffstage: false,
      );
      expect(pageFinder, findsOneWidget);
      expect(
        find.byType(ProviderFormSurface, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      final pageL10n = AppLocalizations.of(tester.element(pageFinder))!;
      final protocolLabel = switch (type) {
        'ocr' => pageL10n.mediaProviderProtocolOcr,
        'asr' => pageL10n.mediaProviderProtocolAsr,
        _ => pageL10n.mediaProviderProtocolTts,
      };
      expect(find.text(protocolLabel, skipOffstage: false), findsOneWidget);
      expect(find.byType(TextField, skipOffstage: false), findsNWidgets(3));
      expect(
        tester
            .widget<ProviderFormSurface>(
              find.byType(ProviderFormSurface, skipOffstage: false),
            )
            .urlController
            .text,
        'https://api.openai.com$endpointPath',
      );

      final l10n = pageL10n;
      expect(
        find.text(l10n.providerConnectivityTest, skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.text(l10n.batchDlgCancel, skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.text(l10n.mermaidSaveButton, skipOffstage: false),
        findsOneWidget,
      );
    });
  }

  testWidgets('OCR edit preserves the declared Responses protocol',
      (tester) async {
    _setPortraitViewport(tester);
    final notifier = _MediaEntriesNotifier(
      type: 'ocr',
      configs: [
        ProviderConfigItem(
          id: 'responses',
          providerName: 'OCR',
          host: 'https://api.openai.com/v1/responses',
          apiProtocol: 'openai.responses',
          typeConfig: const {
            'credentialOrigin': 'https://api.openai.com',
            'credentialConnector': 'openai-api',
          },
        ),
      ],
    );
    await tester.pumpWidget(
      _editorApp(notifier, providerType: 'ocr', configId: 'responses'),
    );
    await tester.pumpAndSettle();
    final form = find.byType(ProviderFormSurface);
    expect(tester.widget<ProviderFormSurface>(form).protocol, 'responses');
    tester.widget<ProviderFormSurface>(form).nameController.text = 'Edited OCR';
    final l10n = AppLocalizations.of(tester.element(form))!;
    await tester.ensureVisible(find.text(l10n.mediaProviderAdvancedSettings));
    await tester.tap(find.text(l10n.mediaProviderAdvancedSettings));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester
        .tap(find.widgetWithText(FilledButton, l10n.mermaidSaveButton).last);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, l10n.mermaidSaveButton));
    await tester.pumpAndSettle();
    final saved = notifier._entry('media-entry').configs.single;
    expect(saved.providerName, 'Edited OCR');
    expect(saved.typeConfig['credentialConnector'], 'openai-api');
    expect(saved.apiProtocol, 'openai.responses');
    expect(saved.host, 'https://api.openai.com/v1/responses');
  });

  testWidgets('manual key add writes one secure config with its stable ID', (
    tester,
  ) async {
    _setPortraitViewport(tester);
    final notifier = _MediaEntriesNotifier(type: 'asr');
    await tester.pumpWidget(_editorApp(notifier, providerType: 'asr'));
    await tester.pumpAndSettle();

    final form = tester.widget<ProviderFormSurface>(
      find.byType(ProviderFormSurface, skipOffstage: false),
    );
    form.apiKeyController.text = 'typed-secret';
    final l10n = AppLocalizations.of(
      tester.element(
        find.byType(MediaProviderConfigEditorPage, skipOffstage: false),
      ),
    )!;
    await tester.tap(
      find.widgetWithText(
        FilledButton,
        l10n.mermaidSaveButton,
        skipOffstage: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final config = notifier.state.entries.single.configs.single;
    expect(notifier.addedConfigs, hasLength(1));
    expect(notifier.addedConfigs.single.id, config.id);
    expect(config.credentialRef, 'secure-${config.id}');
    expect(config.key, isEmpty);
    expect(jsonEncode(config.toMap()), isNot(contains('typed-secret')));
    expect(
      find.byType(MediaProviderConfigEditorPage, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('custom destination approval cancellation stores no key', (
    tester,
  ) async {
    _setPortraitViewport(tester);
    final notifier = _MediaEntriesNotifier(type: 'tts');
    await tester.pumpWidget(
      _editorApp(
        notifier,
        providerType: 'tts',
        preset: const MediaProviderPreset(
          id: 'custom',
          name: 'Custom endpoint',
          host: '',
          endpointType: 'openai',
          credentialConnector: 'openai-compatibility',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final form = tester.widget<ProviderFormSurface>(
      find.byType(ProviderFormSurface, skipOffstage: false),
    );
    form.nameController.text = 'Custom speech';
    form.urlController.text = 'https://speech.example.test/v1/audio/speech';
    form.apiKeyController.text = 'typed-secret';
    final l10n = AppLocalizations.of(
      tester.element(
        find.byType(MediaProviderConfigEditorPage, skipOffstage: false),
      ),
    )!;
    tester
        .widget<FilledButton>(
          find.widgetWithText(
            FilledButton,
            l10n.mermaidSaveButton,
            skipOffstage: false,
          ),
        )
        .onPressed!();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text(l10n.mediaProviderConfirmDestinationTitle, skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text(
        l10n.mediaProviderConfirmDestinationMessage(
          'https://speech.example.test',
        ),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byType(TextField, skipOffstage: false).at(1))
          .obscureText,
      isTrue,
    );
    tester
        .widget<TextButton>(
          find.descendant(
            of: find.byType(AlertDialog, skipOffstage: false),
            matching: find.widgetWithText(
              TextButton,
              l10n.batchDlgCancel,
              skipOffstage: false,
            ),
          ),
        )
        .onPressed!();
    await tester.pump(const Duration(milliseconds: 300));

    expect(notifier.addedConfigs, isEmpty);
    expect(notifier.state.entries.single.configs, isEmpty);
    expect(find.byType(Dialog, skipOffstage: false), findsNothing);
  });

  testWidgets('provider add action opens the production media editor', (
    tester,
  ) async {
    _setPortraitViewport(tester);
    final notifier = _MediaEntriesNotifier(type: 'ocr');
    await tester.pumpWidget(_app(notifier));
    await tester.pumpAndSettle();
    await _openOfficialForm(tester);

    final page = find.byType(
      MediaProviderConfigEditorPage,
      skipOffstage: false,
    );
    expect(page, findsOneWidget);
    expect(ModalRoute.of(tester.element(page))?.isCurrent, isTrue);
    expect(
      find.byType(ProviderFormSurface, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('selected credentials stay masked and link only on save', (
    tester,
  ) async {
    _setPortraitViewport(tester);
    final notifier = _MediaEntriesNotifier(
      type: 'tts',
      candidates: const [
        ProviderCredentialCandidate(
          reference: 'existing-openai-ref',
          displayName: 'Existing OpenAI account',
          connectorType: 'openai-api',
          origin: 'https://api.openai.com',
          source: ProviderCredentialCandidateSource.llmAccount,
          sourceAccountId: 'openai-account',
        ),
      ],
    )..revealedSecret = 'candidate-secret';
    await tester.pumpWidget(_editorApp(notifier, providerType: 'tts'));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(
        find.byType(MediaProviderConfigEditorPage, skipOffstage: false),
      ),
    )!;
    tester
        .widget<ProviderAccountReuseEntry>(
          find.byType(ProviderAccountReuseEntry, skipOffstage: false),
        )
        .onPressed();
    await tester.pumpAndSettle();
    tester
        .widget<ListTile>(
          find.widgetWithText(
            ListTile,
            'Existing OpenAI account',
            skipOffstage: false,
          ),
        )
        .onTap!();
    await tester.pumpAndSettle();
    final form = tester.widget<ProviderFormSurface>(
      find.byType(ProviderFormSurface, skipOffstage: false),
    );
    final keyField = tester.widget<TextField>(
      find.byType(TextField, skipOffstage: false).at(1),
    );
    expect(form.nameController.text, 'Existing OpenAI account');
    expect(form.apiKeyController.text, isEmpty);
    expect(keyField.controller?.text, '••••••••');
    expect(find.text('candidate-secret', skipOffstage: false), findsNothing);
    expect(notifier.linkedCredentials, isEmpty);

    await tester.tap(
      find.widgetWithText(
        FilledButton,
        l10n.mermaidSaveButton,
        skipOffstage: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(notifier.linkedCredentials, hasLength(1));
    expect(notifier.linkedCredentials.single.reference, 'existing-openai-ref');
    expect(notifier.linkedCredentials.single.create, isTrue);
    expect(
      notifier.linkedCredentials.single.config.id,
      notifier.state.entries.single.configs.single.id,
    );
    expect(notifier.state.entries.single.configs.single.key, isEmpty);
  });

  testWidgets('secured account edit masks by default and confirms rotation', (
    tester,
  ) async {
    _setPortraitViewport(tester);
    final notifier = _MediaEntriesNotifier(
      type: 'asr',
      configs: [
        ProviderConfigItem(
          id: 'asr-config',
          providerName: 'Speech account',
          host: 'https://api.openai.com/v1/audio/transcriptions',
          credentialRef: 'shared-ref',
          typeConfig: const {
            'credentialOrigin': 'https://api.openai.com',
            'credentialConnector': 'openai-api',
            'credentialOwnerType': 'account',
          },
        ),
        ProviderConfigItem(
          id: 'tts-config',
          providerName: 'Other linked service',
          host: 'https://api.openai.com/v1/audio/speech',
          credentialRef: 'shared-ref',
          typeConfig: const {
            'credentialOrigin': 'https://api.openai.com',
            'credentialConnector': 'openai-api',
            'credentialOwnerType': 'account',
          },
        ),
      ],
    )..revealedSecret = 'stored-secret';
    await tester.pumpWidget(
      _editorApp(notifier, providerType: 'asr', configId: 'asr-config'),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(
        find.byType(MediaProviderConfigEditorPage, skipOffstage: false),
      ),
    )!;
    final form = tester.widget<ProviderFormSurface>(
      find.byType(ProviderFormSurface, skipOffstage: false),
    );
    final keyField = tester.widget<TextField>(
      find.byType(TextField, skipOffstage: false).at(1),
    );
    expect(form.nameController.text, 'Speech account');
    expect(form.apiKeyController.text, isEmpty);
    expect(keyField.controller?.text, '••••••••');
    expect(find.text('stored-secret', skipOffstage: false), findsNothing);
    final editorScrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(MediaProviderConfigEditorPage, skipOffstage: false),
            matching: find.byType(Scrollable, skipOffstage: false),
          )
          .first,
    );
    editorScrollable.position.jumpTo(editorScrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    tester
        .widget<TextButton>(
          find.byKey(
            const Key('media_provider_replace_key'),
            skipOffstage: false,
          ),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    form.apiKeyController.text = 'replacement-secret';
    await tester.tap(
      find.widgetWithText(
        FilledButton,
        l10n.mermaidSaveButton,
        skipOffstage: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.text(l10n.mediaProviderRotateCredentialTitle, skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.textContaining('Other linked service', skipOffstage: false),
      findsOneWidget,
    );
    await tester.tap(
      find.widgetWithText(
        FilledButton,
        l10n.mediaProviderConfirmButton,
        skipOffstage: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(notifier.rotations, hasLength(1));
    expect(notifier.rotations.single.configId, 'asr-config');
    expect(notifier.rotations.single.secret, 'replacement-secret');
    expect(
      notifier.state.entries.single.configs.first.credentialRef,
      'shared-ref',
    );
  });
}
