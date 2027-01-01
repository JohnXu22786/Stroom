// Model parameter inheritance, option visibility, sorting and reset behavior.
import 'package:flutter/material.dart';
import 'package:stroom/pages/llm_param_settings_widgets.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/pages/llm_model_config_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// 打开模型配置页；[beforeSave] 在点保存前执行；返回保存结果。
Future<ModelConfig?> _pumpAndSave(
  WidgetTester tester, {
  ModelConfig? model,
  ProviderConfigItem? provider,
  bool tapSave = true,
  Future<void> Function(WidgetTester tester)? beforeSave,
  Locale locale = const Locale('zh', 'CN'),
  double textScaleFactor = 1,
  bool disableAnimations = false,
  String saveButtonLabel = '保存',
}) async {
  // Functional tests need all lazy sections mounted; retain explicit
  // viewport sizes in the responsive tests.
  if (tester.view.physicalSize / tester.view.devicePixelRatio ==
      const Size(800, 600)) {
    tester.view.physicalSize =
        const Size(800, 4600) * tester.view.devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
  }
  ModelConfig? saved;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScaleFactor),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () async {
              saved = await Navigator.push<ModelConfig>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      LlmModelConfigPage(model: model, provider: provider),
                ),
              );
            },
            child: const Text('打开模型配置'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开模型配置'));
  await tester.pumpAndSettle();
  if (find.byType(LlmParamSettingRow).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
        find.text(AppLocalizations.of(
                tester.element(find.byType(LlmModelConfigPage)))!
            .llmReasoningParams),
        180,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }
  for (final row in tester
      .widgetList<LlmParamSettingRow>(find.byType(LlmParamSettingRow))
      .toList()) {
    if (row.initiallyExpanded ||
        RegExp(r'^(temperature|top_p|seed|max_tokens|frequency_penalty|presence_penalty) ·')
            .hasMatch(row.subtitle)) continue;
    final button = find
        .descendant(of: find.byWidget(row), matching: find.byType(IconButton))
        .first;
    tester.widget<IconButton>(button).onPressed!();
  }
  await tester.pump();
  if (tapSave) {
    if (beforeSave != null) await beforeSave(tester);
    await tester.tap(find.text(saveButtonLabel));
    await tester.pumpAndSettle();
  }
  return saved;
}

/// 滚动到推理参数区域（ListView 懒构建，需先滚动到目标附近）。
Future<void> _scrollToReasoning(
  WidgetTester tester,
  Finder target, {
  double delta = 200,
}) async {
  final scrollTarget = target.evaluate().length > 1 ? target.first : target;
  await tester.scrollUntilVisible(
    scrollTarget,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _addAdditionalParamOption(
  WidgetTester tester,
  String paramName,
  String value, {
  Future<void> Function(WidgetTester tester, Finder field)? onOpen,
}) async {
  await _scrollToReasoning(tester, find.text(paramName));
  final card = find
      .ancestor(
          of: find.text(paramName), matching: find.byType(LlmParamSettingRow))
      .first;
  final l10n = AppLocalizations.of(tester.element(card))!;
  final addButton = find.descendant(
    of: card,
    matching: find.text(l10n.reasoningAddValue),
  );
  await tester.ensureVisible(addButton);
  await tester.pumpAndSettle();
  await tester.tap(addButton);
  await tester.pumpAndSettle();
  final field = find.byType(TextField).last;
  if (onOpen != null) await onOpen(tester, field);
  final editable = find.descendant(
    of: field,
    matching: find.byType(EditableText),
  );
  final semantics = tester.ensureSemantics();
  final hint =
      AppLocalizations.of(tester.element(editable))!.reasoningOptionExample;
  final fieldData = tester.getSemantics(editable).getSemanticsData();
  final fieldHint = fieldData.hint;
  expect(fieldHint, hint);
  expect(hint.allMatches(fieldHint).length, 1);
  expect(fieldData.hasAction(SemanticsAction.tap), isTrue);
  expect(fieldData.hasAction(SemanticsAction.setText), isTrue);
  expect(fieldData.hasAction(SemanticsAction.setSelection), isTrue);
  await tester.enterText(field, value);
  await tester.pump();
  expect(tester.getSemantics(editable).getSemanticsData().hint, hint);
  expect(tester.widget<EditableText>(editable).controller.text, value);
  semantics.dispose();
  await tester.tap(find.text(l10n.batchDlgConfirm));
  await tester.pumpAndSettle();
}

/// 构造一个「开关完整 + 推理力度带选项」的供应商配置。
ProviderConfigItem _providerWithEffortOptions(List<String> options) {
  return ProviderConfigItem(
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
        options: options,
      ),
    ],
  );
}

/// 取保存结果中力度参数的选项（全量保存后 model 含开关+力度等参数）。
List<String> _savedEffortOptions(ModelConfig m) =>
    m.reasoningParams.firstWhere((p) => p.isEffortParam).options;

/// 长按拖拽（LongPressDraggable 需要长按后移动）。
Future<void> _longPressDrag(
  WidgetTester tester,
  Finder from,
  Offset offset,
) async {
  final gesture = await tester.startGesture(tester.getCenter(from));
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(offset);
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pumpAndSettle();
}

/// 点击力度块勾选/取消（滚动到目标后点击）。
Future<void> _tapBlock(WidgetTester tester, String value) async {
  final label = reasoningOptionDisplayName(value);
  final rows = find.ancestor(of: find.text(label), matching: find.byType(Row));
  if (rows.evaluate().isNotEmpty &&
      find
          .descendant(of: rows.first, matching: find.byType(Switch))
          .evaluate()
          .isNotEmpty) {
    final row =
        find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
    final control =
        find.descendant(of: row, matching: find.byType(Switch)).first;
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
    return;
  }
  await _scrollToReasoning(tester, find.text(value));
  await tester.tap(find.text(value));
  await tester.pump();
}

