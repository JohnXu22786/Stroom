// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/settings_page.dart';
import 'package:stroom/providers/temporary_conversation_settings_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('retention setting and picker remain usable on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('de'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final strings = AppLocalizations.of(
      tester.element(find.byType(SettingsPage)),
    )!;
    final setting = find.text(strings.temporaryConversationRetention);
    expect(setting, findsOneWidget);
    final description = find.text(
      strings.temporaryConversationRetentionDescription,
    );
    expect(description, findsOneWidget);
    expect(tester.widget<Text>(description).maxLines, isNull);
    final layoutException = tester.takeException();
    expect(layoutException, isNull, reason: '$layoutException');

    final retentionRow = find
        .ancestor(of: setting, matching: find.byType(InkWell))
        .first;
    final settingsList = find.byType(ListView);
    for (var i = 0; i < 30 && tester.getCenter(retentionRow).dy > 360; i++) {
      await tester.drag(settingsList, const Offset(0, -100));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.getCenter(retentionRow).dy, lessThan(720));
    expect(tester.getRect(retentionRow).bottom, greaterThan(0));
    await tester.tap(retentionRow);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text(strings.temporaryConversationRetentionPickerTitle),
      ),
      findsOneWidget,
    );
    final durationOption = find.descendant(
      of: find.byType(SimpleDialog),
      matching: find.text(strings.temporaryConversationDuration5Minutes),
    );
    final pickerScrollable = find
        .descendant(
          of: find.byType(SimpleDialog),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      durationOption,
      100,
      scrollable: pickerScrollable,
    );
    await tester.tap(durationOption);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      ProviderScope.containerOf(tester.element(find.byType(SettingsPage)))
          .read(temporaryConversationDurationProvider),
      const Duration(minutes: 5),
    );
    expect(
      await loadTemporaryConversationDuration(),
      const Duration(minutes: 5),
    );
    final interactionException = tester.takeException();
    expect(interactionException, isNull, reason: '$interactionException');
  });
}
