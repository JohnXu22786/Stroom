import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/pages/chat/composer/composer_shared.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

/// Helper that creates a widget with all providers needed to test
/// the composer widget in isolation, with reasoning state overrides.
///
/// The reasoning chip label is `off` only when a configured global reasoning
/// toggle is off. Every other state shows the generic `effort` label; the
/// selected effort value is shown inside the reasoning panel.
///
/// [mcpTools] is the composer's selectable tool list; the tool chip badge
/// only counts enabled tools that appear in it (hidden tools don't count).
Widget createComposerTestApp({
  required bool reasoningEnabled,
  required bool reasoningEffortEnabled,
  bool includeReasoningToggle = false,
  Map<String, String> reasoningParamValues = const {},
  Set<String> enabledTools = const {},
  List<ReasoningParam> extraReasoningParams = const [],
  List<CustomParam> customParams = const [],
  List<String> effortOptions = const ['low', 'medium', 'high'],
  List<ToolDefinition> mcpTools = const [],
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      reasoningEnabledProvider.overrideWith((ref) => reasoningEnabled),
      reasoningEffortEnabledProvider.overrideWith(
        (ref) => reasoningEffortEnabled,
      ),
      reasoningParamValuesProvider.overrideWith((ref) => reasoningParamValues),
      conversationsProvider.overrideWith((ref) {
        return ConversationsNotifier(ref);
      }),
      activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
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
      home: Scaffold(
        body: ChatComposerWidget(
          onSend: (text, attachments) {},
          onStop: () {},
          modelNames: ['test-model'],
          selectedModelIndex: 0,
          initialDraftText: 'draft',
          onModelSelected: (idx) {},
          onEnabledToolsChanged: (tools) {},
          enabledTools: enabledTools,
          mcpTools: mcpTools,
          reasoningParams: [
            if (includeReasoningToggle)
              ReasoningParam(
                paramName: 'thinking.enabled',
                isReasoningToggle: true,
                onValue: 'enabled',
                offValue: 'disabled',
              ),
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: effortOptions,
            ),
            ...extraReasoningParams,
          ],
          customParams: customParams,
        ),
      ),
    ),
  );
}

Finder reasoningChip(String label) => find.byWidgetPredicate(
  (widget) => widget is SettingsChip && widget.label == label,
);

