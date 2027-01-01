import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/pages/assistant/skill_picker.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:stroom/services/intelligent_ui_skill.dart';
import 'package:stroom/services/builtin_skills.dart';
import 'package:stroom/services/capability_permissions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('allowed IDs filter rows, controls, and returned selection', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final allowed = await SkillLibrary.instance.create(
      name: 'Allowed skill',
      description: 'Visible in this picker.',
      body: 'Visible to this picker.',
    );
    final hidden = await SkillLibrary.instance.create(
      name: 'Private skill',
      description: 'Not shown in this picker.',
      body: 'Not visible to this picker.',
    );
    List<String>? result;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await SkillPicker.show(
                    context,
                    [hidden.id],
                    allowedIds: {allowed.id},
                  );
                },
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    expect(find.text('Allowed skill'), findsOneWidget);
    expect(find.text('Private skill'), findsNothing);
    expect(find.text('New skill'), findsNothing);
    expect(find.text('Manage skills'), findsNothing);

    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(result, [allowed.id]);
  });

  testWidgets(
      'built-in skills can be selected in assistant and composer pickers', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    List<String>? result;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await SkillPicker.show(
                    context,
                    const [],
                    allowedIds: result == null
                        ? {kIntelligentUiSkillId, kChemicalStructureSkillId}
                        : null,
                  );
                },
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    expect(find.text(kIntelligentUiSkillName), findsOneWidget);
    await tester.tap(find.text(kIntelligentUiSkillName));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chemical Structure Drawing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(result, [kIntelligentUiSkillId, kChemicalStructureSkillId]);
    await tester.tap(find.text("Open picker"));
    await tester.pumpAndSettle();
    expect(find.text(kIntelligentUiSkillName), findsOneWidget);
    expect(find.text('Chemical Structure Drawing'), findsOneWidget);
  });

  testWidgets(
      'global lock hides effective builtin state and refreshes on return', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final store = CapabilityPermissionStore.instance;
    await store.write(
      const CapabilityPermissions(skillsEnabled: false),
    );
    final custom = await SkillLibrary.instance.create(
      name: 'Custom locked skill',
      description: 'The global gate currently locks this skill.',
      body: 'Instructions.',
    );
    List<String>? result;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await SkillPicker.show(
                    context,
                    [
                      kIntelligentUiSkillId,
                      kChemicalStructureSkillId,
                      custom.id,
                      'missing-custom-skill',
                    ],
                    lockedIds: {
                      kIntelligentUiSkillId,
                      kChemicalStructureSkillId,
                      custom.id,
                    },
                    assistantName: 'Built-in assistant',
                    assistantEmoji: 'A',
                    onOpenGlobalSettings: () async {
                      await store.write(const CapabilityPermissions());
                      return <String>{};
                    },
                  );
                },
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOneWidget);
    expect(find.text('Disabled globally'), findsNWidgets(2));
    expect(
      tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .take(2)
          .every((tile) => !tile.value && tile.onChanged == null),
      isTrue,
    );
    final initiallyLockedCustom = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, custom.name),
    );
    expect(initiallyLockedCustom.value, isFalse);
    expect(initiallyLockedCustom.onChanged, isNull);
    expect(find.textContaining('missing-custom-skill'), findsOneWidget);
    await tester.tap(find.text('Capabilities'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .take(2)
          .every((tile) => tile.value && tile.onChanged != null),
      isTrue,
    );
    expect(find.text('3 selected'), findsOneWidget);
    final refreshedCustom = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, custom.name),
    );
    expect(refreshedCustom.value, isTrue);
    expect(refreshedCustom.onChanged, isNotNull);
    await tester.ensureVisible(
        find.widgetWithText(SwitchListTile, kIntelligentUiSkillName));
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
        result, [kChemicalStructureSkillId, custom.id, 'missing-custom-skill']);
  });

  testWidgets('assistant context exposes manage skills directly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await SkillLibrary.instance.create(
      name: 'Menu skill',
      description: 'A test menu skill.',
      body: 'Body',
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => SkillPicker.show(
                  context,
                  const [],
                  assistantName: 'Research assistant',
                  assistantEmoji: '🔎',
                ),
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Manage skills'), findsOneWidget);
    expect(find.text('Research assistant'), findsOneWidget);
    await tester.tap(find.byTooltip('Manage skills'));
    await tester.pumpAndSettle();
    expect(find.text('Manage skills'), findsOneWidget);
    expect(find.text('Menu skill'), findsNWidgets(2));
  });

  testWidgets('duplicating a legacy skill prompts for its required summary', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'local_skill_library_v1':
          '{"version":1,"skills":[{"id":"legacy-skill","name":"Legacy skill","description":"","body":"Existing instructions","revision":1}]}',
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => SkillPicker.manage(context),
                  child: const Text('Manage'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Manage'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Skill options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();

    final description = find.byType(TextField).at(2);
    expect(tester.widget<TextField>(description).controller!.text, isEmpty);
    expect(find.text('Create'), findsOneWidget);
    await tester.enterText(description, 'A description for the copied skill.');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Legacy skill copy'), findsOneWidget);
    expect(
      (await SkillLibrary.instance.list()).map((skill) => skill.description),
      ['', 'A description for the copied skill.'],
    );
  });

  testWidgets('locked IDs stay visible and cannot be changed', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Locked skill',
      description: 'Global permissions are currently off.',
      body: 'Global permissions are currently off.',
    );
    List<String>? result;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await SkillPicker.show(
                    context,
                    [skill.id],
                    lockedIds: {skill.id},
                  );
                },
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    final lockedTile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Locked skill'),
    );
    expect(lockedTile.value, isTrue);
    expect(lockedTile.onChanged, isNull);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, [skill.id]);
  });

  testWidgets('skill editor requires a description before saving', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    LocalSkill? created;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async =>
                  created = await SkillPicker.create(context),
              child: const Text('Create skill'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Create skill'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Create');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(find.text('A description is required.'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'A skill');
    await tester.enterText(fields.at(1), '   ');
    await tester.pump();
    expect(find.text('A description is required.'), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.enterText(fields.at(1), 'A useful summary.');
    await tester.enterText(fields.at(2), 'Instructions for this skill.');
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(created?.description, 'A useful summary.');
  });

  testWidgets('narrow editor adapts to the keyboard inset', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.viewInsets = FakeViewPadding.zero;
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => SkillPicker.create(context),
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byType(TextField).last);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow picker fits above the keyboard inset', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.viewInsets = FakeViewPadding.zero;
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => SkillPicker.show(context, const []),
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow RTL dark skill picker survives large text', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await SkillLibrary.instance.create(
      name: 'A very long skill name that should stay reachable',
      description:
          'A long supporting description that can wrap in the narrow dialog.',
      body: 'Instructions.',
    );
    await tester.binding.setSurfaceSize(const Size(320, 640));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar', 'SA'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.dark,
          ),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: const Size(320, 640),
            textScaler: const TextScaler.linear(1.8),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => SkillPicker.show(
                context,
                const [],
                assistantName: 'مساعد بحث طويل الاسم',
                assistantEmoji: '🌐',
              ),
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(
      find.text('A very long skill name that should stay reachable'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
