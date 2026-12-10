import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_widget/markdown_widget.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval =
        const Duration(milliseconds: 500);
  });

  testWidgets('renders task list checkboxes with 12px text and default height',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MarkdownWidget(
          data: '- [ ] unchecked\n- [x] checked',
          shrinkWrap: true,
          config: MarkdownConfig(configs: [
            const PConfig(textStyle: TextStyle(fontSize: 12)),
          ]),
        ),
      ),
    ));

    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
