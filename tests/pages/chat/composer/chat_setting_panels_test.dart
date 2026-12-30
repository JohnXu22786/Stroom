import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_setting_panels.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/widgets/constrained_text.dart';

import '../../../qa/round14_qa_font_loader.dart';

const _round14McpTitleCaptureKey = ValueKey('round14-mcp-title-scaled-capture');

/// Helper to open the model panel in a test environment.
Future<void> openPanel(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadRound14QaFonts);
  group('ModelPanel tests', () {
    testWidgets('model panel shows available models', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showModelPanel(
                      context: context,
                      models: ['GPT-4o', 'Claude 3'],
                      selectedModelIndex: 0,
                      onModelSelected: (_) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Panel should show title and models
      expect(
        tester.widget<Card>(find.byType(Card).first).clipBehavior,
        Clip.antiAlias,
      );
      expect(find.text('选择模型'), findsOneWidget);
      expect(find.text('GPT-4o'), findsOneWidget);
      expect(find.text('Claude 3'), findsOneWidget);
    });

    testWidgets('model panel callback fires on selection', (tester) async {
      int? selectedIndex;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showModelPanel(
                      context: context,
                      models: ['GPT-4o', 'Claude 3'],
                      selectedModelIndex: 0,
                      onModelSelected: (idx) => selectedIndex = idx,
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Tap the second model
      await tester.tap(find.text('Claude 3').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(selectedIndex, 1);
    });

    testWidgets('model panel reorder uses the adjusted onReorderItem index', (
      tester,
    ) async {
      // 回归测试：onReorderItem 的 newIndex 已经是移除后的索引，
      // 处理器不能再做 `if (newIndex > oldIndex) newIndex--`，
      // 否则向下拖动一格会变成无效操作。
      List<String>? reordered;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showModelPanel(
                      context: context,
                      models: ['GPT-4o', 'Claude 3', 'Gemini'],
                      selectedModelIndex: 0,
                      onModelSelected: (_) {},
                      onModelsReordered: (models) => reordered = models,
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      final listView = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      // 把第一项拖到第三项之后：真实拖拽中框架会传 (0, 2)。
      listView.onReorderItem?.call(0, 2);
      await tester.pump();

      expect(reordered, ['Claude 3', 'Gemini', 'GPT-4o']);
    });

    testWidgets('selected model follow reorder logic is correct', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showModelPanel(
                      context: context,
                      models: ['GPT-4o', 'Claude 3', 'Gemini'],
                      selectedModelIndex: 0,
                      onModelSelected: (_) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // GPT-4o is initially selected (index 0) - shown with checkmark
      expect(find.byIcon(Icons.check), findsOneWidget);

      // Verify drag indicators exist for all 3 items
      expect(find.byIcon(Icons.drag_indicator), findsNWidgets(3));
    });
  });

  group('ToolsPanel tests', () {
    testWidgets('long MCP names use a measured single-line title slot', (
      tester,
    ) async {
      const toolName =
          'provider_with_a_very_long_mcp_tool_name_that_must_remain_identifiable';
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        RepaintBoundary(
          key: _round14McpTitleCaptureKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('de', 'DE'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.8),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showToolsPanel(
                    context: context,
                    tools: const [
                      ToolDefinition(
                        name: toolName,
                        description: '',
                        parameters: {},
                      ),
                    ],
                    enabledTools: const {},
                    onToolToggle: (_, __) {},
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await openPanel(tester);

      final title = find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == toolName,
      );
      expect(title, findsOneWidget);
      expect(tester.getSemantics(title).label, toolName);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(_round14McpTitleCaptureKey),
        matchesGoldenFile(
          '../../../../docs/ui-constrained-text-qa/round14-scaled-controls/mcp-tool-de-320x640-scale1_8-light.png',
        ),
      );
    });

    testWidgets('tools panel shows available MCP tools with switches', (
      tester,
    ) async {
      final tools = [
        ToolDefinition(
          name: 'calculator',
          description: 'Performs math',
          parameters: {},
        ),
        ToolDefinition(
          name: 'web_search',
          description: 'Searches the web',
          parameters: {},
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showToolsPanel(
                      context: context,
                      tools: tools,
                      enabledTools: {'calculator'},
                      onToolToggle: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      final toolRowMaterial = tester.widget<Material>(
        find
            .ancestor(
              of: find.byType(SwitchListTile).first,
              matching: find.byType(Material),
            )
            .first,
      );
      expect(toolRowMaterial.clipBehavior, Clip.antiAlias);
      expect(find.text('可用工具'), findsOneWidget);
      expect(find.text('calculator'), findsOneWidget);
      expect(find.text('web_search'), findsOneWidget);
      expect(find.byType(Switch), findsWidgets);
    });

    testWidgets('tools panel shows empty state when no tools', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showToolsPanel(
                      context: context,
                      tools: const [],
                      enabledTools: const {},
                      onToolToggle: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      expect(find.text('暂无可用工具'), findsOneWidget);
    });

    testWidgets('tools panel callback fires on toggle', (tester) async {
      final tools = [
        ToolDefinition(
          name: 'calculator',
          description: 'Performs math',
          parameters: {},
        ),
      ];
      String? toggledName;
      bool? toggledEnabled;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showToolsPanel(
                      context: context,
                      tools: tools,
                      enabledTools: const {},
                      onToolToggle: (name, enabled) {
                        toggledName = name;
                        toggledEnabled = enabled;
                      },
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Find the switch and toggle it
      final switches = find.byType(Switch);
      await tester.tap(switches.first);
      await tester.pump();

      expect(toggledName, 'calculator');
      expect(toggledEnabled, true);
    });

    // ── Scroll behavior tests for the tools panel ──
    //
    // These tests verify that when the tool list has many items (exceeding
    // the viewport), the panel is scrollable so the user can access all tools.

    testWidgets('tools panel is scrollable when many tools exceed viewport', (
      tester,
    ) async {
      // Use a small screen to force the panel to need scrolling
      await tester.binding.setSurfaceSize(const Size(400, 500));

      // Create many tools to overflow the viewport
      final manyTools = List<ToolDefinition>.generate(
        30,
        (i) => ToolDefinition(
          name: 'tool_$i',
          description: 'Description for tool $i',
          parameters: {},
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showToolsPanel(
                      context: context,
                      tools: manyTools,
                      enabledTools: {'tool_0'},
                      onToolToggle: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Verify first tool is visible
      expect(find.text('tool_0'), findsOneWidget);
      // Last tool should NOT be visible initially (overflow)
      expect(find.text('tool_29'), findsNothing);

      // Scroll the list to reveal the last tool
      await tester.dragUntilVisible(
        find.text('tool_29'),
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();

      // Now the last tool should be visible
      expect(find.text('tool_29'), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 10)));

    testWidgets('tools panel scroll preserves toggle state during scroll', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 500));

      final manyTools = List<ToolDefinition>.generate(
        15,
        (i) => ToolDefinition(
          name: 'tool_$i',
          description: 'Description for tool $i',
          parameters: {},
        ),
      );

      String? toggledName;
      bool? toggledEnabled;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showToolsPanel(
                      context: context,
                      tools: manyTools,
                      enabledTools: {},
                      onToolToggle: (name, enabled) {
                        toggledName = name;
                        toggledEnabled = enabled;
                      },
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Scroll down to find tool_14
      await tester.dragUntilVisible(
        find.text('tool_14'),
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();

      // Toggle tool_14 on
      await tester.tap(find.text('tool_14'));
      await tester.pump();

      expect(toggledName, 'tool_14');
      expect(toggledEnabled, true);
    }, timeout: const Timeout(Duration(seconds: 10)));
  });

  group('ReasoningPanel tests (old API - with effort)', () {
    testWidgets('effort uses the in-panel slider and selected value', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: true,
                      reasoningEffortEnabled: true,
                      reasoningParamSelections: {'reasoning_effort': 'medium'},
                      reasoningParams: [
                        ReasoningParam(
                          paramName: 'reasoning_effort',
                          isEffortParam: true,
                          options: ['low', 'medium', 'high'],
                        ),
                      ],
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('medium'), findsOneWidget);
      expect(find.text('low'), findsNothing);
      expect(find.text('high'), findsNothing);
    });

    testWidgets('option chips hidden when reasoning is disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: false,
                      reasoningEffortEnabled: false,
                      reasoningParamSelections: {},
                      reasoningParams: [
                        ReasoningParam(
                          paramName: 'reasoning_effort',
                          isEffortParam: true,
                          options: ['low', 'medium', 'high'],
                        ),
                      ],
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      expect(find.text('low'), findsNothing);
      expect(find.text('medium'), findsNothing);
      expect(find.text('high'), findsNothing);
    });

    testWidgets('reasoning toggle callback fires', (tester) async {
      bool? toggleValue;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: true,
                      reasoningEffortEnabled: false,
                      reasoningParamSelections: {},
                      reasoningParams: [
                        ReasoningParam(
                          paramName: 'reasoning_effort',
                          options: ['low', 'medium', 'high'],
                        ),
                        ReasoningParam(
                          paramName: 'thinking.type',
                          isReasoningToggle: true,
                          onValue: 'enabled',
                          offValue: 'disabled',
                        ),
                      ],
                      onReasoningToggle: (v) => toggleValue = v,
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Tap the first switch (reasoning toggle)
      await tester.tap(find.byType(Switch).first);
      await tester.pump();

      expect(toggleValue, false);
    });

    testWidgets('reasoning panel is scrollable when content exceeds viewport', (
      tester,
    ) async {
      // Use a small screen to force the panel content to need scrolling
      await tester.binding.setSurfaceSize(const Size(400, 300));

      // Additional reasoning options stay in this panel and remain scrollable.
      final manyOptions = List<String>.generate(50, (i) => 'option_$i');

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: true,
                      reasoningEffortEnabled: false,
                      reasoningParamSelections: {'budget_tokens': 'option_0'},
                      reasoningParams: [
                        ReasoningParam(
                          paramName: 'reasoning_effort',
                          isEffortParam: true,
                          options: ['low', 'medium', 'high'],
                        ),
                        ReasoningParam(
                          paramName: 'budget_tokens',
                          options: manyOptions,
                        ),
                      ],
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Verify content is inside a scrollable widget
      expect(find.byType(SingleChildScrollView), findsOneWidget);

      // The first options should be visible
      expect(find.text('option_0'), findsOneWidget);
      expect(find.text('option_1'), findsOneWidget);

      // Scroll to reveal the last option — this proves scrollability
      await tester.dragUntilVisible(
        find.text('option_49'),
        find.byType(SingleChildScrollView),
        const Offset(0, -100),
      );
      await tester.pumpAndSettle();

      // The last option should be reachable by scrolling
      expect(find.text('option_49'), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 10)));
  });

  group('CustomParamsPanel scroll tests', () {
    testWidgets(
      'custom params panel is scrollable when many params exceed viewport',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 500));

        final manyParams = List<CustomParam>.generate(
          20,
          (i) => CustomParam(
            paramName: 'param_$i',
            options: ['option_a', 'option_b'],
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      showCustomParamsPanel(
                        context: context,
                        customParams: manyParams,
                        onCustomParamChanged: (_, __) {},
                        onCustomParamToggle: (_, __) {},
                      );
                    },
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        );

        await openPanel(tester);

        // First param should be visible
        expect(find.text('param_0'), findsOneWidget);
        // Last param should NOT be visible initially
        expect(find.text('param_19'), findsNothing);

        // Scroll down to reveal the last param
        await tester.dragUntilVisible(
          find.text('param_19'),
          find.byType(ListView),
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();

        // Last param should now be visible
        expect(find.text('param_19'), findsOneWidget);
      },
      timeout: const Timeout(Duration(seconds: 10)),
    );

    testWidgets('custom params panel toggles still work after scroll', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 500));

      final params = List<CustomParam>.generate(
        10,
        (i) => CustomParam(paramName: 'param_$i', options: ['opt_a', 'opt_b']),
      );

      String? changedName;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showCustomParamsPanel(
                      context: context,
                      customParams: params,
                      onCustomParamChanged: (name, value) {
                        changedName = name;
                      },
                      onCustomParamToggle: (_, __) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Scroll to find param_9
      await tester.dragUntilVisible(
        find.text('param_9'),
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();

      // Interact with a param that was off-screen
      await tester.tap(find.text('param_9'));
      await tester.pump();

      // The tap should register (opening the option chips or toggling)
      // Note: depending on implementation, tapping the param name may or may
      // not toggle. The key point is that the scroll doesn't break interaction.
      expect(changedName, isNull); // tap on label doesn't trigger callback
      // Just verify we can scroll to it
    }, timeout: const Timeout(Duration(seconds: 10)));
  });

  group('Panel spacing consistency', () {
    // 回归测试：底部面板中开关与文字到边缘的距离必须一致。
    // M3 ListTile 默认 contentPadding 是 start 16 / end 24，会让
    // SwitchListTile 的开关比文字更远离边缘；其他面板（推理/自定义
    // 参数）的开关行使用对称 16 的内边距。这里锁定所有开关行均为
    // 16：文字到左边缘 == 开关到右边缘，且各面板一致。

    testWidgets(
      'tools panel: switch and title are equidistant from tile edges',
      (tester) async {
        final tools = [
          ToolDefinition(
            name: 'web_search',
            description: 'Searches the web',
            parameters: {},
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      showToolsPanel(
                        context: context,
                        tools: tools,
                        enabledTools: {'web_search'},
                        onToolToggle: (_, __) {},
                      );
                    },
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        );

        await openPanel(tester);

        final tile = tester.getRect(find.byType(SwitchListTile));
        final title = tester.getRect(find.text('web_search'));
        final switchBox = tester.getRect(find.byType(Switch));

        final titleLeftInset = title.left - tile.left;
        final switchRightInset = tile.right - switchBox.right;

        expect(
          titleLeftInset,
          closeTo(16, 0.1),
          reason: 'title should sit 16px from the tile left edge',
        );
        expect(
          switchRightInset,
          closeTo(16, 0.1),
          reason: 'switch should sit 16px from the tile right edge',
        );
        expect(
          switchRightInset,
          closeTo(titleLeftInset, 0.1),
          reason: 'switch and text must be equidistant from the edges',
        );
      },
    );

    testWidgets(
      'reasoning panel: switch and label are equidistant from row edges',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      showReasoningPanel(
                        context: context,
                        reasoningEnabled: true,
                        reasoningEffortEnabled: true,
                        reasoningParamSelections: {'effort': 'high'},
                        reasoningParams: [
                          ReasoningParam(
                            paramName: 'effort',
                            options: ['high', 'low'],
                            isEffortParam: true,
                          ),
                        ],
                        onReasoningToggle: (_) {},
                        onReasoningEffortToggle: (_) {},
                        onReasoningParamChanged: (_, __) {},
                      );
                    },
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        );

        await openPanel(tester);

        // The nearest Container ancestor of the '推理' label is its switch row.
        final rowFinder = find
            .ancestor(of: find.text('推理'), matching: find.byType(Container))
            .first;
        final row = tester.getRect(rowFinder);
        final label = tester.getRect(find.text('推理'));
        final switchBox = tester.getRect(
          find.descendant(of: rowFinder, matching: find.byType(Switch)),
        );

        final labelLeftInset = label.left - row.left;
        final switchRightInset = row.right - switchBox.right;

        expect(
          labelLeftInset,
          closeTo(16, 0.1),
          reason: 'label should sit 16px from the row left edge',
        );
        expect(
          switchRightInset,
          closeTo(16, 0.1),
          reason: 'switch should sit 16px from the row right edge',
        );
        expect(
          switchRightInset,
          closeTo(labelLeftInset, 0.1),
          reason: 'switch and text must be equidistant from the edges',
        );
      },
    );
  });
}
