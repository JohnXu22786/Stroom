import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/pages/ocr_model_config_page.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

/// Pumps a host screen with a button that pushes [OcrModelConfigPage] and
/// delivers the popped [ModelConfig] result via [onSaved] (mirrors the real
/// navigation flow used by provider_config_detail_page.dart). The host is
/// pumped in "config open" state, i.e. the config page is shown.
Future<void> _pumpConfigPage(
  WidgetTester tester, {
  ModelConfig? model,
  void Function(ModelConfig?)? onSaved,
}) async {
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        navigatorKey: navigatorKey,
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            child ?? const SizedBox.shrink(),
            NotificationFlowOverlay(navigatorKey: navigatorKey),
          ],
        ),
        home: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () async {
                final result = await Navigator.push<ModelConfig>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => OcrModelConfigPage(model: model),
                  ),
                );
                onSaved?.call(result);
              },
              child: const Text('打开配置'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开配置'));
  await tester.pumpAndSettle();
}

/// Scrolls the config page until [finder] is visible.
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Finder _customParamDefaultValueField() {
  final field = find.ancestor(
    of: find.text('默认参数值'),
    matching: find.byType(TextFormField),
  );
  return find.descendant(of: field, matching: find.byType(TextField));
}

/// Enters text into the [index]-th TextField of the page (0 = 模型名称,
/// 1 = 模型 ID, then max tokens / min pixels / max pixels).
Future<void> _enterField(WidgetTester tester, int index, String text) async {
  await tester.enterText(find.byType(TextField).at(index), text);
  await tester.pump();
}

