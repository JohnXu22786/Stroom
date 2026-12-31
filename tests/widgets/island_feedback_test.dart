import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/island_feedback.dart';

void main() {
  testWidgets('shows and scopes feedback without a Scaffold', (tester) async {
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final handle = IslandFeedback.showText(caller, 'Imported image');
    await tester.pump();
    expect(find.text('Imported image'), findsOneWidget);
    handle.dismiss();
    await tester.pump();
    expect(find.text('Imported image'), findsNothing);
  });

  testWidgets('animates the clipped surface width before fading content', (
    tester,
  ) async {
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    IslandFeedback.showText(caller, 'Imported image');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    final midEntryWidth = tester.getSize(surface).width;
    expect(midEntryWidth, greaterThan(0));
    expect(find.text('Imported image'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 180));
    expect(tester.getSize(surface).width, greaterThan(midEntryWidth));
  });

  testWidgets('runs an action once and removes the surface', (tester) async {
    late BuildContext caller;
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    IslandFeedback.showText(
      caller,
      'Image added',
      actionLabel: 'Undo',
      onAction: () => calls++,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('Image added'), findsNothing);
  });

  testWidgets('merged feedback keeps its handles and localized batch text', (
    tester,
  ) async {
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final first = IslandFeedback.showText(
      caller,
      'Image imported',
      mergeKey: 'image-import',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
    );
    IslandFeedback.showText(
      caller,
      'Image imported again',
      mergeKey: 'image-import',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
    );
    await tester.pump();
    expect(find.text('Imported 2 images'), findsOneWidget);
    first.dismiss();
    await tester.pump();
    expect(find.text('Imported 2 images'), findsNothing);
  });

  testWidgets('merging visible feedback restarts its dwell', (tester) async {
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    IslandFeedback.showText(
      caller,
      'Imported one image',
      mergeKey: 'merge-visible',
      duration: const Duration(milliseconds: 200),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    IslandFeedback.showText(
      caller,
      'Imported two images',
      mergeKey: 'merge-visible',
      duration: const Duration(milliseconds: 200),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Imported two images'), findsOneWidget);
  });

  testWidgets('merge adopts the refreshed duration', (tester) async {
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    IslandFeedback.showText(
      caller,
      'Short import result',
      mergeKey: 'merge-duration',
      duration: const Duration(milliseconds: 1000),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Short import result'), findsOneWidget);

    IslandFeedback.showText(
      caller,
      'Refreshed import result',
      mergeKey: 'merge-duration',
      duration: const Duration(milliseconds: 1500),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Refreshed import result'), findsOneWidget);
  });

  testWidgets('merge during exit keeps the refreshed item alive', (
    tester,
  ) async {
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    IslandFeedback.showText(
      caller,
      'Original import result',
      mergeKey: 'merge-during-exit',
      duration: const Duration(milliseconds: 100),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    IslandFeedback.showText(
      caller,
      'Updated import result',
      mergeKey: 'merge-during-exit',
      duration: const Duration(seconds: 1),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Updated import result'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Updated import result'), findsOneWidget);
  });

  testWidgets('captured scope remains usable after its route is popped', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    IslandFeedbackScope? scope;
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, home: const SizedBox.shrink()),
    );
    final pushed = navigatorKey.currentState!.push<void>(
      MaterialPageRoute(
        builder: (context) {
          scope = IslandFeedback.capture(context);
          return const SizedBox.shrink();
        },
      ),
    );
    await tester.pumpAndSettle();
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await pushed;

    scope!.showText('Finished after leaving');
    await tester.pump();
    expect(find.text('Finished after leaving'), findsOneWidget);
  });

  testWidgets('renders long feedback within a narrow viewport', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    IslandFeedback.showText(
      caller,
      'The image could not be imported because the selected file is unavailable.',
      kind: IslandFeedbackKind.error,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('image could not be imported'), findsOneWidget);
  });

  testWidgets('supports dark RTL feedback at large text scale', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.dark,
          ),
        ),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: child!,
          ),
        ),
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    IslandFeedback.showText(
      caller,
      'A longer confirmation remains readable in this layout.',
      kind: IslandFeedbackKind.warning,
      duration: const Duration(seconds: 3),
      actionLabel: 'Restore the original image now',
      onAction: () {},
    );
    await tester.pump();
    expect(
      find.text('A longer confirmation remains readable in this layout.'),
      findsOneWidget,
    );
    expect(find.text('Restore the original image now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('skips feedback exit animation when animations are disabled', (
    tester,
  ) async {
    late BuildContext caller;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            caller = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    IslandFeedback.showText(caller, 'Reduced motion', duration: Duration.zero);
    await tester.pump();
    expect(find.text('Reduced motion'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Reduced motion'), findsNothing);
  });
}
