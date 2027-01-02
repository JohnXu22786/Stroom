import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat_page.dart';

import '../pages/chat_page/chat_shell_test.dart' show shell;

const _captureKey = ValueKey('assistant-sidebar-scaled-capture');

void main() {
  testWidgets('production assistant names stay readable at 2x text scale', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    await tester.pumpWidget(
      RepaintBoundary(
        key: _captureKey,
        child: shell(
          locale: const Locale('fr'),
          brightness: Brightness.dark,
          disableAnimations: true,
        ),
      ),
    );
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pump(const Duration(milliseconds: 300));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pump(const Duration(milliseconds: 300));
    final chat = find.byType(ChatPage);
    expect(
      MediaQuery.textScalerOf(tester.element(chat)).scale(12),
      24,
      reason: 'MaterialApp must preserve the 2x platform text scale.',
    );
    final labels = AppLocalizations.of(tester.element(chat))!;
    await tester.tap(find.byTooltip(labels.chatAssistantNames).first);
    await tester.pump(const Duration(milliseconds: 300));

    final names = find.byKey(
      const PageStorageKey<String>('chat-sidebar-assistant-names'),
    );
    expect(names, findsOneWidget);
    expect(
      find.descendant(of: names, matching: find.text('Research')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: names, matching: find.text('Writing')),
      findsOneWidget,
    );
    final actions = find.descendant(
      of: names,
      matching: find.byTooltip(labels.assistantMoreActions),
    );
    expect(actions, findsAtLeastNWidgets(2));
    expect(actions.hitTestable(), findsAtLeastNWidgets(2));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(_captureKey)).height, greaterThan(0));
  });
}
