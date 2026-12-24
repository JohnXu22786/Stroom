import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/home_page.dart';

void main() {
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

    final settingsTab = find.descendant(
      of: find.byKey(const ValueKey('home-bottom-navigation')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.label == 'Einstellungen',
      ),
    );
    expect(settingsTab, findsOneWidget);
    expect(tester.getSemantics(settingsTab).label, 'Einstellungen');

    final filesTab = find.descendant(
      of: find.byKey(const ValueKey('home-bottom-navigation')),
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == 'Dateien',
      ),
    );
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

    final portugueseSettingsTab = find.descendant(
      of: find.byKey(const ValueKey('home-bottom-navigation')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.label == 'Configurações',
      ),
    );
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
      find.descendant(
        of: find.byKey(const ValueKey('home-bottom-navigation')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == 'Configurações',
        ),
      ),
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
  });
}
