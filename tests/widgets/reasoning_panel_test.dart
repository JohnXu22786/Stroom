import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_setting_panels.dart';
import 'package:stroom/providers/provider_config.dart';

/// Helper function to show the reasoning panel in tests.
Future<void> showReasoningPanelForTest(
  WidgetTester tester, {
  bool reasoningEnabled = false,
  bool reasoningEffortEnabled = false,
  Map<String, String> reasoningParamSelections = const {},
  List<ReasoningParam> reasoningParams = const [],
  void Function(String paramName, String value)? onReasoningParamChanged,
  void Function(ReasoningParam param, bool enabled)? onReasoningParamToggle,
}) async {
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
      home: Builder(
        builder: (context) {
          return ElevatedButton(
            onPressed: () {
              showReasoningPanel(
                context: context,
                reasoningEnabled: reasoningEnabled,
                reasoningEffortEnabled: reasoningEffortEnabled,
                reasoningParamSelections: reasoningParamSelections,
                reasoningParams: reasoningParams,
                onReasoningToggle: (_) {},
                onReasoningEffortToggle: (_) {},
                onReasoningParamChanged: onReasoningParamChanged ?? (_, __) {},
                onReasoningParamToggle: onReasoningParamToggle ?? (_, __) {},
              );
            },
            child: const Text('Open'),
          );
        },
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('ReasoningPanel - disabled switch when no params', () {
    testWidgets(
      'reasoning switch is disabled with onChanged=null when no params',
      (tester) async {
        await showReasoningPanelForTest(tester, reasoningParams: []);

        final switches = tester.widgetList<Switch>(find.byType(Switch));
        var hasDisabledSwitch = false;
        for (final sw in switches) {
          if (sw.onChanged == null) {
            hasDisabledSwitch = true;
            break;
          }
        }
        expect(
          hasDisabledSwitch,
          isTrue,
          reason:
              'At least one switch should be disabled when reasoningParams is empty',
        );
      },
    );
  });

  group('ReasoningPanel - additional reasoning parameters', () {
    testWidgets('keeps model parameters inline and applies their values', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? changedParamName;
      String? changedValue;
      String? toggledParamName;
      bool? toggledValue;
      await showReasoningPanelForTest(
        tester,
        reasoningEnabled: true,
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'budget_tokens',
            options: ['5000', '10000'],
          ),
          ReasoningParam(paramName: 'include_summary', type: 'boolean'),
        ],
        onReasoningParamChanged: (name, value) {
          changedParamName = name;
          changedValue = value;
        },
        onReasoningParamToggle: (param, enabled) {
          toggledParamName = param.paramName;
          toggledValue = enabled;
        },
      );

      expect(find.text('budget_tokens'), findsOneWidget);
      expect(find.text('include_summary'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(4));

      await tester.tap(find.byType(Switch).at(2));
      await tester.pumpAndSettle();
      expect(toggledParamName, 'budget_tokens');
      expect(toggledValue, isTrue);
      expect(find.text('5000'), findsOneWidget);
      expect(find.text('10000'), findsOneWidget);

      await tester.tap(find.text('10000'));
      await tester.pump();
      expect(changedParamName, 'budget_tokens');
      expect(changedValue, '10000');

      await tester.tap(find.byType(Switch).at(3));
      await tester.pump();
      expect(toggledParamName, 'include_summary');
      expect(toggledValue, isTrue);
    });
  });

  group('Model settings - switch removed from additional params', () {
    test('ReasoningParam enabled field still exists for panel control', () {
      // The enabled flag should still exist on ReasoningParam
      final param = ReasoningParam(
        paramName: 'test_param',
        options: ['a', 'b'],
        enabled: true,
      );
      expect(param.enabled, isTrue);

      // It can be toggled
      param.enabled = false;
      expect(param.enabled, isFalse);

      // Test serialization
      final map = param.toMap();
      expect(map['enabled'], false);

      // Test deserialization
      final restored = ReasoningParam.fromMap(map);
      expect(restored.enabled, isFalse);
    });
  });

  group('ReasoningPanel - disabled switch when no options/no settings', () {
    testWidgets(
      'effort switch is disabled and off when effort param has no option '
      'values',
      (tester) async {
        await showReasoningPanelForTest(
          tester,
          reasoningEnabled: true,
          reasoningEffortEnabled: true,
          reasoningParams: [
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: [],
            ),
          ],
        );

        // The effort switch (second switch) must be disabled AND off even
        // though reasoningEffortEnabled was passed as true — with no option
        // values there is nothing to select, so the switch is unavailable.
        final effortSwitch = tester.widget<Switch>(find.byType(Switch).at(1));
        expect(effortSwitch.onChanged, isNull);
        expect(effortSwitch.value, isFalse);

        // The hint explains why the effort section is unavailable.
        expect(find.textContaining('该参数暂无选项值'), findsOneWidget);
      },
    );

    testWidgets(
      'reasoning toggle is disabled and off when no params exist even if '
      'reasoning was enabled before',
      (tester) async {
        // Simulate a stale state: reasoning was enabled for a previous model
        // that had params, but the current model has no reasoning params.
        await showReasoningPanelForTest(
          tester,
          reasoningEnabled: true,
          reasoningParams: [],
        );

        // The reasoning toggle (first switch) must be disabled AND off.
        final reasoningSwitch = tester.widget<Switch>(
          find.byType(Switch).at(0),
        );
        expect(reasoningSwitch.onChanged, isNull);
        expect(reasoningSwitch.value, isFalse);
      },
    );
  });

  group('ReasoningPanel - effort disabled state and edge cases', () {
    testWidgets('shows effort section disabled when no effort param exists', (
      tester,
    ) async {
      await showReasoningPanelForTest(
        tester,
        reasoningEnabled: true,
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
        ],
      );

      // The effort section should be visible with a disabled switch
      expect(find.text('推理力度'), findsOneWidget);

      // The hint text should show
      expect(find.textContaining('当前模型未配置推理力度参数'), findsOneWidget);
    });

    testWidgets('effort switch is enabled when effort param exists', (
      tester,
    ) async {
      await showReasoningPanelForTest(
        tester,
        reasoningEnabled: true,
        reasoningEffortEnabled: false,
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ],
      );

      // The effort section should be visible
      expect(find.text('推理力度'), findsOneWidget);

      // The effort options should appear when effort toggle is turned on
      // (since localEffortEnabled starts false, options are hidden)
      expect(find.text('low'), findsNothing);
      expect(find.text('medium'), findsNothing);
      expect(find.text('high'), findsNothing);
    });
  });

  group('ReasoningPanel - effort section independent of reasoning toggle', () {
    testWidgets('keeps the selected effort readable at narrow width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 560));
      const selected = 'balanced_reasoning_effort_with_long_value';
      await showReasoningPanelForTest(
        tester,
        reasoningEffortEnabled: true,
        reasoningParamSelections: const {'reasoning_effort': selected},
        reasoningParams: [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: [
              'low_reasoning_effort_with_long_value',
              selected,
              'high_reasoning_effort_with_long_value',
            ],
          ),
        ],
      );

      expect(find.byType(Slider), findsOneWidget);
      expect(find.text(selected), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets('integrates effort slider and reports selected value', (
      tester,
    ) async {
      String? changedValue;
      await showReasoningPanelForTest(
        tester,
        reasoningEnabled: true,
        reasoningEffortEnabled: true,
        reasoningParamSelections: const {'reasoning_effort': 'medium'},
        reasoningParams: [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ],
        onReasoningParamChanged: (_, value) => changedValue = value,
      );

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 1);
      expect(find.text('medium'), findsOneWidget);

      slider.onChanged!(2);
      await tester.pump();
      expect(changedValue, 'high');
      expect(find.text('high'), findsOneWidget);
    });

    testWidgets('shows effort section even when reasoning is OFF', (
      tester,
    ) async {
      await showReasoningPanelForTest(
        tester,
        reasoningEnabled: false,
        reasoningParams: [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ],
      );

      // The effort section is always visible, independent of the
      // reasoning toggle state.
      expect(find.text('推理力度'), findsOneWidget);
    });

    testWidgets('turning reasoning on keeps the effort section visible', (
      tester,
    ) async {
      await showReasoningPanelForTest(
        tester,
        reasoningEnabled: false,
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ],
      );

      // Effort section visible while reasoning is off
      expect(find.text('推理力度'), findsOneWidget);

      // Toggle the reasoning switch ON
      await tester.tap(find.byType(Switch).first);
      await tester.pump();

      // The effort section must remain visible immediately (no stale
      // hidden state from the panel-opening value).
      expect(find.text('推理力度'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    });

    testWidgets(
        'effort switch is enabled and reveals options while reasoning '
        'is OFF', (tester) async {
      await showReasoningPanelForTest(
        tester,
        reasoningEnabled: false,
        reasoningEffortEnabled: false,
        reasoningParams: [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ],
      );

      // The effort switch (second switch) is tappable even when the
      // reasoning toggle is off.
      final effortSwitch = tester.widget<Switch>(find.byType(Switch).at(1));
      expect(effortSwitch.onChanged, isNotNull);
      expect(effortSwitch.value, isFalse);

      await tester.tap(find.byType(Switch).at(1));
      await tester.pump();

      // The effort control is an in-panel slider, not a second route.
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('low'), findsOneWidget);
      expect(find.text('medium'), findsNothing);
      expect(find.text('high'), findsNothing);
    });
  });

  group('CustomParamsPanel', () {
    testWidgets('shows configured custom params with switch and options', (
      tester,
    ) async {
      // Use a larger screen to accommodate the bottom sheet
      await tester.binding.setSurfaceSize(const Size(800, 1200));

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
          home: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  showCustomParamsPanel(
                    context: context,
                    customParams: [
                      CustomParam(
                        paramName: 'budget_tokens',
                        options: ['5000', '10000', '20000'],
                      ),
                    ],
                    onCustomParamChanged: (_, __) {},
                    onCustomParamToggle: (_, __) {},
                  );
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Title should be visible (matches the 自定义参数 button label —
      // regression: the panel used to say 自定义推理参数)
      expect(find.text('自定义参数'), findsOneWidget);

      // Param name should be visible
      expect(find.text('budget_tokens'), findsOneWidget);

      // 无已选值 → 开关关闭、选项隐藏（运行时状态以已选值为准）
      final sw = tester.widget<Switch>(find.byType(Switch));
      expect(sw.value, isFalse);
      expect(find.text('5000'), findsNothing);

      // 开启开关 → 写入默认选项值，选项显示
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(find.text('5000'), findsOneWidget);
      expect(find.text('10000'), findsOneWidget);
      expect(find.text('20000'), findsOneWidget);
    });

    testWidgets('shows empty state when no custom params', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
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
          home: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  showCustomParamsPanel(
                    context: context,
                    customParams: [],
                    onCustomParamChanged: (_, __) {},
                    onCustomParamToggle: (_, __) {},
                  );
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Title should be visible (matches the 自定义参数 button label)
      expect(find.text('自定义参数'), findsOneWidget);

      // Empty state text should show
      expect(find.textContaining('当前模型未配置自定义参数'), findsOneWidget);
    });
  });
}
