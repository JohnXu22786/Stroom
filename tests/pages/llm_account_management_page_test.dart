import 'package:stroom/services/visible_chat.dart' show visibleSites;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/l10n/app_localizations_en.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/pages/llm_account_management_page.dart';
import 'package:stroom/pages/assistant_selection_page.dart' show rootRouteObserver;
import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/ai_gateway/ai_gateway.dart';
import 'package:stroom/src/ai_gateway/ai_gateway_facade.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/claude_cli_service.dart';
import 'package:stroom/services/google_cli_service.dart';
import 'package:stroom/services/llm_connector_model_catalog.dart';
import 'package:stroom/services/llm_provider_preset_catalog.dart';
import 'package:stroom/services/cloudflare_workers_ai_connector.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/llm_model_group_provider.dart';
import '../fixtures/vertex_service_account.dart';
import 'package:stroom/services/llm_oauth_token_client.dart';
import 'package:stroom/services/llm_routing_service.dart';
import 'package:stroom/services/devin_cli_acp.dart';
import 'package:stroom/services/devin_cli_acp_service.dart';

const _devinCliTestExecutableSha256 =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

Future<void> chooseWebsiteModel(WidgetTester tester, String site, String model) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump(const Duration(milliseconds: 450));
  final picker = find.byKey(ValueKey('${site}_model_picker'));
  await Scrollable.ensureVisible(tester.element(picker), alignment: 0.5);
  await tester.pump(const Duration(milliseconds: 450));
  await tester.tap(picker.hitTestable());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  final item = find.byWidgetPredicate((w) => w is CheckedPopupMenuItem<String> && w.value == model);
  await tester.ensureVisible(item);
  await tester.pump(const Duration(milliseconds: 450));
  await tester.tap(item.hitTestable());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

Future<void> expectInitialCatalog(LlmAccountConnectorService service) async {
  final accounts = await service.listAccounts();
  final groups = await service.listModelGroups();
  final models = accounts.single.models;
  expect(groups.map((g) => g.members.single.upstreamModelId),
      unorderedEquals(models.map((m) => m.upstreamModelId)));
  expect(buildLlmModelGroupProviderConfigs(accounts: accounts, groups: groups),
      hasLength(models.length));
}

