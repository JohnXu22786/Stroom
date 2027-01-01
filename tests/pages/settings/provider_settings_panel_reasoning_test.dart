// 供应商设置面板推理参数部分（从模型页完整移植）测试：
// - 推理开关 / 推理力度 / 附加推理参数三段结构
// - 推理力度与附加参数可独立于推理开关配置
// - 供应商级推理力度允许仅填参数名（选项值可选）
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/pages/llm_param_settings_widgets.dart';
import 'package:stroom/pages/provider_settings_panel.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/widgets/constrained_text.dart';

import '../../qa/round11_hint_measurement.dart';

/// 打开供应商设置面板并返回保存结果（null 表示未保存成功）。
Future<ProviderConfigItem?> _openAndSave(
  WidgetTester tester, {
  required ProviderConfigItem config,
  bool tapSave = true,
  double textScale = 1,
  Locale locale = const Locale('zh', 'CN'),
  bool selectParameterTabProgrammatically = false,
}) async {
  ProviderConfigItem? saved;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () async {
                saved = await showProviderSettingsPanel(
                  context: context,
                  config: config,
                  providerType: 'llm',
                );
              },
              child: const Text('打开供应商设置'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开供应商设置'));
  await tester.pumpAndSettle();

  // 切到「参数设置」Tab
  if (selectParameterTabProgrammatically) {
    DefaultTabController.of(tester.element(find.byType(TabBar)))
        .animateTo(1, duration: Duration.zero);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  } else {
    final parameterTab = AppLocalizations.of(
      tester.element(find.byType(Dialog)),
    )!
        .providerParameterSettingsTab;
    await tester.tap(find.text(parameterTab));
    await tester.pumpAndSettle();
  }

  if (tapSave) {
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
  }
  return saved;
}

ProviderConfigItem _baseConfig() => ProviderConfigItem(
      providerName: 'Test Provider',
      host: 'https://api.example.com/v1',
      key: 'sk-test',
    );

Future<void> _expandParameterRows(WidgetTester tester) async {
  final rows = find.byType(LlmParamSettingRow);
  final count = rows.evaluate().length;
  for (var i = 0; i < count; i++) {
    final row = rows.at(i);
    if (find
        .descendant(of: row, matching: find.byIcon(Icons.expand_less))
        .evaluate()
        .isNotEmpty) continue;
    final buttons = find.descendant(of: row, matching: find.byType(IconButton));
    if (buttons.evaluate().isNotEmpty) {
      tester.widget<IconButton>(buttons.first).onPressed?.call();
      await tester.pump();
    }
  }
}

void main() {
  testWidgets('reopening preserves hidden built-ins and the explicit order',
      (tester) async {
    const order = ['max', 'low', 'high', 'xhigh', 'medium'];
    final saved = await _openAndSave(tester,
        config: ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://example.com/v1',
          key: 'test',
          reasoningParams: [
            ReasoningParam(
                paramName: 'reasoning_effort',
                isEffortParam: true,
                enabled: false,
                optionOrder: order,
                options: ['low', 'medium'])
          ],
        ));
    final effort = findEffortParam(saved!.reasoningParams)!;
    expect(effort.enabled, isFalse);
    expect(effort.optionOrder, order);
    expect(effort.options, ['low', 'medium']);
  });

  group('ProviderSettingsPanel connectivity test persistence', () {
    testWidgets(
      'saving provider settings retains provider-level test content',
      (tester) async {
        const connectivityTest = {
          'method': 'tools/list',
          'params': {'cursor': 'saved-cursor', 'limit': 7},
          'metadata': [
            'first',
            {'enabled': true},
          ],
        };
        final saved = await _openAndSave(
          tester,
          config: ProviderConfigItem(
            providerName: 'Test Provider',
            host: 'https://api.example.com/v1',
            key: 'sk-test',
            typeConfig: {'connectivityTest': connectivityTest},
          ),
        );

        expect(saved, isNotNull);
        expect(saved!.models, isEmpty);
        expect(saved.typeConfig['connectivityTest'], connectivityTest);
      },
    );
  });

  group('ProviderSettingsPanel reasoning section (ported from model page)', () {
    testWidgets(
      'reasoning parameter names and JSON examples keep native fields',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await _openAndSave(
          tester,
          tapSave: false,
          textScale: 2,
          locale: const Locale('de', 'DE'),
          selectParameterTabProgrammatically: true,
          config: ProviderConfigItem(
            providerName: 'Test Provider',
            host: 'https://api.example.com/v1',
            reasoningParams: [
              ReasoningParam(
                paramName: '',
                isReasoningToggle: true,
                onValue: '',
                offValue: '',
              ),
              ReasoningParam(
                paramName: '',
                isEffortParam: true,
                type: 'json',
                options: [''],
              ),
              ReasoningParam(paramName: '', type: 'json', options: ['']),
            ],
          ),
        );
        await _expandParameterRows(tester);

        final strings = AppLocalizations.of(
          tester.element(find.byType(Dialog)),
        )!;
        final parameterNameHints = [
          strings.providerParamNameHint('thinking.type, reasoning'),
          strings.providerParamNameHint('reasoning_effort'),
          strings.providerParamNameHint('thinking.type, budget_tokens'),
        ];
        for (final hint in parameterNameHints) {
          final finder = find.byWidgetPredicate(
            (widget) => widget is ConstrainedInputHint && widget.data == hint,
          );
          await tester.ensureVisible(finder);
          await tester.pump(const Duration(milliseconds: 300));
          expectHintMeasurement(tester, hint: hint, clipped: true);
        }

        final jsonHint = strings.providerOptionExampleHint(
          '{"thinking": {"budget": 1024}}',
        );
        final jsonHintFinder = find.byWidgetPredicate(
          (widget) => widget is ConstrainedInputHint && widget.data == jsonHint,
        );
        expect(jsonHintFinder, findsOneWidget);
        for (var occurrence = 0; occurrence < 1; occurrence++) {
          final field = find.ancestor(
            of: jsonHintFinder.at(occurrence),
            matching: find.byType(TextFormField),
          );
          await tester.ensureVisible(field);
          await tester.pump();
          expect(
            tester
                .widget<ConstrainedInputHint>(jsonHintFinder.at(occurrence))
                .maxLines,
            5,
          );
          expect(
            find.descendant(of: field, matching: find.byType(EditableText)),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('removing a reasoning parameter disposes hint controllers', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _openAndSave(
        tester,
        tapSave: false,
        selectParameterTabProgrammatically: true,
        config: ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          reasoningParams: [
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              type: 'json',
              options: [''],
            ),
            ReasoningParam(
              paramName: 'thinking.details',
              type: 'json',
              options: [''],
            ),
          ],
        ),
      );
      await _expandParameterRows(tester);

      final strings = AppLocalizations.of(tester.element(find.byType(Dialog)))!;
      final nameHint =
          strings.providerParamNameHint('thinking.type, budget_tokens');
      final jsonHint = strings.providerOptionExampleHint(
        '{"thinking": {"budget": 1024}}',
      );
      final nameHintWidget = find.byWidgetPredicate(
        (widget) => widget is ConstrainedInputHint && widget.data == nameHint,
      );
      final jsonHintWidget = find.byWidgetPredicate(
        (widget) => widget is ConstrainedInputHint && widget.data == jsonHint,
      );
      final nameStates =
          tester.widget<ConstrainedInputHint>(nameHintWidget).statesController;
      final jsonStates =
          tester.widget<ConstrainedInputHint>(jsonHintWidget).statesController;

      final removeButton = tester.widget<IconButton>(
        find
            .ancestor(
              of: find.descendant(
                  of: find.byType(LlmParamSettingRow).at(2),
                  matching: find.byIcon(Icons.remove_circle)),
              matching: find.byType(IconButton),
            )
            .first,
      );
      removeButton.onPressed!();
      await tester.pumpAndSettle();

      expect(() => nameStates.addListener(() {}), throwsFlutterError);
      expect(() => jsonStates.addListener(() {}), throwsFlutterError);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reasoning option values use measured native-field hints', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _openAndSave(
        tester,
        tapSave: false,
        textScale: 2,
        config: ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          reasoningParams: [
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: [''],
            ),
            ReasoningParam(paramName: 'thinking.style', options: ['']),
          ],
        ),
      );
      await _expandParameterRows(tester);

      final strings = AppLocalizations.of(tester.element(find.byType(Dialog)))!;
      final hint = strings.providerOptionExampleHint('low, medium, high');
      expect(
        find.byWidgetPredicate(
          (widget) => widget is ConstrainedInputHint && widget.data == hint,
        ),
        findsOneWidget,
      );
      expectHintMeasurement(tester, hint: hint, clipped: true);

      final firstField = find.ancestor(
        of: find
            .byWidgetPredicate(
              (widget) => widget is ConstrainedInputHint && widget.data == hint,
            )
            .first,
        matching: find.byType(TextFormField),
      );
      await tester.ensureVisible(firstField);
      await tester.enterText(firstField, 'medium');
      expect(
        tester
            .widget<EditableText>(find.descendant(
                of: firstField, matching: find.byType(EditableText)))
            .controller
            .text,
        'medium',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('toggle value examples use measured native-field hints', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _openAndSave(
        tester,
        tapSave: false,
        textScale: 2,
        config: ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.mode',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
          ],
        ),
      );
      await _expandParameterRows(tester);

      final strings = AppLocalizations.of(tester.element(find.byType(Dialog)))!;
      for (final hint in [
        strings.providerParamNameHint('enabled, true'),
        strings.providerParamNameHint('disabled, false'),
      ]) {
        expect(
          find.byWidgetPredicate(
            (widget) => widget is ConstrainedInputHint && widget.data == hint,
          ),
          findsOneWidget,
        );
      }
      expectHintMeasurement(
        tester,
        hint: strings.providerParamNameHint('enabled, true'),
        clipped: true,
      );
      expectHintMeasurement(
        tester,
        hint: strings.providerParamNameHint('disabled, false'),
        clipped: true,
      );
      expect(find.byType(TextFormField), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('trims surrounding whitespace from saved custom-param names', (
      tester,
    ) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: '  response_format  ',
            defaultValue: 'json',
            type: 'string',
            options: ['json', 'text'],
            optionOrder: ['text', 'json', 'yaml'],
          ),
          CustomParam(paramName: 'second', defaultValue: 'value'),
        ],
      );

      final saved = await _openAndSave(tester, config: config);

      expect(saved, isNotNull);
      expect(saved!.customParams.map((param) => param.paramName), [
        'response_format',
        'second',
      ]);
      final firstParam = saved.customParams.first;
      expect(firstParam.defaultValue, 'json');
      expect(firstParam.type, 'string');
      expect(firstParam.options, ['json', 'text']);
      expect(firstParam.optionOrder, ['text', 'json', 'yaml']);
    });

    testWidgets('rejects a blank first custom-param option', (tester) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(paramName: 'response_format', options: ['', 'json']),
        ],
      );

      final saved = await _openAndSave(tester, config: config);

      expect(
        saved,
        isNull,
        reason: 'the first option is sent as the effective default',
      );
      expect(find.text('自定义参数的名称和值不能为空。'), findsOneWidget);
    });

    testWidgets('rejects invalid numeric custom-param options', (tester) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'top_k',
            type: 'number',
            options: ['10', 'oops'],
          ),
        ],
      );

      final saved = await _openAndSave(tester, config: config);

      expect(
        saved,
        isNull,
        reason: 'every selectable numeric option must parse before saving',
      );
      expect(find.text('参数“top_k”的值不是合法数字：oops'), findsOneWidget);
    });

    testWidgets('rejects blank numeric custom-param options', (tester) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(paramName: 'top_k', type: 'number', options: ['1', '']),
        ],
      );

      final saved = await _openAndSave(tester, config: config);

      expect(
        saved,
        isNull,
        reason: 'blank numeric options are not valid values to coerce',
      );
      expect(find.text('参数“top_k”的数值选项不能为空。'), findsOneWidget);
    });

    testWidgets('rejects an invalid numeric default value', (tester) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(paramName: 'top_k', type: 'number', defaultValue: 'oops'),
        ],
      );

      final saved = await _openAndSave(tester, config: config);

      expect(saved, isNull);
      expect(find.text('参数“top_k”的值不是合法数字：oops'), findsOneWidget);
    });

    testWidgets('preserves valid integer and decimal custom-param options', (
      tester,
    ) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'top_k',
            type: 'number',
            options: ['10', '0.25'],
          ),
        ],
      );

      final saved = await _openAndSave(tester, config: config);

      expect(saved, isNotNull);
      expect(saved!.customParams.single.options, ['10', '0.25']);
    });

    testWidgets('shows toggle, effort and additional param sections', (
      tester,
    ) async {
      await _openAndSave(tester, config: _baseConfig(), tapSave: false);

      expect(find.text('推理参数'), findsOneWidget);
      expect(find.text('添加推理开关'), findsNothing);
      expect(find.text('推理力度'), findsOneWidget);
      expect(find.text('添加推理参数'), findsOneWidget);
    });

    testWidgets('default effort row works while reasoning is disabled', (
      tester,
    ) async {
      await _openAndSave(tester, config: _baseConfig(), tapSave: false);

      expect(find.byType(LlmParamSettingRow), findsNWidgets(8));
      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches.take(2).every((sw) => !sw.value), isTrue);
      expect(find.text('reasoning_effort'), findsOneWidget);
    });

    testWidgets('saves provider effort and extra params without a toggle', (
      tester,
    ) async {
      final saved = await _openAndSave(
        tester,
        config: ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          reasoningParams: [
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low', 'high'],
            ),
            ReasoningParam(
              paramName: 'thinking.budget',
              options: ['1024', '4096'],
            ),
          ],
        ),
      );

      expect(saved, isNotNull);
      expect(saved!.reasoningParams.map((param) => param.paramName), [
        kDefaultReasoningToggleParamName,
        'reasoning_effort',
        'thinking.budget',
      ]);
    });

    testWidgets('rejects an unusable extra param without a toggle', (
      tester,
    ) async {
      final saved = await _openAndSave(
        tester,
        config: ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          reasoningParams: [ReasoningParam(paramName: 'thinking.budget')],
        ),
      );

      expect(saved, isNull);
      expect(find.text('推理参数必须至少添加一个选项值。'), findsOneWidget);
    });

    testWidgets('provider-level effort param with name only is persisted', (
      tester,
    ) async {
      ProviderConfigItem? saved;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await showProviderSettingsPanel(
                    context: context,
                    config: _baseConfig(),
                    providerType: 'llm',
                  );
                },
                child: const Text('打开供应商设置'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开供应商设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.reasoningParams.length, 2);
      expect(
        saved!.reasoningParams[0].paramName,
        kDefaultReasoningToggleParamName,
      );
      expect(saved!.reasoningParams[0].isReasoningToggle, isTrue);
      expect(saved!.reasoningParams[1].paramName, 'reasoning_effort');
      expect(saved!.reasoningParams[1].isEffortParam, isTrue);
      expect(saved!.reasoningParams[1].options, [
        'low',
        'medium',
        'high',
        'xhigh',
        'max',
      ]);
    });

    testWidgets('provider effort values are sortable and the order is saved', (
      tester,
    ) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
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
            enabled: true,
            options: ['low', 'high', 'medium'],
          ),
        ],
      );

      ProviderConfigItem? saved;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await showProviderSettingsPanel(
                    context: context,
                    config: config,
                    providerType: 'llm',
                  );
                },
                child: const Text('打开供应商设置'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开供应商设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      // 滚动到力度选项区，把第一个选项值（low）向下拖过第二个
      await tester.scrollUntilVisible(
        find.text('Low'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await tester.pumpAndSettle();
      final effortRow = find.byType(LlmParamSettingRow).at(1);
      final handle = find
          .descendant(
            of: effortRow,
            matching: find.byIcon(Icons.drag_handle),
          )
          .first;
      await tester.ensureVisible(handle);
      await tester.pumpAndSettle();
      // 长按把手后拖拽（DragSortRowHandle 为长按触发）
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 50));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      final effort = saved!.reasoningParams.firstWhere(
        (p) => p.paramName == 'reasoning_effort',
      );
      expect(effort.options, ['high', 'low', 'medium', 'xhigh', 'max']);
    });

    testWidgets(
        'option rows display the new order after drag reordering '
        '(no stale text)', (tester) async {
      // 回归：行按索引复用元素，TextFormField 的 initialValue 不跟随
      // 重建更新——拖拽排序后行内显示的必须是新顺序的文本。
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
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
            enabled: true,
            options: ['low', 'high', 'medium'],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showProviderSettingsPanel(
                  context: context,
                  config: config,
                  providerType: 'llm',
                ),
                child: const Text('打开供应商设置'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开供应商设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Low'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await tester.pumpAndSettle();
      final effortRow = find.byType(LlmParamSettingRow).at(1);
      final handle = find
          .descendant(
            of: effortRow,
            matching: find.byIcon(Icons.drag_handle),
          )
          .first;
      await tester.pumpAndSettle();

      // 长按第一行把手，向下拖过一行
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 70));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.up();
      await tester.pumpAndSettle();

      // 行内文本必须显示新顺序（第一行现在是 high，不再是 low）
      expect(tester.getTopLeft(find.text('High')).dy,
          lessThan(tester.getTopLeft(find.text('Low')).dy));
    });

    testWidgets(
      'provider additional params are sortable and the order is saved',
      (tester) async {
        final config = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
            ReasoningParam(
              paramName: 'first_param',
              enabled: true,
              options: ['1'],
            ),
            ReasoningParam(
              paramName: 'second_param',
              enabled: true,
              options: ['2'],
            ),
          ],
        );

        ProviderConfigItem? saved;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    saved = await showProviderSettingsPanel(
                      context: context,
                      config: config,
                      providerType: 'llm',
                    );
                  },
                  child: const Text('打开供应商设置'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开供应商设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('参数设置'));
        await tester.pumpAndSettle();

        // 滚动到附加参数区，第一个附加参数（first_param）向下拖
        final firstParamRow = find.ancestor(
          of: find.text('first_param'),
          matching: find.byType(LlmParamSettingRow),
        );
        tester
            .widget<IconButton>(
              find
                  .descendant(
                    of: firstParamRow,
                    matching: find.byType(IconButton),
                  )
                  .first,
            )
            .onPressed
            ?.call();
        await tester.pump();
        final handle = find
            .descendant(
              of: firstParamRow,
              matching: find.byIcon(Icons.drag_handle),
            )
            .first;
        await tester.scrollUntilVisible(
          handle,
          100,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.timedDrag(
          handle,
          const Offset(0, 300),
          const Duration(milliseconds: 300),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(
          saved!.reasoningParams
              .where((p) => !p.isReasoningToggle && !p.isEffortParam)
              .map((p) => p.paramName)
              .toList(),
          ['second_param', 'first_param'],
        );
      },
    );

    testWidgets(
        'boolean custom param saves with empty options after type '
        'switch', (tester) async {
      // 类型从 string 切到 boolean 后，残留的 options 必须在保存时清空
      // （否则请求会发送 options.first 而非默认 true）
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'verbose',
            defaultValue: 'high',
            type: 'string',
            options: ['high', 'low'],
          ),
        ],
      );

      ProviderConfigItem? saved;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await showProviderSettingsPanel(
                    context: context,
                    config: config,
                    providerType: 'llm',
                  );
                },
                child: const Text('打开供应商设置'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开供应商设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      // 切换到 boolean 类型（参数名行右侧的类型下拉框）
      await tester.scrollUntilVisible(
        find.text('verbose'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('verbose').first);
      await tester.pump();
      await tester.tap(find.byType(DropdownButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('布尔').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      final verbose = saved!.customParams.firstWhere(
        (p) => p.paramName == 'verbose',
      );
      expect(verbose.type, 'boolean');
      expect(verbose.options, isEmpty, reason: 'boolean 类型保存时清空残留 options');
      expect(verbose.defaultValue, isEmpty, reason: 'boolean 类型保存时清空旧类型的默认值');
    });

    testWidgets('saving an existing boolean param clears a stale default', (
      tester,
    ) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'verbose',
            defaultValue: 'high',
            type: 'boolean',
          ),
        ],
      );

      final saved = await _openAndSave(tester, config: config);

      expect(saved, isNotNull);
      final verbose = saved!.customParams.firstWhere(
        (p) => p.paramName == 'verbose',
      );
      expect(verbose.defaultValue, isEmpty);
    });

    testWidgets('duplicate reasoning param name shows inline error', (
      tester,
    ) async {
      final config = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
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
            options: ['low', 'high'],
          ),
        ],
      );
      await _openAndSave(tester, config: config, tapSave: false);

      // 修改开关参数名与力度参数重名 → 内联错误提示
      final toggleRow = find.byType(LlmParamSettingRow).first;
      tester
          .widget<IconButton>(
            find
                .descendant(of: toggleRow, matching: find.byType(IconButton))
                .first,
          )
          .onPressed
          ?.call();
      await tester.pump();
      final toggleNameField = find
          .descendant(
            of: toggleRow,
            matching: find.byType(TextFormField),
          )
          .first;
      await tester.enterText(toggleNameField, 'reasoning_effort');
      await tester.pump();

      expect(
          find.descendant(
              of: toggleRow, matching: find.text('参数已存在：reasoning_effort')),
          findsOneWidget);
    });

    testWidgets(
        'boolean reasoning toggle has no on/off inputs and saves '
        'by name only', (tester) async {
      ProviderConfigItem? saved;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await showProviderSettingsPanel(
                    context: context,
                    config: _baseConfig(),
                    providerType: 'llm',
                  );
                },
                child: const Text('打开供应商设置'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开供应商设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      // 添加推理开关 + 力度参数，开关切到布尔类型
      final toggleRow = find.byType(LlmParamSettingRow).first;
      tester
          .widget<IconButton>(
            find
                .descendant(of: toggleRow, matching: find.byType(IconButton))
                .first,
          )
          .onPressed
          ?.call();
      await tester.pump();
      var fields = find.descendant(
        of: toggleRow,
        matching: find.byType(TextFormField),
      );
      await tester.enterText(fields.first, 'enable_reasoning');
      await tester.pump();
      await tester.tap(find.byType(DropdownButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('布尔').last);
      await tester.pumpAndSettle();

      // 与推理力度一致：无开/关值输入框
      expect(find.text('开启时值'), findsNothing);
      expect(find.text('关闭时值'), findsNothing);

      // 添加名称式力度参数（boolean 开关只需参数名即可通过校验）
      await tester.scrollUntilVisible(
        find.text('推理力度'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await tester.pumpAndSettle();
      final effortRow = find.byType(LlmParamSettingRow).at(1);
      final effortNameField = find
          .descendant(
            of: effortRow,
            matching: find.byType(TextFormField),
          )
          .first;
      await tester.enterText(effortNameField, 'reasoning_effort');
      await tester.pump();

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      final toggle = saved!.reasoningParams.firstWhere(
        (p) => p.isReasoningToggle,
      );
      expect(toggle.paramName, 'enable_reasoning');
      expect(toggle.type, 'boolean');
      expect(toggle.onValue ?? '', isEmpty);
      expect(toggle.offValue ?? '', isEmpty);
      expect(toggle.isFilledToggle, isTrue);
      expect(
        saved!.reasoningParams.firstWhere((p) => p.isEffortParam).paramName,
        'reasoning_effort',
        reason: '布尔开关（仅参数名）应让力度参数通过完整性校验',
      );
    });
  });
}
