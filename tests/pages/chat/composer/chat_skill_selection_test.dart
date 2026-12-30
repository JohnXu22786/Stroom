import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/composer/composer_shared.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/skill_library.dart';

void main() {
  testWidgets('manual skill selection shows a count and can be cleared', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Review',
      description: 'Review a paper',
      body: 'Check claims and citations.',
    );
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationsProvider.overrideWith(
            (ref) => ConversationsNotifier(ref),
          ),
          activeConversationIdProvider.overrideWith(
            (ref) => 'test-conversation',
          ),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposerWidget(
              onSend: (text, attachments) {},
                onSendWithSkillIds: (text, attachments, skillIds) async =>
                    false,
              onStop: () {},
              onEnabledToolsChanged: (tools) {},
              onModelSelected: (index) {},
              skillIds: [skill.id],
            ),
          ),
        ),
      ),
      ),
    );
    await tester.pumpAndSettle();

    final input = find.byType(TextField);
    await tester.tap(input);
    await tester.enterText(input, '@Review');
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('chat-reference-option-skill-${skill.id}')),
    );
    await tester.pumpAndSettle();

    final referenceChip = find.byKey(ValueKey('skill-reference-${skill.id}'));
    expect(referenceChip, findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    final skillChip = find.byWidgetPredicate(
      (widget) => widget is SettingsChip && widget.label == 'Skills',
    );
    expect(tester.widget<SettingsChip>(skillChip).badgeCount, 1);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: referenceChip, matching: find.byIcon(Icons.close)),
    );
    await tester.pumpAndSettle();
    expect(referenceChip, findsNothing);

    await tester.enterText(input, '@Review');
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    await tester.enterText(input, 'Keep this draft');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Keep this draft'), findsOneWidget);
    expect(referenceChip, findsOneWidget);
  });

  testWidgets('late skill send cannot clear a switched conversation draft', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Review',
      body: 'Check claims and citations.',
    );
    final sendResult = Completer<bool>();
    var sendCount = 0;
    var conversationId = 'first-conversation';
    var initialDraftText = '';
    var assistantId = 'first-assistant';
    late StateSetter updateHost;
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationsProvider.overrideWith(
            (ref) => ConversationsNotifier(ref),
          ),
          activeConversationIdProvider.overrideWith((ref) => conversationId),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHost = setState;
              return Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ChatComposerWidget(
                  conversationId: conversationId,
                  assistantId: assistantId,
                  skillIds: [skill.id],
                  initialDraftText: initialDraftText,
                  onSend: (text, attachments) {},
                  onSendWithSkillIds: (text, attachments, skillIds) {
                    sendCount++;
                    return sendResult.future;
                  },
                  onStop: () {},
                  onEnabledToolsChanged: (tools) {},
                  onModelSelected: (index) {},
                ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final input = find.byType(TextField);
    await tester.tap(input);
    await tester.enterText(input, '@Review');
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('chat-reference-option-skill-${skill.id}')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(input, 'first draft');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(sendCount, 1);

    updateHost(() {
      conversationId = 'second-conversation';
      assistantId = 'second-assistant';
      initialDraftText = 'second draft';
    });
    await tester.pumpAndSettle();
    sendResult.complete(true);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'second draft',
    );
  });
}
