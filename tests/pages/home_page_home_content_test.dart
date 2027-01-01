// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/pages/ocr_page.dart';
import 'package:stroom/task_flow/pages/task_flow_builder_page.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/task_flow/providers/task_flow_provider.dart';
import 'package:stroom/widgets/constrained_text.dart';

import '../qa/round14_qa_font_loader.dart';

class _Flows extends TaskFlowNotifier {
  @override
  Future<bool> persist() async => true;
}

Future<void> _home(WidgetTester tester, Size size, Locale locale,
    {double scale = 1, _Flows? flows}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      if (flows != null) taskFlowListProvider.overrideWith((ref) => flows),
    ],
    child: MaterialApp(
      locale: locale,
      theme: locale.languageCode == 'de' ? ThemeData.dark() : ThemeData.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const HomePage(),
    ),
  ));
  await tester.pump();
}

void main() {
  setUpAll(loadRound14QaFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('tool order and column thresholds stay constant across locales',
      (tester) async {
    const icons = [
      Icons.text_snippet,
      Icons.multitrack_audio,
      Icons.language,
      Icons.music_note,
      Icons.record_voice_over,
      Icons.account_tree,
      Icons.functions,
      Icons.auto_stories,
    ];
    for (final locale in [
      const Locale('zh'),
      const Locale('en'),
      const Locale('de')
    ]) {
      final strings = await AppLocalizations.delegate.load(locale);
      for (final (size, columns, wide) in [
        (const Size(280, 640), 2, false),
        (const Size(319, 700), 2, false),
        (const Size(320, 700), 3, false),
        (const Size(359, 700), 3, false),
        (const Size(360, 700), 4, false),
        (const Size(844, 390), 4, true),
        (const Size(1280, 800), 4, true),
      ]) {
        await _home(tester, size, locale);
        final tasks = tester.getRect(find.text(strings.homeRecentTasks));
        final flows = tester.getRect(find.text(strings.homeTaskFlowTitle));
        expect(flows.left > tasks.right, wide);
        final centers = [
          for (final icon in icons) tester.getCenter(find.byIcon(icon).last)
        ];
        expect(centers.first.dy, greaterThan(flows.bottom));
        for (var i = 1; i < centers.length; i++) {
          if (i % columns == 0) {
            expect(centers[i].dx, closeTo(centers.first.dx, 1));
            expect(centers[i].dy, greaterThan(centers[i - 1].dy));
          } else {
            expect(centers[i].dx, greaterThan(centers[i - 1].dx));
            expect(centers[i].dy, closeTo(centers[i - 1].dy, 1));
          }
        }
        expect(tester.takeException(), isNull);
        if (wide && size.height >= 500) {
          await _home(tester, size, locale, scale: 2);
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets('tool view preference defaults to grid and survives recreation',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _home(tester, const Size(390, 844), const Locale('en'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-tools-grid-view')), findsOneWidget);
    expect(find.text('Read text from photos and scans'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('home-tools-list-view')));
    await tester.pumpAndSettle();
    expect(find.text('Read text from photos and scans'), findsOneWidget);
    expect(
        (await SharedPreferences.getInstance()).getBool('home_tools_list_view'),
        isTrue);
    final semantics =
        tester.getSemantics(find.byKey(const ValueKey('home-tools-list-view')));
    expect(semantics.flagsCollection.isSelected, Tristate.isTrue);

    await _home(tester, const Size(390, 844), const Locale('en'));
    await tester.pumpAndSettle();
    expect(find.text('Read text from photos and scans'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-tools-grid-view')));
    await tester.pumpAndSettle();
    expect(find.text('Read text from photos and scans'), findsNothing);
    expect(
        (await SharedPreferences.getInstance()).getBool('home_tools_list_view'),
        isFalse);
  });

  testWidgets('localized tools heading stays above scrollable phone views',
      (tester) async {
    const size = Size(320, 640);
    const locale = Locale('en');
    await _home(tester, size, locale);
    await tester.pumpAndSettle();
    final strings = await AppLocalizations.delegate.load(locale);
    final heading = find.text(strings.homeAllTools);
    expect(heading, findsOneWidget);

    final firstGridTool = find.byIcon(Icons.text_snippet).last;
    expect(tester.getRect(heading).bottom,
        lessThan(tester.getRect(firstGridTool).top));
    await tester.ensureVisible(find.byIcon(Icons.auto_stories).last);
    await tester.pumpAndSettle();
    final navigation =
        tester.getRect(find.byKey(const ValueKey('home-bottom-navigation')));
    expect(tester.getRect(find.byIcon(Icons.auto_stories).last).bottom,
        lessThanOrEqualTo(navigation.top));

    final listToggle = find.byKey(const ValueKey('home-tools-list-view'));
    await tester.ensureVisible(listToggle);
    await tester.tap(listToggle);
    await tester.pumpAndSettle();
    expect(heading, findsOneWidget);
    expect(tester.getRect(heading).bottom,
        lessThan(tester.getRect(find.text(strings.homeOcrTitle).last).top));

    final lastDescription = find.text(strings.homeAnkiDescription);
    await tester.ensureVisible(lastDescription);
    await tester.pumpAndSettle();
    final navTop = tester
        .getRect(find.byKey(const ValueKey('home-bottom-navigation')))
        .top;
    expect(tester.getRect(lastDescription).bottom, lessThanOrEqualTo(navTop));
    expect(tester.takeException(), isNull);
  });

  testWidgets('list keeps all tools readable and opens the same destination',
      (tester) async {
    SharedPreferences.setMockInitialValues({'home_tools_list_view': true});
    await _home(tester, const Size(320, 640), const Locale('zh', 'CN'),
        scale: 1.5);
    await tester.pumpAndSettle();
    final strings =
        await AppLocalizations.delegate.load(const Locale('zh', 'CN'));
    for (final description in [
      strings.homeOcrDescription,
      strings.homeAsrDescription,
      strings.homeWebDownloadDescription,
      strings.homeAudioSeparationDescription,
      strings.homeTtsDescription,
      strings.homeChartsDescription,
      strings.homeMathDescription,
      strings.homeAnkiDescription,
    ]) {
      expect(find.text(description), findsOneWidget);
    }
    expect(tester.takeException(), isNull);

    await _home(tester, const Size(1280, 800), const Locale('de'), scale: 2);
    await tester.pumpAndSettle();
    expect(find.text('Text aus Fotos und Scans lesen'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _home(tester, const Size(390, 844), const Locale('ar'));
    await tester.pumpAndSettle();
    final titleRow = find
        .ancestor(of: find.text('Stroom'), matching: find.byType(Row))
        .first;
    expect(
      tester.getRect(find.byKey(const ValueKey('home-tools-list-view'))).right,
      closeTo(tester.getRect(titleRow).right, 4),
      reason: 'the view switch remains at the physical top-right in RTL',
    );

    final arabic = await AppLocalizations.delegate.load(const Locale('ar'));
    await tester.tap(find.text(arabic.homeOcrTitle));
    await tester.pumpAndSettle();
    expect(find.byType(OcrPage), findsOneWidget);
  });

  testWidgets('two lines stay still until scaled text actually overflows',
      (tester) async {
    const size = Size(392, 844);
    const locale = Locale('en');
    await _home(tester, size, locale);
    final text = find.text('Download web media');
    final slot =
        find.ancestor(of: text, matching: find.byType(ConstrainedText));
    final paragraph = tester.renderObject<RenderParagraph>(text);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(
        paragraph
            .getBoxesForSelection(
                const TextSelection(baseOffset: 0, extentOffset: 18))
            .map((box) => box.top)
            .toSet(),
        hasLength(2));
    final start = tester.getTopLeft(text);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getTopLeft(text), start);
    await _home(tester, size, locale, scale: 2);
    for (final label in ['Recent tasks', 'View all']) {
      final heading = find.byWidgetPredicate(
          (widget) => widget is ConstrainedText && widget.data == label);
      expect(find.descendant(of: heading, matching: find.byType(ClipRect)),
          findsNothing,
          reason: 'The action and heading both fit at double text size.');
    }
    expect(tester.widget<ConstrainedText>(slot).maxLines, 2);
    expect(
        tester.getSize(text).height, greaterThan(tester.getSize(slot).height));
    final scaledStart = tester.getTopLeft(text);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getTopLeft(text).dy, lessThan(scaledStart.dy));
    expect(tester.getTopLeft(text).dx, scaledStart.dx);
    expect(tester.getSemantics(slot).label, contains('Download web media'));
  });

  testWidgets('scaled flow title and count reflow beside a wide rail',
      (tester) async {
    final flows = _Flows();
    for (var i = 0; i < 123; i++) {
      flows.addFlow(name: 'Flow $i');
    }
    await _home(tester, const Size(680, 640), const Locale('de'),
        scale: 3, flows: flows);
    final title = tester.getRect(find.byWidgetPredicate((widget) =>
        widget is ConstrainedText && widget.data == 'Aufgabenabläufe'));
    final count = tester.getRect(find.text('123'));
    expect(title.width, greaterThan(48));
    expect(count.top, greaterThanOrEqualTo(title.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'compact tiles stack when a scaled title cannot fit beside its icon',
      (tester) async {
    await _home(tester, const Size(680, 499), const Locale('de'), scale: 3);
    final title = tester.getRect(find.byWidgetPredicate((widget) =>
        widget is ConstrainedText && widget.data == 'Webmedien herunterladen'));
    final icon = tester.getRect(find.byIcon(Icons.language));
    expect(title.width, greaterThanOrEqualTo(42));
    expect(title.top, greaterThanOrEqualTo(icon.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide shortcut opens saved flow setup without starting a run',
      (tester) async {
    final flows = _Flows();
    final id = flows.addFlow(name: 'Saved workflow');
    await _home(tester, const Size(1280, 800), const Locale('en'),
        flows: flows);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(HomePage)));
    await tester.tap(find.text('Saved workflow'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final page =
        tester.widget<TaskFlowBuilderPage>(find.byType(TaskFlowBuilderPage));
    expect(page.flowId, id);
    expect(page.startInRunMode, isTrue);
    expect(container.read(taskFlowExecutionsProvider), isEmpty);
  });
}