void main() {
  testWidgets('reset custom options follows later changes to the provider',
      (tester) async {
    final provider =
        ProviderConfigItem(providerName: 'Provider', customParams: [
      CustomParam(paramName: 'style', options: ['brief', 'detailed']),
    ]);
    final model = ModelConfig(name: 'Model', modelId: 'model', typeConfig: {
      'context': 4096
    }, customParams: [
      CustomParam(
          paramName: 'style',
          options: ['brief'],
          optionOrder: ['brief', 'detailed']),
    ]);
    final saved = await _pumpAndSave(tester, provider: provider, model: model,
        beforeSave: (tester) async {
      final row = tester.widget<LlmParamSettingRow>(find.byWidgetPredicate(
          (w) => w is LlmParamSettingRow && w.title == 'style'));
      expect(row.canReset, isTrue);
      row.onReset!();
      await tester.pump();
    });
    final restored = CustomParam.fromMap(saved!.customParams.single.toMap());
    provider.customParams.single.options = ['new'];
    expect(mergeCustomParams(provider.customParams, [restored]).single.options,
        ['new']);
  });

  testWidgets(
      'a legacy inactive snapshot follows the provider after saving and reopening',
      (tester) async {
    final provider = ProviderConfigItem(providerName: 'Provider', typeConfig: {
      'llmParamOverrides': {
        'temperature': {'enabled': true, 'value': 0.2}
      },
    }, reasoningParams: [
      ReasoningParam(paramName: 'thinking.style', options: ['brief'])
    ]);
    final model = ModelConfig(name: 'Model', modelId: 'model', typeConfig: {
      'context': 4096,
      'enableTemperature': false,
      'temperature': 0.7,
    });
    final saved = await _pumpAndSave(tester, provider: provider, model: model);
    expect(saved!.typeConfig['llmParamOverrides'], isEmpty);
    expect(saved.typeConfig['temperature'], 0.2);
    expect(saved.typeConfig['enableTemperature'], isTrue);
    provider.typeConfig['llmParamOverrides'] = {
      'temperature': {'enabled': false, 'value': 0.0}
    };
    final reopened = await _pumpAndSave(tester,
        provider: provider, model: saved, beforeSave: (tester) async {
      final row = find.byWidgetPredicate(
          (w) => w is LlmParamSettingRow && w.subtitle == 'temperature · 0.00');
      await tester.ensureVisible(row);
      await tester.pump();
      expect(tester.widget<LlmParamSettingRow>(row).enabled, isFalse);
    });
    expect(reopened!.typeConfig['llmParamOverrides'], isEmpty);
    expect(reopened.typeConfig.containsKey('temperature'), isFalse);
    expect(reopened.typeConfig['enableTemperature'], isFalse);
  });

  testWidgets('an explicit model switch does not freeze the inherited value',
      (tester) async {
    final provider = ProviderConfigItem(providerName: 'Provider', typeConfig: {
      'llmParamOverrides': {
        'top_p': {'enabled': true, 'value': 0.25}
      },
    });
    final model = ModelConfig(name: 'Model', modelId: 'model', typeConfig: {
      'context': 4096,
      'enableTopP': true,
      'topP': 0.7,
      'llmParamOverrides': {
        'top_p': {'enabled': false}
      },
    });
    final saved = await _pumpAndSave(tester, provider: provider, model: model,
        beforeSave: (tester) async {
      final row = find.byWidgetPredicate(
          (w) => w is LlmParamSettingRow && w.subtitle == 'top_p · 0.25');
      await tester.ensureVisible(row);
      await tester.pump();
      expect(tester.widget<LlmParamSettingRow>(row).enabled, isFalse);
    });
    expect(saved!.typeConfig['llmParamOverrides'], {
      'top_p': {'enabled': false}
    });
    expect(saved.typeConfig.containsKey('topP'), isFalse);
    expect(saved.typeConfig['enableTopP'], isFalse);
  });
  testWidgets('reasoning editor hints remain measurable and native', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final toggle = ReasoningParam(
      paramName: 'thinking.type',
      isReasoningToggle: true,
      onValue: 'enabled',
      offValue: 'disabled',
    );
    final effort = ReasoningParam(
      paramName: 'reasoning_effort',
      isEffortParam: true,
      type: 'json',
      options: ['{"thinking": {"budget": 1024}}'],
    );
    final additional = ReasoningParam(
      paramName: 'budget_tokens',
      type: 'json',
      options: ['1024'],
    );
    await _pumpAndSave(
      tester,
      locale: const Locale('de', 'DE'),
      textScaleFactor: 2,
      disableAnimations: true,
      tapSave: false,
      provider: ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        reasoningParams: [toggle, effort, additional],
      ),
    );

    final page = find.byType(LlmModelConfigPage);
    final l10n = AppLocalizations.of(tester.element(page))!;
    await tester.scrollUntilVisible(
      find.text(l10n.llmReasoningParams),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    final onValueHint = find.byWidgetPredicate(
      (widget) =>
          widget is ConstrainedInputHint &&
          widget.data == l10n.reasoningOnExample,
    );
    final onValueTextField = find
        .ancestor(of: onValueHint.first, matching: find.byType(TextFormField))
        .first;
    await tester.ensureVisible(onValueTextField);
    await tester.pumpAndSettle();
    for (final hint in [
      l10n.reasoningNameExample,
      l10n.reasoningOnExample,
      l10n.reasoningOffExample,
    ]) {
      expect(
        find.byWidgetPredicate(
          (widget) => widget is ConstrainedInputHint && widget.data == hint,
        ),
        findsWidgets,
      );
    }

    await tester.tap(onValueTextField);
    await tester.enterText(onValueTextField, 'active');
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: onValueTextField,
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      'active',
    );

    final jsonHint = l10n.reasoningJsonExample(
      '{"thinking": {"budget": 1024}}',
    );
    final jsonField = find.byWidgetPredicate(
      (widget) => widget is ConstrainedInputHint && widget.data == jsonHint,
    );
    await tester.ensureVisible(jsonField.first);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is ConstrainedInputHint && widget.data == jsonHint,
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'measures clipped reasoning option hint in the production dialog',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pumpAndSave(
        tester,
        locale: const Locale('fr', 'FR'),
        textScaleFactor: 1.8,
        disableAnimations: true,
        saveButtonLabel: 'Enregistrer',
        model: ModelConfig(
          name: 'Test model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
            ReasoningParam(
              paramName: 'json_param',
              type: 'string',
              options: ['balanced'],
              optionOrder: ['balanced'],
            ),
          ],
        ),
        beforeSave: (tester) async {
          await _addAdditionalParamOption(
            tester,
            'json_param',
            'quick',
            onOpen: (tester, field) async {
              final l10n = AppLocalizations.of(
                tester.element(find.byType(AlertDialog)),
              )!;
              final hint = l10n.reasoningOptionExample;
              final hintFinder = find.byWidgetPredicate(
                (widget) =>
                    widget is ConstrainedInputHint && widget.data == hint,
              );
              expect(hintFinder, findsOneWidget);
              final slot = tester.getSize(hintFinder);
              final visualHint = tester.widget<ConstrainedText>(
                find.byWidgetPredicate(
                  (widget) => widget is ConstrainedText && widget.data == hint,
                ),
              );
              final hintContext = tester.element(hintFinder);
              final natural = TextPainter(
                text: TextSpan(text: hint, style: visualHint.style),
                textDirection: Directionality.of(hintContext),
                textScaler: MediaQuery.textScalerOf(hintContext),
                locale: Localizations.localeOf(hintContext),
              )..layout();
              expect(natural.width, greaterThan(slot.width));
              debugPrint(
                'reasoning option hint=$hint slot=$slot '
                'intrinsic=${natural.width}',
              );
            },
          );
        },
      );
    },
  );

  group('LlmModelConfigPage reasoning option blocks', () {
    testWidgets('can add model extra params without a reasoning toggle', (
      tester,
    ) async {
      await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'No toggle model',
          modelId: 'no-toggle-model',
          typeConfig: {'context': 4096},
        ),
        tapSave: false,
      );

      final addButton = tester.widget<TextButton>(
        find.ancestor(
          of: find.text('添加推理参数'),
          matching: find.byType(TextButton),
        ),
      );
      expect(addButton.onPressed, isNotNull);
    });

    testWidgets('saves model effort params without a reasoning toggle', (
      tester,
    ) async {
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'No toggle model',
          modelId: 'no-toggle-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low', 'high'],
            ),
          ],
        ),
      );

      expect(saved, isNotNull);
      expect(
          saved!.reasoningParams.singleWhere((p) => p.isEffortParam).paramName,
          'reasoning_effort');
    });

    testWidgets('inherits provider boolean effort without a reasoning toggle', (
      tester,
    ) async {
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'Boolean effort model',
          modelId: 'boolean-effort-model',
          typeConfig: {'context': 4096},
        ),
        provider: ProviderConfigItem(
          providerName: 'No toggle provider',
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.budget',
              type: 'boolean',
              isEffortParam: true,
            ),
          ],
        ),
      );

      expect(saved, isNotNull);
      expect(
          saved!.reasoningParams.singleWhere((p) => p.isEffortParam).paramName,
          'thinking.budget');
      expect(saved.reasoningParams.singleWhere((p) => p.isEffortParam).type,
          'boolean');
    });

    testWidgets(
        'provider effort values show as blocks and are selected by '
        'default', (tester) async {
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: _providerWithEffortOptions(['low', 'medium', 'high']),
        beforeSave: (tester) async {
          // 供应商的值以块形式显示
          await _scrollToReasoning(tester, find.text('reasoning_effort'));
          expect(find.text('Low'), findsOneWidget);
          expect(find.text('Medium'), findsOneWidget);
          expect(find.text('High'), findsOneWidget);
          // 供应商来源的块没有删除按钮
          expect(find.byIcon(Icons.remove_circle), findsNothing);
          // 每个内置力度都有拖拽把手
          expect(find.byIcon(Icons.drag_handle), findsNWidgets(5));
        },
      );

      // 新模型继承 provider 时默认选中全部 provider 值。
      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!),
          ['low', 'medium', 'high', 'xhigh', 'max']);
    });

    testWidgets('selecting blocks saves only the selected values', (
      tester,
    ) async {
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: _providerWithEffortOptions(['low', 'medium', 'high']),
        beforeSave: (tester) async {
          // provider 值默认全选，取消 medium 后只保存 low 和 high。
          await _tapBlock(tester, 'medium');
        },
      );

      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!), ['low', 'high', 'xhigh', 'max']);
    });

    testWidgets(
      'adding a value via dialog creates a selected removable block',
      (tester) async {
        final saved = await _pumpAndSave(
          tester,
          model: ModelConfig(
            name: 'test-model',
            modelId: 'test-model',
            typeConfig: {'context': 4096},
          ),
          provider: _providerWithEffortOptions(['low', 'high']),
          beforeSave: (tester) async {
            // 添加新值 turbo（默认勾选，provider 值也保持默认选中）。
            await _scrollToReasoning(tester, find.text('添加值'));
            await tester.tap(find.text('添加值'));
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(TextField).last, 'turbo');
            await tester.pump();
            await tester.tap(find.text('确定'));
            await tester.pumpAndSettle();

            // 新块出现（默认勾选），且带删除按钮（非供应商来源）
            expect(find.text('turbo'), findsOneWidget);
            expect(find.byIcon(Icons.remove_circle), findsOneWidget);
          },
        );

        expect(saved, isNotNull);
        expect(_savedEffortOptions(saved!),
            ['turbo', 'low', 'high', 'medium', 'xhigh', 'max']);
      },
    );

    testWidgets('removing a custom block deletes it from the saved model', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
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
            options: ['low', 'turbo'],
          ),
        ],
      );
      final provider = _providerWithEffortOptions(['low', 'medium']);

      final saved = await _pumpAndSave(
        tester,
        model: model,
        provider: provider,
        beforeSave: (tester) async {
          // 块列表 = 供应商 [low, medium] + 模型独有 [turbo]；turbo 带删除按钮
          await _scrollToReasoning(tester, find.text('turbo'));
          expect(find.byIcon(Icons.remove_circle), findsOneWidget);
          await tester.ensureVisible(find.byIcon(Icons.remove_circle));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.remove_circle));
          await tester.pump();
        },
      );

      expect(saved, isNotNull);
      // 删除 turbo 后，勾选只剩 low（medium 是模型此前保存中未勾选的）
      expect(_savedEffortOptions(saved!),
          ['low', 'medium', 'high', 'xhigh', 'max']);
    });

    testWidgets('long-press dragging blocks reorders the saved options', (
      tester,
    ) async {
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: _providerWithEffortOptions(['low', 'medium', 'high']),
        beforeSave: (tester) async {
          // provider 值默认全选；长按 low 胶囊拖到 medium 上。
          await _scrollToReasoning(tester, find.text('Medium'));
          final handle = find.byIcon(Icons.drag_handle).first;
          await tester.ensureVisible(handle);
          await tester.pumpAndSettle();
          await _longPressDrag(tester, handle, const Offset(0, 60));
        },
      );

      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!),
          ['medium', 'low', 'high', 'xhigh', 'max']);
    });

    testWidgets('provider changes appear on reopen (new values unchecked)', (
      tester,
    ) async {
      // 第一次：provider [low, medium] → 默认全选并保存。
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: _providerWithEffortOptions(['low', 'medium']),
      );
      expect(_savedEffortOptions(saved!),
          ['low', 'medium', 'high', 'xhigh', 'max']);

      // 第二次：provider 新增 high；已保存的选择保留，新值 high 未勾选。
      await _pumpAndSave(
        tester,
        model: saved,
        provider: _providerWithEffortOptions(['low', 'medium', 'high']),
        tapSave: false,
      );
      await _scrollToReasoning(tester, find.text('High'));
      expect(find.text('High'), findsOneWidget);
    });

    testWidgets(
      'additional params use pill blocks and are draggable and saved',
      (tester) async {
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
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
              options: ['1', '2'],
            ),
            ReasoningParam(
              paramName: 'second_param',
              enabled: true,
              options: ['3'],
            ),
          ],
        );

        final saved = await _pumpAndSave(
          tester,
          model: model,
          beforeSave: (tester) async {
            // 附加参数值显示为胶囊块（默认全选；无 provider 时模型
            // 保存的值可删除 → 有删除按钮）
            await _scrollToReasoning(tester, find.text('first_param'));
            expect(find.text('1'), findsOneWidget);
            expect(find.text('2'), findsOneWidget);

            // 取消勾选 2 → 只保存 1
            await _tapBlock(tester, '2');
          },
        );

        expect(saved, isNotNull);
        expect(
          saved!.reasoningParams
              .firstWhere((p) => p.paramName == 'first_param')
              .options,
          ['1'],
        );
      },
    );

    testWidgets(
      'adding a value to an additional param creates a deletable block',
      (tester) async {
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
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
          ],
        );

        final saved = await _pumpAndSave(
          tester,
          model: model,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('first_param'));
            // 添加新值 max（对话框）→ 新块出现（默认勾选）
            await tester.ensureVisible(find.text('添加值').last);
            await tester.pumpAndSettle();
            await tester.tap(find.text('添加值').last);
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(TextField).last, 'max');
            await tester.pump();
            await tester.tap(find.text('确定'));
            await tester.pumpAndSettle();
            expect(find.text('Max'), findsOneWidget);
          },
        );

        expect(saved, isNotNull);
        expect(
          saved!.reasoningParams
              .firstWhere((p) => p.paramName == 'first_param')
              .options,
          ['max', '1'],
        );
      },
    );

    testWidgets(
        'model custom param colliding with a provider reasoning param '
        'is blocked at save', (tester) async {
      final provider = ProviderConfigItem(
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
            options: ['low', 'medium', 'high'],
          ),
        ],
      );
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'reasoning_effort',
            defaultValue: 'high',
            type: 'string',
          ),
        ],
      );

      await _pumpAndSave(tester, model: model, provider: provider);

      expect(find.text('推理参数与自定义参数重名：reasoning_effort'), findsOneWidget);
    });

    testWidgets('back navigation without changes does not warn', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LlmModelConfigPage(
                      model: ModelConfig(
                        name: 'test-model',
                        modelId: 'test-model',
                        typeConfig: {'context': 4096},
                      ),
                      provider: _providerWithEffortOptions(['low', 'medium']),
                    ),
                  ),
                ),
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('放弃修改？'), findsNothing);
      expect(find.text('打开模型配置'), findsOneWidget, reason: '页面应已正常返回');
    });

    testWidgets(
      'model saved order differing from provider order is not unsaved',
      (tester) async {
        // 模型保存的力度选项顺序与供应商顺序不同（旧数据可能如此）：
        // 打开页面未做任何修改，返回不应弹「放弃修改」。
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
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
              options: ['high', 'low'], // 与供应商顺序相反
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
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LlmModelConfigPage(
                        model: model,
                        provider: _providerWithEffortOptions(['low', 'high']),
                      ),
                    ),
                  ),
                  child: const Text('打开模型配置'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开模型配置'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(
          find.text('放弃修改？'),
          findsNothing,
          reason: '模型已保存顺序与供应商不同不应算未保存修改',
        );
        expect(find.text('打开模型配置'), findsOneWidget);
      },
    );

    testWidgets(
      'shadowed provider effort param does not trigger the discard dialog',
      (tester) async {
        // 模型有自己命名的力度参数、供应商有异名力度参数（被遮蔽）：
        // 打开页面未修改，返回不应弹「放弃修改」。
        final provider = ProviderConfigItem(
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
              paramName: 'provider.effort',
              isEffortParam: true,
              enabled: true,
              options: ['a', 'b'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
            ReasoningParam(
              paramName: 'model.effort',
              isEffortParam: true,
              options: ['x', 'y'],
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
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          LlmModelConfigPage(model: model, provider: provider),
                    ),
                  ),
                  child: const Text('打开模型配置'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开模型配置'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('放弃修改？'), findsNothing, reason: '被遮蔽的供应商力度参数不应算未保存修改');
        expect(find.text('打开模型配置'), findsOneWidget);
      },
    );

    testWidgets(
      'model effort param shadows a differently-named provider effort param',
      (tester) async {
        // 模型有自己命名的力度参数时，供应商的力度参数被遮蔽：
        // 模型页不显示它，保存也不应携带它（避免不可见的陈旧副本）。
        final provider = ProviderConfigItem(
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
              paramName: 'provider.effort',
              isEffortParam: true,
              enabled: true,
              options: ['a', 'b'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
            ReasoningParam(
              paramName: 'model.effort',
              isEffortParam: true,
              options: ['x', 'y'],
            ),
          ],
        );

        final saved = await _pumpAndSave(
          tester,
          model: model,
          provider: provider,
        );

        expect(saved, isNotNull);
        // 供应商的 provider.effort 未进入模型（被 model.effort 遮蔽）
        expect(
          saved!.reasoningParams.map((p) => p.paramName).toList(),
          contains('model.effort'),
        );
        expect(
          saved.reasoningParams.map((p) => p.paramName).toList(),
          isNot(contains('provider.effort')),
        );
      },
    );

    testWidgets('added effort values persist across reopen', (tester) async {
      // 添加值并保存 → 重开模型页 → 值仍在且勾选
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: _providerWithEffortOptions(['low', 'high']),
        beforeSave: (tester) async {
          // 保留默认选中的 low，取消 high，再添加 turbo（自动勾选）。
          await _tapBlock(tester, 'high');
          await _scrollToReasoning(tester, find.text('添加值'));
          await tester.tap(find.text('添加值'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField).last, 'turbo');
          await tester.pump();
          await tester.tap(find.text('确定'));
          await tester.pumpAndSettle();
        },
      );
      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!),
          ['turbo', 'low', 'medium', 'xhigh', 'max']);

      // 重开：块列表 = 模型保存顺序 ['low','turbo'] + provider 独有 ['high']
      // 勾选 = 模型保存的 {'low','turbo'}
      await _pumpAndSave(
        tester,
        model: saved,
        provider: _providerWithEffortOptions(['low', 'high']),
        tapSave: false,
      );
      await _scrollToReasoning(tester, find.text('reasoning_effort'));
      expect(find.text('Low'), findsOneWidget);
      expect(find.text('turbo'), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
      // turbo 是自定义值 → 有删除按钮
      expect(find.byIcon(Icons.remove_circle), findsOneWidget);
    });

    testWidgets(
      'name-only effort exposes the five built-in choices',
      (tester) async {
        final provider = ProviderConfigItem(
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
              options: [],
            ),
          ],
        );

        final saved = await _pumpAndSave(
          tester,
          model: ModelConfig(
            name: 'test-model',
            modelId: 'test-model',
            typeConfig: {'context': 4096},
          ),
          provider: provider,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('推理参数'));
            expect(find.text('reasoning_effort'), findsOneWidget);
            expect(find.text('添加推理力度'), findsNothing);
          },
        );
        expect(_savedEffortOptions(saved!),
            ['low', 'medium', 'high', 'xhigh', 'max']);
      },
    );

    testWidgets('reset button restores the effort param to its open state', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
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

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _scrollToReasoning(tester, find.text('reasoning_effort'));
          // 勾选 low 再取消 → 改为勾选 high
          await _tapBlock(tester, 'low');
          await _tapBlock(tester, 'high');
          // 点 reset（力度卡头部的刷新图标）
          final resetIcon = find
              .descendant(
                of: find.ancestor(
                  of: find.text('推理力度'),
                  matching: find.byType(LlmParamSettingRow),
                ),
                matching: find.byIcon(Icons.refresh),
              )
              .first;
          await tester.ensureVisible(resetIcon);
          await tester.pumpAndSettle();
          await tester.tap(resetIcon);
          await tester.pump();
        },
      );

      expect(saved, isNotNull);
      // reset 后还原为打开时勾选（模型保存的 ['low','high']）
      expect(_savedEffortOptions(saved!),
          ['low', 'high', 'medium', 'xhigh', 'max']);
    });

    testWidgets('param name label shows the source state', (tester) async {
      // 与供应商同名的参数（模型只选择了值/顺序，参数定义一致）
      // → 「当前：供应商」；模型独有的参数 → 「当前：模型自定义」。
      final provider = _providerWithEffortOptions(['low', 'medium']);
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          // 与供应商开关同名的模型副本（定义一致）→ 供应商
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          // 模型保存的力度参数：只改了选项选择 → 供应商
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'high'],
          ),
          // 模型独有的参数 → 模型自定义
          ReasoningParam(paramName: 'model_only_param', options: ['x']),
        ],
      );

      await _pumpAndSave(
        tester,
        model: model,
        provider: provider,
        tapSave: false,
      );
      await _scrollToReasoning(tester, find.text('reasoning_effort'));
      expect(find.textContaining('当前：供应商'), findsWidgets);
      await _scrollToReasoning(tester, find.text('model_only_param'));
      expect(find.textContaining('当前：模型自定义'), findsWidgets);
    });

    testWidgets('json type shows a large input instead of option blocks', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'thinking_config',
            isEffortParam: true,
            type: 'json',
            options: ['{"thinking": {"budget": 1024}}'],
          ),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _scrollMid(tester, find.text('thinking_config'));
          // json 类型：大输入框 + 无勾选块/添加值按钮
          expect(find.byType(TextField).last, findsOneWidget);
          // 大输入框内容即保存值
          await tester.enterText(
            find.widgetWithText(TextFormField, 'JSON 值'),
            '{"thinking": {"budget": 2048}}',
          );
          await tester.pump();
        },
      );

      expect(saved, isNotNull);
      final effort = saved!.reasoningParams.firstWhere((p) => p.isEffortParam);
      expect(effort.options, ['{"thinking": {"budget": 2048}}']);
    });

    testWidgets('json and boolean additional params initialize option blocks', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'json_param',
            type: 'json',
            options: ['{"mode":"deep"}'],
          ),
          ReasoningParam(paramName: 'boolean_param', type: 'boolean'),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _selectAdditionalParamTypeMid(tester, 'json_param', '字符串');
          expect(find.text('{"mode":"deep"}'), findsOneWidget);
          await _addAdditionalParamOptionMid(tester, 'json_param', 'quick');
          expect(find.text('quick'), findsOneWidget);
          await _selectAdditionalParamTypeMid(tester, 'json_param', 'JSON');
          await tester.enterText(
            find.widgetWithText(TextFormField, 'JSON 值'),
            '{"mode":"edited"}',
          );
          await tester.pump();
          await _selectAdditionalParamTypeMid(tester, 'json_param', '字符串');
          expect(find.text('{"mode":"edited"}'), findsOneWidget);
          await _selectAdditionalParamTypeMid(tester, 'boolean_param', '数字');
          await _addAdditionalParamOptionMid(tester, 'boolean_param', '42');
        },
      );

      expect(saved, isNotNull);
      expect(
        saved!.reasoningParams
            .firstWhere((p) => p.paramName == 'json_param')
            .type,
        'string',
      );
      expect(
        saved.reasoningParams
            .firstWhere((p) => p.paramName == 'json_param')
            .options,
        ['{"mode":"edited"}', '{"mode":"deep"}'],
      );
      expect(
        saved.reasoningParams
            .firstWhere((p) => p.paramName == 'boolean_param')
            .options,
        ['42'],
      );
    });

    testWidgets('json edits and unsaved option blocks survive type changes', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(paramName: 'mode', type: 'string', options: ['old']),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _addAdditionalParamOptionMid(tester, 'mode', 'pending');
          await _selectAdditionalParamTypeMid(tester, 'mode', 'JSON');
          await tester.enterText(
            find.widgetWithText(TextFormField, 'JSON 值'),
            '{"mode":"edited"}',
          );
          await tester.pump();
          await _selectAdditionalParamTypeMid(tester, 'mode', '字符串');
          expect(find.text('{"mode":"edited"}'), findsOneWidget);
          await _selectAdditionalParamTypeMid(tester, 'mode', 'JSON');
          await tester.enterText(
            find.widgetWithText(TextFormField, 'JSON 值'),
            '{"mode":"final"}',
          );
          await tester.pump();
          await _selectAdditionalParamTypeMid(tester, 'mode', '布尔');
          await _selectAdditionalParamTypeMid(tester, 'mode', '字符串');
          expect(find.text('{"mode":"final"}'), findsOneWidget);
        },
      );

      expect(saved, isNotNull);
      expect(
        saved!.reasoningParams.firstWhere((p) => p.paramName == 'mode').options,
        ['{"mode":"final"}', 'old'],
      );
    });

    testWidgets('resetting to JSON discards converted option block state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'mode',
            type: 'json',
            options: ['{"mode":"original"}'],
          ),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _selectAdditionalParamTypeMid(tester, 'mode', '字符串');
          await _addAdditionalParamOptionMid(tester, 'mode', 'pending');
          final card = find
              .ancestor(
                  of: find.text('mode'),
                  matching: find.byType(LlmParamSettingRow))
              .first;
          final resetButton = find.descendant(
            of: card,
            matching: find.byIcon(Icons.refresh),
          );
          await _scrollMid(tester, resetButton);
          await tester.tap(resetButton);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          await tester.scrollUntilVisible(find.text('mode'), -180,
              scrollable: find.byType(Scrollable).first);
          final restored = find.byWidgetPredicate(
              (w) => w is LlmParamSettingRow && w.title == 'mode');
          tester
              .widget<IconButton>(find
                  .descendant(of: restored, matching: find.byType(IconButton))
                  .first)
              .onPressed!();
          await tester.pump();
          await _selectAdditionalParamTypeMid(tester, 'mode', '字符串');
          expect(find.text('{"mode":"original"}'), findsOneWidget);
          expect(find.text('pending'), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );

      expect(saved, isNotNull);
      expect(
        saved!.reasoningParams.firstWhere((p) => p.paramName == 'mode').options,
        ['{"mode":"original"}'],
      );
    });

    testWidgets('resetting a newly added reasoning param clears its values', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LlmModelConfigPage(model: model),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await _scrollMid(tester, find.text('添加推理参数'));
      await tester.tap(find.text('添加推理参数'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(find.byType(TextFormField).last, 'new_mode');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await _addAdditionalParamOptionMid(tester, 'new_mode', 'pending');
      final card = find
          .ancestor(
              of: find.text('new_mode'),
              matching: find.byType(LlmParamSettingRow))
          .first;
      final reset =
          find.descendant(of: card, matching: find.byIcon(Icons.refresh));
      await tester.ensureVisible(reset);
      await tester.pump();
      await tester.tap(reset);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.text('pending'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'new reasoning param matching provider definition remains deletable',
      (tester) async {
        final provider = ProviderConfigItem(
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
            ReasoningParam(paramName: 'shared_mode', options: ['provider']),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: LlmModelConfigPage(model: model, provider: provider),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await _scrollMid(tester, find.text('添加推理参数'));
        await tester.tap(find.text('添加推理参数'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.enterText(find.byType(TextFormField).last, 'shared_mode');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        final newCard = find
            .ancestor(
              of: find.text('shared_mode').first,
              matching: find.byType(LlmParamSettingRow),
            )
            .first;
        expect(
          find.descendant(
              of: newCard, matching: find.byIcon(Icons.remove_circle)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'json value matching an existing option does not duplicate it',
      (tester) async {
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
            ReasoningParam(
              paramName: 'mode',
              type: 'string',
              options: ['old', 'existing'],
              optionOrder: ['old', 'existing'],
            ),
          ],
        );

        final saved = await _pumpAndSave(
          tester,
          model: model,
          beforeSave: (tester) async {
            await _selectAdditionalParamTypeMid(tester, 'mode', 'JSON');
            await tester.enterText(
              find.widgetWithText(TextFormField, 'JSON 值'),
              'existing',
            );
            await tester.pump();
            await _selectAdditionalParamTypeMid(tester, 'mode', '字符串');
          },
        );

        expect(saved, isNotNull);
        final param = saved!.reasoningParams.firstWhere(
          (p) => p.paramName == 'mode',
        );
        expect(param.options.toSet(), {'existing'});
        expect(param.options, ['existing']);
        expect(param.optionOrder, ['existing']);
      },
    );

    testWidgets('boolean type has no value area', (tester) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'use_cache',
            isEffortParam: true,
            type: 'boolean',
            options: [],
          ),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _scrollMid(tester, find.text('use_cache'));
          // 布尔类型：无添加值按钮、无选项块
          expect(find.text('添加值'), findsNothing);
          expect(find.text('布尔'), findsOneWidget);
        },
      );

      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!), isEmpty);
    });

    testWidgets('custom params use pill-block options (no default value box)', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'temperature_style',
            defaultValue: 'balanced',
            type: 'string',
          ),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          // 旧数据升级：defaultValue → 第一个选项块
          await _scrollMid(tester, find.text('自定义参数'));
          await _scrollMid(tester, find.text('balanced'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          expect(find.text('balanced'), findsOneWidget);
          // 没有「默认参数值」输入框；有「添加选项」按钮
          expect(find.text('默认参数值'), findsNothing);
          expect(find.text('添加选项'), findsOneWidget);

          // 添加新选项 creative
          await tester.tap(find.text('添加选项'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          final field = find.byType(TextField).last;
          final editable = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          final semantics = tester.ensureSemantics();
          final hint = AppLocalizations.of(tester.element(editable))!
              .reasoningOptionExample;
          final fieldData = tester.getSemantics(editable).getSemanticsData();
          expect(fieldData.hint, hint);
          expect(hint.allMatches(fieldData.hint).length, 1);
          expect(fieldData.hasAction(SemanticsAction.setText), isTrue);
          await tester.enterText(field, 'creative');
          await tester.pump();
          expect(tester.getSemantics(editable).getSemanticsData().hint, hint);
          semantics.dispose();
          await tester.tap(find.text('确定'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          expect(find.text('creative'), findsOneWidget);
        },
      );

      expect(saved, isNotNull);
      expect(saved!.customParams.single.options, ['creative', 'balanced']);
    });

    testWidgets('unknown custom param type survives opening and saving', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'future_param',
            defaultValue: 'preserve me',
            type: 'future-type',
            options: ['preserve me'],
          ),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _scrollMid(tester, find.text('future_param'));
          expect(tester.takeException(), isNull);

          final card = find
              .ancestor(
                of: find.text('future_param'),
                matching: find.byType(LlmParamSettingRow),
              )
              .first;
          final typeDropdown = tester.widget<DropdownButton<String>>(
            find.descendant(
              of: card,
              matching: find.byType(DropdownButton<String>),
            ),
          );
          expect(typeDropdown.value, 'string');
          expect(model.customParams.single.type, 'future-type');
        },
      );

      expect(saved, isNotNull);
      expect(saved!.customParams.single.type, 'future-type');
    });

    testWidgets('json custom param keeps the default value input', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'thinking',
            defaultValue: '{"type": "enabled"}',
            type: 'json',
          ),
        ],
      );

      await _pumpAndSave(tester, model: model, tapSave: false);
      await _scrollMid(tester, find.text('thinking'));
      // json 类型：保留默认参数值输入框（无选项块）
      expect(find.text('默认参数值'), findsOneWidget);
      expect(find.text('添加选项'), findsNothing);
    });

    testWidgets(
        'boolean custom param has no value area (like reasoning '
        'boolean params)', (tester) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(paramName: 'verbose', defaultValue: '', type: 'boolean'),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _scrollMid(tester, find.text('自定义参数'));
          await _scrollMid(tester, find.text('verbose'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          // boolean：无参数值区（与推理参数 boolean 一致）
          expect(find.text('布尔类型无需配置参数值。'), findsOneWidget);
          expect(find.text('默认参数值'), findsNothing);
          expect(find.text('添加选项'), findsNothing);
        },
      );

      expect(saved, isNotNull);
      // 无值区 → options 为空
      expect(saved!.customParams.single.options, isEmpty);
    });

    testWidgets('legacy custom param (defaultValue) open+back does not warn', (
      tester,
    ) async {
      // 旧数据：string 类型只有 defaultValue（无 options）——打开时升级
      // 为选项块，但不应算未保存修改
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'temperature_style',
            defaultValue: 'balanced',
            type: 'string',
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
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LlmModelConfigPage(model: model),
                  ),
                ),
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('放弃修改？'), findsNothing);
      expect(find.text('打开模型配置'), findsOneWidget);
    });

    testWidgets('unchecking all custom param options blocks save', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'temperature_style',
            defaultValue: 'balanced',
            type: 'string',
          ),
        ],
      );

      final saved = await _pumpAndSave(
        tester,
        model: model,
        beforeSave: (tester) async {
          await _scrollMid(tester, find.text('自定义参数'));
          await _scrollMid(tester, find.text('balanced'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          // 取消勾选唯一选项
          await _tapBlock(tester, 'balanced');
          await tester.pump();
        },
      );

      // 保存被拦（空值参数）
      expect(saved, isNull);
      expect(find.text('自定义参数的参数名和默认值不能为空。'), findsOneWidget);
    });

    testWidgets('new additional param can add values and save', (tester) async {
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
          ],
        ),
        beforeSave: (tester) async {
          // 添加新的附加参数 + 填参数名 + 值
          await _scrollMid(tester, find.text('添加推理参数'));
          await tester.tap(find.text('添加推理参数'));
          await tester.pump();
          await _scrollMid(tester, find.text('添加值'));
          // 新卡片参数名输入框（最后一个 TextFormField）填名
          await tester.enterText(
            find.byType(TextFormField).last,
            'max_retries',
          );
          await tester.pump();
          final addValueBtn = find.text('添加值').last;
          await tester.ensureVisible(addValueBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          await tester.tap(addValueBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          await tester.enterText(find.byType(TextField).last, 'auto');
          await tester.pump();
          await tester.tap(find.text('确定'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
        },
      );

      expect(saved, isNotNull);
      expect(
        saved!.reasoningParams
            .where((p) => !p.isReasoningToggle && !p.isEffortParam)
            .single
            .options,
        ['auto'],
      );
    });

    testWidgets('new model with provider params still saves', (tester) async {
      ModelConfig? saved;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await Navigator.push<ModelConfig>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LlmModelConfigPage(
                        provider: _providerWithEffortOptions(['low', 'high']),
                      ),
                    ),
                  );
                },
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // 填写必填项（模型 ID、上下文长度）
      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(1), 'test-model');
      await tester.enterText(textFields.at(2), '4096');
      await tester.pump();

      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(saved, isNotNull);
      expect(saved!.modelId, 'test-model');
      // 新建模型继承的 provider 力度值默认选中。
      expect(_savedEffortOptions(saved!),
          ['low', 'high', 'medium', 'xhigh', 'max']);
    });

    testWidgets(
        'opening the model page never mutates the provider config '
        '(model edits stay model-only)', (tester) async {
      // 回归：_hasUnsavedChanges 的基线归一化曾直接修改合并结果中
      // 供应商的共享实例（清空力度选项），导致模型页的勾选/排序泄漏
      // 到供应商配置。打开页面（构建即评估基线）后供应商必须原样。
      final provider = _providerWithEffortOptions(['low', 'medium', 'high']);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LlmModelConfigPage(
                      model: ModelConfig(
                        name: 'test-model',
                        modelId: 'test-model',
                        typeConfig: {'context': 4096},
                      ),
                      provider: provider,
                    ),
                  ),
                ),
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      final providerEffort = provider.reasoningParams.firstWhere(
        (p) => p.isEffortParam,
      );
      expect(
          providerEffort.options,
          [
            'low',
            'medium',
            'high',
          ],
          reason: '打开模型页不应修改供应商的力度选项');
      expect(
        provider.reasoningParams.firstWhere((p) => p.isReasoningToggle).onValue,
        'enabled',
        reason: '开关值也不应被模型页改动',
      );

      // 返回页面也不应触发任何写回
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        provider.reasoningParams.firstWhere((p) => p.isEffortParam).options,
        ['low', 'medium', 'high'],
      );
    });

    testWidgets(
        'saved selection reappears on reopen with provider values '
        'and no delete badges', (tester) async {
      // 回归：模型页取消 medium 后重开，供应商值仍出现且来源不变，
      // 而不是全部变成「模型自定义 + 带叉号」。
      final provider = _providerWithEffortOptions(['low', 'medium', 'high']);
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: provider,
        beforeSave: (tester) async {
          await _tapBlock(tester, 'medium');
        },
      );
      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!), ['low', 'high', 'xhigh', 'max']);

      // 重开：未勾选的 medium 仍出现且无删除按钮（供应商值）
      await _pumpAndSave(
        tester,
        model: saved,
        provider: provider,
        tapSave: false,
      );
      await _scrollMid(tester, find.text('Medium'));
      expect(find.text('Medium'), findsOneWidget, reason: '未勾选的供应商值应重新出现');
      expect(find.text('Low'), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
      expect(find.byIcon(Icons.remove_circle), findsNothing,
          reason: '供应商来源的值不应带删除按钮');
      // 参数归属仍是供应商
      await _scrollMid(tester, find.text('reasoning_effort'));
      expect(find.textContaining('当前：供应商'), findsWidgets);
    });

    testWidgets(
        'provider name-only effort param does not trigger the discard '
        'dialog on back', (tester) async {
      // 回归：供应商的名称式力度参数（仅参数名、无选项）被 initState
      // 从工作副本移除，基线比较必须镜像同一处理，否则打开未修改
      // 直接返回也会弹「放弃修改」。
      final provider = ProviderConfigItem(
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
            options: [],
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
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LlmModelConfigPage(
                      model: ModelConfig(
                        name: 'test-model',
                        modelId: 'test-model',
                        typeConfig: {'context': 4096},
                      ),
                      provider: provider,
                    ),
                  ),
                ),
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        find.text('放弃修改？'),
        findsNothing,
        reason: '名称式供应商力度参数（无选项）不应算未保存修改',
      );
      expect(find.text('打开模型配置'), findsOneWidget);
    });

    testWidgets(
        'boolean reasoning toggle has no on/off inputs and saves '
        'by name only', (tester) async {
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        beforeSave: (tester) async {
          final toggleRow = find.byWidgetPredicate(
              (w) => w is LlmParamSettingRow && w.title == '推理开关');
          await tester.enterText(
              find
                  .descendant(
                      of: toggleRow, matching: find.byType(TextFormField))
                  .first,
              'enable_reasoning');
          await tester.pump();
          // 与推理力度一致：没有开/关值输入框
          expect(find.text('开启时值'), findsNothing);
          expect(find.text('关闭时值'), findsNothing);
          expect(find.text('布尔'), findsOneWidget);
        },
      );

      expect(saved, isNotNull);
      final toggle = saved!.reasoningParams.firstWhere(
        (p) => p.isReasoningToggle,
      );
      expect(toggle.paramName, 'enable_reasoning');
      expect(toggle.type, 'boolean');
      expect(toggle.onValue ?? "", isEmpty);
      expect(toggle.offValue ?? "", isEmpty);
      expect(toggle.isFilledToggle, isTrue);
    });

    testWidgets('reset does not crash for a boolean effort param', (
      tester,
    ) async {
      // 回归：sync 会把 boolean 参数的 options 替换为 const []（前提是
      // 保存过选项值），reset 就地 clear() 曾抛 UnsupportedError。
      final provider = ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            type: 'boolean',
          ),
          ReasoningParam(
            paramName: 'effort_flag',
            isEffortParam: true,
            type: 'boolean',
            options: ['true'],
          ),
        ],
      );
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            type: 'boolean',
          ),
          ReasoningParam(
            paramName: 'effort_flag',
            isEffortParam: true,
            type: 'boolean',
            options: ['true'],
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
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        LlmModelConfigPage(model: model, provider: provider),
                  ),
                ),
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      await _scrollMid(tester, find.text('推理力度'));
      final toggleSwitch = find
          .descendant(
              of: find.byWidgetPredicate(
                  (w) => w is LlmParamSettingRow && w.title == '推理力度'),
              matching: find.byType(Switch))
          .first;
      tester.widget<Switch>(toggleSwitch).onChanged!(false);
      await tester.pump();
      final resetIcon = find
          .descendant(
            of: find.ancestor(
              of: find.text('推理力度'),
              matching: find.byType(LlmParamSettingRow),
            ),
            matching: find.byIcon(Icons.refresh),
          )
          .first;
      await tester.ensureVisible(resetIcon);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(resetIcon);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        tester.takeException(),
        isNull,
        reason: 'reset 不应在 const [] options 上抛 UnsupportedError',
      );
    });

    testWidgets(
      'boolean effort param switched to json does not crash on typing',
      (tester) async {
        // 回归：sync 把 boolean 参数 options 替换为 const [] 后，切到
        // json 类型再输入，旧代码就地 clear() 抛 UnsupportedError。
        final provider = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              type: 'boolean',
            ),
            ReasoningParam(
              paramName: 'effort_flag',
              isEffortParam: true,
              type: 'boolean',
              options: ['true'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              type: 'boolean',
            ),
            ReasoningParam(
              paramName: 'effort_flag',
              isEffortParam: true,
              type: 'boolean',
              options: ['true'],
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
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          LlmModelConfigPage(model: model, provider: provider),
                    ),
                  ),
                  child: const Text('打开模型配置'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开模型配置'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        await _scrollMid(tester, find.text('推理力度'));
        // 力度卡的类型下拉（布尔）→ 切到 JSON
        await tester.tap(find.text('布尔').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(find.text('JSON').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        // 输入 JSON 值：不应抛 UnsupportedError
        await tester.enterText(
          find.widgetWithText(TextFormField, 'JSON 值'),
          '{"thinking": {"budget": 1024}}',
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'json 输入不应在 const [] options 上抛 UnsupportedError',
        );
      },
    );

    testWidgets(
      'additional param with empty saved options and same-name provider '
      'param does not warn on back',
      (tester) async {
        // 回归：模型保存的附加参数选项为空、供应商同名参数有选项时，
        // 打开即默认全选供应商值——基线必须镜像该语义，否则返回误弹
        // 「放弃修改」。
        final provider = ProviderConfigItem(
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
              paramName: 'legacy_param',
              enabled: true,
              options: ['a', 'b'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            ReasoningParam(
              paramName: 'thinking.type',
              isReasoningToggle: true,
              onValue: 'enabled',
              offValue: 'disabled',
            ),
            // 旧数据：同名参数存在但未保存任何选项
            ReasoningParam(
              paramName: 'legacy_param',
              enabled: true,
              options: [],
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
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          LlmModelConfigPage(model: model, provider: provider),
                    ),
                  ),
                  child: const Text('打开模型配置'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开模型配置'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(
          find.text('放弃修改？'),
          findsNothing,
          reason: '空选项旧数据 + 供应商同名参数不应算未保存修改',
        );
        expect(find.text('打开模型配置'), findsOneWidget);
      },
    );
  });
  group('LlmModelConfigPage model custom param option editing', () {
    testWidgets(
      'editing an option preserves order and selection; cancel is inert',
      (tester) async {
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          customParams: [
            CustomParam(
              paramName: 'voice_style',
              type: 'string',
              options: ['warm', 'cool'],
              optionOrder: ['warm', 'cool'],
            ),
          ],
        );

        final saved = await _pumpAndSave(
          tester,
          model: model,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('自定义参数'));
            await tester.ensureVisible(find.text('warm'));
            await tester.pumpAndSettle();
            expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
            await tester.tap(find.text('warm'));
            await tester.pumpAndSettle();

            await tester.tap(find.byIcon(Icons.edit_outlined).first);
            await tester.pumpAndSettle();
            expect(find.byType(TextField).last, findsOneWidget);
            final field = find.byType(TextField).last;
            final editable = find.descendant(
              of: field,
              matching: find.byType(EditableText),
            );
            final semantics = tester.ensureSemantics();
            final hint = AppLocalizations.of(tester.element(editable))!
                .reasoningOptionExample;
            final fieldData = tester.getSemantics(editable).getSemanticsData();
            expect(fieldData.hint, hint);
            expect(hint.allMatches(fieldData.hint).length, 1);
            expect(fieldData.hasAction(SemanticsAction.setText), isTrue);
            expect(
              (tester
                      .widget<TextField>(find.byType(TextField).last)
                      .controller)!
                  .text,
              'warm',
            );
            await tester.enterText(field, '   ');
            await tester.pump();
            expect(tester.getSemantics(editable).getSemanticsData().hint, hint);
            semantics.dispose();
            await tester.tap(find.text('保存').last);
            await tester.pumpAndSettle();
            expect(find.text('warm'), findsOneWidget);

            await tester.tap(find.byIcon(Icons.edit_outlined).first);
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(TextField).last, 'unused');
            await tester.tap(find.text('取消').last);
            await tester.pumpAndSettle();
            expect(find.text('warm'), findsOneWidget);
            expect(find.text('unused'), findsNothing);

            await tester.tap(find.byIcon(Icons.edit_outlined).first);
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(TextField).last, 'cool');
            await tester.tap(find.text('保存').last);
            await tester.pumpAndSettle();
            expect(find.text('warm'), findsOneWidget);
            expect(find.text('cool'), findsOneWidget);

            await tester.tap(find.byIcon(Icons.edit_outlined).first);
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(TextField).last, 'cozy');
            await tester.tap(find.text('保存').last);
            await tester.pumpAndSettle();
            expect(find.text('warm'), findsNothing);
            expect(find.text('cozy'), findsOneWidget);
            expect(find.text('cool'), findsOneWidget);
          },
        );

        expect(saved, isNotNull);
        expect(saved!.customParams.single.options, ['cozy', 'cool']);
        expect(saved.customParams.single.optionOrder, ['cozy', 'cool']);
      },
    );
  });

  group('LlmModelConfigPage JSON custom param save validation', () {
    testWidgets('stale options do not satisfy a blank JSON default', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'response_format',
            type: 'json',
            options: ['legacy-option'],
            optionOrder: ['legacy-option'],
          ),
        ],
      );

      final saved = await _pumpAndSave(tester, model: model);

      expect(
        saved,
        isNull,
        reason: 'An empty JSON default must prevent the page from saving.',
      );
      expect(
        find.text('自定义参数的参数名和默认值不能为空。'),
        findsOneWidget,
        reason:
            'A stale non-JSON option must not satisfy JSON value validation.',
      );
    });

    testWidgets('valid JSON default saves even when stale options remain', (
      tester,
    ) async {
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'response_format',
            type: 'json',
            defaultValue: '{"type":"json_object"}',
            options: ['legacy-option'],
            optionOrder: ['legacy-option'],
          ),
        ],
      );

      final saved = await _pumpAndSave(tester, model: model);

      expect(saved, isNotNull);
      expect(saved!.customParams.single.defaultValue, '{"type":"json_object"}');
      expect(saved.customParams.single.options, ['legacy-option']);
    });
  });

  group('LlmModelConfigPage number custom param save validation', () {
    ModelConfig modelWithNumberParam({
      required String defaultValue,
      List<String> options = const [],
    }) =>
        ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          customParams: [
            CustomParam(
              paramName: 'top_p',
              type: 'number',
              defaultValue: defaultValue,
              options: options,
            ),
          ],
        );

    for (final invalidValue in ['not-a-number', 'NaN', 'Infinity']) {
      testWidgets('rejects $invalidValue number options', (tester) async {
        final saved = await _pumpAndSave(
          tester,
          model: modelWithNumberParam(
            defaultValue: '0.5',
            options: [invalidValue],
          ),
        );

        expect(saved, isNull, reason: '$invalidValue must not be saved');
        expect(find.text('参数“top_p”的值必须是有限数字：$invalidValue'), findsOneWidget);
      });
    }

    testWidgets('rejects invalid legacy number default', (tester) async {
      final saved = await _pumpAndSave(
        tester,
        model: modelWithNumberParam(defaultValue: 'NaN'),
      );

      expect(saved, isNull);
      expect(find.text('参数“top_p”的值必须是有限数字：NaN'), findsOneWidget);
    });

    testWidgets('saves integer and decimal option values', (tester) async {
      final saved = await _pumpAndSave(
        tester,
        model: modelWithNumberParam(
          defaultValue: '1.5',
          options: ['1', '0.25'],
        ),
      );

      expect(saved, isNotNull);
      expect(saved!.customParams.single.options, ['1', '0.25']);
      expect(saved.customParams.single.defaultValue, '1.5');
    });
  });

  group('LlmModelConfigPage provider custom params inheritance', () {
    ProviderConfigItem providerWithCustomParams({
      List<String> options = const ['warm', 'cool'],
    }) {
      return ProviderConfigItem(
        providerName: 'Test Provider',
        host: 'https://api.example.com/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'voice_style',
            type: 'string',
            options: options,
          ),
        ],
      );
    }

    /// 滚动到自定义参数区并确保 [value] 可见。
    Future<Finder> customRow(WidgetTester tester, String value) async {
      await _scrollToReasoning(tester, find.text('自定义参数'));
      final row = find.byWidgetPredicate(
        (widget) =>
            widget is LlmParamSettingRow && widget.title == 'voice_style',
      );
      await tester.ensureVisible(row.first);
      await tester.pumpAndSettle();
      if (find.text(value).evaluate().isEmpty) {
        final expand = find
            .descendant(of: row.first, matching: find.byType(IconButton))
            .first;
        tester.widget<IconButton>(expand).onPressed!();
        await tester.pumpAndSettle();
      }
      final option = find.text(value);
      if (option.evaluate().isNotEmpty) {
        await tester.ensureVisible(option.first);
        await tester.pumpAndSettle();
      }
      return row.first;
    }

    Future<void> scrollToCustomValue(WidgetTester tester, String value) async {
      await customRow(tester, value);
      final option = find.text(value);
      await tester.ensureVisible(option.first);
      await tester.pumpAndSettle();
    }

    Future<void> tapCustomValue(WidgetTester tester, String value) async {
      await customRow(tester, value);
      final optionText = find.text(value);
      final optionLine =
          find.ancestor(of: optionText, matching: find.byType(Row)).first;
      final control =
          find.descendant(of: optionLine, matching: find.byType(Switch)).first;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'provider custom params are inherited into the model page and saved',
      (tester) async {
        final provider = providerWithCustomParams();
        final saved = await _pumpAndSave(
          tester,
          model: ModelConfig(
            name: 'test-model',
            modelId: 'test-model',
            typeConfig: {'context': 4096},
          ),
          provider: provider,
          beforeSave: (tester) async {
            // 供应商自定义参数直接显示在本页（继承视图，与推理参数一致）
            await scrollToCustomValue(tester, 'voice_style');
            expect(
                find.byWidgetPredicate(
                    (w) => w is LlmParamSettingRow && w.title == 'voice_style'),
                findsAtLeastNWidgets(1));
            expect(find.text('warm'), findsOneWidget);
            expect(find.text('cool'), findsOneWidget);
            // 供应商来源的选项不可删除（只能取消勾选）
            expect(find.byIcon(Icons.remove_circle), findsNothing);
          },
        );

        expect(saved, isNotNull);
        // 保存后模型携带供应商参数（默认全选 → options = 供应商全部选项）
        expect(saved!.customParams.single.paramName, 'voice_style');
        expect(saved.customParams.single.options, ['warm', 'cool']);
      },
    );

    testWidgets(
        'provider custom param uncheck persists; the unselected '
        'value reappears unchecked on reopen', (tester) async {
      final provider = providerWithCustomParams();
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: provider,
        beforeSave: (tester) async {
          await scrollToCustomValue(tester, 'warm');
          // 默认全选 → 取消勾选 warm
          await tapCustomValue(tester, 'warm');
        },
      );

      expect(saved, isNotNull);
      expect(saved!.customParams.single.options, ['cool']);

      // 重开：warm 重新出现但未勾选（供应商值重新同步）
      await _pumpAndSave(
        tester,
        model: saved,
        provider: provider,
        tapSave: false,
      );
      await scrollToCustomValue(tester, 'warm');
      expect(find.text('warm'), findsOneWidget, reason: '未勾选的供应商值应重新出现');
      expect(find.text('cool'), findsOneWidget);
      final warmLine = find
          .ancestor(of: find.text('warm'), matching: find.byType(Row))
          .first;
      expect(
          tester
              .widget<Switch>(find
                  .descendant(of: warmLine, matching: find.byType(Switch))
                  .first)
              .value,
          isFalse,
          reason: '重开后 warm 应保持未勾选');
    });

    testWidgets(
      'provider custom param with all options unchecked stays unchecked '
      'on reopen',
      (tester) async {
        final provider = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          customParams: [
            CustomParam(
              paramName: 'voice_style',
              type: 'string',
              defaultValue: 'fallback',
              options: ['warm', 'cool'],
            ),
          ],
        );
        final saved = await _pumpAndSave(
          tester,
          model: ModelConfig(
            name: 'test-model',
            modelId: 'test-model',
            typeConfig: {'context': 4096},
          ),
          provider: provider,
          beforeSave: (tester) async {
            await scrollToCustomValue(tester, 'warm');
            await tapCustomValue(tester, 'warm');
            await tapCustomValue(tester, 'cool');
          },
        );

        expect(saved, isNotNull);
        expect(saved!.customParams.single.options, isEmpty);
        expect(saved.customParams.single.optionOrder, ['warm', 'cool']);

        final reopened = await _pumpAndSave(
          tester,
          model: saved,
          provider: provider,
          beforeSave: (tester) async {
            await scrollToCustomValue(tester, 'warm');
            for (final value in ['warm', 'cool']) {
              expect(
                find.text(value),
                findsOneWidget,
                reason: 'unchecked provider candidates must remain visible',
              );
              final optionLine = find
                  .ancestor(of: find.text(value), matching: find.byType(Row))
                  .first;
              expect(
                tester
                    .widget<Switch>(find
                        .descendant(
                            of: optionLine, matching: find.byType(Switch))
                        .first)
                    .value,
                isFalse,
                reason: '$value should remain unchecked after reopening',
              );
            }
          },
        );
        expect(reopened, isNotNull);
        expect(reopened!.customParams.single.options, isEmpty);
        expect(reopened.customParams.single.optionOrder, ['warm', 'cool']);
      },
    );

    testWidgets(
        'opening the page with provider custom params and going back '
        'does not warn', (tester) async {
      // 新模型 + 供应商自定义参数：打开即显示供应商参数不算改动，
      // 返回不应弹「放弃修改」。
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LlmModelConfigPage(
                      model: ModelConfig(
                        name: 'test-model',
                        modelId: 'test-model',
                        typeConfig: {'context': 4096},
                      ),
                      provider: providerWithCustomParams(),
                    ),
                  ),
                ),
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('放弃修改？'), findsNothing, reason: '供应商自定义参数继承显示不应算未保存修改');
      expect(find.text('打开模型配置'), findsOneWidget);
    });

    testWidgets(
        'editing a model: unchecking a custom param chip triggers the '
        'discard dialog on back', (tester) async {
      // 回归：块操作只改内存中的块列表/勾选集合，不同步则未保存比较
      // 看不到任何变化 → 编辑模式下的勾选改动被静默丢弃。
      final model = ModelConfig(
        name: 'test-model',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'voice_style',
            type: 'string',
            options: ['warm', 'cool'],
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
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LlmModelConfigPage(model: model),
                  ),
                ),
                child: const Text('打开模型配置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模型配置'));
      await tester.pumpAndSettle();

      await tapCustomValue(tester, 'warm');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('放弃修改？'), findsOneWidget, reason: '取消勾选自定义参数块应算未保存修改');
    });
  });

  group('LlmModelConfigPage block order (no selection auto-fronting)', () {
    testWidgets('selected effort values keep the provider order on reopen', (
      tester,
    ) async {
      // 供应商值默认全部勾选，取消 medium 后保存 low + high → 重开后块
      // 顺序保持供应商顺序 [low, medium, high]，而不是选中前置。
      final provider = _providerWithEffortOptions(['low', 'medium', 'high']);
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: provider,
        beforeSave: (tester) async {
          await _tapBlock(tester, 'medium');
        },
      );
      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!), ['low', 'high', 'xhigh', 'max']);

      await _pumpAndSave(
        tester,
        model: saved,
        provider: provider,
        tapSave: false,
      );
      await _scrollToReasoning(tester, find.text('reasoning_effort'));
      final lowY = tester.getTopLeft(find.text('Low')).dy;
      final mediumY = tester.getTopLeft(find.text('Medium')).dy;
      final highY = tester.getTopLeft(find.text('High')).dy;
      expect(lowY < mediumY, isTrue, reason: '取消勾选不应改变 low/medium 的行顺序');
      expect(mediumY < highY, isTrue, reason: '取消勾选不应改变 medium/high 的行顺序');
    });

    testWidgets('dragged block order persists across reopen', (tester) async {
      // 供应商值默认全部勾选。用户拖动过的块顺序保存到 optionOrder：
      // 重开后按拖动顺序恢复，而不是退回供应商顺序。
      final provider = _providerWithEffortOptions(['low', 'medium', 'high']);
      final saved = await _pumpAndSave(
        tester,
        model: ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        ),
        provider: provider,
        beforeSave: (tester) async {
          // 长按 low 的专属拖把手向下拖到末尾
          await _scrollToReasoning(tester, find.text('Medium'));
          final lowRow = find
              .ancestor(of: find.text('Low'), matching: find.byType(Row))
              .first;
          final lowHandle = find
              .descendant(of: lowRow, matching: find.byIcon(Icons.drag_handle))
              .first;
          await _longPressDrag(tester, lowHandle, const Offset(0, 500));
        },
      );
      expect(saved, isNotNull);
      expect(_savedEffortOptions(saved!),
          ['medium', 'high', 'xhigh', 'max', 'low']);

      await _pumpAndSave(
        tester,
        model: saved,
        provider: provider,
        tapSave: false,
      );
      await _scrollToReasoning(tester, find.text('reasoning_effort'));
      final mediumY = tester.getTopLeft(find.text('Medium')).dy;
      final highY = tester.getTopLeft(find.text('High')).dy;
      final lowY = tester.getTopLeft(find.text('Low')).dy;
      expect(
        mediumY < highY && highY < lowY,
        isTrue,
        reason: '拖动顺序应跨重启保留（optionOrder）',
      );
    });
  });

  group(
    'LlmModelConfigPage switch-locked effort/toggle and inherited delete lock',
    () {
      /// 卡片（按标题文本定位）内的开关。
      Finder switchInCard(String headerText) => find
          .descendant(
            of: find.byWidgetPredicate(
              (widget) =>
                  widget is LlmParamSettingRow && widget.title == headerText,
            ),
            matching: find.byType(Switch),
          )
          .first;

      ReasoningParam toggleParam() => ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          );

      testWidgets(
          'effort card: switch replaces the delete button and saves '
          'enabled=false', (tester) async {
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low', 'high'],
            ),
          ],
        );
        final saved = await _pumpAndSave(
          tester,
          model: model,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('推理力度'));
            // 删除按钮被开关替换：卡内无删除按钮、有开关且默认开启
            final effortCard = find.ancestor(
              of: find.text('推理力度'),
              matching: find.byType(LlmParamSettingRow),
            );
            expect(
              find.descendant(
                of: effortCard,
                matching: find.byIcon(Icons.remove_circle),
              ),
              findsNothing,
              reason: '推理力度不允许删除，不应有删除按钮',
            );
            final sw = switchInCard('推理力度');
            expect(sw, findsOneWidget);
            expect(tester.widget<Switch>(sw).value, isTrue);
            // 关掉开关 → 保存 enabled=false
            await tester.tap(sw);
            await tester.pump();
          },
        );
        expect(saved, isNotNull);
        expect(
          saved!.reasoningParams.firstWhere((p) => p.isEffortParam).enabled,
          isFalse,
        );
      });

      testWidgets(
          'toggle card: switch replaces the delete button and saves '
          'enabled=false', (tester) async {
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low'],
            ),
          ],
        );
        final saved = await _pumpAndSave(
          tester,
          model: model,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('推理开关'));
            // 删除按钮被开关替换：卡内无删除按钮、有开关且默认开启
            final toggleCard = find.ancestor(
              of: find.text('推理开关'),
              matching: find.byType(LlmParamSettingRow),
            );
            expect(
              find.descendant(
                of: toggleCard,
                matching: find.byIcon(Icons.remove_circle),
              ),
              findsNothing,
              reason: '推理开关不允许删除，不应有删除按钮',
            );
            final sw = switchInCard('推理开关');
            expect(sw, findsOneWidget);
            expect(tester.widget<Switch>(sw).value, isTrue);
            // 关掉开关 → 保存 enabled=false
            await tester.tap(sw);
            await tester.pump();
          },
        );
        expect(saved, isNotNull);
        expect(
          saved!.reasoningParams.firstWhere((p) => p.isReasoningToggle).enabled,
          isFalse,
        );
      });

      testWidgets('reset restores the effort switch to its open state', (
        tester,
      ) async {
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low', 'high'],
            ),
          ],
        );
        final saved = await _pumpAndSave(
          tester,
          model: model,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('推理力度'));
            // 先关掉开关
            final sw = switchInCard('推理力度');
            await tester.tap(sw);
            await tester.pump();
            expect(tester.widget<Switch>(switchInCard('推理力度')).value, isFalse);
            // 点 reset（力度卡头部的刷新图标）→ 开关恢复为开
            final resetIcon = find
                .descendant(
                  of: find.ancestor(
                    of: find.text('推理力度'),
                    matching: find.byType(LlmParamSettingRow),
                  ),
                  matching: find.byIcon(Icons.refresh),
                )
                .first;
            await tester.ensureVisible(resetIcon);
            await tester.pumpAndSettle();
            await tester.tap(resetIcon);
            await tester.pumpAndSettle();
            expect(
              tester.widget<Switch>(switchInCard('推理力度')).value,
              isTrue,
              reason: 'reset 应还原开关到打开时的状态',
            );
          },
        );
        expect(saved, isNotNull);
        expect(
          saved!.reasoningParams.firstWhere((p) => p.isEffortParam).enabled,
          isTrue,
        );
      });

      testWidgets(
          'provider-inherited additional param cannot be deleted; '
          'model-added one can', (tester) async {
        final provider = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'provider_param',
              enabled: true,
              options: ['a', 'b'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'model_param',
              enabled: true,
              options: ['x'],
            ),
          ],
        );
        final saved = await _pumpAndSave(
          tester,
          model: model,
          provider: provider,
          beforeSave: (tester) async {
            // 供应商传递下来的附加参数：无删除按钮
            await _scrollToReasoning(tester, find.text('provider_param'));
            final providerCard = find.ancestor(
              of: find.text('provider_param'),
              matching: find.byType(LlmParamSettingRow),
            );
            expect(
              find.descendant(
                of: providerCard,
                matching: find.byIcon(Icons.remove_circle),
              ),
              findsNothing,
              reason: '供应商传递下来的附加推理参数不可删除',
            );
            // 模型自己的参数：有删除按钮，可删除
            await _scrollToReasoning(tester, find.text('model_param'));
            final modelCard = find.ancestor(
              of: find.text('model_param'),
              matching: find.byType(LlmParamSettingRow),
            );
            final del = find.descendant(
              of: modelCard.first,
              matching: find.byIcon(Icons.remove_circle),
            );
            expect(del, findsAtLeastNWidgets(1), reason: '模型自己添加的附加参数应可删除');
            await tester.ensureVisible(del.first);
            await tester.pumpAndSettle();
            await tester.tap(del.first);
            await tester.pump();
          },
        );
        expect(saved, isNotNull);
        expect(
          saved!.reasoningParams.map((p) => p.paramName).toList(),
          isNot(contains('model_param')),
        );
        expect(
          saved.reasoningParams.map((p) => p.paramName).toList(),
          contains('provider_param'),
        );
      });

      testWidgets(
          'provider-inherited custom param cannot be deleted; '
          'model-added one can', (tester) async {
        final provider = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          customParams: [
            CustomParam(
              paramName: 'voice_style',
              type: 'string',
              options: ['warm', 'cool'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          customParams: [
            CustomParam(paramName: 'my_param', type: 'string', options: ['x']),
          ],
        );
        final saved = await _pumpAndSave(
          tester,
          model: model,
          provider: provider,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('自定义参数'));
            // 供应商传递下来的自定义参数：无删除按钮
            await _scrollToReasoning(
              tester,
              find.byWidgetPredicate(
                (widget) =>
                    widget is LlmParamSettingRow &&
                    widget.title == 'voice_style',
              ),
            );
            final providerCard = find.byWidgetPredicate(
              (widget) =>
                  widget is LlmParamSettingRow && widget.title == 'voice_style',
            );
            expect(
              find.descendant(
                of: providerCard,
                matching: find.byIcon(Icons.remove_circle),
              ),
              findsNothing,
              reason: '供应商传递下来的自定义参数不可删除',
            );
            // 模型自己的参数：有删除按钮，可删除
            final modelCard = find.byWidgetPredicate(
              (widget) =>
                  widget is LlmParamSettingRow && widget.title == 'my_param',
            );
            await _scrollToReasoning(tester, modelCard);
            final del = find.descendant(
              of: modelCard,
              matching: find.byTooltip(
                  AppLocalizations.of(tester.element(modelCard))!
                      .modelParamDelete),
            );
            expect(del, findsOneWidget, reason: '模型自己添加的自定义参数应可删除');
            await tester.ensureVisible(del.first);
            await tester.pumpAndSettle();
            await tester.tap(del);
            await tester.pump();
          },
        );
        expect(saved, isNotNull);
        expect(saved!.customParams.map((p) => p.paramName).toList(), [
          'voice_style',
        ]);
      });

      testWidgets(
          'session-added additional param renamed to a provider name '
          'stays deletable', (tester) async {
        // 本会话「添加推理参数」创建的参数即使改名为供应商同名参数，
        // 仍是模型自己的参数（可删除），不应被误锁。
        final provider = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'provider_param',
              enabled: true,
              options: ['a', 'b'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [toggleParam()],
        );
        await _pumpAndSave(
          tester,
          model: model,
          provider: provider,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('添加推理参数'));
            await tester.tap(find.text('添加推理参数'));
            await tester.pump();
            // 新卡片在最后：参数名输入框是最后一个 TextFormField
            await tester.enterText(
              find.byType(TextFormField).last,
              'provider_param',
            );
            await tester.pump();
            // 供应商卡片无删除按钮；本会话新建的卡片仍有删除按钮
            expect(
              find.byIcon(Icons.remove_circle),
              findsOneWidget,
              reason: '本会话新建的附加参数改名后仍应可删除',
            );
          },
        );
      });

      testWidgets(
          'provider-inherited additional param becomes deletable after '
          'its type is changed', (tester) async {
        // 修改供应商参数的参数定义（类型）后，参数归模型所有 → 可删除。
        final provider = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'provider_param',
              enabled: true,
              options: ['a', 'b'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [toggleParam()],
        );
        await _pumpAndSave(
          tester,
          model: model,
          provider: provider,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('provider_param'));
            final providerCard = find.ancestor(
              of: find.text('provider_param'),
              matching: find.byType(LlmParamSettingRow),
            );
            expect(
              find.descendant(
                of: providerCard,
                matching: find.byIcon(Icons.remove_circle),
              ),
              findsNothing,
              reason: '供应商来源的附加参数初始不可删除',
            );
            // 类型：字符串 → 数字
            await tester.tap(
              find.descendant(of: providerCard, matching: find.text('字符串')),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('数字').last);
            await tester.pumpAndSettle();
            expect(
              find.descendant(
                of: providerCard,
                matching: find.byIcon(Icons.remove_circle),
              ),
              findsOneWidget,
              reason: '修改参数定义后参数归模型所有，应可删除',
            );
          },
        );
      });

      testWidgets(
          'session-added custom param renamed to a provider name stays '
          'deletable', (tester) async {
        // 与附加参数同款：本会话新建的自定义参数改名成供应商同名后
        // 仍应可删除（不被误锁）。
        final provider = ProviderConfigItem(
          providerName: 'Test Provider',
          host: 'https://api.example.com/v1',
          key: 'sk-test',
          customParams: [
            CustomParam(
              paramName: 'voice_style',
              type: 'string',
              options: ['warm', 'cool'],
            ),
          ],
        );
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
        );
        await _pumpAndSave(
          tester,
          model: model,
          provider: provider,
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('自定义参数'));
            await tester.tap(find.text('添加参数'));
            await tester.pump();
            // 新参数插入到列表头部：其参数名输入框是第一个 TextFormField
            await tester.enterText(
              find.byType(TextFormField).first,
              'voice_style',
            );
            await tester.pump();
            // 供应商卡片无删除按钮；本会话新建的卡片仍有删除按钮
            expect(
              find.byIcon(Icons.remove_circle),
              findsOneWidget,
              reason: '本会话新建的自定义参数改名后仍应可删除',
            );
          },
        );
      });

      testWidgets(
          'toggling the effort switch does not relabel the param as '
          'model-defined', (tester) async {
        // enabled 是模型偏好（默认启用标记），不是参数定义的一部分：
        // 关闭供应商参数的开关不应把来源标签从「当前：供应商」改成
        // 「当前：模型自定义」。
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low', 'high'],
            ),
          ],
        );
        await _pumpAndSave(
          tester,
          model: model,
          provider: _providerWithEffortOptions(['low', 'high']),
          beforeSave: (tester) async {
            await _scrollToReasoning(tester, find.text('推理力度'));
            final effortCard = find.ancestor(
              of: find.text('推理力度'),
              matching: find.byType(LlmParamSettingRow),
            );
            expect(tester.widget<LlmParamSettingRow>(effortCard.first).subtitle,
                contains('供应商'));
            // 关掉开关
            await tester.tap(switchInCard('推理力度'));
            await tester.pump();
            expect(tester.widget<LlmParamSettingRow>(effortCard.first).subtitle,
                contains('供应商'),
                reason: '关闭开关不应把供应商参数标签改成模型自定义');
          },
        );
      });

      testWidgets('toggling the switch triggers the discard dialog on back', (
        tester,
      ) async {
        // 开关改变 enabled 是未保存修改：返回时应弹「放弃修改」。
        final model = ModelConfig(
          name: 'test-model',
          modelId: 'test-model',
          typeConfig: {'context': 4096},
          reasoningParams: [
            toggleParam(),
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low', 'high'],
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
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LlmModelConfigPage(model: model),
                    ),
                  ),
                  child: const Text('打开模型配置'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开模型配置'));
        await tester.pumpAndSettle();

        await _scrollToReasoning(tester, find.text('推理力度'));
        await tester.tap(switchInCard('推理力度'));
        await tester.pump();

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(
          find.text('放弃修改？'),
          findsOneWidget,
          reason: '开关切换（enabled 变化）应算未保存修改',
        );
      });
    },
  );
}

