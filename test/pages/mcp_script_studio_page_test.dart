import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/mcp_script_studio_page.dart';
import 'package:stroom/providers/provider_config.dart';

class _StudioNotifier extends ProviderEntriesNotifier {
  _StudioNotifier({bool existingEnabledScriptGroup = false}) {
    state = ProviderEntriesState(
      entries: [ProviderEntry(id: 'mcp', type: 'mcp', name: 'MCP')],
      mcpGroups: existingEnabledScriptGroup
          ? [McpProviderGroup.custom('Script: Older').copyWith(enabled: true)]
          : const [],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('studio offers starter source and an explicit test action',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        providerEntriesProvider.overrideWith((ref) => _StudioNotifier())
      ],
      child: const MaterialApp(home: McpScriptStudioPage(entryId: 'mcp')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('自定义 MCP 脚本工作台'), findsOneWidget);
    expect(find.text('My MCP server'), findsOneWidget);
    expect(find.textContaining('tools/list'), findsOneWidget);
    expect(find.byTooltip('测试未保存脚本'), findsOneWidget);
    expect(find.text('语言'), findsOneWidget);
    expect(find.text('JavaScript（Node ESM）'), findsOneWidget);
  });
}
