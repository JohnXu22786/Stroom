import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/provider_config_page.dart';
import 'package:stroom/pages/mcp_import_strings.dart';
import 'package:stroom/providers/provider_config.dart';

class _ImportNotifier extends ProviderEntriesNotifier {
  final Completer<void>? updateGate;
  int groupAddCount = 0;
  _ImportNotifier({
    this.updateGate,
    bool withModel = false,
    bool withReviewRecord = false,
  }) : super() {
    state = ProviderEntriesState(
      entries: [
        ProviderEntry(
          id: 'mcp',
          type: 'mcp',
          name: 'MCP',
          configs: withReviewRecord
              ? [
                  ProviderConfigItem(
                    providerName: 'Saved server',
                    models: [
                      ModelConfig(
                        name: 'Saved server',
                        modelId: 'stdio',
                        typeConfig: {
                          'transport': 'stdio',
                          'command': 'node',
                          'importReview': {
                            'status': 'reviewed',
                            'reviewedAt': '2026-02-03T00:00:00.000Z',
                            'provider': 'Test model',
                            'model': 'test-model',
                            'report': 'Safe advisory report.',
                          },
                        },
                      ),
                    ],
                  ),
                ]
              : const [],
        ),
        if (withModel)
          ProviderEntry(
            id: 'llm',
            type: 'llm',
            name: 'LLM',
            configs: [
              ProviderConfigItem(
                providerName: 'Test model',
                host: 'https://api.example.test/team-a',
                key: 'test-key',
                models: [ModelConfig(name: 'test', modelId: 'test-model')],
              ),
            ],
          ),
      ],
    );
  }

  @override
  Future<void> addMcpGroup(McpProviderGroup group,
      {bool requirePersistence = false}) async {
    groupAddCount++;
    state = ProviderEntriesState(
      entries: state.entries,
      mcpGroups: [...state.mcpGroups, group],
    );
  }

  @override
  Future<void> update(String id, ProviderEntry updated,
      {bool requirePersistence = false}) async {
    await updateGate?.future;
    state = ProviderEntriesState(
      entries: state.entries
          .map((entry) => entry.id == id ? updated : entry)
          .toList(),
      mcpGroups: state.mcpGroups,
    );
  }
}