Future<void> _enterMaxTokens(WidgetTester tester, String text) async {
  final hint = find.byWidgetPredicate(
    (widget) => widget is ConstrainedInputHint && widget.data == '可选，例如 4096',
  );
  final field = find.ancestor(of: hint, matching: find.byType(TextField));
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> _simulateSystemBack(WidgetTester tester) async {
  // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  group('OcrModelConfigPage legacy instruction preservation', () {
    testWidgets(
      'retains legacy instruction when modern instruction list is empty',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          typeConfig: {
            'userInstructions': <String>[],
            'userInstruction': 'Keep this legacy OCR instruction',
          },
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved!.typeConfig['userInstructions'], isEmpty);
        expect(
          saved!.typeConfig['userInstruction'],
          'Keep this legacy OCR instruction',
        );
      },
    );

    testWidgets(
      'retains populated modern instructions and the legacy key',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          typeConfig: {
            'userInstructions': <String>['Current OCR instruction'],
            'userInstruction': 'Keep this legacy OCR instruction',
          },
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(
          saved!.typeConfig['userInstructions'],
          ['Current OCR instruction'],
        );
        expect(
          saved!.typeConfig['userInstruction'],
          'Keep this legacy OCR instruction',
        );
      },
    );
  });

  group('OcrModelConfigPage built-in OpenAI-compatible params', () {
    testWidgets(
      'repairs an enabled temperature value outside the slider range',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          typeConfig: {'enableTemperature': true, 'temperature': 3.0},
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);

        await _scrollTo(tester, find.text('温度'));
        expect(
          find.text(
            '已保存的温度值超出 0–2 范围。请调整滑块，或在保存前关闭此选项。',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('保存'));
        await tester.pump();
        expect(
          find.text('保存前请调整所有超出范围的采样参数滑块，或关闭相应选项。'),
          findsOneWidget,
        );
        final slider = find.byType(Slider).first;
        expect(tester.widget<Slider>(slider).value, 2.0);
        await tester.drag(slider, const Offset(-60, 0));
        await tester.pumpAndSettle();
        final repairedValue = tester.widget<Slider>(slider).value;
        expect(repairedValue, inInclusiveRange(0.0, 2.0));
        expect(repairedValue, lessThan(2.0));

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved!.typeConfig['temperature'], repairedValue);
      },
    );

    testWidgets(
      'repairs an enabled top-P value outside the slider range',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          typeConfig: {'enableTopP': true, 'topP': -0.5},
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);

        await _scrollTo(tester, find.text('Top P'));
        expect(
          find.text(
            '已保存的 top-P 值超出 0–1 范围。请调整滑块，或在保存前关闭此选项。',
          ),
          findsOneWidget,
        );
        final slider = find.byType(Slider).last;
        expect(tester.widget<Slider>(slider).value, 0.0);
        await tester.drag(slider, const Offset(60, 0));
        await tester.pumpAndSettle();
        final repairedValue = tester.widget<Slider>(slider).value;
        expect(repairedValue, inInclusiveRange(0.0, 1.0));
        expect(repairedValue, greaterThan(0.0));

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved!.typeConfig['topP'], repairedValue);
      },
    );

    testWidgets(
      'repairs a nonnumeric stored sampling value without crashing',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          typeConfig: {'enableTemperature': true, 'temperature': 'legacy'},
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);

        await _scrollTo(tester, find.text('温度'));
        final slider = find.byType(Slider).first;
        expect(tester.widget<Slider>(slider).value, 0.0);
        await tester.drag(slider, const Offset(60, 0));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Slider>(slider).value,
          inInclusiveRange(0.0, 2.0),
        );

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved!.typeConfig['temperature'], isA<double>());
      },
    );

    testWidgets(
      'system Back prompts after a text edit and cancel keeps the edit',
      (tester) async {
        final model = ModelConfig(
          name: 'Original OCR model',
          modelId: 'qwen-vl-ocr',
        );
        await _pumpConfigPage(tester, model: model);

        await _enterField(tester, 0, 'Edited OCR model');
        await _simulateSystemBack(tester);

        expect(find.text('放弃修改？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        expect(find.text('放弃修改？'), findsNothing);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          'Edited OCR model',
        );
      },
    );
    testWidgets(
        'renders 3 universal params; instruction section and '
        'removed params absent', (tester) async {
      await _pumpConfigPage(tester);

      // Instructions are generic now — configured on the OCR page, not
      // per model, so no instruction section here.
      expect(find.text('用户指令'), findsNothing);
      expect(find.text('添加指令'), findsNothing);

      await _scrollTo(tester, find.text('温度'));
      expect(find.text('温度'), findsOneWidget);
      await _scrollTo(tester, find.text('Top P'));
      expect(find.text('Top P'), findsOneWidget);
      await _scrollTo(tester, find.text('最大 Token 数'));
      expect(find.text('最大 Token 数'), findsOneWidget);

      // Params verified non-universal for OCR models are not built in.
      expect(find.text('图片细节级别 (Detail)'), findsNothing);
      expect(find.text('随机种子 (Seed)'), findsNothing);
      expect(find.text('输出格式 (Response Format)'), findsNothing);
      expect(find.text('最小像素 (min_pixels)'), findsNothing);
      expect(find.text('频率惩罚 (Frequency Penalty)'), findsNothing);
    });

    testWidgets('saving without instructions excludes userInstructions key', (
      tester,
    ) async {
      ModelConfig? saved;
      await _pumpConfigPage(tester, onSaved: (m) => saved = m);

      await _enterField(tester, 1, 'gpt-4o');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.typeConfig.containsKey('userInstructions'), isFalse);
      expect(saved!.typeConfig.containsKey('userInstruction'), isFalse);
    });

    testWidgets(
      'saving an existing model preserves legacy instruction keys until '
      'the generic-store migration consumes them',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          typeConfig: {
            'userInstructions': [
              {'name': '发票', 'content': '提取发票号码和金额'},
            ],
          },
        );
        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);

        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        // The legacy keys survive the save — the OCR page migration may not
        // have run yet, and dropping them here would lose the instructions.
        expect(saved, isNotNull);
        expect(saved!.typeConfig['userInstructions'], [
          {'name': '发票', 'content': '提取发票号码和金额'},
        ]);
      },
    );
  });

  group('OcrModelConfigPage unsaved custom params', () {
    testWidgets(
      'system Back prompts when only a new blank-name param type changes',
      (tester) async {
        await _pumpConfigPage(tester);

        await _scrollTo(tester, find.text('添加参数'));
        await tester.tap(find.text('添加参数'));
        await tester.pumpAndSettle();

        final typeDropdown = find.byType(DropdownButton<String>);
        await _scrollTo(tester, typeDropdown);
        await tester.tap(typeDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('数字').last);
        await tester.pumpAndSettle();

        expect(
          tester.widget<DropdownButton<String>>(typeDropdown).value,
          'number',
        );
        await _simulateSystemBack(tester);

        expect(find.text('放弃修改？'), findsOneWidget);
      },
    );

    testWidgets(
      'system Back prompts when a blank-name param default is edited and '
      'cancel keeps the edit',
      (tester) async {
        await _pumpConfigPage(tester);

        await _scrollTo(tester, find.text('添加参数'));
        await tester.tap(find.text('添加参数'));
        await tester.pumpAndSettle();

        final defaultField = _customParamDefaultValueField();
        await _scrollTo(tester, defaultField);
        await tester.enterText(defaultField, 'edited default');
        await tester.pump();

        await _simulateSystemBack(tester);

        expect(find.text('放弃修改？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        expect(find.text('放弃修改？'), findsNothing);
        expect(
          tester.widget<TextField>(defaultField).controller!.text,
          'edited default',
        );
      },
    );
  });

  group('OcrModelConfigPage custom parameter validation', () {
    testWidgets(
      'rejects saving a nonempty parameter with an unsupported stored type',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          customParams: [
            CustomParam(
              paramName: 'legacy',
              type: 'legacy_blob',
              defaultValue: 'preserve me',
              options: [''],
            ),
          ],
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);

        await _enterField(tester, 0, 'Edited OCR模型');
        final typeDropdown = find.byType(DropdownButton<String>);
        await _scrollTo(tester, typeDropdown);
        expect(
          tester.widget<DropdownButton<String>>(typeDropdown).value,
          'legacy_blob',
        );
        expect(find.text('不支持的类型：legacy_blob'), findsOneWidget);

        await tester.tap(find.text('保存'));
        await tester.pump(const Duration(milliseconds: 500));

        expect(saved, isNull);
        expect(
          find.byKey(const ValueKey('island-feedback-surface')),
          findsOneWidget,
        );
        expect(
          find.text(
            '参数“legacy”使用了不支持的类型“legacy_blob”，请替换为支持的类型或删除该参数后再保存。',
          ),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets('replacing an unsupported type saves a supported string type',
        (tester) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'legacy',
            type: 'legacy_blob',
            defaultValue: 'preserve me',
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      final typeDropdown = find.byType(DropdownButton<String>);
      await _scrollTo(tester, typeDropdown);
      await tester.tap(typeDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('字符串').last);
      await tester.pumpAndSettle();

      expect(
        tester.widget<DropdownButton<String>>(typeDropdown).value,
        'string',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.customParams.single.type, 'string');
      expect(saved!.customParams.single.defaultValue, 'preserve me');
    });

    testWidgets(
      'removing an unsupported parameter allows the model to save',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          customParams: [
            CustomParam(
              paramName: 'legacy',
              type: 'legacy_blob',
              defaultValue: 'preserve me',
            ),
          ],
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
        final deleteButton = find.byIcon(Icons.delete);
        await _scrollTo(tester, deleteButton);
        await tester.tap(deleteButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.customParams, isEmpty);
      },
    );

    testWidgets('switching to JSON displays its default value', (tester) async {
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'metadata',
            type: 'number',
            defaultValue: '{"fallback":true}',
            options: ['1'],
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model);
      final typeDropdown = find.byType(DropdownButton<String>);
      await _scrollTo(tester, typeDropdown);
      await tester.tap(typeDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('JSON').last);
      await tester.pumpAndSettle();

      final valueField = _customParamDefaultValueField();
      expect(
        tester.widget<TextField>(valueField).controller!.text,
        '{"fallback":true}',
      );
    });

    testWidgets(
      'edits and reopens the effective option while preserving fallback and options',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          customParams: [
            CustomParam(
              paramName: 'scale',
              type: 'number',
              defaultValue: '0.5',
              options: ['1.0', '2.0'],
            ),
          ],
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
        final valueField = _customParamDefaultValueField();
        await _scrollTo(tester, valueField);
        expect(tester.widget<TextField>(valueField).controller!.text, '1.0');

        await tester.tap(find.byIcon(Icons.fullscreen));
        await tester.pumpAndSettle();
        final editorField = find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        );
        await tester.enterText(editorField, '1.25');
        await tester.tap(find.byIcon(Icons.check));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(valueField).controller!.text, '1.25');

        await tester.enterText(valueField, '1.5');
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.customParams.single.defaultValue, '0.5');
        expect(saved!.customParams.single.options, ['1.5', '2.0']);

        await _pumpConfigPage(tester, model: saved);
        final reopenedValueField = _customParamDefaultValueField();
        await _scrollTo(tester, reopenedValueField);
        expect(
          tester.widget<TextField>(reopenedValueField).controller!.text,
          '1.5',
        );
      },
    );

    for (final reservedName in [
      'model',
      'messages',
      'temperature',
      'top_p',
      'max_tokens',
    ]) {
      testWidgets('rejects reserved name $reservedName', (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          customParams: [CustomParam(paramName: reservedName)],
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved, isNull, reason: 'Should reject $reservedName');
        expect(find.text('不能使用保留的 OCR 参数名：$reservedName'), findsOneWidget);
      });
    }

    testWidgets('saves a valid custom parameter name', (tester) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [CustomParam(paramName: 'scale', defaultValue: '1')],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.customParams.single.paramName, 'scale');
    });

    testWidgets('rejects an empty effective option despite a nonempty fallback',
        (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'scale',
            type: 'number',
            defaultValue: '0.5',
            options: [''],
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.text('自定义参数的参数名和默认值不能为空。'), findsOneWidget);
    });

    testWidgets('saves a whitespace-only effective string option', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'label',
            type: 'string',
            defaultValue: 'fallback',
            options: ['   '],
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.customParams.single.options, ['   ']);
    });

    testWidgets('rejects a whitespace-only optionless string fallback', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'label',
            type: 'string',
            defaultValue: '   ',
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.text('自定义参数的参数名和默认值不能为空。'), findsOneWidget);
    });

    testWidgets('rejects stream=true when saving', (tester) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'stream',
            type: 'boolean',
            defaultValue: 'true',
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(
        find.text('不能使用保留的 OCR 参数名：stream=true'),
        findsOneWidget,
      );
    });

    testWidgets('saves stream=false when saving', (tester) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'stream',
            type: 'boolean',
            defaultValue: 'false',
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.customParams.single.defaultValue, 'false');
    });

    testWidgets(
      'implicit-true boolean param does not block saving unrelated edits',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          customParams: [CustomParam(paramName: 'enabled', type: 'boolean')],
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
        await _enterField(tester, 0, 'Edited OCR模型');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.name, 'Edited OCR模型');
        expect(saved!.customParams.single.paramName, 'enabled');
        expect(saved!.customParams.single.type, 'boolean');
        expect(saved!.customParams.single.defaultValue, '');
        expect(saved!.customParams.single.options, isEmpty);
      },
    );

    testWidgets('rejects an invalid numeric default when saving', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(paramName: 'scale', type: 'number', defaultValue: 'abc'),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.text('参数“scale”的默认参数值必须是有限数字：abc'), findsOneWidget);
    });

    testWidgets('rejects an invalid boolean default when saving', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'enabled',
            type: 'boolean',
            defaultValue: 'yes',
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.text('参数“enabled”的值必须是 true 或 false：yes'), findsOneWidget);
    });

    testWidgets(
      'saves valid number and boolean options despite invalid fallbacks',
      (tester) async {
        ModelConfig? saved;
        final model = ModelConfig(
          name: 'OCR模型',
          modelId: 'qwen-vl-ocr',
          customParams: [
            CustomParam(
              paramName: 'scale',
              type: 'number',
              defaultValue: 'abc',
              options: ['1.25'],
            ),
            CustomParam(
              paramName: 'enabled',
              type: 'boolean',
              defaultValue: 'yes',
              options: ['TRUE'],
            ),
          ],
        );

        await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.customParams.map((param) => param.options.first), [
          '1.25',
          'TRUE',
        ]);
      },
    );

    testWidgets('saves valid number and boolean options without fallbacks', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'scale',
            type: 'number',
            defaultValue: '',
            options: ['1.25'],
          ),
          CustomParam(
            paramName: 'enabled',
            type: 'boolean',
            defaultValue: '',
            options: ['TRUE'],
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.customParams.map((param) => param.options.first), [
        '1.25',
        'TRUE',
      ]);
    });

    testWidgets('rejects an invalid numeric option when saving', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'scale',
            type: 'number',
            defaultValue: '1.25',
            options: ['abc'],
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.text('参数“scale”的默认参数值必须是有限数字：abc'), findsOneWidget);
    });

    testWidgets('rejects an invalid boolean option when saving', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(
            paramName: 'enabled',
            type: 'boolean',
            defaultValue: 'true',
            options: ['yes'],
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.text('参数“enabled”的值必须是 true 或 false：yes'), findsOneWidget);
    });

    testWidgets('saves valid numeric, boolean, and JSON defaults', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        customParams: [
          CustomParam(paramName: 'scale', type: 'number', defaultValue: '1.25'),
          CustomParam(
            paramName: 'enabled',
            type: 'boolean',
            defaultValue: 'FALSE',
          ),
          CustomParam(
            paramName: 'metadata',
            type: 'json',
            defaultValue: '{"source":"test"}',
          ),
        ],
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.customParams.map((param) => param.defaultValue), [
        '1.25',
        'FALSE',
        '{"source":"test"}',
      ]);
    });
  });

  group('OcrModelConfigPage max token validation', () {
    testWidgets('disabled invalid max tokens do not block saving other edits', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        typeConfig: {'enableMaxTokens': true, 'maxTokens': 1024},
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await _enterField(tester, 0, 'Edited OCR model');
      await _scrollTo(tester, find.text('最大 Token 数'));
      await _enterMaxTokens(tester, 'not an integer');
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.name, 'Edited OCR model');
      expect(saved!.typeConfig['enableMaxTokens'], isFalse);
      expect(saved!.typeConfig.containsKey('maxTokens'), isFalse);
    });

    testWidgets('enabled invalid max tokens still block saving', (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        typeConfig: {'enableMaxTokens': true, 'maxTokens': 1024},
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      await _scrollTo(tester, find.text('最大 Token 数'));
      await _enterMaxTokens(tester, 'not an integer');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
      expect(find.text('最大输出 Token 数必须为正整数。'), findsOneWidget);
    });
  });

  group('OcrModelConfigPage request size budget display', () {
    for (final testCase in [
      (bytes: 1153434, text: '1.1000003814697265625'),
      (bytes: 1572864, text: '1.5'),
    ]) {
      testWidgets(
        'reopening and editing ${testCase.text} MiB preserves the byte budget',
        (tester) async {
          ModelConfig? saved;
          final model = ModelConfig(
            name: 'OCR模型',
            modelId: 'qwen-vl-ocr',
            typeConfig: {'requestSizeBudgetBytes': testCase.bytes},
          );

          await _pumpConfigPage(
            tester,
            model: model,
            onSaved: (m) => saved = m,
          );
          final budgetField = find.byKey(
            const Key('ocr_model_request_size_budget_mib'),
          );
          final nameField = find.byWidgetPredicate(
            (widget) =>
                widget is TextField && widget.controller?.text == model.name,
          );
          await tester.enterText(nameField, 'Edited OCR model');
          await tester.pump();
          await _scrollTo(tester, budgetField);
          expect(
            tester.widget<TextField>(budgetField).controller!.text,
            testCase.text,
          );
          await tester.tap(find.text('保存'));
          await tester.pumpAndSettle();

          expect(saved, isNotNull);
          expect(
            saved!.typeConfig['requestSizeBudgetBytes'],
            testCase.bytes,
          );
        },
      );
    }

    testWidgets(
        'negative stored bytes remain invalid instead of becoming a positive override',
        (
      tester,
    ) async {
      ModelConfig? saved;
      final model = ModelConfig(
        name: 'OCR模型',
        modelId: 'qwen-vl-ocr',
        typeConfig: {'requestSizeBudgetBytes': -1},
      );

      await _pumpConfigPage(tester, model: model, onSaved: (m) => saved = m);
      final budgetField = find.byKey(
        const Key('ocr_model_request_size_budget_mib'),
      );
      final nameField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.controller?.text == model.name,
      );
      await tester.enterText(nameField, 'Edited OCR model');
      await tester.pump();
      await _scrollTo(tester, budgetField);
      expect(
        tester.widget<TextField>(budgetField).controller!.text,
        '-0.00000095367431640625',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(saved, isNull);
    });
  });
}