void main() {
  final search = find.byKey(const ValueKey('llm_connector_picker_search'));
  final change = find.byKey(const ValueKey('llm_connector_picker_open'));

  String? fieldLabel(TextField field) {
    final label = field.decoration?.label;
    return label is ConstrainedText ? label.data : field.decoration?.labelText;
  }

  Finder saveAction() {
    final submit = find.byKey(const ValueKey('llm_account_submit'));
    return submit.evaluate().isEmpty ? find.text('保存') : submit;
  }

  Future<void> expandDetails(WidgetTester tester) async {
    final details = find.byKey(const ValueKey('llm_account_details'));
    if (find.descendant(of: details, matching: find.byIcon(Icons.expand_more))
        .evaluate().isEmpty) {
      return;
    }
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    await tester.ensureVisible(change);
    await tester.pumpAndSettle();
  }

  Future<void> searchPicker(WidgetTester tester, String query) async {
    if (search.evaluate().isEmpty) {
      await tester.ensureVisible(change);
      await tester.tap(change);
      await tester.pumpAndSettle();
    }
    await tester.enterText(search, query);
    await tester.pumpAndSettle();
  }

  void expectAuth(String value) {
    expect(find.byKey(ValueKey('llm_selected_auth_$value')), findsOneWidget);
  }

  Future<void> openRoutes(WidgetTester tester, String id) async {
    await searchPicker(tester, id);
    final choice = find.byKey(ValueKey('llm_connector_choice_$id'));
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pumpAndSettle();
  }

  Future<void> chooseAuth(WidgetTester tester, String type) async {
    final item = find.byKey(ValueKey('llm_route_$type'));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expectAuth(type);
    await expandDetails(tester);
  }

  Future<void> selectConnector(
    WidgetTester tester,
    String connectorId, [
    String? auth,
  ]) async {
    await openRoutes(tester, connectorId);
    final routes = tester
        .widgetList<PopupMenuItem<String>>(find.byType(CheckedPopupMenuItem<String>))
        .where((item) => item.enabled)
        .map((item) => item.value!)
        .toList();
    if (routes.isNotEmpty) {
      final preferred = switch (connectorId) {
        'gitlab-duo' => 'pat',
        'uncloseai' => 'none',
        'bedrock' => 'aws_credentials',
        _ => 'api_key',
      };
      await chooseAuth(
        tester,
        auth ?? (routes.contains(preferred) ? preferred : routes.first),
      );
    } else if (auth != null) {
      expectAuth(auth);
    }
    await expandDetails(tester);
  }

  Future<void> selectCustom(WidgetTester tester) =>
      selectConnector(tester, 'openai-compatibility', 'api_key');

  Future<void> selectPreset(WidgetTester tester, String id) async {
    if (id.isEmpty) {
      await selectCustom(tester);
      return;
    }
    await searchPicker(tester, id);
    final row = find.byKey(ValueKey('llm_service_preset_$id'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await expandDetails(tester);
  }

  Future<_ConsoleLauncher> openEditor(WidgetTester tester,
      {Brightness brightness = Brightness.light}) async {
    final original = UrlLauncherPlatform.instance;
    addTearDown(() => UrlLauncherPlatform.instance = original);
    final launcher = _ConsoleLauncher();
    UrlLauncherPlatform.instance = launcher;
    SharedPreferences.setMockInitialValues({});
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android, brightness: brightness),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();
    return launcher;
  }

  testWidgets('Perplexity preset uses localized search label', (tester) async {
    await openEditor(tester);
    await tester.enterText(find.byType(TextField).first, 'perplexity');
    await tester.pumpAndSettle();
    expect(find.text('Import · Cookie · Web search · Auto / Sonar'), findsOneWidget);
  });

  final console = find.text('Open official key console');
  Future<void> tapConsole(WidgetTester tester) async {
    await tester.ensureVisible(console);
    await tester.tap(console);
    await tester.pumpAndSettle();
  }

  testWidgets('Poe points sign-in can be cancelled before browser launch', (tester) async {
    if (const String.fromEnvironment('POE_CLIENT_ID') != '') return;
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final launcher = (await openEditor(tester))..supported = true;
    await searchPicker(tester, 'poe');
    await tester.tap(find.byKey(const ValueKey('llm_service_preset_poe')));
    await tester.pumpAndSettle();
    final login = find.byKey(const ValueKey('llm_poe_sign_in'));
    await tester.ensureVisible(login);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(find.text('poe.com/api/clients'), findsOneWidget);
    final clientField = find.byKey(const ValueKey('poe_client_id'));
    final submit = find.widgetWithText(FilledButton, 'Continue');
    await tester.enterText(clientField, '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(clientField, findsOneWidget);
    await tester.enterText(clientField, 'client');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Choose sign-in browser'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(launcher.calls, isEmpty);
    expect(login, findsOneWidget);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpAndSettle();
    await selectCustom(tester);
    expect(login, findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('official key billing notice follows the selected provider in $brightness', (tester) async {
      await openEditor(tester, brightness: brightness);
      final notice = find.byKey(const ValueKey('llm_api_billing_notice'));
      for (final id in ['claude', 'gemini', 'deepseek', 'glm-cn']) {
        await openRoutes(tester, id);
        final key = find.byKey(const ValueKey('llm_route_api_key'));
        if (key.evaluate().isNotEmpty) {
          await tester.tap(key);
          await tester.pumpAndSettle();
        }
        expect(notice, id == 'glm-cn' ? findsNothing : findsOneWidget, reason: id);
      }
    });
  }

  testWidgets('key console respects cancellation and retries failed tabs',
      (tester) async {
    final launcher = (await openEditor(tester))..supported = true;
    await selectPreset(tester, 'openrouter');
    await tapConsole(tester);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(launcher.calls, isEmpty);
    await tapConsole(tester);
    await tester.tap(find.text('Built-in browser'));
    await tester.pumpAndSettle();
    const keys = 'https://openrouter.ai/settings/keys';
    expect(launcher.calls, [
      (keys, PreferredLaunchMode.inAppBrowserView),
      (keys, PreferredLaunchMode.externalApplication),
    ]);
  });

  testWidgets('key console follows region without tab support', (tester) async {
    final launcher = await openEditor(tester);
    await openRoutes(tester, 'glm-cn');
    await tapConsole(tester);
    final region = find.byKey(const ValueKey('llm_account_region'));
    await tester.ensureVisible(region);
    await tester.tap(region);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('api.z.ai').last);
    await tester.pumpAndSettle();
    await tapConsole(tester);
    expect(launcher.calls.map((call) => call.$1), [
      'https://bigmodel.cn/usercenter/proj-mgmt/apikeys',
      'https://z.ai/manage-apikey/apikey-list',
    ]);
  });

  testWidgets('key console disappears for a custom preset address',
      (tester) async {
    await openEditor(tester);
    await selectPreset(tester, 'groq');
    expect(console, findsOneWidget);
    final endpoint = find.byWidgetPredicate((w) =>
        w is TextField && (w.controller?.text.startsWith('https://api.groq.com') ?? false));
    await tester.enterText(endpoint, 'https://api.groq.com.example/v1');
    await tester.pumpAndSettle();
    expect(console, findsNothing);
  });

  testWidgets('key console editor identifies Enterprise OAuth client ID',
      (tester) async {
    await openEditor(tester);
    await selectConnector(tester, 'ghe-copilot');
    expect(tester.widgetList<TextField>(find.byType(TextField)).map(fieldLabel),
        contains('GitHub Enterprise OAuth client ID (optional)'));
  });

  Future<void> checkGatewayForm(
    WidgetTester tester,
    String preset,
    TargetPlatform platform,
  ) async {
    final phone = platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    tester.view.physicalSize = phone ? const Size(360, 740) : const Size(1120, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final paired = pairedGatewayRoutes[preset];
      final modelId = switch (preset) {
        _ when paired != null => '${paired.alias}/chat',
      'claude-gateway' => 'cc/claude-sonnet',
      'gemini-gateway' => 'agy/gemini-pro',
      _ => 'deepseek-web/deepseek-chat',
    };
    final service = _DelayedModelDiscoveryService();
    service.discoveredModels.complete([
      LlmUpstreamModel(id: 'model', upstreamModelId: modelId, displayName: 'Chat',
          capabilities: const {'chat': true, 'streaming': true}),
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: preset != 'gemini-gateway'
          ? ThemeData.dark().copyWith(platform: platform)
          : ThemeData.light().copyWith(platform: platform),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();
    await tester.enterText(search, switch (preset) {
        _ when paired != null => paired.name,
      'claude-gateway' => 'Claude subscription',
      'gemini-gateway' => 'Gemini subscription',
      _ => 'deepseek-web',
    });
    await tester.pump();
    await tester.tap(find.byKey(ValueKey('llm_service_preset_$preset')));
    await tester.pumpAndSettle();
    expect(find.textContaining('gateway key'), findsOneWidget);
    expect(find.textContaining('CORS'), findsNothing);
    await expandDetails(tester);
    expect(find.textContaining('CORS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('llm_account_details')));
    await tester.pumpAndSettle();
    final endpoint = find.byWidgetPredicate((w) =>
        w is TextField && fieldLabel(w) == 'API URL');
    expect(tester.widget<TextField>(endpoint).controller!.text, isEmpty);
    await tester.enterText(endpoint, 'https://gateway.example/v1');
    final key = find.byWidgetPredicate((w) => w is TextField && w.obscureText);
    expect(fieldLabel(tester.widget<TextField>(key)), 'Gateway key');
    await tester.enterText(key, 'test-key');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final saved = (await service.listAccounts()).single;
    expect(saved.models.map((model) => model.upstreamModelId), [modelId]);
    await expectInitialCatalog(service);
    expect(saved.endpointConfig['providerPresetId'], preset);
    expect(saved.endpointConfig['baseUrl'], 'https://gateway.example/v1');
  }

  for (final (preset, platform) in [
    ('omniroute', TargetPlatform.android),
    ('claude-gateway', TargetPlatform.android),
    ('gemini-gateway', TargetPlatform.iOS),
    ('claude-gateway', TargetPlatform.macOS),
    ('gemini-gateway', TargetPlatform.linux),
    ('claude-gateway', TargetPlatform.windows),
    for (final route in pairedGatewayRoutes.keys.indexed)
      (route.$2, const [TargetPlatform.android, TargetPlatform.iOS,
        TargetPlatform.linux, TargetPlatform.macOS, TargetPlatform.windows][route.$1 % 5]),
  ]) {
    testWidgets('OmniRoute $preset setup on $platform',
        (tester) => checkGatewayForm(tester, preset, platform));
  }

  for (final site in ['Conol', 'Notion']) {
  testWidgets('$site refresh removes revoked models and restores text capabilities', (tester) async {
    final service = _DelayedModelDiscoveryService();
    await service.saveAccount(
      LlmAccount(
        id: 'gateway',
        connectorType: 'openai-compatibility',
        authType: 'cookie',
        displayName: 'Gateway account',
        endpointConfig: {
          'baseUrl': site == 'Notion' ? 'https://app.notion.com/api/v3' : 'https://conol.ai/api',
        },
        models: const [
          LlmUpstreamModel(id: 'revoked', upstreamModelId: 'claude-old', displayName: 'Old'),
          LlmUpstreamModel(id: 'kept', upstreamModelId: 'claude-sonnet', displayName: 'Custom',
              capabilities: {'chat': false, 'streaming': false}),
        ],
      ),
      secret: site == 'Notion' ? 'token_v2=mock; space_id=00000000-0000-4000-8000-000000000001; notion_user_id=00000000-0000-4000-8000-000000000002' : 'sid=mock',
    );
    service.discoveredModels.complete(const [
      LlmUpstreamModel(id: 'new', upstreamModelId: 'claude-sonnet', displayName: 'Sonnet',
          capabilities: {'chat': true, 'streaming': true}),
      LlmUpstreamModel(id: 'fresh', upstreamModelId: 'claude-new', displayName: 'Fresh',
          capabilities: {'chat': true, 'streaming': true}),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Gateway account');
    final refresh = find.text('刷新目录').first;
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    final models = (await service.listAccounts()).single.models;
    expect(models.map((m) => m.id), unorderedEquals(['kept', 'fresh']));
    final model = models.firstWhere((m) => m.id == 'kept');
    final group = (await service.listModelGroups()).single;
    expect(group.members.single.upstreamModelId, 'claude-new');
    expect(model.id, 'kept');
    expect(model.displayName, 'Custom');    expect(model.capabilities['chat'], isTrue);
    expect(model.capabilities['streaming'], isTrue);
  });
  }

  testWidgets('OmniRoute refresh drops revoked models and updates owner', (tester) async {
    final service = _DelayedModelDiscoveryService();
    await service.saveAccount(
      LlmAccount(
        id: 'gateway',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Gateway account',
        endpointConfig: const {
          'providerPresetId': 'claude-gateway',
          'baseUrl': 'https://gateway.example/v1',
        },
        models: const [
          LlmUpstreamModel(id: 'revoked', upstreamModelId: 'claude-old', displayName: 'Old'),
          LlmUpstreamModel(id: 'kept', upstreamModelId: 'claude-sonnet', displayName: 'Custom',
              config: {'extensions': {'owned_by': 'claude'}}),
        ],
      ),
      secret: 'test-key',
    );
    service.discoveredModels.complete(const [
      LlmUpstreamModel(id: 'new', upstreamModelId: 'claude-sonnet', displayName: 'Sonnet',
          config: {'extensions': {'owned_by': 'anthropic'}}),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Gateway account');
    final refresh = find.text('刷新目录').first;
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    final model = (await service.listAccounts()).single.models.single;
    expect(model.id, 'kept');
    expect(model.displayName, 'Custom');
    expect(model.config['extensions']['owned_by'], 'anthropic');
    await tester.ensureVisible(find.text('编辑账号').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑账号').first);
    await tester.pumpAndSettle();
    final catalog = find.byWidgetPredicate((w) => w is TextField && w.minLines == 3);
    final field = tester.widget<TextField>(catalog);
    expect(field.readOnly, isTrue);
    // Even a stale controller value cannot replace a discovered model.
    field.controller!.text = 'claude-unlisted';
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect((await service.listAccounts()).single.models.single.upstreamModelId, 'claude-sonnet');
  });

  final cookieField = find.byWidgetPredicate(
    (w) => w is TextField && w.obscureText && fieldLabel(w) == 'Cookie',
  );

  testWidgets('saving a rejected website session offers reauthorization', (tester) async {
    final prefs = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: prefs, credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(LlmAccount(
      id: 'retry', displayName: 'Retry Conol', connectorType: 'openai-compatibility',
      authType: 'cookie', endpointConfig: const {'baseUrl': 'https://conol.ai/api'},
      models: const [LlmUpstreamModel(id: 'kept', upstreamModelId: 'mock', displayName: 'Mock')],
    ), secret: 'sid=mock');
    prefs.values.updateAll((_, data) => data.replaceAll('"ready"', '"needsAttention"'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'), supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Retry Conol');
    await tester.ensureVisible(find.text('Reauthorize'));
    await tester.tap(find.text('Reauthorize'));
    await tester.pumpAndSettle();
    await tester.enterText(cookieField, 'sid=mock');
    await tester.ensureVisible(saveAction());
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    expect((await service.listAccounts()).single.status, LlmAccountStatus.needsAttention);
    final retry = find.byType(SnackBar);
    await tester.tap(find.descendant(of: retry, matching: find.text('Reauthorize')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('llm_website_login')), findsOneWidget);
  });

  Future<void> openCookie(
    WidgetTester tester,
    LlmAccountConnectorService service,
  ) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'openai-compatibility', 'cookie');
  }

  for (final dark in [false, true]) {
  for (final site in ['Conol', 'HuggingChat', 'Yuanbao', 'Notrack', 'InnerAI', 'T3', 'v0', 'Perplexity', 'Grok', 'Dola', 'Notion', 'Poe', 'HyperAgent', 'Blackbox', 'Arena', 'Claude Web', 'Gemini Web', 'Meta AI Web']) {
    final poe = site == 'Poe';
    final notion = site == 'Notion';
    const notionSecret = 'token_v2=mock; space_id=00000000-0000-4000-8000-000000000001; notion_user_id=00000000-0000-4000-8000-000000000002';
    final dola = site == 'Dola';
    const dolaSecret = 'sessionid=mock; ttwid=mock; s_v_web_id=mock; device_id=123';
    final grok = site == 'Grok';
    final search = site == 'Perplexity';
    final inner = site == 'InnerAI';
    final v0 = site == 'v0';
    final t3 = site == 'T3' || v0;
    final notrack = site == 'Notrack';
    final yuanbao = site == 'Yuanbao';
    final hugging = site == 'HuggingChat';
    testWidgets('$site preset saves a Cookie dark=$dark', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(), credentialStore: store,
        dio: Dio()..httpClientAdapter = _FunctionalAdapter((request) async {
          final data = switch (request.uri.toString()) {
            'https://conol.ai/api/agent-servers' => [{'models':['model']}],
            'https://huggingface.co/chat/api/v2/models' => {'json':[{'id':'model','displayName':'Demo'}]},
            'https://platformapi.innerai.com/api/v1/users/profile' => {'email':'user@example.invalid'},
            'https://platformapi.innerai.com/api/v1/ai_models' => [
              {'id':'demo','llm_model':'model','enable':true,'visible':true,'ai_model_categories':[{'name':'text'}]},
            ],
            _ => throw StateError('Unexpected catalog request'),
          };
          return ResponseBody.fromString(jsonEncode(data), 200,
              headers: const {'content-type':['application/json']});
        }),
      );
      await tester.pumpWidget(MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      const modelQueries = {
        'Grok': 'expert',
        'Dola': 'dola-deep-think',
        'Perplexity': 'pplx-sonar',
        'HyperAgent': 'hyperagent',
        'Blackbox': 'blackbox-default',
        'Poe': 'poe-default',
        'Notrack': 'notrack-c',
      };
      final query = dark ? modelQueries[site] : null;
      await tester.enterText(find.byType(TextField).first, query ?? site.toLowerCase());
      if (grok || v0 || poe) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.ensureVisible(find.byKey(ValueKey('llm_${site.toLowerCase()}_cookie')));
      } else {
        await tester.pumpAndSettle();
      }
      if (search) expect(find.text('导入 · Cookie · 联网搜索 · Auto / Sonar'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey(site == 'Meta AI Web' ? 'llm_muse_web_cookie' : site == 'Gemini Web' ? 'llm_gemini_web_cookie' : site == 'Claude Web' ? 'llm_claude_web_cookie' : 'llm_${site.toLowerCase()}_cookie')));
      if (grok || v0 || poe) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(cookieField, findsOneWidget);
      } else {
        await tester.pumpAndSettle();
      }
      if (!dola) {
        expect(find.byKey(const ValueKey('llm_website_login')), findsOneWidget);
        if (site == 'Gemini Web') {
          final login = find.byKey(const ValueKey('llm_website_login'));
          final strings = AppLocalizations.of(tester.element(login))!;
          expect(find.text(strings.llmWebsiteImportGuide), findsOneWidget);
          expect(find.text(strings.llmGeminiCookieScope), findsOneWidget);
          expect(find.text(strings.llmAccountGuideCookie), findsNothing);
          expect(find.text(strings.llmWebsiteImported), findsNothing);
          await tester.ensureVisible(login);
          await tester.tap(login);
          await tester.pumpAndSettle();
          expect(find.text('Built-in browser'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(cookieField, findsOneWidget);
          expect(await service.listAccounts(), isEmpty);
        }
      }
      if (notion) {
        expect(find.textContaining('Notion workspace'), findsOneWidget);
      }
      if (site == 'Claude Web') {
        await tester.enterText(find.byKey(const ValueKey('llm_claude_web_models')), 'claude-test');
      }
      if (site == 'Arena') {
        await tester.enterText(find.byKey(const ValueKey('llm_arena_models')), '11111111-2222-4333-8444-555555555555');
      }
      await tester.enterText(cookieField, site == 'Meta AI Web' ? 'ecto_1_sess=mock; Authorization=grant' : site == 'Gemini Web' ? '__Secure-1PSID=mock' : site == 'Claude Web' ? 'sessionKey=mock; lastActiveOrg=11111111-2222-4333-8444-555555555555' : site == 'Arena' ? 'arena-auth-prod-v1=session' : site == 'Blackbox' ? 'next-auth.session-token=mock; validated=test' : poe ? 'p-b=mock' : notion ? notionSecret : dola ? dolaSecret : grok ? 'sso=mock' : search ? '__Secure-next-auth.session-token=mock' : inner ? 'token=mock' : 'sid=mock');
      if (t3) {
        final field = find.byKey(ValueKey(v0 ? 'llm_v0_models' : 'llm_t3_models'));
        await tester.tap(saveAction());
        await tester.pump(const Duration(milliseconds: 350));
        expect(store.values,isEmpty);
        await tester.enterText(field, 'mock-model\n  mock-model  \n');
        {
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pump(const Duration(milliseconds: 400));
          final picker = find.byKey(ValueKey(v0 ? 'v0_model_picker' : 't3_model_picker'));
          await Scrollable.ensureVisible(tester.element(picker), alignment: 0.5);
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(picker.hitTestable());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          if (v0) {
            expect(find.byType(CheckedPopupMenuItem<String>), findsNWidgets(3));
            expect(find.text('venice-uncensored'), findsNothing);
          }
          final item = find.widgetWithText(CheckedPopupMenuItem<String>, v0 ? 'v0-1.5-md' : 'kimi-k2');
          await tester.ensureVisible(item);
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(item.hitTestable());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
        }
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 350));
      }
      if (yuanbao) {
        final field = find.byKey(const ValueKey('llm_yuanbao_models'));
        expect(tester.widget<TextField>(field).controller!.text, 'hunyuan');
        await tester.enterText(field, '');
        await tester.tap(saveAction());
        await tester.pump(const Duration(milliseconds: 350));
        expect(store.values, isEmpty);
        await tester.enterText(field, 'unknown');
        await tester.tap(saveAction());
        await tester.pump(const Duration(milliseconds: 350));
        expect(store.values, isEmpty);
        expect(find.textContaining('deepseek-r1-search'), findsOneWidget);
        await tester.enterText(field, 'hunyuan,chat');
        final picker = find.byKey(const ValueKey('yuanbao_model_picker'));
        Future<void> toggle() async {
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pump(const Duration(milliseconds: 450));
          await Scrollable.ensureVisible(tester.element(picker), alignment: 0.5);
          await tester.pump(const Duration(milliseconds: 450));
          await tester.tap(picker.hitTestable());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          final choice = find.widgetWithText(CheckedPopupMenuItem<String>, 'deepseek-r1');
          await tester.ensureVisible(choice);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          await tester.tap(choice);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
        }
        await toggle();
        expect(tester.widget<TextField>(field).controller!.text, 'hunyuan,chat\ndeepseek-r1');
        await toggle();
        expect(tester.widget<TextField>(field).controller!.text, 'hunyuan,chat');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.tap(saveAction());
      await tester.pumpAndSettle();
      final saved = (await service.listAccounts()).single;
      expect(saved.models, isNotEmpty);
      await expectInitialCatalog(service);
      for (final model in saved.models) {
        expect(model.capabilities['chat'], isTrue, reason: site);
        expect(model.capabilities['streaming'], isTrue, reason: site);
      }
      if (site == 'Arena') expect(saved.models.single.upstreamModelId,'11111111-2222-4333-8444-555555555555');
      expect(saved.endpointConfig['baseUrl'], site == 'Meta AI Web' ? 'https://gateway.meta.ai' : site == 'Gemini Web' ? 'https://gemini.google.com' : site == 'Claude Web' ? 'https://claude.ai/api' : site == 'Arena' ? 'https://arena.ai/nextjs-api' : site == 'Blackbox' ? 'https://app.blackbox.ai/api' : site == 'HyperAgent' ? 'https://hyperagent.com/api' : poe ? 'https://www.poe.com/api' : notion ? 'https://app.notion.com/api/v3' : dola ? 'https://www.dola.com/chat' : grok ? 'https://grok.com/rest/app-chat' : search ? 'https://www.perplexity.ai/rest' : inner ? 'https://platformapi.innerai.com/api/v1' : v0 ? 'https://v0.dev/api' : t3 ? 'https://t3.chat/api' : notrack ? 'https://notrack.ai/api' : yuanbao ? 'https://yuanbao.tencent.com/api' : hugging ? 'https://huggingface.co/chat' : 'https://conol.ai/api');
      if (notion) expect(saved.models.single.displayName, 'Notion AI');
      if (dola) expect(saved.models.map((m)=>m.upstreamModelId),['dola-speed','dola-deep-think']);
      if (grok) expect(saved.models.map((m)=>m.upstreamModelId),['fast','expert','heavy']);
      if (search) expect(saved.models.map((m)=>m.upstreamModelId),['pplx-auto','pplx-sonar']);
      if (t3) expect(saved.models.map((m) => m.upstreamModelId), ['mock-model', v0 ? 'v0-1.5-md' : 'kimi-k2']);
      if (site == 'HyperAgent') expect(saved.models.map((m) => m.upstreamModelId), ['sonnet-latest','opus-latest','fable-latest']);
      if (notrack) expect(saved.models.single.upstreamModelId,'notrack-c');
      if (yuanbao) expect(saved.models.single.upstreamModelId,'hunyuan');
      expect(saved.authType, 'cookie');
      expect(store.values[saved.credentialRef], site == 'Meta AI Web' ? 'ecto_1_sess=mock; Authorization=grant' : site == 'Gemini Web' ? '__Secure-1PSID=mock' : site == 'Claude Web' ? 'sessionKey=mock; lastActiveOrg=11111111-2222-4333-8444-555555555555' : site == 'Arena' ? 'arena-auth-prod-v1=session' : site == 'Blackbox' ? 'next-auth.session-token=mock; validated=test' : poe ? 'p-b=mock' : notion ? notionSecret : dola ? dolaSecret : grok ? 'sso=mock' : search ? '__Secure-next-auth.session-token=mock' : inner ? 'token=mock' : 'sid=mock');
    });
  }

    for (final id in visibleSites.keys)
    testWidgets('$id foreground picker dark=$dark', (tester) async {
      final site = visibleSites[id]!;
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(), credentialStore: store,
      );
      await tester.pumpWidget(MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, site.toLowerCase());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final choice=find.byKey(ValueKey('llm_connector_choice_$id'));
      expect(choice, findsNothing);
      expect(await service.listAccounts(), isEmpty);
    });
    for (final site in ['Microsoft 365 Copilot Web', 'Syntx', 'TwinMind', 'Microsoft Copilot Web', 'ChatPlayground', 'PromptQL', 'Adapta', 'UC', 'Venice Web', 'Kimi Web', 'DeepSeek Web']) {
    for (final offline in [false, if (site == 'Syntx') true])
    testWidgets('$site stores a session token dark=$dark offline=$offline', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final synced = <int>[];
      final store = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(), credentialStore: store,
        dio: Dio()..httpClientAdapter = _FunctionalAdapter((request) async {
          if (offline) return ResponseBody.fromString('unavailable', 503);
          final payload = switch (request.uri.host) {
            'api.syntx.ai' => [{'id':'model','ai_name':'text'}],
            'api.twinmind.com' => {'default_model': {'id':'model'}},
            'app.chatplayground.ai' => [{'botId':'bot','group':'chat','modelName':'model','endpoint':'azure'}],
            'data.prompt.ql.app' => {'data': {'llm_config':[{'id':'config','model_reference':'model','display_label':'Demo'}]}},
            _ => throw StateError('Unexpected catalog host'),
          };
          return ResponseBody.fromString(jsonEncode(payload), 200,
              headers: const {'content-type':['application/json']});
        }),
      );
      await tester.pumpWidget(MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: _testGateway(service),
          onAccountSaved: (account) async { synced.add(account.models.length); },
          onConfigurationChanged: () async { synced.add(-1); }),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, site.toLowerCase());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final id = site == 'Microsoft 365 Copilot Web' ? 'copilot-m365-web' : site == 'DeepSeek Web' ? 'deepseek-web' : site == 'Kimi Web' ? 'kimi-web' : site == 'Venice Web' ? 'venice-web' : site == 'Adapta' ? 'adapta-web' : site == 'Microsoft Copilot Web' ? 'copilot-web' : site.toLowerCase();
      await tester.tap(find.byKey(ValueKey('llm_connector_choice_$id')));
      await tester.pumpAndSettle();
      final secret = id=='copilot-m365-web'?'mock.eyJvaWQiOiIxMTExMTExMS0yMjIyLTQzMzMtODQ0NC01NTU1NTU1NTU1NTUiLCJ0aWQiOiIxMTExMTExMS0yMjIyLTQzMzMtODQ0NC01NTU1NTU1NTU1NTUiLCJhdWQiOiJodHRwczovL3N1YnN0cmF0ZS5vZmZpY2UuY29tIiwiZXhwIjo0MTAyNDQ0ODAwLCJzY3AiOiJNMzY1Q2hhdC5SZWFkIHN5ZG5leS5yZWFkd3JpdGUifQ.mock':id=='promptql'?'mock.eyJpc3MiOiJlbnJpY2gtdG9rZW4iLCJleHAiOjQxMDI0NDQ4MDAsImh0dHBzOi8vcHJvbXB0cWwuaGFzdXJhLmlvIjp7IngtaGFzdXJhLXByb2plY3QtaWQiOiJwcm9qZWN0In19.mock':id=='venice-web'?'mock.eyJzdWIiOiJ1c2VyX21vY2siLCJleHAiOjQxMDI0NDQ4MDB9.mock':id=='uc'?'mock.eyJ1aWQiOiIwMDAwMDAwMC0wMDAwLTQwMDAtODAwMC0wMDAwMDAwMDAwMDEiLCJleHAiOjQxMDI0NDQ4MDB9.mock':'mock';
      final input = id == 'deepseek-web' && dark
          ? ' { "value": "mock", "metadata": "ignored" } '
          : secret;
      await tester.enterText(find.byWidgetPredicate((w) => w is TextField && w.obscureText), input);
      if (id == 'kimi-web' || id == 'venice-web') {
        final picker = find.byKey(ValueKey(id == 'kimi-web' ? 'kimi_model_picker' : 'venice_model_picker'));
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(picker), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(picker);
        await tester.pumpAndSettle();
        if (id == 'venice-web') {
          expect(find.byType(CheckedPopupMenuItem<String>), findsNWidgets(5));
          expect(find.text('v0-1.5-lg'), findsNothing);
        }
        await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, id == 'kimi-web' ? 'k3' : 'qwen3-4b'));
        await tester.pumpAndSettle();
      }
      if (id == 'uc') await chooseWebsiteModel(tester, 'uc', 'deepseek-r1');
      await tester.tap(saveAction());
      await tester.pumpAndSettle();
      final saved = (await service.listAccounts()).single;
      if (id == 'copilot-m365-web') expect(saved.models.single.upstreamModelId, 'm365-web-chat');
      if (id == 'deepseek-web') expect(saved.models.map((m) => m.upstreamModelId), ['standard','expert']);
      if (id == 'kimi-web') expect(saved.models.single.upstreamModelId, 'k3');
      expect(saved.connectorType, id);
      expect(saved.authType, 'session_token');
      expect(saved.models, offline ? isEmpty : isNotEmpty);
      expect(synced, [saved.models.length, -1]);
      await expectInitialCatalog(service);
      for (final model in saved.models) {
        expect(model.capabilities['chat'], isTrue, reason: id);
        expect(model.capabilities['streaming'], isTrue, reason: id);
      }
      expect(store.values[saved.credentialRef], secret);
      if (id == 'uc') expect(saved.models.single.upstreamModelId, 'deepseek-r1');
      if (id == 'venice-web') expect(saved.models.single.upstreamModelId, 'qwen3-4b');
    });
    }

    testWidgets('ZenMux Studio preset saves a Cookie dark=$dark', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(), credentialStore: store,
      );
      await tester.pumpWidget(MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'zenmux studio');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('llm_zenmux_studio')));
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding(bottom: 240 * tester.view.devicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final models = find.byKey(const ValueKey('llm_zenmux_models'));
      await tester.ensureVisible(models);
      await tester.enterText(models, 'studio-model');
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.widget<TextField>(models).controller!.text, 'studio-model');
      expect(tester.getCenter(models).dy, lessThan(500));
      FocusManager.instance.primaryFocus?.unfocus();
      tester.view.resetViewInsets();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await chooseWebsiteModel(tester, 'studio', 'kuaishou/kat-coder-pro-v1-free');
      await tester.enterText(cookieField, 'sid=mock');
      await tester.tap(saveAction());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(await service.listAccounts(), isEmpty);
      await tester.enterText(cookieField, 'sid=mock; ctoken=fixture');
      await tester.tap(saveAction());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final saved = (await service.listAccounts()).single;
      expect(saved.authType, 'cookie');
      expect(saved.endpointConfig['baseUrl'], 'https://zenmux.ai/api/anthropic/v1');
      expect(saved.endpointConfig['apiProtocol'], 'anthropic.messages');
      expect(saved.models.map((m) => m.upstreamModelId), ['studio-model', 'kuaishou/kat-coder-pro-v1-free']);
      expect(saved.models.map((m) => m.capabilities['chat']), everyElement(isTrue));
      expect(store.values[saved.credentialRef], 'sid=mock; ctoken=fixture');
    });
  }

  testWidgets('Cookie rejects unsafe destinations and clears on preset change',
      (tester) async {
    final store = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: store,
    );
    await openCookie(tester, service);
    for (final url in [
      'http://example.test/v1',
      'https://example.test/v1?q=x',
      'https://user@example.test/v1',
    ]) {
      await tester.enterText(find.byType(TextField).at(1), url);
      await tester.enterText(cookieField, 'sid=sample');
      await tester.tap(saveAction());
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField).at(1))
          .decoration!.errorText, contains('HTTPS'));
      expect(store.values, isEmpty);
    }
    await selectPreset(tester, 'openrouter');
    expectAuth('api_key');
    expect(cookieField, findsNothing);
    expect(tester.widget<TextField>(find.byWidgetPredicate(
      (w) => w is TextField && w.obscureText,
    )).controller!.text, isEmpty);
  });

  testWidgets('Cookie saves securely and stays blank on same-origin edit',
      (tester) async {
    final store = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: store,
    );
    await openCookie(tester, service);
    await tester.enterText(find.byType(TextField).first, 'Cookie test');
    await tester.enterText(find.byType(TextField).at(1), 'https://api.test/v1');
    await tester.enterText(cookieField, 'sid=sample');
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    final saved = (await service.listAccounts()).single;
    expect(saved.authType, 'cookie');
    expect(store.values[saved.credentialRef], 'sid=sample');
    expect(jsonEncode(saved.toMap()), isNot(contains('sid=sample')));
    await _openManagementDetail(tester, 'Cookie test');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(cookieField).controller!.text, isEmpty);
    await tester.enterText(find.byType(TextField).at(1), 'https://api.test:8443/v2');
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect((await service.listAccounts()).single.endpointConfig['baseUrl'],
        'https://api.test/v1');
    expect(tester.widget<TextField>(cookieField).focusNode!.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField).at(1), 'https://api.test/v2');
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final edited = (await service.listAccounts()).single;
    expect(edited.endpointConfig['baseUrl'], 'https://api.test/v2');
    expect(edited.credentialRef, saved.credentialRef);
    expect(store.values[edited.credentialRef], 'sid=sample');
  });

  Future<void> showDevinExternalGuide(
    WidgetTester tester,
    LlmAccountConnectorService service,
    _RecordingOAuthAuthorization authorization,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final gateway = _testGateway(service, oauthAuthorization: authorization);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [rootRouteObserver],
        home: LlmAccountManagementPage(gateway: gateway),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'devin', 'oauth');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Devin OAuth account');
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    await tester.tap(find.text('System browser'));
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  test('en_US account labels preserve regional and inherited translations', () {
    expect(
      AppLocalizationsEnUs().llmAccountUiCrossAccount,
      'Cross-account rollback range',
    );
    expect(
      AppLocalizationsEn().llmAccountUiNoCertification,
      'No authentication',
    );
    expect(AppLocalizationsEn().llmAccountUiReadyText, 'Ready');
    expect(
      AppLocalizationsEn().llmAccountUiCrossAccount,
      'Cross-account fallback scope',
    );
    expect(
      AppLocalizationsEn().llmAccountUiMacOSDenied,
      'If macOS denies a keychain request, that entry is skipped.',
    );
    expect(
      AppLocalizationsEnUs().llmAccountUiMacOSDenied,
      'If macOS denies a keychain request, that entry is skipped.',
    );
  });

  test('local CLI routes are available only on desktop', () {
    for (final platform in [
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ]) {
      expect(localCliRouteAvailable(isWeb: false, platform: platform), isTrue);
    }
    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.fuchsia,
    ]) {
      expect(localCliRouteAvailable(isWeb: false, platform: platform), isFalse);
    }
    expect(
      localCliRouteAvailable(isWeb: true, platform: TargetPlatform.linux),
      isFalse,
    );
  });

  testWidgets('More keeps global search and compatible shortcuts usable',
      (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('llm_connector_more'));
    await tester.scrollUntilVisible(
      more,
      400,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('llm_service_preset_agentrouter')),
        findsOneWidget);
    for (final route in [
      ('openrouter', 'api_key', 'https://openrouter.ai/api/v1'),
      ('lmstudio', 'none', 'http://localhost:1234/v1/chat/completions'),
    ]) {
      await selectPreset(tester, route.$1);
      expectAuth(route.$2);
      expect(find.text(route.$3), findsOneWidget);
      if (route.$2 == 'api_key') {
        expect(find.byKey(const ValueKey('llm_openrouter_login')), findsOneWidget);
        final credential = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.obscureText,
        );
        await tester.enterText(credential, 'draft-key');
        await selectPreset(tester, route.$1);
        expect(tester.widget<TextField>(credential).controller!.text, 'draft-key');
      }
      await selectCustom(tester);
      expect(find.text(route.$3), findsNothing);
      expect(find.byKey(const ValueKey('llm_openrouter_login')), findsNothing);
    }
    const url = 'https://openrouter.ai/api/v1/chat/completions';
    await selectConnector(tester, 'openai-compatibility', 'none');
    await tester.enterText(find.byType(TextField).at(1), url);
    await selectConnector(tester, 'openai-compatibility', 'none');
    expect(find.text(url), findsOneWidget);
    await selectPreset(tester, 'openrouter');
    expectAuth('api_key');
  });

  testWidgets('phone picker keeps the draft when Change is cancelled', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Add account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(search, findsOneWidget);
    expect(tester.getSize(find.byType(Dialog)), const Size(320, 640));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(search, 'groq');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('llm_service_preset_groq')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await expandDetails(tester);
    await tester.enterText(find.byType(TextField).first, 'Personal');
    await tester.tap(change);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Groq'), findsOneWidget);
    const customUrl = 'https://example.test/custom';
    await tester.enterText(find.byType(TextField).at(1), customUrl);
    await Navigator.of(tester.element(change)).maybePop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(search, findsOneWidget);
    await tester.enterText(search, 'groq');
    await tester.pump();
    final groq = find.byKey(const ValueKey('llm_service_preset_groq'));
    await tester.tap(groq);
    await tester.pump();
    expect(find.text(customUrl), findsOneWidget);
    await Navigator.of(tester.element(change)).maybePop();
    await tester.pump();
    await Navigator.of(tester.element(search)).maybePop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(customUrl), findsOneWidget);
    addTearDown(tester.view.resetPadding);
    tester.view.resetViewInsets();
    tester.view.physicalSize = const Size(640, 320);
    tester.view.padding = const FakeViewPadding(left: 60);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(change).dx, greaterThanOrEqualTo(60));
    expect(find.text(customUrl), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local CLI picker respects platform and gives route guidance', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Add account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'mobile',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final mobileCodexChoice = find.byKey(
      const ValueKey('llm_connector_choice_codex-app-server'),
    );
    final mobileQoderChoice = find.byKey(
      const ValueKey('llm_connector_choice_qoder'),
    );
    final mobileResults = find.descendant(
      of: find.byKey(const ValueKey('mobile')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      mobileCodexChoice,
      120,
      scrollable: mobileResults,
    );
    expect(mobileCodexChoice, findsOneWidget);
    await tester.scrollUntilVisible(
      mobileQoderChoice,
      120,
      scrollable: mobileResults,
    );
    expect(mobileQoderChoice, findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'codex app server',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final codexChoice = find.byKey(
      const ValueKey('llm_connector_choice_codex-app-server'),
    );
    expect(find.textContaining('not available on web or mobile'), findsWidgets);
    await tester.tap(codexChoice);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('llm_connector_alternative_codex-app-server')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectAuth('oauth');

    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(search, 'custom endpoint');
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('llm_connector_choice_openai-compatibility')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('llm_route_none')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectAuth('none');
    await tester.tap(change);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    for (final providerId in ['zcode-cli', 'devin-cli-agentic', 'auggie']) {
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        providerId,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final choice = find.byKey(ValueKey('llm_connector_choice_$providerId'));
      expect(tester.widget<ListTile>(choice).onTap, isNull);
      expect(
        find.byKey(ValueKey('llm_connector_alternative_$providerId')),
        findsOneWidget,
      );
    }
    await tester.tap(
      find.byKey(const ValueKey('llm_connector_alternative_auggie')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectAuth('api_key');
    expect(
      find.byWidgetPredicate((w) => w is TextField && w.obscureText),
      findsOneWidget,
    );
    await tester.tap(change);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Qoder',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final qoderRouteFinder = find.byKey(
      const ValueKey('llm_connector_routes_qoder'),
    );
    final qoderRouteButton = tester.widget<PopupMenuButton<String>>(
      qoderRouteFinder,
    );
    final qoderItems = qoderRouteButton.itemBuilder(
      tester.element(qoderRouteFinder),
    );
    final qoderPat = qoderItems.whereType<PopupMenuItem<String>>().firstWhere(
      (item) => item.value == 'pat',
    );
    expect(qoderPat.enabled, isFalse);
    expect(find.textContaining('not available on web or mobile'), findsWidgets);
    await tester.tap(
      find.byKey(const ValueKey('llm_connector_alternative_qoder')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectAuth('oauth');
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'GitLab Duo',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.byKey(const ValueKey('llm_connector_choice_gitlab-duo')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await chooseAuth(tester, 'pat');
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Qoder',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('llm_connector_choice_qoder')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await chooseAuth(tester, 'api_key');
    expect(find.textContaining('not available on web or mobile'), findsNothing);
    await tester.tap(find.text('Cancel').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(
          gateway: _testGateway(
            LlmAccountConnectorService(
              preferences: _MemoryPreferences(),
              credentialStore: _MemoryCredentialStore(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Add account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'codex app server',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'not available on web or mobile',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey('llm_connector_choice_codex-app-server')),
      findsNothing,
    );
    expect(find.text('No providers match your search.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'codex app server',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final desktopCodexChoice = find.byKey(
      const ValueKey('llm_connector_choice_codex-app-server'),
    );
    expect(find.textContaining('not available on web or mobile'), findsNothing);
    await tester.tap(desktopCodexChoice);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await expandDetails(tester);
    expect(
      find.byKey(const ValueKey('local_cli_guide_step_1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('local_cli_guide_step_2')),
      findsOneWidget,
    );
    expect(find.textContaining('Expected:'), findsWidgets);
    expect(find.textContaining('If it fails:'), findsWidgets);
  });

  testWidgets('connector browser makes DeepSeek and Kimi easy to find', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        theme: ThemeData(brightness: Brightness.dark),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'api_key',
    );
    await tester.pumpAndSettle();
    final firstVendors = ['oneminai', 'aihorde', 'aistudio'];
    final firstVendorOffsets = <double>[];
    final results = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final id in firstVendors) {
      final choice = find.byKey(ValueKey('llm_connector_choice_$id'));
      await tester.scrollUntilVisible(choice, 300, scrollable: results);
      final scroll = tester.state<ScrollableState>(results);
      firstVendorOffsets.add(
        tester.getTopLeft(choice).dy + scroll.position.pixels,
      );
    }
    expect(
      firstVendorOffsets,
      orderedEquals(firstVendorOffsets.toList()..sort()),
    );
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'claude',
    );
    await tester.pumpAndSettle();
    final anthropicMark = tester.widget<SvgPicture>(
      find.byKey(const ValueKey('llm_connector_brand_mark_claude_white')),
    );
    expect(anthropicMark.width, closeTo(21.6, 0.01));
    expect(anthropicMark.height, closeTo(21.6 * 64 / 92, 0.01));
    final anthropicRenderedSize = tester.getSize(
      find.byKey(const ValueKey('llm_connector_brand_mark_claude_white')),
    );
    expect(anthropicRenderedSize.width, closeTo(21.6, 0.01));
    expect(
      anthropicRenderedSize.height,
      closeTo(anthropicRenderedSize.width * 64 / 92, 0.01),
    );
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    Future<void> searchConnector(String query, String connectorId) async {
      await tester.tap(
        change.evaluate().isEmpty ? find.byTooltip('添加账号') : change,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        query,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('llm_connector_choice_$connectorId')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(ValueKey('llm_connector_choice_$connectorId')),
      );
      await tester.pumpAndSettle();
    }

    await searchConnector('deepseek', 'deepseek');
    expect(find.text('DeepSeek API'), findsOneWidget);
    expect(find.textContaining('账号名称 · DeepSeek API'), findsNothing);
    await expandDetails(tester);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('llm_account_name')))
          .controller!.text,
      'DeepSeek API',
    );
    await tester.tap(find.byKey(const ValueKey('llm_account_details')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      findsNothing,
    );

    await searchConnector('kimi', 'moonshot');
    expect(find.text('Moonshot AI (Kimi API)'), findsOneWidget);
    expect(find.textContaining('账号名称 · Moonshot AI (Kimi API)'), findsNothing);
    await expandDetails(tester);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('llm_account_name')))
          .controller!.text,
      'Moonshot AI (Kimi API)',
    );
    await tester.tap(find.byKey(const ValueKey('llm_account_details')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'kimi-coding',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('llm_connector_choice_kimi-coding')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'OpenAI API',
    );
    await tester.pumpAndSettle();
    final openAiChoice = find.byKey(
      const ValueKey('llm_connector_choice_openai-api'),
    );
    expect(openAiChoice, findsOneWidget);
    final openAiIcon = tester.widget<Container>(
      find.byKey(const ValueKey('llm_connector_brand_icon_openai-api')),
    );
    expect((openAiIcon.decoration! as BoxDecoration).color, Colors.white);
    expect(
      find.byKey(const ValueKey('llm_connector_brand_mark_openai-api_brand')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('llm_connector_brand_mark_openai-api_white')),
      findsNothing,
    );

    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'ollama',
    );
    await tester.pumpAndSettle();
    final ollamaChoice = find.byKey(
      const ValueKey('llm_connector_choice_ollama'),
    );
    expect(ollamaChoice, findsOneWidget);
    final ollamaIcon = tester.widget<Container>(
      find.byKey(const ValueKey('llm_connector_brand_icon_ollama')),
    );
    expect((ollamaIcon.decoration! as BoxDecoration).color, Colors.white);
    expect(tester.takeException(), isNull);
  });

  testWidgets('brand searches include imports and related preset groups', (tester) async {
    await openEditor(tester);
    final list = tester.widget<ListView>(find.byKey(const PageStorageKey('')));
    final rows = list.childrenDelegate as SliverChildListDelegate;
    final keys = rows.children.map((row) => row.key).toList();
    expect(keys, contains(const ValueKey('llm_manual_website_import')));
    expect(keys, isNot(contains(const ValueKey('llm_t3_cookie'))));
    expect(keys.last, const ValueKey('llm_connector_more'));
    expect(keys, containsAllInOrder(const [
      ValueKey('llm_connector_company_g4f_space'),
      ValueKey('llm_connector_company_iflytek'),
      ValueKey('llm_connector_company_microsoft'),
      ValueKey('llm_connector_company_vercel'),
    ]));
    for (final (brand, key) in const [
      ('Anthropic', 'llm_claude_web_cookie'),
      ('xAI', 'llm_grok_cookie'),
      ('Microsoft', 'llm_connector_choice_copilot-m365-web'),
    ]) {
      await searchPicker(tester, brand);
      expect(find.byKey(ValueKey(key)), findsOneWidget);
      expect(find.byKey(const ValueKey('llm_connector_choice_m365-graph')), findsNothing);
      expect(find.byKey(const ValueKey('llm_graph_work')), findsNothing);
    }
  });

  testWidgets('MiniMax groups both Code regions and the gateway', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(MaterialApp(
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    final group = find.byKey(const ValueKey('llm_connector_company_minimax'));
    await tester.scrollUntilVisible(
      group,
      400,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(group);
    await tester.pumpAndSettle();
    for (final id in ['minimax', 'minimax-cn', 'minimax-code', 'minimax-code-cn']) {
      expect(find.byKey(ValueKey('llm_connector_choice_$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('llm_service_preset_minimax-code-gateway')), findsOneWidget);
    await searchPicker(tester, 'minimax-code-cn');
    expect(find.byKey(const ValueKey('llm_connector_choice_minimax-code-cn')), findsOneWidget);
    expect(find.byKey(const ValueKey('llm_connector_choice_minimax-code')), findsNothing);
  });

  testWidgets('connector browser puts custom endpoint first', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();

    final custom = find.byKey(
      const ValueKey('llm_connector_choice_openai-compatibility'),
    );
    expect(custom, findsOneWidget);
    final first = find.byKey(const ValueKey('llm_connector_choice_oneminai'));
    final preset = find.byKey(const ValueKey('llm_service_preset_agentrouter'));
    final horde = find.byKey(const ValueKey('llm_connector_choice_aihorde'));
    final anthropic = find.byKey(const ValueKey('llm_connector_company_anthropic'));
    expect(tester.getTopLeft(custom).dy, lessThan(tester.getTopLeft(anthropic).dy));
    await tester.tap(anthropic);
    await tester.pumpAndSettle();
    for (final id in ['claude', 'claude-cli']) {
      expect(find.byKey(ValueKey('llm_connector_choice_$id')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_back')));
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    final more = find.byKey(const ValueKey('llm_connector_more'));
    await tester.scrollUntilVisible(
      more,
      400,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(preset).dy));
    expect(tester.getTopLeft(preset).dy, lessThan(tester.getTopLeft(horde).dy));
    await tester.tap(preset);
    await tester.pumpAndSettle();
    expect(find.text('AgentRouter'), findsWidgets);
    expect(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      findsNothing,
    );
  });

  testWidgets(
    'connector browser groups same-company routes but search selects directly',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add account'));
      await tester.pumpAndSettle();

      final openAiCompany = find.byKey(
        const ValueKey('llm_connector_company_openai'),
      );
      await tester.scrollUntilVisible(
        openAiCompany,
        450,
        maxScrolls: 60,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(openAiCompany, findsOneWidget);
      expect(
        find.byKey(const ValueKey('llm_connector_choice_codex')),
        findsNothing,
      );
      await tester.tap(openAiCompany);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('llm_connector_choice_codex')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('llm_connector_choice_codex-app-server')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('llm_connector_choice_openai-compatibility')),
        findsNothing,
      );
      expect(find.text('ChatGPT subscription'), findsOneWidget);
      expect(find.text('Local Codex CLI'), findsOneWidget);
      expect(find.byKey(const ValueKey('llm_connector_choice_codex-device')), findsOneWidget);
      expect(find.byKey(const ValueKey('llm_service_preset_codex-gateway')), findsOneWidget);
      expect(find.descendant(
        of: find.byKey(const ValueKey('llm_connector_choice_codex')),
        matching: find.text('OAuth'),
      ), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        'codex',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('llm_connector_choice_codex')),
        findsOneWidget,
      );
      for (final unavailableRouteSearch in [
        'OAuth',
        'setup_token',
        'claude code subscription',
      ]) {
        await tester.enterText(
          find.byKey(const ValueKey('llm_connector_picker_search')),
          unavailableRouteSearch,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('llm_connector_choice_claude')),
          findsNothing,
          reason: 'Disabled Claude auth must not match $unavailableRouteSearch',
        );
      }
      expect(
        find.byKey(const ValueKey('llm_connector_company_openai')),
        findsNothing,
      );
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        'chatgpt',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('llm_connector_choice_codex')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        'Cline WorkOS OAuth',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('llm_connector_choice_cline')),
        findsOneWidget,
      );
    },
  );

  testWidgets('connector browser applies searched provider presets directly', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    final newAccountModels = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.ensureVisible(newAccountModels);
    await tester.enterText(
      newAccountModels,
      'user-model\nclaude-opus-4-8,reasoning',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    final preset = find.byKey(const ValueKey('llm_service_preset_agentrouter'));
    expect(preset, findsOneWidget);
    await tester.tap(preset);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.controller?.text == 'https://agentrouter.org/v1/messages',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.controller?.text.contains('claude-opus-4-8') == true,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: change, matching: find.text('AgentRouter')),
      findsOneWidget,
    );
    final modelField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.controller?.text.contains('claude-opus-4-8') == true,
    );
    final modelsController = tester.widget<TextField>(modelField).controller!;
    expect(modelsController.text, contains('user-model'));
    final editedFallbackLine =
        'claude-opus-4-8,apiProtocolOverride=openai.chat_completions';
    final editedModelLines = modelsController.text
        .split('\n')
        .map(
          (line) =>
              line.startsWith('claude-opus-4-8') ? editedFallbackLine : line,
        )
        .join('\n');
    await tester.enterText(modelField, editedModelLines);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: change, matching: find.textContaining('自定义 OpenAI')),
      findsOneWidget,
    );
    expect(modelsController.text, contains('user-model'));
    expect(modelsController.text, contains(editedFallbackLine));
    expect(modelsController.text, isNot(contains('claude-opus-5')));
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Agnes',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('llm_service_preset_agnes-cn')));
    await tester.pumpAndSettle();
    expect(modelsController.text, contains('user-model'));
    expect(modelsController.text, contains('agnes-2.0-flash'));
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'custom endpoint',
    );
    await tester.pumpAndSettle();
    await openRoutes(tester, 'openai-compatibility');
    await chooseAuth(tester, 'none');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: change,
        matching: find.byKey(const ValueKey('llm_selected_auth_none')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: change, matching: find.textContaining('自定义 OpenAI')),
      findsOneWidget,
    );
    expect(modelsController.text, contains('user-model'));
    expect(modelsController.text, contains(editedFallbackLine));
    expect(modelsController.text, isNot(contains('agnes-2.0-flash')));
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    expect(modelsController.text, contains('user-model'));
    expect(modelsController.text, contains('claude-opus-4-8'));
    await tester.enterText(
      modelField,
      modelsController.text
          .split('\n')
          .map(
            (line) => line.startsWith('claude-opus-4-8')
                ? 'claude-opus-4-8,reasoning'
                : line.startsWith('gpt-5.6-sol')
                ? 'gpt-5.6-sol,apiProtocolOverride=openai.responses'
                : line,
          )
          .join('\n'),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.obscureText,
      ),
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.obscureText,
      ),
      'test-api-key',
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final savedPresetAccount = (await service.listAccounts()).single;
    final savedPresetModel = savedPresetAccount.models.firstWhere(
      (model) => model.upstreamModelId == 'gpt-5.6-sol',
    );
    expect(savedPresetModel.config['apiProtocolOverride'], 'openai.responses');
    expect(savedPresetModel.config['apiProtocolOverrideSource'], isNull);
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final reopenedModels = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    final reopenedModelsController = tester
        .widget<TextField>(reopenedModels)
        .controller!;
    expect(
      reopenedModelsController.text,
      contains('claude-opus-4-8,reasoning'),
    );
    expect(
      reopenedModelsController.text,
      contains('gpt-5.6-sol,apiProtocolOverride=openai.responses'),
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'custom endpoint',
    );
    await tester.pumpAndSettle();
    await openRoutes(tester, 'openai-compatibility');
    await chooseAuth(tester, 'none');
    await tester.pumpAndSettle();
    expect(
      reopenedModelsController.text,
      contains('claude-opus-4-8,reasoning'),
    );
    expect(
      reopenedModelsController.text,
      contains('gpt-5.6-sol,apiProtocolOverride=openai.responses'),
    );
  });

  testWidgets('connector browser can choose GitLab Duo auth routes directly', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'GitLab Duo',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_connector_choice_gitlab-duo')),
    );
    await tester.pumpAndSettle();
    await chooseAuth(tester, 'pat');
    final patField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.obscureText,
    );
    expect(patField, findsOneWidget);
    await tester.enterText(patField, 'stale-pat');

    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'GitLab Duo',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_connector_routes_gitlab-duo')),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<CheckedPopupMenuItem<String>>(
        find.byKey(const ValueKey('llm_route_pat')),
      ).checked,
      isTrue,
    );
    await tester.tap(find.text('Sign in to GitLab'));
    await tester.pumpAndSettle();
    expectAuth('oauth');
    await selectConnector(tester, 'gitlab-duo', 'pat');
    await tester.pumpAndSettle();
    final clearedPatField = tester.widget<TextField>(patField);
    expect(clearedPatField.controller!.text, isEmpty);
  });

  testWidgets(
    'connector browser preserves an explicitly selected Bedrock key',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add account'));
      await tester.pumpAndSettle();
      await selectConnector(tester, 'vertex');
      await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        'Bedrock',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('llm_connector_routes_bedrock')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Amazon Bedrock API Key'));
      await tester.pumpAndSettle();
      expectAuth('api_key');
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.controller?.text == 'us-east-1',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('connector auth routes refresh Kilo anonymous models', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Kilo Code',
    );
    await tester.pumpAndSettle();
    await openRoutes(tester, 'kilocode');
    await chooseAuth(tester, 'none');
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.controller?.text == 'openrouter/free',
      ),
      findsOneWidget,
    );
  });

  testWidgets('create flow omits non-chat Claude and Codex auth methods', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();
    for (final connector in ['claude', 'codex']) {
      await searchPicker(tester, connector);
      expect(
        find.byKey(ValueKey('llm_connector_routes_$connector')),
        findsNothing,
      );
      await tester.tap(find.byKey(ValueKey('llm_connector_choice_$connector')));
      await tester.pumpAndSettle();
      expectAuth(connector == 'claude' ? 'api_key' : 'oauth');
    }
  });

  for (final available in [false, true]) {
  for (final dark in [true, false]) {
    testWidgets('personal account recovery stays separate from API keys dark=$dark available=$available', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = _MemoryPreferences();
      final service = LlmAccountConnectorService(
        personalAdapters: [if (available) _AvailablePersonal('claude')],
        preferences: prefs,
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(id: 'restored', connectorType: 'claude',
          authType: 'api_key', displayName: 'Restored Claude'),
        secret: 'mock',
      );
      prefs.values.updateAll((_, data) => data.replaceAll('"api_key"', '"personal"'));
      final restored = (await service.listAccounts()).single;
      expect(restored.authType, 'personal');
      if (!available) expect(restored.status, LlmAccountStatus.needsAttention);
      final recovery = _PickerAuthorization(service, 'claude')..promptClient = true;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: available
            ? _testGateway(service, oauthAuthorization: recovery) : _testGateway(service)),
      ));
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Restored Claude');
      expect(find.text('OAuth'), findsWidgets);
      if (available) {
        final original = UrlLauncherPlatform.instance;
        addTearDown(() => UrlLauncherPlatform.instance = original);
        UrlLauncherPlatform.instance = _ConsoleLauncher()..supported = true;
        final button = find.text('Reauthorize');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.text('System browser'), findsOneWidget);
      } else {
        expect(find.textContaining('Personal sign-in is unavailable'), findsWidgets);
      }
      expect(find.text('Update API credentials'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  }

  for (final german in [false, true]) {
    testWidgets('Web Cookie search german=$german', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        locale: Locale(german ? 'de' : 'en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: german ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(body: webCookiePickerForTest()),
      ));
      await tester.pumpAndSettle();
      final hint = find.byKey(const ValueKey('llm_web_cookie_hint'));
      expect(hint, findsNothing);
      for (final query in ['cookie', 'notion', 'dola', 'v0-1.5-md', 'pplx-auto', 'heavy', 'dola-speed', 'notrack-c']) {
        await tester.enterText(find.byType(TextField).first, query);
        await tester.pumpAndSettle();
        expect(hint, findsOneWidget);
        expect(find.textContaining(german ? 'Cookie-Header' : 'Cookie header'), findsOneWidget);
        expect(find.byKey(const ValueKey('llm_notion_cookie')), findsNothing);
        expect(find.byKey(const ValueKey('llm_v0_cookie')), findsNothing);
      }
    });
    testWidgets('personal subscription search german=$german', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = LlmAccountConnectorService(
        personalAdapters: [_AvailablePersonal('claude')],
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final gateway = _testGateway(service,
          oauthAuthorization: _PickerAuthorization(service, 'claude'));
      await tester.pumpWidget(MaterialApp(
        locale: Locale(german ? 'de' : 'en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: german ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: gateway),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.byTooltip(german ? 'Konto hinzufügen' : 'Add account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final search = find.byType(TextField).first;
      for (final (model, key) in const [
        ('v0-1.5-md', 'llm_v0_cookie'),
        ('PPLX-SONAR', 'llm_perplexity_cookie'),
        ('expert', 'llm_grok_cookie'),
        ('notrack-c', 'llm_notrack_cookie'),
        ('dola-deep-think', 'llm_dola_cookie'),
        ('deepseek/deepseek-chat', 'llm_zenmux_studio'),
        ('qwen3-4b', 'llm_connector_choice_venice-web'),
        ('k2d6', 'llm_connector_choice_kimi-web'),
      ]) {
        await tester.enterText(search, model);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.byKey(ValueKey(key)), findsOneWidget);
      }
      for (final query in ['tasw', 'tencent-aistudio-web', 'omniroute']) {
        await tester.enterText(search, query);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.byKey(const ValueKey('llm_service_preset_omniroute')),
            query == 'omniroute' ? findsOneWidget : findsNothing);
      }
      await tester.enterText(search, 'DEEPSEEK-R1');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      for (final key in ['llm_t3_cookie', 'llm_yuanbao_cookie', 'llm_connector_choice_uc']) {
        expect(find.byKey(ValueKey(key)), findsOneWidget);
      }
      await tester.enterText(search, 'deepseek-r');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(const ValueKey('llm_t3_cookie')), findsNothing);
      final label = german ? 'Persönliches Abonnement' : 'Personal subscription';
      await tester.enterText(find.byType(TextField).first, label.toLowerCase());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final tile = find.byKey(const ValueKey('llm_personal_claude'));
      expect(tile.hitTestable(), findsOneWidget);
      expect(find.descendant(of: tile, matching: find.textContaining(label)), findsOneWidget);
      if (german) {
        await tester.enterText(search, 'Anmeldung');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        final results = tester.widget<ListView>(find.byKey(const ValueKey('anmeldung')));
        final rows = results.childrenDelegate as SliverChildListDelegate;
        expect(rows.children.map((row) => row.key), contains(const ValueKey('llm_personal_claude')));
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final locale in [const Locale('de'), const Locale('ar')]) {
    testWidgets('Graph consent wraps in the account picker ($locale)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final strings = lookupAppLocalizations(locale);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: locale.languageCode == 'de'
              ? ThemeData.dark()
              : ThemeData.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: LlmAccountManagementPage(
            gateway: _testGateway(
              service,
              oauthAuthorization: _PickerAuthorization(service, 'm365-graph'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.byTooltip(strings.llmAccountAdd));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(find.byType(TextField).first, 'm365-graph');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final notice = find.textContaining(strings.llmRouteWorkAccount);
      expect(notice, findsOneWidget);
      expect(tester.widget<Text>(notice).maxLines, isNull);
      expect(find.textContaining('retained conversation'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final dark in [false, true]) {
    const provider = 'm365-graph';
    testWidgets('closing picker cancels pending $provider login dark=$dark', (tester) async {
      tester.view.physicalSize = const Size(360,740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final original = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = original);
      UrlLauncherPlatform.instance = _ConsoleLauncher()..supported = true;
      final prefs = _MemoryPreferences();
      final store = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: prefs,
        credentialStore: store,
      );
      final auth = _PickerAuthorization(service, provider)..hold = Completer<void>();
      final gateway = _testGateway(service,
          oauthAuthorization: auth);
      await tester.pumpWidget(MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.5)),child:child!),
        home: LlmAccountManagementPage(gateway: gateway),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(find.byType(TextField).first,
          'work');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('retained conversation'),findsOneWidget);
      await tester.enterText(search, 'm365-graph');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byKey(const ValueKey('llm_connector_choice_m365-graph')), findsNothing);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final workTitle = find.descendant(
        of: find.byKey(const ValueKey('llm_graph_work')),
        matching: find.text('Microsoft 365 Copilot'),
      );
      await tester.ensureVisible(workTitle);
      await tester.pump();
      await tester.tap(workTitle.hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.text('System browser'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(auth.observed?.isCancelled, false);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(auth.observed?.isCancelled, true);
      auth.hold!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(await service.listAccounts(), isEmpty);
      expect(store.values, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final provider in ['claude', 'gemini']) {
    for (final dark in [false, true]) {
      testWidgets('neutral $provider routes on compact picker dark=$dark', (tester) async {
        final original = UrlLauncherPlatform.instance;
        addTearDown(() => UrlLauncherPlatform.instance = original);
        UrlLauncherPlatform.instance = _ConsoleLauncher()..supported = true;
        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final service = LlmAccountConnectorService(
          personalAdapters: [_AvailablePersonal(provider)],
          preferences: _MemoryPreferences(), credentialStore: _MemoryCredentialStore(),
        );
        await tester.pumpWidget(MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.5)),
            child: child!,
          ),
          home: LlmAccountManagementPage(gateway: _testGateway(service,
            oauthAuthorization: _PickerAuthorization(service, provider))),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('添加账号'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, provider);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final login = find.byKey(ValueKey('llm_personal_$provider'));
        final gateway = find.byKey(ValueKey('llm_service_preset_$provider-gateway'));
        final direct = find.byKey(ValueKey('llm_connector_choice_$provider'));
        final results = find.descendant(
          of: find.byKey(ValueKey(provider)),
          matching: find.byType(Scrollable),
        ).first;
        final directOffset = tester.getTopLeft(direct).dy;
        for (final route in [login, gateway]) {
          await tester.scrollUntilVisible(route, 120, scrollable: results);
          await tester.pump();
          final scroll = tester.state<ScrollableState>(results);
          final offset = tester.getTopLeft(route).dy + scroll.position.pixels;
          if (route == gateway || provider == 'claude') {
            expect(directOffset, lessThan(offset));
          }
          expect(route.hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final provider in ['claude', 'gemini', 'deepseek', 'moonshot']) {
    testWidgets('closing picker cancels pending $provider login', (tester) async {
      final original = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = original);
      UrlLauncherPlatform.instance = _ConsoleLauncher()..supported = true;
      final prefs = _MemoryPreferences();
      final store = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        personalAdapters: [_AvailablePersonal(provider)],
        preferences: prefs,
        credentialStore: store,
      );
      final auth = _PickerAuthorization(service, provider)..hold = Completer<void>();
      final gateway = _testGateway(service,
          oauthAuthorization: auth);
      await tester.pumpWidget(MaterialApp(
        home: LlmAccountManagementPage(gateway: gateway),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first,
          provider == 'moonshot' ? 'kimi' : provider);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('llm_personal_$provider')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('System browser'));
      await tester.pumpAndSettle();
      expect(auth.observed?.isCancelled, false);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(auth.observed?.isCancelled, true);
      auth.hold!.complete();
      await tester.pumpAndSettle();
      expect(await service.listAccounts(), isEmpty);
      expect(store.values, isEmpty);
      expect(tester.takeException(), isNull);
    });
    testWidgets('personal picker saves $provider and its eligible model', (tester) async {
      final original = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = original);
      UrlLauncherPlatform.instance = _ConsoleLauncher()..supported = true;
      final prefs = _MemoryPreferences();
      final adapter = _AvailablePersonal(provider);
      final service = LlmAccountConnectorService(
        personalAdapters: [adapter],
        preferences: prefs,
        credentialStore: _MemoryCredentialStore(),
      );
      final prompt = provider == 'claude';
      final gateway = _testGateway(service,
          oauthAuthorization: _PickerAuthorization(service, provider)..promptClient = prompt);
      await tester.pumpWidget(MaterialApp(
        home: LlmAccountManagementPage(gateway: gateway),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first,
          '个人订阅');
      await tester.pumpAndSettle();
      expect(find.text('个人订阅 · 使用浏览器登录'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('llm_personal_$provider')));
      await tester.pumpAndSettle();
      if (prompt) {
        await tester.enterText(find.byKey(const ValueKey('personal_client_id')), 'app.example');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('System browser'));
      await tester.pumpAndSettle();
      final saved = (await service.listAccounts()).single;
      expect(saved.connectorType, provider);
      expect(saved.authType, 'personal');
      expect(saved.models.single.upstreamModelId, 'allowed');
      await expectInitialCatalog(service);
      expect(saved.displayName, isNotEmpty);
      adapter.expanded = true;
      await _openManagementDetail(tester, saved.displayName);
      final refresh = find.text('刷新目录').first;
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect((await service.listAccounts()).single.models, hasLength(2));
      await expectInitialCatalog(service);
      expect(prefs.values.toString(), isNot(contains('private-grant')));
      expect(find.byKey(ValueKey('llm_personal_$provider')), findsNothing);
    });
    if (provider == 'gemini') for (final dark in [false,true]) {
    testWidgets('Gemini project keyboard dark=$dark', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360,740));
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      final original = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = original);
      UrlLauncherPlatform.instance = _ConsoleLauncher()..supported = true;
      final prefs = _MemoryPreferences();
      final service = LlmAccountConnectorService(
        personalAdapters: [_AvailablePersonal(provider)],
        preferences: prefs,
        credentialStore: _MemoryCredentialStore(),
      );
      final auth = _PickerAuthorization(service, provider)..promptClient = true;
      final gateway = _testGateway(service, oauthAuthorization: auth);
      var picks = 0;
      await tester.pumpWidget(MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        builder: (context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5), disableAnimations: true),child:child!),
        home: LlmAccountManagementPage(gateway: gateway,
          pickGoogleRegistration: () async => switch (picks++) {
            0 => null,
            1 => jsonEncode({'web': {'client_id': 'other'}}),
            _ => jsonEncode({'installed': {'client_id': 'app.example', 'client_secret': 'runtime-test'}}),
          }),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first,
          '个人订阅');
      await tester.pumpAndSettle();
      expect(find.text('个人订阅 · 使用浏览器登录'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('llm_gemini_personal_project')));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('gemini_personal_project'));
      await tester.enterText(field,'bad!');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      await tester.enterText(field,'my-project-123');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final client = find.byKey(const ValueKey('personal_client_id'));
      final secret = find.byKey(const ValueKey('personal_client_secret'));
      expect(tester.widget<TextField>(secret).obscureText, isTrue);
      await tester.enterText(secret, dark ? 'manual-test' : 'runtime-test');
      if (dark) {
        final pick = find.byKey(const ValueKey('google_registration_json'));
        for (var attempt = 0; attempt < 3; attempt++) {
          await tester.ensureVisible(pick);
          await tester.pumpAndSettle();
          await tester.tap(pick);
          await tester.pumpAndSettle();
          if (attempt < 2) {
            final input = find.descendant(of: secret, matching: find.byType(EditableText));
            expect(tester.widget<EditableText>(input).controller.text, 'manual-test');
          }
        }
      } else for (final id in ['bad id', 'app.example']) {
        await tester.enterText(client, id);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('System browser'));
      await tester.pumpAndSettle();
      expect(auth.project,'my-project-123');
      final saved = (await service.listAccounts()).single;
      expect(saved.connectorType, provider);
      expect(saved.authType, 'personal');
      expect(saved.models.single.upstreamModelId, 'allowed');
      await expectInitialCatalog(service);
      expect(saved.displayName, isNotEmpty);
      expect(prefs.values.toString(), isNot(contains('private-grant')));
      expect(find.byKey(ValueKey('llm_personal_$provider')), findsNothing);
    });
    }
  }

  for (final provider in ['claude', 'moonshot']) {
    testWidgets('personal account recovery picker $provider cancels without saving', (tester) async {
      final original = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = original);
      UrlLauncherPlatform.instance = _ConsoleLauncher()..supported = true;
      final service = LlmAccountConnectorService(
        personalAdapters: [_AvailablePersonal(provider)],
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await tester.pumpWidget(MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, provider == 'moonshot' ? 'kimi' : 'claude');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('llm_personal_gemini')), findsNothing);
      await tester.tap(find.byKey(ValueKey('llm_personal_$provider')));
      await tester.pumpAndSettle();
      expect(find.text('System browser'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await service.listAccounts(), isEmpty);
      expect(find.byKey(ValueKey('llm_personal_$provider')), findsOneWidget);
    });
  }

  testWidgets('picker distinguishes legacy Codex keys from subscriptions', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'legacy-codex-route',
        connectorType: 'codex',
        authType: 'api_key',
        displayName: 'Legacy Codex',
      ),
      secret: 'legacy-token',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Legacy Codex');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('llm_connector_picker_open')),
        matching: find.text('OpenAI Codex'),
      ),
      findsOneWidget,
    );
    expect(find.text('ChatGPT 订阅'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Codex',
    );
    await tester.pumpAndSettle();
    final codex = find.byKey(const ValueKey('llm_connector_choice_codex'));
    expect(
      find.descendant(of: codex, matching: find.text('OpenAI Codex')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: codex, matching: find.textContaining('API 密钥')),
      findsOneWidget,
    );
  });

  testWidgets('picker keeps unavailable auth routes disabled while editing', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'legacy-claude-route',
        connectorType: 'claude',
        authType: 'setup_token',
        displayName: 'Legacy Claude',
      ),
      secret: 'legacy-token',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Legacy Claude');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Claude',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('llm_connector_routes_claude')));
    await tester.pumpAndSettle();
    final oauthRoute = tester.widget<PopupMenuItem<String>>(
      find.byWidgetPredicate(
        (widget) => widget is PopupMenuItem<String> && widget.value == 'oauth',
      ),
    );
    expect(oauthRoute.enabled, isFalse);
  });

  testWidgets('custom endpoint keeps edited preset model overrides', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'edited-agentrouter-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'AgentRouter account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'edited-agentrouter-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'AgentRouter account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.ensureVisible(modelField);
    await tester.enterText(
      modelField,
      'gpt-5.6-sol,apiProtocolOverride=openai.chat_completions',
    );
    final modelController = tester.widget<TextField>(modelField).controller!;
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(
      modelController.text,
      'gpt-5.6-sol,apiProtocolOverride=openai.chat_completions',
    );
  });

  testWidgets('saving a preset keeps its generated protocol provenance', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'generated-protocol-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Generated protocol account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'generated-protocol-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Generated protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final persisted = await service.getAccount('generated-protocol-account');
    expect(
      persisted!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Generated protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    expect(tester.widget<TextField>(modelField).controller!.text, isEmpty);
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect(
      (await service.getAccount('generated-protocol-account'))!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Generated protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelSelection = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == '要配置的模型',
    );
    tester.widget<DropdownButtonFormField<String>>(modelSelection).onChanged!(
      'gpt-5.6-sol',
    );
    await tester.pumpAndSettle();
    final modelProtocol = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == '模型 API 协议',
    );
    tester.widget<DropdownButtonFormField<String>>(modelProtocol).onChanged!(
      '',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect(
      (await service.getAccount('generated-protocol-account'))!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverrideSource'],
      'provider-preset-inherit',
    );
  });

  testWidgets('editing preset capabilities keeps default protocol provenance', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'edited-generated-protocol-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Edited generated protocol account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'edited-generated-protocol-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Edited generated protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(
      modelField,
      'gpt-5.6-sol,reasoning,apiProtocolOverride=openai.responses',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final persisted = await service.getAccount(
      'edited-generated-protocol-account',
    );
    expect(
      persisted!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );

    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Edited generated protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect(
      (await service.getAccount('edited-generated-protocol-account'))!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Edited generated protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    final reopenedModelText = tester
        .widget<TextField>(modelField)
        .controller!
        .text;
    expect(reopenedModelText, contains('gpt-5.6-sol,reasoning'));
    expect(reopenedModelText, isNot(contains('apiProtocolOverride=')));
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    final modelSelection = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == '要配置的模型',
    );
    tester.widget<DropdownButtonFormField<String>>(modelSelection).onChanged!(
      'gpt-5.6-sol',
    );
    await tester.pumpAndSettle();
    final modelProtocol = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == '模型 API 协议',
    );
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(modelProtocol)
          .initialValue,
      '',
    );
    await tester.enterText(
      modelField,
      'gpt-5.6-sol,reasoning,apiProtocolOverride=openai.chat_completions',
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(modelProtocol)
          .initialValue,
      'openai.chat_completions',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    tester.widget<DropdownButtonFormField<String>>(modelSelection).onChanged!(
      'gpt-5.6-sol',
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(modelProtocol)
          .initialValue,
      'openai.chat_completions',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    await tester.enterText(
      modelField,
      'claude-opus-4-8,apiProtocolOverride=openai.chat_completions',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(modelProtocol)
          .initialValue,
      'openai.chat_completions',
    );
  });

  testWidgets(
    'editing generated fallback capabilities preserves manual edits',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'edited-fallback-account',
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'Edited fallback account',
          endpointConfig: const {
            'providerPresetId': 'agentrouter',
            'baseUrl': 'https://agentrouter.org/v1/messages',
            'apiProtocol': 'anthropic.messages',
          },
          models: const [
            LlmUpstreamModel(
              id: 'edited-fallback-model',
              upstreamModelId: 'claude-opus-5',
              displayName: 'Claude Opus 5',
              capabilities: {'reasoning': true},
              config: {'catalogSource': 'pinned-provider-preset'},
            ),
          ],
        ),
        secret: 'existing-key',
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Edited fallback account');
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      final modelField = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.minLines == 3,
      );
      await tester.enterText(modelField, 'claude-opus-5');
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back).last);
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Edited fallback account');
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('llm_connector_picker_open')),
      );
      await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
      await tester.pumpAndSettle();
      await selectCustom(tester);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(modelField).controller!.text,
        'claude-opus-5',
      );
    },
  );

  testWidgets('custom endpoint keeps explicit saved model overrides', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'explicit-agentrouter-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Explicit AgentRouter account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'openai.responses',
        },
        models: const [
          LlmUpstreamModel(
            id: 'explicit-agentrouter-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {'apiProtocolOverride': 'openai.responses'},
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Explicit AgentRouter account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    final modelController = tester.widget<TextField>(modelField).controller!;
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(
      modelController.text,
      'gpt-5.6-sol,apiProtocolOverride=openai.responses',
    );
    await tester.enterText(modelField, '');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final regenerated = await service.getAccount(
      'explicit-agentrouter-account',
    );
    final regeneratedModel = regenerated!.models.firstWhere(
      (model) => model.upstreamModelId == 'gpt-5.6-sol',
    );
    expect(regeneratedModel.config['apiProtocolOverride'], 'openai.responses');
    expect(
      regeneratedModel.config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );
  });

  testWidgets(
    'custom endpoint keeps saved manual preset model without provenance',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'manual-agentrouter-account',
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'Manual AgentRouter account',
          endpointConfig: const {
            'providerPresetId': 'agentrouter',
            'baseUrl': 'https://agentrouter.org/v1/messages',
            'apiProtocol': 'anthropic.messages',
          },
          models: const [
            LlmUpstreamModel(
              id: 'manual-agentrouter-model',
              upstreamModelId: 'claude-opus-4-8',
              displayName: 'Claude Opus 4.8',
              capabilities: {'reasoning': true},
            ),
          ],
        ),
        secret: 'existing-key',
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Manual AgentRouter account');
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      final modelField = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.minLines == 3,
      );
      final modelController = tester.widget<TextField>(modelField).controller!;
      expect(modelController.text, 'claude-opus-4-8,reasoning');
      await tester.ensureVisible(
        find.byKey(const ValueKey('llm_connector_picker_open')),
      );
      await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
      await tester.pumpAndSettle();
      await selectCustom(tester);
      await tester.pumpAndSettle();
      expect(modelController.text, 'claude-opus-4-8,reasoning');
    },
  );

  testWidgets('explicit matching preset protocol stays explicit after reset', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'retyped-preset-protocol-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Retyped preset protocol account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'retyped-preset-protocol-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Retyped preset protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'custom endpoint',
    );
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(
      modelField,
      'gpt-5.6-sol,apiProtocolOverride=openai.responses',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Agnes',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('llm_service_preset_agnes-cn')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(modelField).controller!.text,
      contains('gpt-5.6-sol,apiProtocolOverride=openai.responses'),
    );
  });

  testWidgets('retyped generated protocol is kept through custom reset', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'retyped-generated-protocol-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Retyped generated protocol account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'retyped-generated-protocol-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Retyped generated protocol account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(modelField, 'gpt-5.6-sol');
    await tester.pumpAndSettle();
    await tester.enterText(
      modelField,
      'gpt-5.6-sol,apiProtocolOverride=openai.responses',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'custom endpoint',
    );
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(modelField).controller!.text,
      'gpt-5.6-sol,apiProtocolOverride=openai.responses',
    );
  });

  testWidgets('deleted generated fallback stays manual when reentered', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'deleted-generated-fallback-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Deleted generated fallback account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'deleted-generated-fallback-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Deleted generated fallback account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(modelField, '');
    await tester.pumpAndSettle();
    await tester.enterText(modelField, 'gpt-5.6-sol');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final reentered = await service.getAccount(
      'deleted-generated-fallback-account',
    );
    expect(reentered!.models.single.upstreamModelId, 'gpt-5.6-sol');
    expect(reentered.models.single.config['apiProtocolOverride'], isNull);
    expect(reentered.models.single.config['catalogSource'], isNull);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Deleted generated fallback account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(modelField).controller!.text,
      'gpt-5.6-sol',
    );
  });

  testWidgets('regenerated fallback restores its preset protocol default', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'regenerated-fallback-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Regenerated fallback account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'regenerated-fallback-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Regenerated fallback account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(modelField, '');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    final regeneratedModelLines = tester
        .widget<TextField>(modelField)
        .controller!
        .text;
    await tester.enterText(modelField, '$regeneratedModelLines\nmanual-model');
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final regenerated = await service.getAccount(
      'regenerated-fallback-account',
    );
    expect(
      regenerated!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverride'],
      'openai.responses',
    );
    expect(
      regenerated.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );
  });

  testWidgets('removing generated protocol override does not restore it', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'removed-generated-override-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Removed generated override account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'removed-generated-override-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT 5.6 Sol',
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Removed generated override account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(modelField, 'gpt-5.6-sol');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final persisted = await service.getAccount(
      'removed-generated-override-account',
    );
    expect(persisted!.models.single.config['apiProtocolOverride'], isNull);
    expect(
      persisted.models.single.config['apiProtocolOverrideSource'],
      'provider-preset-inherit',
    );
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Removed generated override account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(modelField).controller!.text,
      'gpt-5.6-sol',
    );
    await tester.enterText(modelField, '');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    final generatedLines = tester
        .widget<TextField>(modelField)
        .controller!
        .text;
    final explicitLines = generatedLines.replaceFirst(
      'gpt-5.6-sol',
      'gpt-5.6-sol,apiProtocolOverride=anthropic.messages',
    );
    await tester.enterText(modelField, explicitLines);
    await tester.pumpAndSettle();
    await tester.enterText(modelField, generatedLines);
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final afterDraftOverride = await service.getAccount(
      'removed-generated-override-account',
    );
    expect(
      afterDraftOverride!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverride'],
      isNull,
    );
    expect(
      afterDraftOverride.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.6-sol')
          .config['apiProtocolOverrideSource'],
      'provider-preset-inherit',
    );
  });

  testWidgets('custom endpoint clears initialized preset fallback models', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'empty-agentrouter-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Empty AgentRouter account',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Empty AgentRouter account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    final modelController = tester.widget<TextField>(modelField).controller!;
    expect(modelController.text, contains('claude-opus-4-8'));
    tester
        .widget<TextButton>(
          find
              .ancestor(
                of: find.text('刷新模型目录').first,
                matching: find.byType(TextButton),
              )
              .first,
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(modelController.text, contains('gpt-5.6-sol'));
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(modelController.text, isEmpty);
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'AgentRouter',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('llm_service_preset_agentrouter')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Empty AgentRouter account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(modelField).controller!.text, isEmpty);
  });

  testWidgets('custom auth routes preserve the selected API protocol', (
    tester,
  ) async {
    const endpoint = 'https://custom.example/v1/responses';
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'custom-responses-auth-route',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Custom Responses account',
        endpointConfig: const {
          'baseUrl': endpoint,
          'apiProtocol': 'openai.responses',
        },
        models: const [
          LlmUpstreamModel(
            id: 'custom-responses-model',
            upstreamModelId: 'custom-model',
            displayName: 'Custom model',
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Custom Responses account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_connector_picker_open')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'custom endpoint',
    );
    await tester.pumpAndSettle();
    await openRoutes(tester, 'openai-compatibility');
    await chooseAuth(tester, 'none');
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final saved = (await service.listAccounts()).single;
    expect(saved.authType, 'none');
    expect(saved.endpointConfig['baseUrl'], endpoint);
    expect(saved.endpointConfig['apiProtocol'], 'openai.responses');
  });

  testWidgets('connector browser uses vendor marks for cloud providers', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en', 'US'),
        theme: ThemeData(brightness: Brightness.dark),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add account'));
    await tester.pumpAndSettle();

    const providerIds = [
      'gemini',
      'gemini-interactions',
      'aistudio',
      'vertex',
      'vertex-partner',
      'bedrock',
      'amazon-q',
      'xai',
      'grok-cli',
      'xai-oauth',
      'azure-ai',
      'azure-openai',
    ];
    for (final providerId in providerIds) {
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        providerId,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('llm_connector_choice_$providerId')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('llm_connector_brand_mark_${providerId}_brand')),
        findsOneWidget,
        reason: '$providerId should show its vendor brand mark',
      );
      final icon = tester.widget<Container>(
        find.byKey(ValueKey('llm_connector_brand_icon_$providerId')),
      );
      expect(
        (icon.decoration! as BoxDecoration).color,
        Colors.white,
        reason: '$providerId should retain mark contrast in dark mode',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('connector browser searches by displayed authentication label', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    expect(find.textContaining('API 密钥'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'API 密钥',
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('llm_connector_choice_oneminai')),
      findsOneWidget,
    );
    expect(find.textContaining('API 密钥'), findsWidgets);
    final results = tester.widget<ListView>(find.byKey(const ValueKey('api 密钥')));
    final rows = results.childrenDelegate as SliverChildListDelegate;
    expect(rows.children.map((row) => row.key),
        contains(const ValueKey('llm_service_preset_groq')));
  });

  testWidgets('account connector selection uses the searchable picker', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final gateway = _testGateway(service);
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    expect(change, findsNothing);
    for (final preset in llmOpenAiProviderPresets) {
      await searchPicker(tester, preset.id);
      expect(
        find.byKey(ValueKey('llm_service_preset_${preset.id}')),
        findsOneWidget,
      );
    }
    await searchPicker(tester, '');
    expect(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('llm_connector_choice_openai-compatibility')),
      findsOneWidget,
    );
  });

  testWidgets('single-model edits persist through its detail route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'single-model-edit-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Editable account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'single-model-edit-local',
            upstreamModelId: 'upstream-model',
            displayName: 'Original model',
            capabilities: {
              'chat': true,
              'contextLength': 8192,
              'supportedApiProtocols': [
                'openai.chat_completions',
                'openai.responses',
              ],
            },
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Editable account');
    final row = find.ancestor(
      of: find.text('Original model'),
      matching: find.byType(ListTile),
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Context length'), findsOneWidget);
    expect(find.text('8192'), findsOneWidget);
    expect(find.text('Supported protocols'), findsOneWidget);
    expect(find.text('OpenAI Chat Completions'), findsOneWidget);
    expect(find.text('OpenAI Responses'), findsOneWidget);
    expect(
      find.text('Inherit account default · openai.chat_completions'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Edit model').first);
    await tester.tap(find.text('Edit model'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Renamed model');
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('openai.chat_completions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single.models.single;
    expect(saved.displayName, 'Renamed model');
    expect(saved.upstreamModelId, 'upstream-model');
    expect(saved.config['apiProtocolOverride'], 'openai.chat_completions');
    expect(find.text('Renamed model'), findsOneWidget);
  });

  testWidgets('failed model save keeps the draft open for correction', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'failed-single-model-edit-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Editable account',
        models: const [
          LlmUpstreamModel(
            id: 'failed-single-model-edit-local',
            upstreamModelId: 'upstream-model',
            displayName: 'Original model',
            capabilities: {
              'chat': true,
              'supportedApiProtocols': ['openai.chat_completions'],
            },
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Editable account');
    final row = find.ancestor(
      of: find.text('Original model'),
      matching: find.byType(ListTile),
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit model').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Unsaved model');
    preferences.failNextSet = true;
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    expect(find.text('Edit model').first, findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Unsaved model',
    );
  });

  testWidgets(
    'account detail supports pause, resume, and model catalog search',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'catalog-search-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Catalog search account',
          status: LlmAccountStatus.ready,
          models: [
            for (var i = 0; i < 5; i++)
              LlmUpstreamModel(
                id: 'local-$i',
                upstreamModelId: 'upstream-$i',
                displayName: 'Model $i',
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Catalog search account');

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pause account'));
      await tester.pumpAndSettle();
      expect(
        (await service.listAccounts()).single.status,
        LlmAccountStatus.paused,
      );
      expect(find.text('已暂停'), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume account'));
      await tester.pumpAndSettle();
      expect(
        (await service.listAccounts()).single.status,
        LlmAccountStatus.unknown,
      );
      expect(find.text('连接状态未知'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'upstream-3');
      await tester.pumpAndSettle();
      expect(find.text('Model 3'), findsOneWidget);
      expect(find.text('Model 2'), findsNothing);
    },
  );

  testWidgets('desktop account page offers Zed keychain import', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      expect(find.byTooltip('从 Zed 导入 API 凭据'), findsOneWidget);
    } else {
      expect(find.byTooltip('从 Zed 导入 API 凭据'), findsNothing);
    }
  });

  testWidgets('long German status wraps when editing on a narrow phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'responsive-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Responsive account',
        status: LlmAccountStatus.needsAttention,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Responsive account');
    final edit = find.text('Kontoeinstellungen bearbeiten');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final status = find.descendant(
      of: find.byType(Dialog),
      matching: find.text('Erneute Authentifizierung erforderlich'),
    );
    await tester.ensureVisible(status);
    await tester.pump();
    expect(tester.getSize(status).width, lessThanOrEqualTo(280));
    expect(tester.takeException(), isNull);
  });

  testWidgets('account detail navigation fits narrow and wide viewports', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'responsive-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Responsive account',
        status: LlmAccountStatus.unknown,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Responsive account');
    expect(find.text('连接状态未知'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Responsive account');
    expect(find.text('连接状态未知'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'localized account editor stays usable on a narrow dark viewport with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LLM accounts and model groups'), findsOneWidget);
      expect(find.text('Accounts'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Add account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(search, 'groq');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('llm_service_preset_groq')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Add account')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cloudflare Workers AI keeps token secure and account ID separate',
    (tester) async {
      final credentials = _MemoryCredentialStore();
      final preferences = _MemoryPreferences();
      final service = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: credentials,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await selectCustom(tester);
      await tester.enterText(find.byType(TextField).first, 'Workers AI');

      await selectConnector(tester, 'cloudflare-ai');

      Future<void> enterField(String label, String value) async {
        final field = find.byWidgetPredicate(
          (widget) =>
              widget is TextField && fieldLabel(widget) == label,
        );
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }

      await enterField('Cloudflare Account ID', 'account-123');
      await enterField('Cloudflare API Token', 'synthetic-cloudflare-token');
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == '上游模型与能力' &&
              widget.readOnly,
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final saved = (await service.listAccounts()).single;
      expect(saved.connectorType, 'cloudflare-ai');
      expect(saved.authType, 'api_key');
      expect(saved.endpointConfig['cloudflareAccountId'], 'account-123');
      expect(
        saved.endpointConfig.toString(),
        isNot(contains('synthetic-cloudflare-token')),
      );
      expect(
        await service.readCredential(saved.id),
        'synthetic-cloudflare-token',
      );
      expect(
        preferences.values.values.join(),
        isNot(contains('synthetic-cloudflare-token')),
      );
      expect(
        saved.models.map((model) => model.upstreamModelId).toList(),
        kCloudflareWorkersAiModelIds,
      );
      expect(saved.models.first.capabilities, {'contextLength': 15000});
    },
  );

  testWidgets('provider defaults bind keys before an explicit URL', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(MaterialApp(
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    for (final connector in ['openai-api', 'opencode-go', 'opencode-zen']) {
      await selectConnector(tester, connector);
      final key = find.byWidgetPredicate((w) => w is TextField && w.obscureText);
      await tester.enterText(key, 'default-key');
      await tester.enterText(find.byType(TextField).at(1), 'https://custom.test/v1');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(key).controller!.text, isEmpty);
      expect(find.byKey(const ValueKey('llm_account_protocol')), findsOneWidget);
    }
  });

  testWidgets('Qwen Cloud region change requires a fresh key', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'qwen',
        connectorType: 'qwen-cloud',
        authType: 'api_key',
        displayName: 'Qwen Cloud',
        endpointConfig: const {'region': 'ap-southeast-1'},
        models: const [],
      ),
      secret: 'saved-key',
    );
    await tester.pumpWidget(MaterialApp(
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final key = find.byWidgetPredicate((w) => w is TextField && w.obscureText);
    await tester.enterText(key, 'draft-key');
    await tester.enterText(find.widgetWithText(TextField, 'ap-southeast-1'), 'cn-beijing');
    expect(tester.widget<TextField>(key).controller!.text, isEmpty);
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect(find.text('请输入凭据。'), findsOneWidget);
    expect((await service.listAccounts()).single.endpointConfig['region'], 'ap-southeast-1');
  });

  testWidgets('custom Mistral host owns discovery on first save', (tester) async {
    final requests = <Uri>[];
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
      dio: Dio()
        ..httpClientAdapter = _FunctionalAdapter((options) async {
          requests.add(options.uri);
          return ResponseBody.fromString(
            '{"data":[{"id":"remote"}]}',
            200,
            headers: const {
              'content-type': ['application/json'],
            },
          );
        }),
    );
    await tester.pumpWidget(MaterialApp(
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectPreset(tester, 'mistral');
    await tester.enterText(
      find.widgetWithText(TextField, findLlmOpenAiProviderPreset('mistral')!.baseUrl),
      'https://custom.test/v1',
    );
    await tester.enterText(
      find.byWidgetPredicate((w) => w is TextField && w.obscureText),
      'custom-key',
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final saved = (await service.listAccounts()).single;
    expect(saved.endpointConfig['providerPresetId'], 'mistral');
    expect(saved.endpointConfig['baseUrl'], 'https://custom.test/v1');
    expect(saved.endpointConfig, isNot(contains('modelsUrl')));
    await tester.runAsync(() => service.discoverModels(saved, refreshRemote: true));
    expect(requests.single.toString(), 'https://custom.test/v1/models');
  });

  testWidgets('Azure host edit drops unavailable deployment override', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    const source = 'https://resource.services.ai.azure.com';
    const target = 'https://resource.openai.azure.com';
    await service.saveAccount(
      LlmAccount(
        id: 'azure-edit',
        connectorType: 'azure-ai',
        authType: 'api_key',
        displayName: 'Azure account',
        endpointConfig: const {
          'baseUrl': source,
          'headers': {'X-Tenant': 'source-tenant'},
          'azureDeploymentId': 'production',
          'apiVersion': 'v1',
          'apiProtocol': 'openai.responses',
        },
        models: const [
          LlmUpstreamModel(
            id: 'azure-model',
            upstreamModelId: 'production',
            displayName: 'Production',
            config: {'apiProtocolOverride': 'anthropic.messages'},
          ),
        ],
      ),
      secret: 'old-key',
    );
    await tester.pumpWidget(MaterialApp(
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final protocol = find.byKey(const ValueKey('llm_account_protocol'));
    await tester.ensureVisible(protocol);
    await tester.tap(protocol);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anthropic Messages').last);
    await tester.pumpAndSettle();
    final host = find.byWidgetPredicate(
      (w) => w is TextField && fieldLabel(w) == 'Azure resource / Foundry host',
    );
    await tester.enterText(host, '');
    await tester.pump();
    await tester.enterText(host, 'https://next.services.ai.azure.com');
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButtonFormField<String>>(protocol).initialValue,
        'anthropic.messages');
    await tester.ensureVisible(protocol);
    await tester.tap(protocol);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OpenAI Responses').last);
    await tester.pumpAndSettle();
    await tester.enterText(host, target);
    await tester.enterText(
      find.byWidgetPredicate((w) => w is TextField && w.obscureText),
      'replacement-key',
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final reopened = (await service.listAccounts()).single;
    expect(reopened.endpointConfig['baseUrl'], target);
    expect(reopened.endpointConfig, isNot(contains('headers')));
    expect(reopened.endpointConfig['apiProtocol'], 'openai.responses');
    expect(reopened.models.single.config, isNot(contains('apiProtocolOverride')));
  });

  testWidgets('scaled GLM region keeps the full host visible and selectable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.5)),
        child: child!,
      ),
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await openRoutes(tester, 'glm-cn');
    final region = find.byKey(const ValueKey('llm_account_region'));
    await tester.ensureVisible(region);
    void expectVisible(String host) {
      final field = tester.getRect(region);
      final label = tester.getRect(find.textContaining(host));
      expect(label.left, greaterThanOrEqualTo(field.left));
      expect(label.right, lessThanOrEqualTo(field.right));
      expect(label.bottom, lessThanOrEqualTo(field.bottom));
    }

    expectVisible('open.bigmodel.cn');
    await tester.tap(region);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('api.z.ai').last);
    await tester.pumpAndSettle();
    expectVisible('api.z.ai');
  });

  testWidgets('Kimi region switch clears draft before saving', (tester) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: LlmAccountManagementPage(gateway: _testGateway(service)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'moonshot');
    final key = find.byWidgetPredicate((w) => w is TextField && w.obscureText);
    await tester.enterText(key, 'international');
    final region = find.byKey(const ValueKey('llm_account_region'));
    await tester.ensureVisible(region);
    await tester.tap(region);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('api.moonshot.cn').last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(key).controller!.text, isEmpty);
    await tester.enterText(key, 'domestic');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect((await service.listAccounts()).single.endpointConfig['baseUrl'],
        'https://api.moonshot.cn/v1');
    expect(credentials.values.values, ['domestic']);

    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(region);
    await tester.tap(region);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('api.moonshot.ai').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect(find.text('请输入凭据。'), findsOneWidget);
    expect((await service.listAccounts()).single.endpointConfig['baseUrl'],
        'https://api.moonshot.cn/v1');
  });

  testWidgets('Azure account saves endpoint settings and secure API key', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Azure production');

    await selectConnector(tester, 'azure-ai');

    Future<void> enterField(String label, String value) async {
      final field = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && fieldLabel(widget) == label,
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    await enterField(
      'Azure resource / Foundry host',
      'https://example-resource.openai.azure.com',
    );
    await enterField('Azure deployment ID', 'gpt-4o-production');
    await enterField('Azure API version', '2024-12-01-preview');
    await enterField('Azure API Key', 'synthetic-azure-secret');
    final protocol = find.byKey(const ValueKey('llm_account_protocol'));
    await tester.ensureVisible(protocol);
    await tester.tap(protocol);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OpenAI Responses').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'azure-ai');
    expect(saved.endpointConfig, {
      'apiProtocol': 'openai.responses',
      'baseUrl': 'https://example-resource.openai.azure.com',
      'azureDeploymentId': 'gpt-4o-production',
      'apiVersion': '2024-12-01-preview',
    });
    expect(saved.models.single.upstreamModelId, 'gpt-4o-production');
    expect(
      saved.models.single.config['catalogSource'],
      'configured-azure-deployment',
    );
    expect(credentials.values.values, ['synthetic-azure-secret']);
    expect(
      saved.endpointConfig.toString(),
      isNot(contains('synthetic-azure-secret')),
    );
    final refreshed = await service.discoverModels(saved, refreshRemote: true);
    expect(refreshed.single.id, saved.models.single.id);
    expect(refreshed.single.upstreamModelId, 'gpt-4o-production');
    expect(refreshed.single.capabilities['supportedApiProtocols'],
        contains('openai.responses'));
  });

  testWidgets('switching connectors clears the credential draft', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Connector switch');

    final credential = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.obscureText,
    );
    await tester.ensureVisible(credential);
    await tester.enterText(credential, 'key-before-url');
    final endpoint = find.byType(TextField).at(1);
    await tester.enterText(endpoint, 'https://f');
    await tester.enterText(endpoint, 'https://fi');
    await tester.enterText(endpoint, 'https://first.test/v1');
    expect(tester.widget<TextField>(credential).controller!.text, 'key-before-url');
    await tester.enterText(endpoint, 'https://second.test/v1');
    expect(tester.widget<TextField>(credential).controller!.text, isEmpty);
    await tester.enterText(endpoint, '');
    await tester.enterText(credential, 'key-before-host');
    await tester.enterText(endpoint, 'https://first.test');
    await tester.enterText(endpoint, 'https://second.test');
    expect(tester.widget<TextField>(credential).controller!.text, isEmpty);
    await tester.enterText(credential, 'old-connector-secret');

    await selectConnector(tester, 'claude');

    expect(tester.widget<TextField>(credential).controller!.text, isEmpty);
    await tester.enterText(credential, 'anthropic-secret');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'claude');
    expect(await service.readCredential(saved.id), 'anthropic-secret');
  });

  testWidgets('switching an edited connector clears its model draft', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'connector-model-switch',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Custom model account',
        models: const [
          LlmUpstreamModel(
            id: 'custom-openai-model',
            upstreamModelId: 'provider-specific-model',
            displayName: 'Provider model',
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Custom model account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    final models = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == '上游模型与能力',
    );
    expect(
      tester.widget<TextField>(models).controller!.text,
      'provider-specific-model',
    );

    await selectConnector(tester, 'gemini');

    expect(tester.widget<TextField>(models).controller!.text, isEmpty);
    expect(
      tester.widget<TextField>(models).controller!.text,
      isNot(contains('provider-specific-model')),
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.obscureText,
      ),
      'synthetic-gemini-key',
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'gemini');
    expect(saved.models, isEmpty);
  });

  testWidgets(
    'same connector preserves drafts and a switch installs pinned models',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'connector-pinned-model-switch',
          connectorType: 'trae',
          authType: 'session_token',
          displayName: 'Pinned model account',
          models: const [
            LlmUpstreamModel(
              id: 'custom-openai-model',
              upstreamModelId: 'provider-specific-model',
              displayName: 'Provider model',
            ),
          ],
        ),
        secret: _testTraeJwt(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Pinned model account');
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();

      await selectConnector(tester, 'trae');
      final models = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      );
      expect(
        tester.widget<TextField>(models).controller!.text,
        'provider-specific-model',
      );

      await selectConnector(tester, 'cline');

      final pinnedModels = tester.widget<TextField>(models).controller!.text;
      expect(pinnedModels, kPinnedClineModels.join('\n'));
      expect(pinnedModels, isNot(contains('provider-specific-model')));

      await selectConnector(tester, 'cline');
      expect(tester.widget<TextField>(models).controller!.text, pinnedModels);
    },
  );

  testWidgets('a second preset account gets a unique name and saves once', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await service.saveAccount(
      LlmAccount(
        id: 'first',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Groq',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await searchPicker(tester, 'groq');
    await tester.tap(find.byKey(const ValueKey('llm_service_preset_groq')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'second-key');
    credentials.pendingWrite = Completer<void>();
    await tester.tap(saveAction());
    await tester.pump();
    expect(tester.widget<FilledButton>(saveAction()).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '取消'))
        .onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.tapAt(tester.getCenter(saveAction()));
    credentials.pendingWrite!.complete();
    await tester.pumpAndSettle();
    expect((await service.listAccounts()).map((a) => a.displayName),
        unorderedEquals(['Groq', 'Groq 2']));
    expect(credentials.values, hasLength(1));
    await tester.tap(find.text('管理模型目录'));
    await tester.pumpAndSettle();
    expect(find.text('Groq 2'), findsWidgets);
    expect(find.text('刷新目录'), findsOneWidget);
  });

  testWidgets('empty preset key focuses the input and clears the error on correction', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await searchPicker(tester, 'groq');
    await tester.tap(find.byKey(const ValueKey('llm_service_preset_groq')));
    await tester.pumpAndSettle();
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    expect(await service.listAccounts(), isEmpty);
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue);
    expect(find.text('输入 API 密钥'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'synthetic-key');
    await tester.pumpAndSettle();
    expect(find.text('输入 API 密钥'), findsNothing);
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    expect((await service.listAccounts()).single.displayName, 'Groq');
  });

  testWidgets('custom setup requires a URL and persists the chosen protocol', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await openRoutes(tester, 'openai-compatibility');
    await tester.tap(find.byKey(const ValueKey('llm_route_none')));
    await tester.pumpAndSettle();
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    expect(await service.listAccounts(), isEmpty);
    expect(tester.widget<EditableText>(find.byType(EditableText))
        .focusNode.hasFocus, isTrue);
    expect(tester.widget<TextField>(find.byType(TextField)).decoration!.errorText,
        isNotEmpty);
    for (final invalid in ['example.test/v1', 'ftp://example.test/v1', 'https:///v1']) {
      await tester.enterText(find.byType(TextField), invalid);
      await tester.tap(saveAction());
      await tester.pumpAndSettle();
      expect(await service.listAccounts(), isEmpty);
      expect(tester.widget<TextField>(find.byType(TextField)).decoration!.errorText,
          isNotEmpty);
    }
    await tester.enterText(find.byType(TextField), 'https://example.test/v1');
    final protocol = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(protocol);
    await tester.tap(protocol);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OpenAI Responses').last);
    await tester.pumpAndSettle();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.ensureVisible(protocol);
    await tester.pump();
    expect(find.text('OpenAI Responses'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    final saved = (await service.listAccounts()).single;
    expect(saved.endpointConfig['apiProtocol'], 'openai.responses');
    expect(saved.endpointConfig['baseUrl'], 'https://example.test/v1');
  });

  testWidgets('compact preset retains key across failed save and retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: LlmAccountManagementPage(
          gateway: _testGateway(service),
          onConfigurationChanged: () async => throw StateError('sync failed'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await searchPicker(tester, 'groq');
    await tester.tap(find.byKey(const ValueKey('llm_service_preset_groq')));
    await tester.pumpAndSettle();
    final key = find.byType(TextField);
    expect(key, findsOneWidget);
    await tester.enterText(key, 'draft-key');
    preferences.failNextSet = true;
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(key).controller!.text, 'draft-key');
    expect(await service.listAccounts(), isEmpty);
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    expect((await service.listAccounts()).single.displayName, 'Groq');
    expect(find.text('账号已保存，但同步失败。请检查设置。'), findsOneWidget);
    expect(find.text('Groq'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('generated name follows preset and custom clears old host', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    Future<void> choose(String value) => selectPreset(tester, value);

    String name() => tester.widget<TextField>(find.byType(TextField).first)
        .controller!.text;
    await choose('groq');
    expect(name(), 'Groq');
    await tester.enterText(find.byType(TextField).first, '');
    await tester.tap(find.byKey(const ValueKey('llm_account_details')));
    await tester.pumpAndSettle();
    await tester.tap(saveAction());
    await tester.pumpAndSettle();
    expect(find.text('请输入账号名称。'), findsOneWidget);
    expect(tester.widget<EditableText>(find.byType(EditableText).first)
        .focusNode.hasFocus, isTrue);
    await choose('fireworks');
    expect(name(), contains('Fireworks'));
    final endpoint = tester
        .widget<TextField>(find.byType(TextField).at(1))
        .controller!;
    expect(endpoint.text, contains('api.fireworks.ai'));
    await tester.enterText(find.byType(TextField).first, 'Personal');
    await choose('');
    expect(name(), 'Personal');
    expect(endpoint.text, isEmpty);
    await selectConnector(tester, 'qwen-cloud');
    await selectConnector(tester, 'amazon-q');
    expect(
      tester.widgetList<TextField>(find.byType(TextField))
          .map((field) => field.controller?.text),
      contains('us-east-1'),
    );
  });

  testWidgets('switching provider presets clears the credential draft', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Preset switch');

    final credential = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.obscureText,
    );
    await tester.ensureVisible(credential);
    await tester.enterText(credential, 'old-preset-secret');
    await selectPreset(tester, 'fireworks');
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(credential).controller!.text, isEmpty);
    await tester.enterText(credential, 'fireworks-secret');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.endpointConfig['providerPresetId'], 'fireworks');
    expect(await service.readCredential(saved.id), 'fireworks-secret');
  });

  testWidgets('switching Qoder auth type clears the credential draft', (
    tester,
  ) async {
    var clipboardRead = Completer<Object?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') return clipboardRead.future;
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Qoder auth switch');

    await selectConnector(tester, 'qoder', 'api_key');
    await tester.pumpAndSettle();

    final credential = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.obscureText,
    );
    await tester.ensureVisible(credential);
    await tester.enterText(credential, 'old-qoder-api-key');
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_account_paste_credential')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_account_paste_credential')));
    await tester.pump();
    await selectConnector(tester, 'qoder', 'pat');
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(credential).controller!.text, isEmpty);
    clipboardRead.complete({'text': 'late-qoder-api-key'});
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(credential).controller!.text, isEmpty);
    clipboardRead = Completer<Object?>();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_account_paste_credential')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_account_paste_credential')));
    await tester.pump();
    await tester.enterText(credential, 'pt-new-qoder-pat');
    clipboardRead.complete({'text': 'stale-qoder-paste'});
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(credential).controller!.text, 'pt-new-qoder-pat');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'qoder');
    expect(saved.authType, 'pat');
    expect(await service.readCredential(saved.id), 'pt-new-qoder-pat');
  });

  testWidgets('invalid pasted Vertex JSON is rejected before saving', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            return {'text': '{"client_email":"","private_key":"bad"}'};
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Invalid Vertex key');
    await selectConnector(tester, 'vertex');
    await selectConnector(tester, 'vertex', 'service_account');
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('llm_account_paste_credential')),
    );
    await tester.tap(find.byKey(const ValueKey('llm_account_paste_credential')));
    await tester.pumpAndSettle();

    final validationMessage = find.textContaining('not valid credential JSON');
    expect(validationMessage, findsOneWidget);
    expect(tester.getRect(validationMessage).bottom, lessThanOrEqualTo(640));
    expect((await service.listAccounts()), isEmpty);
  });

  testWidgets('pasting another Vertex JSON updates only auto-filled project IDs', (
    tester,
  ) async {
    var pastedJson = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') return {'text': pastedJson};
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: _testGateway(service))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Vertex key import');
    await selectConnector(tester, 'vertex');
    await selectConnector(tester, 'vertex', 'service_account');
    await tester.pumpAndSettle();
    final projectId = find.byType(TextField).at(3);
    final paste = find.byKey(const ValueKey('llm_account_paste_credential'));

    pastedJson = jsonEncode({...kVertexTestServiceAccount, 'project_id': 'project-a'});
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(projectId).controller!.text, 'project-a');

    pastedJson = jsonEncode({...kVertexTestServiceAccount, 'project_id': 'project-b'});
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(projectId).controller!.text, 'project-b');

    final credential = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.obscureText,
    );
    await tester.enterText(
      credential,
      jsonEncode({...kVertexTestServiceAccount, 'project_id': 'project-d'}),
    );
    expect(tester.widget<TextField>(projectId).controller!.text, 'project-d');
    await tester.enterText(credential, '   ');
    expect(tester.widget<TextField>(projectId).controller!.text, isEmpty);
    await tester.enterText(
      credential,
      jsonEncode({...kVertexTestServiceAccount, 'project_id': 'project-d'}),
    );
    expect(tester.widget<TextField>(projectId).controller!.text, 'project-d');

    await selectConnector(tester, 'vertex', 'api_key');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(projectId).controller!.text, isEmpty);
    await selectConnector(tester, 'vertex', 'service_account');
    await tester.pumpAndSettle();
    pastedJson = jsonEncode({...kVertexTestServiceAccount, 'project_id': 'project-c'});
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(projectId).controller!.text, 'project-c');

    await tester.enterText(projectId, 'manual-project');
    pastedJson = jsonEncode({...kVertexTestServiceAccount, 'project_id': 'project-e'});
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(projectId).controller!.text, 'manual-project');
  });

  testWidgets('OpenAI-compatible account offers named API presets', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    expect(
      llmOpenAiProviderPresets.map((item) => item.id),
      containsAll([
        'agentrouter',
        'ai21',
        'aimlapi',
        'alibaba',
        'alibaba-cn',
        'agnes-cn',
        'arcee-ai',
        'ainative',
        'ainetcafe',
        'aion',
        'ant-ling',
        'anyapi',
        'apmix',
        'auriko',
        'baichuan',
        'baidu',
        'baseten',
        'bigmodel',
        'bazaarlink',
        'beatapi',
        'chenzk',
        'dahl',
        'cheaperinference',
        'byteplus',
        'cerebras',
        'chutes',
        'deepinfra',
        'doubao',
        'fireworks',
        'groq',
        'huggingface',
        'iflytek',
        'internlm',
        'mistral',
        'novita',
        'nvidia',
        'siliconflow',
        'stepfun-cn',
        'stepfun-international',
        'together',
        'yi',
        'freeaiapikey',
        'freeinference',
        'freemodel-dev',
        'freetheai',
        'friendliai',
        'galadriel',
        'greenpt',
        'hcnsec',
        'helixmind',
        'helyxai',
        'heroku',
        'hyperbolic',
      ]),
    );
    await selectPreset(tester, 'fireworks');
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Fireworks AI',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      'https://api.fireworks.ai/inference/v1/chat/completions',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      contains('accounts/fireworks/models/deepseek-v4-flash'),
    );
  });

  testWidgets('AgentRouter preset creates an API-key account with defaults', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    await selectPreset(tester, 'agentrouter');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      'agentrouter-test-key',
    );

    expect(tester.widget<TextField>(find.widgetWithText(
      TextField, 'https://agentrouter.org/v1/messages',
    )).enabled, isFalse);
    expect(
      tester
          .widget<TextField>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TextField &&
                  widget.decoration?.labelText == '端点地址（连接器需要时填写）',
            ),
          )
          .controller!
          .text,
      'https://agentrouter.org/v1/messages',
    );
    expect(
      tester
          .widget<TextField>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TextField &&
                  widget.decoration?.labelText == '上游模型与能力',
            ),
          )
          .controller!
          .text,
      'claude-opus-4-8,reasoning\n'
      'claude-opus-5,reasoning\n'
      'gpt-5.6-sol',
    );
    final defaultProtocol = tester.widget<DropdownButtonFormField<String>>(
      find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.key == const ValueKey('llm_account_protocol'),
      ),
    );
    expect(defaultProtocol.initialValue, 'anthropic.messages');
    final modelProtocol = tester.widget<DropdownButtonFormField<String>>(
      find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == '模型 API 协议',
      ),
    );
    expect(modelProtocol.initialValue, '');
    modelProtocol.onChanged!('openai.responses');
    await tester.pumpAndSettle();

    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'openai-compatibility');
    expect(saved.authType, 'api_key');
    expect(saved.endpointConfig['providerPresetId'], 'agentrouter');
    expect(saved.endpointConfig['apiProtocol'], 'anthropic.messages');
    expect(
      saved.endpointConfig['baseUrl'],
      'https://agentrouter.org/v1/messages',
    );
    expect(saved.endpointConfig['apiKeyHeader'], 'x-api-key');
    expect(saved.endpointConfig['apiKeyScheme'], isEmpty);
    expect(saved.endpointConfig['modelsUrl'], isNull);
    expect(saved.models.map((model) => model.upstreamModelId), [
      'claude-opus-4-8',
      'claude-opus-5',
      'gpt-5.6-sol',
    ]);
    expect(
      saved.models.first.config['apiProtocolOverride'],
      'openai.responses',
    );
    expect(await service.readCredential(saved.id), 'agentrouter-test-key');
  });

  testWidgets(
    'GigaChat preset stores its API key securely and seeds source models',
    (tester) async {
      final credentials = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: credentials,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();

      await selectPreset(tester, 'gigachat');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && fieldLabel(widget) == '凭据',
        ),
        'gigachat-test-key',
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final saved = (await service.listAccounts()).single;
      expect(saved.connectorType, 'openai-compatibility');
      expect(saved.endpointConfig['providerPresetId'], 'gigachat');
      expect(saved.endpointConfig['apiProtocol'], 'openai.chat_completions');
      expect(
        saved.endpointConfig['baseUrl'],
        'https://gigachat.devices.sberbank.ru/api/v1',
      );
      expect(
        saved.models.map((model) => model.upstreamModelId),
        orderedEquals(['GigaChat-2-Max', 'GigaChat-2-Pro', 'GigaChat-2-Lite']),
      );
      expect(
        saved.models.map((model) => model.config['apiProtocolOverride']),
        everyElement(isNull),
      );
      expect(credentials.values.values, ['gigachat-test-key']);
    },
  );

  testWidgets('Dahl preset seeds the manual API-key account defaults', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    await selectPreset(tester, 'dahl');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      'dahl-test-key',
    );

    expect(
      tester
          .widget<TextField>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TextField &&
                  widget.decoration?.labelText == '端点地址（连接器需要时填写）',
            ),
          )
          .controller!
          .text,
      'https://inference.dahl.global/v1/chat/completions',
    );
    final models = tester
        .widget<TextField>(
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.labelText == '上游模型与能力',
          ),
        )
        .controller!
        .text;
    expect(models, 'MiniMaxAI/MiniMax-M2.7\nmoonshotai/Kimi-K2.6');

    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'openai-compatibility');
    expect(saved.endpointConfig['providerPresetId'], 'dahl');
    expect(saved.endpointConfig['apiProtocol'], 'openai.chat_completions');
    expect(
      saved.endpointConfig['baseUrl'],
      'https://inference.dahl.global/v1/chat/completions',
    );
    expect(saved.endpointConfig['modelsUrl'], isNull);
    expect(saved.models.map((model) => model.upstreamModelId), [
      'MiniMaxAI/MiniMax-M2.7',
      'moonshotai/Kimi-K2.6',
    ]);
    expect(saved.models.map((model) => model.capabilities), [
      {'contextLength': 200000},
      {'contextLength': 200000},
    ]);
    expect(credentials.values.values, ['dahl-test-key']);
    expect(saved.endpointConfig.toString(), isNot(contains('dahl-test-key')));
  });

  testWidgets(
    'preset switches apply defaults without replacing explicit model overrides',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'cheaperinference-preset-switch',
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'Fireworks account',
          endpointConfig: const {
            'baseUrl': 'https://api.fireworks.ai/inference/v1/chat/completions',
            'apiProtocol': 'openai.chat_completions',
            'providerPresetId': 'fireworks',
          },
          models: const [
            LlmUpstreamModel(
              id: 'custom-gpt-5.4',
              upstreamModelId: 'gpt-5.4',
              displayName: 'GPT 5.4',
            ),
            LlmUpstreamModel(
              id: 'custom-gpt-5.4-mini',
              upstreamModelId: 'gpt-5.4-mini',
              displayName: 'GPT 5.4 mini',
              config: {'apiProtocolOverride': 'openai.chat_completions'},
            ),
          ],
        ),
        secret: 'existing-fireworks-key',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();

      await selectPreset(tester, 'cheaperinference');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && fieldLabel(widget) == '凭据',
        ),
        'new-cheaperinference-key',
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final saved = (await service.listAccounts()).single;
      expect(
        saved.models
            .singleWhere((model) => model.upstreamModelId == 'gpt-5.4')
            .config['apiProtocolOverride'],
        'openai.responses',
      );
      expect(
        saved.models
            .singleWhere((model) => model.upstreamModelId == 'gpt-5.4-mini')
            .config['apiProtocolOverride'],
        'openai.chat_completions',
      );

      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await selectPreset(tester, 'bazaarlink');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && fieldLabel(widget) == '凭据',
        ),
        'new-bazaarlink-key',
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final switchedAway = (await service.listAccounts()).single;
      final defaultModel = switchedAway.models.singleWhere(
        (model) => model.upstreamModelId == 'gpt-5.4',
      );
      expect(defaultModel.config['apiProtocolOverride'], isNull);
      expect(defaultModel.config['apiProtocolOverrideSource'], isNull);
      expect(
        switchedAway.models
            .singleWhere((model) => model.upstreamModelId == 'gpt-5.4-mini')
            .config['apiProtocolOverride'],
        'openai.chat_completions',
      );
    },
  );

  testWidgets(
    'switching from CheaperInference to a custom endpoint clears inherited defaults',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'cheaperinference-custom-switch',
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'CheaperInference',
          endpointConfig: const {
            'baseUrl': 'https://api.cheaperinference.com/v1/chat/completions',
            'modelsUrl': 'https://api.cheaperinference.com/v1/models',
            'apiProtocol': 'openai.chat_completions',
            'providerPresetId': 'cheaperinference',
          },
          models: const [
            LlmUpstreamModel(
              id: 'custom-switch-gpt-5.4',
              upstreamModelId: 'gpt-5.4',
              displayName: 'GPT 5.4',
              config: {
                'apiProtocolOverride': 'openai.responses',
                'apiProtocolOverrideSource': 'provider-preset-default',
              },
            ),
            LlmUpstreamModel(
              id: 'custom-switch-gpt-5.4-mini',
              upstreamModelId: 'gpt-5.4-mini',
              displayName: 'GPT 5.4 mini',
              config: {'apiProtocolOverride': 'openai.chat_completions'},
            ),
          ],
        ),
        secret: 'existing-cheaperinference-key',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();

      await selectPreset(tester, '');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).at(1),
        'https://example.test/v1',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && fieldLabel(widget) == '凭据',
        ),
        'custom-endpoint-key',
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final saved = (await service.listAccounts()).single;
      expect(saved.endpointConfig.containsKey('providerPresetId'), isFalse);
      expect(
        saved.models
            .singleWhere((model) => model.upstreamModelId == 'gpt-5.4')
            .config['apiProtocolOverride'],
        isNull,
      );
      expect(
        saved.models
            .singleWhere((model) => model.upstreamModelId == 'gpt-5.4')
            .config['apiProtocolOverrideSource'],
        isNull,
      );
      expect(
        saved.models
            .singleWhere((model) => model.upstreamModelId == 'gpt-5.4-mini')
            .config['apiProtocolOverride'],
        'openai.chat_completions',
      );
    },
  );

  const routerUrl = 'https://openrouter.ai/api/v1/chat/completions';
  const otherUrl = 'https://example.test/v1/chat/completions';
  for (final (source, target) in [(routerUrl, otherUrl), (otherUrl, routerUrl)]) {
    testWidgets('changing host from $source requires a replacement key',
        (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'change-host',
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'Compatible account',
          endpointConfig: {
            'baseUrl': source,
            'apiProtocol': 'openai.chat_completions',
          },
          models: const [],
        ),
        secret: 'existing-key',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, source), target);
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();
      expect(find.text('请输入凭据。'), findsOneWidget);
      expect((await service.listAccounts()).single.endpointConfig['baseUrl'],
          source);
    });
  }

  testWidgets('changing OpenAI provider preset requires a replacement key', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'preset-key-change',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Fireworks account',
        endpointConfig: const {
          'baseUrl': 'https://api.fireworks.ai/inference/v1/chat/completions',
          'apiProtocol': 'openai.chat_completions',
          'providerPresetId': 'fireworks',
        },
        models: const [
          LlmUpstreamModel(
            id: 'fireworks-model',
            upstreamModelId: 'accounts/fireworks/models/deepseek-v4-flash',
            displayName: 'DeepSeek V4 Flash',
            capabilities: {'reasoning': true},
            config: {'catalogSource': 'pinned-provider-preset'},
          ),
        ],
      ),
      secret: 'existing-fireworks-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    final modelsField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
    );
    modelsField.controller!.text += '\nuser-owned-model,reasoning';

    await selectPreset(tester, 'bytez');
    await tester.pumpAndSettle();
    final modelLines = tester
        .widget<TextField>(
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.labelText == '上游模型与能力',
          ),
        )
        .controller!
        .text;
    expect(modelLines, contains('user-owned-model,reasoning'));
    expect(modelLines, contains('meta-llama/Llama-3.3-70B-Instruct'));
    expect(modelLines, isNot(contains('accounts/fireworks/models/')));
    expect(
      modelLines
          .split('\n')
          .where((line) => line.startsWith('user-owned-model')),
      hasLength(1),
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    expect(find.text('请输入凭据。'), findsOneWidget);
    expect(
      await service.readCredential('preset-key-change'),
      'existing-fireworks-key',
    );
    expect(
      (await service.listAccounts()).single.endpointConfig['providerPresetId'],
      'fireworks',
    );

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      'new-bytez-key',
    );
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.endpointConfig['providerPresetId'], 'bytez');
    expect(
      saved.endpointConfig['baseUrl'],
      'https://api.bytez.com/models/v2/openai/v1/chat/completions',
    );
    expect(saved.endpointConfig.containsKey('modelsUrl'), isFalse);
    expect(await service.readCredential('preset-key-change'), 'new-bytez-key');
    expect(
      saved.models
          .singleWhere((model) => model.upstreamModelId == 'user-owned-model')
          .displayName,
      'user-owned-model',
    );
    expect(
      saved.models.map((model) => model.upstreamModelId),
      containsAll([
        'meta-llama/Llama-3.3-70B-Instruct',
        'mistralai/Mistral-7B-Instruct-v0.3',
        'Qwen/Qwen2.5-72B-Instruct',
        'user-owned-model',
      ]),
    );
  });

  testWidgets('switching to an M37 preset refreshes its models and key', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'm37-preset-switch',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Baidu account',
        endpointConfig: const {
          'baseUrl': 'https://qianfan.baidubce.com/v2/chat/completions',
          'apiProtocol': 'openai.chat_completions',
          'providerPresetId': 'baidu',
          'customHeader': 'retained',
        },
        models: const [
          LlmUpstreamModel(
            id: 'm37-preset-switch:ernie-5.1',
            upstreamModelId: 'ernie-5.1',
            displayName: 'ERNIE 5.1',
            capabilities: {'contextLength': 131072},
            config: {'catalogSource': 'pinned-provider-preset'},
          ),
          LlmUpstreamModel(
            id: 'm37-preset-switch:agnes-2.0-flash',
            upstreamModelId: 'agnes-2.0-flash',
            displayName: 'Agnes 2.0 Flash',
            capabilities: {'reasoning': true, 'toolCalling': true},
          ),
          LlmUpstreamModel(
            id: 'm37-preset-switch:custom-model',
            upstreamModelId: 'custom-model',
            displayName: 'My custom model',
            capabilities: {'vision': true},
          ),
        ],
      ),
      secret: 'old-baidu-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    await selectPreset(tester, 'agnes-cn');
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      'https://api.agnes-ai.cn/v1/chat/completions',
    );
    final modelsField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
    );
    expect(modelsField.controller!.text, contains('agnes-2.0-flash'));
    expect(modelsField.controller!.text, contains('custom-model'));
    expect(modelsField.controller!.text, isNot(contains('ernie-5.1')));
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    expect(find.text('请输入凭据。'), findsOneWidget);
    expect(await service.readCredential('m37-preset-switch'), 'old-baidu-key');
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      'new-agnes-key',
    );
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.endpointConfig['providerPresetId'], 'agnes-cn');
    expect(
      saved.endpointConfig['baseUrl'],
      'https://api.agnes-ai.cn/v1/chat/completions',
    );
    expect(
      saved.endpointConfig['modelsUrl'],
      'https://api.agnes-ai.cn/v1/models',
    );
    expect(saved.endpointConfig['customHeader'], 'retained');
    expect(saved.endpointConfig['apiProtocol'], 'openai.chat_completions');
    expect(await service.readCredential(saved.id), 'new-agnes-key');
    expect(
      saved.models.map((model) => model.upstreamModelId),
      contains('custom-model'),
    );
    expect(
      saved.models.map((model) => model.upstreamModelId),
      contains('agnes-2.0-flash'),
    );
    expect(
      saved.models.map((model) => model.upstreamModelId),
      isNot(contains('ernie-5.1')),
    );
    final agnes = saved.models.singleWhere(
      (model) => model.upstreamModelId == 'agnes-2.0-flash',
    );
    expect(agnes.capabilities['contextLength'], 262144);
    expect(agnes.capabilities['maxOutputTokens'], 65536);
    expect(agnes.capabilities['reasoning'], isTrue);
    expect(agnes.capabilities['supportedThinkingEfforts'], [
      'none',
      'low',
      'medium',
      'high',
      'max',
    ]);
    expect(agnes.capabilities.containsKey('vision'), isFalse);
    expect(agnes.capabilities['toolCalling'], isTrue);
  });

  testWidgets('switching to an M39 preset refreshes its models and key', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'm39-preset-switch',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'DeepInfra account',
        endpointConfig: const {
          'baseUrl': 'https://api.deepinfra.com/v1/openai/chat/completions',
          'apiProtocol': 'openai.chat_completions',
          'providerPresetId': 'deepinfra',
          'customHeader': 'retained',
        },
        models: const [
          LlmUpstreamModel(
            id: 'm39-preset-switch:deepseek-v4-flash',
            upstreamModelId: 'deepseek-ai/DeepSeek-V4-Flash',
            displayName: 'DeepSeek V4 Flash',
            capabilities: {'contextLength': 131072},
            config: {'catalogSource': 'pinned-provider-preset'},
          ),
          LlmUpstreamModel(
            id: 'm39-preset-switch:custom-model',
            upstreamModelId: 'custom-model',
            displayName: 'My custom model',
            capabilities: {'vision': true},
            config: {'apiProtocolOverride': 'anthropic.messages'},
          ),
        ],
      ),
      secret: 'old-deepinfra-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    await selectPreset(tester, 'daoxe');
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      'https://api.daoxe.com/v1/chat/completions',
    );
    final modelsField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
    );
    expect(modelsField.controller!.text, contains('claude-sonnet-4-6'));
    expect(modelsField.controller!.text, contains('custom-model'));
    expect(
      modelsField.controller!.text,
      isNot(contains('deepseek-ai/DeepSeek-V4-Flash')),
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    expect(find.text('请输入凭据。'), findsOneWidget);
    expect(
      await service.readCredential('m39-preset-switch'),
      'old-deepinfra-key',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      'new-daoxe-key',
    );
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'openai-compatibility');
    expect(saved.endpointConfig['providerPresetId'], 'daoxe');
    expect(
      saved.endpointConfig['baseUrl'],
      'https://api.daoxe.com/v1/chat/completions',
    );
    expect(
      saved.endpointConfig['modelsUrl'],
      'https://api.daoxe.com/v1/models',
    );
    expect(saved.endpointConfig['customHeader'], 'retained');
    expect(saved.endpointConfig['apiProtocol'], 'openai.chat_completions');
    expect(await service.readCredential(saved.id), 'new-daoxe-key');
    expect(
      saved.models.map((model) => model.upstreamModelId),
      contains('custom-model'),
    );
    expect(
      saved.models.map((model) => model.upstreamModelId),
      contains('claude-sonnet-4-6'),
    );
    expect(
      saved.models.map((model) => model.upstreamModelId),
      isNot(contains('deepseek-ai/DeepSeek-V4-Flash')),
    );
    final daoxeModel = saved.models.singleWhere(
      (model) => model.upstreamModelId == 'claude-sonnet-4-6',
    );
    expect(daoxeModel.capabilities, isEmpty);
    expect(
      saved.models
          .singleWhere((model) => model.upstreamModelId == 'custom-model')
          .config['apiProtocolOverride'],
      'anthropic.messages',
    );
  });

  testWidgets('switching to an M40 preset refreshes its models and key', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'm40-preset-switch',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Fireworks account',
        endpointConfig: const {
          'baseUrl': 'https://api.fireworks.ai/inference/v1/chat/completions',
          'modelsUrl': 'https://api.fireworks.ai/v1/accounts/fireworks/models?filter=supports_serverless=true',
          'apiProtocol': 'openai.chat_completions',
          'providerPresetId': 'fireworks',
          'customHeader': 'retained',
        },
        models: const [
          LlmUpstreamModel(
            id: 'm40-preset-switch:accounts/fireworks/models/deepseek-v4-flash',
            upstreamModelId: 'accounts/fireworks/models/deepseek-v4-flash',
            displayName: 'DeepSeek V4 Flash',
            capabilities: {'reasoning': true},
            config: {'catalogSource': 'pinned-provider-preset'},
          ),
          LlmUpstreamModel(
            id: 'm40-preset-switch:custom-model',
            upstreamModelId: 'custom-model',
            displayName: 'My custom model',
            capabilities: {'vision': true},
            config: {'apiProtocolOverride': 'anthropic.messages'},
          ),
        ],
      ),
      secret: 'old-fireworks-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    await selectPreset(tester, 'heroku');
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      'https://us.inference.heroku.com/v1/chat/completions',
    );
    final modelsField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
    );
    expect(modelsField.controller!.text, contains('claude-opus-4-7'));
    expect(modelsField.controller!.text, contains('custom-model'));
    expect(
      modelsField.controller!.text,
      isNot(contains('accounts/fireworks/models/deepseek-v4-flash')),
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    expect(find.text('请输入凭据。'), findsOneWidget);
    expect(
      await service.readCredential('m40-preset-switch'),
      'old-fireworks-key',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      'new-heroku-key',
    );
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'openai-compatibility');
    expect(saved.endpointConfig['providerPresetId'], 'heroku');
    expect(
      saved.endpointConfig['baseUrl'],
      'https://us.inference.heroku.com/v1/chat/completions',
    );
    expect(saved.endpointConfig.containsKey('modelsUrl'), isFalse);
    expect(saved.endpointConfig['customHeader'], 'retained');
    expect(saved.endpointConfig['apiProtocol'], 'openai.chat_completions');
    expect(await service.readCredential(saved.id), 'new-heroku-key');
    expect(
      saved.models.map((model) => model.upstreamModelId),
      contains('custom-model'),
    );
    expect(
      saved.models.map((model) => model.upstreamModelId),
      contains('claude-opus-4-7'),
    );
    expect(
      saved.models.map((model) => model.upstreamModelId),
      isNot(contains('accounts/fireworks/models/deepseek-v4-flash')),
    );
    final herokuModel = saved.models.singleWhere(
      (model) => model.upstreamModelId == 'claude-opus-4-7',
    );
    expect(herokuModel.capabilities, isEmpty);
    final customModel = saved.models.singleWhere(
      (model) => model.upstreamModelId == 'custom-model',
    );
    expect(customModel.capabilities, {'vision': true});
    expect(customModel.config['apiProtocolOverride'], 'anthropic.messages');
  });

  testWidgets('Trae offers token import and in-app SOLO sign-in', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    await selectConnector(tester, 'trae');

    final login = find.text('登录 Trae SOLO');
    await tester.ensureVisible(login);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(find.text('Built-in browser'), findsOneWidget);
    expect(find.text('System browser'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('Continue'), findsNothing);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(find.text('Choose sign-in browser'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(find.text('Trae Cloud-IDE-JWT'), findsOneWidget);
    expect(
      find.text(
        '粘贴 JWT 本身或完整的 “Cloud-IDE-JWT <token>” 请求头值。导入令牌不会自动刷新；应用内 Trae 登录的凭据会在到期时自动刷新。',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'switching StepFun regions requires a new key and saves selected defaults',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'stepfun-regional-key-change',
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'StepFun account',
          endpointConfig: const {
            'baseUrl': 'https://api.stepfun.com/v1/chat/completions',
            'modelsUrl': 'https://api.stepfun.com/v1/models',
            'apiProtocol': 'openai.chat_completions',
            'providerPresetId': 'stepfun-cn',
          },
          models: const [
            LlmUpstreamModel(
              id: 'stepfun-regional-key-change:step-5-preview',
              upstreamModelId: 'step-5-preview',
              displayName: 'Step 5 Preview',
              capabilities: {
                'contextLength': 65536,
                'reasoning': true,
                'vision': true,
                'toolCalling': true,
              },
              config: {'apiProtocolOverride': 'anthropic.messages'},
            ),
          ],
        ),
        secret: 'old-china-key',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();

      await selectPreset(tester, 'stepfun-international');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'https://api.stepfun.ai/v1/chat/completions',
      );
      final modelsField = tester.widget<TextField>(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == '上游模型与能力',
        ),
      );
      expect(
        modelsField.controller!.text,
        contains('step-5-preview,reasoning,vision,toolCalling'),
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      expect(find.text('请输入凭据。'), findsOneWidget);
      expect(
        await service.readCredential('stepfun-regional-key-change'),
        'old-china-key',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && fieldLabel(widget) == '凭据',
        ),
        'new-international-key',
      );
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final saved = (await service.listAccounts()).single;
      expect(saved.endpointConfig['providerPresetId'], 'stepfun-international');
      expect(
        saved.endpointConfig['baseUrl'],
        'https://api.stepfun.ai/v1/chat/completions',
      );
      expect(saved.endpointConfig.containsKey('modelsUrl'), isFalse);
      expect(saved.endpointConfig['apiProtocol'], 'openai.chat_completions');
      final stepFive = saved.models.singleWhere(
        (model) => model.upstreamModelId == 'step-5-preview',
      );
      expect(stepFive.capabilities['contextLength'], 1024000);
      expect(stepFive.capabilities['supportedThinkingEfforts'], [
        'low',
        'medium',
        'high',
      ]);
      expect(stepFive.config['apiProtocolOverride'], 'anthropic.messages');
      expect(await service.readCredential(saved.id), 'new-international-key');
    },
  );

  test(
    'Cursor OAuth fallback models preserve inline vision metadata',
    () async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final dio = Dio()
        ..httpClientAdapter = _FunctionalAdapter((options) async {
          expect(options.uri.path, '/auth/poll');
          return ResponseBody.fromString(
            jsonEncode({
              'accessToken': 'cursor-access-token',
              'refreshToken': 'cursor-refresh-token',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
      final gateway = _testGateway(service, oauthDio: dio);
      final authorization = await gateway.oauthAuthorization
          .beginCursorAuthorization(
            AiGatewayAccount(
              id: 'cursor-vision-oauth',
              connectorType: 'cursor',
              authType: 'oauth',
              displayName: 'Cursor',
            ),
          );

      final account = await authorization.completed;
      expect(account.models, isNotEmpty);
      expect(
        account.models.every((model) => model.capabilities['vision'] == true),
        isTrue,
      );
      expect(
        account.models.first.config['imageInputSupport'],
        contains('Inline PNG, JPEG, GIF, or WebP data only'),
      );
    },
  );

  testWidgets('Cline and ClinePass expose separate OAuth and API-key choices', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final gateway = _testGateway(service);
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    for (final (connectorId, expectedLabels) in [
      ('cline', ['Cline WorkOS OAuth', 'Cline API Key']),
      ('clinepass', ['ClinePass via Cline OAuth', 'ClinePass API Key']),
    ]) {
      await openRoutes(tester, connectorId);
      expect(find.byKey(const ValueKey('llm_route_api_key')), findsOneWidget);
      expect(find.byKey(const ValueKey('llm_route_oauth')), findsOneWidget);
      await tester.pumpAndSettle();
      for (final label in expectedLabels) {
        expect(find.text(label), findsWidgets);
      }
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'UncloseAI defaults to no auth and exposes its optional key mode',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();

      await selectConnector(tester, 'uncloseai');

      expectAuth('none');
      final endpoint = tester
          .widgetList<TextField>(find.byType(TextField))
          .firstWhere(
            (field) =>
                field.decoration?.labelText ==
                'UncloseAI 使用固定 OpenAI Chat Completions 端点',
          );
      expect(endpoint.enabled, isFalse);
      expect(endpoint.controller?.text, 'https://hermes.ai.unturf.com/v1');
      expect(find.text('无需 API key；可选 key 仅用于身份标识。'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('llm_connector_picker_open')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('llm_connector_picker_search')),
        'uncloseai',
      );
      await tester.pumpAndSettle();
      await openRoutes(tester, 'uncloseai');
      await chooseAuth(tester, 'api_key');
      await tester.pumpAndSettle();
      expectAuth('api_key');
    },
  );

  testWidgets(
    'Openference OAuth and API-key accounts are distinct in the editor',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final gateway = _testGateway(service);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.linux),
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LlmAccountManagementPage(gateway: gateway),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();

      final oauthProvider = gateway.providerCatalog.findProvider(
        'openference',
      )!;
      final apiProvider = gateway.providerCatalog.findProvider(
        'openference-api',
      )!;
      expect(oauthProvider.displayName, 'Openference');
      expect(oauthProvider.supportedAuthTypes, {'oauth'});
      expect(apiProvider.displayName, 'Openference API');
      expect(apiProvider.supportedAuthTypes, {'api_key'});
      expect(oauthProvider.supportsChatAdapter, isTrue);
      expect(apiProvider.supportsChatAdapter, isTrue);

      await selectConnector(tester, 'openference');
      expect(
        find.text('可用模型取决于 Openference 账号计划；离线模型目录不代表已获授权。'),
        findsOneWidget,
      );
      expect(find.text('ChatAdapter 暂不支持此连接器。'), findsNothing);
      expectAuth('oauth');

      await selectConnector(tester, 'openference-api');
      expectAuth('api_key');
      expect(find.text('Openference API Key'), findsOneWidget);
    },
  );

  testWidgets('Auggie account is local, named, and credential-free', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    final gateway = _testGateway(service);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(gateway: gateway),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);

    await tester.enterText(find.byType(TextField).first, 'Workstation Auggie');
    await selectConnector(tester, 'auggie');

    expectAuth('none');
    expect(find.text('Auggie API Key'), findsNothing);
    final modelField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == '上游模型与能力',
    );
    expect(
      tester.widget<TextField>(modelField).controller!.text,
      contains('sonnet4.6'),
    );

    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'auggie');
    expect(saved.authType, 'none');
    expect(saved.displayName, 'Workstation Auggie');
    expect(saved.credentialRef, isNull);
    expect(credentials.values, isEmpty);
  });

  testWidgets('Codex App Server account stays local and credential-free', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Local Codex');

    await selectConnector(tester, 'codex-app-server');

    expectAuth('none');
    expect(find.textContaining('codex login'), findsWidgets);
    expect(find.textContaining('Codex CLI'), findsWidgets);
    final checkCodexButton = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('llm_local_cli_check_codex')),
    );
    expect(checkCodexButton.onPressed, isNull);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText?.contains('端点地址') == true,
      ),
      findsNothing,
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'codex-app-server');
    expect(saved.authType, 'none');
    expect(saved.displayName, 'Local Codex');
    expect(saved.credentialRef, isNull);
    expect(
      saved.endpointConfig,
      containsPair('apiProtocol', 'openai.responses'),
    );
    expect(saved.endpointConfig, isNot(contains('baseUrl')));
    expect(credentials.values, isEmpty);
  });

  for (final personal in [true, false]) {
    testWidgets(
      'Google CLI registers text models and stores no secret (personal: $personal)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(420, 760);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final cli = _RetryGoogleCli();
        final credentials = _MemoryCredentialStore();
        final service = LlmAccountConnectorService(
          preferences: _MemoryPreferences(),
          credentialStore: credentials,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              platform: TargetPlatform.linux,
              brightness: personal ? Brightness.light : Brightness.dark,
            ),
            home: LlmAccountManagementPage(
              gateway: _testGateway(service, googleCliService: cli),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('添加账号'));
        await tester.pumpAndSettle();
        await selectCustom(tester);
        await tester.enterText(find.byType(TextField).first, 'Local Gemini');

        await selectConnector(tester, personal ? 'agy-cli' : 'gemini-cli');

        expectAuth('none');
        expect(
          find.text(personal ? '通过浏览器登录' : '复制登录命令'),
          findsOneWidget,
        );

        if (!personal) {
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              throw PlatformException(code: 'unavailable');
            }
            return null;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
          await tester.ensureVisible(find.text('复制登录命令'));
          await tester.tap(find.text('复制登录命令'));
          await tester.pumpAndSettle();
          expect(find.textContaining('gemini.js'), findsOneWidget);
        }

        expect(
          tester
              .widget<TextField>(
                find.byWidgetPredicate(
                  (widget) =>
                      widget is TextField &&
                      widget.decoration?.labelText == '上游模型与能力',
                ),
              )
              .controller!
              .text,
          contains(personal ? 'gemini-4-hydrogen-medium' : 'auto'),
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.labelText?.contains('端点地址') == true,
          ),
          findsNothing,
        );

        await tester.ensureVisible(saveAction().last);
        await tester.tap(saveAction().last);
        await tester.pumpAndSettle();

        final saved = (await service.listAccounts()).single;
        expect(saved.connectorType, personal ? 'agy-cli' : 'gemini-cli');
        expect(
          saved.models.map((m) => m.upstreamModelId),
          personal
              ? ['gemini-4-hydrogen-medium', 'gemini-4-argon-medium']
              : ['auto', 'gemini-2.5-pro', 'gemini-3.5-flash'],
        );
        expect(saved.authType, 'none');
        expect(saved.displayName, 'Local Gemini');
        expect(saved.credentialRef, isNull);
        expect(saved.endpointConfig, isEmpty);
        expect(credentials.values, isEmpty);

        if (personal) {
          await _openManagementDetail(tester, 'Local Gemini');
          await tester.tap(find.text('编辑账号'));
          await tester.pumpAndSettle();
          await expandDetails(tester);
          final check = find.text('检查本地 Antigravity CLI');
          for (final ready in [false, true]) {
            cli.ready = ready;
            await tester.ensureVisible(check);
            await tester.tap(check);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(
              find.text('请检查官方程序安装位置和登录状态后重试。'),
              ready ? findsNothing : findsOneWidget,
            );
          }
          expect(find.text('已登录。保存账号即可使用。'), findsOneWidget);
        }
      },
    );
  }

  testWidgets('Claude CLI registers text models and stores no secret', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cli = _RetryClaudeCli();
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux, brightness: Brightness.dark),
        home: LlmAccountManagementPage(gateway: _testGateway(service, claudeCliService: cli)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Local Claude');

    await selectConnector(tester, 'claude-cli');

    expectAuth('none');
    expect(find.textContaining('claude auth login'), findsNothing);
    expect(find.text('通过浏览器登录'), findsOneWidget);

    expect(
      tester
          .widget<TextField>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TextField &&
                  widget.decoration?.labelText == '上游模型与能力',
            ),
          )
          .controller!
          .text,
      contains('sonnet'),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText?.contains('端点地址') == true,
      ),
      findsNothing,
    );

    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'claude-cli');
    expect(saved.models.map((m) => m.upstreamModelId), ['sonnet', 'opus', 'haiku']);
    expect(saved.authType, 'none');
    expect(saved.displayName, 'Local Claude');
    expect(saved.credentialRef, isNull);
    expect(saved.endpointConfig, isEmpty);
    expect(credentials.values, isEmpty);

    await _openManagementDetail(tester, 'Local Claude');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await expandDetails(tester);
    final check = find.text('检查 Claude Code 登录状态');
    for (final signedIn in [false, true]) {
      cli.result = Completer<bool>();
      await tester.ensureVisible(check);
      await tester.tap(check);
      await tester.pump();
      expect(find.text('正在检查 Claude Code 登录状态…'), findsOneWidget);
      cli.result.complete(signedIn);
      await tester.pumpAndSettle();
      expect(find.text('请检查官方程序安装位置和登录状态后重试。'),
          signedIn ? findsNothing : findsOneWidget);
    }
    expect(find.text('Claude Code 已登录。'), findsOneWidget);
  });

  testWidgets('ZCode account uses its local Coding Plan and stores no secret', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).first, 'Local ZCode');

    await selectConnector(tester, 'zcode-cli');

    expectAuth('none');
    expect(find.textContaining('官方 ZCode'), findsOneWidget);
    expect(find.textContaining('GLM Coding Plan'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TextField &&
                  widget.decoration?.labelText == '上游模型与能力',
            ),
          )
          .controller!
          .text,
      contains('glm-5.3-flash'),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText?.contains('端点地址') == true,
      ),
      findsNothing,
    );

    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'zcode-cli');
    expect(saved.authType, 'none');
    expect(saved.displayName, 'Local ZCode');
    expect(saved.credentialRef, isNull);
    expect(saved.endpointConfig, isEmpty);
    expect(credentials.values, isEmpty);
  });

  testWidgets(
    'editing an Auggie account preserves discovered models and clears stale protocol',
    (tester) async {
      final preferences = _MemoryPreferences();
      final service = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      final account = LlmAccount(
        id: 'saved-auggie',
        connectorType: 'auggie',
        authType: 'none',
        displayName: 'Saved Auggie',
        status: LlmAccountStatus.ready,
        endpointConfig: const {'apiProtocol': 'openai.responses'},
        models: const [
          LlmUpstreamModel(
            id: 'saved-auggie-custom',
            upstreamModelId: 'custom-live-model',
            displayName: 'Custom live model',
            capabilities: {'chat': true, 'streaming': true},
          ),
        ],
      );
      preferences.values[LlmAccountMigrationService.accountsPreferenceKey] =
          jsonEncode({
            'version': 1,
            'items': [account.toMap()],
          });

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();

      final modelField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      );
      expect(
        tester.widget<TextField>(modelField).controller!.text,
        contains('custom-live-model'),
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final saved = (await service.listAccounts()).single;
      expect(saved.models.map((model) => model.upstreamModelId), [
        'custom-live-model',
      ]);
      expect(saved.endpointConfig, isNot(contains('apiProtocol')));
    },
  );

  testWidgets('switching an account to Auggie clears its old API protocol', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'legacy-custom-protocol',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Legacy compatible account',
        endpointConfig: const {
          'baseUrl': 'https://example.test/v1',
          'apiProtocol': 'openai.responses',
        },
      ),
      secret: 'test-api-key',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    await selectConnector(tester, 'auggie');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'auggie');
    expect(saved.endpointConfig, isNot(contains('apiProtocol')));
  });

  testWidgets('GitLab Duo offers PAT and configured OAuth with prerequisites', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final gateway = _testGateway(service);
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    final provider = gateway.providerCatalog.findProvider('gitlab-duo')!;
    expect(provider.supportedAuthTypes, {'pat', 'oauth'});
    expect(provider.supportsChatAdapter, isTrue);
    await selectConnector(tester, 'gitlab-duo');

    expectAuth('pat');
    await selectConnector(tester, 'gitlab-duo', 'oauth');
    await tester.pumpAndSettle();

    expect(find.textContaining('GitLab 用户设置'), findsOneWidget);
    expect(find.textContaining('ai_features read_user'), findsOneWidget);
    expect(
      find.textContaining('http://localhost:20128/callback'),
      findsOneWidget,
    );
    expect(find.text('GitLab Duo OAuth client ID'), findsOneWidget);
    final clientSecret = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            fieldLabel(widget) == 'GitLab Duo OAuth client secret',
      ),
    );
    expect(clientSecret.obscureText, isTrue);
    expectAuth('oauth');
  });

  testWidgets('reauthorizes Qoder OAuth when the admin client secret changes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'stroom.oauth.browser.qoder': 'in-app'});
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'qoder-oauth-secret-change',
        connectorType: 'qoder',
        authType: 'oauth',
        displayName: 'Qoder OAuth account',
        status: LlmAccountStatus.ready,
        endpointConfig: const {
          'qoderLoginUrl': 'https://login.example.test/authorize',
          'qoderExchangeUrl': 'https://login.example.test/token',
          'qoderUserInfoUrl': 'https://login.example.test/user',
          'qoderClientId': 'qoder-client',
        },
      ),
      secret: jsonEncode({
        'api_key': 'old-dashscope-key',
        'access_token': 'old-qoder-access',
        'refresh_token': 'old-qoder-refresh',
        'client_id': 'qoder-client',
        'client_secret': 'old-qoder-secret',
        'oauth_contract': 'qoder-admin-code-v1',
      }),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(
          gateway: _testGateway(
            service,
            oauthAuthorization: oauthAuthorization,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'QODER_OAUTH_CLIENT_SECRET',
      ),
      'new-qoder-secret',
    );
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Account reauthorization now asks whether to use the embedded or system
    // browser; this test only checks the OAuth configuration handoff.
    expect(find.text('Choose sign-in browser'), findsOneWidget);
    await tester.tap(find.text('System browser'));
    await tester.pumpAndSettle();

    expect(oauthAuthorization.configurations, hasLength(1));
    expect(
      oauthAuthorization.configurations.single['clientSecret'],
      'new-qoder-secret',
    );
    expect(
      (await SharedPreferences.getInstance()).getString(
        'stroom.oauth.browser.qoder',
      ),
      'in-app', // Old preferences are ignored and never updated.
    );
  });

  testWidgets(
    'Qoder account editor exposes PAT, API key and admin OAuth setup',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final gateway = _testGateway(service);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.linux),
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LlmAccountManagementPage(gateway: gateway),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();

      await openRoutes(tester, 'qoder');
      for (final type in ['api_key', 'oauth', 'pat']) {
        expect(find.byKey(ValueKey('llm_route_$type')), findsOneWidget);
      }
      await chooseAuth(tester, 'api_key');
      await tester.pumpAndSettle();
      expect(find.text('DashScope API Key'), findsOneWidget);
      expect(find.text('准备本机 CLI'), findsNothing);
      await selectConnector(tester, 'qoder', 'oauth');
      await tester.pumpAndSettle();
      expect(find.text('准备本机 CLI'), findsNothing);
      expect(find.text('准备凭据'), findsOneWidget);
      expect(find.text('填写并保存'), findsOneWidget);
      expect(find.text('验证模型'), findsOneWidget);
      expect(find.text('QODER_OAUTH_AUTHORIZE_URL'), findsOneWidget);
      expect(find.text('QODER_OAUTH_TOKEN_URL'), findsOneWidget);
      expect(find.text('QODER_OAUTH_USER_INFO_URL'), findsOneWidget);
      expect(find.text('QODER_OAUTH_CLIENT_ID'), findsOneWidget);
      final clientSecret = tester.widget<TextField>(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'QODER_OAUTH_CLIENT_SECRET',
        ),
      );
      expect(clientSecret.obscureText, isTrue);

      await selectConnector(tester, 'qoder', 'pat');
      await tester.pumpAndSettle();
      expect(find.text('准备本机 CLI'), findsOneWidget);
      expect(find.text('在 Stroom 中连接'), findsOneWidget);
      expect(find.text('填写并保存'), findsNothing);
      expect(find.text('Qoder Personal Access Token'), findsOneWidget);
      expect(find.textContaining('45 秒'), findsOneWidget);
    },
  );
  testWidgets(
    'Command Code account keeps supplier and model protocols separate',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'command-code-protocol-ui',
          connectorType: 'command-code',
          authType: 'api_key',
          displayName: 'Command Code',
          endpointConfig: const {'apiProtocol': 'openai.responses'},
          models: const [
            LlmUpstreamModel(
              id: 'claude-model',
              upstreamModelId: 'claude-sonnet-4-6',
              displayName: 'Claude model',
              capabilities: {
                'chat': true,
                'streaming': true,
                'supportedApiProtocols': [
                  'anthropic.messages',
                  'openai.responses',
                ],
              },
              config: {'apiProtocolOverride': 'anthropic.messages'},
            ),
          ],
        ),
        secret: 'private-command-code-key',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();

      final defaultProtocol = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.key == const ValueKey('llm_account_protocol'),
      );
      expect(defaultProtocol, findsOneWidget);
      final protocolsField = tester.widget<DropdownButtonFormField<String>>(
        defaultProtocol,
      );
      expect(protocolsField.initialValue, 'openai.responses');
      protocolsField.onChanged!('openai.chat_completions');
      await tester.pumpAndSettle();

      final modelsField = tester.widget<TextField>(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == '上游模型与能力',
        ),
      );
      expect(
        modelsField.controller!.text,
        contains('apiProtocolOverride=anthropic.messages'),
      );
      expect(modelsField.decoration?.helperText, contains('为每个模型选择'));
      final modelProtocol = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == '模型 API 协议',
      );
      final modelProtocolField = tester.widget<DropdownButtonFormField<String>>(
        modelProtocol,
      );
      expect(modelProtocolField.initialValue, 'anthropic.messages');
      await tester.ensureVisible(modelProtocol);
      await tester.pumpAndSettle();
      await tester.tap(modelProtocol);
      await tester.pumpAndSettle();
      Finder menuItem(String value) => find.byWidgetPredicate(
        (widget) => widget is DropdownMenuItem<String> && widget.value == value,
      );
      expect(menuItem(''), findsOneWidget);
      expect(menuItem('anthropic.messages'), findsAtLeastNWidgets(1));
      expect(menuItem('openai.responses'), findsAtLeastNWidgets(1));
      // Chat Completions is present only in the supplier default dropdown.
      expect(menuItem('openai.chat_completions'), findsOneWidget);
      await tester.tap(find.text('OpenAI Responses').last);
      await tester.pumpAndSettle();

      await tester.tap(saveAction());
      await tester.pumpAndSettle();

      final saved = (await service.listAccounts()).single;
      expect(saved.endpointConfig['apiProtocol'], 'openai.chat_completions');
      expect(saved.models.single.capabilities['supportedApiProtocols'], [
        'anthropic.messages',
        'openai.responses',
      ]);
      expect(
        saved.models.single.config['apiProtocolOverride'],
        'openai.responses',
      );
    },
  );

  testWidgets('inherited model protocol selection persists through save', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'inherited-model-protocol',
        connectorType: 'command-code',
        authType: 'api_key',
        displayName: 'Inherited model protocol',
        endpointConfig: const {'apiProtocol': 'openai.responses'},
        models: const [
          LlmUpstreamModel(
            id: 'inherited-model-protocol-model',
            upstreamModelId: 'claude-sonnet-4-6',
            displayName: 'Claude model',
            capabilities: {
              'chat': true,
              'streaming': true,
              'supportedApiProtocols': [
                'anthropic.messages',
                'openai.responses',
              ],
            },
            config: {
              'apiProtocolOverride': 'anthropic.messages',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelProtocol = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == '模型 API 协议',
    );
    tester.widget<DropdownButtonFormField<String>>(modelProtocol).onChanged!(
      '',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final saved = await service.getAccount('inherited-model-protocol');
    expect(saved!.models.single.config['apiProtocolOverride'], isNull);
    expect(saved.models.single.config['apiProtocolOverrideSource'], isNull);
  });

  testWidgets('preset model inherit choice is not replaced by its default', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'agentrouter-inherit-choice',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'AgentRouter inherit choice',
        endpointConfig: const {
          'providerPresetId': 'agentrouter',
          'baseUrl': 'https://agentrouter.org/v1/messages',
          'apiProtocol': 'anthropic.messages',
        },
        models: const [
          LlmUpstreamModel(
            id: 'agentrouter-inherit-model',
            upstreamModelId: 'gpt-5.6-sol',
            displayName: 'GPT-5.6 Sol',
            capabilities: {
              'supportedApiProtocols': [
                'openai.chat_completions',
                'openai.responses',
                'anthropic.messages',
              ],
            },
            config: {
              'catalogSource': 'pinned-provider-preset',
              'apiProtocolOverride': 'openai.responses',
              'apiProtocolOverrideSource': 'provider-preset-default',
            },
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'AgentRouter inherit choice');
    await tester.tap(find.text('GPT-5.6 Sol'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Edit model').first);
    await tester.tap(find.text('Edit model'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inherit account default').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    final saved = await service.getAccount('agentrouter-inherit-choice');
    expect(saved!.models.single.config['apiProtocolOverride'], isNull);
    expect(
      saved.models.single.config['apiProtocolOverrideSource'],
      'provider-preset-inherit',
    );
  });

  testWidgets('explicit preset override inherit survives account save', (
    tester,
  ) async {
    final dio = Dio()
      ..httpClientAdapter = _FunctionalAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({
            'data': [
              {'id': 'gpt-5.4', 'type': 'text'},
            ],
          }),
          200,
          headers: const {
            'content-type': ['application/json'],
          },
        );
      });
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
      dio: dio,
    );
    await service.saveAccount(
      LlmAccount(
        id: 'explicit-cheaperinherit-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Explicit CheaperInference account',
        endpointConfig: const {
          'providerPresetId': 'cheaperinference',
          'baseUrl': 'https://api.cheaperinference.com/v1/chat/completions',
          'modelsUrl': 'https://api.cheaperinference.com/v1/models',
          'apiProtocol': 'openai.chat_completions',
        },
        models: const [
          LlmUpstreamModel(
            id: 'explicit-cheaperinherit-model',
            upstreamModelId: 'gpt-5.4',
            displayName: 'GPT-5.4',
            config: {'apiProtocolOverride': 'openai.responses'},
          ),
        ],
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Explicit CheaperInference account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(modelField, 'gpt-5.4');
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final saved = await service.getAccount('explicit-cheaperinherit-account');
    expect(
      saved!.models.single.config['apiProtocolOverrideSource'],
      'provider-preset-inherit',
    );
  });

  testWidgets('discovered preset defaults stay inherited after account save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dio = Dio()
      ..httpClientAdapter = _FunctionalAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({
            'data': [
              {'id': 'gpt-5.4', 'type': 'text'},
            ],
          }),
          200,
          headers: const {
            'content-type': ['application/json'],
          },
        );
      });
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
      dio: dio,
    );
    await service.saveAccount(
      LlmAccount(
        id: 'discovered-preset-default-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Discovered preset default',
        endpointConfig: const {
          'providerPresetId': 'cheaperinference',
          'baseUrl': 'https://api.cheaperinference.com/v1/chat/completions',
          'modelsUrl': 'https://api.cheaperinference.com/v1/models',
          'apiProtocol': 'openai.chat_completions',
        },
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Discovered preset default');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    tester
        .widget<TextButton>(
          find
              .ancestor(
                of: find.text('刷新模型目录').first,
                matching: find.byType(TextButton),
              )
              .first,
        )
        .onPressed!();
    await tester.pumpAndSettle();
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    final saved = await service.getAccount('discovered-preset-default-account');
    expect(
      saved!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.4')
          .config['apiProtocolOverride'],
      'openai.responses',
    );
    expect(
      saved.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.4')
          .config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Discovered preset default');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    final modelText = tester.widget<TextField>(modelField).controller!.text;
    expect(modelText, contains('gpt-5.4'));
    expect(modelText, contains('apiProtocolOverride=openai.responses'));
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();
    expect(
      (await service.getAccount('discovered-preset-default-account'))!.models
          .firstWhere((model) => model.upstreamModelId == 'gpt-5.4')
          .config['apiProtocolOverrideSource'],
      'provider-preset-default',
    );
  });

  testWidgets('late model discovery does not overwrite newer draft edits', (
    tester,
  ) async {
    final service = _DelayedModelDiscoveryService();
    await service.saveAccount(
      LlmAccount(
        id: 'late-discovery-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Late discovery account',
        endpointConfig: const {
          'providerPresetId': 'cheaperinference',
          'baseUrl': 'https://api.cheaperinference.com/v1/chat/completions',
          'modelsUrl': 'https://api.cheaperinference.com/v1/models',
          'apiProtocol': 'openai.chat_completions',
        },
      ),
      secret: 'existing-key',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Late discovery account');
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    final refreshButton = tester.widget<TextButton>(
      find
          .ancestor(
            of: find.text('刷新模型目录').first,
            matching: find.byType(TextButton),
          )
          .first,
    );
    refreshButton.onPressed!();
    await service.discoveryStarted.future;
    final modelField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.minLines == 3,
    );
    await tester.enterText(modelField, 'manual-draft-model');
    await tester.pumpAndSettle();
    service.discoveredModels.complete([
      const LlmUpstreamModel(
        id: 'late-discovery-model',
        upstreamModelId: 'gpt-5.4',
        displayName: 'GPT-5.4',
        config: {
          'apiProtocolOverride': 'openai.responses',
          'apiProtocolOverrideSource': 'provider-preset-default',
        },
      ),
    ]);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(modelField).controller!.text,
      'manual-draft-model',
    );
  });

  testWidgets('editing a Devin CLI account does not restart CLI login', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'devin-cli-existing',
        connectorType: 'devin-cli-agentic',
        authType: 'cli_session',
        displayName: 'Existing Devin CLI',
        endpointConfig: const {
          'devinCliExecutablePath': '/trusted/devin',
          'devinCliExecutableSha256': _devinCliTestExecutableSha256,
        },
      ),
    );
    final localCli = _RecordingDevinCliAcpService();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, devinCliAcpService: localCli),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(saveAction());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(localCli.loginAccounts, isEmpty);
    expect(
      (await service.listAccounts()).single.displayName,
      'Existing Devin CLI',
    );

    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('重新登录官方 Devin CLI'));
    await tester.tap(find.text('重新登录官方 Devin CLI'));
    await tester.pumpAndSettle();
    await tester.tap(saveAction());
    await tester.pumpAndSettle();

    expect(localCli.loginAccounts, hasLength(1));
    expect(localCli.loginAccounts.single.id, 'devin-cli-existing');
  });

  testWidgets('failed CLI reconnect save preserves the existing login', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'devin-cli-reconnect-failure',
        connectorType: 'devin-cli-agentic',
        authType: 'cli_session',
        displayName: 'Existing Devin CLI',
        endpointConfig: const {
          'devinCliExecutablePath': '/trusted/devin',
          'devinCliExecutableSha256': _devinCliTestExecutableSha256,
        },
      ),
    );
    final localCli = _RecordingDevinCliAcpService();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, devinCliAcpService: localCli),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('重新登录官方 Devin CLI'));
    await tester.tap(find.text('重新登录官方 Devin CLI'));
    await tester.pumpAndSettle();

    preferences.failNextSet = true;
    await tester.runAsync(() async {
      await tester.tap(saveAction());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(localCli.loginAccounts, hasLength(1));
    expect(localCli.logoutAccounts, isEmpty);
    expect(
      (await service.listAccounts()).single.displayName,
      'Existing Devin CLI',
    );
  });

  Future<void> saveDevinExecutable(WidgetTester tester) async {
    final submit = find.byKey(const ValueKey('llm_account_submit'));
    await tester.tap(submit);
    await tester.pump();

    // File hashing uses real I/O. Keep pumping until the editor closes or
    // the save button becomes available again after a failed write.
    bool saving() =>
        submit.evaluate().isNotEmpty &&
        tester.widget<FilledButton>(submit).onPressed == null;
    for (var i = 0; i < 100 && saving(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(saving(), isFalse);
    await tester.pumpAndSettle();
  }

  testWidgets('an existing Devin CLI executable can be explicitly reapproved', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('stroom-devin-reapprove-'),
    ))!;
    addTearDown(() => directory.deleteSync(recursive: true));
    final executable = File(
      '${directory.path}${Platform.pathSeparator}${Platform.isWindows ? 'devin.exe' : 'devin'}',
    );
    await tester.runAsync(() => executable.writeAsString('original CLI build'));
    if (!Platform.isWindows) {
      await tester.runAsync(
        () async => Process.runSync('chmod', ['700', executable.path]),
      );
    }
    final originalApproval = (await tester.runAsync(
      () => DevinCliAcpLaunch.approveExecutablePath(executable.path),
    ))!;
    await tester.runAsync(() => executable.writeAsString('updated CLI build'));

    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'devin-cli-reapprove',
        connectorType: 'devin-cli-agentic',
        authType: 'cli_session',
        displayName: 'Devin CLI account',
        status: LlmAccountStatus.ready,
        endpointConfig: {
          DevinCliAcpLaunch.executablePathKey: originalApproval.path,
          DevinCliAcpLaunch.executableSha256Key: originalApproval.sha256,
        },
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(
          gateway: _testGateway(
            service,
            devinCliAcpService: _RecordingDevinCliAcpService(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    expect(find.text('重新信任当前 CLI 可执行文件并更新 SHA-256'), findsOneWidget);
    await tester.ensureVisible(find.text('重新信任当前 CLI 可执行文件并更新 SHA-256'));
    await tester.tap(find.text('重新信任当前 CLI 可执行文件并更新 SHA-256'));
    await tester.pumpAndSettle();
    await saveDevinExecutable(tester);

    final updated = (await service.listAccounts()).single;
    final currentApproval = (await tester.runAsync(
      () => DevinCliAcpLaunch.approveExecutablePath(executable.path),
    ))!;
    expect(
      updated.endpointConfig[DevinCliAcpLaunch.executableSha256Key],
      currentApproval.sha256,
    );
    expect(
      updated.endpointConfig[DevinCliAcpLaunch.executableSha256Key],
      isNot(originalApproval.sha256),
    );
  });

  testWidgets('changing away from Devin CLI removes its isolated login', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'devin-cli-convert',
        connectorType: 'devin-cli-agentic',
        authType: 'cli_session',
        displayName: 'Devin CLI account',
        status: LlmAccountStatus.ready,
        endpointConfig: const {
          'devinCliExecutablePath': '/trusted/devin',
          'devinCliExecutableSha256': _devinCliTestExecutableSha256,
        },
      ),
    );
    final localCli = _RecordingDevinCliAcpService();

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, devinCliAcpService: localCli),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'ollama', 'none');
    await tester.pumpAndSettle();
    await tester.tap(saveAction());
    await tester.pumpAndSettle();

    expect(localCli.logoutAccounts, hasLength(1));
    expect(localCli.logoutAccounts.single.id, 'devin-cli-convert');
    expect((await service.listAccounts()).single.connectorType, 'ollama');
  });

  testWidgets(
    'failed CLI cleanup restores the original connector and group mappings',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'devin-conversion-cleanup-failure',
          connectorType: 'devin-cli-agentic',
          authType: 'cli_session',
          displayName: 'Devin CLI account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'devin-default-model',
              upstreamModelId: 'devin-cli-default',
              displayName: 'Devin default',
            ),
          ],
        ),
      );
      final group = LlmModelGroup(
        id: 'devin-conversion-group',
        displayName: 'Devin model group',
        members: const [
          LlmModelGroupMember(
            accountId: 'devin-conversion-cleanup-failure',
            localModelId: 'devin-default-model',
            upstreamModelId: 'devin-cli-default',
          ),
        ],
      );
      await service.saveModelGroup(group);
      final localCli = _RecordingDevinCliAcpService()
        ..logoutError = StateError('temporary local cleanup failure');

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(
            gateway: _testGateway(service, devinCliAcpService: localCli),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await selectConnector(tester, 'ollama', 'none');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == '上游模型与能力',
        ),
        '',
      );
      await tester.tap(saveAction());
      await tester.pumpAndSettle();

      expect(localCli.logoutAccounts, hasLength(1));
      expect(
        (await service.listAccounts()).single.connectorType,
        'devin-cli-agentic',
      );
      expect(
        (await service.listModelGroups()).single.members.single.accountId,
        'devin-conversion-cleanup-failure',
      );
      expect(find.text('账号保存失败。请检查账号信息和安全存储状态。'), findsOneWidget);
    },
  );

  testWidgets('adding Devin CLI requires an approved executable path', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('stroom-devin-ui-'),
    ))!;
    addTearDown(() => directory.deleteSync(recursive: true));
    final executable = File(
      '${directory.path}${Platform.pathSeparator}${Platform.isWindows ? 'devin.exe' : 'devin'}',
    );
    await tester.runAsync(
      () => executable.writeAsString('official CLI fixture'),
    );
    if (!Platform.isWindows) {
      await tester.runAsync(
        () async => Process.runSync('chmod', ['700', executable.path]),
      );
    }

    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final localCli = _RecordingDevinCliAcpService();
    final gateway = _testGateway(service, devinCliAcpService: localCli);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(gateway: gateway),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'devin-cli-agentic');
    await tester.enterText(find.byType(TextField).at(0), 'Approved Devin CLI');
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == '官方 Devin CLI 可执行文件绝对路径',
      ),
      executable.path,
    );
    await tester.ensureVisible(find.text('我已从 Devin 官方渠道安装并信任此可执行文件'));
    await tester.ensureVisible(find.text('我已从 Devin 官方渠道安装并信任此可执行文件'));
    await tester.tap(find.text('我已从 Devin 官方渠道安装并信任此可执行文件'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<AiGatewayAccountStatus>), findsNothing);
    await saveDevinExecutable(tester);

    final account = (await service.listAccounts()).single;
    expect(localCli.loginAccounts.single.id, account.id);
    expect(account.status, LlmAccountStatus.ready);
    expect(
      account.endpointConfig[DevinCliAcpLaunch.executablePathKey],
      executable.resolveSymbolicLinksSync(),
    );
    expect(
      (account.endpointConfig[DevinCliAcpLaunch.executableSha256Key] as String)
          .length,
      64,
    );
  });

  testWidgets('failed Devin CLI account save removes its new login', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('stroom-devin-failed-save-'),
    ))!;
    addTearDown(() => directory.deleteSync(recursive: true));
    final executable = File(
      '${directory.path}${Platform.pathSeparator}${Platform.isWindows ? 'devin.exe' : 'devin'}',
    );
    await tester.runAsync(
      () => executable.writeAsString('official CLI fixture'),
    );
    if (!Platform.isWindows) {
      await tester.runAsync(
        () async => Process.runSync('chmod', ['700', executable.path]),
      );
    }

    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    final localCli = _RecordingDevinCliAcpService();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, devinCliAcpService: localCli),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'devin-cli-agentic');
    await tester.enterText(find.byType(TextField).at(0), 'Unpersisted Devin');
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == '官方 Devin CLI 可执行文件绝对路径',
      ),
      executable.path,
    );
    await tester.ensureVisible(find.text('我已从 Devin 官方渠道安装并信任此可执行文件'));
    await tester.tap(find.text('我已从 Devin 官方渠道安装并信任此可执行文件'));
    await tester.pumpAndSettle();

    preferences.failNextSet = true;
    await saveDevinExecutable(tester);

    expect(localCli.loginAccounts, hasLength(1));
    expect(localCli.logoutAccounts, hasLength(1));
    expect(await service.listAccounts(), isEmpty);
  });

  testWidgets('changing an existing account to Devin CLI starts login', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('stroom-devin-edit-'),
    ))!;
    addTearDown(() => directory.deleteSync(recursive: true));
    final executable = File(
      '${directory.path}${Platform.pathSeparator}${Platform.isWindows ? 'devin.exe' : 'devin'}',
    );
    await tester.runAsync(
      () => executable.writeAsString('official CLI fixture'),
    );
    if (!Platform.isWindows) {
      await tester.runAsync(
        () async => Process.runSync('chmod', ['700', executable.path]),
      );
    }

    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'existing-ollama-account',
        connectorType: 'ollama',
        authType: 'none',
        displayName: 'Existing account',
        status: LlmAccountStatus.ready,
      ),
    );
    final localCli = _RecordingDevinCliAcpService();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, devinCliAcpService: localCli),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'devin-cli-agentic');
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == '官方 Devin CLI 可执行文件绝对路径',
      ),
      executable.path,
    );
    await tester.ensureVisible(find.text('我已从 Devin 官方渠道安装并信任此可执行文件'));
    await tester.tap(find.text('我已从 Devin 官方渠道安装并信任此可执行文件'));
    await tester.pumpAndSettle();
    await saveDevinExecutable(tester);

    expect(localCli.loginAccounts, hasLength(1));
    expect(localCli.loginAccounts.single.id, 'existing-ollama-account');
    final saved = (await service.listAccounts()).single;
    expect(saved.connectorType, 'devin-cli-agentic');
    expect(saved.status, LlmAccountStatus.ready);
  });

  testWidgets('xAI OAuth model discovery can be retried from account editor', (
    tester,
  ) async {
    var discoveryAttempts = 0;
    final dio = Dio()
      ..httpClientAdapter = _FunctionalAdapter((options) async {
        discoveryAttempts++;
        if (discoveryAttempts == 1) {
          return ResponseBody.fromString(
            '{"error":"temporarily unavailable"}',
            503,
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'data': [
              {'id': 'grok-3'},
            ],
          }),
          200,
          headers: const {
            'content-type': ['application/json'],
          },
        );
      });
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
      dio: dio,
    );
    await service.saveAccount(
      LlmAccount(
        id: 'xai-oauth-retry',
        connectorType: 'xai-oauth',
        authType: 'oauth',
        displayName: 'xAI OAuth account',
      ),
      secret: jsonEncode({
        'access_token': 'fixture-access-token',
        'refresh_token': 'fixture-refresh-token',
        'expires_at': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 1))
            .toIso8601String(),
        'oauth_contract': 'xai-device-v1',
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑账号').last);
    await tester.pumpAndSettle();

    final refreshButton = find.widgetWithText(TextButton, '刷新模型目录');
    expect(tester.widget<TextButton>(refreshButton).onPressed, isNotNull);
    await tester.ensureVisible(refreshButton);
    await tester.pumpAndSettle();
    await tester.tap(refreshButton);
    await tester.pumpAndSettle();
    expect(find.text('模型目录读取失败，请检查账号认证和连接设置。'), findsOneWidget);
    expect(discoveryAttempts, 1);

    await tester.ensureVisible(refreshButton);
    await tester.pumpAndSettle();
    await tester.tap(refreshButton);
    await tester.pumpAndSettle();
    expect(discoveryAttempts, 2);
    final modelsField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
    );
    expect(modelsField.controller!.text, contains('grok-3'));
  });

  testWidgets('DeepSeek detail refresh persists Flash alias capabilities', (
    tester,
  ) async {
    final dio = Dio()
      ..httpClientAdapter = _FunctionalAdapter((options) async {
        expect(options.uri.toString(), 'https://api.deepseek.com/models');
        return ResponseBody.fromString(
          '{"data":[{"id":"deepseek-flash"}]}',
          200,
          headers: const {'content-type': ['application/json']},
        );
      });
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
      dio: dio,
    );
    await service.saveAccount(
      LlmAccount(
        id: 'flash-account',
        connectorType: 'deepseek',
        authType: 'api_key',
        displayName: 'DeepSeek',
        models: const [
          LlmUpstreamModel(
            id: 'saved',
            upstreamModelId: 'deepseek-v4-flash',
            displayName: 'My Flash',
            capabilities: {'chat': true, 'streaming': true, 'tools': false},
          ),
        ],
      ),
      secret: 'fixture-key',
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: _testGateway(service))),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    final refresh = find.text('刷新目录').first;
    await tester.ensureVisible(refresh);
    await tester.pumpAndSettle();
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    final account = await service.getAccount('flash-account');
    final legacy = account!.models.singleWhere((m) => m.id == 'saved');
    expect(legacy.displayName, 'My Flash');
    expect(legacy.capabilities['vision'], isTrue);
    expect(legacy.capabilities['tools'], isFalse);
    final current = account.models.singleWhere(
      (m) => m.upstreamModelId == 'deepseek-flash',
    );
    expect(current.capabilities['tools'], isTrue);
    expect(current.capabilities['vision'], isTrue);
  });

  testWidgets(
    'Devin account editor starts OAuth separately from token import',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final authorization = _RecordingOAuthAuthorization();
      final gateway = _testGateway(service, oauthAuthorization: authorization);
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();

      final provider = gateway.providerCatalog.findProvider('devin')!;
      expect(
        provider.supportedAuthTypes,
        containsAll({'oauth', 'session_token'}),
      );
      await selectConnector(tester, 'devin', 'oauth');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).at(0),
        'Devin OAuth account',
      );
      await tester.tap(saveAction());
      await tester.pumpAndSettle();
      expect(find.text('Choose sign-in browser'), findsOneWidget);
      await tester.tap(find.text('System browser'));
      await tester.pumpAndSettle();

      expect(authorization.authorizedAccounts, hasLength(1));
      expect(authorization.authorizedAccounts.single.connectorType, 'devin');
      expect(authorization.authorizedAccounts.single.authType, 'oauth');
      expect(
        await service.listAccounts(),
        isEmpty,
        reason: 'The account must not be persisted before OAuth completes.',
      );
      expect(
        (await SharedPreferences.getInstance()).getString(
          'stroom.oauth.browser.devin',
        ),
        isNull,
      );
    },
  );

  for (final preset in ['openrouter', 'poe']) {
    testWidgets('$preset browser grant saves the selected models and secure key', (tester) async {
      final poe = preset == 'poe';
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final saved = <AiGatewayAccount>[];
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(
          gateway: _testGateway(service),
          onAccountSaved: (account) async => saved.add(account),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await selectPreset(tester, preset);
      await tester.enterText(
        find.byWidgetPredicate((w) => w is TextField && w.minLines == 3 && w.maxLines == 7),
        'openai/test,streaming',
      );
      if (poe) {
        await tester.tap(find.byKey(const ValueKey('llm_account_details')));
        await tester.pumpAndSettle();
      }
      String? state;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      Uri? callback;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'launch') {
          final url = Uri.parse(call.arguments['url'] as String);
          expect(url.host, poe ? 'poe.com' : 'openrouter.ai');
          state = url.queryParameters['state'];
          callback = Uri.parse(url.queryParameters[poe ? 'redirect_uri' : 'callback_url']!);
        }
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      final button = tester.widget<OutlinedButton>(
        find.byKey(ValueKey(poe ? 'llm_poe_sign_in' : 'llm_openrouter_login')),
      );
      Future<void> pumpUntil(bool Function() ready) async {
        for (var i = 0; i < 200 && !ready(); i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(ready(), isTrue);
      }

      // Let the real loopback listener bind outside the fake widget clock.
      await tester.runAsync(() async {
        http.runWithClient(button.onPressed!,
            () => MockClient((request) async => http.Response(poe ? '{"api_key":"issued","api_key_expires_in":3600}' : '{"key":"issued"}', 200)));
        // The listener can only be launched after a frame builds its dialog.
        await Future<void>.delayed(Duration.zero);
      });
      if (poe && const String.fromEnvironment('POE_CLIENT_ID') == '') {
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('poe_client_id')), 'client');
        await tester.pump();
        await tester.tap(find.text('继续').last);
        await tester.pump();
      }
      await pumpUntil(() => callback != null);
      await tester.runAsync(() async {
        final socket = await Socket.connect(InternetAddress.loopbackIPv4, callback!.port);
        socket.write('GET ${callback!.path}?code=sample${poe ? '&state=$state' : ''} HTTP/1.1\r\nHost: localhost:${callback!.port}\r\nConnection: close\r\n\r\n');
        await socket.flush();
        try {
          final response = await utf8.decoder.bind(socket).join().timeout(const Duration(seconds: 5));
          expect(response, contains('200 OK'));
        } finally {
          socket.destroy();
        }
      });
      await tester.pump();
      await pumpUntil(() => saved.isNotEmpty);
      await tester.pumpAndSettle();
      final account = saved.single;
      expect(account.models.single.upstreamModelId, 'openai/test');
      expect(account.endpointConfig['providerPresetId'], preset);
      expect(account.endpointConfig['baseUrl'], poe ? 'https://api.poe.com/v1/chat/completions' : 'https://openrouter.ai/api/v1');
      expect(account.endpointConfig.toString(), isNot(contains('issued')));
      expect(await service.readCredential(account.id), 'issued');
      expect(await service.listAccounts(), hasLength(1));
      final expiry = account.endpointConfig['poeExpiresAt'];
      if (poe) {
        expect(DateTime.parse(expiry as String).isAfter(DateTime.now()), isTrue);
        final stored = (await service.listAccounts()).single;
        final expired = LlmAccount.fromMap({
          ...stored.toMap(),
          'endpointConfig': {...stored.endpointConfig, 'poeExpiresAt': '2000-01-01T00:00:00Z'},
        });
        await service.saveAccount(expired);
        expect((await service.getAccount(account.id))!.status, LlmAccountStatus.needsAttention);
        expect(await service.readCredential(account.id), isNull);
        await service.saveAccount(stored, secret: 'renewed');
        expect(await service.readCredential(account.id), 'renewed');
      } else {
        expect(expiry, isNull);
      }
    });
  }

  testWidgets('Cursor polling failure returns to the editor for retry', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final authorization = _RecordingOAuthAuthorization();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.linux),
      home: LlmAccountManagementPage(
        gateway: _testGateway(service, oauthAuthorization: authorization),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'cursor', 'oauth');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    authorization.cursor.result.completeError(const AiGatewayOAuthException());
    await tester.pumpAndSettle();
    expect(find.text('Cursor authorization failed. Please start sign-in again.'), findsOneWidget);
    expect(tester.widget<FilledButton>(saveAction()).onPressed, isNotNull);
    expect(await service.listAccounts(), isEmpty);
  });

  testWidgets('ChatGPT login launches once and accepts the callback', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final authorization = _RecordingOAuthAuthorization()
      ..showExternalAuthorizationGuide = true;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launches = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') launches.add(call.arguments['url'] as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark().copyWith(platform: TargetPlatform.linux),
      home: LlmAccountManagementPage(
        gateway: _testGateway(service, oauthAuthorization: authorization),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await openRoutes(tester, 'codex');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(launches, ['https://login.example.test/authorize?id_token_hint=test-token']);
    await tester.tap(find.text('If authorization does not return'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Open again'), findsOneWidget);
    expect(find.text('Copy sign-in link'), findsNothing);
    authorization.externalAuthorizationCallback!.complete(
      Uri.parse('http://localhost/callback?code=sample'),
    );
    await tester.pumpAndSettle();
    expect(authorization.authorizedAccounts.single.connectorType, 'codex');
  });

  testWidgets('external OAuth guide gives a cancellable callback flow', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final authorization = _RecordingOAuthAuthorization()
      ..showExternalAuthorizationGuide = true;
    const launcherChannel = MethodChannel('plugins.flutter.io/url_launcher');
    var launcherCalls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      launcherChannel,
      (call) async {
        if (call.method == 'launch') launcherCalls++;
        return true;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(launcherChannel, null));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await showDevinExternalGuide(tester, service, authorization);
    expect(find.text('Connect Devin'), findsOneWidget);
    expect(find.text('Open the authorization page.'), findsNothing);
    expect(launcherCalls, 1);
    expect(find.text('Waiting for authorization…'), findsOneWidget);
    await tester.ensureVisible(find.text('If authorization does not return'));
    await tester.tap(find.text('If authorization does not return'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.textContaining('leave Stroom open'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Open again'));
    await tester.pump();
    await tester.tap(find.text('Open again'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(launcherCalls, 2);
    expect(find.text('Copy sign-in link'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(await service.listAccounts(), isEmpty);
    authorization.externalAuthorizationCallback!.complete(
      Uri.parse('http://127.0.0.1/callback?code=late&state=ignored'),
    );
    await tester.pumpAndSettle();
    expect(find.text('LLM 账号与模型组'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> verifyExternalResultUnderAnotherDialog(
    WidgetTester tester, {
    required bool timeout,
  }) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final authorization = _RecordingOAuthAuthorization()
        ..showExternalAuthorizationGuide = true;
      await showDevinExternalGuide(tester, service, authorization);
      final guideContext = tester.element(find.text('Connect Devin'));
      final coveredDialog = showDialog<void>(
        context: guideContext,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Update notice'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Dismiss notice'),
            ),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Update notice'), findsOneWidget);

      if (timeout) {
        authorization.externalAuthorizationCallback!.completeError(
          TimeoutException('authorization timed out'),
        );
      } else {
        authorization.externalAuthorizationCallback!.complete(
          Uri.parse('http://127.0.0.1/callback?code=ok&state=test'),
        );
      }
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Connect Devin'), findsOneWidget);
      await tester.tap(find.text('Dismiss notice'));
      await tester.pumpAndSettle();
      await coveredDialog;
      expect(find.text('Connect Devin'), findsNothing);
      expect(authorization.authorizedAccounts, hasLength(timeout ? 0 : 1));
      expect(await service.listAccounts(), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('external callback result is retained under another dialog', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await verifyExternalResultUnderAnotherDialog(tester, timeout: false);
  });

  testWidgets('external timeout is retained under another dialog', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await verifyExternalResultUnderAnotherDialog(tester, timeout: true);
  });

  testWidgets('Kimi Code OAuth opens device sign-in and cancels without saving', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'kimi-coding', 'oauth');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();

    expect(
      oauthAuthorization.deviceAuthorizationAccounts.single.connectorType,
      'kimi-coding',
    );
    await tester.tap(find.byKey(const ValueKey('device_authorization_cancel')));
    await tester.pumpAndSettle();
    expect(oauthAuthorization.deviceAuthorization!.cancelled, isTrue);
    expect(await service.listAccounts(), isEmpty);
  });

  test(
    'Kilo chat-completions models support streaming group routing',
    () async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      const accountId = 'kilo-streaming-anonymous';
      await service.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'kilocode',
          authType: 'none',
          displayName: 'Kilo anonymous',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'kilo-free',
              upstreamModelId: 'openrouter/free',
              displayName: 'Kilo free',
            ),
          ],
        ),
      );
      await service.saveModelGroup(
        LlmModelGroup(
          id: 'kilo-streaming-group',
          displayName: 'Kilo streaming',
          members: const [
            LlmModelGroupMember(
              accountId: accountId,
              upstreamModelId: 'openrouter/free',
              localModelId: 'kilo-free',
            ),
          ],
        ),
      );

      final models = await _testGateway(service).modelDiscovery
          .discoverGroupModels(
            groupId: 'kilo-streaming-group',
            localModelId: 'kilo-free',
            requiredCapabilities: {'streaming'},
          );

      expect(models.map((model) => model.id), ['kilo-free']);
      expect(models.single.upstreamModelId, 'openrouter/free');
      expect(models.single.capabilities, isEmpty);
    },
  );

  testWidgets('Kilo Code exposes OAuth, key, and anonymous free-only modes', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );

    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    final provider = gateway.providerCatalog.findProvider('kilocode')!;
    expect(provider.supportedAuthTypes, {'oauth', 'api_key', 'none'});
    await selectConnector(tester, provider.id);
    expect(find.textContaining('多个独立连接'), findsOneWidget);
    await openRoutes(tester, 'kilocode');
    for (final type in ['api_key', 'oauth', 'none']) {
      expect(find.byKey(ValueKey('llm_route_$type')), findsOneWidget);
    }
    await chooseAuth(tester, 'none');
    await tester.pumpAndSettle();
    final modelField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
    );
    expect(modelField.readOnly, isTrue);
    expect(modelField.controller!.text, 'openrouter/free');
    expect(find.textContaining('只允许 openrouter/free'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('llm_account_name')),
      'Kilo anonymous free models',
    );
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final savedAnonymous = (await service.listAccounts()).single;
    expect(savedAnonymous.connectorType, 'kilocode');
    expect(savedAnonymous.authType, 'none');
    expect(savedAnonymous.models.map((model) => model.upstreamModelId), [
      'openrouter/free',
    ]);
    expect(await service.readCredential(savedAnonymous.id), isNull);
    expect(oauthAuthorization.kiloDeviceAuthorizationAccounts, isEmpty);

    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, provider.id);
    await tester.enterText(
      find.byKey(const ValueKey('llm_account_name')),
      'Kilo key account',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.obscureText,
      ),
      'kilo-secret-api-key',
    );
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final savedKey = (await service.listAccounts()).singleWhere(
      (account) => account.displayName == 'Kilo key account',
    );
    expect(savedKey.authType, 'api_key');
    expect(await service.readCredential(savedKey.id), 'kilo-secret-api-key');
    expect(savedKey.endpointConfig, isNot(contains('apiKey')));
  });

  testWidgets('MegaBrain starts its own device flow', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );

    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    final provider = gateway.providerCatalog.findProvider('megabrain')!;
    await selectConnector(tester, provider.id, 'oauth');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_account_name')),
      'MegaBrain',
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.tap(saveAction().last);
    await tester.pump();
    await tester.pump();

    expect(oauthAuthorization.kiloDeviceAuthorizationAccounts, hasLength(1));
    expect(find.text('KILO-1234'), findsOneWidget);
    expect(oauthAuthorization.kiloDeviceAuthorizationAccounts.single.connectorType,
        'megabrain');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Kilo Code OAuth launches its device-code authorization', (
    tester,
  ) async {
    var rejectClipboardWrite = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            expect((call.arguments as Map)['text'], 'KILO-1234');
            if (rejectClipboardWrite) {
              throw PlatformException(code: 'clipboard-unavailable');
            }
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );

    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    final provider = gateway.providerCatalog.findProvider('kilocode')!;
    await selectConnector(tester, provider.id, 'oauth');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_account_name')),
      'Kilo OAuth account',
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.tap(saveAction().last);
    await tester.pump();
    await tester.pump();

    expect(oauthAuthorization.kiloDeviceAuthorizationAccounts, hasLength(1));
    expect(find.text('KILO-1234'), findsOneWidget);
    expect(find.text('https://app.kilo.ai/device-auth'), findsNothing);
    expect(find.text('In Stroom'), findsOneWidget);
    expect(find.text('System browser'), findsOneWidget);
    final inAppFinder = find.byKey(
      const ValueKey('device_authorization_open_in_app'),
    );
    final inAppButton = tester.widget<FilledButton>(inAppFinder);
    expect(inAppButton.onPressed, isNotNull);
    final inAppText = tester.widget<Text>(find.text('In Stroom'));
    expect(inAppText.semanticsLabel, 'Open Kilo Code in Stroom');
    expect(find.byTooltip('Open Kilo Code in Stroom'), findsOneWidget);
    final systemText = tester.widget<Text>(find.text('System browser'));
    expect(systemText.semanticsLabel, 'Open Kilo Code in system browser');
    expect(find.byTooltip('Open Kilo Code in system browser'), findsOneWidget);
    final systemButton = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('device_authorization_open_system')),
    );
    expect(systemButton.onPressed, isNotNull);
    expect(
      find.textContaining('does not publish a code expiry'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip('Copy code'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Copy code'));
    await tester.pump();
    await tester.tap(find.byTooltip('Copy code'));
    await tester.pump();
    expect(find.text('Verification code copied.'), findsOneWidget);
    rejectClipboardWrite = true;
    await tester.tap(find.byTooltip('Copy code'));
    await tester.pump();
    expect(find.text('Verification code copied.'), findsNothing);
    expect(
      find.text(
        'Could not copy the code. Select it above and copy it manually.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    expect(await service.listAccounts(), isEmpty);
    expect(find.text('Get a new code'), findsOneWidget);
    final firstAuthorization = oauthAuthorization.deviceAuthorization!;
    await tester.tap(find.text('Get a new code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey('device_authorization_copied')),
      findsNothing,
    );
    expect(oauthAuthorization.kiloDeviceAuthorizationAccounts, hasLength(2));
    expect(firstAuthorization.cancelled, isTrue);
    expect(
      oauthAuthorization.kiloDeviceAuthorizationAccounts.last.displayName,
      'Kilo OAuth account',
    );
    expect(find.text('KILO-1235'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(oauthAuthorization.deviceAuthorization!.cancelled, isTrue);
  });

  testWidgets('dismissing verification browser is not a load failure', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, home: const SizedBox.shrink()),
    );
    final navigator = navigatorKey.currentState!;
    final route = MaterialPageRoute<bool>(
      builder: (_) => const Scaffold(body: Text('Verification page')),
    );
    final result = navigator.push<bool>(route);
    await tester.pumpAndSettle();

    dismissAuthorizationBrowserRoute(navigator, route);
    await tester.pumpAndSettle();

    expect(await result, isNull);
  });

  testWidgets('late system-browser failure does not affect a renewed code', (
    tester,
  ) async {
    final launcherResult = Completer<bool>();
    const launcherChannel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      launcherChannel,
      (call) async => call.method == 'launch' ? launcherResult.future : true,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcherChannel,
        null,
      ),
    );
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'kilocode', 'oauth');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Kilo account');
    await tester.tap(saveAction().last);
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('System browser'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Get a new code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('KILO-1235'), findsOneWidget);

    launcherResult.complete(false);
    await tester.pump();
    expect(find.textContaining('Could not open'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('device_authorization_cancel')));
    await tester.pumpAndSettle();
  });

  testWidgets('expired device authorization renews and completes by polling', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'xai-oauth');
    await tester.enterText(find.byType(TextField).at(0), 'xAI account');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();

    expect(find.text('XAI-1231'), findsOneWidget);
    expect(find.textContaining('user_code=XAI-1231'), findsNothing);
    expect(
      find.byKey(const ValueKey('device_authorization_countdown')),
      findsOneWidget,
    );
    final firstAuthorization = oauthAuthorization.deviceAuthorization!;
    firstAuthorization.expireNow();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('This code has expired'), findsOneWidget);
    expect(find.text('Get a new code'), findsOneWidget);

    await tester.tap(find.text('Get a new code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final nextAuthorization = oauthAuthorization.deviceAuthorization!;
    expect(identical(firstAuthorization, nextAuthorization), isFalse);
    expect(firstAuthorization.cancelled, isTrue);
    expect(find.text('XAI-1232'), findsOneWidget);

    nextAuthorization.complete(
      AiGatewayAccount(
        id: 'authorized-xai',
        connectorType: 'xai-oauth',
        authType: 'oauth',
        displayName: 'xAI account',
        status: AiGatewayAccountStatus.ready,
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Connect xAI API'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('approved device code stops expiring during account setup', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'xai-oauth');
    await tester.enterText(find.byType(TextField).at(0), 'xAI account');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();

    expect(find.text('XAI-1231'), findsOneWidget);
    final authorization = oauthAuthorization.deviceAuthorization!;
    authorization.markApprovalReceived();
    await tester.pump(const Duration(seconds: 3));

    final disabledBrowserButton = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('device_authorization_open_system')),
    );
    expect(disabledBrowserButton.onPressed, isNull);
    expect(
      find.byTooltip('Open xAI API in system browser'),
      findsOneWidget,
    );

    expect(find.textContaining('expired'), findsNothing);
    expect(
      find.byKey(const ValueKey('device_authorization_countdown')),
      findsNothing,
    );
    expect(find.textContaining('Approval received'), findsOneWidget);
    expect(authorization.cancelled, isFalse);
    authorization.fail();
    await tester.pump();
    expect(find.textContaining('authorization failed'), findsOneWidget);
    expect(find.text('Get a new code'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(authorization.cancelled, isTrue);
  });

  testWidgets('approval preserves a dialog above the authorization flow', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'muse-code');
    await tester.enterText(find.byType(TextField).at(0), 'Muse account');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();

    expect(find.text('META-1234'), findsOneWidget);
    final authorization = oauthAuthorization.deviceAuthorization!;
    final navigator = Navigator.of(
      tester.element(find.text('Connect Meta Muse Code')),
    );
    showDialog<void>(
      context: navigator.context,
      builder: (context) => const AlertDialog(title: Text('Unrelated dialog')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    authorization.complete(
      AiGatewayAccount(
        id: 'authorized-muse',
        connectorType: 'muse-code',
        authType: 'oauth',
        displayName: 'Muse account',
        status: AiGatewayAccountStatus.ready,
      ),
    );
    await authorization.completed;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Unrelated dialog'), findsOneWidget);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('META-1234'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Linux makes the system browser the primary device action', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: LlmAccountManagementPage(gateway: gateway),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'kilocode', 'oauth');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Linux Kilo');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();

    final systemBrowser = find.byKey(
      const ValueKey('device_authorization_open_system'),
    );
    expect(systemBrowser, findsOneWidget);
    expect(tester.widget(systemBrowser), isA<FilledButton>());
    expect(
      find.byKey(const ValueKey('device_authorization_open_in_app')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('device_authorization_cancel')));
    await tester.pumpAndSettle();
  });

  testWidgets('GitHub Enterprise uses its named device authorization guide', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'ghe-copilot');
    expect(find.byKey(const ValueKey('llm_account_paste_credential')), findsNothing);
    final endpointField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText ==
              'GitHub Enterprise instance HTTPS URL',
    );
    expect(endpointField, findsOneWidget);
    await tester.enterText(endpointField, 'https://github.example.com');
    await tester.enterText(find.byType(TextField).at(0), 'GHE account');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();
    expect(oauthAuthorization.githubDeviceAuthorizationAccounts, hasLength(1));
    expect(
      oauthAuthorization.githubDeviceAuthorizationAccounts.single.connectorType,
      'ghe-copilot',
    );
    expect(find.text('Connect GitHub Enterprise Copilot'), findsOneWidget);
    expect(find.text('GITHUB-1234'), findsOneWidget);
    expect(
      find.textContaining('Open the GitHub Enterprise Copilot link'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('device_authorization_cancel')));
    await tester.pumpAndSettle();
  });

  testWidgets('closing while a device grant is delayed cancels its poll', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final lateGrant = Completer<AiGatewayOAuthDeviceAuthorization>();
    oauthAuthorization.delayedNextXaiAuthorization = lateGrant;
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );
    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'xai-oauth');
    await tester.enterText(find.byType(TextField).at(0), 'xAI draft');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();

    expect(find.text('Connect xAI API'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('device_authorization_cancel')));
    await tester.pumpAndSettle();

    final authorization = oauthAuthorization.deviceAuthorization!;
    lateGrant.complete(authorization);
    await tester.pump();
    expect(authorization.cancelled, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Meta Muse OAuth is separately addable from its API key', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );

    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    final museProvider = gateway.providerCatalog.findProvider('muse-code')!;
    expect(museProvider.displayName, 'Meta Muse Code OAuth');
    expect(museProvider.supportedAuthTypes, {'oauth'});
    expect(gateway.providerCatalog.findProvider('meta')!.supportedAuthTypes, {
      'api_key',
    });
    await selectConnector(tester, 'muse-code');
    expect(find.text('ChatAdapter 暂不支持此连接器。'), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), 'Muse account');
    await tester.tap(saveAction());
    await tester.pump();
    await tester.pump();

    expect(
      oauthAuthorization.metaMuseDeviceAuthorizationAccounts,
      hasLength(1),
    );
    expect(
      oauthAuthorization
          .metaMuseDeviceAuthorizationAccounts
          .single
          .connectorType,
      'muse-code',
    );
    expect(find.text('META-1234'), findsOneWidget);
    expect(find.text('https://www.meta.ai/device'), findsNothing);
    expect(await service.listAccounts(), isEmpty);

    await tester.tap(find.byKey(const ValueKey('device_authorization_cancel')));
    await tester.pumpAndSettle();
    expect(oauthAuthorization.deviceAuthorization!.cancelled, isTrue);
    expect(await service.listAccounts(), isEmpty);
  });

  testWidgets('Muse OAuth model editor keeps account entitlements read-only', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'muse-entitlement-editor',
        connectorType: 'muse-code',
        authType: 'oauth',
        displayName: 'Muse account',
        status: LlmAccountStatus.ready,
        models: [
          LlmUpstreamModel(
            id: 'muse-entitled-model',
            upstreamModelId: 'muse-spark-1.3',
            displayName: 'Muse Spark',
          ),
        ],
      ),
      secret: jsonEncode({
        'access_token': 'muse-minted-key',
        'api_key': 'muse-minted-key',
        'dca_token': 'dca:muse-device-token',
        'email': 'muse@example.test',
        'is_subs_active': true,
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    final modelsField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == '上游模型与能力',
      ),
    );
    expect(modelsField.readOnly, isTrue);
    expect(modelsField.controller!.text, 'muse-spark-1.3');
  });

  testWidgets('Grok Build and xAI OAuth modes are separate addable accounts', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final oauthAuthorization = _RecordingOAuthAuthorization();
    final gateway = _testGateway(
      service,
      oauthAuthorization: oauthAuthorization,
    );

    await tester.pumpWidget(
      MaterialApp(home: LlmAccountManagementPage(gateway: gateway)),
    );
    await tester.pumpAndSettle();
    for (final connectorId in [
      'grok-cli',
      'xai-oauth',
      'github',
      'codebuddy-cn',
      'codebuddy-intl',
      'workbuddy',
    ]) {
      final addAccount = find.byTooltip('添加账号').hitTestable();
      if (addAccount.evaluate().isNotEmpty) {
        await tester.tap(addAccount);
        await tester.pumpAndSettle();
      }
      final connector = gateway.providerCatalog.findProvider(connectorId)!;
      if ({'grok-cli', 'xai-oauth', 'github'}.contains(connectorId)) {
        final expected = switch (connectorId) {
          'grok-cli' => 'xAI Grok Build',
          'xai-oauth' => 'xAI API OAuth',
          _ => 'GitHub Copilot',
        };
        expect(connector.displayName, expected);
        expect(connector.supportedAuthTypes, {'oauth'});
      } else {
        expect(connector.displayName, isNotEmpty);
        expect(connector.supportedAuthTypes, contains('oauth'));
      }
      await selectConnector(tester, connectorId, 'oauth');
      expect(find.text('ChatAdapter 暂不支持此连接器。'), findsNothing);
      await tester.enterText(
        find.byType(TextField).at(0),
        '$connectorId account',
      );
      await tester.tap(saveAction());
      await tester.pump();
      await tester.pump();
      if (connectorId == 'github') {
        expect(
          oauthAuthorization
              .githubDeviceAuthorizationAccounts
              .last
              .connectorType,
          connectorId,
        );
        expect(find.text('GITHUB-1234'), findsOneWidget);
        expect(find.text('In Stroom'), findsOneWidget);
      } else if ({
        'codebuddy-cn',
        'codebuddy-intl',
        'workbuddy',
      }.contains(connectorId)) {
        expect(
          oauthAuthorization
              .tencentDeviceAuthorizationAccounts
              .last
              .connectorType,
          connectorId,
        );
        expect(find.text('TENCENT-1234'), findsOneWidget);
        expect(find.text('In Stroom'), findsOneWidget);
      } else {
        expect(
          oauthAuthorization.xaiDeviceAuthorizationAccounts.last.connectorType,
          connectorId,
        );
        expect(
          find.text(
            'XAI-123${oauthAuthorization.xaiDeviceAuthorizationAccounts.length}',
          ),
          findsOneWidget,
        );
      }
      await tester.tap(
        find.byKey(const ValueKey('device_authorization_cancel')),
      );
      await tester.pumpAndSettle();
      expect(await service.listAccounts(), isEmpty);
    }
  });

  test(
    'Kimi Code requests a device code and rejects a malformed response',
    () async {
      var requests = 0;
      final dio = Dio()
        ..httpClientAdapter = _FunctionalAdapter((options) async {
          requests++;
          return ResponseBody.fromString('{}', 200);
        });
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      final gateway = _testGateway(service, oauthDio: dio);
      await expectLater(
        gateway.oauthAuthorization.beginKimiCodeDeviceAuthorization(
          AiGatewayAccount(
            id: 'kimi',
            connectorType: 'kimi-coding',
            authType: 'oauth',
            displayName: 'Kimi Code',
          ),
        ),
        throwsA(isA<AiGatewayOAuthException>()),
      );
      expect(requests, 1);
      expect(await service.listAccounts(), isEmpty);
    },
  );

  test(
    'preserves old Claude setup tokens while refusing new credentials',
    () async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'legacy-claude-setup',
          connectorType: 'claude',
          authType: 'setup_token',
          displayName: 'Legacy Claude',
        ),
        secret: 'old-token',
      );
      final gateway = _testGateway(service);
      final legacy = (await gateway.accountManagement.listAccounts()).single;
      await gateway.accountManagement.saveAccount(legacy);
      expect(await service.readCredential(legacy.id), 'old-token');
      await expectLater(
        gateway.accountManagement.saveAccount(legacy, secret: 'new-token'),
        throwsA(isA<AiGatewayOAuthException>()),
      );
      expect(await service.readCredential(legacy.id), 'old-token');
      await gateway.accountManagement.deleteAccount(legacy.id);
      expect(await service.readCredential(legacy.id), isNull);
    },
  );

  testWidgets('disables Claude subscription authentication methods', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: credentials,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();

    final claudeProvider = _testGateway(service).providerCatalog
        .findProvider('claude')!;
    expect(claudeProvider.supportedAuthTypes, contains('setup_token'));
    await selectConnector(tester, claudeProvider.id);
    expectAuth('api_key');
    expect(await service.listAccounts(), isEmpty);
  });

  testWidgets('legacy AI Studio relay account can be explicitly reconfigured', (
    tester,
  ) async {
    final preferences = _MemoryPreferences()
      ..values[LlmAccountMigrationService.accountsPreferenceKey] = jsonEncode({
        'version': 1,
        'items': [
          {
            'id': 'legacy-aistudio-relay-editor',
            'connectorType': 'aistudio',
            'authType': 'relay',
            'displayName': 'Legacy AI Studio session',
          },
        ],
      });
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    expect(
      find.text('旧版 AI Studio 网页会话连接已停用。请选择 API Key 或受支持的 OAuth 并重新授权。'),
      findsOneWidget,
    );
    expect(find.text('Prepare'), findsNothing);
    expect(find.text('Enter and save'), findsNothing);
    expect(find.text('Verify models'), findsNothing);
    await openRoutes(tester, 'aistudio');
    await tester.pumpAndSettle();
    expect(find.text('API Key').last, findsOneWidget);
    expect(find.text('订阅 OAuth').last, findsOneWidget);
    expect(find.text('旧版 AI Studio relay（已停用）').last, findsOneWidget);
    await chooseAuth(tester, 'api_key');
    expect(find.text('Prepare'), findsOneWidget);
    expect(find.text('Enter and save'), findsOneWidget);
    expect(find.text('Verify models'), findsOneWidget);
  });

  testWidgets('failed account deletion does not run legacy config cleanup', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'delete-failure-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Delete failure account',
      ),
    );
    var cleanupCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(
          gateway: _testGateway(service),
          onAccountDeleted: (_) async {
            cleanupCalled = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除账号').last);
    await tester.pumpAndSettle();
    preferences.failNextSet = true;
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();

    expect(cleanupCalled, isFalse);
    expect((await service.listAccounts()).single.id, 'delete-failure-account');
    expect(find.text('账号删除失败。'), findsOneWidget);
  });

  testWidgets('failed Devin CLI account deletion retains its login', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'devin-delete-failure',
        connectorType: 'devin-cli-agentic',
        authType: 'cli_session',
        displayName: 'Devin CLI account',
        status: LlmAccountStatus.ready,
      ),
    );
    final localCli = _RecordingDevinCliAcpService();

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, devinCliAcpService: localCli),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除账号').last);
    await tester.pumpAndSettle();
    preferences.failNextSet = true;
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();

    expect(localCli.logoutAccounts, isEmpty);
    expect((await service.listAccounts()).single.id, 'devin-delete-failure');
    expect(find.text('账号删除失败。'), findsOneWidget);
  });

  testWidgets('failed CLI cleanup after deletion restores the account', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'devin-cleanup-failure',
        connectorType: 'devin-cli-agentic',
        authType: 'cli_session',
        displayName: 'Devin CLI account',
        status: LlmAccountStatus.ready,
      ),
    );
    final localCli = _RecordingDevinCliAcpService()
      ..logoutError = StateError('temporary local cleanup failure');

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, devinCliAcpService: localCli),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除账号').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();

    expect(localCli.logoutAccounts, hasLength(1));
    expect((await service.listAccounts()).single.id, 'devin-cleanup-failure');
    expect(find.text('账号删除失败。'), findsOneWidget);
  });

  test(
    'xAI OAuth account deletion revokes its discovered refresh endpoint',
    () async {
      final requests = <RequestOptions>[];
      final dio = Dio()
        ..httpClientAdapter = _FunctionalAdapter((options) async {
          requests.add(options);
          if (options.uri.path == '/.well-known/openid-configuration') {
            return ResponseBody.fromString(
              jsonEncode({
                'issuer': 'https://auth.x.ai',
                'revocation_endpoint': 'https://auth.x.ai/oauth2/revoke',
              }),
              200,
              headers: const {
                'content-type': ['application/json'],
              },
            );
          }
          return ResponseBody.fromString('', 200);
        });
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'xai-oauth-revoke',
          connectorType: 'xai-oauth',
          authType: 'oauth',
          displayName: 'xAI OAuth account',
        ),
        secret: jsonEncode({
          'access_token': 'fixture-access-token',
          'refresh_token': 'fixture-refresh-token',
        }),
      );
      final gateway = _testGateway(service, oauthDio: dio);
      final account = (await gateway.accountManagement.listAccounts()).single;

      expect(
        await gateway.oauthAuthorization.deleteAccountAndRevoke(account),
        isTrue,
      );

      expect(requests, hasLength(2));
      expect(
        requests.first.uri.toString(),
        'https://auth.x.ai/.well-known/openid-configuration',
      );
      expect(requests.last.uri.toString(), 'https://auth.x.ai/oauth2/revoke');
      expect(requests.last.data, {
        'client_id': LlmOAuthTokenClient.xaiClientId,
        'token': 'fixture-refresh-token',
        'token_type_hint': 'refresh_token',
      });
      expect(await service.getAccount(account.id), isNull);
    },
  );

  test('Tencent OAuth deletion succeeds without a revoke endpoint', () async {
    for (final connectorType in [
      'codebuddy-cn',
      'codebuddy-intl',
      'workbuddy',
    ]) {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: '$connectorType-oauth-delete',
          connectorType: connectorType,
          authType: 'oauth',
          displayName: '$connectorType account',
        ),
        secret: jsonEncode({
          'access_token': 'access-token',
          'refresh_token': 'refresh-token',
        }),
      );
      final gateway = _testGateway(service);
      final account = (await gateway.accountManagement.listAccounts()).single;

      expect(
        await gateway.oauthAuthorization.deleteAccountAndRevoke(account),
        isTrue,
      );
      expect(await service.getAccount(account.id), isNull);
      expect(await service.readCredential(account.id), isNull);
    }
  });

  test(
    'cancelling WorkBuddy model discovery removes its temporary account',
    () async {
      final discoveryStarted = Completer<void>();
      final discoveryResponse = Completer<ResponseBody>();
      final discoveryDio = Dio()
        ..httpClientAdapter = _FunctionalAdapter((options) async {
          if (options.uri.path == '/v3/config') {
            discoveryStarted.complete();
            return discoveryResponse.future;
          }
          throw StateError('Unexpected model-discovery request');
        });
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
        dio: discoveryDio,
      );
      const originalCredential = '{"access_token":"existing-access"}';
      final originalAccount = LlmAccount(
        id: 'workbuddy-cancel-discovery',
        connectorType: 'workbuddy',
        authType: 'oauth',
        displayName: 'Existing WorkBuddy',
        status: LlmAccountStatus.ready,
      );
      await service.saveAccount(originalAccount, secret: originalCredential);
      final oauthDio = Dio()
        ..httpClientAdapter = _FunctionalAdapter((options) async {
          if (options.uri.path.endsWith('/state')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 0,
                'data': {
                  'state': 'device-state',
                  'authUrl': 'https://www.workbuddy.ai/device',
                },
              }),
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'code': 0,
              'data': {
                'accessToken': 'workbuddy-access',
                'refreshToken': 'workbuddy-refresh',
                'expiresIn': 3600,
              },
            }),
            200,
          );
        });
      final gateway = _testGateway(service, oauthDio: oauthDio);
      final authorization = await gateway.oauthAuthorization
          .beginTencentDeviceAuthorization(
            AiGatewayAccount(
              id: 'workbuddy-cancel-discovery',
              connectorType: 'workbuddy',
              authType: 'oauth',
              displayName: 'WorkBuddy',
            ),
          );

      await discoveryStarted.future;
      authorization.cancel();
      discoveryResponse.complete(
        ResponseBody.fromString(
          jsonEncode({
            'data': {'models': []},
          }),
          200,
        ),
      );
      await expectLater(
        authorization.completed,
        throwsA(isA<AiGatewayOAuthException>()),
      );
      final remainingAccount = (await service.listAccounts()).single;
      expect(remainingAccount.id, originalAccount.id);
      expect(remainingAccount.displayName, originalAccount.displayName);
      expect(remainingAccount.status, originalAccount.status);
      expect(remainingAccount.models, isEmpty);
      expect(
        await service.readCredential('workbuddy-cancel-discovery'),
        originalCredential,
      );
    },
  );

  testWidgets('does not revoke OAuth while local account deletion fails', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: credentials,
    );
    final account = await service.saveAccount(
      LlmAccount(
        id: 'oauth-delete-failure',
        connectorType: 'gemini',
        authType: 'oauth',
        displayName: 'Gemini OAuth account',
        status: LlmAccountStatus.ready,
      ),
      secret: jsonEncode({'refresh_token': 'still-valid-refresh-token'}),
    );
    var revocationCalls = 0;
    final oauthDio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            revocationCalls++;
            handler.resolve(Response(requestOptions: options, statusCode: 200));
          },
        ),
      );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(
          gateway: _testGateway(service, oauthDio: oauthDio),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除账号').last);
    await tester.pumpAndSettle();
    preferences.failNextSet = true;
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();

    expect(revocationCalls, 0);
    expect((await service.listAccounts()).single.id, account.id);
    expect(
      await service.readCredential(account.id),
      contains('still-valid-refresh-token'),
    );
    expect(find.text('账号删除失败。'), findsOneWidget);
    expect(find.textContaining('OAuth 撤销失败'), findsNothing);
  });

  testWidgets('deletes a local OAuth account when provider revocation fails', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    final account = await service.saveAccount(
      LlmAccount(
        id: 'oauth-revocation-failure',
        connectorType: 'gemini',
        authType: 'oauth',
        displayName: 'Gemini OAuth account',
        status: LlmAccountStatus.ready,
      ),
      secret: jsonEncode({'access_token': 'access-without-refresh-token'}),
    );
    var cleanupCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(
          gateway: _testGateway(service),
          onAccountDeleted: (_) async {
            cleanupCalled = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除账号').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();

    expect(await service.getAccount(account.id), isNull);
    expect(await service.readCredential(account.id), isNull);
    expect(cleanupCalled, isTrue);
    expect(find.text('账号已删除，但 OAuth 撤销失败。请到提供商账户设置中撤销授权。'), findsOneWidget);
  });

  testWidgets('shows unknown quota and connection readiness as unknown', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'local-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Local endpoint',
        status: LlmAccountStatus.unknown,
        endpointConfig: {'baseUrl': 'https://example.test/v1'},
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Local endpoint'), findsOneWidget);
    expect(find.text('额度未知'), findsNothing);
    await _openManagementDetail(tester, 'Local endpoint');
    expect(find.text('连接状态未知'), findsOneWidget);
    expect(find.text('未知'), findsOneWidget);
  });

  testWidgets(
    'requires a Gemini client secret when changing an API-key account to OAuth',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'api-key-to-gemini-oauth',
          connectorType: 'gemini',
          authType: 'api_key',
          displayName: 'Existing API-key account',
        ),
        secret: 'existing-api-key',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await openRoutes(tester, 'gemini');
      await tester.pumpAndSettle();
      await tester.tap(find.text('订阅 OAuth').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Google Cloud project ID',
        ),
        'my-cloud-project',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              fieldLabel(widget) == 'Google OAuth Desktop client ID',
        ),
        'desktop-client.apps.googleusercontent.com',
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      expect(
        find.text('请提供 Google OAuth Desktop client ID 和对应的 client secret。'),
        findsOneWidget,
      );
      expect((await service.listAccounts()).single.authType, 'api_key');
    },
  );

  testWidgets(
    'requires reauthorization when changing a Gemini OAuth client secret',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'gemini-oauth-client-secret-change',
          connectorType: 'gemini',
          authType: 'oauth',
          displayName: 'Gemini OAuth account',
          status: LlmAccountStatus.ready,
          endpointConfig: const {
            'clientId': 'desktop-client.apps.googleusercontent.com',
            'googleCloudProjectId': 'my-cloud-project',
          },
        ),
        secret: jsonEncode({
          'access_token': 'old-gemini-access',
          'refresh_token': 'old-gemini-refresh',
          'client_id': 'desktop-client.apps.googleusercontent.com',
          'client_secret': 'old-client-secret',
        }),
      );
      final oauthAuthorization = _RecordingOAuthAuthorization();

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(
            gateway: _testGateway(
              service,
              oauthAuthorization: oauthAuthorization,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              fieldLabel(widget) == 'Google OAuth client secret',
        ),
        'new-client-secret',
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      expect(oauthAuthorization.configurations, hasLength(1));
      expect(
        oauthAuthorization.configurations.single['clientSecret'],
        'new-client-secret',
      );
      final account = (await service.listAccounts()).single;
      final credential =
          jsonDecode((await service.readCredential(account.id))!) as Map;
      expect(credential['client_secret'], 'old-client-secret');
    },
  );

  testWidgets(
    'requires reauthorization when changing an existing Gemini OAuth client ID',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'gemini-oauth-client-id-change',
          connectorType: 'gemini',
          authType: 'oauth',
          displayName: 'Gemini OAuth account',
          status: LlmAccountStatus.ready,
          endpointConfig: const {
            'clientId': 'old-client.apps.googleusercontent.com',
            'googleCloudProjectId': 'my-cloud-project',
          },
        ),
        secret: jsonEncode({
          'access_token': 'old-gemini-access',
          'refresh_token': 'old-gemini-refresh',
          'client_id': 'old-client.apps.googleusercontent.com',
          'client_secret': 'old-client-secret',
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              fieldLabel(widget) == 'Google OAuth Desktop client ID',
        ),
        'new-client.apps.googleusercontent.com',
      );
      await tester.ensureVisible(saveAction().last);
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final unchanged = (await service.listAccounts()).single;
      final unchangedCredential =
          jsonDecode((await service.readCredential(unchanged.id))!) as Map;
      expect(
        unchanged.endpointConfig['clientId'],
        'old-client.apps.googleusercontent.com',
      );
      expect(
        unchangedCredential['client_id'],
        'old-client.apps.googleusercontent.com',
      );
      expect(
        find.text('请提供 Google OAuth Desktop client ID 和对应的 client secret。'),
        findsOneWidget,
      );
    },
  );

  testWidgets('shows connector remaining quota and named quota signals', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'reported-quota-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Reported quota account',
        status: LlmAccountStatus.ready,
      ),
    );
    final accountsEnvelope = jsonDecode(
      preferences.values[LlmAccountMigrationService.accountsPreferenceKey]!,
    ) as Map;
    final accountRecord = Map<String, dynamic>.from(
      (accountsEnvelope['items'] as List).single as Map,
    );
    accountRecord['remainingQuota'] = {
      'state': 'reported',
      'value': 250,
      'unit': 'credits',
      'source': 'test.connector',
      'observedAt': DateTime.utc(2026, 10, 18).toIso8601String(),
    };
    accountRecord['quotaSignals'] = {
      'dailyRemainingPercent': {
        'state': 'reported',
        'value': 75,
        'unit': 'percent',
        'source': 'test.daily',
        'observedAt': DateTime.utc(2026, 10, 18).toIso8601String(),
      },
    };
    accountsEnvelope['items'] = [accountRecord];
    preferences.values[LlmAccountMigrationService.accountsPreferenceKey] =
        jsonEncode(accountsEnvelope);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    await _openManagementDetail(tester, 'Reported quota account');
    expect(find.text('Remaining quota 250 credits'), findsOneWidget);
    expect(find.text('Daily quota remaining: 75 percent'), findsOneWidget);
    expect(find.text('Quota unknown'), findsNothing);
  });

  testWidgets(
    'labels Bedrock static and default-chain credential sources accurately',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'bedrock-static-label',
          connectorType: 'bedrock',
          authType: 'aws_credentials',
          displayName: 'Bedrock static',
          endpointConfig: const {'region': 'us-east-1'},
        ),
        secret: '{"AccessKeyId":"AKID","SecretAccessKey":"safe-secret"}',
      );
      await service.saveAccount(
        LlmAccount(
          id: 'bedrock-chain-label',
          connectorType: 'bedrock',
          authType: 'aws_credential_chain',
          displayName: 'Bedrock chain',
          endpointConfig: const {'region': 'us-east-1'},
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();

      await _openManagementDetail(tester, 'Bedrock static');
      expect(find.text('授权来源：AWS Bedrock 用户提供的静态凭据'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Bedrock chain');
      expect(find.text('授权来源：AWS 默认凭据链'), findsOneWidget);
    },
  );

  testWidgets('labels Bedrock static access-key fields accurately', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectConnector(tester, 'bedrock');
    await openRoutes(tester, 'bedrock');
    await tester.pumpAndSettle();

    expect(
      find.text('AWS Access + Secret Key（Session Token 可选）'),
      findsWidgets,
    );
    expect(find.text('Amazon Bedrock API Key'), findsOneWidget);
  });

  testWidgets('clearing Vertex project ID removes the stored override', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'vertex-cleared-project',
        connectorType: 'vertex',
        authType: 'api_key',
        displayName: 'Vertex account',
        endpointConfig: const {
          'projectId': 'stale-project',
          'location': 'us-central1',
        },
      ),
      secret: 'vertex-api-key',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(3), '');
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.endpointConfig, isNot(contains('projectId')));
    expect(await service.readCredential(saved.id), 'vertex-api-key');
  });

  testWidgets(
    'saves Bedrock region and default credential chain without a secret',
    (tester) async {
      final credentials = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: credentials,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await selectCustom(tester);
      await tester.enterText(
        find.byType(TextField).at(0),
        'Production Bedrock',
      );
      await selectConnector(tester, 'bedrock');
      await openRoutes(tester, 'bedrock');
      await tester.pumpAndSettle();
      await tester.tap(find.text('AWS 默认凭据链').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(2), 'us-west-2');
      await tester.tap(saveAction());
      await tester.pumpAndSettle();

      final account = (await service.listAccounts()).single;
      expect(account.connectorType, 'bedrock');
      expect(account.authType, 'aws_credential_chain');
      expect(account.endpointConfig['region'], 'us-west-2');
      expect(account.credentialRef, isNull);
      expect(credentials.values, isEmpty);
    },
  );

  testWidgets(
    'Vertex account form stores project and location outside credentials',
    (tester) async {
      final credentials = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: credentials,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await selectCustom(tester);
      await tester.enterText(find.byType(TextField).at(0), 'Vertex production');
      await selectConnector(tester, 'vertex');
      await tester.enterText(find.byType(TextField).at(2), 'europe-west4');
      await tester.enterText(find.byType(TextField).at(3), 'stroom-project');
      await tester.enterText(
        find.byType(TextField).at(4),
        'vertex-key-for-test',
      );
      await tester.tap(saveAction());
      await tester.pumpAndSettle();

      final account = (await service.listAccounts()).single;
      expect(account.connectorType, 'vertex');
      expect(account.endpointConfig['location'], 'europe-west4');
      expect(account.endpointConfig.containsKey('region'), isFalse);
      expect(account.endpointConfig['projectId'], 'stroom-project');
      expect(account.credentialRef, isNotNull);
      expect(credentials.values.values.single, 'vertex-key-for-test');
      expect(
        LlmNativeRequestBuilder()
            .build(
              account: account,
              credential: 'vertex-key-for-test',
              modelId: 'gemini-3.1-pro',
              body: const {'contents': []},
            )
            .uri
            .toString(),
        'https://europe-west4-aiplatform.googleapis.com/v1/projects/stroom-project/locations/europe-west4/publishers/google/models/gemini-3.1-pro:generateContent',
      );
    },
  );

  testWidgets(
    'Vertex AI Partners account form stores project and region securely',
    (tester) async {
      final preferences = _MemoryPreferences();
      final credentials = _MemoryCredentialStore();
      final service = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: credentials,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加账号'));
      await tester.pumpAndSettle();
      await selectCustom(tester);
      await tester.enterText(find.byType(TextField).at(0), 'Vertex partners');
      await selectConnector(tester, 'vertex-partner');
      await tester.enterText(find.byType(TextField).at(2), 'us-central1');
      await tester.enterText(find.byType(TextField).at(3), 'stroom-project');
      await tester.enterText(find.byType(TextField).at(4), 'partner-key');
      preferences.failNextSet = true;
      await tester.tap(saveAction());
      await tester.pumpAndSettle();
      expect(find.text('账号保存失败。请检查账号信息和安全存储状态。'), findsOneWidget);
      expect(await service.listAccounts(), isEmpty);
      await tester.tap(saveAction());
      await tester.pumpAndSettle();

      final account = (await service.listAccounts()).single;
      expect(account.connectorType, 'vertex-partner');
      expect(account.authType, 'api_key');
      expect(account.endpointConfig['location'], 'us-central1');
      expect(account.endpointConfig['projectId'], 'stroom-project');
      expect(credentials.values.values.single, 'partner-key');
    },
  );

  testWidgets('Vertex generic OAuth is excluded without a public flow', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).at(0), 'Vertex OAuth policy');
    await selectConnector(tester, 'vertex');
    await openRoutes(tester, 'vertex');
    await tester.pumpAndSettle();
    expect(find.text('Google OAuth Access Token'), findsNothing);
    expect(
      _testGateway(service).providerCatalog
          .findProvider('vertex')!
          .authTypeLimitations['oauth'],
      contains('No public third-party OAuth inference flow'),
    );
  });

  testWidgets('legacy Vertex OAuth edit requires supported reconfiguration', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: credentials,
    );
    await service.saveAccount(
      LlmAccount(
        id: 'legacy-vertex-oauth',
        connectorType: 'vertex',
        authType: 'api_key',
        displayName: 'Legacy Vertex OAuth',
      ),
      secret: 'legacy-vertex-oauth-token',
    );
    final accountsEnvelope = jsonDecode(
      preferences.values[LlmAccountMigrationService.accountsPreferenceKey]!,
    ) as Map<String, dynamic>;
    final accountRecord = Map<String, dynamic>.from(
      (accountsEnvelope['items'] as List).single as Map,
    );
    accountRecord['authType'] = 'oauth';
    accountsEnvelope['items'] = [accountRecord];
    preferences.values[LlmAccountMigrationService.accountsPreferenceKey] =
        jsonEncode(accountsEnvelope);
    expect((await service.listAccounts()).single.authType, 'oauth');
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      findsNothing,
    );
    expect(find.text('请选择受支持的认证方式后再保存此账号。'), findsOneWidget);

    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    expect(find.textContaining('请选择受支持的认证方式后再保存此账号。'), findsWidgets);
    expect((await service.listAccounts()).single.authType, 'oauth');
    expect(
      await service.readCredential('legacy-vertex-oauth'),
      'legacy-vertex-oauth-token',
    );

    await openRoutes(tester, 'vertex');
    await tester.pumpAndSettle();
    await chooseAuth(tester, 'api_key');
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField && fieldLabel(widget) == '凭据',
      ),
      'replacement-vertex-api-key',
    );
    await tester.ensureVisible(saveAction().last);
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    expect((await service.listAccounts()).single.authType, 'api_key');
    expect(
      await service.readCredential('legacy-vertex-oauth'),
      'replacement-vertex-api-key',
    );
  });

  testWidgets('editing Vertex ignores non-string stored project fields', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'vertex-malformed-project',
        connectorType: 'vertex',
        authType: 'api_key',
        displayName: 'Vertex malformed project',
        endpointConfig: const {'projectId': 123, 'location': 'us-central1'},
      ),
      secret: 'vertex-api-key',
    );
    final accountsEnvelope = jsonDecode(
      preferences.values[LlmAccountMigrationService.accountsPreferenceKey]!,
    ) as Map<String, dynamic>;
    final accountRecord = Map<String, dynamic>.from(
      (accountsEnvelope['items'] as List).single as Map,
    );
    accountRecord['endpointConfig'] = {
      'projectId': 123,
      'location': 42,
      'region': 42,
    };
    accountsEnvelope['items'] = [accountRecord];
    preferences.values[LlmAccountMigrationService.accountsPreferenceKey] =
        jsonEncode(accountsEnvelope);

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();

    final projectIdField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Google Cloud 项目 ID',
      ),
    );
    expect(projectIdField.controller?.text, isEmpty);
    final regionField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Vertex 区域',
      ),
    );
    expect(regionField.controller?.text, 'us-central1');
  });

  testWidgets('saves an account with no authentication and no secret', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await selectCustom(tester);
    await tester.enterText(find.byType(TextField).at(0), 'Local endpoint');
    await tester.enterText(
      find.byType(TextField).at(1),
      'https://example.test/v1',
    );
    await tester.enterText(find.byType(TextField).at(3), 'local-model,vision');
    await tester.pumpAndSettle();
    await openRoutes(tester, 'openai-compatibility');
    await tester.tap(find.text('无认证').last);
    await tester.pumpAndSettle();
    await tester.tap(saveAction());
    await tester.pumpAndSettle();

    final account = (await service.listAccounts()).single;
    expect(account.displayName, 'Local endpoint');
    expect(account.authType, 'none');
    expect(account.credentialRef, isNull);
  });

  testWidgets('account edits preserve unknown model capability metadata', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    const capabilities = <String, dynamic>{
      'streaming': true,
      'vendorMode': 'unknown',
      'metadata': {'source': 'legacy-import'},
    };
    await service.saveAccount(
      LlmAccount(
        id: 'unknown-capability-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Unknown capability account',
        models: [
          LlmUpstreamModel(
            id: 'unknown-capability-model',
            upstreamModelId: 'unknown-capability-model',
            displayName: 'Unknown capability model',
            capabilities: capabilities,
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).at(0),
      'Renamed capability account',
    );
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.displayName, 'Renamed capability account');
    expect(saved.models.single.capabilities, capabilities);
  });

  testWidgets(
    'compact group actions cannot delete a stable legacy model identity',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      const accountId = 'legacy-group-account';
      const localModelId = 'legacy-local-model';
      final groupId = stableLlmModelGroupId(accountId, localModelId);
      await service.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Legacy group account',
          models: const [
            LlmUpstreamModel(
              id: localModelId,
              upstreamModelId: 'gpt-legacy',
              displayName: 'Legacy model',
            ),
          ],
        ),
      );
      await service.saveModelGroup(
        LlmModelGroup(
          id: groupId,
          displayName: 'Legacy model group',
          legacyModelId: 'gpt-legacy',
          members: const [
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: localModelId,
              upstreamModelId: 'gpt-legacy',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('模型组'));
      await tester.pumpAndSettle();

      expect(find.byType(PopupMenuButton<String>), findsNothing);
      await tester.tap(find.text('Legacy model group'));
      await tester.pumpAndSettle();

      Future<void> expectProtectedDeleteMenu() async {
        await _openFirstManagementDetail(tester);
        await tester.tap(find.byType(PopupMenuButton<String>).last);
        await tester.pumpAndSettle();
        final deleteItem = tester.widget<PopupMenuItem<String>>(
          find
              .byWidgetPredicate(
                (widget) =>
                    widget is PopupMenuItem<String> && widget.value == 'delete',
              )
              .last,
        );
        expect(deleteItem.enabled, isFalse);
        expect(find.text('保留旧会话模型组'), findsOneWidget);
        await tester.tapAt(const Offset(0, 0));
        await tester.pumpAndSettle();
      }

      await expectProtectedDeleteMenu();
      expect(await service.listModelGroups(), hasLength(1));
    },
  );

  testWidgets(
    'detail edits refresh the overview and deletions close the detail route',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'detail-mutation-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Account before edit',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'detail-mutation-model',
              upstreamModelId: 'gpt-detail-mutation',
              displayName: 'Detail mutation model',
            ),
          ],
        ),
      );
      await service.saveModelGroup(
        LlmModelGroup(
          id: 'detail-mutation-group',
          displayName: 'Group before edit',
          members: const [
            LlmModelGroupMember(
              accountId: 'detail-mutation-account',
              localModelId: 'detail-mutation-model',
              upstreamModelId: 'gpt-detail-mutation',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('模型组'));
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Group before edit');
      await tester.tap(find.byTooltip('编辑模型组'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Edited group');
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();
      expect(find.text('Edited group'), findsNWidgets(2));
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await _openFirstManagementDetail(tester);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除模型组').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除').last);
      await tester.pumpAndSettle();
      expect(find.text('还没有模型组。'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);

      await tester.tap(find.text('账号'));
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Account before edit');
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Edited account');
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();
      expect(find.text('Edited account'), findsNWidgets(2));
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await _openFirstManagementDetail(tester);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除账号').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除').last);
      await tester.pumpAndSettle();
      expect(find.text('还没有 LLM 账号。'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(await service.listAccounts(), isEmpty);
      expect(await service.listModelGroups(), isEmpty);
    },
  );

  testWidgets(
    'finishing a detail edit after backing out keeps the management page open',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'late-detail-edit-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Late edit account',
        ),
      );
      final callbackStarted = Completer<void>();
      final finishCallback = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(
            gateway: _testGateway(service),
            onAccountSaved: (_) async {
              callbackStarted.complete();
              await finishCallback.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openManagementDetail(tester, 'Late edit account');
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'Saved late account',
      );
      await tester.tap(saveAction().last);
      await tester.pump();
      await tester.pump();
      await callbackStarted.future;

      await tester.pageBack();
      await tester.pumpAndSettle();
      finishCallback.complete();
      await tester.pumpAndSettle();

      expect(find.text('Saved late account'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(await service.listAccounts(), hasLength(1));
    },
  );

  testWidgets(
    'editing an anchor upstream model preserves its stable group mapping',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      const accountId = 'edited-anchor';
      const localModelId = 'stable-local-model';
      final groupId = stableLlmModelGroupId(accountId, localModelId);
      await service.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Edited anchor',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: localModelId,
              upstreamModelId: 'old-upstream-model',
              displayName: 'Original model',
              capabilities: {'streaming': true},
            ),
          ],
        ),
      );
      await service.saveModelGroup(
        LlmModelGroup(
          id: groupId,
          displayName: 'Stable model',
          legacyModelId: 'old-upstream-model',
          legacyProviderName: 'Edited anchor',
          members: const [
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: localModelId,
              upstreamModelId: 'old-upstream-model',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).at(3),
        'new-upstream-model,streaming',
      );
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final savedAccount = (await service.listAccounts()).single;
      final savedGroup = (await service.listModelGroups()).single;
      expect(savedAccount.models.single.id, localModelId);
      expect(savedAccount.models.single.upstreamModelId, 'new-upstream-model');
      expect(savedGroup.id, groupId);
      expect(savedGroup.members.single.localModelId, localModelId);
      expect(savedGroup.members.single.upstreamModelId, 'new-upstream-model');
      final selectorConfig = buildLlmModelGroupProviderConfigs(
        accounts: [savedAccount],
        groups: [savedGroup],
      ).single;
      expect(selectorConfig.id, groupId);
      expect(selectorConfig.models.single.id, localModelId);
      expect(selectorConfig.models.single.modelId, 'old-upstream-model');
    },
  );

  testWidgets(
    'replacing a deleted stable-group anchor keeps its encoded local model ID',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      const localModelId = 'legacy-local-model';
      final groupId = stableLlmModelGroupId(
        'deleted-anchor-account',
        localModelId,
      );
      await service.saveAccount(
        LlmAccount(
          id: 'replacement-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Replacement account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'replacement-model-record',
              upstreamModelId: 'replacement-upstream-model',
              displayName: 'Replacement model',
            ),
          ],
        ),
      );
      await service.saveModelGroup(
        LlmModelGroup(
          id: groupId,
          displayName: 'Retained stable group',
          legacyModelId: 'legacy-upstream-model',
          legacyProviderName: 'Deleted account',
          members: const [],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('模型组'));
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.byTooltip('编辑模型组'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加成员'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加').last);
      await tester.pumpAndSettle();
      final replacementAlias = find.byKey(
        const ValueKey('local_alias_replacement-account_0'),
      );
      expect(tester.widget<TextFormField>(replacementAlias).enabled, isFalse);

      await tester.tap(find.text('添加成员').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加').last);
      await tester.pumpAndSettle();

      final duplicateAlias = find.byKey(
        const ValueKey('local_alias_replacement-account_1'),
      );
      expect(tester.widget<TextFormField>(duplicateAlias).enabled, isTrue);
      expect(
        find.text(
          'This account already uses that local model reference in this group.',
        ),
        findsWidgets,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed,
        isNull,
      );
      await tester.enterText(duplicateAlias, 'secondary-local-model');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed,
        isNotNull,
      );
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final savedGroup = (await service.listModelGroups()).single;
      expect(savedGroup.id, groupId);
      expect(savedGroup.members, hasLength(2));
      expect(
        savedGroup.members.any(
          (member) =>
              member.accountId == 'replacement-account' &&
              member.localModelId == localModelId,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'editing an imported OCR endpoint switches back to base URL behavior',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'legacy-ocr-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Legacy OCR',
          status: LlmAccountStatus.ready,
          endpointConfig: const {
            'baseUrl': 'https://legacy.example.test/ocr/custom?region=west',
            'legacyOcrProviderConfigId': 'legacy-ocr-source',
            'legacyOcrFullEndpoint': true,
          },
          models: const [
            LlmUpstreamModel(
              id: 'legacy-ocr-model',
              upstreamModelId: 'vision-model',
              displayName: 'Vision model',
              capabilities: {'vision': true},
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.text('编辑账号'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).at(1),
        'https://edited.example.test/v1',
      );
      await tester.tap(saveAction().last);
      await tester.pumpAndSettle();

      final savedAccount = (await service.listAccounts()).single;
      expect(
        savedAccount.endpointConfig.containsKey('legacyOcrFullEndpoint'),
        isFalse,
      );
      final request = LlmNativeRequestBuilder().build(
        account: savedAccount,
        credential: null,
        modelId: 'vision-model',
        body: const {'model': 'vision-model', 'messages': []},
      );
      expect(
        request.uri.toString(),
        'https://edited.example.test/v1/chat/completions',
      );
    },
  );

  testWidgets('clearing an account endpoint removes stale endpoint aliases', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'cleared-endpoint-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Endpoint account',
        status: LlmAccountStatus.ready,
        endpointConfig: const {
          'baseUrl': 'https://old.example.test/v1',
          'host': 'https://old-host.example.test/v1',
          'apiBase': 'https://stale.example.test/v1',
        },
        models: const [
          LlmUpstreamModel(
            id: 'cleared-endpoint-model',
            upstreamModelId: 'clear-endpoint-model',
            displayName: 'Clear endpoint model',
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.text('编辑账号'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '');
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listAccounts()).single;
    expect(saved.endpointConfig, isNot(contains('baseUrl')));
    expect(saved.endpointConfig, isNot(contains('host')));
    expect(saved.endpointConfig, isNot(contains('apiBase')));
  });

  testWidgets(
    'account policy hides group-only strategy and fallback controls',
    (tester) async {
      final service = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'policy-editor-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Policy account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'policy-editor-model',
              upstreamModelId: 'policy-model',
              displayName: 'Policy model',
            ),
          ],
        ),
      );
      await service.saveModelGroup(
        LlmModelGroup(
          id: 'policy-editor-group',
          displayName: 'Policy group',
          members: const [
            LlmModelGroupMember(
              accountId: 'policy-editor-account',
              localModelId: 'policy-model',
              upstreamModelId: 'policy-model',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('额度与并发策略'));
      await tester.pumpAndSettle();

      expect(find.text('并发上限'), findsWidgets);
      expect(find.text('同优先级选择'), findsNothing);
      expect(find.text('跨账号回退范围'), findsNothing);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.text('模型组'));
      await tester.pumpAndSettle();
      await _openFirstManagementDetail(tester);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('额度与回退策略'));
      await tester.pumpAndSettle();

      expect(find.text('同优先级选择'), findsOneWidget);
      expect(find.text('跨账号回退范围'), findsOneWidget);
    },
  );

  testWidgets('changing a member priority preserves its edited local ID', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final account = LlmAccount(
      id: 'priority-account',
      connectorType: 'openai-compatibility',
      authType: 'none',
      displayName: 'Priority account',
      status: LlmAccountStatus.ready,
      models: const [
        LlmUpstreamModel(
          id: 'priority-upstream-model',
          upstreamModelId: 'gpt-priority',
          displayName: 'Priority model',
        ),
      ],
    );
    await service.saveAccount(account);
    await service.saveModelGroup(
      LlmModelGroup(
        id: 'custom-priority-group',
        displayName: 'Priority group',
        members: const [
          LlmModelGroupMember(
            accountId: 'priority-account',
            localModelId: 'original-local-model',
            upstreamModelId: 'gpt-priority',
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('模型组'));
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byTooltip('编辑模型组'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'edited-local-model',
    );
    await tester.tap(find.byType(DropdownButtonFormField<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('层级 1').last);
    await tester.pumpAndSettle();
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listModelGroups()).single;
    expect(saved.members.single.localModelId, 'edited-local-model');
    expect(saved.members.single.priorityTier, 1);
  });

  testWidgets('member selection follows the first duplicate upstream model', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'duplicate-upstream-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Duplicate upstream account',
        models: const [
          LlmUpstreamModel(
            id: 'duplicate-record-a',
            upstreamModelId: 'same-upstream-model',
            displayName: 'Model record A',
            capabilities: {'vision': false},
          ),
          LlmUpstreamModel(
            id: 'duplicate-record-b',
            upstreamModelId: 'same-upstream-model',
            displayName: 'Model record B',
            capabilities: {'vision': true},
          ),
        ],
      ),
    );
    await service.saveModelGroup(
      LlmModelGroup(
        id: 'duplicate-upstream-group',
        displayName: 'Duplicate upstream group',
        members: const [
          LlmModelGroupMember(
            accountId: 'duplicate-upstream-account',
            localModelId: 'duplicate-local-model',
            upstreamModelId: 'same-upstream-model',
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('模型组'));
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byTooltip('编辑模型组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加成员'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final modelDropdown = find.byType(DropdownButtonFormField<String>).last;
    final modelButton = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: modelDropdown,
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(modelButton.items?.map((item) => item.value).toList(), [
      'duplicate-record-a',
    ]);
    await tester.tap(modelDropdown);
    await tester.pumpAndSettle();
    expect(find.text('Model record A'), findsWidgets);
    expect(find.text('Model record B'), findsNothing);
    await tester.tap(find.text('Model record A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加').last);
    await tester.pumpAndSettle();
    await tester.tap(saveAction().last);
    await tester.pumpAndSettle();

    final saved = (await service.listModelGroups()).single;
    expect(saved.members.last.upstreamModelId, 'same-upstream-model');
    final selectorConfig = buildLlmModelGroupProviderConfigs(
      accounts: await service.listAccounts(),
      groups: [saved],
    ).single;
    final capabilityMetadata =
        selectorConfig
                .models
                .single
                .legacyFields[kLlmModelCapabilitiesConfigField]
            as Map;
    expect(capabilityMetadata['vision'], isFalse);
  });

  testWidgets('explains and blocks mixed-protocol group members', (
    tester,
  ) async {
    final credentials = _MemoryCredentialStore();
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: credentials,
    );
    await service.saveAccount(
      LlmAccount(
        id: 'claude-anchor',
        connectorType: 'claude',
        authType: 'api_key',
        displayName: 'Claude anchor',
        models: const [
          LlmUpstreamModel(
            id: 'claude-model-record',
            upstreamModelId: 'claude-sonnet',
            displayName: 'Claude model',
          ),
        ],
      ),
      secret: 'claude-key',
    );
    await service.saveAccount(
      LlmAccount(
        id: 'openai-fallback',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'OpenAI fallback',
        models: const [
          LlmUpstreamModel(
            id: 'openai-model-record',
            upstreamModelId: 'gpt-model',
            displayName: 'OpenAI model',
          ),
        ],
      ),
    );
    await service.saveModelGroup(
      LlmModelGroup(
        id: stableLlmModelGroupId('claude-anchor', 'local-model'),
        displayName: 'Chat model',
        members: const [
          LlmModelGroupMember(
            accountId: 'claude-anchor',
            localModelId: 'local-model',
            upstreamModelId: 'claude-sonnet',
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('模型组'));
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byTooltip('编辑模型组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加成员'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OpenAI fallback').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加').last);
    await tester.pumpAndSettle();

    expect(find.text('同一模型引用下的组成员必须使用相同聊天协议。'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('local alias edits immediately update protocol validation', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'claude-member',
        connectorType: 'claude',
        authType: 'api_key',
        displayName: 'Claude member',
        models: const [
          LlmUpstreamModel(
            id: 'claude-record',
            upstreamModelId: 'claude-model',
            displayName: 'Claude model',
          ),
        ],
      ),
      secret: 'claude-key',
    );
    await service.saveAccount(
      LlmAccount(
        id: 'openai-member',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'OpenAI member',
        models: const [
          LlmUpstreamModel(
            id: 'openai-record',
            upstreamModelId: 'openai-model',
            displayName: 'OpenAI model',
          ),
        ],
      ),
    );
    await service.saveModelGroup(
      LlmModelGroup(
        id: 'alias-protocol-group',
        displayName: 'Alias protocol group',
        members: const [
          LlmModelGroupMember(
            accountId: 'claude-member',
            localModelId: 'claude-alias',
            upstreamModelId: 'claude-model',
          ),
          LlmModelGroupMember(
            accountId: 'openai-member',
            localModelId: 'openai-alias',
            upstreamModelId: 'openai-model',
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('模型组'));
    await tester.pumpAndSettle();
    await _openFirstManagementDetail(tester);
    await tester.tap(find.byTooltip('编辑模型组'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('local_alias_openai-member_1')),
      'claude-alias',
    );
    await tester.pumpAndSettle();

    expect(find.text('同一模型引用下的组成员必须使用相同聊天协议。'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '保存').last)
          .onPressed,
      isNull,
    );
  });

  testWidgets('shows Codex OAuth as supported for Chat selectors', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'codex-oauth-account',
        connectorType: 'codex',
        authType: 'oauth',
        displayName: 'Codex OAuth account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'codex-model',
            upstreamModelId: 'gpt-5-codex',
            displayName: 'GPT 5 Codex',
          ),
        ],
      ),
      secret: jsonEncode({'access_token': 'codex-token'}),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Codex OAuth account'), findsOneWidget);
    expect(find.text('ChatAdapter 暂不支持此连接器。'), findsNothing);
  });

  testWidgets('shows Devin accounts as supported by Chat selectors', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'devin-account',
        connectorType: 'devin',
        authType: 'session_token',
        displayName: 'Devin account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'devin-model',
            upstreamModelId: 'devin-chat',
            displayName: 'Devin Chat',
          ),
        ],
      ),
      secret: 'devin-session',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Devin account'), findsOneWidget);
    expect(find.text('ChatAdapter 暂不支持此连接器。'), findsNothing);
    expect(find.text('该账号的模型组不会出现在聊天与 Task Flow 模型选择器中。'), findsNothing);
  });

  testWidgets('keeps Codex API-key accounts out of Chat selectors', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'codex-api-key-account',
        connectorType: 'codex',
        authType: 'api_key',
        displayName: 'Legacy Codex API-key account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'codex-model',
            upstreamModelId: 'gpt-5-codex',
            displayName: 'GPT 5 Codex',
          ),
        ],
      ),
      secret: 'legacy-codex-key',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Legacy Codex API-key account'), findsOneWidget);
    await _openManagementDetail(tester, 'Legacy Codex API-key account');
    expect(find.textContaining('ChatAdapter'), findsOneWidget);
  });

  testWidgets('shows measured usage recorded by the routing state store', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'usage-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Usage account',
      ),
    );
    final stateStore = LlmRoutingStateStore(preferences: preferences);
    await stateStore.recordUsage(
      LlmUsageEvent(
        accountId: 'usage-account',
        groupId: 'usage-group',
        occurredAt: DateTime.now().toUtc(),
        measurements: const [
          LlmUsageMeasurement(unit: 'requests', value: 1, source: 'local'),
          LlmUsageMeasurement(unit: 'tokens', value: 14, source: 'provider'),
          LlmUsageMeasurement(unit: 'usd', value: 0.03, source: 'provider'),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    await _openManagementDetail(tester, 'Usage account');
    expect(find.text('本地观测用量'), findsOneWidget);
    expect(find.text('请求'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
    expect(find.text('tokens'), findsOneWidget);
    expect(find.text('14'), findsWidgets);
    expect(find.text('USD'), findsOneWidget);
    expect(find.text('0.03'), findsOneWidget);
  });

  testWidgets(
    'keeps accounts and groups visible when local usage state is malformed',
    (tester) async {
      final preferences = _MemoryPreferences();
      final service = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await service.saveAccount(
        LlmAccount(
          id: 'usage-state-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Usage state account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'usage-state-model',
              upstreamModelId: 'gpt-usage-state',
              displayName: 'Usage state model',
            ),
          ],
        ),
      );
      await service.saveModelGroup(
        LlmModelGroup(
          id: 'usage-state-group',
          displayName: 'Usage state group',
          members: const [
            LlmModelGroupMember(
              accountId: 'usage-state-account',
              localModelId: 'usage-state-model',
              upstreamModelId: 'gpt-usage-state',
            ),
          ],
        ),
      );
      preferences.values[LlmRoutingStateStore.preferenceKey] = '{malformed';

      await tester.pumpWidget(
        MaterialApp(
          home: LlmAccountManagementPage(gateway: _testGateway(service)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Usage state account'), findsOneWidget);
      await _openManagementDetail(tester, 'Usage state account');
      expect(find.text('本地观测用量未知（路由记录无法读取）'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('模型组').first);
      await tester.pumpAndSettle();

      expect(find.text('Usage state group'), findsOneWidget);
      await _openManagementDetail(tester, 'Usage state group');
      expect(find.text('模型组本地累计用量：未知（路由记录无法读取）'), findsOneWidget);
    },
  );

  testWidgets('shows account and group policy thresholds on their cards', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'group-usage-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Group usage account',
        status: LlmAccountStatus.ready,
        policy: LlmRoutingPolicy(
          windows: {
            LlmUsageWindow.fiveHour: LlmWindowPolicy(
              reserveFloor: LlmLimitThreshold.fixed(5, unit: 'USD'),
              usageCeiling: LlmLimitThreshold.fixed(50, unit: 'USD'),
            ),
            LlmUsageWindow.month: LlmWindowPolicy(
              reserveFloor: LlmLimitThreshold.percentage(10),
              usageCeiling: LlmLimitThreshold.percentage(80),
            ),
          },
        ),
        models: const [
          LlmUpstreamModel(
            id: 'group-usage-model',
            upstreamModelId: 'vision-model',
            displayName: 'Vision model',
          ),
        ],
      ),
    );
    await service.saveModelGroup(
      LlmModelGroup(
        id: 'group-usage',
        displayName: 'Group usage',
        members: const [
          LlmModelGroupMember(
            accountId: 'group-usage-account',
            localModelId: 'group-local-model',
            upstreamModelId: 'vision-model',
          ),
        ],
        policy: LlmRoutingPolicy(
          windows: {
            LlmUsageWindow.day: LlmWindowPolicy(
              reserveFloor: LlmLimitThreshold.fixed(20, unit: 'tokens'),
              usageCeiling: LlmLimitThreshold.fixed(100, unit: 'tokens'),
            ),
            LlmUsageWindow.week: LlmWindowPolicy(
              reserveFloor: LlmLimitThreshold.percentage(15),
              usageCeiling: LlmLimitThreshold.percentage(90),
            ),
          },
        ),
      ),
    );
    await LlmRoutingStateStore(preferences: preferences).recordUsage(
      LlmUsageEvent(
        accountId: 'group-usage-account',
        groupId: 'group-usage',
        occurredAt: DateTime.now().toUtc(),
        measurements: const [
          LlmUsageMeasurement(unit: 'requests', value: 1, source: 'local'),
          LlmUsageMeasurement(unit: 'tokens', value: 14, source: 'provider'),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('5 hour window Minimum remaining quota: 5 USD'),
      findsNothing,
    );
    await _openManagementDetail(tester, 'Group usage account');
    expect(
      find.text('5 hour window Minimum remaining quota: 5 USD'),
      findsOneWidget,
      reason: 'account-card policy floors must be visible',
    );
    expect(
      find.text('5 hour window Window usage ceiling: 50 USD'),
      findsOneWidget,
    );
    expect(
      find.text('month window Minimum remaining quota: 10%'),
      findsOneWidget,
    );
    expect(find.text('month window Window usage ceiling: 80%'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Model groups'));
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Group usage');

    expect(
      find.text('Local model-group usage: Request 1 · tokens 14'),
      findsOneWidget,
    );
    expect(
      find.text('day window Minimum remaining quota: 20 tokens'),
      findsOneWidget,
    );
    expect(
      find.text('day window Window usage ceiling: 100 tokens'),
      findsOneWidget,
    );
    expect(
      find.text('weekly window Minimum remaining quota: 15%'),
      findsOneWidget,
    );
    expect(
      find.text('weekly window Window usage ceiling: 90%'),
      findsOneWidget,
    );
  });

  testWidgets('refreshes displayed usage when routing diagnostics change', (
    tester,
  ) async {
    final preferences = _MemoryPreferences();
    final service = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'usage-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Usage account',
      ),
    );
    final stateStore = LlmRoutingStateStore(preferences: preferences);

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();
    await _openManagementDetail(tester, 'Usage account');
    expect(find.text('暂无本地记录（最近 62 天）'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await stateStore.recordUsage(
      LlmUsageEvent(
        accountId: 'usage-account',
        groupId: 'usage-group',
        occurredAt: DateTime.now().toUtc(),
        measurements: const [
          LlmUsageMeasurement(unit: 'requests', value: 1, source: 'local'),
          LlmUsageMeasurement(unit: 'tokens', value: 8, source: 'provider'),
        ],
      ),
    );
    LlmChatRouteDiagnostics.record(
      groupId: 'usage-group',
      localModelId: 'usage-model',
      decisions: const [],
    );
    await tester.pumpAndSettle();

    await _openManagementDetail(tester, 'Usage account');
    expect(find.text('tokens'), findsOneWidget);
    expect(find.text('8'), findsWidgets);
    expect(find.text('暂无本地记录（最近 62 天）'), findsNothing);
  });

  testWidgets('account cards distinguish provider and supported auth source', (
    tester,
  ) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'codex-oauth-account',
        connectorType: 'codex',
        authType: 'oauth',
        displayName: 'Work subscription',
        status: LlmAccountStatus.ready,
      ),
      secret: 'oauth-secret-that-must-not-render',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    await _openManagementDetail(tester, 'Work subscription');
    expect(find.text('认证方式'), findsOneWidget);
    expect(find.text('订阅 OAuth'), findsOneWidget);
    expect(find.text('授权来源：OpenAI Codex OAuth'), findsOneWidget);
    expect(
      find.textContaining('oauth-secret-that-must-not-render'),
      findsNothing,
    );
  });

  testWidgets('account cards show a safe recent routing error', (tester) async {
    final service = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    await service.saveAccount(
      LlmAccount(
        id: 'failed-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Failed account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'failed-model',
            upstreamModelId: 'gpt-test',
            displayName: 'GPT test',
          ),
        ],
      ),
      secret: 'provider-response-with-secret',
    );
    final group = LlmModelGroup(
      id: 'failed-group',
      displayName: 'Failed group',
      members: const [
        LlmModelGroupMember(
          accountId: 'failed-account',
          upstreamModelId: 'gpt-test',
          localModelId: 'gpt-local',
        ),
      ],
    );
    await service.saveModelGroup(group);
    LlmChatRouteDiagnostics.record(
      groupId: group.id,
      localModelId: 'gpt-local',
      decisions: const [
        AiGatewayRouteDecision(
          subjectId: 'failed-account',
          reason: 'request_authentication',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LlmAccountManagementPage(gateway: _testGateway(service)),
      ),
    );
    await tester.pumpAndSettle();

    await _openManagementDetail(tester, 'Failed account');
    expect(find.text('最近错误：上游认证失败'), findsOneWidget);
    expect(find.textContaining('provider-response-with-secret'), findsNothing);
  });
}

Future<void> _openManagementDetail(WidgetTester tester, String title) async {
  final row = find.ancestor(
    of: find.text(title).first,
    matching: find.byType(ListTile),
  );
  await tester.tap(row.first);
  await tester.pumpAndSettle();
}

String _testTraeJwt() => [
  'header',
  base64Url
      .encode(utf8.encode(jsonEncode({'web_id': 'test-user'})))
      .replaceAll('=', ''),
  'signature',
].join('.');

Future<void> _openFirstManagementDetail(WidgetTester tester) async {
  if (find.byIcon(Icons.arrow_back).evaluate().isNotEmpty) return;
  await tester.tap(find.byType(ListTile).first);
  await tester.pumpAndSettle();
}

class _RetryGoogleCli extends GoogleCliService {
  bool ready = false;

  @override
  Future<bool> signedIn([CancelToken? cancel]) async => ready;
}

class _RetryClaudeCli extends ClaudeCliService {
  late Completer<bool> result;

  @override
  Future<bool> signedIn([CancelToken? cancel]) => result.future;
}

LlmChatRoutingRuntime _testGateway(
  LlmAccountConnectorService service, {
  Dio? oauthDio,
  AiGatewayOAuthAuthorization? oauthAuthorization,
  GoogleCliService? googleCliService,
  ClaudeCliService? claudeCliService,
  DevinCliAcpService? devinCliAcpService,
}) => LlmChatRoutingRuntime(
  accountService: service,
  routingService: LlmRoutingService(accountService: service),
  oauthDio: oauthDio,
  oauthAuthorization: oauthAuthorization,
  googleCliService: googleCliService,
  claudeCliService: claudeCliService,
  devinCliAcpService: devinCliAcpService,
);

class _RecordingDevinCliAcpService extends DevinCliAcpService {
  final loginAccounts = <AiGatewayAccount>[];
  final logoutAccounts = <AiGatewayAccount>[];
  Object? logoutError;

  @override
  Future<void> login(AiGatewayAccount account) async {
    loginAccounts.add(account);
  }

  @override
  Future<void> logout(AiGatewayAccount account) async {
    logoutAccounts.add(account);
    if (logoutError != null) throw logoutError!;
  }
}

class _RecordingOAuthAuthorization implements AiGatewayOAuthAuthorization {
  final configurations = <Map<String, String>>[];
  final authorizedAccounts = <AiGatewayAccount>[];
  final deviceAuthorizationAccounts = <AiGatewayAccount>[];
  final xaiDeviceAuthorizationAccounts = <AiGatewayAccount>[];
  final metaMuseDeviceAuthorizationAccounts = <AiGatewayAccount>[];
  final tencentDeviceAuthorizationAccounts = <AiGatewayAccount>[];
  final githubDeviceAuthorizationAccounts = <AiGatewayAccount>[];
  final kiloDeviceAuthorizationAccounts = <AiGatewayAccount>[];
  bool showExternalAuthorizationGuide = false;
  Completer<Uri>? externalAuthorizationCallback;
  Completer<void>? externalAuthorizationCancellation;
  _PendingOAuthDeviceAuthorization? deviceAuthorization;
  Completer<AiGatewayOAuthDeviceAuthorization>? delayedNextXaiAuthorization;

  @override
  Future<AiGatewayAccount> authorize(
    AiGatewayAccount account, {
    CancelToken? personalCancelToken,
    Future<String?> Function()? requestPersonalProject,
    Map<String, String> configuration = const {},
    Future<bool> Function(
      Uri authorizationUri,
      Uri callbackUri,
      Future<void> cancelSignal,
    )? openInAppAuthorization,
    Future<Uri?> Function(
      Uri authorizationUri,
      Future<Uri> callback,
      Future<void> cancelSignal,
    )? openExternalAuthorization,
  }) async {
    configurations.add(configuration);
    if (showExternalAuthorizationGuide && openExternalAuthorization != null) {
      externalAuthorizationCallback = Completer<Uri>();
      externalAuthorizationCancellation = Completer<void>();
      try {
        final result = await openExternalAuthorization(
          Uri.https('login.example.test', '/authorize',
              account.connectorType == 'codex' ? {'id_token_hint': 'test-token'} : null),
          externalAuthorizationCallback!.future,
          externalAuthorizationCancellation!.future,
        );
        if (result == null) throw const AiGatewayOAuthException();
      } finally {
        if (!externalAuthorizationCancellation!.isCompleted) {
          externalAuthorizationCancellation!.complete();
        }
      }
    }
    authorizedAccounts.add(account);
    return account;
  }

  @override
  Future<void> revoke(AiGatewayAccount account) async {}

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginKimiCodeDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    deviceAuthorizationAccounts.add(account);
    return deviceAuthorization = _PendingOAuthDeviceAuthorization();
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginKiloDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    kiloDeviceAuthorizationAccounts.add(account);
    final attempt = kiloDeviceAuthorizationAccounts.length;
    return deviceAuthorization = _PendingOAuthDeviceAuthorization(
      verificationUri: Uri.parse('https://app.kilo.ai/device-auth'),
      userCode: 'KILO-123${attempt + 3}',
      expiresIn: null,
    );
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginXaiDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    xaiDeviceAuthorizationAccounts.add(account);
    final attempt = xaiDeviceAuthorizationAccounts.length;
    final next = _PendingOAuthDeviceAuthorization(
      verificationUri: Uri.parse('https://x.ai/activate'),
      verificationUriComplete: Uri.parse(
        'https://x.ai/activate?user_code=XAI-123$attempt',
      ),
      userCode: 'XAI-123$attempt',
      expiresIn: const Duration(seconds: 2),
    );
    deviceAuthorization = next;
    final delayed = delayedNextXaiAuthorization;
    delayedNextXaiAuthorization = null;
    return delayed?.future ?? Future.value(next);
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginMetaMuseDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    metaMuseDeviceAuthorizationAccounts.add(account);
    return deviceAuthorization = _PendingOAuthDeviceAuthorization(
      verificationUri: Uri.parse('https://www.meta.ai/device'),
      userCode: 'META-1234',
    );
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginTencentDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    tencentDeviceAuthorizationAccounts.add(account);
    return deviceAuthorization = _PendingOAuthDeviceAuthorization(
      verificationUri: Uri.parse('https://www.workbuddy.ai/device'),
      userCode: 'TENCENT-1234',
    );
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginGithubDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    githubDeviceAuthorizationAccounts.add(account);
    return deviceAuthorization = _PendingOAuthDeviceAuthorization(
      verificationUri: Uri.parse('https://github.com/login/device'),
      verificationUriComplete: Uri.parse('https://github.com/login/device'),
      hasCompleteVerificationUri: true,
      userCode: 'GITHUB-1234',
    );
  }

  final cursor = _CursorAttempt();

  @override
  Future<AiGatewayOAuthCursorAuthorization> beginCursorAuthorization(
    AiGatewayAccount account,
  ) async => cursor;

  @override
  Future<bool> deleteAccountAndRevoke(AiGatewayAccount account) async => false;
}

class _CursorAttempt implements AiGatewayOAuthCursorAuthorization {
  final result = Completer<AiGatewayAccount>();

  @override
  Uri get authorizationUri => Uri.https('cursor.com', '/loginDeepControl');

  @override
  Future<AiGatewayAccount> get completed => result.future;

  @override
  void cancel() {}
}

class _PendingOAuthDeviceAuthorization
    implements AiGatewayOAuthDeviceAuthorization {
  final Uri _verificationUri;
  final Uri _verificationUriComplete;
  final bool? _hasCompleteVerificationUri;
  final String _userCode;
  DateTime? _expiresAt;
  final _completion = Completer<AiGatewayAccount>();
  final _approvalSignalCompleter = Completer<void>();
  var cancelled = false;
  var _approvalReceived = false;

  _PendingOAuthDeviceAuthorization({
    Uri? verificationUri,
    Uri? verificationUriComplete,
    bool? hasCompleteVerificationUri,
    String? userCode,
    Duration? expiresIn = const Duration(minutes: 5),
  }) : _verificationUri =
           verificationUri ?? Uri.parse('https://www.kimi.com/code/verify'),
       _verificationUriComplete =
           verificationUriComplete ??
           verificationUri ??
           Uri.parse('https://www.kimi.com/code/verify'),
       _hasCompleteVerificationUri = hasCompleteVerificationUri,
       _userCode = userCode ?? 'ABCD-EFGH',
       _expiresAt = expiresIn == null ? null : DateTime.now().add(expiresIn);

  @override
  Uri get verificationUri => _verificationUri;

  @override
  Uri get verificationUriComplete => _verificationUriComplete;

  @override
  bool get hasCompleteVerificationUri =>
      _hasCompleteVerificationUri ??
      _verificationUriComplete != _verificationUri;

  @override
  String get userCode => _userCode;

  @override
  DateTime? get expiresAt => _expiresAt;

  @override
  bool get approvalReceived => _approvalReceived;

  @override
  Future<void> get approvalSignal => _approvalSignalCompleter.future;

  @override
  Future<AiGatewayAccount> get completed => _completion.future;

  void complete(AiGatewayAccount account) {
    markApprovalReceived();
    if (!_completion.isCompleted) _completion.complete(account);
  }

  void fail() {
    if (!_completion.isCompleted) {
      _completion.completeError(const AiGatewayOAuthException());
    }
  }

  void expireNow() {
    _expiresAt = DateTime.now().subtract(const Duration(seconds: 1));
  }

  void markApprovalReceived() {
    _approvalReceived = true;
    if (!_approvalSignalCompleter.isCompleted) {
      _approvalSignalCompleter.complete();
    }
  }

  @override
  void cancel() {
    cancelled = true;
    if (!_completion.isCompleted) {
      _completion.completeError(const AiGatewayOAuthException());
    }
  }
}

class _FunctionalAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) onFetch;

  _FunctionalAdapter(this.onFetch);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => onFetch(options);

  @override
  void close({bool force = false}) {}
}

