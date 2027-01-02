import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/models/built_in_prompts.dart';
import 'package:stroom/pages/assistant/assistant_defaults_tab.dart';
import 'package:stroom/pages/assistant/assistant_shared.dart'
    as assistant_shared;
import 'package:stroom/pages/assistant/assistant_shared.dart'
    show EmojiAvatarButton;
import 'package:stroom/pages/assistant_selection_page.dart'
    show
        showAssistantFullEditDialog,
        showCreateAssistantDialog,
        showDeleteAssistantConfirmation;
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/capability_permissions.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:stroom/services/intelligent_ui_skill.dart';
import 'package:stroom/services/builtin_skills.dart';
import 'package:stroom/utils/emojis.dart'
    show EmojiCategories, EmojiCategoryType;
import 'package:stroom/widgets/constrained_text.dart';
import '../qa/round11_hint_measurement.dart';
import 'package:stroom/widgets/contextual_action_menu.dart';
import 'package:stroom/pages/assistant/built_in_prompt_selector.dart';

/// Creates a test app wrapped in ProviderScope with optional overrides.
Widget createTestApp({
  List<Assistant>? assistants,
  Locale locale = const Locale('zh', 'CN'),
  Size? mediaQuerySize,
  double? textScaleFactor,
  bool darkMode = false,
  bool? disableAnimations,
  Future<void> Function(Assistant assistant)? onGoToChat,
  AssistantsNotifier? assistantNotifier,
}) {
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      if (assistantNotifier != null)
        assistantProvider.overrideWith((ref) => assistantNotifier),
      if (assistants != null)
        assistantProvider.overrideWith((ref) {
          final notifier = AssistantsNotifier();
          for (final a in assistants) {
            notifier.createAssistant(
              name: a.name,
              prompt: a.prompt,
              emoji: a.emoji,
              description: a.description,
              settings: a.settings,
            );
          }
          return notifier;
        }),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: darkMode
          ? ThemeData.dark(useMaterial3: true)
          : ThemeData.light(useMaterial3: true),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          size: mediaQuerySize,
          textScaler: textScaleFactor == null
              ? null
              : TextScaler.linear(textScaleFactor),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: _AssistantDialogTestHarness(onGoToChat: onGoToChat),
    ),
  );
}

Widget _localizedAssistantDialogApp() => MaterialApp(
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const _AssistantDialogTestHarness(),
    );

ProviderEntriesNotifier _loadedProviderEntries(
  List<ProviderEntry> entries,
) =>
    ProviderEntriesNotifier()..state = ProviderEntriesState(entries: entries);

BuiltInPrompt _firstLocalizedPrompt(WidgetTester tester) {
  final context = tester.element(find.byType(_AssistantDialogTestHarness));
  return localizedBuiltInPrompts(AppLocalizations.of(context)!).first;
}

Widget _assistantDefaultsTabForLengthTest({
  int maxToolOutputChars = 5000,
  Locale locale = const Locale('zh', 'CN'),
  ValueChanged<int>? onMaxToolOutputCharsChanged,
}) =>
    ProviderScope(
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AssistantDefaultsTab(
            defaultModelName: null,
            defaultModelId: null,
            defaultProviderName: null,
            defaultToolNames: null,
            maxToolOutputChars: maxToolOutputChars,
            enableMaxToolOutputChars: true,
            onDefaultModelChanged: (_) {},
            onDefaultToolsChanged: (_) {},
            onEnableMaxToolOutputCharsChanged: (_) {},
            onMaxToolOutputCharsChanged: onMaxToolOutputCharsChanged ?? (_) {},
          ),
        ),
      ),
    );

