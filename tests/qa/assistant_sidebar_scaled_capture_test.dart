import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat_page.dart';

import '../pages/chat_page/chat_shell_test.dart' show shell;

const _captureKey = ValueKey('assistant-sidebar-scaled-capture');

void main() {
  testWidgets('production assistant names stay readable at 2x text scale',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      RepaintBoundary(
        key: _captureKey,
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(900, 1000),
            devicePixelRatio: 1,
            textScaler: TextScaler.linear(2),
          ),
          child: shell(locale: const Locale('fr')),
        ),
      ),
    );
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.text('Research').first);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Research'), findsWidgets);
    expect(find.text('Writing'), findsOneWidget);
    final labels = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    expect(find.byTooltip(labels.assistantMoreActions), findsAtLeastNWidgets(2));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(_captureKey)).height, greaterThan(0));
  });
}