class _DelayedModelDiscoveryService extends LlmAccountConnectorService {
  final discoveryStarted = Completer<void>();
  final discoveredModels = Completer<List<LlmUpstreamModel>>();

  _DelayedModelDiscoveryService()
    : super(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
      );

  @override
  Future<List<LlmUpstreamModel>> discoverModels(
    LlmAccount account, {
    bool refreshRemote = false,
  }) {
    if (!discoveryStarted.isCompleted) discoveryStarted.complete();
    return discoveredModels.future;
  }
}

class _PickerAuthorization extends _RecordingOAuthAuthorization
    implements PersonalGrantAvailability, GraphGrantAvailability, PersonalClientConfiguration {
  bool promptClient = false;
  @override
  bool needsPersonalClient(String provider) => promptClient;
  @override
  Future<Map<String, String>> personalLoginSettings(String accountId, String provider) async =>
      accountId == 'restored' && provider == 'claude' ? const {'personalClientId':'app.example'} : const {};
  @override
  bool get supportsGraphGrant => provider=='m365-graph';
  _PickerAuthorization(this.service, this.provider);
  String? project;
  Completer<void>? hold;
  CancelToken? observed;
  final LlmAccountConnectorService service;
  final String provider;

  @override
  bool supportsPersonalGrant(String provider) => provider == this.provider;

  @override
  Future<AiGatewayAccount> authorize(
    AiGatewayAccount account, {
    CancelToken? personalCancelToken,
    Future<String?> Function()? requestPersonalProject,
    Map<String, String> configuration = const {},
    Future<bool> Function(
      Uri authorizationUri,
      Uri callbackUri,
      Future<void> cancelSignal,
    )? openInAppAuthorization,
    Future<Uri?> Function(
      Uri authorizationUri,
      Future<Uri> callback,
      Future<void> cancelSignal,
    )? openExternalAuthorization,
  }) async {
    expect(openExternalAuthorization, isNotNull);
    expect(account.connectorType, provider);
    final target = Uri.parse('http://127.0.0.1:31337/auth/callback');
    if (promptClient) expect(configuration['personalClientId'], 'app.example');
    if (promptClient && provider == 'gemini') expect(configuration['personalClientSecret'], 'runtime-test');
    project = configuration['googleCloudProjectId'];
    observed = personalCancelToken;
    if (provider == 'm365-graph') {
      expect(account.authType, 'graph_delegated');
      await hold?.future;
      throw const AiGatewayOAuthException();
    }
    final saved = await service.connectPersonal(
      cancelToken: personalCancelToken,
      provider: provider,
      accountId: account.id,
      displayName: account.displayName,
      redirectUri: target,
      open: (uri) async {
        await hold?.future;
        return target.replace(queryParameters: {
          'state': uri.queryParameters['state']!,
          'code': 'fixture-code',
        });
      },
    );
    if (saved == null) throw const AiGatewayOAuthException();
    return (await _testGateway(service).accountManagement.listAccounts()).single;
  }
}

