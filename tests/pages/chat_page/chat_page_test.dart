// Merged from:
//   chat_page_test.dart
//   chat_page_alignment_and_preview_test.dart
//   chat_page_back_navigation_test.dart
//   chat_page_infinite_scroll_test.dart
//   chat_page_reasoning_init_test.dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/utils/data_sanitizer.dart';
part 'chat_page_test_p1.dart';
part 'chat_page_test_p3.dart';

/// Helper that creates a MaterialApp wrapped in ProviderScope with
/// all providers needed to render ChatPage. This matches the v0.2.15
/// dependencies in which ChatPage did NOT depend on assistant providers.
Widget createChatTestApp({String? activeConversationId}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      // Provide a conversation so the active ID resolves
      conversationsProvider.overrideWith((ref) {
        return ConversationsNotifier(ref);
      }),
      activeConversationIdProvider.overrideWith(
        (ref) => activeConversationId ?? 'test-conv-id',
      ),
      // Provide an empty provider config so adapter is unconfigured
      providerEntriesProvider.overrideWith((ref) {
        return ProviderEntriesNotifier();
      }),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const ChatPage(),
    ),
  );
}

/// Helper to create a [ChatMessage] with incremental content for testing.
ChatMessage _createTestMessage(String role, int index) {
  return ChatMessage(
    id: '${role}_$index',
    role: role,
    content: 'Message $index content',
    createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
  );
}

/// Create a list of test messages.
List<ChatMessage> createTestMessages(int count) {
  final msgs = <ChatMessage>[];
  for (var i = 0; i < count; i++) {
    msgs.add(_createTestMessage(i.isEven ? 'user' : 'assistant', i));
  }
  return msgs;
}

