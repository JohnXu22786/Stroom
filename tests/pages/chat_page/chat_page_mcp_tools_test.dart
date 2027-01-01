import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

/// MCP references use the live provider catalog and ignore legacy per-chat
/// tool selection fields. Actual tool availability still follows provider,
/// global, and assistant permissions.
void main() {
  /// Provider entries with a single vendor SSE MCP config (Exa) whose server
  /// is unreachable — MCP servers are lazy (no connection at page entry),
  /// so the vendor placeholder tool ('exa_mcp') is published synchronously.
  ProviderEntriesState vendorMcpState() {
    return ProviderEntriesState(
      entries: [
        ProviderEntry(
          id: 'test_mcp',
          type: 'mcp',
          name: 'MCP供应商',
          configs: [
            ProviderConfigItem(
              providerName: 'Exa',
              host: 'https://mcp.example.com/mcp',
              key: '',
              models: [
                ModelConfig(
                  name: 'Exa',
                  modelId: 'sse',
                  typeConfig: {
                    'transport': 'sse',
                    'url': 'https://mcp.example.com/mcp',
                    'isVendor': true,
                    'description': 'Exa MCP search tool',
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  testWidgets(
      'MCP tools discovered on page entry are auto-enabled and visible '
      '(not stuck at built-in-only count)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationsProvider.overrideWith(
            (ref) => ConversationsNotifier(ref),
          ),
          activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
          providerEntriesProvider.overrideWith((ref) {
            final notifier = ProviderEntriesNotifier();
            // Preset the loaded state (bypasses the async load()).
            notifier.state = vendorMcpState();
            return notifier;
          }),
        ],
        child: const MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ChatPage(),
        ),
      ),
    );

    // Let _initialize + MCP initialization (synchronous placeholder
    // publication, no network) complete.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // The plus menu opens the reference category, without per-chat toggles.
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('工具'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('exa_mcp'),
      findsOneWidget,
      reason: 'discovered MCP tools must be available as references',
    );
  });

  testWidgets(
    'legacy explicit-empty per-chat prefs do not hide available references',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final conv = Conversation(
        id: 'test-conv-id',
        title: '话题',
        enabledMcpToolNames: const {},
        hasExplicitEnabledMcpTools: true,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith((ref) {
              final notifier = ConversationsNotifier(ref);
              notifier.state = [conv];
              return notifier;
            }),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
            providerEntriesProvider.overrideWith((ref) {
              final notifier = ProviderEntriesNotifier();
              notifier.state = vendorMcpState();
              return notifier;
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: ChatPage(),
          ),
        ),
      );

      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('工具'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('exa_mcp'),
        findsOneWidget,
        reason: 'legacy per-chat preferences must not gate available tools',
      );
    },
  );
}
