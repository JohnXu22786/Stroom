import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/notification_read_archive_page.dart';
import 'package:stroom/providers/notification_provider.dart';

class _RejectArchiveWriteStore extends InMemorySharedPreferencesStore {
  _RejectArchiveWriteStore.withData(Map<String, Object> data)
      : super.withData(data);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.in_app_notification_read_archive_v1') return false;
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'large RTL archive lazily builds long list with reachable actions',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rows = List.generate(
      100,
      (index) => {
        'eventId': 'event-$index',
        'source': 'conversation',
        'targetId': 'conversation-$index',
        'succeeded': false,
        'readAt': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch + index,
      },
    );
    SharedPreferences.setMockInitialValues({
      'in_app_notification_read_archive_v1': jsonEncode(rows),
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(notificationReadArchiveProvider.notifier).load();
    expect(container.read(notificationReadArchiveProvider), hasLength(100));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.6),
            ),
            child: child!,
          ),
          home: const NotificationReadArchivePage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(container.read(notificationReadArchiveProvider), hasLength(100));
    expect(Directionality.of(tester.element(find.byType(Scaffold))),
        TextDirection.rtl);
    expect(find.byType(Scrollable), findsOneWidget);
    expect(
      find.byKey(
          const ValueKey('notification-read-archive-conversation:event-99')),
      findsOneWidget,
    );
    final firstRow = find.byKey(
      const ValueKey('notification-read-archive-conversation:event-99'),
    );
    expect(firstRow, findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(100));
    final openAction = find.byKey(
      const ValueKey('notification-read-archive-open-conversation:event-99'),
    );
    expect(tester.getSize(openAction).width, greaterThanOrEqualTo(48));
    final clearAction = find.byKey(
      const ValueKey('notification-read-archive-clear'),
    );
    expect(tester.getSize(clearAction).width, greaterThanOrEqualTo(48));
  });


  testWidgets('app update read records stay private and render generically',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'in_app_notification_read_archive_v1': jsonEncode([
        {
          'eventId': 'attempt-17:updateFailed',
          'source': 'appUpdate',
          'targetId': 'app-update',
          'succeeded': false,
          'readAt': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
        },
      ]),
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const NotificationReadArchivePage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('New version available · Failed'), findsOneWidget);
    expect(find.textContaining('attempt-17'), findsNothing);
    final record = NotificationReadRecord.fromJson({
      'eventId': 'attempt-17:updateFailed',
      'source': 'appUpdate',
      'targetId': 'app-update',
      'succeeded': false,
      'readAt': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
      'error': 'private server details',
    });
    expect(record, isNotNull);
    expect(record!.toJson(), isNot(contains('error')));
  });

  testWidgets('clear failure keeps the archive visible and reports the error',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = _RejectArchiveWriteStore.withData({
      'flutter.in_app_notification_read_archive_v1': jsonEncode([
        {
          'eventId': 'event-1',
          'source': 'conversation',
          'targetId': 'conversation-1',
          'succeeded': true,
          'readAt': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
        },
      ]),
    });
    SharedPreferencesStorePlatform.instance = store;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const NotificationReadArchivePage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(
      find.byKey(const ValueKey('notification-read-archive-clear')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear archive').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      find.text('Could not clear the read archive. Please try again.'),
      findsOneWidget,
    );
    expect(
      find.byKey(
          const ValueKey('notification-read-archive-conversation:event-1')),
      findsOneWidget,
    );
  });
}