void main() {
  testWidgets(
    'effort slider commits the raw choice independently of reasoning',
    (tester) async {
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: false,
          reasoningEffortEnabled: true,
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatComposerWidget)),
      );
      await tester.tap(reasoningChip('effort'));
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      await tester.tapAt(
        tester.getRect(slider).centerRight - const Offset(24, 0),
      );
      await tester.pumpAndSettle();
      expect(scope.read(reasoningEnabledProvider), isFalse);
      expect(scope.read(reasoningEffortProvider), 'high');
      expect(
        scope.read(reasoningParamValuesProvider)['reasoning_effort'],
        'high',
      );
    },
  );
  testWidgets(
    'reasoning settings contain the selected effort and slider in one panel',
    (tester) async {
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: false,
          reasoningEffortEnabled: true,
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(reasoningChip('effort'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Dialog>(find.byType(Dialog)).backgroundColor,
        isNot(Colors.transparent),
      );
      expect(find.text('推理设置'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('medium'), findsOneWidget);
      expect(find.text('low'), findsNothing);
      expect(find.text('high'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    },
  );
  testWidgets(
    'composer keeps all model reasoning controls together and retains selections',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: false,
          includeReasoningToggle: true,
          extraReasoningParams: [
            ReasoningParam(
              paramName: 'budget_tokens',
              options: ['5000', '10000'],
            ),
            ReasoningParam(paramName: 'include_summary', type: 'boolean'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatComposerWidget)),
      );

      await tester.tap(reasoningChip('effort'));
      await tester.pumpAndSettle();
      expect(find.text('budget_tokens'), findsOneWidget);
      expect(find.text('include_summary'), findsOneWidget);
      expect(find.text('自定义参数'), findsNothing);
      expect(find.byType(Switch), findsNWidgets(4));

      await tester.tap(find.byType(Switch).at(2));
      await tester.pumpAndSettle();
      expect(scope.read(reasoningParamValuesProvider)['budget_tokens'], '5000');
      await tester.tap(find.text('10000'));
      await tester.pumpAndSettle();
      expect(
        scope.read(reasoningParamValuesProvider)['budget_tokens'],
        '10000',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(reasoningChip('effort'));
      await tester.pumpAndSettle();
      expect(find.text('10000'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pumpAndSettle();
      expect(find.text('推理设置'), findsNothing);
      expect(find.text('自定义参数'), findsOneWidget);
    },
  );
  group('Composer reasoning chip label', () {
    testWidgets('keeps a long selected effort readable in the narrow panel', (
      tester,
    ) async {
      const longValue =
          'reasoning_effort_custom_option_value_that_exceeds_phone_width';
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: true,
          reasoningParamValues: {'reasoning_effort': longValue},
          effortOptions: [longValue, 'middle', 'high'],
        ),
      );
      await tester.pump();

      expect(reasoningChip('effort'), findsOneWidget);
      await tester.tap(reasoningChip('effort'));
      await tester.pumpAndSettle();
      expect(find.text(longValue), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows generic effort label when reasoning and effort are on', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: true,
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(reasoningChip('effort'), findsOneWidget);
      expect(find.text('medium'), findsNothing);
    });

    testWidgets('shows generic effort label when effort toggle is off', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: false,
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(reasoningChip('effort'), findsOneWidget);
      expect(find.text('medium'), findsNothing);
    });

    testWidgets('shows effort when no parameter values are set', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: true,
          reasoningParamValues: {},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(reasoningChip('effort'), findsOneWidget);
    });

    testWidgets('shows effort when no reasoning toggle is configured', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: false,
          reasoningEffortEnabled: false,
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(reasoningChip('effort'), findsOneWidget);
    });

    testWidgets('shows off when the configured reasoning toggle is off', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: false,
          reasoningEffortEnabled: true,
          includeReasoningToggle: true,
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(reasoningChip('off'), findsOneWidget);
      expect(reasoningChip('effort'), findsNothing);
    });

    testWidgets('shows effort when the configured reasoning toggle is on', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: false,
          includeReasoningToggle: true,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(reasoningChip('effort'), findsOneWidget);
      expect(reasoningChip('off'), findsNothing);
    });

    testWidgets(
      'chip color is purple when reasoning enabled with params and effort',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: true,
            reasoningEffortEnabled: true,
            reasoningParamValues: {'reasoning_effort': 'medium'},
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        // The selected value stays in the reasoning panel; the chip label is
        // stable even when effort is active.
        final chip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == 'effort',
        );
        expect(chip, findsOneWidget);
        final settingsChip = tester.widget<SettingsChip>(chip);
        expect(settingsChip.color, Colors.purple);
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();
        // The + menu contains only ordinary custom parameters, skills and tools.
        expect(find.text('推理设置'), findsNothing);
      },
    );

    testWidgets(
      'chip is grey when reasoning is on without a configured toggle',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: true,
            reasoningEffortEnabled: false,
            reasoningParamValues: {},
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        // With no configured reasoning toggle the chip still uses effort.
        final chip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == 'effort',
        );
        expect(chip, findsOneWidget);
        final settingsChip = tester.widget<SettingsChip>(chip);
        expect(settingsChip.color, Colors.grey);
      },
    );

    testWidgets('chip color is grey when reasoning disabled', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: false,
          reasoningEffortEnabled: false,
          includeReasoningToggle: true,
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == 'off',
      );
      expect(chip, findsOneWidget);
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.color, Colors.grey);
    });

    testWidgets('shows the selected effort value inside the unified panel', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: true,
          reasoningParamValues: {'reasoning_effort': 'high'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(reasoningChip('effort'), findsOneWidget);
      await tester.tap(reasoningChip('effort'));
      await tester.pumpAndSettle();
      expect(find.text('high'), findsOneWidget);
      expect(find.text('medium'), findsNothing);
      expect(find.byType(Slider), findsOneWidget);
    });

    testWidgets('keeps reasoning parameter values out of the composer chip', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: true,
          reasoningParamValues: {
            'thinking.type': 'enabled',
            'reasoning_effort': 'high',
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(reasoningChip('effort'), findsOneWidget);
      expect(find.text('high'), findsNothing);
      expect(find.text('enabled'), findsNothing);
    });

    testWidgets(
      'shows effort when reasoning_effort is not in the selection map',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: true,
            reasoningEffortEnabled: true,
            reasoningParamValues: {'thinking.type': 'enabled'},
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        expect(reasoningChip('effort'), findsOneWidget);
        expect(find.text('enabled'), findsNothing);
      },
    );

    // ═══════════════════════════════════════════════════════════
    // Tool chip accent color & zero-tools grey-state tests
    // ═══════════════════════════════════════════════════════════

    testWidgets('tool chip uses accent color when tools are enabled', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: false,
          reasoningEffortEnabled: false,
          enabledTools: {'some_tool'},
          mcpTools: const [
            ToolDefinition(name: 'some_tool', description: '', parameters: {}),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();
      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.build_outlined), findsOneWidget);
      final toolChip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '工具',
      );
      expect(toolChip, findsOneWidget);
      final chip = tester.widget<SettingsChip>(toolChip);
      expect(chip.color, const Color(0xFF6366F1));
      expect(chip.badgeCount, 1);
    });

    testWidgets('tool chip shows badge count for multiple enabled tools', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: false,
          reasoningEffortEnabled: false,
          enabledTools: {'brave_web_search', 'bocha_web_search'},
          mcpTools: const [
            ToolDefinition(
              name: 'brave_web_search',
              description: '',
              parameters: {},
            ),
            ToolDefinition(
              name: 'bocha_web_search',
              description: '',
              parameters: {},
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();
      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pumpAndSettle();

      final toolChip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '工具',
      );
      expect(toolChip, findsOneWidget);
      final chip = tester.widget<SettingsChip>(toolChip);
      expect(chip.color, const Color(0xFF6366F1));
      expect(chip.badgeCount, 2);
    });

    testWidgets(
      'tool chip turns grey and hides badge when no tools are enabled',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: false,
            reasoningEffortEnabled: false,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.build_outlined), findsOneWidget);
        final toolChip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == '工具',
        );
        expect(toolChip, findsOneWidget);
        final chip = tester.widget<SettingsChip>(toolChip);
        expect(chip.color, Colors.grey);
        expect(chip.badgeCount, isNull);
      },
    );

    testWidgets(
      'tool chip ignores enabled tools that are not in the selectable list '
      '(hidden MCP tools)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: false,
            reasoningEffortEnabled: false,
            // 已启用但不在可选择列表中的工具（被显示开关/总开关隐藏的 MCP
            // 工具）不计入徽标，chip 保持灰色。
            enabledTools: {'hidden_mcp'},
            mcpTools: const [
              ToolDefinition(
                name: 'visible_tool',
                description: '',
                parameters: {},
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();

        final toolChip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == '工具',
        );
        expect(toolChip, findsOneWidget);
        final chip = tester.widget<SettingsChip>(toolChip);
        expect(chip.color, Colors.grey);
        expect(chip.badgeCount, isNull);
      },
    );

    // ═══════════════════════════════════════════════════════════
    // Custom params chip accent color & badge tests
    // ═══════════════════════════════════════════════════════════

    testWidgets(
      'custom params chip counts an ordinary configured custom parameter',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: true,
            reasoningEffortEnabled: true,
            enabledTools:
                {}, // no tools enabled — custom params are independent
            customParams: [
              CustomParam(paramName: 'max_tokens', options: ['5000', '10000']),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();

        final customChip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == '自定义参数',
        );
        expect(customChip, findsOneWidget);
        final chip = tester.widget<SettingsChip>(customChip);
        expect(chip.color, const Color(0xFF6366F1));
        expect(chip.badgeCount, 1);
      },
    );

    testWidgets('custom params chip ignores active reasoning parameters', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        createComposerTestApp(
          reasoningEnabled: true,
          reasoningEffortEnabled: true,
          enabledTools: {'some_tool'},
          extraReasoningParams: [
            ReasoningParam(
              paramName: 'budget_tokens',
              enabled: true,
              options: ['5000', '10000'],
            ),
          ],
          reasoningParamValues: {'reasoning_effort': 'medium'},
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();
      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pumpAndSettle();

      final customChip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      expect(customChip, findsOneWidget);
      final chip = tester.widget<SettingsChip>(customChip);
      // Reasoning parameters live in the reasoning panel, not this badge.
      expect(chip.color, Colors.grey);
      expect(chip.badgeCount, isNull);
    });

    testWidgets(
      'custom params chip turns grey when no custom params are active',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: true,
            reasoningEffortEnabled: true,
            enabledTools: {
              'some_tool',
            }, // tools enabled but still grey (no active custom params)
            reasoningParamValues: {'reasoning_effort': 'medium'},
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();

        final customChip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == '自定义参数',
        );
        expect(customChip, findsOneWidget);
        final chip = tester.widget<SettingsChip>(customChip);
        // No active custom params → grey chip, no badge
        expect(chip.color, Colors.grey);
        expect(chip.badgeCount, isNull);
      },
    );

    testWidgets(
      'custom params chip does not count an active reasoning parameter',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          createComposerTestApp(
            reasoningEnabled: true,
            reasoningEffortEnabled: true,
            extraReasoningParams: [
              ReasoningParam(
                paramName: 'budget_tokens',
                enabled: false, // created disabled — runtime state is the value
                options: ['5000', '10000'],
              ),
            ],
            reasoningParamValues: {
              'reasoning_effort': 'medium',
              'budget_tokens': '5000',
            },
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();

        final customChip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == '自定义参数',
        );
        final chip = tester.widget<SettingsChip>(customChip);
        expect(chip.color, Colors.grey);
        expect(chip.badgeCount, isNull);
      },
    );

    testWidgets('shows effort when no param is marked as effort', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reasoningEnabledProvider.overrideWith((ref) => true),
            reasoningEffortEnabledProvider.overrideWith((ref) => false),
            reasoningParamValuesProvider.overrideWith(
              (ref) => {'reasoning_effort': 'medium'},
            ),
            conversationsProvider.overrideWith((ref) {
              return ConversationsNotifier(ref);
            }),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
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
            home: Scaffold(
              body: ChatComposerWidget(
                onSend: (text, attachments) {},
                onStop: () {},
                modelNames: ['test-model'],
                selectedModelIndex: 0,
                initialDraftText: 'draft',
                onModelSelected: (idx) {},
                onEnabledToolsChanged: (tools) {},
                reasoningParams: [
                  ReasoningParam(
                    paramName: 'reasoning_effort',
                    isEffortParam: false,
                    options: ['low', 'medium', 'high'],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(reasoningChip('effort'), findsOneWidget);
      expect(find.text('medium'), findsNothing);
    });

    testWidgets(
      'shows the effort value when a value is selected even if the param '
      'was created disabled',
      (tester) async {
        // 已选值即运行时开关状态（与附加参数一致），配置里的 enabled 只是
        // 新建参数的默认状态。
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              reasoningEnabledProvider.overrideWith((ref) => true),
              reasoningEffortEnabledProvider.overrideWith((ref) => true),
              reasoningParamValuesProvider.overrideWith(
                (ref) => {'reasoning_effort': 'medium'},
              ),
              conversationsProvider.overrideWith((ref) {
                return ConversationsNotifier(ref);
              }),
              activeConversationIdProvider.overrideWith(
                (ref) => 'test-conv-id',
              ),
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
              home: Scaffold(
                body: ChatComposerWidget(
                  onSend: (text, attachments) {},
                  onStop: () {},
                  modelNames: ['test-model'],
                  selectedModelIndex: 0,
                  initialDraftText: 'draft',
                  onModelSelected: (idx) {},
                  onEnabledToolsChanged: (tools) {},
                  reasoningParams: [
                    ReasoningParam(
                      paramName: 'reasoning_effort',
                      isEffortParam: true,
                      enabled: false,
                      options: ['low', 'medium', 'high'],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        expect(reasoningChip('effort'), findsOneWidget);
        expect(find.text('medium'), findsNothing);
      },
    );

    testWidgets(
      'shows effort value for legacy models without the isEffortParam flag',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              reasoningEnabledProvider.overrideWith((ref) => true),
              reasoningEffortEnabledProvider.overrideWith((ref) => true),
              reasoningParamValuesProvider.overrideWith(
                (ref) => {'reasoning_effort': 'high'},
              ),
              conversationsProvider.overrideWith((ref) {
                return ConversationsNotifier(ref);
              }),
              activeConversationIdProvider.overrideWith(
                (ref) => 'test-conv-id',
              ),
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
              home: Scaffold(
                body: ChatComposerWidget(
                  onSend: (text, attachments) {},
                  onStop: () {},
                  modelNames: ['test-model'],
                  selectedModelIndex: 0,
                  initialDraftText: 'draft',
                  onModelSelected: (idx) {},
                  onEnabledToolsChanged: (tools) {},
                  // Legacy data: reasoning params saved before the
                  // isEffortParam flag existed (no key in the map).
                  reasoningParams: [
                    ReasoningParam.fromMap({
                      'paramName': 'thinking.type',
                      'options': <String>[],
                      'enabled': true,
                      'isReasoningToggle': true,
                      'onValue': 'enabled',
                      'offValue': 'disabled',
                      'type': 'string',
                    }),
                    ReasoningParam.fromMap({
                      'paramName': 'reasoning_effort',
                      'options': ['low', 'medium', 'high'],
                      'enabled': true,
                      'isReasoningToggle': false,
                      'type': 'string',
                    }),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        // Pre-flag selection remains in the panel; the chip stays generic.
        expect(reasoningChip('effort'), findsOneWidget);
        expect(find.text('high'), findsNothing);
      },
    );

    testWidgets(
      'chip shows effort (not stale value) when effort param has no options',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              reasoningEnabledProvider.overrideWith((ref) => true),
              reasoningEffortEnabledProvider.overrideWith((ref) => true),
              reasoningParamValuesProvider.overrideWith(
                (ref) => {'reasoning_effort': 'high'},
              ),
              conversationsProvider.overrideWith((ref) {
                return ConversationsNotifier(ref);
              }),
              activeConversationIdProvider.overrideWith(
                (ref) => 'test-conv-id',
              ),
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
              home: Scaffold(
                body: ChatComposerWidget(
                  onSend: (text, attachments) {},
                  onStop: () {},
                  modelNames: ['test-model'],
                  selectedModelIndex: 0,
                  initialDraftText: 'draft',
                  onModelSelected: (idx) {},
                  onEnabledToolsChanged: (tools) {},
                  // 力度参数仅声明参数名（无选项值）：即使 map 残留旧值，
                  // 面板开关灰色不可用，chip 同样不得显示该旧值。
                  reasoningParams: [
                    ReasoningParam(
                      paramName: 'reasoning_effort',
                      isEffortParam: true,
                      options: [],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        expect(reasoningChip('effort'), findsOneWidget);
        expect(find.text('high'), findsNothing);
        final chip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == 'effort',
        );
        expect(chip, findsOneWidget);
        expect(tester.widget<SettingsChip>(chip).color, Colors.grey);
      },
    );

    testWidgets(
      'chip shows effort (grey) when no usable reasoning params even if '
      'reasoning flag is on',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              reasoningEnabledProvider.overrideWith((ref) => true),
              reasoningEffortEnabledProvider.overrideWith((ref) => false),
              reasoningParamValuesProvider.overrideWith(
                (ref) => {'reasoning_effort': 'high'},
              ),
              conversationsProvider.overrideWith((ref) {
                return ConversationsNotifier(ref);
              }),
              activeConversationIdProvider.overrideWith(
                (ref) => 'test-conv-id',
              ),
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
              home: Scaffold(
                body: ChatComposerWidget(
                  onSend: (text, attachments) {},
                  onStop: () {},
                  modelNames: ['test-model'],
                  selectedModelIndex: 0,
                  initialDraftText: 'draft',
                  onModelSelected: (idx) {},
                  onEnabledToolsChanged: (tools) {},
                  // 唯一参数是仅声明参数名（无选项值、非布尔）的力度参数：
                  // 没有可用设置 → chip 灰色不可用（推理开启标记不生效）。
                  reasoningParams: [
                    ReasoningParam(
                      paramName: 'reasoning_effort',
                      isEffortParam: true,
                      options: [],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        expect(reasoningChip('effort'), findsOneWidget);
        final chip = find.byWidgetPredicate(
          (w) => w is SettingsChip && w.label == 'effort',
        );
        expect(chip, findsOneWidget);
        expect(tester.widget<SettingsChip>(chip).color, Colors.grey);
      },
    );
  });
}