class _AvailablePersonal extends Fake implements PersonalInferenceAdapter {
  @override
  Uri get authorizationEndpoint => Uri.https('$provider.invalid', '/authorize');
  @override
  String get clientId => 'picker';
  @override
  String get scope => 'fixture';
  @override
  Future<String> exchange(String code, String verifier, Uri redirect) async {
    expect(code, 'fixture-code');
    return 'private-grant';
  }
  @override
  Future<PersonalAccess> inspect(String credential) async => PersonalAccess(
    subject: 'member',
    personalInference: credential == 'private-grant',
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    models: [
      if (expanded) LlmUpstreamModel(id: 'fresh', upstreamModelId: 'fresh', displayName: 'Fresh',
          capabilities: const {'chat': true, 'streaming': true}),
      LlmUpstreamModel(id: 'local', upstreamModelId: 'allowed', displayName: 'Allowed',
        capabilities: const {'chat': true, 'streaming': true})],
  );
  bool expanded = false;
  _AvailablePersonal(this.provider);
  @override
  final String provider;
}

class _MemoryPreferences implements LlmAccountPreferences {
  final Map<String, String> values = {};
  bool failNextSet = false;

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<bool> remove(String key) async => values.remove(key) != null;

  @override
  Future<bool> setString(String key, String value) async {
    if (failNextSet) {
      failNextSet = false;
      throw StateError('transient preference write failure');
    }
    values[key] = value;
    return true;
  }
}

class _MemoryCredentialStore implements LlmCredentialStore {
  Completer<void>? pendingWrite;
  final values = <String, String>{};

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String value) async {
    if (pendingWrite != null) await pendingWrite!.future;
    values[reference] = value;
  }
}

class _ConsoleLauncher extends UrlLauncherPlatform {
  final calls = <(String, PreferredLaunchMode)>[];
  bool supported = false;

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => supported;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    calls.add((url, options.mode));
    return options.mode == PreferredLaunchMode.externalApplication;
  }
}