void main() {
  testWidgets('dirty create editor confirms before discarding text', (
    tester,
  ) async {
    await tester.pumpWidget(createTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final pageContext =
        tester.element(find.byType(_AssistantDialogTestHarness));
    final strings = AppLocalizations.of(pageContext)!;
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).first, 'Draft helper');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text(strings.taskFlowUiDiscardTitle), findsOneWidget);
    await tester.tap(find.text(strings.batchDlgCancel).last);
    await tester.pumpAndSettle();
    expect(find.text('Draft helper'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.taskFlowUiDiscard));
    await tester.pumpAndSettle();
    expect(find.text('Draft helper'), findsNothing);
  });

  testWidgets('create editor exposes collapsed advanced settings', (
    tester,
  ) async {
    await tester.pumpWidget(createTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final l10n = AppLocalizations.of(
      tester.element(find.byType(_AssistantDialogTestHarness)),
    )!;
    final advanced = find.text(l10n.assistantParametersTab);
    expect(advanced, findsOneWidget);
    expect(find.text(l10n.assistantTemperature), findsNothing);
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l10n.assistantTemperature), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('skill selection returns IDs without replacing editor text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Paper review',
      description: 'Review a research paper',
      body: 'Check the argument and evidence.',
    );
    final name = TextEditingController(text: 'Research helper');
    final description = TextEditingController(text: 'Research notes');
    final prompt = TextEditingController(text: 'Read the draft carefully.');
    addTearDown(name.dispose);
    addTearDown(description.dispose);
    addTearDown(prompt.dispose);
    List<String> selectedIds = const [];

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: assistant_shared.AssistantEditorFields(
            nameController: name,
            descriptionController: description,
            promptController: prompt,
            selectedEmoji: '🤖',
            onEmojiSelected: (_) {},
            onSkillIdsChanged: (ids) => selectedIds = ids,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Card>(find.byType(Card).first).clipBehavior,
      Clip.antiAlias,
    );
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();
    expect(find.text('Paper review'), findsOneWidget);

    final skillOption = find.text('Paper review');
    await tester.ensureVisible(skillOption);
    await tester.pumpAndSettle();
    await tester.tap(skillOption);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(selectedIds, [skill.id]);
    expect(name.text, 'Research helper');
    expect(description.text, 'Research notes');
    expect(prompt.text, 'Read the draft carefully.');
  });

  testWidgets(
    'out-of-range saved truncation value renders its localized validation error',
    (tester) async {
      await tester.pumpWidget(
        _assistantDefaultsTabForLengthTest(maxToolOutputChars: 100001),
      );
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantDefaultsTab)),
      )!;
      expect(
        find.text(l10n.assistantCharacterRange('100', '100000')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('locale changes preserve invalid truncation input errors', (
    tester,
  ) async {
    await tester.pumpWidget(_assistantDefaultsTabForLengthTest());
    await tester.pump();

    final field = find.byType(TextField);
    await tester.enterText(field, '12');
    await tester.pump();
    final zhL10n = AppLocalizations.of(
      tester.element(find.byType(AssistantDefaultsTab)),
    )!;
    expect(
      find.text(zhL10n.assistantCharacterRange('100', '100000')),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _assistantDefaultsTabForLengthTest(locale: const Locale('en')),
    );
    await tester.pump();

    final enL10n = AppLocalizations.of(
      tester.element(find.byType(AssistantDefaultsTab)),
    )!;
    expect(
      find.text(enL10n.assistantCharacterRange('100', '100000')),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(field).controller!.text, '12');
    expect(tester.takeException(), isNull);
  });

  testWidgets('measures the tool-output default hint in the production tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('pt', 'BR'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            useMaterial3: true,
            inputDecorationTheme: InputDecorationTheme(
              hintStyle: WidgetStateTextStyle.resolveWith((states) {
                return TextStyle(
                  color: states.contains(WidgetState.error)
                      ? Colors.orange
                      : states.contains(WidgetState.focused)
                          ? Colors.red
                          : Colors.blue,
                );
              }),
            ),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: AssistantDefaultsTab(
              defaultModelName: null,
              defaultModelId: null,
              defaultProviderName: null,
              defaultToolNames: null,
              maxToolOutputChars: 5000,
              enableMaxToolOutputChars: true,
              onDefaultModelChanged: (_) {},
              onDefaultToolsChanged: (_) {},
              onEnableMaxToolOutputCharsChanged: (_) {},
              onMaxToolOutputCharsChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(AssistantDefaultsTab)),
    )!;
    final hint = l10n.assistantDefaultCharacterCount('5000');
    final hintFinder = find.byWidgetPredicate(
      (widget) => widget is ConstrainedText && widget.data == hint,
    );
    expect(hintFinder, findsOneWidget);
    final hintWidget = tester.widget<ConstrainedText>(hintFinder);
    final hintContext = tester.element(hintFinder);
    final naturalHint = TextPainter(
      text: TextSpan(text: hint, style: hintWidget.style),
      textDirection: Directionality.of(hintContext),
      textScaler: MediaQuery.textScalerOf(hintContext),
    )..layout();
    final slot = tester.getSize(find.byType(ConstrainedInputHint));
    expect(naturalHint.width, greaterThan(slot.width));
    debugPrint('tool-output hint=$hint slot=$slot width=${naturalHint.width}');

    final field = find.byType(TextField).first;
    final semantics = tester.ensureSemantics();
    final editable = find.descendant(
      of: field,
      matching: find.byType(EditableText),
    );
    expect(tester.getSemantics(editable).getSemanticsData().hint, hint);
    expect(hintWidget.style!.color, Colors.blue);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pump();
    expect(
      tester.widget<ConstrainedText>(hintFinder).style!.color,
      Colors.red,
    );
    await tester.enterText(field, '1');
    await tester.pump();
    final erroredHint = tester.getSemantics(editable).getSemanticsData().hint;
    expect(erroredHint, contains(hint));
    expect(hint.allMatches(erroredHint).length, 1);
    expect(
      tester.widget<ConstrainedText>(hintFinder).style!.color,
      Colors.orange,
    );
    expect(
      tester
          .widget<EditableText>(find.descendant(
            of: field,
            matching: find.byType(EditableText),
          ))
          .controller
          .text,
      '1',
    );
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('short out-of-range truncation input remains visibly unapplied', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final savedValues = <int>[];
    await tester.pumpWidget(
      _assistantDefaultsTabForLengthTest(
        onMaxToolOutputCharsChanged: savedValues.add,
      ),
    );
    await tester.pump();

    final field = find.byType(TextField);
    await tester.enterText(field, '12');
    await tester.pump();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(AssistantDefaultsTab)),
    )!;
    expect(
      find.text(l10n.assistantCharacterRange('100', '100000')),
      findsOneWidget,
    );
    expect(savedValues, isEmpty);
  });

  testWidgets(
    'correcting short invalid truncation input applies the valid value',
    (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      final savedValues = <int>[];
      await tester.pumpWidget(
        _assistantDefaultsTabForLengthTest(
          onMaxToolOutputCharsChanged: savedValues.add,
        ),
      );
      await tester.pump();

      final field = find.byType(TextField);
      await tester.enterText(field, '12');
      await tester.pump();
      await tester.enterText(field, '1200');
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantDefaultsTab)),
      )!;
      expect(
        find.text(l10n.assistantCharacterRange('100', '100000')),
        findsNothing,
      );
      expect(savedValues, [1200]);
    },
  );

  testWidgets('valid truncation input is passed through as the saved value', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    var savedValue = 5000;
    await tester.pumpWidget(
      _assistantDefaultsTabForLengthTest(
        onMaxToolOutputCharsChanged: (value) => savedValue = value,
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), '1500');
    await tester.pump();

    expect(savedValue, 1500);
  });

  testWidgets('assistant editor labels keep native field editing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final nameController = TextEditingController();
    final descriptionController = TextEditingController();
    final promptController = TextEditingController();
    addTearDown(nameController.dispose);
    addTearDown(descriptionController.dispose);
    addTearDown(promptController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: assistant_shared.AssistantEditorFields(
              nameController: nameController,
              descriptionController: descriptionController,
              promptController: promptController,
              selectedEmoji: '🤖',
              onEmojiSelected: (_) {},
              nameHint: 'An example assistant name that needs a narrow slot',
              descriptionHint:
                  'A much longer assistant description that exceeds its two-line field slot at this text scale.',
            ),
          ),
        ),
      ),
    );

    final labels = tester.widgetList<ConstrainedText>(
      find.byType(ConstrainedText),
    );
    expect(
      labels.map((label) => label.data),
      containsAll([
        'Name des Assistenten',
        'Beschreibung (optional)',
        'System-Prompt',
      ]),
    );

    final nameField = find.byType(TextField).first;
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedInputHint &&
            widget.data == 'An example assistant name that needs a narrow slot',
      ),
      findsOneWidget,
    );
    expectHintMeasurement(
      tester,
      hint: 'An example assistant name that needs a narrow slot',
      clipped: true,
    );
    expectHintMeasurement(
      tester,
      hint:
          'A much longer assistant description that exceeds its two-line field slot at this text scale.',
      clipped: true,
    );
    await tester.tap(nameField);
    await tester.enterText(nameField, 'Mein Assistent');
    await tester.pump();

    expect(nameController.text, 'Mein Assistent');
    expect(FocusManager.instance.primaryFocus?.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('emoji category tabs follow the selected locale', (tester) async {
    expect(
      EmojiCategories.categories.map((category) => category.type).toList(),
      EmojiCategoryType.values,
    );

    for (final locale in [
      (
        const Locale('en', 'US'),
        [
          'Smileys',
          'People',
          'Animals',
          'Food',
          'Activities',
          'Travel',
          'Objects',
          'Symbols',
          'Flags',
        ],
        ['表情', '人物', '动物', '食物', '活动', '旅行', '物品', '符号', '旗帜'],
      ),
      (
        const Locale('zh', 'CN'),
        ['表情', '人物', '动物', '食物', '活动', '旅行', '物品', '符号', '旗帜'],
        [
          'Smileys',
          'People',
          'Animals',
          'Food',
          'Activities',
          'Travel',
          'Objects',
          'Symbols',
          'Flags',
        ],
      ),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale.$1,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: assistant_shared.CategorizedEmojiPicker(
              selectedEmoji: '',
              onEmojiSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in locale.$2) {
        expect(find.text(label), findsOneWidget);
      }
      for (final label in locale.$3) {
        expect(find.text(label), findsNothing);
      }
    }
  });

  group('New assistant default prompt localization', () {
    for (final locale in [const Locale('en', 'US'), const Locale('zh', 'CN')]) {
      testWidgets('uses the localized seed for $locale', (tester) async {
        await tester.pumpWidget(createTestApp(locale: locale));
        // Keep startup frames bounded when the bundled catalog leaves a ticker
        // active in the test binding.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        final selectionContext = tester.element(
          find.byType(_AssistantDialogTestHarness),
        );
        await tester.tap(
          find.byTooltip(
            AppLocalizations.of(selectionContext)!.assistantCreateNew,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final dialogContext = tester.element(find.byType(Dialog));
        final expectedSeed =
            AppLocalizations.of(dialogContext)!.assistantDefaultPrompt;
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField && widget.controller?.text == expectedSeed,
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('new built-in choice saves and reopens in assistant editor', (
      tester,
    ) async {
      await tester.pumpWidget(createTestApp(locale: const Locale('en', 'US')));
      await tester.pumpAndSettle();
      final defaultSkill = await SkillLibrary.instance.create(
        name: 'Default custom skill',
        description: 'Enabled for assistants by default.',
        body: 'Default instructions.',
        defaultAllAssistants: true,
      );
      final pageContext =
          tester.element(find.byType(_AssistantDialogTestHarness));
      final strings = AppLocalizations.of(pageContext)!;
      await tester.tap(find.byTooltip(strings.assistantCreateNew));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(strings.batchDlgCancel));
      await tester.pumpAndSettle();
      expect(find.text(strings.taskFlowUiDiscardTitle), findsNothing);
      await tester.tap(find.byTooltip(strings.assistantCreateNew));
      await tester.pumpAndSettle();

      final nameField = find.byType(TextField).first;
      await tester.enterText(nameField, 'Assistant with skill choices');
      await tester.ensureVisible(find.text(strings.assistantSkillsTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.assistantSkillsTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(kIntelligentUiSkillName));
      await tester.pumpAndSettle();
      final defaultSkillTile = find.widgetWithText(
        SwitchListTile,
        defaultSkill.name,
      );
      await tester.ensureVisible(find.text(defaultSkill.name));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(defaultSkillTile).value, isTrue);
      await tester.tap(defaultSkillTile);
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.skillPickerDone));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.mermaidSaveButton));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
        listen: false,
      );
      final saved = container.read(assistantProvider).firstWhere(
          (assistant) => assistant.name == 'Assistant with skill choices');
      expect(saved.skillIds, isEmpty);
      expect(saved.deniedSkillIds, {kIntelligentUiSkillId, defaultSkill.id});

      final assistantTile = find.ancestor(
        of: find.text('Assistant with skill choices'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(
            of: assistantTile, matching: find.byIcon(Icons.more_vert)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.imagePreviewEdit));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(strings.assistantSkillsTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.assistantSkillsTitle));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, kIntelligentUiSkillName),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, defaultSkill.name),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(
                SwitchListTile,
                BuiltinSkills.lookup(kChemicalStructureSkillId)!.name,
              ),
            )
            .value,
        isTrue,
      );
      await tester.ensureVisible(defaultSkillTile);
      await tester.pumpAndSettle();
      await tester.tap(defaultSkillTile);
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.skillPickerDone).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(strings.batchDlgCancel));
      await tester.pumpAndSettle();
      expect(find.text(strings.taskFlowUiDiscardTitle), findsOneWidget);
      await tester.tap(find.text(strings.taskFlowUiDiscard));
      await tester.pumpAndSettle();
    });

    for (final managed in [false, true]) {
      testWidgets(
        'picker ${managed ? 'Manage ' : ''}create refreshes assistant skill count',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(1040, 840));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            createTestApp(locale: const Locale('en', 'US')),
          );
          await tester.pumpAndSettle();

          Future<void> tapVisible(Finder finder) async {
            await tester.ensureVisible(finder.first);
            await tester.pumpAndSettle();
            await tester.tap(finder.first);
            await tester.pumpAndSettle();
          }

          final strings = AppLocalizations.of(
            tester.element(find.byType(_AssistantDialogTestHarness)),
          )!;
          await tapVisible(find.byTooltip(strings.assistantCreateNew));
          await tester.enterText(find.byType(TextField).first, 'New helper');
          await tapVisible(find.text(strings.assistantSkillsTitle));
          expect(
            find.descendant(
              of: find.byType(Dialog).last,
              matching: find.text('New helper'),
            ),
            findsOneWidget,
          );
          if (managed) {
            await tapVisible(find.text(strings.skillPickerManage));
            final manageDialog = find.byType(Dialog).last;
            expect(
              find.descendant(
                of: manageDialog,
                matching: find.text(kIntelligentUiSkillName),
              ),
              findsNothing,
            );
            expect(
              find.descendant(
                of: manageDialog,
                matching: find.text(
                  BuiltinSkills.lookup(kChemicalStructureSkillId)!.name,
                ),
              ),
              findsNothing,
            );
          }
          await tapVisible(find.text(strings.skillPickerNew).last);
          final createDialog = find.byType(Dialog).last;
          final fields = find.descendant(
            of: createDialog,
            matching: find.byType(TextField),
          );
          await tester.enterText(fields.at(0), 'Review');
          await tester.enterText(fields.at(1), 'Check documents');
          await tester.enterText(
            fields.at(2),
            'Read the paper and report any inconsistencies.',
          );
          await tapVisible(find.text(strings.skillCreateAction));
          if (managed) {
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
          await tapVisible(find.text(strings.skillPickerDone).last);
          expect(
            find.text(strings.assistantSelectedSkillCount('3')),
            findsOneWidget,
          );
          await tapVisible(find.text(strings.mermaidSaveButton));
          expect(find.text('New helper'), findsOneWidget);
        },
      );
    }
  });

  group('EmojiPicker responsive panel', () {
    Finder findEmojiGrid() => find.byType(GridView);

    testWidgets(
      'emoji picker panel opens from the square and stays centered on wide screen',
      (tester) async {
        // Set a wide surface (simulating a tablet/desktop)
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          createTestApp(
            assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '🤖')],
          ),
        );
        await tester.pumpAndSettle();

        // Open edit dialog
        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();

        // The picker now lives behind the small emoji square in 基本设置:
        // tapping the square opens the picker panel dialog.
        expect(
          findEmojiGrid(),
          findsNothing,
          reason: 'picker is no longer inline in the edit dialog',
        );
        await tester.tap(find.byType(EmojiAvatarButton));
        await tester.pumpAndSettle();
        expect(find.text('选择表情').last, findsOneWidget);

        // Find the emoji grid inside the panel
        final gridFinder = findEmojiGrid();
        expect(gridFinder, findsOneWidget);

        // On wide screens the picker remains a compact centered dialog.
        expect(find.text('编辑助手'), findsOneWidget);
        expect(find.text('保存'), findsOneWidget);

        // Verify the emoji grid is within the screen bounds (not overflowed)
        final gridRect = tester.getRect(gridFinder);
        expect(gridRect.left, greaterThanOrEqualTo(0));
        expect(gridRect.right, lessThanOrEqualTo(800));

        // Verify the grid is horizontally centered by checking
        // left and right margins are roughly equal
        final screenCenterX = 800 / 2;
        final gridCenterX = gridRect.center.dx;
        // Grid center should be within 5px of screen center
        expect(
          (gridCenterX - screenCenterX).abs(),
          lessThan(5),
          reason: 'Emoji grid should be centered horizontally on wide screens',
        );
      },
    );

    testWidgets('phone picker uses a bounded bottom sheet with full grid', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '😊')],
          mediaQuerySize: const Size(360, 740),
        ),
      );
      await tester.pumpAndSettle();

      // Open edit dialog
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // The current emoji '😊' should be shown in the square
      // Tap the square to open the picker panel
      await tester.tap(find.byType(EmojiAvatarButton));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('选择表情').last, findsOneWidget);
      expect(find.byTooltip('取消'), findsWidgets);
      final sheet = tester.getRect(find.byType(BottomSheet));
      expect(sheet.bottom, lessThanOrEqualTo(740));
      expect(sheet.height, lessThanOrEqualTo(620));
      expect(findEmojiGrid(), findsOneWidget);

      // Tapping the close action cancels without changing the avatar.
      await tester.tap(find.byTooltip('取消').last);
      await tester.pumpAndSettle();
      expect(findEmojiGrid(), findsNothing);
      expect(
        tester
            .widget<EmojiAvatarButton>(find.byType(EmojiAvatarButton))
            .selectedEmoji,
        '😊',
      );

      await tester.tap(find.byType(EmojiAvatarButton));
      await tester.pumpAndSettle();

      // First tap the emoji tab to make sure we're on the right category
      await tester.tap(find.text('表情').first);
      await tester.pumpAndSettle();

      // Try to find and tap '😀' in the grid (first emoji in the first category)
      final emojiFinder = find.text('😀');
      expect(
        emojiFinder,
        findsAtLeast(1),
        reason: '😀 should be visible in the emoji grid',
      );
      await tester.tap(emojiFinder.first);
      await tester.pumpAndSettle();

      // The panel closes on selection and the edit dialog is still working
      expect(find.text('编辑助手'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(
        findEmojiGrid(),
        findsNothing,
        reason: 'picker panel should close after picking',
      );

      // The square now shows the picked emoji
      final square = tester.widget<EmojiAvatarButton>(
        find.byType(EmojiAvatarButton),
      );
      expect(square.selectedEmoji, '😀');
    });

    testWidgets('phone picker dismisses on back and outside tap', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '🤖')],
          mediaQuerySize: const Size(360, 740),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(EmojiAvatarButton));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);

      // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(findEmojiGrid(), findsNothing);

      await tester.tap(find.byType(EmojiAvatarButton));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(findEmojiGrid(), findsNothing);
    });

    testWidgets('landscape phone uses a bounded bottom sheet', (tester) async {
      await tester.binding.setSurfaceSize(const Size(740, 360));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(size: const Size(740, 360)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: EmojiAvatarButton(
                selectedEmoji: '🤖',
                onEmojiSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(EmojiAvatarButton));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('选择表情'), findsOneWidget);
      final sheet = tester.getRect(find.byType(BottomSheet));
      final viewHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(sheet.top, greaterThanOrEqualTo(0));
      expect(sheet.bottom, lessThanOrEqualTo(viewHeight));
      expect(sheet.height, lessThanOrEqualTo(360));
      expect(findEmojiGrid(), findsOneWidget);
    });

    testWidgets(
        'assistant forms use phone width and keep focused input '
        'reachable above the keyboard on resize', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final edit in [false, true]) {
        tester.view.physicalSize = const Size(360, 720);
        await tester.pumpWidget(
          createTestApp(
            darkMode: edit,
            assistants: [Assistant(name: '测试助手', prompt: 'P1')],
          ),
        );
        await tester.pumpAndSettle();
        if (edit) {
          await tester.tap(find.byIcon(Icons.more_vert).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('编辑'));
        } else {
          await tester.tap(find.byIcon(Icons.add));
        }
        await tester.pumpAndSettle();
        final prompt = find.widgetWithText(TextField, '系统提示词');
        expect(tester.getSize(prompt).width, greaterThanOrEqualTo(304));
        await tester.tap(prompt);
        await tester.enterText(prompt, 'draft');
        for (final (size, keyboard, scale, top) in [
          (const Size(360, 720), 340.0, 1.0, 0.0),
          (const Size(320, 640), 360.0, 1.0, 0.0),
          (const Size(800, 380), 210.0, 1.0, 0.0),
          (const Size(800, 360), 240.0, 1.0, 0.0),
          (const Size(800, 360), 228.0, 2.0, 12.0),
        ]) {
          tester.view.padding = FakeViewPadding(top: top);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          tester.view.physicalSize = size;
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text(edit ? '编辑助手' : '新建助手'), findsOneWidget);
          if (size.height - keyboard < 320) {
            expect(find.byIcon(Icons.close), findsOneWidget);
          }
          final input = find.descendant(
            of: prompt,
            matching: find.byType(EditableText),
          );
          final editable = tester.state<EditableTextState>(input);
          expect(editable.widget.focusNode.hasFocus, isTrue);
          final RenderEditable render = editable.renderEditable;
          final caret = render.getLocalRectForCaret(
            editable.widget.controller.selection.extent,
          );
          final viewport = tester.getRect(find.ancestor(
            of: prompt,
            matching: find.byType(SingleChildScrollView),
          ));
          expect(viewport.height,
              greaterThanOrEqualTo(render.preferredLineHeight));
          expect(render.localToGlobal(caret.topLeft).dy,
              greaterThanOrEqualTo(viewport.top));
          expect(render.localToGlobal(caret.bottomLeft).dy,
              lessThanOrEqualTo(viewport.bottom));
          expect(viewport.bottom, lessThanOrEqualTo(size.height - keyboard));
        }
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.view.resetPadding();
        tester.view.resetViewInsets();
        tester.view.physicalSize = const Size(1440, 900);
        await tester.pumpAndSettle();
        expect(tester.getSize(prompt).width, inInclusiveRange(540, 800));
        expect(tester.widget<TextField>(prompt).controller!.text, 'draft');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('edit prompt field keeps a large fixed text area', (
      tester,
    ) async {
      // Tall surface so the dialog has plenty of room to expand
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // The prompt field gives authored instructions a tall editing area.
      final promptField = find.widgetWithText(TextField, '系统提示词');
      final promptWidget = tester.widget<TextField>(promptField);
      expect(
        promptWidget.maxLines,
        isNull,
        reason: 'system prompt must not have a fixed line count',
      );
      expect(
        promptWidget.expands,
        isTrue,
        reason: 'system prompt must expand into the remaining space',
      );

      final promptRect = tester.getRect(promptField);
      final saveRect = tester.getRect(find.widgetWithText(FilledButton, '保存'));
      expect(promptRect.height, inInclusiveRange(130, 160));
      expect(
        saveRect.bottom,
        lessThan(promptRect.top),
        reason: 'top action row stays above the editor fields',
      );
    });

    testWidgets(
      'create prompt field keeps a large fixed text area',
      (tester) async {
        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          createTestApp(
            assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '🤖')],
          ),
        );
        await tester.pumpAndSettle();

        // Tap the add button in the app bar to open create dialog
        await tester.tap(find.byIcon(Icons.add));
        await tester.pumpAndSettle();

        final promptField = find.widgetWithText(TextField, '系统提示词');
        final promptWidget = tester.widget<TextField>(promptField);
        expect(promptWidget.maxLines, isNull);
        expect(promptWidget.expands, isTrue);

        final promptRect = tester.getRect(promptField);
        final createRect = tester.getRect(
          find.widgetWithText(FilledButton, '保存'),
        );
        expect(promptRect.height, inInclusiveRange(130, 160));
        expect(createRect.bottom, lessThan(promptRect.top));
      },
    );

    testWidgets(
        'edit dialog on a very short window falls back to a scrollable '
        'layout without overflow', (tester) async {
      // Short window: the fixed rows + expanded prompt would overflow, so
      // the form must remain scrollable.
      tester.view.physicalSize = const Size(800, 380);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // The prompt scrolls with the rest of the form.
      expect(
        find.ancestor(
          of: find.widgetWithText(TextField, '系统提示词'),
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextField, '系统提示词'), findsOneWidget);
      expect(find.widgetWithText(TextField, '助手名称'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
    });

    testWidgets('large text on a medium window keeps the form scrollable',
        (tester) async {
      tester.view.physicalSize = const Size(800, 560);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // The form can scroll independently of the save action.
      expect(
        find.ancestor(
          of: find.widgetWithText(TextField, '系统提示词'),
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      expect(find.text('保存'), findsOneWidget);
    });

    testWidgets('emoji avatar is centered above the assistant name field', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // The phone editor centers the avatar before the text fields.
      final squareRect = tester.getRect(find.byType(EmojiAvatarButton));
      final nameRect = tester.getRect(find.widgetWithText(TextField, '助手编辑'));
      expect(
        (squareRect.center.dx - nameRect.center.dx).abs(),
        lessThan(1),
        reason: 'avatar and name field should share the editor center line',
      );
      expect(
        squareRect.bottom,
        lessThan(nameRect.top),
        reason: 'avatar should be above the name field',
      );
    });
  });

  group('assistant sidebar actions and dialogs', () {
    testWidgets(
        'assistant dialog fixture exposes selection and localized row actions',
        (tester) async {
      await tester.pumpWidget(createTestApp(assistants: [
        Assistant(name: 'Research', prompt: 'P1', emoji: '📚'),
        Assistant(name: 'Writing', prompt: 'P2', emoji: '✍️'),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('Research'), findsOneWidget);
      expect(find.text('Writing'), findsOneWidget);
      final l = AppLocalizations.of(
          tester.element(find.byType(_AssistantDialogTestHarness)))!;
      expect(find.byTooltip(l.assistantMoreActions), findsNWidgets(2));
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('menu button opens the edit/delete sheet', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [
            Assistant(name: '菜单卡', prompt: 'P1', emoji: '🤖'),
            Assistant(name: '另一卡', prompt: 'P2', emoji: '😊'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      expect(find.text('助手列表'), findsOneWidget, reason: '打开菜单不应触发跳转');
    });
  });

  group('BuiltInPromptSelector', () {
    testWidgets('market dialog shows prompt cards', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手1', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open the dialog
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      // Should show the first built-in prompt's name
      final firstPrompt = _firstLocalizedPrompt(tester);
      expect(find.text(firstPrompt.name), findsOneWidget);
    });

    testWidgets('market category chips filter by stable prompt group', (
      tester,
    ) async {
      await tester.pumpWidget(createTestApp(assistants: []));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      await tester.tap(find.text('编程'));
      await tester.pumpAndSettle();
      expect(find.text('代码专家'), findsOneWidget);
      expect(find.text('翻译助手'), findsNothing);

      await tester.tap(find.text('学习'));
      await tester.pumpAndSettle();
      expect(find.text('通用助手'), findsNothing);
      expect(find.text('英语老师'), findsOneWidget);
    });

    testWidgets(
        'search uses assistant market copy instead of skill picker copy', (
      tester,
    ) async {
      await tester.pumpWidget(createTestApp(assistants: []));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.text('搜索内置助手'), findsOneWidget);
      expect(find.text('技能搜索'), findsNothing);
    });

    testWidgets('link import validates HTTPS and shows the format guide',
        (tester) async {
      await tester.pumpWidget(createTestApp(assistants: []));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.text('链接导入'));
      await tester.pumpAndSettle();
      final preview = find.widgetWithText(FilledButton, '预览助手');
      expect(tester.widget<FilledButton>(preview).onPressed, isNull);
      await tester.enterText(
          find.byType(TextField).last, 'http://example.com/tutor.md');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(preview).onPressed, isNull);
      await tester.enterText(
          find.byType(TextField).last, 'https://example.com/tutor.md');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(preview).onPressed, isNotNull);
      await tester.tap(find.text('查看文件格式示例'));
      await tester.pumpAndSettle();
      expect(find.text('助手文件格式'), findsOneWidget);
      expect(find.textContaining('skills:'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '关闭'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('source tabs fit a narrow mobile viewport', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手1', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();

      expect(find.text('官方助手'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('链接导入'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextField).last, 'https://example.com/catalog.json');
      await tester.pumpAndSettle();
      expect(find.text('预览助手'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.search), findsOneWidget);
    });

    testWidgets('link import controls remain reachable when narrow',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(createTestApp(assistants: []));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.text('链接导入'));
      await tester.pumpAndSettle();
      expect(find.byType(SingleChildScrollView), findsWidgets);
      await tester.enterText(
          find.byType(TextField).last, 'https://example.com/tutor.md');
      await tester.pumpAndSettle();
      final preview = find.text('预览助手');
      await tester.ensureVisible(preview);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(preview).dy, greaterThanOrEqualTo(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('market search appears before editable prompt preview',
        (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手1', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open the dialog
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNWidgets(2));
      await tester.tap(find.text(_firstLocalizedPrompt(tester).name).first);
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
    });

    testWidgets('prompt text is hidden on cards, shown only via info icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手1', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open the dialog
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      // The prompt code must NOT be visible on the card; only the
      // description is shown by default
      final firstPrompt = _firstLocalizedPrompt(tester);
      expect(find.text(firstPrompt.prompt), findsNothing);
      expect(find.text(firstPrompt.description), findsOneWidget);

      // Open the preview and then the full prompt viewer.
      await tester.tap(find.text(firstPrompt.name).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.open_in_full));
      await tester.pumpAndSettle();

      // The full prompt is now visible in the viewer
      expect(find.text(firstPrompt.prompt), findsWidgets);
      expect(find.textContaining('提示词 ·'), findsOneWidget);

      // Close the viewer again
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.text(firstPrompt.prompt), findsOneWidget);
    });

    testWidgets('tapping a card opens detail panel instead of adding', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手1', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open the dialog
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      // Tap the first card — this must NOT import directly
      final firstPrompt = _firstLocalizedPrompt(tester);
      await tester.tap(find.text(firstPrompt.name).first);
      await tester.pumpAndSettle();

      // The detail panel is shown (with its import button), and the
      // market dialog is still open underneath — nothing imported yet
      expect(find.text('添加助手'), findsNWidgets(2));
      // The detail panel lets the user review the prompt text
      expect(find.text(firstPrompt.prompt), findsOneWidget);

      // Close the detail panel without importing
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      expect(find.text('添加助手'), findsOneWidget);

      // Close the market dialog and verify nothing was added to the grid
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      expect(find.text('添加助手'), findsNothing);
      expect(find.text('助手1'), findsOneWidget);
      expect(find.text(firstPrompt.name), findsNothing);
    });

    testWidgets(
      'importing from the detail panel creates assistant and returns to market',
      (tester) async {
        // ignore: invalid_use_of_visible_for_testing_member
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          createTestApp(
            // The override starts with an empty notifier; no default assistant
            // is auto-created, so the grid shows the empty state.
            assistants: [],
          ),
        );
        await tester.pumpAndSettle();

        // Open the dialog
        await tester.tap(find.byIcon(Icons.storefront));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.article_outlined));
        await tester.pumpAndSettle();

        // Open the detail panel of the first prompt
        final firstPrompt = _firstLocalizedPrompt(tester);
        await tester.tap(find.text(firstPrompt.name).first);
        await tester.pumpAndSettle();

        // Import from the detail panel
        await tester.tap(find.widgetWithText(FilledButton, '添加助手'));
        await tester.pumpAndSettle();

        // The preview closes while the store stays open.
        expect(find.text(firstPrompt.name), findsWidgets);
        expect(find.byIcon(Icons.check_circle_outline), findsWidgets);
      },
    );

    testWidgets('card 添加 button imports the prompt directly', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手1', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open the dialog
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      // Tap the 添加 button on the first card (not the card itself)
      final firstPrompt = _firstLocalizedPrompt(tester);
      await tester.tap(find.widgetWithText(FilledButton, '添加').first);
      await tester.pumpAndSettle();

      // Keep browsing after adding and show its added state.
      expect(find.text(firstPrompt.name), findsWidgets);
      expect(find.byIcon(Icons.check_circle_outline), findsWidgets);
      final strings = AppLocalizations.of(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      )!;
      expect(find.text(strings.builtInPromptAlreadyAdded), findsOneWidget);
    });

    testWidgets('one-tap add restores its row action after save failure', (
      tester,
    ) async {
      var persistCount = 0;
      final notifier = AssistantsNotifier(
        persistOverride: (_) async => ++persistCount > 1,
      );
      await tester.pumpWidget(createTestApp(assistantNotifier: notifier));
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      )!;
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();
      final firstPrompt = _firstLocalizedPrompt(tester);

      await tester.tap(
        find.widgetWithText(FilledButton, strings.builtInPromptAdd).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(strings.builtInPromptAddFailed), findsOneWidget);
      expect(find.widgetWithText(FilledButton, strings.builtInPromptAdd),
          findsWidgets);

      await tester.tap(
        find.widgetWithText(FilledButton, strings.builtInPromptAdd).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(strings.builtInPromptAlreadyAdded), findsOneWidget);
      expect(
        ProviderScope.containerOf(
          tester.element(find.byType(_AssistantDialogTestHarness)),
        ).read(assistantProvider).single.name,
        firstPrompt.name,
      );
    });

    testWidgets('existing built-in assistant can be opened from the market', (
      tester,
    ) async {
      await tester.pumpWidget(createTestApp(assistants: []));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      container.read(assistantProvider.notifier).createAssistant(
            name: '我的通用助手',
            prompt: 'P1',
            builtInPromptId: 'general',
          );
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();

      expect(find.text('已添加'), findsOneWidget);
      await tester.tap(find.text('已添加'));
      await tester.pumpAndSettle();
      expect(find.text('创建副本'), findsOneWidget);
      expect(find.text('我的通用助手'), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, '创建副本'));
      await tester.pumpAndSettle();
      final assistants = container.read(assistantProvider);
      expect(assistants, hasLength(2));
      expect(
        assistants.where((a) => a.builtInPromptId == 'general'),
        hasLength(1),
      );
      expect(assistants.where((a) => a.builtInPromptId == null), hasLength(1));
    });

    testWidgets('tapping an added row previews an explicit copy',
        (tester) async {
      await tester.pumpWidget(createTestApp(assistants: []));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      container.read(assistantProvider.notifier).createAssistant(
            name: '我的通用助手',
            prompt: 'P1',
            builtInPromptId: 'general',
          );
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();
      final prompt = _firstLocalizedPrompt(tester);

      await tester.tap(find.text(prompt.name).first);
      await tester.pumpAndSettle();
      expect(find.text('创建副本'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '添加助手'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, '创建副本'));
      await tester.pumpAndSettle();
      final assistants = container.read(assistantProvider);
      expect(assistants, hasLength(2));
      expect(
        assistants.where((assistant) => assistant.builtInPromptId == 'general'),
        hasLength(1),
      );
      expect(
        assistants.where((assistant) => assistant.builtInPromptId == null),
        hasLength(1),
      );
    });

    testWidgets('preview keeps retry visible after a failed save',
        (tester) async {
      var persistCount = 0;
      final notifier = AssistantsNotifier(
        persistOverride: (_) async => ++persistCount > 1,
      );
      await tester.pumpWidget(createTestApp(assistantNotifier: notifier));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final strings = AppLocalizations.of(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      )!;
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();
      final prompt = _firstLocalizedPrompt(tester);
      await tester.tap(find.text(prompt.name).first);
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(FilledButton, strings.builtInPromptAddAssistant),
      );
      await tester.pumpAndSettle();
      expect(find.text(strings.builtInPromptAddFailed), findsOneWidget);
      expect(container.read(assistantProvider), isEmpty);

      await tester.tap(
        find.widgetWithText(FilledButton, strings.builtInPromptAddAssistant),
      );
      await tester.pumpAndSettle();
      expect(container.read(assistantProvider), hasLength(1));
      expect(find.text(strings.builtInPromptAddFailed), findsNothing);
    });

    testWidgets('added snackbar action switches to the new assistant', (
      tester,
    ) async {
      Assistant? selectedAssistant;
      await tester.pumpWidget(
        createTestApp(
          assistants: [],
          onGoToChat: (assistant) async {
            selectedAssistant = assistant;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();
      final prompt = _firstLocalizedPrompt(tester);
      await tester.tap(find.widgetWithText(FilledButton, '添加').first);
      await tester.pumpAndSettle();

      expect(find.text('已添加${prompt.name}'), findsOneWidget);
      final strings = AppLocalizations.of(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      )!;
      await tester.tap(find.text(strings.assistantGoToChat));
      await tester.pumpAndSettle();
      expect(selectedAssistant?.builtInPromptId, prompt.id);
      expect(find.text('助手列表'), findsOneWidget);
      expect(find.text('添加助手'), findsNothing);
    });

    testWidgets('rapid double tap on 添加助手 does not import twice', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手1', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open the market dialog and the detail panel of the first prompt
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.article_outlined));
      await tester.pumpAndSettle();
      final firstPrompt = _firstLocalizedPrompt(tester);
      await tester.tap(find.text(firstPrompt.name).first);
      await tester.pumpAndSettle();

      // Invoke the import action twice in a row (as a rapid double-tap
      // would). The second invocation must be a no-op — without the
      // re-entrancy guard it would import twice and pop the page beneath
      // the dialogs.
      final importButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '添加助手'),
      );
      importButton.onPressed!();
      await tester.pump(const Duration(milliseconds: 100));
      importButton.onPressed!();
      await tester.pumpAndSettle();

      // Exactly one assistant was created and the market remains open
      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final imported = container
          .read(assistantProvider)
          .where((a) => a.name == firstPrompt.name);
      expect(imported.length, 1);
      expect(find.text('添加助手'), findsOneWidget);
      // The assistant dialog host remains on screen
      expect(find.text('助手列表'), findsOneWidget);
    });

    testWidgets('closing dialog via X button does not create any assistant', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '现有助手', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open dialog
      await tester.tap(find.byIcon(Icons.storefront));
      await tester.pumpAndSettle();

      // Close using the X (close) icon button
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Dialog should be closed
      expect(find.text('添加助手'), findsNothing);
      // Original assistant should still be there
      expect(find.text('现有助手'), findsOneWidget);
    });
  });

  group('AssistantAvatar in assistant dialogs', () {
    testWidgets('create dialog has emoji picker and no image toggle', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '测试助手', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Tap the add button in the app bar to open create dialog
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();

      // The emoji picker now lives behind the small emoji square in the
      // dialog (only opened on tap), so no picker content is shown by
      // default. But there should be no image-avatar options either.
      expect(find.text('图片'), findsNothing);
      expect(find.text('头像图片URL（可选）'), findsNothing);

      // The dialog should still have basic fields
      expect(find.text('助手名称'), findsOneWidget);
    });

    testWidgets('⋮ menu 编辑 opens combined dialog with tab bar', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // 用卡片右上角 ⋮ 按钮打开菜单
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      // Tap 编辑
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // Should show dialog with tab bar
      expect(find.text('助手名称'), findsOneWidget);
      expect(find.text('系统提示词'), findsOneWidget);
      // Advanced options start collapsed on the single editor page.
      expect(find.text('参数设置'), findsOneWidget);
      // On the first tab (基本设置), should NOT see parameter settings
      expect(find.text('温度 (Temperature)'), findsNothing);
      expect(find.text('流式输出 (Stream Output)'), findsNothing);
      // Save button should be there
      expect(find.text('保存'), findsOneWidget);
    });

    testWidgets('expanding advanced settings shows model parameters',
        (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [
            Assistant(
              name: '助手参数',
              prompt: 'P1',
              emoji: '🤖',
              settings: AssistantSettings.defaults(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Open edit dialog
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // Expand the advanced settings section.
      await tester.ensureVisible(find.text('参数设置'));
      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      // Should see model parameters
      expect(find.text('温度 (Temperature)'), findsOneWidget);
      expect(find.text('流式输出'), findsOneWidget);
      expect(find.text('Top P'), findsOneWidget);
      expect(find.text('最大 Token 数'), findsOneWidget);
      expect(find.text('频率惩罚'), findsOneWidget);
      expect(find.text('存在惩罚'), findsOneWidget);
      expect(find.text('随机种子'), findsOneWidget);
      expect(find.text('联网搜索'), findsOneWidget);
      expect(find.text('自定义参数'), findsOneWidget);
    });

    testWidgets(
      'German custom-parameter heading stays accessible beside its action at large text',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.view.platformDispatcher.textScaleFactorTestValue = 1.8;
        addTearDown(
          tester.view.platformDispatcher.clearTextScaleFactorTestValue,
        );
        const parameterName = 'very_long_parameter_name_for_layout';
        await tester.pumpWidget(
          createTestApp(
            locale: const Locale('de'),
            assistants: [
              Assistant(
                name: 'Layout assistant',
                prompt: 'P1',
                settings: AssistantSettings(
                  enableTemperature: true,
                  enableTopP: true,
                  enableMaxTokens: true,
                  enableMaxToolCalls: true,
                  enableFrequencyPenalty: true,
                  enablePresencePenalty: true,
                  enableSeed: true,
                  seed: 73214,
                  customParameters: [
                    CustomParameter(
                      name: parameterName,
                      type: 'string',
                      value: 'a long value to demonstrate natural wrapping',
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bearbeiten'));
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(_AssistantDialogTestHarness)),
        )!;
        await tester.ensureVisible(find.text(l10n.assistantParametersTab));
        await tester.tap(find.text(l10n.assistantParametersTab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        final heading = find.text('Benutzerdefinierte Parameter');
        final headingRow =
            find.ancestor(of: heading, matching: find.byType(Row)).first;
        expect(
          tester.getSize(heading).width,
          greaterThan(tester.getSize(headingRow).width * 0.6),
        );
        await tester.binding.setSurfaceSize(const Size(320, 640));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(
          find.textContaining('Wenn aktiviert, haben Assistentenparameter'),
          findsNothing,
        );
        expect(find.text('Benutzerdefinierte Parameter'), findsOneWidget);
        expect(find.text(parameterName), findsOneWidget);

        expect(
          tester.getSize(find.text('Benutzerdefinierte Parameter')).height,
          lessThan(44),
        );
        expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
        expect(
          find.textContaining('a long value to demonstrate natural wrapping'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'editor shows defaults summary and a collapsed advanced section',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
          ),
        );
        await tester.pumpAndSettle();

        // 用卡片右上角 ⋮ 按钮打开菜单
        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();

        // Tap 编辑
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();

        expect(find.text('能力'), findsOneWidget);
        expect(find.text('默认模型'), findsOneWidget);
        expect(find.text('默认启用工具'), findsWidgets);
        expect(find.byType(TabBar), findsNothing);
        expect(find.text('温度 (Temperature)'), findsNothing);
        expect(
          tester
              .getSize(
                find.byType(assistant_shared.AssistantEditorFields),
              )
              .width,
          lessThanOrEqualTo(600),
        );
      },
    );

    testWidgets(
      'tool output limit label and helper remain readable in a narrow panel',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        // ignore: invalid_use_of_visible_for_testing_member
        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              locale: const Locale('pt', 'BR'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: false),
                child: child!,
              ),
              home: Scaffold(
                body: AssistantDefaultsTab(
                  defaultModelName: null,
                  defaultModelId: null,
                  defaultProviderName: null,
                  defaultToolNames: null,
                  maxToolOutputChars: 5000,
                  enableMaxToolOutputChars: true,
                  onDefaultModelChanged: (_) {},
                  onDefaultToolsChanged: (_) {},
                  onEnableMaxToolOutputCharsChanged: (_) {},
                  onMaxToolOutputCharsChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(AssistantDefaultsTab)),
        )!;
        final field = find.byType(TextField);
        await tester.ensureVisible(field);
        await tester.pump();

        final label = find.byWidgetPredicate(
          (widget) =>
              widget is ConstrainedText &&
              widget.data == l10n.assistantMaxCharacters,
        );
        expect(label, findsOneWidget);
        final helper = find.text(l10n.assistantCharactersNotTokens);
        expect(helper, findsOneWidget);
        expect(tester.widget<TextField>(field).controller!.text, '5000');
        expect(tester.takeException(), isNull);

        await tester.tap(field);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.enterText(field, '');
        await tester.pump();
        expect(find.text(l10n.assistantCharactersNotTokens), findsOneWidget);
        await tester.enterText(field, '999999');
        await tester.pump();
        expect(
          find.text(l10n.assistantCharacterRange('100', '100000')),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(helper, findsNothing);
        await tester.enterText(field, '1200');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.text(l10n.assistantCharacterRange('100', '100000')),
          findsNothing,
        );
        expect(find.text(l10n.assistantCharactersNotTokens), findsOneWidget);
        expect(tester.takeException(), isNull);

        tester.platformDispatcher.textScaleFactorTestValue = 3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pump();
        await tester.ensureVisible(field);
        await tester.pump();
        expect(helper, findsOneWidget);
        final helperContext = tester.element(helper);
        final helperWidget = tester.widget<Text>(helper);
        expect(
          helperWidget.maxLines,
          isNull,
          reason: 'The Material helper must not carry a fixed line limit.',
        );
        final helperPainter = TextPainter(
          text: TextSpan(
            text: l10n.assistantCharactersNotTokens,
            style: DefaultTextStyle.of(helperContext)
                .style
                .merge(helperWidget.style),
          ),
          textDirection: Directionality.of(helperContext),
          textScaler: MediaQuery.textScalerOf(helperContext),
        )..layout(maxWidth: tester.getSize(helper).width);
        expect(
          helperPainter.computeLineMetrics().length,
          greaterThan(2),
          reason: 'The full localized helper must wrap beyond two lines.',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'assistant defaults preview heading stays within its icon row',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final (locale, textScale, expectsMotion) in [
          (const Locale('zh', 'CN'), 1.0, false),
          (const Locale('pt', 'BR'), 1.0, true),
          (const Locale('pt', 'BR'), 2.0, true),
        ]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                assistantProvider.overrideWith((ref) {
                  final notifier = AssistantsNotifier();
                  notifier.createAssistant(name: '助手编辑', prompt: 'P1');
                  return notifier;
                }),
              ],
              child: MaterialApp(
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: false,
                  ),
                  child: child!,
                ),
                home: const _AssistantDialogTestHarness(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final selectionL10n = AppLocalizations.of(
            tester.element(find.byType(_AssistantDialogTestHarness)),
          )!;
          await tester.tap(find.byIcon(Icons.more_vert).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(selectionL10n.actionEdit));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
              find.text(selectionL10n.assistantDefaultModelTitle).first);
          await tester
              .tap(find.text(selectionL10n.assistantDefaultModelTitle).first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          final title = AppLocalizations.of(
            tester.element(find.byType(AssistantDefaultsTab)),
          )!
              .assistantNewConversationPreview;
          final heading = find.byWidgetPredicate(
            (widget) => widget is ConstrainedText && widget.data == title,
          );
          expect(heading, findsOneWidget);
          await tester.ensureVisible(heading);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          final headingText = find.descendant(
            of: heading,
            matching: find.text(title),
          );
          expect(headingText, findsOneWidget);
          expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
          expect(tester.takeException(), isNull);

          final headingBox = tester.getRect(heading);
          final iconBox = tester.getRect(
            find.byIcon(Icons.visibility_outlined),
          );
          final headingContext = tester.element(heading);
          final headingStyle = DefaultTextStyle.of(headingContext)
              .style
              .merge(tester.widget<ConstrainedText>(heading).style);
          final headingMeasure = TextPainter(
            text: TextSpan(text: title, style: headingStyle),
            textDirection: Directionality.of(headingContext),
            locale: Localizations.maybeLocaleOf(headingContext),
            textScaler: MediaQuery.textScalerOf(headingContext),
            maxLines: 1,
          )..layout(maxWidth: headingBox.width);
          expect(headingMeasure.didExceedMaxLines, expectsMotion);
          if (!expectsMotion) {
            expect(
              headingBox.width - headingMeasure.width,
              greaterThan(1),
              reason: 'A fitting localized heading needs rasterization slack.',
            );
          }
          expect(headingBox.left, greaterThanOrEqualTo(iconBox.right));
          expect(headingBox.right, lessThanOrEqualTo(304));
          expect(
            find.text(selectionL10n.assistantDefaultModelTitle),
            findsWidgets,
          );
          expect(
            find.text(selectionL10n.assistantDefaultToolsTitle),
            findsWidgets,
          );
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(milliseconds: 250));
          if (expectsMotion) {
            expect(
              find.descendant(of: heading, matching: find.byType(ClipRect)),
              findsOneWidget,
            );
            expect(tester.getRect(headingText).left, isNot(headingBox.left));
          } else {
            expect(tester.getRect(headingText).left, headingBox.left);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    testWidgets('默认设置 tab shows default model selector and tool switches', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open edit dialog
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // Switch to 默认设置 tab
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();
      expect(find.byType(AssistantDefaultsTab), findsOneWidget);

      // Model section + empty state (no LLM config in test env) — the
      // not-set option is still shown and is the effective selection
      // (radio tile + 效果预览 summary each show the label)
      expect(find.text('默认模型'), findsWidgets);
      expect(find.textContaining('暂无可用模型'), findsOneWidget);
      expect(find.text('暂不设置'), findsWidgets);

      // Tool section lists the built-in tools with switches
      expect(find.text('默认启用工具'), findsWidgets);
      expect(find.text('web_search'), findsOneWidget);
      expect(find.text('todowrite'), findsOneWidget);
      expect(find.text('brave_web_search'), findsOneWidget);

      // 从未配置默认工具的助手：tab 显示全部工具开启（与新建话题自动启用
      // 全部工具的旧行为一致），而不是误导性地显示全部关闭。
      expect(find.textContaining('尚未配置默认工具'), findsWidgets);
      for (final toolName in ['web_search', 'todowrite', 'brave_web_search']) {
        final tile = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, toolName),
        );
        expect(tile.value, isTrue, reason: '未配置默认工具时，工具开关应显示为开启（$toolName）');
      }

      // 效果预览卡反映生效行为：全部自动启用 + 暂不设置
      expect(find.text('新建话题效果'), findsOneWidget);
      expect(find.text('暂不设置'), findsWidgets);
      expect(find.text('全部自动启用（未配置）'), findsOneWidget);
      // Preview labels share a finite row with their right-aligned values.
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is ConstrainedText &&
              (widget.data == '模型' || widget.data == '工具'),
        ),
        findsNWidgets(2),
      );

      // 头部右侧始终提供批量操作按钮；未配置时"全部启用"没有意义
      // （当前已自动启用全部），不显示；"取消配置"按钮已移除。
      expect(find.text('全部启用'), findsNothing);
      expect(find.text('全部关闭'), findsOneWidget);
      expect(find.text('取消配置（自动启用全部）'), findsNothing);
    });

    testWidgets('默认设置 tab 显示工具结果截断（默认开启，5000 字符）', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      // 截断区块在工具列表下方，需要滚动到可见
      await tester.ensureVisible(find.text('工具结果截断'));
      await tester.pumpAndSettle();

      // 默认开启：开关 on，副标题显示当前上限（字符数，非 token）
      expect(find.text('工具结果截断'), findsOneWidget);
      expect(find.text('启用截断'), findsOneWidget);
      expect(find.text('超长结果将截断至 5000 个字符'), findsOneWidget);
      final tile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, '启用截断'),
      );
      expect(tile.value, isTrue, reason: '截断默认开启');

      // 长度输入框：label 明确"最大字符数"，helper 强调单位是字符
      final lengthField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.keyboardType == TextInputType.number &&
            w.decoration?.label != null,
      );
      expect(lengthField, findsOneWidget, reason: '必须标明字符单位，避免被误认为 token');
      expect(find.text('最大字符数'), findsOneWidget);
      expect(find.text('单位：字符（不是 token）'), findsOneWidget);
      expect(tester.widget<TextField>(lengthField).controller?.text, '5000');
    });

    testWidgets('关闭截断开关：输入框隐藏，保存后完整发送', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('工具结果截断'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('启用截断'));
      await tester.pump(const Duration(milliseconds: 500));

      // 关闭后：副标题变为"不截断"，长度输入框隐藏
      expect(find.text('完整发送（模型输入不截断）'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.keyboardType == TextInputType.number &&
              w.decoration?.label != null,
        ),
        findsNothing,
      );

      // 保存：设置持久化为"关闭截断"
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final settings = container.read(assistantProvider).single.settings;
      expect(settings.enableMaxToolOutputChars, isFalse);
      expect(settings.maxToolOutputChars, 5000, reason: '关闭截断时长度值保留（重新开启时恢复）');
    });

    testWidgets('手动修改截断长度并保存', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('工具结果截断'));
      await tester.pumpAndSettle();

      final lengthField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.keyboardType == TextInputType.number &&
            w.decoration?.label != null,
      );
      await tester.enterText(lengthField, '8000');
      await tester.pump();
      // 副标题即时反映新上限
      expect(find.text('超长结果将截断至 8000 个字符'), findsOneWidget);

      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final settings = container.read(assistantProvider).single.settings;
      expect(settings.maxToolOutputChars, 8000);
      expect(settings.enableMaxToolOutputChars, isTrue);
    });

    testWidgets('越界长度就地报错，不落库（显示值 ≠ 生效值被拦截）', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('工具结果截断'));
      await tester.pumpAndSettle();

      final lengthField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.keyboardType == TextInputType.number &&
            w.decoration?.label != null,
      );
      // 超过最大有效范围（100000）：立即报错、不写入 vars
      // （短于 3 位的输入可能是合法值的中间态，如 "120"，不报错）
      await tester.enterText(lengthField, '5000000');
      await tester.pump();
      expect(
        find.text('有效范围：100–100000 个字符'),
        findsOneWidget,
        reason: '越界输入必须就地提示有效范围',
      );
      // 副标题仍显示生效值（未写入 vars）
      expect(find.text('超长结果将截断至 5000 个字符'), findsOneWidget);

      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final settings = container.read(assistantProvider).single.settings;
      expect(settings.maxToolOutputChars, 5000, reason: '非法输入不落库：保存的必是生效值');
    });

    testWidgets(
        '从未配置的助手切换任一工具后保存，新话题严格使用该集合（回归：'
        'tab 显示全关但新话题全开的误导）', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手编辑', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Open edit dialog
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // Switch to 默认设置 tab
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      // 从未配置 → 全部开启；关闭 todowrite 即产生显式配置
      final todowriteSwitch = find.widgetWithText(SwitchListTile, 'todowrite');
      await tester.ensureVisible(todowriteSwitch);
      await tester.pumpAndSettle();
      await tester.tap(todowriteSwitch);
      await tester.pump(const Duration(milliseconds: 500));

      // Save
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final assistant = container.read(assistantProvider).single;
      expect(
        assistant.defaultToolNames,
        isNotNull,
        reason: '切换过工具后保存即视为已配置默认工具',
      );
      expect(assistant.defaultToolNames, isNot(contains('todowrite')));
      expect(assistant.defaultToolNames, contains('web_search'));
    });

    testWidgets('已配置为空（全部关闭）的助手，默认设置 tab 显示全部工具关闭', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantProvider.overrideWith((ref) {
              final notifier = AssistantsNotifier();
              final assistant = notifier.createAssistant(
                name: '助手编辑',
                prompt: 'P1',
              );
              // 显式配置"全部关闭"（空集合 = 已配置）。
              notifier.updateAssistantDefaults(
                id: assistant.id,
                defaultToolNames: {},
              );
              return notifier;
            }),
          ],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      // 配置过空集合 → 开关全部关闭，说明文字用"已配置"措辞
      expect(find.text('已关闭的工具不会在新话题中自动启用。'), findsOneWidget);
      for (final toolName in ['web_search', 'todowrite', 'brave_web_search']) {
        final tile = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, toolName),
        );
        expect(tile.value, isFalse, reason: '已配置默认工具为空时，开关应显示为关闭（$toolName）');
      }
      expect(find.textContaining('已启用 0 /'), findsWidgets);
    });

    testWidgets(
        '默认模型已失效（从供应商配置中删除）时：tab 退化为暂不设置，'
        '保存后自动清除失效记录', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantProvider.overrideWith((ref) {
              final notifier = AssistantsNotifier();
              final assistant = notifier.createAssistant(
                name: '助手编辑',
                prompt: 'P1',
              );
              // 记录一个已不存在的模型（provider_entries 未配置任何 LLM）。
              notifier.updateAssistantDefaults(
                id: assistant.id,
                defaultModelName: 'removed-model | OpenAI',
              );
              return notifier;
            }),
          ],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      // 失效的模型名不出现，生效状态退化为"暂不设置"
      expect(
        find.descendant(
          of: find.byType(AssistantDefaultsTab),
          matching: find.text('removed-model | OpenAI'),
        ),
        findsNothing,
      );
      expect(find.text('暂不设置'), findsWidgets);

      // 未触碰模型选择直接保存 → 失效记录被清除（避免同名模型重新
      // 添加后旧的默认值悄悄复活）
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final assistant = container.read(assistantProvider).single;
      expect(assistant.defaultModelName, isNull);
    });

    testWidgets(
        '同名模型（不同供应商配置）只显示一个单选选项，不触发 RadioGroup '
        '重复 value 崩溃', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {
            'id': 'test_llm',
            'type': 'llm',
            'name': 'LLM供应商',
            'configs': [
              {
                'providerName': 'OpenAI',
                'host': 'https://api.openai.com/v1',
                'key': 'test-key',
                'models': [
                  {'name': 'gpt-4o', 'modelId': 'gpt-4o'},
                ],
              },
              {
                'providerName': 'OpenAI',
                'host': 'https://api.openai.com/v1',
                'key': 'test-key-2',
                // 与上面同显示名（'gpt-4o | OpenAI'）——必须去重。
                'models': [
                  {'name': 'gpt-4o', 'modelId': 'gpt-4o'},
                  {'name': 'claude-3.5-sonnet', 'modelId': 'claude-3.5-sonnet'},
                ],
              },
            ],
          },
        ]),
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith(
              (ref) => _loadedProviderEntries([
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
                      ],
                    ),
                    ProviderConfigItem(
                      providerName: 'OpenAI',
                      host: 'https://api.openai.com/v1',
                      key: 'test-key-2',
                      // 与上面同显示名（gpt-4o | OpenAI）——必须去重。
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
              ]),
            ),
            assistantProvider.overrideWith((ref) {
              final notifier = AssistantsNotifier();
              notifier.createAssistant(name: '助手编辑', prompt: 'P1');
              return notifier;
            }),
          ],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      // 重复的显示名只渲染一次（暂不设置 + 2 个唯一模型）
      expect(find.text('gpt-4o | OpenAI'), findsOneWidget);
      expect(find.text('claude-3.5-sonnet | OpenAI'), findsOneWidget);

      // 选中后保存正常写入
      await tester.tap(find.text('gpt-4o | OpenAI'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final assistant = container.read(assistantProvider).single;
      expect(assistant.defaultModelName, 'gpt-4o | OpenAI');
    });

    testWidgets('手机宽度下默认设置 tab 不溢出（标题行按钮自动换行）', (tester) async {
      // 360dp 手机宽度 + 系统字体缩放 2.0，最严苛的常见布局场景
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith(
              (ref) => _loadedProviderEntries([
                ProviderEntry(
                  id: 'builtin_mcp',
                  type: 'mcp',
                  name: 'MCP供应商',
                ),
              ]),
            ),
            assistantProvider.overrideWith((ref) {
              final notifier = AssistantsNotifier();
              final assistant = notifier.createAssistant(
                name: '助手编辑',
                prompt: 'P1',
              );
              // 已配置状态 → 两个批量按钮出现在标题行右侧，最容易溢出
              notifier.updateAssistantDefaults(
                id: assistant.id,
                defaultToolNames: {'web_search', 'todowrite'},
              );
              return notifier;
            }),
          ],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // The compact capability row opens defaults directly.
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      // Wait for the tab transition without waiting on looping labels.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // 打开即渲染两个批量按钮；同时检查 RenderFlex 溢出
      expect(find.text('全部启用'), findsOneWidget);
      expect(find.text('全部关闭'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('默认设置 tab saves default model and default tools', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {
            'id': 'test_llm',
            'type': 'llm',
            'name': 'LLM供应商',
            'configs': [
              {
                'providerName': 'OpenAI',
                'host': 'https://api.openai.com/v1',
                'key': 'test-key',
                'models': [
                  {'name': 'gpt-4o', 'modelId': 'gpt-4o'},
                  {'name': 'claude-3.5-sonnet', 'modelId': 'claude-3.5-sonnet'},
                ],
              },
            ],
          },
        ]),
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith(
              (ref) => _loadedProviderEntries([
                ProviderEntry(
                  id: 'builtin_mcp',
                  type: 'mcp',
                  name: 'MCP供应商',
                ),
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
              ]),
            ),
            assistantProvider.overrideWith((ref) {
              final notifier = AssistantsNotifier();
              notifier.createAssistant(name: '助手编辑', prompt: 'P1');
              return notifier;
            }),
          ],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Open edit dialog
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // Switch to 默认设置 tab
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      // Model selector lists the available models (radio tile + summary)
      expect(find.text('暂不设置'), findsWidgets);
      expect(find.text('gpt-4o | OpenAI'), findsOneWidget);
      expect(find.text('claude-3.5-sonnet | OpenAI'), findsOneWidget);

      // Select a default model and disable one tool (从未配置 → 默认全部开启，
      // 关闭 todowrite 得到显式集合）
      await tester.tap(find.text('gpt-4o | OpenAI'));
      await tester.pump(const Duration(milliseconds: 500));
      final todowriteSwitch = find.widgetWithText(SwitchListTile, 'todowrite');
      await tester.ensureVisible(todowriteSwitch);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(todowriteSwitch);
      await tester.pump(const Duration(milliseconds: 500));

      // Save
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      // The assistant now carries the defaults
      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final assistant = container.read(assistantProvider).single;
      expect(assistant.defaultModelName, 'gpt-4o | OpenAI');
      expect(assistant.defaultToolNames, contains('web_search'));
      expect(assistant.defaultToolNames, isNot(contains('todowrite')));
    });

    testWidgets(
        '默认设置 tab 的模型列表按对话页底部模型选择器的保存顺序（model_order）'
        '排序，而不是按供应商配置的添加顺序', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {
            'id': 'test_llm',
            'type': 'llm',
            'name': 'LLM供应商',
            'configs': [
              {
                'providerName': 'OpenAI',
                'host': 'https://api.openai.com/v1',
                'key': 'test-key',
                'models': [
                  {'name': 'gpt-4o', 'modelId': 'gpt-4o'},
                  {'name': 'claude-3.5-sonnet', 'modelId': 'claude-3.5-sonnet'},
                  {'name': 'gemini-2.0-flash', 'modelId': 'gemini-2.0-flash'},
                ],
              },
            ],
          },
        ]),
        // 对话页底部模型选择器里保存的全局拖动顺序（与配置添加顺序相反，
        // 且只覆盖其中两个模型）。
        'model_order': ['claude-3.5-sonnet | OpenAI', 'gpt-4o | OpenAI'],
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith(
              (ref) => _loadedProviderEntries([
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
                        ModelConfig(
                          name: 'gemini-2.0-flash',
                          modelId: 'gemini-2.0-flash',
                        ),
                      ],
                    ),
                  ],
                ),
              ]),
            ),
            assistantProvider.overrideWith((ref) {
              final notifier = AssistantsNotifier();
              notifier.createAssistant(name: '助手编辑', prompt: 'P1');
              return notifier;
            }),
          ],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Open edit dialog
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // Switch to 默认设置 tab
      await tester.ensureVisible(find.text('默认模型').first);
      await tester.tap(find.text('默认模型').first);
      await tester.pumpAndSettle();

      // 已保存顺序中的模型按保存顺序排在前，未保存的模型按原顺序追加在末尾：
      // 期望 claude → gpt-4o → gemini（而非配置添加顺序 gpt-4o → claude → gemini）。
      final claudeY =
          tester.getCenter(find.text('claude-3.5-sonnet | OpenAI')).dy;
      final gptY = tester.getCenter(find.text('gpt-4o | OpenAI')).dy;
      final geminiY =
          tester.getCenter(find.text('gemini-2.0-flash | OpenAI')).dy;
      expect(
        claudeY,
        lessThan(gptY),
        reason: '保存顺序（model_order）中的模型应排在配置添加顺序之前',
      );
      expect(gptY, lessThan(geminiY), reason: '未出现在保存顺序中的新模型按原顺序追加在末尾');
    });

    testWidgets(
        'saving the dialog without touching 默认设置 keeps defaults '
        'unconfigured', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantProvider.overrideWith((ref) {
              final notifier = AssistantsNotifier();
              notifier.createAssistant(name: '助手编辑', prompt: 'P1');
              return notifier;
            }),
          ],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Open edit dialog and change ONLY the name (默认设置 tab untouched)
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '新名称');
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_AssistantDialogTestHarness)),
      );
      final assistant = container.read(assistantProvider).single;
      expect(assistant.name, '新名称');
      expect(assistant.defaultModelName, isNull);
      expect(
        assistant.defaultToolNames,
        isNull,
        reason: '未触碰默认设置 tab 的保存（如仅改名）不得把助手标记为'
            '"已配置默认工具"——否则新话题会从自动启用全部工具变成全部关闭',
      );
    });

    testWidgets('editing while skills are disabled preserves owner skill IDs', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      const ownerSkill = LocalSkill(
        id: 'assistant-source-skill',
        name: 'Source skill',
        description: '',
        body: 'Instructions.',
      );
      const ownerSkillId = 'assistant-source-skill';
      final notifier = AssistantsNotifier();
      notifier.createAssistant(
        name: 'Remote assistant',
        prompt: 'P1',
        skills: const [ownerSkill],
        skillIds: const [ownerSkillId],
      );
      await CapabilityPermissionStore.instance.write(
        const CapabilityPermissions(skillsEnabled: false),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [assistantProvider.overrideWith((ref) => notifier)],
          child: _localizedAssistantDialogApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Renamed assistant');
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(notifier.state.single.name, 'Renamed assistant');
      expect(notifier.state.single.skillIds, [ownerSkill.id]);
    });

    testWidgets('⋮ menu 删除 shows confirmation dialog', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手删除', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Verify assistant exists
      expect(find.text('助手删除'), findsOneWidget);

      // 用卡片右上角 ⋮ 按钮打开菜单
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      // Tap 删除
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      // Should show confirmation dialog
      expect(find.text('删除助手'), findsOneWidget);
      expect(find.text('确定要删除助手“助手删除”吗？此操作无法撤销。'), findsOneWidget);
      // Should have cancel and delete buttons
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
    });

    testWidgets('confirming delete removes assistant from the list', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '要删除的助手', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Verify assistant exists before deletion
      expect(find.text('要删除的助手'), findsOneWidget);

      // 用卡片右上角 ⋮ 按钮打开菜单
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      // Tap 删除
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      // Confirm delete
      await tester.tap(find.text('删除').last);
      await tester.pumpAndSettle();

      // Assistant should be removed
      expect(find.text('要删除的助手'), findsNothing);
      // Should show empty state
      expect(
          find.text(AppLocalizations.of(
            tester.element(find.byType(_AssistantDialogTestHarness)),
          )!
              .assistantEmptyState),
          findsOneWidget);
    });

    testWidgets('cancelling delete keeps assistant in grid', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '保留的助手', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // Verify assistant exists
      expect(find.text('保留的助手'), findsOneWidget);

      // 用卡片右上角 ⋮ 按钮打开菜单
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      // Tap 删除
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      // Cancel delete
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // Assistant should still exist
      expect(find.text('保留的助手'), findsOneWidget);
    });

    testWidgets('combined dialog has a collapsed advanced section', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手测试', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // 用卡片右上角 ⋮ 按钮打开菜单
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      // Tap 编辑
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      expect(find.text('参数设置'), findsOneWidget);
      expect(find.text('温度 (Temperature)'), findsNothing);
    });

    testWidgets(
        '参数设置 shows inheritance on each row without a misleading off hint',
        (tester) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [Assistant(name: '助手测试', prompt: 'P1', emoji: '🤖')],
        ),
      );
      await tester.pumpAndSettle();

      // 用卡片右上角 ⋮ 按钮打开菜单
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      // Tap 编辑
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // The old info box is gone from both tabs.
      expect(find.text('助手的参数开关打开时覆盖模型参数；关闭时使用模型参数。'), findsNothing);

      // Switch to 参数设置 tab.
      await tester.ensureVisible(find.text('参数设置'));
      await tester.tap(find.text('参数设置'));
      await tester.pumpAndSettle();

      expect(find.text('启用时助手参数会覆盖模型参数；关闭时使用模型参数。'), findsNothing);
      expect(find.textContaining('top_p · 1.0'), findsOneWidget);
      expect(find.textContaining('max_tokens · 65536'), findsOneWidget);
    });

    testWidgets(
      'assistant reasoning controls persist sparse overrides only after edits',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            assistants: [
              Assistant(
                name: '推理助手',
                prompt: 'P1',
                emoji: '🤖',
                settings: AssistantSettings(
                  reasoningParams: [
                    ReasoningParam(
                      paramName: 'reasoning_effort',
                      isEffortParam: true,
                      enabled: false,
                      options: const ['low', 'high'],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('参数设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('参数设置'));
        await tester.pumpAndSettle();
        expect(find.text('推理开关'), findsWidgets);
        expect(find.text('推理力度'), findsOneWidget);
        expect(
          find.textContaining('reasoning_effort · Low, High'),
          findsOneWidget,
        );
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        final saved = tester.element(find.byType(_AssistantDialogTestHarness));
        final state = ProviderScope.containerOf(saved)
            .read(assistantProvider)
            .single
            .settings;
        expect(state.reasoningParams.single.paramName, 'reasoning_effort');
        expect(
          state.llmParamOverrides,
          isEmpty,
          reason:
              'opening and saving must not pin inherited assistant settings',
        );
      },
    );

    testWidgets('combined dialog save button updates assistant', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          assistants: [
            Assistant(
              name: '原名',
              prompt: '旧提示词',
              emoji: '🤖',
              description: '旧描述',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // 用卡片右上角 ⋮ 按钮打开菜单
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      // Tap 编辑 to open combined dialog
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      // Find name field and change it - use the first TextField
      final nameField = find.widgetWithText(TextField, '原名');
      await tester.tap(nameField);
      await tester.enterText(nameField, '新名');
      await tester.pumpAndSettle();

      // Save
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      // The assistant list should show the new name
      expect(find.text('新名'), findsOneWidget);
      expect(find.text('原名'), findsNothing);
    });
  });
}

class _AssistantDialogTestHarness extends ConsumerWidget {
  final Future<void> Function(Assistant assistant)? onGoToChat;

  const _AssistantDialogTestHarness({this.onGoToChat});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assistants = ref.watch(assistantProvider);
    final l = AppLocalizations.of(context)!;
    final selectedId = ref.read(selectedAssistantIdProvider) ??
        (assistants.isEmpty ? null : assistants.first.id);
    return Scaffold(
      appBar: AppBar(
        title: const Text('助手列表'),
        actions: [
          IconButton(
            tooltip: l.assistantMarketTooltip,
            icon: const Icon(Icons.storefront),
            onPressed: () => showBuiltInPromptSelector(
              context,
              ref,
              onGoToChat: onGoToChat,
            ),
          ),
          IconButton(
            tooltip: l.assistantCreateNew,
            icon: const Icon(Icons.add),
            onPressed: () => showCreateAssistantDialog(context, ref),
          ),
        ],
      ),
      body: assistants.isEmpty
          ? Center(child: Text(l.assistantEmptyState))
          : ListView(children: [
              for (final assistant in assistants)
                ListTile(
                  title: Text(assistant.name),
                  selected: assistant.id == selectedId,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (assistant.id == selectedId) const Icon(Icons.check),
                      IconButton(
                        tooltip: l.assistantMoreActions,
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => showContextualActionMenu(
                          context: context,
                          title: assistant.name,
                          actions: [
                            ContextualAction(
                              icon: Icons.edit_outlined,
                              label: l.imagePreviewEdit,
                              onPressed: () => showAssistantFullEditDialog(
                                  context, ref, assistant),
                            ),
                            if (!assistant.official)
                              ContextualAction(
                                icon: Icons.delete_outline,
                                label: l.fileManagerDelete,
                                destructive: true,
                                onPressed: () =>
                                    showDeleteAssistantConfirmation(
                                        context, ref, assistant),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  onTap: () => ref
                      .read(selectedAssistantIdProvider.notifier)
                      .state = assistant.id,
                ),
            ]),
    );
  }
}
