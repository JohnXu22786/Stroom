import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/built_in_assistants.dart';
import 'package:stroom/pages/settings_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/theme_provider.dart';
import 'package:stroom/providers/update_provider.dart';
import 'package:stroom/services/llm_credential_store.dart';

/// 预设一个含两个供应商三个模型的 LLM 配置。
String _llmEntriesJson() => jsonEncode([
      {
        'id': 'builtin_llm',
        'type': 'llm',
        'name': 'LLM供应商',
        'configs': [
          {
            'providerName': 'OpenAI',
            'host': 'https://api.openai.com/v1',
            'key': 'sk-test',
            'endpointType': 'openai',
            'models': [
              {'name': 'GPT-4o', 'modelId': 'gpt-4o'},
              {'name': 'GPT-4o Mini', 'modelId': 'gpt-4o-mini'},
            ],
          },
          {
            'providerName': 'Anthropic',
            'host': 'https://api.anthropic.com/v1',
            'key': 'sk-ant-test',
            'endpointType': 'anthropic',
            'models': [
              {'name': 'Claude 3', 'modelId': 'claude-3-opus'},
            ],
          },
        ],
      },
    ]);

String _duplicateModelNamesLlmEntriesJson() => jsonEncode([
      {
        'id': 'builtin_llm',
        'type': 'llm',
        'name': 'LLM供应商',
        'configs': [
          {
            'providerName': 'OpenAI',
            'host': 'https://api.openai.com/v1',
            'key': 'sk-test',
            'endpointType': 'openai',
            'models': [
              {'name': 'Shared', 'modelId': 'model-a'},
              {'name': 'Shared', 'modelId': 'model-b'},
            ],
          },
        ],
      },
    ]);

/// 在面板（BottomSheet）内部查找 [text]。
Finder _inSheet(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

ProviderEntriesNotifier? _providerEntriesNotifier;
bool _providerEntriesLoadFinished = false;

Widget _buildSettingsTestApp() {
  return ProviderScope(
    overrides: [
      themeProvider.overrideWith((ref) => ThemeNotifier()),
      providerEntriesProvider.overrideWith((ref) {
        final notifier = ProviderEntriesNotifier(
          credentialStore: _TestLlmCredentialStore(),
        );
        _providerEntriesNotifier = notifier;
        _providerEntriesLoadFinished = false;
        notifier.load().whenComplete(() => _providerEntriesLoadFinished = true);
        return notifier;
      }),
      updateProvider.overrideWith((ref) => UpdateNotifier()),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SettingsPage(),
    ),
  );
}

class _TestLlmCredentialStore implements LlmCredentialStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String reference) async => _values[reference];

  @override
  Future<void> write(String reference, String secret) async {
    _values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    _values.remove(reference);
  }
}

