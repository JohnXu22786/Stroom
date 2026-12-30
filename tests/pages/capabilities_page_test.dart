import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/capabilities_page.dart';
import 'package:stroom/services/skill_library.dart';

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
}