// The current editor contains nested non-scrolling reorderable lists. Resolve
// duplicate text matchers to one target before asking the page list to reveal it.
Future<void> _scrollMid(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

Future<void> _selectAdditionalParamTypeMid(
    WidgetTester tester, String name, String typeLabel) async {
  await _scrollMid(tester, find.text(name));
  final card = find
      .ancestor(
          of: find.text(name).first, matching: find.byType(LlmParamSettingRow))
      .first;
  final dropdown = find
      .descendant(of: card, matching: find.byType(DropdownButton<String>))
      .first;
  await tester.tap(dropdown);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.tap(find.text(typeLabel).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

Future<void> _addAdditionalParamOptionMid(
    WidgetTester tester, String name, String value) async {
  await _scrollMid(tester, find.text(name));
  final card = find
      .ancestor(
          of: find.text(name).first, matching: find.byType(LlmParamSettingRow))
      .first;
  final addButton = find
      .descendant(
          of: card,
          matching: find.text(
              AppLocalizations.of(tester.element(card))!.reasoningAddValue))
      .first;
  await tester.ensureVisible(addButton);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.tap(addButton);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  final field = find.byType(TextField).last;
  await tester.enterText(field, value);
  await tester.pump();
  final l10n = AppLocalizations.of(tester.element(card))!;
  await tester.tap(find.text(l10n.batchDlgConfirm));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}
