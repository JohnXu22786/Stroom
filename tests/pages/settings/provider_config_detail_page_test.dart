import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stroom/pages/provider_config_detail_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/pages/asr_model_config_page.dart';
import 'package:stroom/pages/llm_model_config_page.dart';
import 'package:stroom/pages/ocr_model_config_page.dart';
import 'package:stroom/pages/simple_model_config_page.dart';
import 'package:stroom/pages/model_config_page.dart';
import 'package:stroom/utils/provider_model_identity.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// Helper to create a test ProviderEntry with one config
ProviderEntry _createTestEntry({
  String configId = 'test_config_id',
  String providerName = 'TestProvider',
  String host = 'https://api.test.com',
  String key = 'test-key-123',
  List<ModelConfig> models = const [],
  Map<String, dynamic> typeConfig = const {},
  String type = 'llm',
  String name = 'LLM供应商',
}) {
  return ProviderEntry(
    id: 'test_entry_id',
    type: type,
    name: name,
    configs: [
      ProviderConfigItem(
        id: configId,
        providerName: providerName,
        host: host,
        key: key,
        models: models,
        typeConfig: typeConfig,
      ),
    ],
  );
}

/// Fake notifier that immediately provides test data
class ProviderEntriesNotifierFake extends ProviderEntriesNotifier {
  ProviderEntriesNotifierFake({
    String type = 'llm',
    String name = 'LLM供应商',
    List<ProviderEntry>? entries,
  }) {
    state = ProviderEntriesState(
      entries: entries ?? [_createTestEntry(type: type, name: name)],
    );
  }

  @override
  Future<void> update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = false,
  }) async {
    state = ProviderEntriesState(
      entries: state.entries.map((e) => e.id == id ? updated : e).toList(),
    );
  }
}

class _Credentials implements LlmCredentialStore {
  final values = <String, String>{};

  @override
  Future<void> delete(String reference) async => values.remove(reference);

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String value) async {
    values[reference] = value;
  }
}

class _PersistingProviderEntriesNotifier extends ProviderEntriesNotifier {
  _PersistingProviderEntriesNotifier(ProviderEntry entry)
      : super(credentialStore: _Credentials()) {
    state = ProviderEntriesState(entries: [entry]);
  }
}

/// Extension to present the page for testing
extension on WidgetTester {
  Future<void> pumpDetailPage({
    int configIndex = 0,
    String configId = 'test_config_id',
    String providerName = 'TestProvider',
    String entryType = 'llm',
    String entryName = 'LLM供应商',
    String host = 'https://api.test.com',
    String key = 'test-key-123',
    ThemeData? theme,
    List<ModelConfig> models = const [],
    Map<String, dynamic> typeConfig = const {},
    Locale locale = const Locale('zh', 'CN'),
    double textScale = 1,
    bool disableAnimations = false,
  }) {
    return pumpWidget(
      ProviderScope(
        overrides: [
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifierFake(
              type: entryType,
              name: entryName,
              entries: models.isNotEmpty ||
                      typeConfig.isNotEmpty ||
                      host != 'https://api.test.com' ||
                      key != 'test-key-123'
                  ? [
                      _createTestEntry(
                        configId: configId,
                        providerName: providerName,
                        host: host,
                        key: key,
                        type: entryType,
                        name: entryName,
                        models: models,
                        typeConfig: typeConfig,
                      ),
                    ]
                  : null,
            ),
          ),
        ],
        child: MaterialApp(
          theme: theme,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations,
            ),
            child: child!,
          ),
          home: ProviderConfigDetailPage(
            entryId: 'test_entry_id',
            configIndex: configIndex,
          ),
        ),
      ),
    );
  }
}

/// 返回当前页面上模型 ListTile 的标题文本列表（按显示顺序）。
List<String> modelTileTitles(WidgetTester tester) {
  return tester
      .widgetList<ListTile>(find.byType(ListTile))
      .map((t) {
        final title = t.title;
        if (title is Tooltip && title.child is ConstrainedText) {
          return (title.child as ConstrainedText).data;
        }
        if (title is ConstrainedText) return title.data;
        if (title is Text) return title.data ?? '';
        return '';
      })
      .where((s) => s.isNotEmpty)
      .toList();
}

