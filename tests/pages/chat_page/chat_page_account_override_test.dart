import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/ai_gateway/ai_gateway.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/chat_stream_manager.dart';
import 'package:visibility_detector/visibility_detector.dart';

// `tests/` is the repository's test root; analyzer otherwise treats the
// standard test-only setup APIs below as production callers.
// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member

class _AccountAdapter extends ChatAdapter {
  @override
  List<AvailableModel> availableModels(ProviderEntriesState entriesState) => [
        const AvailableModel(
          displayName: 'Selected model | Provider',
          modelId: 'selected-model',
          providerName: 'Provider',
          providerConfigId: 'config',
          configIndex: 0,
          modelIndex: 0,
        ),
      ];

  @override
  void selectModel(
      ProviderEntriesState entriesState, int configIndex, int modelIndex) {
    currentConfigIndex = configIndex;
    currentModelIndex = modelIndex;
  }

  @override
  (String, String, String)? routedModelIdentityForAssistant(
    Assistant? assistant,
    ProviderEntriesState entriesState,
  ) =>
      ('group', 'model', 'protocol');

  @override
  Future<List<AiGatewayAccount>> routedAccountChoicesForSelectedModel() async =>
      [
        AiGatewayAccount(
          id: 'account-a',
          connectorType: 'openai',
          authType: 'api_key',
          displayName: 'Account A',
        ),
      ];
}

class _RecordingManager extends ChatStreamManager {
  _RecordingManager() : super(null);
  final _accountAdapter = _AccountAdapter();
  final accountIds = <String?>[];
  final pending = Completer<StreamResult>();

  @override
  ChatAdapter get adapter => _accountAdapter;

  @override
  Future<StreamResult> startStreaming({
    required String text,
    required String convId,
    required List<ChatMessage> history,
    List<ChatMessage>? requestHistoryOverride,
    List<ChatMessage>? historyOnSuccess,
    bool replaceHistoryOnError = false,
    List<ToolDefinition> tools = const [],
    bool reasoning = false,
    String reasoningEffort = 'medium',
    Map<String, String> reasoningParamValues = const {},
    String? selectedAccountId,
    String? streamingMsgId,
    Assistant? assistant,
    Map<String, String>? customParamValues,
    ProviderEntriesState? entriesStateOverride,
  }) {
    accountIds.add(selectedAccountId);
    return pending.future;
  }
}

void main() {
  for (final existingConversation in [true, false]) {
    testWidgets(
      existingConversation
          ? 'account choice reaches the next chat request and is cleared'
          : 'draft account choice reaches the first new conversation request',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        addTearDown(() {
          VisibilityDetectorController.instance.updateInterval = const Duration(
            milliseconds: 500,
          );
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final manager = _RecordingManager();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              chatStreamManagerProvider.overrideWith((ref) => manager),
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  if (existingConversation)
                    Conversation(
                      id: 'conv',
                      title: 'Conversation',
                      createdAt: DateTime(2026),
                      updatedAt: DateTime(2026),
                    ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith(
                (ref) => existingConversation ? 'conv' : null,
              ),
              providerEntriesProvider.overrideWith(
                // Existing conversations wait for provider loading to finish.
                (ref) => ProviderEntriesNotifier()
                  ..state = const ProviderEntriesState(),
              ),
            ],
            child: const MaterialApp(
              locale: Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: ChatPage(),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.tap(find.byIcon(Icons.account_circle_outlined));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Account A'));
        await tester.pumpAndSettle();
        expect(find.text('Account A'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'hello');
        await tester.pump();
        await tester.tap(
          find.widgetWithIcon(IconButton, Icons.send_rounded).first,
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(manager.accountIds, ['account-a']);
        expect(find.text('Account A'), findsNothing);
        if (!existingConversation) {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(ChatPage)),
          );
          final id = container.read(activeConversationIdProvider);
          final conversation = container
              .read(conversationsProvider)
              .singleWhere((item) => item.id == id);
          expect(conversation.lastUsedModelId, 'selected-model');
          expect(conversation.lastUsedProviderConfigId, 'config');
        }
        await tester.pumpWidget(const SizedBox());
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
      },
    );
  }
}
