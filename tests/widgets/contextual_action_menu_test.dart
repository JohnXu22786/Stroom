import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/contextual_action_menu.dart';

Widget _app(
  double width,
  VoidCallback action, {
  double height = 800,
  int actionCount = 1,
}) =>
    MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showContextualActionMenu(
                context: context,
                title: 'Topic actions',
                actions: List.generate(
                  actionCount,
                  (index) => ContextualAction(
                    icon: Icons.edit_outlined,
                    label: index == 0 ? 'Rename' : 'Action $index',
                    onPressed: action,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: Size(width, height)),
        child: child!,
      ),
    );

void main() {
  testWidgets('phone actions use a rounded sheet and run the selected action', (
    tester,
  ) async {
    var invoked = false;
    await tester.pumpWidget(_app(390, () => invoked = true));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet)).clipBehavior,
      Clip.antiAlias,
    );
    expect(find.text('Rename'), findsOneWidget);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(invoked, isTrue);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('wide actions use a centered dialog', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(1200, () {}));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      tester.widget<Dialog>(find.byType(Dialog)).clipBehavior,
      Clip.antiAlias,
    );
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(
      tester.getSize(find.byType(Dialog).first).width,
      lessThanOrEqualTo(448),
    );
  });

  testWidgets('wide sheets keep margins and tall action lists stay bounded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(750, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(750, () {}, height: 1000, actionCount: 30));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final panel = tester.getRect(find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Material),
        )
        .first);
    expect(panel.width, lessThanOrEqualTo(640));
    expect(panel.left, greaterThanOrEqualTo(24));
    expect(panel.right, lessThanOrEqualTo(726));
    expect(panel.height, lessThanOrEqualTo(640));
  });
}
