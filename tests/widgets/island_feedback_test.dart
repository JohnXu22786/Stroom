import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/widgets/island_feedback.dart';
import 'package:stroom/feedback/motion.dart';
import 'package:stroom/feedback/status.dart';
import 'package:stroom/feedback/stroom_feedback.dart';
import 'package:stroom/services/notification_service.dart';

Rect _textRunRect(WidgetTester tester, Finder finder, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  return boxes.map((box) {
    final topLeft = paragraph.localToGlobal(Offset(box.left, box.top));
    final bottomRight = paragraph.localToGlobal(
      Offset(box.right, box.bottom),
    );
    return Rect.fromPoints(topLeft, bottomRight);
  }).reduce((a, b) => a.expandToInclude(b));
}

Rect _singleLineTextRunRect(WidgetTester tester, Finder finder, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: paragraph.textDirection,
    textScaler: paragraph.textScaler,
    locale: paragraph.locale,
    strutStyle: paragraph.strutStyle,
    textHeightBehavior: paragraph.textHeightBehavior,
    textWidthBasis: paragraph.textWidthBasis,
    maxLines: 1,
  )..layout();
  final box = painter
      .getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      )
      .single;
  final unusedWidth = math.max(0, paragraph.size.width - painter.width);
  final horizontalOffset = switch (paragraph.textAlign) {
    TextAlign.center => unusedWidth / 2,
    TextAlign.right => unusedWidth,
    TextAlign.end =>
      paragraph.textDirection == TextDirection.ltr ? unusedWidth : 0.0,
    TextAlign.start =>
      paragraph.textDirection == TextDirection.ltr ? 0.0 : unusedWidth,
    _ => 0.0,
  };
  final topLeft = paragraph.localToGlobal(
    Offset(box.left + horizontalOffset, box.top),
  );
  final bottomRight = paragraph.localToGlobal(
    Offset(box.right + horizontalOffset, box.bottom),
  );
  painter.dispose();
  return Rect.fromPoints(topLeft, bottomRight);
}

double _feedbackStatusProgress(WidgetTester tester) {
  final finder = find.descendant(
    of: find.byType(FeedbackMotionIndicator),
    matching: find.byType(CustomPaint),
  );
  final painter = tester.widget<CustomPaint>(finder).painter as dynamic;
  return painter.progress as double;
}