Future<void> _pumpSettingsTestApp(WidgetTester tester) async {
  await tester.pumpWidget(_buildSettingsTestApp());
  for (var attempt = 0;
      attempt < 1000 && !_providerEntriesLoadFinished;
      attempt++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(_providerEntriesLoadFinished, isTrue);
  expect(_providerEntriesNotifier?.state.isLoaded, isTrue);
  await tester.pumpAndSettle();
}

void _setLargeView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _openTitlePanel(WidgetTester tester) async {
  final tile = find.text('标题生成助手').first;
  await tester.scrollUntilVisible(
    tile,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<String?> _prefsValue(String key) async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(key);
}

/// 轮询等待 prefs 满足 [cond]（异步 _persist 完成后断言）。
Future<void> _waitForPrefs(bool Function(SharedPreferences prefs) cond) async {
  final prefs = await SharedPreferences.getInstance();
  for (var i = 0; i < 100 && !cond(prefs); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('SettingsPage 系统助手配置面板', () {
    testWidgets('点击标题生成助手打开配置面板（模型 / 提示词 / 重置按钮）', (tester) async {
      _setLargeView(tester);
      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntriesJson(),
      });

      await _pumpSettingsTestApp(tester);
      await _openTitlePanel(tester);

      // 面板元素：使用的模型、提示词、重置为默认提示词、保存
      expect(_inSheet('使用的模型'), findsOneWidget);
      expect(_inSheet('提示词'), findsOneWidget);
      expect(_inSheet('重置为默认提示词'), findsOneWidget);
      expect(_inSheet('保存'), findsOneWidget);
      // 未配置模型 → 面板内显示跟随对话页当前模型
      expect(_inSheet('跟随对话页当前模型'), findsOneWidget);
      // 默认状态提示使用默认提示词（重置按钮禁用）
      expect(_inSheet('当前使用默认提示词'), findsOneWidget);
      final resetBtn = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '重置为默认提示词'),
      );
      expect(resetBtn.onPressed, isNull, reason: '默认提示词状态下重置按钮应禁用');
    });

    testWidgets('编辑提示词并保存 → 持久化为自定义提示词', (tester) async {
      _setLargeView(tester);
      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntriesJson(),
      });

      await _pumpSettingsTestApp(tester);
      await _openTitlePanel(tester);

      await tester.enterText(find.byType(TextField), '我的标题提示词');
      await tester.pump();
      // 编辑后进入自定义状态
      expect(_inSheet('当前使用自定义提示词'), findsOneWidget);
      final resetBtn = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '重置为默认提示词'),
      );
      expect(resetBtn.onPressed, isNotNull);

      // 清空输入 → 视为回到默认提示词（保存时 prompt=null）
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(_inSheet('当前使用默认提示词'), findsOneWidget);

      // 重新输入并保存
      await tester.enterText(find.byType(TextField), '我的标题提示词');
      await tester.pump();
      await tester.tap(_inSheet('保存'));
      await tester.pumpAndSettle();
      await _waitForPrefs(
        (prefs) => prefs.getString('system_title_prompt') == '我的标题提示词',
      );
      expect(await _prefsValue('system_title_prompt'), '我的标题提示词');
    });

    testWidgets('重置默认带二次确认：取消保留自定义，确认后恢复默认并保存', (tester) async {
      _setLargeView(tester);
      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntriesJson(),
        'system_title_prompt': '自定义提示词A',
      });

      await _pumpSettingsTestApp(tester);
      await _openTitlePanel(tester);

      // 预置自定义提示词 → 面板显示它且重置按钮可用
      expect(_inSheet('自定义提示词A'), findsOneWidget);
      expect(_inSheet('当前使用自定义提示词'), findsOneWidget);

      // 第一次重置：取消 → 草稿不变
      await tester.tap(_inSheet('重置为默认提示词'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AlertDialog, '重置为默认提示词'), findsOneWidget);
      // 对话框内的「取消」（面板底部也有取消按钮，需按对话框内查找）
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('取消'),
        ),
      );
      await tester.pumpAndSettle();
      expect(_inSheet('自定义提示词A'), findsOneWidget, reason: '取消后自定义提示词不应被重置');

      // 第二次重置：确认 → 恢复为内置默认提示词
      await tester.tap(_inSheet('重置为默认提示词'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('重置'),
        ),
      );
      await tester.pumpAndSettle();
      final defaultPrompt = localizedBuiltInSystemAssistantById(
        kBuiltInTitleAssistantId,
        AppLocalizations.of(tester.element(find.byType(SettingsPage)))!,
      )!
          .prompt;
      expect(_inSheet('当前使用默认提示词'), findsOneWidget);
      expect(
        find.text(defaultPrompt),
        findsOneWidget,
        reason: '重置后文本框应显示内置默认提示词',
      );

      // 保存 → 自定义提示词清除（prompt key 移除）
      await tester.tap(_inSheet('保存'));
      await tester.pumpAndSettle();
      await _waitForPrefs(
        (prefs) => prefs.getString('system_title_prompt') == null,
      );
      expect(await _prefsValue('system_title_prompt'), isNull);
    });

    testWidgets('选择模型（对话页显示格式）→ 保存持久化绝对身份，tile 副标题同格式显示', (tester) async {
      _setLargeView(tester);
      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntriesJson(),
      });

      await _pumpSettingsTestApp(tester);
      // 滚动到 tile 可见后：未配置时副标题为跟随提示
      final tile = find.text('标题生成助手').first;
      await tester.scrollUntilVisible(
        tile,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, '标题生成助手'),
          matching: find.text('跟随对话页当前模型'),
        ),
        findsOneWidget,
      );

      await tester.tap(tile);
      await tester.pumpAndSettle();
      // 打开模型选择（点击面板内的模型行）
      await tester.tap(_inSheet('跟随对话页当前模型'));
      await tester.pumpAndSettle();
      // 模型名显示格式与对话页一致："模型名 | 供应商名"
      expect(find.text('GPT-4o | OpenAI'), findsOneWidget);
      expect(find.text('GPT-4o Mini | OpenAI'), findsOneWidget);
      expect(find.text('Claude 3 | Anthropic'), findsOneWidget);

      await tester.tap(find.text('GPT-4o | OpenAI'));
      await tester.pumpAndSettle();
      // 面板返回并显示所选模型
      expect(_inSheet('GPT-4o | OpenAI'), findsOneWidget);

      await tester.tap(_inSheet('保存'));
      await tester.pumpAndSettle();
      await _waitForPrefs(
        (prefs) => prefs.getString('system_title_model_id') == 'gpt-4o',
      );
      expect(await _prefsValue('system_title_model_id'), 'gpt-4o');
      expect(await _prefsValue('system_title_model_provider'), 'OpenAI');
      expect(await _prefsValue('system_title_model_name'), 'GPT-4o | OpenAI');
      // tile 副标题显示所选模型（对话页同款格式）
      await tester.pumpAndSettle();
      expect(find.text('GPT-4o | OpenAI'), findsOneWidget);
    });

    testWidgets('同名模型选择后按稳定身份保存且只高亮所选项', (tester) async {
      _setLargeView(tester);
      SharedPreferences.setMockInitialValues({
        'provider_entries': _duplicateModelNamesLlmEntriesJson(),
        'system_title_model_id': 'missing-model',
        'system_title_model_provider': 'OpenAI',
        'system_title_model_name': 'Shared | OpenAI',
      });

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      await _openTitlePanel(tester);
      await tester.tap(_inSheet('Shared | OpenAI'));
      await tester.pumpAndSettle();

      final pickerRows = find.descendant(
        of: find.byType(BottomSheet).last,
        matching: find.widgetWithText(ListTile, 'Shared | OpenAI'),
      );
      expect(pickerRows, findsNWidgets(2));
      final firstRow = tester.widget<ListTile>(pickerRows.first);
      final secondRow = tester.widget<ListTile>(pickerRows.last);
      expect(firstRow.trailing, isNull);
      expect(secondRow.trailing, isNull);

      await tester.tap(pickerRows.last);
      await tester.pumpAndSettle();
      await tester.tap(_inSheet('Shared | OpenAI'));
      await tester.pumpAndSettle();

      final selectedRows = find.descendant(
        of: find.byType(BottomSheet).last,
        matching: find.widgetWithText(ListTile, 'Shared | OpenAI'),
      );
      expect(selectedRows, findsNWidgets(2));
      final firstSelectedRow = tester.widget<ListTile>(selectedRows.first);
      final secondSelectedRow = tester.widget<ListTile>(selectedRows.last);
      expect(firstSelectedRow.trailing, isNull);
      expect((secondSelectedRow.trailing! as Icon).icon, Icons.check);

      await tester.tap(selectedRows.last);
      await tester.pumpAndSettle();
      await tester.tap(_inSheet('保存'));
      await tester.pumpAndSettle();
      await _waitForPrefs(
          (prefs) => prefs.getString('system_title_model_id') == 'model-b');
      expect(await _prefsValue('system_title_model_id'), 'model-b');
      expect(await _prefsValue('system_title_model_provider'), 'OpenAI');
    });

    testWidgets('旧配置仅在显示名唯一时预选模型', (tester) async {
      _setLargeView(tester);
      SharedPreferences.setMockInitialValues({
        'provider_entries': _duplicateModelNamesLlmEntriesJson(),
        'system_title_model_name': 'Shared | OpenAI',
      });

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      await _openTitlePanel(tester);
      await tester.tap(_inSheet('Shared | OpenAI'));
      await tester.pumpAndSettle();

      final pickerRows = find.descendant(
        of: find.byType(BottomSheet).last,
        matching: find.widgetWithText(ListTile, 'Shared | OpenAI'),
      );
      expect(pickerRows, findsNWidgets(2));
      expect(tester.widget<ListTile>(pickerRows.first).trailing, isNull);
      expect(tester.widget<ListTile>(pickerRows.last).trailing, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntriesJson(),
        'system_title_model_id': 'removed-model',
        'system_title_model_provider': 'OpenAI',
        'system_title_model_name': 'GPT-4o | OpenAI',
      });
      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      await _openTitlePanel(tester);
      await tester.tap(_inSheet('GPT-4o | OpenAI'));
      await tester.pumpAndSettle();

      final uniqueMatch = find.descendant(
        of: find.byType(BottomSheet).last,
        matching: find.widgetWithText(ListTile, 'GPT-4o | OpenAI'),
      );
      expect(uniqueMatch, findsOneWidget);
      expect(tester.widget<ListTile>(uniqueMatch).trailing, isA<Icon>());
    });

    testWidgets('模型选择中可选择"跟随对话页当前模型"清除配置', (tester) async {
      _setLargeView(tester);
      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntriesJson(),
        'system_title_model_id': 'gpt-4o',
        'system_title_model_provider': 'OpenAI',
        'system_title_model_name': 'GPT-4o | OpenAI',
      });

      await _pumpSettingsTestApp(tester);
      await _openTitlePanel(tester);
      // 面板内模型行显示已配置模型
      expect(_inSheet('GPT-4o | OpenAI'), findsOneWidget);

      // 打开模型选择 → 列表顶部有"跟随对话页当前模型"选项
      await tester.tap(_inSheet('GPT-4o | OpenAI'));
      await tester.pumpAndSettle();
      final pickerRows = _inSheet('跟随对话页当前模型');
      expect(pickerRows, findsOneWidget, reason: '模型选择列表顶部的跟随选项');
      await tester.tap(pickerRows);
      await tester.pumpAndSettle();

      // 面板模型行回到跟随提示
      expect(_inSheet('跟随对话页当前模型'), findsOneWidget);
      await tester.tap(_inSheet('保存'));
      await tester.pumpAndSettle();
      await _waitForPrefs(
        (prefs) => prefs.getString('system_title_model_id') == null,
      );
      expect(await _prefsValue('system_title_model_id'), isNull);
      expect(await _prefsValue('system_title_model_name'), isNull);
    });
  });
}
