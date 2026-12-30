import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/assistant/skill_picker.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:stroom/services/intelligent_ui_skill.dart';
import 'package:stroom/services/builtin_skills.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('allowed IDs filter rows, controls, and returned selection', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final allowed = await SkillLibrary.instance.create(
      name: 'Allowed skill',
      body: 'Visible to this picker.',
    );
    final hidden = await SkillLibrary.instance.create(
      name: 'Private skill',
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

    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(result, [allowed.id]);
  });

  testWidgets('built-in skills can be manually selected only in the composer', (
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
    expect(find.text(kIntelligentUiSkillName), findsNothing);
    expect(find.text('Chemical Structure Drawing'), findsNothing);
  });

  testWidgets('locked IDs stay visible and cannot be changed', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Locked skill',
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
    final lockedTile = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Locked skill'),
    );
    expect(lockedTile.value, isTrue);
    expect(lockedTile.onChanged, isNull);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, [skill.id]);
  });
}
