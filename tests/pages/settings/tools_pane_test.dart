import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/provider_config_page.dart';
import 'package:stroom/pages/tools_pane.dart';
import 'package:stroom/providers/provider_config.dart';

class _ToolsPaneNotifier extends ProviderEntriesNotifier {
  _ToolsPaneNotifier() {
    state = ProviderEntriesState(
      entries: [
        ProviderEntry(
          id: 'builtin_mcp',
          type: 'mcp',
          name: 'MCP',
          configs: [
            for (final name in [
              'Exa',
              'Tavily',
              'Jina AI',
              'Firecrawl',
              'Zhipu',
              'Brave Search',
              'Bocha',
              'Querit',
              'Searxng',
            ])
              ProviderConfigItem(
                id: 'search_$name',
                providerName: name,
                groupId: builtinSearchMcpGroupId,
                models: [
                  ModelConfig(
                    name: name,
                    modelId: name.toLowerCase().replaceAll(' ', '_'),
                    typeConfig: {
                      'transport': 'sse',
                      'url': 'https://example.test',
                    },
                  ),
                ],
              ),
            ProviderConfigItem(
              id: 'custom_config',
              providerName: 'Custom server',
              groupId: 'custom-group',
              models: [
                ModelConfig(
                  name: 'Custom server',
                  modelId: 'custom-server',
                  typeConfig: {
                    'transport': 'sse',
                    'url': 'https://example.test',
                  },
                ),
              ],
            ),
          ],
        ),
      ],
      mcpGroups: [
        ...builtinMcpProviderGroups,
        const McpProviderGroup(id: 'custom-group', name: 'Custom group'),
      ],
    );
  }

  @override
  Future<void> update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = true,
  }) async {
    state = ProviderEntriesState(
      entries: [
        for (final entry in state.entries) entry.id == id ? updated : entry,
      ],
      mcpGroups: state.mcpGroups,
      disabledBuiltinToolNames: state.disabledBuiltinToolNames,
    );
  }

  @override
  Future<void> setBuiltinToolEnabled(String name, bool enabled) async {
    final disabled = Set<String>.of(state.disabledBuiltinToolNames);
    if (enabled) {
      disabled.remove(name);
    } else {
      disabled.add(name);
    }
    state = ProviderEntriesState(
      entries: state.entries,
      mcpGroups: state.mcpGroups,
      disabledBuiltinToolNames: disabled,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('tools pane scopes details to group and keeps todo toggle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerEntriesProvider.overrideWith((ref) => _ToolsPaneNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: ToolsPane()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('builtin_tool_web_search')),
      findsOneWidget,
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(ToolsPane)))!;
    expect(find.text(l10n.providerGroupItemCount(10)), findsOneWidget);
    expect(find.byKey(const ValueKey('builtin_tool_todowrite')), findsNothing);

    await tester.tap(find.text('Custom group'));
    await tester.pumpAndSettle();
    final customDetail = tester.widget<ProviderConfigPage>(
      find.byType(ProviderConfigPage),
    );
    expect(customDetail.groupId, 'custom-group');
    expect(find.text('Custom server'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'web_search');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('builtin_tool_web_search')),
      findsOneWidget,
    );
    expect(find.text('Custom server'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('To-do'));
    await tester.pumpAndSettle();
    final todoDetail = tester.widget<ProviderConfigPage>(
      find.byType(ProviderConfigPage),
    );
    expect(todoDetail.showTodoOnly, isTrue);
    expect(
      find.byKey(const ValueKey('builtin_tool_todowrite')),
      findsOneWidget,
    );
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(
      ProviderScope.containerOf(tester.element(find.byType(ToolsPane)))
          .read(providerEntriesProvider)
          .disabledBuiltinToolNames,
      {'todowrite'},
    );

    tester.view.physicalSize = const Size(390, 800);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerEntriesProvider.overrideWith((ref) => _ToolsPaneNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: ToolsPane()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ProviderConfigPage), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
