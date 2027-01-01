import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/capabilities_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:stroom/services/capability_permissions.dart';
import 'package:stroom/services/builtin_skills.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('wide capabilities page opens Intelligent UI in a detail pane', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await SkillLibrary.instance.create(
      name: 'Review Checklist',
      description: 'A small local skill.',
      body: 'Use the checklist before finishing.',
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CapabilitiesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('capabilities-detail-pane')), findsOneWidget);
    final intelligentUiRow = find
        .widgetWithText(
          ListTile,
          'Intelligent UI',
        )
        .first;
    expect(tester.widget<ListTile>(intelligentUiRow).selected, isTrue);
    final interactiveCards = tester.widgetList<Card>(
      find.ancestor(
        of: find.byType(SwitchListTile),
        matching: find.byType(Card),
      ),
    );
    expect(interactiveCards, isNotEmpty);
    expect(
      interactiveCards.every((card) => card.clipBehavior == Clip.antiAlias),
      isTrue,
    );
    expect(find.text('Intelligent UI'), findsWidgets);
    expect(find.textContaining('Create interactive charts'), findsOneWidget);
    expect(find.text('Review Checklist'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(CapabilitiesPage)),
    );
    final assistant = container.read(assistantProvider).first;
    await tester.tap(find.text('Chemical Structure Drawing'));
    await tester.pumpAndSettle();
    final chemicalSkillRow = find
        .widgetWithText(
          ListTile,
          'Chemical Structure Drawing',
        )
        .first;
    expect(tester.widget<ListTile>(chemicalSkillRow).selected, isTrue);
    final row = find.widgetWithText(SwitchListTile, assistant.name).first;
    expect(tester.widget<SwitchListTile>(row).value, isTrue);
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final updated = container.read(assistantProvider).first;
    expect(updated.deniedSkillIds, {kChemicalStructureSkillId});
    expect(updated.skillIds, assistant.skillIds);
  });

  testWidgets('narrow capabilities page pushes selected skill details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await SkillLibrary.instance.create(
      name: 'Review Checklist',
      description: 'A small local skill.',
      body: 'Use the checklist before finishing.',
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CapabilitiesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Review Checklist'));
    await tester.pumpAndSettle();

    expect(find.text('Use the checklist before finishing.'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Review Checklist'), findsOneWidget);
  });

  testWidgets('chemistry is read-only and has its own global permission', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CapabilitiesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'chemical');
    await tester.pumpAndSettle();
    expect(find.text('Intelligent UI'), findsNothing);
    await tester.tap(find.text('Chemical Structure Drawing'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    final permissions = await CapabilityPermissionStore.instance.read();
    expect(permissions.disabledSkillIds, {kChemicalStructureSkillId});
    expect(permissions.allowsSkill(kIntelligentUiCapabilityId), isTrue);
  });
}
