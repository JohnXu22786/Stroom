// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/settings_page.dart';
import 'package:stroom/pages/notification_settings_page.dart';
import 'package:stroom/providers/temporary_conversation_settings_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('retention setting and picker remain usable on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 2000);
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
    final notificationDestination = find.text(
      strings.settingsDestinationNotificationsBackground,
    );
    expect(find.byType(ListTile), findsNWidgets(8));
    expect(find.text(strings.temporaryConversationRetention), findsNothing);
    expect(find.text(strings.settingsBackgroundOptimization), findsNothing);
    await tester.scrollUntilVisible(
      notificationDestination,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(notificationDestination);
    await tester.pump();
    await tester.tap(
      find
          .ancestor(
            of: notificationDestination,
            matching: find.byType(ListTile),
          )
          .first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    tester.view.physicalSize = const Size(320, 720);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(NotificationSettingsPage), findsOneWidget);
    expect(
      tester
          .widget<NotificationSettingsPage>(
            find.byType(NotificationSettingsPage),
          )
          .footer,
      isNotNull,
    );
    final setting = find.text(strings.temporaryConversationRetention);
    await tester.scrollUntilVisible(
      setting,
      220,
      scrollable: find
          .descendant(
            of: find.byType(NotificationSettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump();
    expect(setting, findsOneWidget);
    expect(find.text(strings.settingsBackgroundOptimization), findsOneWidget);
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
    await tester.ensureVisible(retentionRow);
    await tester.pump();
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
    await tester.ensureVisible(durationOption);
    await tester.pump();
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
