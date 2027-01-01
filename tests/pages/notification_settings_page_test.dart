import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/notification_settings_page.dart';
import 'package:stroom/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('settings entry opens archive and keeps confirmation flow',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'in_app_notification_read_archive_v1':
          '[{"eventId":"event-1","source":"backgroundTask","targetId":"task-1","succeeded":true,"readAt":1770000000000}]',
    });
    NotificationTapTarget? opened;
    var acceptOpen = false;
    final service = NotificationService();
    service.onNotificationTap = (target) async {
      opened = target;
      return acceptOpen;
    };
    addTearDown(() => service.onNotificationTap = null);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const NotificationSettingsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final archiveEntry = find.byKey(
      const ValueKey('notification-read-archive-entry'),
    );
    for (var i = 0; i < 20 && archiveEntry.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable), const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.ensureVisible(archiveEntry);
    await tester.pump();
    await tester.pump();
    expect(archiveEntry, findsOneWidget);
    await tester.tap(archiveEntry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final archiveRow = find.byKey(
      const ValueKey('notification-read-archive-backgroundTask:event-1'),
    );
    expect(archiveRow, findsOneWidget);
    await tester.tap(find.byTooltip('Open'));
    await tester.pump();
    expect(
      find.text('This notification is no longer available.'),
      findsOneWidget,
    );

    acceptOpen = true;
    await tester.tap(find.byTooltip('Open'));
    expect(opened?.source, NotificationSource.backgroundTask);
    expect(opened?.eventId, 'event-1');
    expect(opened?.targetId, 'task-1');

    await tester.tap(find.byTooltip('Clear archive'));
    await tester.pumpAndSettle();
    expect(find.text('Clear read archive?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(archiveRow, findsOneWidget);

    await tester.tap(find.byTooltip('Clear archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear archive').last);
    await tester.pumpAndSettle();
    expect(find.text('No read notifications yet.'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(archiveEntry, findsOneWidget);
  });
}
