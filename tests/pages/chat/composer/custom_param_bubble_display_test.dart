import 'package:flutter/material.dart';
import 'package:stroom/models/tts_models.dart' show CustomParam;
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/pages/chat/composer/composer_shared.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

/// Only ordinary parameters contribute to the custom parameters badge.
Widget createComposerTestApp({
  Set<String> enabledTools = const {},
  Map<String, String> values = const {},
  List<CustomParam> customParams = const [],
  bool reasoningEnabled = true,
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      reasoningEnabledProvider.overrideWith((ref) => reasoningEnabled),
      reasoningEffortEnabledProvider.overrideWith((ref) => true),
      customParamValuesProvider.overrideWith((ref) => values),
      reasoningParamValuesProvider.overrideWith(
          (ref) => const {'extraReasoning': 'on', 'reasoning_effort': 'high'}),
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
          onModelSelected: (idx) {},
          onEnabledToolsChanged: (tools) {},
          enabledTools: enabledTools,
          customParams: customParams,
          reasoningParams: [
            ReasoningParam(
              paramName: 'reasoning_effort',
              isEffortParam: true,
              options: ['low', 'medium', 'high'],
            ),
            ReasoningParam(paramName: 'extraReasoning', options: ['on']),
          ],
        ),
      ),
    ),
  );
}

CustomParam customParam(
  String name, {
  bool enabled = true,
  List<String> options = const ['a', 'b'],
}) {
  return CustomParam(
    paramName: name,
    defaultValue: enabled ? options.first : '',
    options: options,
  );
}

Future<void> pumpComposer(WidgetTester tester, Widget app) async {
  await tester.binding.setSurfaceSize(const Size(1200, 2000));
  await tester.pumpWidget(app);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  tester.takeException();
  await tester.tap(find.byKey(const ValueKey('chat-add')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('reasoning controls belong only to the effort panel',
      (tester) async {
    await pumpComposer(
      tester,
      createComposerTestApp(customParams: [customParam('temperature')]),
    );
    expect(find.text('推理设置'), findsNothing);
    expect(find.text('extraReasoning'), findsNothing);
    await tester.tap(find.text('自定义参数'));
    await tester.pumpAndSettle();
    expect(find.text('temperature'), findsOneWidget);
    expect(find.text('extraReasoning'), findsNothing);
    expect(find.text('推理力度'), findsNothing);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
    await tester.pumpAndSettle();
    expect(find.text('extraReasoning'), findsOneWidget);
    expect(find.text('推理力度'), findsOneWidget);
    expect(find.text('temperature'), findsNothing);
  });

  group('Custom params chip reflects active custom params', () {
    testWidgets(
        'accent color + badge when a custom param is enabled with a value',
        (tester) async {
      await pumpComposer(
        tester,
        createComposerTestApp(
          customParams: [customParam('budget_tokens')],
          values: {'budget_tokens': 'a'},
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      expect(chip, findsOneWidget);
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.color, const Color(0xFF6366F1));
      expect(settingsChip.badgeCount, 1);
    });

    testWidgets('badge counts multiple active custom params', (tester) async {
      await pumpComposer(
        tester,
        createComposerTestApp(
          customParams: [
            customParam('budget_tokens'),
            customParam('thinking.type'),
          ],
          values: {
            'budget_tokens': 'a',
            'thinking.type': 'b',
          },
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.color, const Color(0xFF6366F1));
      expect(settingsChip.badgeCount, 2);
    });

    testWidgets('grey + no badge when no custom params are active',
        (tester) async {
      await pumpComposer(
        tester,
        createComposerTestApp(
          customParams: [customParam('budget_tokens')],
          values: {},
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.color, Colors.grey);
      expect(settingsChip.badgeCount, isNull);
    });

    testWidgets(
        'active + badge when a value is selected even if the param '
        'was created disabled', (tester) async {
      // 已选值即运行时开关状态（面板切换通过写入/移除参数值生效），
      // 配置里的 enabled 只是新建参数的默认状态。
      await pumpComposer(
        tester,
        createComposerTestApp(
          customParams: [
            customParam('budget_tokens', enabled: false),
          ],
          values: {'budget_tokens': 'a'},
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.color, const Color(0xFF6366F1));
      expect(settingsChip.badgeCount, 1);
    });

    testWidgets('effort param value does not count toward the custom badge',
        (tester) async {
      await pumpComposer(
        tester,
        createComposerTestApp(
          customParams: [customParam('budget_tokens')],
          values: {
            'reasoning_effort': 'high',
            'budget_tokens': 'a',
          },
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.badgeCount, 1,
          reason: 'only the custom param counts, not the effort value');
    });

    testWidgets('empty-named custom params are excluded', (tester) async {
      await pumpComposer(
        tester,
        createComposerTestApp(
          customParams: [
            customParam(''),
            customParam('budget_tokens'),
          ],
          values: {'budget_tokens': 'a'},
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.badgeCount, 1);
    });

    testWidgets('chip state is independent of the tool enabled state',
        (tester) async {
      await pumpComposer(
        tester,
        createComposerTestApp(
          enabledTools: {'web_search'},
          customParams: [customParam('budget_tokens')],
          values: {'budget_tokens': 'a'},
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.color, const Color(0xFF6366F1));
      expect(settingsChip.badgeCount, 1);
    });

    testWidgets(
        'chip stays active when reasoning is off but custom params are active',
        (tester) async {
      await pumpComposer(
        tester,
        createComposerTestApp(
          reasoningEnabled: false,
          customParams: [customParam('budget_tokens')],
          values: {'budget_tokens': 'a'},
        ),
      );

      final chip = find.byWidgetPredicate(
        (w) => w is SettingsChip && w.label == '自定义参数',
      );
      final settingsChip = tester.widget<SettingsChip>(chip);
      expect(settingsChip.color, const Color(0xFF6366F1));
      expect(settingsChip.badgeCount, 1);
    });
  });
}
