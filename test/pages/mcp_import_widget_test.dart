import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/provider_config_page.dart';
import 'package:stroom/providers/provider_config.dart';

class _ImportNotifier extends ProviderEntriesNotifier {
  final Completer<void>? updateGate;
  int groupAddCount = 0;
  _ImportNotifier({this.updateGate, bool withModel = false}) : super() {
    state = ProviderEntriesState(
      entries: [
        ProviderEntry(id: 'mcp', type: 'mcp', name: 'MCP'),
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

void main() {
  testWidgets('direct import skips review and persists into a disabled group',
      (tester) async {
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip('导入 MCP 配置 JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"npx","args":["-y","@safe/server"]}}}',
    );
    await tester.tap(find.text('使用 AI 审核（默认开启）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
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

  testWidgets(
      'review stays checked and unavailable model requires explicit skip',
      (tester) async {
    final notifier = _ImportNotifier();
    await tester.pumpWidget(ProviderScope(
      overrides: [providerEntriesProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(home: ProviderConfigPage(entryId: 'mcp')),
    ));
    await tester.tap(find.byTooltip('导入 MCP 配置 JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node","args":["server.js"]}}}',
    );
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue);
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.textContaining('没有可用的已配置聊天模型'), findsOneWidget);
    expect(notifier.findEntry('mcp')!.configs, isEmpty);

    await tester.tap(find.text('使用 AI 审核（默认开启）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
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
    await tester.tap(find.byTooltip('导入 MCP 配置 JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node"}}}',
    );
    await tester.tap(find.text('使用 AI 审核（默认开启）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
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
    await tester.tap(find.byTooltip('导入 MCP 配置 JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node"}}}',
    );
    await tester.tap(find.text('导入'));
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
    await tester.tap(find.byTooltip('导入 MCP 配置 JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"keep":{"command":"node"},"skip":{"command":"node"}}}',
    );
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.text('选择要导入的服务器'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'skip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续'));
    await tester.pumpAndSettle();
    expect(find.textContaining('没有可用的已配置聊天模型'), findsOneWidget);

    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.text('选择要导入的服务器'), findsNothing);
    await tester.tap(find.text('使用 AI 审核（默认开启）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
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
    await tester.tap(find.byTooltip('导入 MCP 配置 JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '{"mcpServers":{"local":{"command":"node"}}}',
    );
    await tester.tap(find.text('使用 AI 审核（默认开启）'));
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
}