void main() {
  chatPageGroup1();
  chatPageGroup3();

  // ====================================================================
  // Per-conversation model persistence
  // ====================================================================
  group('Provider model identity migration', () {
    testWidgets('asks to reselect an unavailable saved conversation model', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      late ConversationsNotifier conversations;
      late ProviderEntriesNotifier providers;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith((ref) {
              final notifier = ConversationsNotifier(ref);
              conversations = notifier;
              notifier.state = [
                Conversation(
                  id: 'conv-stale-model',
                  title: 'Stale model',
                  lastUsedModelName: 'Deleted model | Old provider',
                  lastUsedModelId: 'deleted-model',
                  lastUsedProviderName: 'Old provider',
                ),
              ];
              return notifier;
            }),
            activeConversationIdProvider.overrideWith(
              (ref) => 'conv-stale-model',
            ),
            providerEntriesProvider.overrideWith((ref) {
              final notifier = ProviderEntriesNotifier();
              providers = notifier;
              notifier.state = const ProviderEntriesState(isLoaded: false);
              return notifier;
            }),
          ],
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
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
      await tester.pumpAndSettle();

      expect(find.text('请重新选择模型'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'waiting for models');
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'waiting for models',
      );
      providers.state = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'llm',
            type: 'llm',
            name: 'LLM',
            configs: [
              ProviderConfigItem(
                providerName: 'OpenAI',
                host: 'https://api.openai.com/v1',
                key: 'test-key',
                models: [ModelConfig(name: 'Available model', modelId: 'live')],
              ),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('请重新选择模型'), findsOneWidget);
      expect(find.text('Available model | OpenAI'), findsNothing);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'do not send');
      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(find.text('请重新选择模型'), findsOneWidget);
      expect(conversations.state.single.draftText, 'do not send');
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'do not send',
      );
    });

    testWidgets('legacy order and model settings survive a provider rename', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'model_order_identities': [
          '{"providerConfigId":"config-stable","modelId":"model-b"}',
          '{"providerConfigId":"config-stable","modelId":"model-a"}',
          '["config-stable","FormerProvider","ghost-model"]',
        ],
        'model_order_identity_aliases': [
          '["config-stable","FormerProvider","model-b"]',
          '["config-stable","FormerProvider","model-a"]',
          '["config-stable","FormerProvider","ghost-model"]',
        ],
        'per_model_chat_settings': jsonEncode({
          '["config-stable","FormerProvider","model-b"]': {
            'reasoningEnabled': true,
            'reasoningEffortEnabled': true,
            'reasoningEffort': 'high',
            'reasoningParamValues': {'thinking': 'enabled'},
            'customParamValues': {'temperature': '0.25'},
          },
          '["FormerProvider","model-a"]': {
            'reasoningEnabled': false,
            'reasoningEffortEnabled': false,
            'reasoningEffort': 'low',
            'reasoningParamValues': {},
            'customParamValues': {'top_p': '0.5'},
          },
          '["FormerProvider","orphan-model"]': {
            'reasoningEnabled': true,
            'reasoningEffortEnabled': false,
            'reasoningEffort': 'medium',
            'reasoningParamValues': {},
            'customParamValues': {'temperature': '0.9'},
          },
          '["FormerProvider","ghost-model"]': {
            'reasoningEnabled': true,
            'reasoningEffortEnabled': false,
            'reasoningEffort': 'medium',
            'reasoningParamValues': {},
            'customParamValues': {'temperature': '0.7'},
          },
          'Model A | RenamedProvider': {
            'reasoningEnabled': true,
            'reasoningEffortEnabled': false,
            'reasoningEffort': 'medium',
            'reasoningParamValues': {},
            'customParamValues': {'ambiguous': 'do-not-copy'},
          },
        }),
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith((ref) {
              final notifier = ConversationsNotifier(ref);
              notifier.state = [
                Conversation(
                  id: 'conv-rename',
                  title: 'Rename',
                  lastUsedModelName: 'Model B | FormerProvider',
                  lastUsedModelId: 'model-b',
                  lastUsedProviderName: 'FormerProvider',
                  lastUsedProviderConfigId: 'config-stable',
                ),
              ];
              return notifier;
            }),
            activeConversationIdProvider.overrideWith((ref) => 'conv-rename'),
            providerEntriesProvider.overrideWith((ref) {
              final notifier = ProviderEntriesNotifier();
              notifier.state = ProviderEntriesState(
                entries: [
                  ProviderEntry(
                    id: 'test_llm',
                    type: 'llm',
                    name: 'LLM',
                    configs: [
                      ProviderConfigItem(
                        id: 'config-stable',
                        providerName: 'RenamedProvider',
                        host: 'https://api.example.test/v1',
                        key: 'test-key',
                        models: [
                          ModelConfig(name: 'Model A', modelId: 'model-a'),
                          ModelConfig(
                            name: 'Model B',
                            modelId: 'model-b',
                            reasoningParams: [
                              ReasoningParam(
                                paramName: 'thinking',
                                type: 'boolean',
                              ),
                            ],
                          ),
                        ],
                      ),
                      ProviderConfigItem(
                        id: 'config-other',
                        providerName: 'FormerProvider',
                        host: 'https://other.example.test/v1',
                        key: 'other-key',
                        models: [
                          ModelConfig(name: 'Model A', modelId: 'model-a'),
                          ModelConfig(name: 'Ghost', modelId: 'ghost-model'),
                        ],
                      ),
                      ProviderConfigItem(
                        id: 'config-unique',
                        providerName: 'OtherProvider',
                        host: 'https://unique.example.test/v1',
                        key: 'unique-key',
                        models: [
                          ModelConfig(name: 'Orphan', modelId: 'orphan-model'),
                        ],
                      ),
                      ProviderConfigItem(
                        id: 'config-duplicate',
                        providerName: 'RenamedProvider',
                        host: 'https://duplicate.example.test/v1',
                        key: 'duplicate-key',
                        models: [
                          ModelConfig(name: 'Model A', modelId: 'model-a'),
                        ],
                      ),
                    ],
                  ),
                ],
              );
              return notifier;
            }),
          ],
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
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
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      expect(container.read(reasoningEnabledProvider), isTrue);
      expect(container.read(reasoningEffortEnabledProvider), isTrue);
      expect(container.read(reasoningEffortProvider), 'high');
      expect(container.read(reasoningParamValuesProvider), {
        'thinking': 'enabled',
      });
      expect(container.read(customParamValuesProvider), {
        'temperature': '0.25',
      });

      await tester.tap(find.text('Model B | RenamedProvider'));
      await tester.pumpAndSettle();
      final rows = find.descendant(
        of: find.byType(ReorderableListView),
        matching: find.byType(ListTile),
      );
      expect(rows, findsAtLeastNWidgets(1));
      expect(
        find.descendant(
          of: rows.at(0),
          matching: find.text('Model B | RenamedProvider'),
        ),
        findsOneWidget,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('model_order_identities'), [
        '{"providerConfigId":"config-stable","modelId":"model-b"}',
        '{"providerConfigId":"config-stable","modelId":"model-a"}',
        '["config-stable","FormerProvider","ghost-model"]',
        '{"providerConfigId":"config-other","modelId":"model-a"}',
        '{"providerConfigId":"config-other","modelId":"ghost-model"}',
        '{"providerConfigId":"config-unique","modelId":"orphan-model"}',
        '{"providerConfigId":"config-duplicate","modelId":"model-a"}',
      ]);
      final migratedSettings = jsonDecode(
        prefs.getString('per_model_chat_settings')!,
      ) as Map<String, dynamic>;
      expect(
        migratedSettings[
                '{"providerConfigId":"config-stable","modelId":"model-b"}']
            ['customParamValues'],
        {'temperature': '0.25'},
      );
      expect(
        migratedSettings,
        isNot(
          contains(
            '{"providerConfigId":"config-unique","modelId":"orphan-model"}',
          ),
        ),
      );
      expect(
        migratedSettings,
        isNot(
          contains(
            '{"providerConfigId":"config-other","modelId":"model-a"}',
          ),
        ),
      );
      expect(
        migratedSettings,
        isNot(
          contains(
            '{"providerConfigId":"config-other","modelId":"ghost-model"}',
          ),
        ),
      );
      expect(
        migratedSettings,
        contains('["FormerProvider","ghost-model"]'),
      );
      await tester.tap(rows.at(1));
      await tester.pumpAndSettle();
      expect(container.read(reasoningEffortProvider), 'low');
      expect(container.read(customParamValuesProvider), {'top_p': '0.5'});
      final finalSettings = jsonDecode(
        prefs.getString('per_model_chat_settings')!,
      ) as Map<String, dynamic>;
      expect(
        finalSettings,
        contains(
          '{"providerConfigId":"config-stable","modelId":"model-a"}',
        ),
      );
    });
  });

  group('Per-conversation model persistence', () {
    testWidgets(
      'same provider and model in different configs keeps the selected config',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(id: 'conv-collision', title: 'Collision'),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith(
                (ref) => 'conv-collision',
              ),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          id: 'config-primary',
                          providerName: 'OpenAI',
                          host: 'https://primary.example/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'shared', modelId: 'same-model'),
                          ],
                        ),
                        ProviderConfigItem(
                          id: 'config-secondary',
                          providerName: 'OpenAI',
                          host: 'https://secondary.example/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'shared', modelId: 'same-model'),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
                return notifier;
              }),
            ],
            child: const MaterialApp(
              locale: Locale('zh', 'CN'),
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
        await tester.pumpAndSettle();
        await tester.tap(find.text('shared | OpenAI').first);
        await tester.pumpAndSettle();

        final rows = find.descendant(
          of: find.byType(ReorderableListView),
          matching: find.byType(ListTile),
        );
        expect(rows, findsNWidgets(2));
        await tester.tap(rows.at(1));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ChatPage)),
        );
        final conversation = container.read(conversationsProvider).single;
        expect(conversation.lastUsedProviderConfigId, 'config-secondary');
        expect(
          Conversation.fromMap(conversation.toMap()).lastUsedProviderConfigId,
          'config-secondary',
        );
        container.read(reasoningEffortProvider.notifier).state = 'low';
        await tester.pumpAndSettle();
        final prefs = await SharedPreferences.getInstance();
        final settings = jsonDecode(
          prefs.getString('per_model_chat_settings')!,
        ) as Map<String, dynamic>;
        expect(
          settings[jsonEncode({
            'providerConfigId': 'config-secondary',
            'modelId': 'same-model',
          })]['reasoningEffort'],
          'low',
        );
      },
    );

    testWidgets(
      'first saved duplicate identity selects that provider config on fallback',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'model_order': ['shared | OpenAI', 'shared | OpenAI'],
          'model_order_identities': [
            '["config-secondary","OpenAI","same-model"]',
            '["config-primary","OpenAI","same-model"]',
          ],
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(id: 'conv-fallback', title: 'Fallback'),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith(
                (ref) => 'conv-fallback',
              ),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          id: 'config-primary',
                          providerName: 'OpenAI',
                          host: 'https://primary.example/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'shared', modelId: 'same-model'),
                          ],
                        ),
                        ProviderConfigItem(
                          id: 'config-secondary',
                          providerName: 'OpenAI',
                          host: 'https://secondary.example/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'shared', modelId: 'same-model'),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
                return notifier;
              }),
            ],
            child: const MaterialApp(
              locale: Locale('zh', 'CN'),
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
        await tester.pumpAndSettle();
        await tester.tap(find.text('shared | OpenAI').first);
        await tester.pumpAndSettle();

        final rows = find.descendant(
          of: find.byType(ReorderableListView),
          matching: find.byType(ListTile),
        );
        final selectedCheck = tester.getRect(find.byIcon(Icons.check));
        expect(
          selectedCheck.center.dy,
          closeTo(tester.getRect(rows.first).center.dy, 20),
        );
      },
    );

    testWidgets(
      'reordering preserves selected model identity and its settings after panel rebuild',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: null,
                    lastUsedModelName: 'beta | OpenAI',
                    lastUsedModelId: 'model-b',
                    lastUsedProviderName: 'OpenAI',
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'shared', modelId: 'model-a'),
                            ModelConfig(name: 'beta', modelId: 'model-b'),
                            ModelConfig(name: 'shared', modelId: 'model-c'),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
                return notifier;
              }),
            ],
            child: const MaterialApp(
              locale: Locale('zh', 'CN'),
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
        await tester.pumpAndSettle();

        expect(find.text('beta | OpenAI'), findsOneWidget);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ChatPage)),
        );
        container.read(reasoningEnabledProvider.notifier).state = true;
        container.read(reasoningEffortProvider.notifier).state = 'high';
        expect(container.read(reasoningEnabledProvider), isTrue);
        expect(container.read(reasoningEffortProvider), 'high');

        await tester.tap(find.text('beta | OpenAI'));
        await tester.pumpAndSettle();
        final modelList = tester.widget<ReorderableListView>(
          find.byType(ReorderableListView),
        );
        // Swap the same-label entries around the selected model. The names
        // alone cannot represent this order; their stable IDs can.
        modelList.onReorderItem?.call(0, 2);
        await tester.pumpAndSettle();

        // Closing and reopening rebuilds the panel from the persisted order.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(find.text('beta | OpenAI'), findsOneWidget);
        expect(container.read(reasoningEnabledProvider), isTrue);
        expect(container.read(reasoningEffortProvider), 'high');
        container.read(reasoningEffortProvider.notifier).state = 'low';
        await tester.pumpAndSettle();
        final prefs = await SharedPreferences.getInstance();
        final settings = jsonDecode(
          prefs.getString('per_model_chat_settings')!,
        ) as Map<String, dynamic>;
        final configId = container
            .read(providerEntriesProvider)
            .entries
            .single
            .configs
            .single
            .id;
        expect(
          settings[jsonEncode(
                  {'providerConfigId': configId, 'modelId': 'model-b'})]
              ['reasoningEffort'],
          'low',
        );
        expect(
          settings,
          isNot(
            contains(
              jsonEncode({'providerConfigId': configId, 'modelId': 'model-c'}),
            ),
          ),
        );
        final identities = prefs
            .getStringList('model_order_identities')!
            .map((identity) => jsonDecode(identity) as Map<String, dynamic>)
            .toList();
        expect(identities, [
          {'providerConfigId': configId, 'modelId': 'model-b'},
          {'providerConfigId': configId, 'modelId': 'model-c'},
          {'providerConfigId': configId, 'modelId': 'model-a'},
        ]);

        await tester.tap(find.text('beta | OpenAI'));
        await tester.pumpAndSettle();
        final selectedCheck = tester.getRect(find.byIcon(Icons.check));
        final betaRow = tester.getRect(find.text('beta | OpenAI').last);
        expect(selectedCheck.center.dy, closeTo(betaRow.center.dy, 20));

        final conv = container.read(conversationsProvider).single;
        expect(conv.lastUsedModelId, 'model-b');
        expect(conv.lastUsedProviderName, 'OpenAI');

        // The first duplicate after reordering is model-c. Selecting it must
        // still resolve through its ID rather than its shared display name.
        final rows = find.descendant(
          of: find.byType(ReorderableListView),
          matching: find.byType(ListTile),
        );
        await tester.tap(rows.at(1));
        await tester.pumpAndSettle();
        expect(
          container.read(conversationsProvider).single.lastUsedModelId,
          'model-c',
        );
        container.read(reasoningEffortProvider.notifier).state = 'low';
        await tester.pumpAndSettle();
        final updatedSettings = jsonDecode(
          prefs.getString('per_model_chat_settings')!,
        ) as Map<String, dynamic>;
        final updatedConfigId = container
            .read(providerEntriesProvider)
            .entries
            .single
            .configs
            .single
            .id;
        expect(
          updatedSettings[jsonEncode({
            'providerConfigId': updatedConfigId,
            'modelId': 'model-c',
          })]['reasoningEffort'],
          'low',
        );
      },
    );

    testWidgets(
      'selecting the second model with a duplicate label persists its identity',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: null,
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(
                              name: 'Shared name',
                              modelId: 'model-a',
                            ),
                            ModelConfig(
                              name: 'Shared name',
                              modelId: 'model-b',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
                return notifier;
              }),
            ],
            child: const MaterialApp(
              locale: Locale('zh', 'CN'),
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
        await tester.pumpAndSettle();

        await tester.tap(find.text('Shared name | OpenAI'));
        await tester.pumpAndSettle();
        expect(
          find.text('Shared name | OpenAI').evaluate().length,
          greaterThanOrEqualTo(2),
        );
        await tester.tap(find.text('Shared name | OpenAI').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Shared name | OpenAI'));
        await tester.pumpAndSettle();
        final modelList = tester.widget<ReorderableListView>(
          find.byType(ReorderableListView),
        );
        // Move the first same-label entry below the second, then select the
        // moved entry. Its stable identity must follow the row through reorder.
        modelList.onReorderItem?.call(0, 1);
        await tester.pump();
        await tester.tap(
          find
              .descendant(
                of: find.byType(ReorderableListView),
                matching: find.byType(ListTile),
              )
              .last,
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ChatPage)),
        );
        final conv = container.read(conversationsProvider).single;
        expect(conv.lastUsedModelId, 'model-a');
        expect(conv.lastUsedProviderName, 'OpenAI');

        final prefs = await SharedPreferences.getInstance();
        final settings = jsonDecode(
          prefs.getString('per_model_chat_settings')!,
        ) as Map<String, dynamic>;
        final configId = container
            .read(providerEntriesProvider)
            .entries
            .single
            .configs
            .single
            .id;
        expect(
          settings,
          contains(
            jsonEncode({'providerConfigId': configId, 'modelId': 'model-b'}),
          ),
        );
      },
    );

    testWidgets(
      'switching model in the composer persists to the active conversation',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: null,
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'gpt-4o', modelId: 'gpt-4o'),
                            ModelConfig(
                              name: 'claude-3.5-sonnet',
                              modelId: 'claude-3.5-sonnet',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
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
        await tester.pumpAndSettle();

        // Composer chip shows the first available model
        expect(find.text('gpt-4o | OpenAI'), findsOneWidget);

        // Open the model panel and switch to the second model
        await tester.tap(find.text('gpt-4o | OpenAI'));
        await tester.pumpAndSettle();
        expect(find.text('选择模型'), findsOneWidget);
        await tester.tap(find.text('claude-3.5-sonnet | OpenAI'));
        await tester.pumpAndSettle();

        // The switch is recorded per-conversation so re-entry restores it
        // without affecting other conversations.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ChatPage)),
        );
        final conv = container.read(conversationsProvider).single;
        expect(conv.lastUsedModelName, 'claude-3.5-sonnet | OpenAI');
        // The absolute identity is stored alongside the display name so a
        // later rename of the model/provider cannot break the reference.
        expect(conv.lastUsedModelId, 'claude-3.5-sonnet');
        expect(conv.lastUsedProviderName, 'OpenAI');

        // The global "last used" rule is REMOVED: switching a model in one
        // conversation must NOT write a global selected_model_index that
        // other record-less conversations would inherit.
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getInt('selected_model_index'),
          isNull,
          reason: 'no global last-used index may be written — the fallback '
              'for record-less conversations is assistant default / first '
              'model, not "whatever was used last"',
        );
      },
    );

    testWidgets(
      'switching model in a conversation with its own model record does '
      'NOT rewrite the global default',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: null,
                    // 已存在对话自身的模型记录（如助手默认模型播种而来）：
                    // 覆盖全局默认，切换后不得反向泄漏到全局。
                    lastUsedModelName: 'gpt-4o | OpenAI',
                    lastUsedModelId: 'gpt-4o',
                    lastUsedProviderName: 'OpenAI',
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'gpt-4o', modelId: 'gpt-4o'),
                            ModelConfig(
                              name: 'claude-3.5-sonnet',
                              modelId: 'claude-3.5-sonnet',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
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
        await tester.pumpAndSettle();

        // Composer restores the conversation's own model
        expect(find.text('gpt-4o | OpenAI'), findsOneWidget);

        // Switch to the second model
        await tester.tap(find.text('gpt-4o | OpenAI'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('claude-3.5-sonnet | OpenAI'));
        await tester.pumpAndSettle();

        // Per-conversation record updated…
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ChatPage)),
        );
        final conv = container.read(conversationsProvider).single;
        expect(conv.lastUsedModelName, 'claude-3.5-sonnet | OpenAI');
        expect(conv.lastUsedModelId, 'claude-3.5-sonnet');
        expect(conv.lastUsedProviderName, 'OpenAI');

        // …and no global index is ever written.
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getInt('selected_model_index'),
          isNull,
          reason: 'the global last-used index rule is removed entirely',
        );
      },
    );

    testWidgets(
      'a record-less conversation follows the ASSISTANT DEFAULT model '
      '(not the stale global index)',
      (tester) async {
        // Simulate an old installation: a stale global index points at the
        // second model. The conversation has no per-conversation record and
        // its assistant declares a default model — the assistant default
        // must win over the stale index.
        SharedPreferences.setMockInitialValues({'selected_model_index': 1});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: 'asst-1',
                    // 无对话自身记录：走助手默认 → 列表第一个
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              assistantProvider.overrideWith((ref) {
                final notifier = AssistantsNotifier();
                notifier.state = [
                  Assistant(
                    id: 'asst-1',
                    name: '助手',
                    prompt: '你好',
                    defaultModelName: 'claude-3.5-sonnet | OpenAI',
                    defaultModelId: 'claude-3.5-sonnet',
                    defaultProviderName: 'OpenAI',
                  ),
                ];
                return notifier;
              }),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'gpt-4o', modelId: 'gpt-4o'),
                            ModelConfig(
                              name: 'claude-3.5-sonnet',
                              modelId: 'claude-3.5-sonnet',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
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
        await tester.pumpAndSettle();

        // Assistant default wins over the stale global index 1.
        expect(find.text('claude-3.5-sonnet | OpenAI'), findsOneWidget);
      },
    );

    testWidgets(
      'unavailable assistant model prompts after the assistant list loads '
      'AFTER the conversation (async load race)',
      (tester) async {
        // 模拟启动竞态：conversations 先加载完、assistants 后加载。
        // 恢复链第一次跑时助手列表为空（规则2落空→列表第一个），
        // assistantProvider 从空变非空时必须补跑恢复链。
        SharedPreferences.setMockInitialValues({});
        final lateNotifier = AssistantsNotifier();
        final assistantReadiness = Completer<void>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: 'asst-1',
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              assistantProvider.overrideWith((ref) => lateNotifier),
              assistantInitialLoadProvider.overrideWith(
                (ref) => assistantReadiness.future,
              ),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'gpt-4o', modelId: 'gpt-4o'),
                            ModelConfig(
                              name: 'claude-3.5-sonnet',
                              modelId: 'claude-3.5-sonnet',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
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
        await tester.pumpAndSettle();

        // The page must remain unselected until the assistant default is known.
        expect(find.text('gpt-4o | OpenAI'), findsNothing);

        await tester.enterText(find.byType(TextField).first, 'keep while loading');
        await tester.tap(find.byTooltip('发送'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byType(TextField).first).controller!.text,
          'keep while loading',
        );

        // Data arrives before its load-completion signal; sending stays blocked.
        lateNotifier.state = [
          Assistant(
            id: 'asst-1',
            name: '助手',
            prompt: '你好',
            defaultModelName: 'Deleted model | OpenAI',
            defaultModelId: 'deleted-model',
            defaultProviderName: 'OpenAI',
          ),
        ];
        await tester.pumpAndSettle();
        expect(find.text('请重新选择模型'), findsNothing);

        assistantReadiness.complete();
        await tester.pumpAndSettle();

        expect(
          find.text('请重新选择模型'),
          findsOneWidget,
          reason: 'an unavailable delayed assistant model must be surfaced',
        );
        expect(find.text('gpt-4o | OpenAI'), findsNothing);
      },
    );

    testWidgets(
      'a record-less conversation with NO assistant default falls back to '
      'the FIRST model in the list (not a stale global index)',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'selected_model_index': 1, // stale: would point at the 2nd model
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: null,
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'gpt-4o', modelId: 'gpt-4o'),
                            ModelConfig(
                              name: 'claude-3.5-sonnet',
                              modelId: 'claude-3.5-sonnet',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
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
        await tester.pumpAndSettle();

        // First model in the list — the stale index 1 is ignored entirely.
        expect(find.text('gpt-4o | OpenAI'), findsOneWidget);
      },
    );

    testWidgets(
      'per-conversation record resolves by ABSOLUTE modelId even when the '
      'stored display name is stale (model renamed)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationsProvider.overrideWith((ref) {
                final notifier = ConversationsNotifier(ref);
                notifier.state = [
                  Conversation(
                    id: 'conv-a',
                    title: '话题A',
                    createdAt: DateTime(2026, 1, 1),
                    updatedAt: DateTime(2026, 1, 1),
                    messages: [],
                    assistantId: null,
                    // 显示名已过期（模型被重命名），但绝对身份仍可解析。
                    lastUsedModelName: 'old-display-name | OpenAI',
                    lastUsedModelId: 'claude-3.5-sonnet',
                    lastUsedProviderName: 'OpenAI',
                  ),
                ];
                return notifier;
              }),
              activeConversationIdProvider.overrideWith((ref) => 'conv-a'),
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(
                  entries: [
                    ProviderEntry(
                      id: 'test_llm',
                      type: 'llm',
                      name: 'LLM供应商',
                      configs: [
                        ProviderConfigItem(
                          providerName: 'OpenAI',
                          host: 'https://api.openai.com/v1',
                          key: 'test-key',
                          models: [
                            ModelConfig(name: 'gpt-4o', modelId: 'gpt-4o'),
                            ModelConfig(
                              name: 'claude-3.5-sonnet',
                              modelId: 'claude-3.5-sonnet',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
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
        await tester.pumpAndSettle();

        // Resolved through the absolute id, not the stale display name.
        expect(find.text('claude-3.5-sonnet | OpenAI'), findsOneWidget);
      },
    );
  });
}
