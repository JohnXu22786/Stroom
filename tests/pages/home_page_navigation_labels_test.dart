import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/home_page.dart';

void main() {
  Finder icon(String name) => find.byWidgetPredicate((widget) =>
      widget is SvgPicture &&
      widget.bytesLoader is SvgAssetLoader &&
      (widget.bytesLoader as SvgAssetLoader).assetName ==
          (name.startsWith('home_')
              ? 'assets/icons/mingcute/$name.svg'
              : 'assets/icons/phosphor/$name.svg'));

  void expectDestination(WidgetTester tester, String name, bool selected,
      {bool compact = false}) {
    final svg = icon('${name}_${selected ? 'fill' : 'regular'}');
    expect(svg, findsOneWidget);
    final colors = Theme.of(tester.element(svg)).colorScheme;
    expect(
        tester.widget<SvgPicture>(svg).colorFilter,
        ColorFilter.mode(selected ? colors.onSurface : colors.onSurfaceVariant,
            BlendMode.srcIn));
    final pill =
        find.ancestor(of: svg, matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(pill), compact ? const Size(62, 38) : const Size(66, 40));
    final decoration =
        tester.widget<AnimatedContainer>(pill).decoration! as BoxDecoration;
    expect(decoration.color,
        selected ? colors.surfaceContainerHighest : Colors.transparent);
    expect(decoration.borderRadius,
        BorderRadius.circular(compact ? 19 : 20));
  }

  Future<void> pumpNavigation(WidgetTester tester, Size size,
      {bool reduced = false, double? bottomInset, double? textScale}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      locale: const Locale('en'),
      theme: reduced ? ThemeData.dark() : ThemeData.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: textScale == null
                ? null
                : TextScaler.linear(textScale),
            padding: bottomInset == null
                ? null
                : EdgeInsets.only(bottom: bottomInset),
          ),
          child: child!),
      home: const HomePage(),
    )));
    await tester.pump();
  }

  testWidgets(
      'rail and bottom bar only animate changed destinations across rotation',
      (tester) async {
    await pumpNavigation(tester, const Size(844, 390));
    expectDestination(tester, 'home', true);
    expectDestination(tester, 'chat', false);
    expectDestination(tester, 'files', false);
    expectDestination(tester, 'settings', false);
    await tester.tap(icon('files_regular'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(icon('home_fill'), findsOneWidget);
    expect(icon('home_regular'), findsOneWidget);
    expect(icon('files_fill'), findsOneWidget);
    expect(icon('files_regular'), findsOneWidget);
    expect(icon('chat_regular'), findsOneWidget);
    expect(icon('settings_regular'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expectDestination(tester, 'files', true);
    expectDestination(tester, 'home', false);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    expect(find.byType(NavigationRail), findsNothing);
    expectDestination(tester, 'files', true, compact: true);
    await tester.tap(icon('home_regular'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(icon('chat_regular'), findsOneWidget);
    expect(icon('settings_regular'), findsOneWidget);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    expect(find.byType(NavigationRail), findsOneWidget);
    expectDestination(tester, 'home', true);
    expectDestination(tester, 'files', false);
  });

  testWidgets('short dark rail scrolls to Settings and respects reduced motion',
      (tester) async {
    await pumpNavigation(tester, const Size(640, 240), reduced: true);
    await tester.ensureVisible(icon('settings_regular'));
    await tester.pump();
    await tester.tap(icon('settings_regular'));
    await tester.pump();
    expect(icon('settings_regular'), findsNothing);
    expect(icon('home_fill'), findsNothing);
    expectDestination(tester, 'settings', true);
    expectDestination(tester, 'home', false);
    final pill = find
        .ancestor(
            of: icon('settings_fill'), matching: find.byType(AnimatedContainer))
        .first;
    expect(tester.widget<AnimatedContainer>(pill).duration, Duration.zero);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bottom navigation clips ink to the floating capsule',
      (tester) async {
    await pumpNavigation(tester, const Size(390, 844), bottomInset: 24);

    final navigation = find.byKey(const ValueKey('home-bottom-navigation'));
    final row = find.descendant(of: navigation, matching: find.byType(Row));
    expect(tester.getSize(row).height, 56);
    final navigationRect = tester.getRect(navigation);
    expect(navigationRect.left, closeTo(44.14, .02));
    expect(navigationRect.right, closeTo(345.86, .02));
    expect(navigationRect.bottom, 812);
    final navigationMaterial = find
        .ancestor(of: navigation, matching: find.byType(Material))
        .first;
    final navigationSurface = tester.widget<Material>(navigationMaterial);
    expect(
      navigationSurface.color,
      Theme.of(tester.element(navigation)).colorScheme.surfaceContainerLowest,
    );

    expect(tester.getRect(navigationMaterial), navigationRect);
    expect(navigationSurface.clipBehavior, Clip.antiAlias);
    final shape = navigationSurface.shape! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(28));
    expect(shape.side.width, .5);

    final destinations = find.descendant(
      of: row,
      matching: find.byType(InkResponse),
    );
    expect(destinations, findsNWidgets(4));
    for (final destination in destinations.evaluate()) {
      final ink = destination.widget as InkResponse;
      final target = tester.getSize(find.byWidget(ink));
      expect(target.width, closeTo(navigationRect.width / 4, .01));
      expect(target.height, 56);
      expect(ink.containedInkWell, isFalse);
      expect(ink.highlightShape, BoxShape.circle);
      expect(ink.onTap, isNotNull);
    }

    await tester.tapAt(navigationRect.centerRight - const Offset(2, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expectDestination(tester, 'settings', true, compact: true);
    await tester.tapAt(navigationRect.centerLeft + const Offset(2, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expectDestination(tester, 'home', true, compact: true);

    await pumpNavigation(tester, const Size(320, 640),
        reduced: true, textScale: 2);
    final scaledNavigation =
        find.byKey(const ValueKey('home-bottom-navigation'));
    final scaledRow =
        find.descendant(of: scaledNavigation, matching: find.byType(Row));
    expect(tester.getSize(scaledRow).height, 56);
    expect(tester.getRect(scaledNavigation).width, 288);
    expect(
      find.descendant(of: scaledRow, matching: find.byType(InkResponse)),
      findsNWidgets(4),
    );
    expect(tester.takeException(), isNull);

    await pumpNavigation(tester, const Size(387, 516), bottomInset: 24);
    final shortPortraitNavigation =
        find.byKey(const ValueKey('home-bottom-navigation'));
    final shortPortraitRect = tester.getRect(shortPortraitNavigation);
    expect(shortPortraitRect.left, closeTo(43.33, .02));
    expect(shortPortraitRect.right, closeTo(343.67, .02));
    expect(shortPortraitRect.bottom, 484);
    final shortPortraitRow = find.descendant(
      of: shortPortraitNavigation,
      matching: find.byType(Row),
    );
    expect(tester.getSize(shortPortraitRow).height, 56);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bottom navigation does not retain a pressed circle on hold',
      (tester) async {
    await pumpNavigation(tester, const Size(390, 844));

    final destinations = find.byType(InkResponse);
    expect(destinations, findsNWidgets(4));
    for (var index = 0; index < 4; index++) {
      final destination = destinations.at(index);
      final gesture = await tester.startGesture(tester.getCenter(destination));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      // The tap ripple may animate, but the separate pressed highlight must
      // stay transparent while the pointer remains held.
      expect(tester.widget<InkResponse>(destination).highlightColor,
          Colors.transparent);

      await gesture.cancel();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.widget<InkResponse>(destination).highlightColor,
          Colors.transparent);
    }
  });

  testWidgets('navigation width follows the approved piecewise interpolation',
      (tester) async {
    await pumpNavigation(tester, const Size(360, 1000));
    final navigation = find.byKey(const ValueKey('home-bottom-navigation'));
    final cases = <(double, double)>[
      (280, 256),
      (360, 288),
      (395, 304),
      (430, 320),
      (515, 332),
      (600, 344),
      (700, 372),
      (800, 400),
      (912, 424),
      (1024, 448),
      (1152, 464),
      (1280, 480),
      (1440, 480),
    ];
    for (final (width, expectedWidth) in cases) {
      tester.view.physicalSize = Size(width, width + 400);
      await tester.pump();
      expect(tester.getRect(navigation).width, closeTo(expectedWidth, .02));
      expect(tester.getRect(navigation).center.dx, closeTo(width / 2, .02));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark bottom navigation uses a raised surface', (
    tester,
  ) async {
    await pumpNavigation(tester, const Size(320, 640), reduced: true);
    final navigation = find.byKey(const ValueKey('home-bottom-navigation'));
    final navigationMaterial = find
        .ancestor(of: navigation, matching: find.byType(Material))
        .first;
    final colors = Theme.of(tester.element(navigation)).colorScheme;
    expect(colors.brightness, Brightness.dark);
    expect(tester.widget<Material>(navigationMaterial).color,
        colors.surfaceContainerHigh);
    expect(tester.takeException(), isNull);
  });

  testWidgets('icon-only bottom navigation exposes localized tab labels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomePage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1100));

    final settingsTab = find.bySemanticsLabel('Einstellungen');
    expect(settingsTab, findsOneWidget);
    expect(tester.getSemantics(settingsTab).label, 'Einstellungen');

    final filesTab = find.bySemanticsLabel('Dateien');
    await tester.tap(filesTab);
    await tester.pump();
    expect(container.read(selectedPageProvider), AppPage.files);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('pt', 'BR'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomePage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1100));

    final portugueseSettingsTab = find.bySemanticsLabel('Configurações');
    expect(portugueseSettingsTab, findsOneWidget);
    expect(tester.getSemantics(portugueseSettingsTab).label, 'Configurações');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('pt', 'BR'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(3)),
            child: child!,
          ),
          home: const HomePage(),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.bySemanticsLabel('Configurações'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide navigation rail keeps labels centered and complete', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomePage(),
        ),
      ),
    );

    final settingsLabel = find.byWidgetPredicate(
      (widget) => widget is ConstrainedText && widget.data == 'Einstellungen',
    );
    expect(settingsLabel, findsOneWidget);
    final label = tester.widget<ConstrainedText>(settingsLabel);
    expect(label.textAlign, TextAlign.center);
    expect(label.maxLines, 1);
    expect(
      find.descendant(of: settingsLabel, matching: find.byType(ClipRect)),
      findsNothing,
      reason: 'the rail expands to fit this label, so it must stay stationary',
    );
    expect(
      tester.getSemantics(settingsLabel).label,
      'Einstellungen\nTab 4 von 4',
    );

    // Enlarged translations on a small landscape screen must leave room
    // for the Home controls and reveal the full label inside the rail.
    tester.view.physicalSize = const Size(320, 280);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.descendant(of: settingsLabel, matching: find.byType(ClipRect)),
        findsWidgets);
    await tester.ensureVisible(settingsLabel);
    await tester.pump();
    expect(tester.getSemantics(settingsLabel).label, contains('Einstellungen'));
  });
}
