import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_task_list/catcatch_task_card.dart';

Future<void> _pump(WidgetTester tester, TaskStatus status, Brightness mode,
    {String? diagnostic, bool unread = false}) async {
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      theme: ThemeData(brightness: mode),
      themeAnimationDuration: Duration.zero,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
          body: ListView(children: [
        CatCatchTaskCard(
          isUnread: unread,
          task: CatCatchTask(
            id: 'download',
            title: 'Interview',
            url: 'https://example.test',
            expectedDurationSec: 20,
            createdAt: DateTime(2026),
            status: status,
            progress: 52,
            steps: [
              if (diagnostic != null)
                StepStatus.fail(StepType.downloading, diagnostic),
            ],
          ),
        ),
      ])),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('unread semantics follow the existing flag', (tester) async {
    await _pump(tester, TaskStatus.waiting, Brightness.light, unread: true);
    expect(find.bySemanticsLabel(RegExp('Unread')), findsOneWidget);
    await _pump(tester, TaskStatus.waiting, Brightness.light);
    expect(find.bySemanticsLabel(RegExp('Unread')), findsNothing);
  });

  testWidgets('pause and waiting stay distinct across transitions and themes',
      (tester) async {
    for (final mode in Brightness.values) {
      await _pump(tester, TaskStatus.paused, mode);
      final paused =
          tester.widget<Icon>(find.byIcon(Icons.pause_circle)).color!;
      expect(HSLColor.fromColor(paused).saturation, lessThan(0.1));
      expect(
          tester
              .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator))
              .color,
          paused);
      await _pump(tester, TaskStatus.waiting, mode);
      expect(find.byIcon(Icons.pause_circle), findsNothing);
      final waiting =
          tester.widget<Icon>(find.byIcon(Icons.hourglass_empty)).color!;
      expect(HSLColor.fromColor(waiting).hue, inInclusiveRange(45, 65));
      expect(HSLColor.fromColor(waiting).saturation, greaterThan(0.6));
    }
  });

  testWidgets('step failure opens in full without expanding the card',
      (tester) async {
    const diagnostic = 'Connection interrupted\nDetails from the server';
    await _pump(tester, TaskStatus.failed, Brightness.dark,
        diagnostic: diagnostic);
    await tester.tap(find.text('Connection interrupted'));
    await tester.pumpAndSettle();
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data,
        diagnostic);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });
}
