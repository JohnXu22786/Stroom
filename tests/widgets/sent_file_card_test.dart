import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/widgets/sent_file_card.dart';

Attachment _attachment(String fileName) => Attachment(
      fileName: fileName,
      mimeType: 'application/pdf',
      fileType: 'document',
      hash: 'hash',
      storagePath: '/tmp/file',
      fileSize: 1024,
    );

void main() {
  testWidgets('caps width to two-thirds of the viewport and parent',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> pumpAt(
      double parentWidth, {
      String fileName = 'report.pdf',
      TextScaler textScaler = TextScaler.noScaling,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: parentWidth,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: Size(390, 800),
                    textScaler: textScaler,
                  ),
                  child: SentFileCard(
                    attachment: _attachment(fileName),
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpAt(380);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('sent-file-card-surface')))
            .width,
        lessThanOrEqualTo(260));
    expect(
      tester.getRect(find.byKey(const ValueKey('sent-file-name'))).center.dy,
      closeTo(tester.getRect(find.text('· 1.0 KB')).center.dy, 3),
    );

    await pumpAt(180);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('sent-file-card-surface')))
            .width,
        lessThanOrEqualTo(180));

    await pumpAt(
      150,
      fileName: '夏季咖啡菜单与门店陈列设计方案_上海旗舰店_终稿_v3.pdf',
      textScaler: TextScaler.linear(3),
    );
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('sent-file-card-surface')))
          .width,
      lessThanOrEqualTo(150),
    );
    final scaledSize = tester.widget<Wrap>(find.byType(Wrap));
    expect(
      scaledSize.children.map((child) => (child as Text).data).join(),
      '1.0 KB',
    );

    await pumpAt(40, fileName: 'very-long-name-v3.pdf');
    expect(tester.takeException(), isNull);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('sent-file-card-surface')))
          .width,
      lessThanOrEqualTo(40),
    );

    await pumpAt(
      40,
      fileName: 'very-long-name-v3.pdf',
      textScaler: TextScaler.linear(3),
    );
    expect(tester.takeException(), isNull);
    final wrappedSize = tester.widget<Wrap>(find.byType(Wrap));
    expect(
      wrappedSize.children.map((child) => (child as Text).data).join(),
      '1.0 KB',
    );
  });

  testWidgets('middle shortens a long Unicode filename and retains its tail',
      (tester) async {
    const fullName = '夏季咖啡菜单与门店陈列设计方案_上海旗舰店_终稿_v3.pdf';
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 800),
              textScaler: TextScaler.noScaling,
            ),
            child: SentFileCard(
              attachment: _attachment(fullName),
              onTap: () {},
              onMore: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title =
        tester.widget<Text>(find.byKey(const ValueKey('sent-file-name')));
    expect(find.text('PDF'), findsOneWidget);
    expect(title.data, contains('…'));
    expect(title.data, startsWith('夏季咖'));
    expect(title.data, endsWith('v3.pdf'));
    final tooltip = tester.widget<Tooltip>(
      find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == fullName,
      ),
    );
    expect(tooltip.triggerMode, TooltipTriggerMode.manual);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('sent-file-name'))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(fullName), findsOneWidget);
    await mouse.removePointer();
  });

  testWidgets('keeps the optional More action available to mouse and keyboard',
      (tester) async {
    var morePressed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SentFileCard(
            attachment: _attachment('report.pdf'),
            onTap: () {},
            onMore: () => morePressed = true,
          ),
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey('sent-file-card-surface')),
      buttons: kSecondaryMouseButton,
    );
    expect(morePressed, isTrue);
    morePressed = false;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    expect(morePressed, isTrue);
  });
}
