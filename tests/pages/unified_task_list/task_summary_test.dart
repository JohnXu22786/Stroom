import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_task_list/catcatch_task_card.dart';
import 'package:visibility_detector/visibility_detector.dart';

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
          key: ValueKey(
              'download_${status.name}_${mode.name}_${diagnostic ?? ''}'),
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
  setUpAll(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  testWidgets('task card stays usable across the V3 viewport matrix',
      (tester) async {
    const viewports = [
      Size(280, 640),
      Size(320, 568),
      Size(390, 844),
      Size(600, 960),
      Size(840, 620),
      Size(1280, 800),
      Size(640, 360),
    ];
    for (final size in viewports) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      for (final mode in Brightness.values) {
        await _pump(tester, TaskStatus.waiting, mode);
        expect(tester.takeException(), isNull, reason: '$size $mode collapsed');
        expect(find.byIcon(Icons.expand_more), findsOneWidget);
        await tester.tap(find.text('Interview'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size $mode expanded');
        expect(find.byIcon(Icons.expand_less), findsOneWidget);
        await tester.tap(find.text('Interview'));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.expand_more), findsOneWidget);
      }
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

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
      expect(find.text('Paused'), findsOneWidget);
      final paused = tester.widget<Text>(find.text('Paused')).style!.color!;
      expect(HSLColor.fromColor(paused).saturation, lessThan(0.1));
      expect(
          tester
              .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator))
              .color,
          paused);
      await _pump(tester, TaskStatus.waiting, mode);
      expect(find.text('Waiting'), findsOneWidget);
      final waiting = tester.widget<Text>(find.text('Waiting')).style!.color!;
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