List<String> modelTileIds(WidgetTester tester) {
  return tester
      .widgetList<ListTile>(find.byType(ListTile))
      .map((tile) => (tile.subtitle as Tooltip).message)
      .map((subtitle) => subtitle?.split('：').last ?? '')
      .toList();
}

List<String?> _selectedAsrOptionValues(WidgetTester tester) {
  return tester
      .widgetList<DropdownButton<String>>(find.byType(DropdownButton<String>))
      .map((dropdown) => dropdown.value)
      .toList();
}

Future<void> _openExistingAsrSettings(WidgetTester tester) async {
  final pageContext = tester.element(find.byType(ProviderConfigDetailPage));
  final l10n = AppLocalizations.of(pageContext)!;
  await tester.tap(find.byTooltip(l10n.providerEditSettings));
  await tester.pumpAndSettle();
}

Future<void> _selectCustomProviderSetup(WidgetTester tester) async {
  final customPreset = find.byKey(const ValueKey('provider_preset_custom'));
  if (customPreset.evaluate().isNotEmpty) {
    await tester.tap(customPreset);
    await tester.pumpAndSettle();
  }
}

Future<void> _confirmMediaDestinationIfNeeded(WidgetTester tester) async {
  final dialog = find.byType(AlertDialog);
  if (dialog.evaluate().isNotEmpty) {
    await tester.tap(
      find.descendant(of: dialog, matching: find.byType(FilledButton)),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(() {
    registerBuiltinProviderTypes();
  });

  group('provider model tile labels', () {
    const modelName = 'Very long model name for a provider configuration tile';
    const modelId =
        'provider-model-id-with-a-very-long-unbroken-identifier-123456789';

    testWidgets('narrow scaled tile reveals clipped model name and ID', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpDetailPage(
        locale: const Locale('de', 'DE'),
        textScale: 1.8,
        models: [ModelConfig(name: modelName, modelId: modelId)],
      );
      await tester.pump();

      final tile = tester.widget<ListTile>(find.byType(ListTile).last);
      final pageContext = tester.element(find.byType(ProviderConfigDetailPage));
      final expectedId =
          AppLocalizations.of(pageContext)!.providerModelId(modelId);
      expect(tile.title, isA<Tooltip>());
      expect(tile.subtitle, isA<Tooltip>());
      expect((tile.title as Tooltip).child, isA<ConstrainedText>());
      expect((tile.subtitle as Tooltip).child, isA<ConstrainedText>());
      final nameFinder = find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == modelName,
      );
      final idFinder = find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == expectedId,
      );
      final name = tester.widget<ConstrainedText>(nameFinder);
      final id = tester.widget<ConstrainedText>(idFinder);
      expect(name.maxLines, 1);
      expect(id.maxLines, 1);
      expect(
        tester.getSize(find.text(modelName)).width,
        greaterThan(tester.getSize(nameFinder).width),
      );
      expect(
        tester.getSize(find.text(expectedId)).width,
        greaterThan(tester.getSize(idFinder).width),
      );
      expect(find.byIcon(Icons.delete), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fitting tile labels preserve the full values and controls', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpDetailPage(
        locale: const Locale('en'),
        models: [ModelConfig(name: 'Model name', modelId: 'model-id')],
      );
      await tester.pump();

      final tile = tester.widget<ListTile>(find.byType(ListTile).last);
      expect(tile.title, isA<Tooltip>());
      expect(tile.subtitle, isA<Tooltip>());
      expect((tile.title as Tooltip).child, isA<ConstrainedText>());
      expect((tile.subtitle as Tooltip).child, isA<ConstrainedText>());
      expect(find.text('Model name'), findsOneWidget);
      final pageContext = tester.element(find.byType(ProviderConfigDetailPage));
      final expectedId =
          AppLocalizations.of(pageContext)!.providerModelId('model-id');
      expect(find.text(expectedId), findsOneWidget);
      final nameFinder = find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == 'Model name',
      );
      final idFinder = find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == expectedId,
      );
      expect(
        tester.getSize(find.text('Model name')).width,
        lessThanOrEqualTo(tester.getSize(nameFinder).width),
      );
      expect(
        tester.getSize(find.text(expectedId)).width,
        lessThanOrEqualTo(tester.getSize(idFinder).width),
      );
      expect(find.byIcon(Icons.delete), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion exposes full values through tooltips', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpDetailPage(
        locale: const Locale('de', 'DE'),
        textScale: 1.8,
        disableAnimations: true,
        models: [ModelConfig(name: modelName, modelId: modelId)],
      );
      await tester.pump();

      final pageContext = tester.element(find.byType(ProviderConfigDetailPage));
      final expectedId =
          AppLocalizations.of(pageContext)!.providerModelId(modelId);
      expect(MediaQuery.disableAnimationsOf(pageContext), isTrue);
      expect(find.byTooltip(modelName), findsOneWidget);
      expect(find.byTooltip(expectedId), findsOneWidget);

      await tester.longPress(find.text(modelName));
      await tester.pumpAndSettle();
      expect(find.text(modelName), findsNWidgets(2));

      await tester.pump(const Duration(seconds: 3));
      await tester.longPress(find.text(expectedId));
      await tester.pumpAndSettle();
      expect(find.text(expectedId), findsNWidgets(2));
      expect(find.byIcon(Icons.delete), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Display mode (existing config)', () {
    testWidgets('long provider endpoints do not overflow the detail page', (
      tester,
    ) async {
      const host =
          'https://provider.example.com/with/a/very/long/path/that/exceeds/the/header';
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpDetailPage(host: host);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProviderConfigDetailPage)),
      );
      expect(
        container
            .read(providerEntriesProvider)
            .entries
            .single
            .configs
            .single
            .host,
        host,
      );
      expect(find.byType(ProviderConfigDetailPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows provider card and model list, no edit button', (
      tester,
    ) async {
      await tester.pumpDetailPage();
      await tester.pumpAndSettle();

      // Provider name shown in card (and AppBar title)
      expect(find.text('TestProvider'), findsNWidgets(2));
      // Host shown
      expect(find.text('https://api.test.com'), findsOneWidget);

      // No edit button (removed by redesign)
      expect(find.text('编辑'), findsNothing);

      // Model list section visible
      expect(find.text('模型列表'), findsOneWidget);
    });

    testWidgets(
      'editing a model preserves connectivity test content through reload',
      (tester) async {
        SharedPreferences.setMockInitialValues({});

        const connectivityTest = {
          'method': 'tools/list',
          'params': {'cursor': 'saved-cursor', 'limit': 7},
          'metadata': [
            'first',
            {'enabled': true},
          ],
        };
        final entry = _createTestEntry(
          models: [
            ModelConfig(
              id: 'saved-model',
              name: 'Original model',
              modelId: 'original-model-id',
              typeConfig: {
                'context': 8192,
                'connectivityTest': connectivityTest,
                'customSetting': 'keep-existing-update-behavior',
              },
            ),
          ],
        );
        final notifier = _PersistingProviderEntriesNotifier(entry);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              providerEntriesProvider.overrideWith((ref) => notifier),
            ],
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: ProviderConfigDetailPage(entryId: entry.id, configIndex: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Original model'));
        await tester.pumpAndSettle();
        expect(find.byType(LlmModelConfigPage), findsOneWidget);
        await tester.enterText(find.byType(TextField).at(1), 'edited-model-id');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        await _confirmMediaDestinationIfNeeded(tester);
        expect(find.byType(LlmModelConfigPage), findsNothing);

        final prefs = await SharedPreferences.getInstance();
        final persistedEntries = prefs.getString('provider_entries');
        expect(persistedEntries, isNotNull);
        expect(persistedEntries, isNot(contains('test-key-123')));
        final persisted = jsonDecode(persistedEntries!) as List;
        final reloadedEntry = ProviderEntry.fromMap(
          Map<String, dynamic>.from(persisted.single as Map),
        );
        final reloadedModel = reloadedEntry.configs.single.models.single;
        expect(reloadedModel.modelId, 'edited-model-id');
        expect(reloadedModel.typeConfig['connectivityTest'], connectivityTest);
        expect(reloadedModel.typeConfig['customSetting'], isNull);
      },
    );
  });

  group('New config creation', () {
    testWidgets('new ASR config starts with automatic compression', (
      tester,
    ) async {
      await tester.pumpDetailPage(configIndex: -1, entryType: 'asr');
      await tester.pumpAndSettle();

      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      final compressionDropdown = tester
          .widgetList<DropdownButton<String>>(
            find.byType(DropdownButton<String>),
          )
          .where((dropdown) => dropdown.value == 'auto');
      expect(
        compressionDropdown,
        isNotEmpty,
        reason: 'new ASR providers should default to automatic compression',
      );

      final fallbackDropdown = tester
          .widgetList<DropdownButton<String>>(
            find.byType(DropdownButton<String>),
          )
          .where((dropdown) => dropdown.value == 'all');
      expect(
        fallbackDropdown,
        isNotEmpty,
        reason: 'new ASR providers should default to the recommended fallback',
      );
      expect(
        _selectedAsrOptionValues(tester),
        contains('silence'),
        reason:
            'new ASR providers should default to recommended smart chunking',
      );

      await tester.tap(find.text('基本信息'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(3));

      await tester.enterText(find.byType(TextField).at(0), 'NewASRProvider');
      await tester.enterText(
        find.byType(TextField).at(1),
        'https://api.asr.test',
      );
      await tester.enterText(find.byType(TextField).at(2), 'test-key');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      await _confirmMediaDestinationIfNeeded(tester);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProviderConfigDetailPage)),
      );
      final savedConfig = container
          .read(providerEntriesProvider)
          .entries
          .single
          .configs
          .firstWhere((config) => config.providerName == 'NewASRProvider');
      expect(savedConfig.typeConfig['compression'], 'auto');
      expect(savedConfig.typeConfig['fallbackMethod'], 'all');
      expect(savedConfig.typeConfig['chunking'], 'silence');
    });

    testWidgets(
      'legacy ASR defaults survive saving settings',
      (tester) async {
        await tester.pumpDetailPage(
          entryType: 'asr',
          key: '',
          typeConfig: {
            'chunking': 'silence',
            'compression': 'flac',
            'fallbackMethod': 'all',
          },
        );
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ProviderConfigDetailPage)),
        );

        await _openExistingAsrSettings(tester);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        final savedConfig = container
            .read(providerEntriesProvider)
            .entries
            .single
            .configs
            .single;
        expect(savedConfig.typeConfig['chunking'], 'silence');
        expect(savedConfig.typeConfig['compression'], 'flac');
        expect(savedConfig.typeConfig['fallbackMethod'], 'all');
      },
    );

    testWidgets(
      'legacy ASR config defaults to auto and persists after saving and reopening settings',
      (tester) async {
        await tester.pumpDetailPage(entryType: 'asr', key: '');
        await tester.pumpAndSettle();
        final pageContext = tester.element(
          find.byType(ProviderConfigDetailPage),
        );
        final l10n = AppLocalizations.of(pageContext)!;

        await _openExistingAsrSettings(tester);
        await tester.ensureVisible(
          find.text(l10n.mediaProviderAdvancedSettings),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.mediaProviderAdvancedSettings));
        await tester.pumpAndSettle();
        expect(
          _selectedAsrOptionValues(tester),
          containsAll(['silence', 'auto', 'all']),
        );
        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.widgetWithText(FilledButton, l10n.mermaidSaveButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);

        await tester.tap(
          find.widgetWithText(FilledButton, l10n.mermaidSaveButton),
        );
        await tester.pumpAndSettle();
        await _confirmMediaDestinationIfNeeded(tester);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ProviderConfigDetailPage)),
        );
        final savedConfig = container
            .read(providerEntriesProvider)
            .entries
            .single
            .configs
            .single;
        expect(savedConfig.typeConfig['chunking'], 'silence');
        expect(savedConfig.typeConfig['compression'], 'auto');
        expect(savedConfig.typeConfig['fallbackMethod'], 'all');

        await _openExistingAsrSettings(tester);
        await tester.ensureVisible(
          find.text(l10n.mediaProviderAdvancedSettings),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.mediaProviderAdvancedSettings));
        await tester.pumpAndSettle();
        expect(
          _selectedAsrOptionValues(tester),
          containsAll(['silence', 'auto', 'all']),
        );
      },
    );

    testWidgets('explicit ASR choices, including none, stay selected', (
      tester,
    ) async {
      await tester.pumpDetailPage(
        entryType: 'asr',
        key: '',
        typeConfig: {
          'chunking': 'none',
          'compression': 'adpcm',
          'fallbackMethod': 'specific',
        },
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProviderConfigDetailPage)),
      );

      await _openExistingAsrSettings(tester);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final savedConfig =
          container.read(providerEntriesProvider).entries.single.configs.single;
      expect(savedConfig.typeConfig['chunking'], 'none');
      expect(savedConfig.typeConfig['compression'], 'adpcm');
      expect(savedConfig.typeConfig['fallbackMethod'], 'specific');
    });

    testWidgets('opens settings panel auto for new config with 3 TextFields', (
      tester,
    ) async {
      await tester.pumpDetailPage(configIndex: -1);
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('provider_picker_search')), findsOneWidget);
      await _selectCustomProviderSetup(tester);
      expect(find.byType(TextField), findsNWidgets(3));
    });

    testWidgets('new LLM config keeps the selected Anthropic endpoint type', (
      tester,
    ) async {
      await tester.pumpDetailPage(configIndex: -1);
      await tester.pumpAndSettle();
      await _selectCustomProviderSetup(tester);

      final endpointDropdown =
          find.byKey(const ValueKey('provider_setup_endpoint_type'));
      expect(endpointDropdown, findsOneWidget);
      await tester.tap(endpointDropdown);
      await tester.pumpAndSettle();

      final pageContext = tester.element(find.byType(ProviderConfigDetailPage));
      final anthropicLabel =
          AppLocalizations.of(pageContext)!.providerEndpointAnthropic;
      await tester.tap(find.text(anthropicLabel).last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_name')),
        'AnthropicProvider',
      );
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_endpoint')),
        'https://api.anthropic.test',
      );
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_api_key')),
        'test-key',
      );
      await tester.tap(find.byKey(const ValueKey('provider_setup_save')));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProviderConfigDetailPage)),
      );
      final savedConfig = container
          .read(providerEntriesProvider)
          .entries
          .single
          .configs
          .firstWhere((config) => config.providerName == 'AnthropicProvider');
      expect(savedConfig.endpointType, 'anthropic');
    });

    testWidgets(
        'saving a new config stays on the model list page instead of '
        'popping back to the provider list', (tester) async {
      await tester.pumpDetailPage(configIndex: -1);
      await tester.pumpAndSettle();
      await _selectCustomProviderSetup(tester);

      // Custom provider form is open with name, endpoint, and credential.
      expect(find.byType(TextField), findsNWidgets(3));

      // Fill in the required provider info
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_name')),
        'NewProvider',
      );
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_endpoint')),
        'https://api.new.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_api_key')),
        'new-key',
      );

      // Save the new provider
      await tester.tap(find.byKey(const ValueKey('provider_setup_save')));
      await tester.pumpAndSettle();

      // The detail page is NOT popped: still on the model list page of the
      // newly created provider (regression: used to pop back to the list).
      expect(find.byType(ProviderConfigDetailPage), findsOneWidget);
      // New provider name shown (AppBar title + provider card)
      expect(find.text('NewProvider'), findsWidgets);
      // Model list section visible
      expect(find.text('模型列表'), findsOneWidget);

      // The new config was persisted into the entry
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProviderConfigDetailPage)),
      );
      final state = container.read(providerEntriesProvider);
      expect(state.entries.single.configs.first.providerName, 'NewProvider');
      expect(state.entries.single.configs.first.host, 'https://api.new.com');
      expect(state.entries.single.configs.first.key, 'new-key');
    });

    testWidgets(
        'models added after saving a new config are persisted into the '
        'newly created config (not dropped or routed to the old config)', (
      tester,
    ) async {
      // Create and save a new provider, exactly like the save test above
      await tester.pumpDetailPage(configIndex: -1);
      await tester.pumpAndSettle();
      await _selectCustomProviderSetup(tester);

      expect(find.byType(TextField), findsNWidgets(3));
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_name')),
        'NewProvider',
      );
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_endpoint')),
        'https://api.new.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('provider_setup_api_key')),
        'new-key',
      );
      await tester.tap(find.byKey(const ValueKey('provider_setup_save')));
      await tester.pumpAndSettle();

      // Page is now in existing-config mode for the new provider
      expect(find.text('NewProvider'), findsWidgets);

      // Add an LLM model right after the save
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      // LlmModelConfigPage basic fields: [0]=name (optional), [1]=model ID
      // (required), [2]=context length (required)
      await tester.enterText(find.byType(TextField).at(1), 'new-model-id');
      await tester.enterText(find.byType(TextField).at(2), '4096');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      // Back on the detail page; the model is visible (regression: the model
      // would be dropped into _pendingModels, which is no longer displayed
      // once the page flipped to existing-config mode).
      expect(find.byType(ProviderConfigDetailPage), findsOneWidget);
      expect(find.text('new-model-id'), findsWidgets);

      // The model is persisted into configs[0] = the new provider's config
      // (regression: any model CRUD still using widget.configIndex == -1
      // would throw a RangeError or write into the wrong config).
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProviderConfigDetailPage)),
      );
      final state = container.read(providerEntriesProvider);
      final newConfig = state.entries.single.configs.first;
      expect(newConfig.providerName, 'NewProvider');
      expect(newConfig.models.single.modelId, 'new-model-id');

      // LLM entries become drag-sortable only after the mode switch
      expect(find.byType(ReorderableListView), findsOneWidget);
    });
  });

  group('Model config page routing by type', () {
    testWidgets('LLM type renders LlmModelConfigPage when adding model', (
      tester,
    ) async {
      await tester.pumpDetailPage(entryType: 'llm', entryName: 'LLM供应商');
      await tester.pumpAndSettle();

      // Model section visible, tap 添加
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      // Should navigate to LlmModelConfigPage
      expect(find.byType(LlmModelConfigPage), findsOneWidget);
      // SimpleModelConfigPage should not be shown
      expect(find.byType(SimpleModelConfigPage), findsNothing);
    });

    testWidgets('OCR type renders OcrModelConfigPage when adding model', (
      tester,
    ) async {
      await tester.pumpDetailPage(entryType: 'ocr', entryName: 'OCR供应商');
      await tester.pumpAndSettle();

      // Now in display mode - tap 添加
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      // Should navigate to OcrModelConfigPage (not SimpleModelConfigPage)
      expect(find.byType(OcrModelConfigPage), findsOneWidget);
      expect(find.byType(SimpleModelConfigPage), findsNothing);
      expect(find.byType(LlmModelConfigPage), findsNothing);
    });

    testWidgets('ASR type renders AsrModelConfigPage when adding model', (
      tester,
    ) async {
      await tester.pumpDetailPage(entryType: 'asr', entryName: '音频转写供应商');
      await tester.pumpAndSettle();

      // Tap 添加
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      // Should navigate to AsrModelConfigPage (not SimpleModelConfigPage)
      expect(find.byType(AsrModelConfigPage), findsOneWidget);
      expect(find.byType(SimpleModelConfigPage), findsNothing);
      expect(find.byType(LlmModelConfigPage), findsNothing);
    });

    testWidgets('TTS type renders ModelConfigPage when adding model', (
      tester,
    ) async {
      await tester.pumpDetailPage(entryType: 'tts', entryName: 'TTS供应商');
      await tester.pumpAndSettle();

      // Tap 添加
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();

      // Should navigate to ModelConfigPage
      expect(find.byType(ModelConfigPage), findsOneWidget);
      expect(find.byType(SimpleModelConfigPage), findsNothing);
      expect(find.byType(LlmModelConfigPage), findsNothing);
    });
  });

  group('LLM model drag-sort sync with chat order', () {
    testWidgets('llm model list is reorderable and follows the saved order', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'model_order': ['model-2 | TestProvider', 'model-1 | TestProvider'],
      });
      await tester.pumpDetailPage(
        models: [
          ModelConfig(name: 'model-1', modelId: 'id-1'),
          ModelConfig(name: 'model-2', modelId: 'id-2'),
        ],
      );
      await tester.pumpAndSettle();

      // LLM 页面使用可拖动列表
      expect(find.byType(ReorderableListView), findsOneWidget);
      // 显示顺序 = 全局顺序过滤掉其它供应商后的结果
      expect(modelTileTitles(tester), ['model-2', 'model-1']);
    });

    testWidgets('duplicate-name reorder persists the model identity order', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'model_order': [
          'Other | TestProvider',
          'Shared | TestProvider',
          'Shared | TestProvider',
        ],
        'model_order_identities': [
          '["TestProvider","id-c"]',
          '["TestProvider","id-a"]',
          '["TestProvider","id-b"]',
        ],
      });
      await tester.pumpDetailPage(
        models: [
          ModelConfig(name: 'Shared', modelId: 'id-a'),
          ModelConfig(name: 'Other', modelId: 'id-b'),
          ModelConfig(name: 'Shared', modelId: 'id-c'),
        ],
      );
      await tester.pumpAndSettle();

      expect(modelTileTitles(tester), ['Shared', 'Shared', 'Other']);
      expect(modelTileIds(tester), ['id-c', 'id-a', 'id-b']);
      var listView = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      listView.onReorderItem?.call(2, 0);
      await tester.pumpAndSettle();
      listView = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      listView.onReorderItem?.call(1, 2);
      await tester.pumpAndSettle();

      // Duplicate labels cannot describe the saved identity order.
      expect(modelTileTitles(tester), ['Other', 'Shared', 'Shared']);
      expect(modelTileIds(tester), ['id-b', 'id-a', 'id-c']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('model_order'), [
        'Other | TestProvider',
        'Shared | TestProvider',
        'Shared | TestProvider',
      ]);
      final identities = prefs
          .getStringList('model_order_identities')!
          .map((identity) => jsonDecode(identity) as Map<String, dynamic>)
          .toList();
      expect(identities, [
        {'providerConfigId': 'test_config_id', 'modelId': 'id-b'},
        {'providerConfigId': 'test_config_id', 'modelId': 'id-a'},
        {'providerConfigId': 'test_config_id', 'modelId': 'id-c'},
      ]);
    });

    testWidgets('non-llm pages keep the plain non-reorderable model list', (
      tester,
    ) async {
      await tester.pumpDetailPage(
        entryType: 'tts',
        entryName: 'TTS供应商',
        models: [ModelConfig(name: 'voice-1', modelId: 'v1')],
      );
      await tester.pumpAndSettle();

      expect(find.byType(ReorderableListView), findsNothing);
      expect(find.text('voice-1'), findsOneWidget);
    });

    testWidgets('saved stable identity order survives a provider rename', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'model_order_identities': [
          '["config-stable","FormerProvider","model-b"]',
          '["config-stable","FormerProvider","model-a"]',
        ],
      });
      await tester.pumpDetailPage(
        configId: 'config-stable',
        providerName: 'RenamedProvider',
        models: [
          ModelConfig(name: 'Model A', modelId: 'model-a'),
          ModelConfig(name: 'Model B', modelId: 'model-b'),
        ],
      );
      await tester.pumpAndSettle();

      expect(modelTileIds(tester), ['model-b', 'model-a']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('model_order_identities'), [
        '{"providerConfigId":"config-stable","modelId":"model-b"}',
        '{"providerConfigId":"config-stable","modelId":"model-a"}',
      ]);
      expect(
        prefs.getStringList(providerModelIdentityAliasesPreferenceKey),
        [
          '["config-stable","FormerProvider","model-b"]',
          '["config-stable","FormerProvider","model-a"]',
        ],
      );
    });

    testWidgets('legacy model order resolves aliases saved separately', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'model_order_identities': [
          '["FormerProvider","model-b"]',
          '["FormerProvider","model-a"]',
        ],
        providerModelIdentityAliasesPreferenceKey: [
          '["config-stable","FormerProvider","model-b"]',
          '["config-stable","FormerProvider","model-a"]',
        ],
      });
      await tester.pumpDetailPage(
        configId: 'config-stable',
        providerName: 'RenamedProvider',
        models: [
          ModelConfig(name: 'Model A', modelId: 'model-a'),
          ModelConfig(name: 'Model B', modelId: 'model-b'),
        ],
      );
      await tester.pumpAndSettle();

      expect(modelTileIds(tester), ['model-b', 'model-a']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('model_order_identities'), [
        '{"providerConfigId":"config-stable","modelId":"model-b"}',
        '{"providerConfigId":"config-stable","modelId":"model-a"}',
      ]);
    });

    testWidgets('unmatched identities do not override saved name order', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'model_order': [
          'Model B | TestProvider',
          'Model A | TestProvider',
        ],
        'model_order_identities': ['["missing-config","missing-model"]'],
      });
      await tester.pumpDetailPage(
        models: [
          ModelConfig(name: 'Model A', modelId: 'model-a'),
          ModelConfig(name: 'Model B', modelId: 'model-b'),
        ],
      );
      await tester.pumpAndSettle();

      expect(modelTileIds(tester), ['model-b', 'model-a']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('model_order_identities'), [
        '["missing-config","missing-model"]',
      ]);
    });

    testWidgets(
        'dragging a model updates the combined order, keeping other '
        'providers in place', (tester) async {
      SharedPreferences.setMockInitialValues({
        'model_order': [
          'A1 | ProviderA',
          'B1 | ProviderB',
          'A2 | ProviderA',
          'B2 | ProviderB',
        ],
        'model_order_identities': [
          '["ProviderA","a1"]',
          '["ProviderB","b1"]',
          '["ProviderA","a2"]',
          '["ProviderB","b2"]',
        ],
      });
      final entry = ProviderEntry(
        id: 'test_entry_id',
        type: 'llm',
        name: 'LLM供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'ProviderA',
            host: 'https://api.a.com',
            key: 'k',
            models: [
              ModelConfig(name: 'A1', modelId: 'a1'),
              ModelConfig(name: 'A2', modelId: 'a2'),
            ],
          ),
          ProviderConfigItem(
            providerName: 'ProviderB',
            host: 'https://api.b.com',
            key: 'k',
            models: [
              ModelConfig(name: 'B1', modelId: 'b1'),
              ModelConfig(name: 'B2', modelId: 'b2'),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith(
              (ref) => ProviderEntriesNotifierFake(entries: [entry]),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const ProviderConfigDetailPage(
              entryId: 'test_entry_id',
              configIndex: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 显示顺序来自全局顺序：本配置的 A1 在 A2 前面
      expect(modelTileTitles(tester), ['A1', 'A2']);

      // 把 A1 拖到 A2 之后（onReorderItem 的 newIndex 已是移除后的索引：
      // 真实拖拽中框架会传 (0, 1)）
      final listView = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      listView.onReorderItem?.call(0, 1);
      await tester.pumpAndSettle();

      // 页面显示顺序随之更新
      expect(modelTileTitles(tester), ['A2', 'A1']);

      // 全局顺序：本供应商的子序列被替换，其它供应商保持原位
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('model_order'), [
        'A2 | ProviderA',
        'B1 | ProviderB',
        'A1 | ProviderA',
        'B2 | ProviderB',
      ]);
      final identities = prefs
          .getStringList('model_order_identities')!
          .map((identity) => jsonDecode(identity) as Map<String, dynamic>)
          .toList();
      expect(identities.map((identity) => identity['modelId']), [
        'a2',
        'b1',
        'a1',
        'b2',
      ]);
      expect(
        identities.map((identity) => identity['providerConfigId']).toSet(),
        hasLength(2),
      );
    });

    testWidgets('delete after reorder removes the right stored model', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'model_order': ['model-2 | TestProvider', 'model-1 | TestProvider'],
      });
      await tester.pumpDetailPage(
        models: [
          ModelConfig(name: 'model-1', modelId: 'id-1'),
          ModelConfig(name: 'model-2', modelId: 'id-2'),
        ],
      );
      await tester.pumpAndSettle();

      // 显示顺序是 [model-2, model-1]，存储顺序是 [model-1, model-2]
      expect(modelTileTitles(tester), ['model-2', 'model-1']);

      // 删除"显示在第一行"的 model-2 —— 必须删除存储中的 model-2
      // （存储索引 1），而不是按显示索引 0 误删 model-1。
      await tester.tap(find.byIcon(Icons.delete).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      // 若映射错误（删掉 model-1），剩余显示会是 model-2
      expect(modelTileTitles(tester), ['model-1']);
    });
  });
}