Future<void> _tapVisibleText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('zh', 'CN');
  });
  tearDown(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .clearLocaleTestValue();
  });

  testWidgets('direct import skips review and persists into a disabled group',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.7)),
          child: child!,
        ),
        home: const ProviderConfigPage(entryId: 'mcp'),
      ),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"npx","args":["-y","@safe/server"]}}}',
    );
    await tester
        .ensureVisible(find.text(McpImportStrings.current.reviewCheckbox));
    await _tapVisibleText(tester, McpImportStrings.current.reviewCheckbox);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('导入'));
    await _tapVisibleText(tester, '导入');
    await tester.pumpAndSettle();

    final entry = notifier.findEntry('mcp')!;
    expect(entry.configs, hasLength(1));
    expect(entry.configs.single.groupId, isNotNull);
    expect(
        notifier.findMcpGroup(entry.configs.single.groupId!)!.enabled, isFalse);
    final review = entry.configs.single.models.single.typeConfig['importReview']
        as Map<String, dynamic>;
    expect(review['status'], 'skipped');
    expect(review['reviewedAt'], isA<String>());
    expect(review.containsKey('report'), isFalse);
    expect(find.text('AI 审核建议'), findsNothing);

    final card = find.byKey(const ValueKey('config_mcp_0'));
    await tester.scrollUntilVisible(card, 200);
    expect(find.textContaining('导入审核：已跳过'), findsOneWidget);
    await tester.tap(find.byTooltip(McpImportStrings.current.recordTooltip));
    await tester.pumpAndSettle();
    expect(
        find.text(McpImportStrings.current.recordTitleGeneric), findsOneWidget);
    expect(find.textContaining(McpImportStrings.current.recordSkipped),
        findsOneWidget);
    await tester.tap(find.text(McpImportStrings.current.close));
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pump();
    expect(find.text('参数'), findsWidgets);
    expect(
        find.text('本地 npm 包'),
        const bool.fromEnvironment('STROOM_NODE_MOBILE')
            ? findsOneWidget
            : findsNothing);
    expect(
        notifier.findMcpGroup(entry.configs.single.groupId!)!.enabled, isFalse);
  });

  testWidgets('import preview identifies transport and declared setup guidance',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"Local":{"command":"npx","args":["-y","@team/server","{{ROOT}}"],"env":{"API_KEY":"YOUR_API_KEY"}},"Remote":{"url":"https://example.test/mcp","description":"Searches course notes"},"Undescribed":{"url":"https://other.example.test/mcp"}}}',
    );
    await tester.pumpAndSettle();

    final strings = McpImportStrings.current;
    expect(find.text(strings.previewTitle), findsOneWidget);
    expect(find.textContaining(strings.localStdioTransport), findsOneWidget);
    expect(find.textContaining(strings.stdioUnavailable), findsOneWidget);
    expect(
        find.textContaining(strings.remoteHttpAvailability), findsNWidgets(2));
    expect(find.textContaining('Searches course notes'), findsWidgets);
    expect(find.text(strings.purposeMissing), findsNWidgets(2));
    expect(
        find.textContaining(strings.missingField('API_KEY')), findsOneWidget);
    expect(find.textContaining('第 3 个参数'), findsOneWidget);
    expect(find.textContaining(strings.toolInputNotice), findsNWidgets(3));
    expect(notifier.groupAddCount, 0);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('English import preview labels remote transport and purpose',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.7)),
          child: child!,
        ),
        home: const ProviderConfigPage(entryId: 'mcp'),
      ),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"Remote":{"url":"https://example.test/mcp","description":"Searches a course catalog"}}}',
    );
    await tester.pumpAndSettle();

    final strings = McpImportStrings.current;
    await tester
        .ensureVisible(find.textContaining(strings.remoteHttpTransport));
    expect(find.text(strings.previewTitle), findsOneWidget);
    expect(find.textContaining(strings.remoteHttpTransport), findsOneWidget);
    expect(find.textContaining(strings.remoteHttpAvailability), findsOneWidget);
    expect(find.textContaining('Searches a course catalog'), findsWidgets);
    expect(find.text(strings.purposeMissing), findsNothing);
    expect(notifier.groupAddCount, 0);
  });

  testWidgets(
      'review stays checked and unavailable model requires explicit skip',
      (tester) async {
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node","args":["server.js"]}}}',
    );
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue);
    await _tapVisibleText(tester, '导入');
    await tester.pumpAndSettle();
    expect(find.textContaining(McpImportStrings.current.noModel), findsWidgets);
    expect(notifier.findEntry('mcp')!.configs, isEmpty);

    await _tapVisibleText(tester, McpImportStrings.current.reviewCheckbox);
    await tester.pumpAndSettle();
    await _tapVisibleText(tester, '导入');
    await tester.pumpAndSettle();
    expect(notifier.findEntry('mcp')!.configs, hasLength(1));
  });

  testWidgets(
      'explicitly skipped review shows save progress during persistence',
      (tester) async {
    final updateGate = Completer<void>();
    final notifier = _ImportNotifier(updateGate: updateGate);
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node"}}}',
    );
    await _tapVisibleText(tester, McpImportStrings.current.reviewCheckbox);
    await tester.pumpAndSettle();
    await _tapVisibleText(tester, '导入');
    await tester.pump();
    expect(find.text('保存中…'), findsOneWidget);

    updateGate.complete();
    await tester.pumpAndSettle();
    expect(notifier.findEntry('mcp')!.configs, hasLength(1));
  });

  testWidgets('changed model endpoint invalidates the consent decision',
      (tester) async {
    final notifier = _ImportNotifier(withModel: true);
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node"}}}',
    );
    await _tapVisibleText(tester, '导入');
    await tester.pumpAndSettle();
    expect(find.text('同意并审核'), findsOneWidget);
    expect(find.textContaining('route '), findsWidgets);
    expect(find.textContaining('/team-a'), findsNothing);

    notifier.findEntry('llm')!.configs.single.host =
        'https://changed.example.test/v1';
    await tester.tap(find.text('同意并审核'));
    await tester.pumpAndSettle();

    expect(find.textContaining('审核模型配置已更改'), findsOneWidget);
    expect(notifier.findEntry('mcp')!.configs, isEmpty);
  });

  testWidgets('review retry preserves selected server entries', (tester) async {
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"keep":{"command":"node"},"skip":{"command":"node"}}}',
    );
    await _tapVisibleText(tester, '导入');
    await tester.pumpAndSettle();
    expect(find.text('选择要导入的服务器'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'skip'));
    await tester.pumpAndSettle();
    await _tapVisibleText(tester, '继续');
    await tester.pumpAndSettle();
    expect(find.textContaining(McpImportStrings.current.noModel), findsWidgets);

    await _tapVisibleText(tester, '导入');
    await tester.pumpAndSettle();
    expect(find.text('选择要导入的服务器'), findsNothing);
    await _tapVisibleText(tester, McpImportStrings.current.reviewCheckbox);
    await tester.pumpAndSettle();
    await _tapVisibleText(tester, '导入');
    await tester.pumpAndSettle();
    expect(notifier.findEntry('mcp')!.configs, hasLength(1));
    expect(notifier.findEntry('mcp')!.configs.single.providerName, 'keep');
  });

  testWidgets('rapid repeated import taps only save once', (tester) async {
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip(McpImportStrings.current.importTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node"}}}',
    );
    await _tapVisibleText(tester, McpImportStrings.current.reviewCheckbox);
    await tester.pumpAndSettle();
    final importButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '导入'),
    );
    importButton.onPressed!();
    importButton.onPressed!();
    await tester.pumpAndSettle();

    expect(notifier.groupAddCount, 1);
    expect(notifier.findEntry('mcp')!.configs, hasLength(1));
  });

  for (final locale in [const Locale('zh', 'CN'), const Locale('en', 'US')]) {
    testWidgets(
        'script studio and review controls coexist in ${locale.languageCode} at 320px',
        (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.localeTestValue = locale;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final strings = McpImportStrings.current;
      final scriptStudioTitle =
          locale.languageCode == 'en' ? 'Custom scripts' : '自定义脚本';
      final notifier = _ImportNotifier(withReviewRecord: true);
      await tester.pumpWidget(ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.8),
            ),
            child: child!,
          ),
          home: const ProviderConfigPage(entryId: 'mcp'),
        ),
      ));

      expect(find.byTooltip(scriptStudioTitle), findsOneWidget);
      expect(find.byTooltip(strings.importTitle), findsOneWidget);
      final card = find.byKey(const ValueKey('config_mcp_0'));
      await tester.scrollUntilVisible(card, 120);
      expect(find.textContaining(strings.cardReviewed), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'MCP review UI fits 320px with large text in ${locale.languageCode} dark mode',
        (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.localeTestValue = locale;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final strings = McpImportStrings.current;
      final notifier = _ImportNotifier();
      await tester.pumpWidget(ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.8),
            ),
            child: child!,
          ),
          home: const ProviderConfigPage(entryId: 'mcp'),
        ),
      ));
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip(strings.importTitle));
      await tester.pumpAndSettle();
      expect(find.text(strings.pasteHint), findsOneWidget);
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(
        find.byType(TextField),
        '{"mcpServers":{"local":{"command":"node"}}}',
      );
      await tester.ensureVisible(find.text(strings.reviewCheckbox));
      await _tapVisibleText(tester, strings.reviewCheckbox);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(strings.importAction));
      await _tapVisibleText(tester, strings.importAction);
      await tester.pumpAndSettle();
      expect(notifier.findEntry('mcp')!.configs, hasLength(1));

      final card = find.byKey(const ValueKey('config_mcp_0'));
      await tester.scrollUntilVisible(card, 120);
      expect(find.textContaining(strings.cardSkipped), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MCP saved report is readable in ${locale.languageCode}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.localeTestValue = locale;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final strings = McpImportStrings.current;
      final notifier = _ImportNotifier(withReviewRecord: true);
      await tester.pumpWidget(ProviderScope(
        overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.8),
            ),
            child: child!,
          ),
          home: const ProviderConfigPage(entryId: 'mcp'),
        ),
      ));
      final card = find.byKey(const ValueKey('config_mcp_0'));
      await tester.scrollUntilVisible(card, 120);
      final recordButton = find.byTooltip(strings.recordTooltip);
      await tester.ensureVisible(recordButton);
      await tester.tap(recordButton);
      await tester.pumpAndSettle();
      expect(find.text(strings.recordTitle), findsOneWidget);
      expect(find.textContaining(strings.recordReviewed), findsOneWidget);
      expect(
        find.textContaining(
            strings.modelProvenance('Test model', 'test-model')),
        findsOneWidget,
      );
      expect(find.textContaining('Safe advisory report.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
