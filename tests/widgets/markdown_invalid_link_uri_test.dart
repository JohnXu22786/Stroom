import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_widget/markdown_widget.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  testWidgets('tapping a Markdown link with a malformed URI is ignored',
      (tester) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(() {
      VisibilityDetectorController.instance.updateInterval =
          const Duration(milliseconds: 500);
    });

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MarkdownWidget(
          data: '[broken link](https://example.com/%zz)',
          shrinkWrap: true,
        ),
      ),
    ));

    await tester.tap(find.textContaining('broken link', findRichText: true));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