void main() {
  testWidgets('single facade import wires status and durable notice fields', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'in_app_notifications_enabled': true,
      'notifications_enabled': false,
    });
    NotificationService().resetNotificationSettingQueueForTesting();
    addTearDown(() {
      NotificationService().onNotificationEvent = null;
      NotificationService().resetNotificationSettingQueueForTesting();
    });
    NotificationPayload? emitted;
    NotificationService().onNotificationEvent = (payload, announce) {
      emitted = payload;
      return NotificationEventResult.stored;
    };

    late BuildContext caller;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        caller = context;
        return const SizedBox.shrink();
      }),
    ));

    final status = StroomFeedback.status(
      caller,
      message: 'Saving',
      kind: FeedbackKind.progress,
      duration: const Duration(minutes: 1),
    );
    await tester.pump();
    expect(find.text('Saving'), findsOneWidget);
    status.success('Saved');
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    status.dismiss();
    await tester.pumpAndSettle();

    await StroomFeedback.notify(
      id: 'flow-42:run-7',
      title: 'Task flow finished',
      typeLabel: 'Task flow',
      body: 'All steps completed',
      target: const NoticeTarget(
        source: NoticeSource.taskFlow,
        id: 'flow-42',
        resultId: 'run-7',
      ),
      kind: NoticeKind.taskCompleted,
      actions: const [NoticeAction.openResult()],
      motion: FeedbackMotion.custom('test.facade-star'),
    );
    expect(emitted?.eventId, 'flow-42:run-7');
    expect(emitted?.title, 'Task flow finished');
    expect(emitted?.body, 'All steps completed');
    expect(emitted?.source, NotificationSource.taskFlow);
    expect(emitted?.targetId, 'flow-42');
    expect(emitted?.resultId, 'run-7');
    expect(emitted?.type, NotificationType.taskCompleted);
    expect(emitted?.actions?.single.action, NotificationActionId.openResult);
    expect(emitted?.motionId, 'test.facade-star');
    expect(NotificationPayload.fromJson(emitted!.toJson()).body, isNull);
  });

  testWidgets('portable status supports scoped actions and registered motion', (
    tester,
  ) async {
    late BuildContext caller;
    var actions = 0;
    FeedbackMotion.register(
        'test.star',
        (context, progress, size, color, reducedMotion) =>
            Icon(Icons.star, size: size, color: color));
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        caller = context;
        return const SizedBox.shrink();
      }),
    ));

    final scope = StroomStatus.capture(caller);
    late StroomStatusHandle handle;
    handle = scope.status(
      message: 'Saved',
      kind: FeedbackKind.success,
      action: StatusAction('Undo', () {
        actions++;
        handle.success('Saved successfully');
      }),
      motion: FeedbackMotion.custom('test.star'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(actions, 1);
    await tester.pumpAndSettle();
    expect(find.text('Saved successfully'), findsOneWidget);
    handle.error('Save failed');
    await tester.pumpAndSettle();
    expect(find.text('Save failed'), findsOneWidget);
    handle.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('unregistered portable motion falls back to check renderer', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: FeedbackMotionIndicator(
          motionId: 'missing.motion',
          progress: 1,
          size: 22,
          color: Colors.green,
          reducedMotion: true,
        ),
      ),
    ));
    expect(
      find.descendant(
        of: find.byType(FeedbackMotionIndicator),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
  });

  testWidgets('registered motion applies to info and warning only', (
    tester,
  ) async {
    late BuildContext caller;
    FeedbackMotion.register(
      'test.info-warning',
      (context, progress, size, color, reducedMotion) =>
          Icon(Icons.star, size: size, color: color),
    );
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        caller = context;
        return const SizedBox.shrink();
      }),
    ));

    final handle = StroomFeedback.status(
      caller,
      message: 'Information',
      kind: FeedbackKind.info,
      motion: FeedbackMotion.custom('test.info-warning'),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.star), findsOneWidget);
    handle.update(
      message: 'Warning',
      kind: FeedbackKind.warning,
      motion: FeedbackMotion.custom('test.info-warning'),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.star), findsOneWidget);
    handle.update(
      message: 'Working',
      kind: FeedbackKind.progress,
      motion: FeedbackMotion.custom('test.info-warning'),
      duration: const Duration(minutes: 1),
    );
    await tester.pump();
    expect(find.text('Working'), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    handle.update(
      message: 'Unregistered progress',
      kind: FeedbackKind.progress,
      motion: FeedbackMotion.custom('test.unregistered-progress'),
      duration: const Duration(minutes: 1),
    );
    await tester.pump();
    expect(find.text('Unregistered progress'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.star), findsNothing);
    handle.update(
      message: 'Fallback warning',
      kind: FeedbackKind.warning,
      motion: FeedbackMotion.custom('test.unregistered-warning'),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    handle.dismiss();
    await tester.pumpAndSettle();
  });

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
    await tester.pumpAndSettle();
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
    expect(
      tester.getCenter(find.text('Imported image')).dy,
      closeTo(tester.getCenter(surface).dy, 1),
    );
    expect(tester.getSize(surface).height, 48);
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
    expect(find.text('Image added'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(calls, 1);
    expect(find.text('Image added'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Image added'), findsNothing);
  });

  testWidgets(
    'keeps one feedback operation through retry progress and result',
    (tester) async {
      late BuildContext caller;
      var retries = 0;
      late IslandFeedbackHandle handle;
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

      handle = IslandFeedback.showText(
        caller,
        'Update check failed',
        kind: IslandFeedbackKind.error,
        actionLabel: 'Retry',
        onAction: () {
          retries++;
          handle.updateText(
            'Checking for updates',
            kind: IslandFeedbackKind.info,
            duration: const Duration(days: 1),
          );
        },
      );
      await tester.pumpAndSettle();
      final surface = find.byKey(const ValueKey('island-feedback-surface'));
      final start = tester.getRect(surface);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retries, 1);
      expect(tester.getRect(surface), start);
      await tester.pump(const Duration(milliseconds: 130));
      final mid = tester.getRect(surface);
      expect(mid.center.dx, closeTo(start.center.dx, .01));
      expect(mid.width, lessThan(start.width));
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Update check failed'), findsNothing);
      expect(find.text('Checking for updates'), findsOneWidget);
      expect(tester.getRect(surface).width, lessThan(mid.width));

      handle.updateText(
        'You are up to date',
        kind: IslandFeedbackKind.success,
        duration: const Duration(seconds: 20),
      );
      await tester.pumpAndSettle();
      expect(find.text('You are up to date'), findsOneWidget);
      expect(find.text('Checking for updates'), findsNothing);
    },
  );

  testWidgets('narrow related feedback grows into the stacked action row',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 520);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final handle = IslandFeedback.showText(
        tester.element(find.byType(Scaffold)), 'Wait',
        kind: IslandFeedbackKind.info);
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    final start = tester.getRect(surface);
    handle.updateText('Failed',
        kind: IslandFeedbackKind.error, actionLabel: 'Retry', onAction: () {});
    await tester.pump();
    expect(tester.getRect(surface), start);
    await tester.pump(const Duration(milliseconds: 130));
    final mid = tester.getRect(surface);
    await tester.pumpAndSettle();
    final end = tester.getRect(surface);
    expect(mid.height, greaterThan(start.height));
    expect(mid.height, lessThan(end.height));
    expect(mid.center.dx, closeTo(start.center.dx, .01));
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('serializes info replacement and identical message updates', (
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
      'Preparing import',
      kind: IslandFeedbackKind.info,
      duration: const Duration(seconds: 30),
    );
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    final fullWidth = tester.getSize(surface).width;

    IslandFeedback.showText(
      caller,
      'Preparing import',
      kind: IslandFeedbackKind.info,
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Preparing import'), findsOneWidget);
    expect(tester.getSize(surface).width, closeTo(fullWidth, 1));

    IslandFeedback.showText(
      caller,
      'Import finished',
      kind: IslandFeedbackKind.success,
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(find.text('Preparing import'), findsOneWidget);
    expect(find.text('Import finished'), findsNothing);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getSize(surface).width, lessThan(fullWidth));
    expect(find.text('Preparing import'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Preparing import'), findsNothing);
    expect(find.text('Import finished'), findsOneWidget);
  });

  testWidgets('error preemption exits before presenting the error', (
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
      'Routine status',
      duration: const Duration(seconds: 30),
    );
    await tester.pumpAndSettle();

    IslandFeedback.showText(
      caller,
      'Import failed',
      kind: IslandFeedbackKind.error,
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(find.text('Routine status'), findsOneWidget);
    expect(find.text('Import failed'), findsNothing);
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Routine status'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Routine status'), findsNothing);
    expect(find.text('Import failed'), findsOneWidget);
  });

  testWidgets('retry action preempts a routine message with an exit', (
    tester,
  ) async {
    late BuildContext caller;
    var retries = 0;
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
      'Upload paused',
      duration: const Duration(seconds: 30),
    );
    await tester.pumpAndSettle();

    IslandFeedback.showText(
      caller,
      'Network unavailable',
      kind: IslandFeedbackKind.error,
      actionLabel: 'Retry',
      onAction: () => retries++,
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(find.text('Upload paused'), findsOneWidget);
    expect(find.text('Network unavailable'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Upload paused'), findsNothing);
    expect(find.text('Network unavailable'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(retries, 1);
    expect(find.text('Network unavailable'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Network unavailable'), findsNothing);
  });

  testWidgets('priority errors stay FIFO while a routine item exits', (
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
      'Routine status',
      duration: const Duration(seconds: 30),
    );
    await tester.pumpAndSettle();
    final firstError = IslandFeedback.showText(
      caller,
      'First failure',
      kind: IslandFeedbackKind.error,
      duration: const Duration(seconds: 30),
    );
    IslandFeedback.showText(
      caller,
      'Second failure',
      kind: IslandFeedbackKind.error,
      duration: const Duration(seconds: 30),
    );
    await tester.pumpAndSettle();
    expect(find.text('First failure'), findsOneWidget);
    expect(find.text('Second failure'), findsNothing);

    firstError.dismiss();
    await tester.pumpAndSettle();
    expect(find.text('Second failure'), findsOneWidget);
  });

  testWidgets('batch merge does not cancel a queued priority error', (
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
      'Imported image',
      mergeKey: 'preempted-image-batch',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
      duration: const Duration(seconds: 30),
    );
    await tester.pumpAndSettle();
    IslandFeedback.showText(
      caller,
      'Import failed',
      kind: IslandFeedbackKind.error,
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    IslandFeedback.showText(
      caller,
      'Imported another image',
      mergeKey: 'preempted-image-batch',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(find.text('Imported 2 images'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Import failed'), findsOneWidget);
    expect(find.text('Imported 2 images'), findsNothing);
  });

  testWidgets('action callback runs immediately and follow-up waits for exit', (
    tester,
  ) async {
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
      onAction: () {
        calls++;
        IslandFeedback.showText(
          caller,
          'Undo complete',
          duration: const Duration(seconds: 30),
        );
      },
      duration: const Duration(seconds: 30),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('Image added'), findsOneWidget);
    expect(find.text('Undo complete'), findsNothing);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(find.text('Image added'), findsNothing);
    expect(find.text('Undo complete'), findsOneWidget);
  });

  testWidgets('dismiss during entrance does not jump to full width', (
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
    final handle = IslandFeedback.showText(
      caller,
      'Short lived feedback',
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    final widthBeforeDismiss = tester.getSize(surface).width;
    expect(widthBeforeDismiss, lessThan(300));

    handle.dismiss();
    await tester.pump();
    expect(
      tester.getSize(surface).width,
      lessThanOrEqualTo(widthBeforeDismiss),
    );
    await tester.pumpAndSettle();
    expect(find.text('Short lived feedback'), findsNothing);
  });

  testWidgets('timeout uses the same animated exit', (tester) async {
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
      'Temporary status',
      duration: const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 399));
    expect(find.text('Temporary status'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Temporary status'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Temporary status'), findsNothing);
  });

  testWidgets('aligns close glyph and preserves its hit area without action', (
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
    await tester.pumpAndSettle();

    final surface = tester.getRect(
      find.byKey(const ValueKey('island-feedback-surface')),
    );
    final status = tester.getRect(
      find.byType(FeedbackMotionIndicator),
    );
    final closeHitArea = tester.getRect(
      find.byKey(const ValueKey('island-feedback-close')),
    );
    final closeGlyph = tester.getRect(find.byIcon(Icons.close));
    final message = _singleLineTextRunRect(
      tester,
      find.text('Imported image'),
      'Imported image',
    );

    expect(status.left - surface.left, closeTo(12, 0.1));
    expect(surface.right - closeGlyph.right, closeTo(12, 0.1));
    expect(closeGlyph.left - message.right, closeTo(12, 0.25));
    expect(closeGlyph.left + 5 - message.right, closeTo(17, 1));
    expect(closeHitArea.width, 48);
    expect(closeHitArea.right, closeTo(surface.right, 0.1));
    await tester.tap(find.byKey(const ValueKey('island-feedback-close')));
    await tester.pump();
    expect(find.text('Imported image'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Imported image'), findsNothing);
  });

  testWidgets(
    'aligns close glyph and preserves its hit area with text action',
    (tester) async {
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

      var actionCalls = 0;
      IslandFeedback.showText(
        caller,
        'Image added',
        actionLabel: 'Undo',
        onAction: () => actionCalls++,
      );
      await tester.pumpAndSettle();

      final surface = tester.getRect(
        find.byKey(const ValueKey('island-feedback-surface')),
      );
      final status = tester.getRect(
        find.byType(FeedbackMotionIndicator),
      );
      final closeHitArea = tester.getRect(
        find.byKey(const ValueKey('island-feedback-close')),
      );
      final closeGlyph = tester.getRect(find.byIcon(Icons.close));
      final actionInkRect = _singleLineTextRunRect(
        tester,
        find.text('Undo'),
        'Undo',
      );
      final actionTarget = tester.getRect(
        find.widgetWithText(TextButton, 'Undo'),
      );

      expect(status.left - surface.left, closeTo(12, 0.1));
      expect(surface.right - closeGlyph.right, closeTo(12, 0.1));
      expect(closeGlyph.left - actionInkRect.right, closeTo(12, 0.5));
      expect(closeGlyph.left + 5 - actionInkRect.right, closeTo(17, 1));
      expect(actionTarget.width, greaterThanOrEqualTo(48));
      expect(actionTarget.height, greaterThanOrEqualTo(48));
      final actionStyle = tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Undo'))
          .style!;
      expect(actionStyle.splashFactory, NoSplash.splashFactory);
      for (final state in {
        WidgetState.pressed,
        WidgetState.hovered,
        WidgetState.focused,
      }) {
        expect(actionStyle.overlayColor!.resolve({state}), Colors.transparent);
        expect(
          actionStyle.textStyle!.resolve({state})!.decoration,
          TextDecoration.underline,
        );
      }
      expect(
        actionStyle.textStyle!.resolve(const {})!.decoration,
        TextDecoration.none,
      );
      expect(actionInkRect.left, greaterThanOrEqualTo(actionTarget.left));
      expect(actionInkRect.right, lessThanOrEqualTo(actionTarget.right + 0.1));
      expect(closeHitArea.width, 48);
      expect(closeHitArea.right, closeTo(surface.right, 0.1));
      await tester.tapAt(Offset(actionTarget.left + 2, actionTarget.center.dy));
      await tester.pump();
      expect(actionCalls, 1);
      expect(find.text('Image added'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Image added'), findsNothing);

      IslandFeedback.showText(
        caller,
        'Image added',
        actionLabel: 'Undo',
        onAction: () => actionCalls++,
      );
      await tester.pumpAndSettle();
      final actionInkAtTextEnd = _singleLineTextRunRect(
        tester,
        find.text('Undo'),
        'Undo',
      );
      await tester.tapAt(
        Offset(actionInkAtTextEnd.right - 1, actionInkAtTextEnd.center.dy),
      );
      await tester.pump();
      expect(actionCalls, 2);
      expect(find.text('Image added'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Image added'), findsNothing);
    },
  );

  testWidgets('keeps compact actions inline and stacks narrow or large text', (
    tester,
  ) async {
    late BuildContext caller;
    await tester.binding.setSurfaceSize(const Size(390, 844));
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

    Future<void> showAt({
      required double width,
      double textScale = 1,
      IslandFeedbackKind kind = IslandFeedbackKind.success,
    }) async {
      await tester.binding.setSurfaceSize(Size(width, 844));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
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
        '图片已添加',
        kind: kind,
        actionLabel: '撤销',
        onAction: () {},
      );
      await tester.pumpAndSettle();
    }

    await showAt(width: 390);
    final inlineActionInk = _singleLineTextRunRect(
      tester,
      find.text('撤销'),
      '撤销',
    );
    final inlineMessage = tester.getRect(find.text('图片已添加'));
    final inlineClose = tester.getRect(find.byIcon(Icons.close));
    final inlineCloseTarget = tester.getRect(
      find.byKey(const ValueKey('island-feedback-close')),
    );
    final inlineActionTarget = tester.getRect(
      find.widgetWithText(TextButton, '撤销'),
    );
    expect(inlineActionInk.center.dy, closeTo(inlineMessage.center.dy, 1));
    expect(inlineClose.left - inlineActionInk.right, closeTo(12, 0.5));
    expect(inlineClose.left + 5 - inlineActionInk.right, closeTo(17, 1));
    expect(inlineActionTarget.width, greaterThanOrEqualTo(48));
    expect(inlineCloseTarget.width, 48);
    final inlineStyle =
        tester.widget<TextButton>(find.widgetWithText(TextButton, '撤销')).style!;
    expect(inlineStyle.splashFactory, NoSplash.splashFactory);
    expect(
      inlineStyle.overlayColor!.resolve({WidgetState.pressed}),
      Colors.transparent,
    );
    expect(
      inlineStyle.textStyle!.resolve({WidgetState.pressed})!.decoration,
      TextDecoration.underline,
    );
    expect(inlineActionTarget.right, lessThanOrEqualTo(inlineCloseTarget.left));

    await showAt(width: 320);
    final stackedActionInk = _singleLineTextRunRect(
      tester,
      find.text('撤销'),
      '撤销',
    );
    final stackedClose = tester.getRect(find.byIcon(Icons.close));
    final stackedCloseTarget = tester.getRect(
      find.byKey(const ValueKey('island-feedback-close')),
    );
    final stackedActionTarget = tester.getRect(
      find.widgetWithText(TextButton, '撤销'),
    );
    expect(
      tester.getCenter(find.text('撤销')).dy,
      greaterThan(tester.getCenter(find.text('图片已添加')).dy),
    );
    expect(stackedClose.left - stackedActionInk.right, closeTo(12, 0.5));
    expect(stackedClose.left + 5 - stackedActionInk.right, closeTo(17, 1));
    expect(stackedActionTarget.width, greaterThanOrEqualTo(48));
    expect(stackedCloseTarget.width, 48);
    expect(
      stackedActionTarget.right,
      lessThanOrEqualTo(stackedCloseTarget.left),
    );
    final narrowSurface = tester.getRect(
      find.byKey(const ValueKey('island-feedback-surface')),
    );
    expect(
      narrowSurface.right - tester.getRect(find.byIcon(Icons.close)).right,
      closeTo(12, 0.1),
    );

    await showAt(width: 390, textScale: 1.5);
    expect(
      tester.getCenter(find.text('撤销')).dy,
      greaterThan(tester.getCenter(find.text('图片已添加')).dy),
    );
    expect(
      tester.getRect(find.byIcon(Icons.close)).left -
          _singleLineTextRunRect(tester, find.text('撤销'), '撤销').right,
      closeTo(12, 0.5),
    );
    expect(
      tester.getRect(find.byIcon(Icons.close)).left +
          5 -
          _singleLineTextRunRect(tester, find.text('撤销'), '撤销').right,
      closeTo(17, 1),
    );

    await showAt(width: 700);
    expect(
      tester.getRect(find.byIcon(Icons.close)).left -
          _singleLineTextRunRect(tester, find.text('撤销'), '撤销').right,
      closeTo(12, 0.5),
    );
    expect(
      tester.getRect(find.byIcon(Icons.close)).left +
          5 -
          _singleLineTextRunRect(tester, find.text('撤销'), '撤销').right,
      closeTo(17, 1),
    );
    for (final kind in IslandFeedbackKind.values) {
      await showAt(width: 390, kind: kind);
      expect(
        tester.getRect(find.byIcon(Icons.close)).left -
            _singleLineTextRunRect(tester, find.text('撤销'), '撤销').right,
        closeTo(12, 0.5),
        reason: 'close spacing for $kind feedback',
      );
      expect(
        tester.getRect(find.byIcon(Icons.close)).left +
            5 -
            _singleLineTextRunRect(tester, find.text('撤销'), '撤销').right,
        closeTo(17, 1),
        reason: 'painted close gap for $kind feedback',
      );
      expect(
        tester.getRect(find.widgetWithText(TextButton, '撤销')).width,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester
            .getRect(find.byKey(const ValueKey('island-feedback-close')))
            .width,
        48,
      );
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('unkeyed ordinary updates replace in place and refresh dwell', (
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
      'First import result',
      duration: const Duration(milliseconds: 500),
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    final fullWidth = tester.getSize(surface).width;

    final second = IslandFeedback.showText(
      caller,
      'Latest import result',
      kind: IslandFeedbackKind.info,
      duration: const Duration(milliseconds: 1000),
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
    );
    first.updateText(
      'Stale operation result',
      kind: IslandFeedbackKind.error,
    );
    second.updateText(
      'Latest import result',
      kind: IslandFeedbackKind.info,
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.getSize(surface).width, lessThan(fullWidth));
    expect(find.text('Latest import result'), findsNothing);
    expect(find.text('First import result'), findsOneWidget);
    expect(find.text('Imported 2 images'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('First import result'), findsNothing);
    expect(find.text('Latest import result'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.getSize(surface).width, greaterThan(fullWidth));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Latest import result'), findsOneWidget);
  });

  testWidgets('batch feedback keeps handles, localizes, and caps its burst', (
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
    await tester.pumpAndSettle();
    expect(find.text('Imported 2 images'), findsNothing);

    final unrelated = IslandFeedback.showText(
      caller,
      'Unrelated routine update',
      duration: const Duration(seconds: 30),
    );
    final photoBatch = IslandFeedback.showText(
      caller,
      'Imported photo',
      mergeKey: 'photo-import-batch',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count photos',
      duration: const Duration(seconds: 30),
    );
    IslandFeedback.showText(
      caller,
      'Imported another photo',
      mergeKey: 'photo-import-batch',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count photos',
      duration: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(find.text('Unrelated routine update'), findsOneWidget);
    unrelated.dismiss();
    await tester.pumpAndSettle();
    expect(find.text('Imported 2 photos'), findsOneWidget);
    photoBatch.dismiss();
    await tester.pumpAndSettle();

    final bounded = IslandFeedback.showText(
      caller,
      'Image imported',
      mergeKey: 'bounded-import-batch',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
      duration: const Duration(seconds: 30),
    );
    for (var index = 0; index < 120; index++) {
      if (index == 60) await tester.pump(const Duration(seconds: 3));
      IslandFeedback.showText(
        caller,
        'Image imported again',
        mergeKey: 'bounded-import-batch',
        batchCount: 1,
        batchMessageBuilder: (count) => 'Imported $count images',
        duration: const Duration(seconds: 30),
      );
    }
    await tester.pump();
    expect(find.text('Imported 121 images'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    IslandFeedback.showText(
      caller,
      'Image imported later',
      mergeKey: 'bounded-import-batch',
      batchCount: 1,
      batchMessageBuilder: (count) => 'Imported $count images',
      duration: const Duration(seconds: 30),
    );
    bounded.dismiss();
    await tester.pumpAndSettle();
    expect(find.text('Image imported later'), findsOneWidget);
    expect(find.text('Imported 122 images'), findsNothing);
  });

  testWidgets('merging visible feedback refreshes its dwell and status', (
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
      'Imported one image',
      mergeKey: 'merge-visible',
      duration: const Duration(seconds: 2),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    expect(_feedbackStatusProgress(tester), closeTo(1, .001));
    IslandFeedback.showText(
      caller,
      'Imported two images',
      mergeKey: 'merge-visible',
      duration: const Duration(milliseconds: 1500),
    );
    await tester.pump();
    expect(_feedbackStatusProgress(tester), closeTo(0, .001));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Imported two images'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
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

  testWidgets('caps long feedback width on a wide desktop viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 640);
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
      List.filled(30, 'A long desktop feedback message').join(' '),
    );
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    expect(tester.getSize(surface).width, lessThanOrEqualTo(440));
    expect(tester.getRect(surface).left, greaterThanOrEqualTo(12));
    expect(tester.getRect(surface).right, lessThanOrEqualTo(788));
  });

  testWidgets('disposes queued standalone timers when its overlay is removed', (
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
      'Protected error',
      kind: IslandFeedbackKind.error,
      duration: const Duration(seconds: 30),
    );
    IslandFeedback.showText(caller, 'Queued confirmation');
    await tester.pump();
    expect(find.text('Protected error'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps queued item expiry while deferred by a formal host', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, home: const SizedBox.shrink()),
    );
    void onChanged(bool _) {}

    IslandFeedback.attach(navigatorKey.currentState!, onChanged);
    IslandFeedback.setDeferred(navigatorKey.currentState!, true);
    final error = IslandFeedback.showText(
      navigatorKey.currentContext!,
      'Protected error',
      kind: IslandFeedbackKind.error,
      duration: const Duration(seconds: 30),
    );
    IslandFeedback.showText(
      navigatorKey.currentContext!,
      'Queued confirmation',
    );
    await tester.pump(const Duration(seconds: 6));
    error.dismiss();
    await tester.pump();
    expect(find.text('Queued confirmation'), findsNothing);
    IslandFeedback.detach(navigatorKey.currentState!, onChanged);
  });

  testWidgets('stacks large RTL action and scrolls long feedback safely', (
    tester,
  ) async {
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
    final longFeedback = IslandFeedback.showText(
      caller,
      List.filled(
        60,
        'The selected image remains available for recovery.',
      ).join(' '),
      kind: IslandFeedbackKind.warning,
      duration: const Duration(seconds: 3),
      actionLabel:
          'Restore the original image and keep the imported copy available',
      onAction: () {},
    );
    await tester.pump();
    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    final close = find.byKey(const ValueKey('island-feedback-close'));
    final message = find.textContaining('The selected image remains');
    const actionText =
        'Restore the original image and keep the imported copy available';
    final action = find.text(actionText);
    expect(message, findsOneWidget);
    expect(action, findsOneWidget);
    final scrollViews = find.descendant(
      of: surface,
      matching: find.byType(SingleChildScrollView),
    );
    expect(scrollViews, findsNWidgets(2));
    final surfaceRect = tester.getRect(surface);
    final closeRect = tester.getRect(close);
    final closeGlyphRect = tester.getRect(find.byIcon(Icons.close));
    final actionInkRect = _textRunRect(tester, action, actionText);
    final actionTargetRect = tester.getRect(
      find.widgetWithText(TextButton, actionText),
    );
    final messageViewportRect = tester.getRect(scrollViews.first);
    final actionViewportRect = tester.getRect(scrollViews.last);
    expect(surfaceRect.left, greaterThanOrEqualTo(0));
    expect(surfaceRect.right, lessThanOrEqualTo(320));
    expect(surfaceRect.height, lessThanOrEqualTo(360));
    expect(closeRect.left, greaterThanOrEqualTo(surfaceRect.left));
    expect(closeRect.right, lessThanOrEqualTo(surfaceRect.right));
    expect(closeRect.left - surfaceRect.left, closeTo(0, 0.1));
    expect(
      surfaceRect.left - tester.getRect(find.byIcon(Icons.close)).left,
      closeTo(-12, 0.1),
    );
    expect(closeRect.width, 48);
    expect(actionTargetRect.width, greaterThanOrEqualTo(48));
    expect(actionInkRect.left - closeGlyphRect.right, closeTo(12, 0.5));
    expect(actionInkRect.left - (closeGlyphRect.right - 5), closeTo(17, 1));
    final rtlActionStyle = tester
        .widget<TextButton>(find.widgetWithText(TextButton, actionText))
        .style!;
    expect(rtlActionStyle.splashFactory, NoSplash.splashFactory);
    expect(
      rtlActionStyle.overlayColor!.resolve({WidgetState.focused}),
      Colors.transparent,
    );
    expect(
      rtlActionStyle.textStyle!.resolve({WidgetState.focused})!.decoration,
      TextDecoration.underline,
    );
    expect(closeRect.top, greaterThanOrEqualTo(surfaceRect.top));
    expect(closeRect.bottom, lessThanOrEqualTo(surfaceRect.bottom));
    expect(
      actionViewportRect.top,
      greaterThanOrEqualTo(messageViewportRect.bottom),
    );
    expect(tester.takeException(), isNull);

    longFeedback.dismiss();
    await tester.pump();
    tester.view.physicalSize = const Size(320, 100);
    await tester.pump();
    final shortFeedback = IslandFeedback.showText(
      caller,
      'Image imported.',
      actionLabel: 'Undo',
      onAction: () {},
    );
    await tester.pump();
    final shortSurface = find.byKey(const ValueKey('island-feedback-surface'));
    final shortRect = tester.getRect(shortSurface);
    final shortClose = tester.getRect(
      find.byKey(const ValueKey('island-feedback-close')),
    );
    expect(shortRect.bottom, lessThanOrEqualTo(100));
    expect(shortClose.bottom, lessThanOrEqualTo(shortRect.bottom));
    expect(find.text('Undo'), findsOneWidget);
    expect(tester.takeException(), isNull);
    shortFeedback.dismiss();
    await tester.pump();

    tester.view.physicalSize = const Size(320, 40);
    final tooShort = IslandFeedback.showText(caller, 'Image imported.');
    await tester.pump();
    expect(find.byKey(const ValueKey('island-feedback-surface')), findsNothing);
    expect(tester.takeException(), isNull);
    tooShort.dismiss();
    await tester.pump();

    tester.view.physicalSize = const Size(100, 200);
    final tooNarrow = IslandFeedback.showText(caller, 'Image imported.');
    await tester.pump();
    expect(find.byKey(const ValueKey('island-feedback-surface')), findsNothing);
    expect(tester.takeException(), isNull);
    tooNarrow.dismiss();
    await tester.pump();

    tester.view.physicalSize = const Size(160, 200);
    tester.view.padding = const FakeViewPadding(left: 10, right: 10);
    addTearDown(tester.view.resetPadding);
    final safeInsetFeedback = IslandFeedback.showText(
      caller,
      'Image imported.',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('island-feedback-surface')), findsNothing);
    expect(tester.takeException(), isNull);
    safeInsetFeedback.dismiss();
    await tester.pump();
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
    await tester.pumpAndSettle();
    expect(find.text('Reduced motion'), findsNothing);
  });
}
