import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/chat/composer/composer_shared.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/skill_library.dart';

void main() {
  testWidgets('manual skill selection stays inline and can be cleared', (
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

    var sendCount = 0;
    List<String>? sentSkillIds;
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
                onSendWithSkillIds: (text, attachments, skillIds) async {
                  sendCount++;
                  sentSkillIds = skillIds;
                  return false;
                },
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

    final field = tester.widget<TextField>(input);
    final controller = field.controller!;
    expect(controller.text, '\uFFFC');
    expect(
      controller
              .buildTextSpan(
                context: tester.element(input),
                style: field.style,
                withComposing: true,
              )
              .children
              ?.whereType<WidgetSpan>() ??
          const <WidgetSpan>[],
      hasLength(1),
    );

    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    final skillChip = find.byWidgetPredicate(
      (widget) => widget is SettingsChip && widget.label == 'Skills',
    );
    expect(tester.widget<SettingsChip>(skillChip).badgeCount, 1);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tap(input);
    controller.selection = const TextSelection.collapsed(offset: 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(
      controller
              .buildTextSpan(
                context: tester.element(input),
                style: field.style,
                withComposing: true,
              )
              .children
              ?.whereType<WidgetSpan>() ??
          const <WidgetSpan>[],
      isEmpty,
    );

    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    final clearedSkillChip = find.byWidgetPredicate(
      (widget) => widget is SettingsChip && widget.label == 'Skills',
    );
    expect(tester.widget<SettingsChip>(clearedSkillChip).badgeCount, isNull);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await tester.enterText(input, '@Review');
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(sendCount, 1);
    expect(sentSkillIds, [skill.id]);
    expect(controller.text, '\uFFFC');
  });

  testWidgets('draft saves when a plain mention becomes an inline reference', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Review',
      description: 'Review skill fixture.',
      body: 'Check claims and citations.',
    );
    late ConversationsNotifier conversations;
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationsProvider.overrideWith((ref) {
            conversations = ConversationsNotifier(ref);
            return conversations;
          }),
          activeConversationIdProvider.overrideWith(
            (ref) => 'draft-conversation',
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
                conversationId: 'draft-conversation',
                onSend: (text, attachments) {},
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
    await conversations.ready;
    conversations.createConversation(id: 'draft-conversation');

    final input = find.byType(TextField);
    await tester.tap(input);
    await tester.enterText(input, '@Review');
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    final conversation = conversations.currentConversations.single;
    expect(conversation.draftText, '@Review');
    expect(conversation.draftInlineReferences, isEmpty);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('chat-reference-option-skill-${skill.id}')),
    );
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();

    expect(conversation.draftText, '@Review');
    expect(conversation.draftInlineReferences, hasLength(1));
    expect(conversation.draftInlineReferences.single.id, skill.id);

    await tester.enterText(input, '  @Review');
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(conversation.draftText, '  @Review');
    expect(conversation.draftInlineReferences, isEmpty);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('chat-reference-option-skill-${skill.id}')),
    );
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();

    expect(conversation.draftText, '  @Review');
    expect(conversation.draftInlineReferences, hasLength(1));
    expect(conversation.draftInlineReferences.single.start, 2);
    expect(conversation.draftInlineReferences.single.end, 9);
  });

  testWidgets('assistant switch converts invalid references to readable text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Review',
      description: 'Review skill fixture.',
      body: 'Check claims and citations.',
    );
    var assistantId = 'first-assistant';
    String? sentText;
    late StateSetter updateHost;
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationsProvider.overrideWith(
            (ref) => ConversationsNotifier(ref),
          ),
          activeConversationIdProvider.overrideWith(
            (ref) => 'shared-conversation',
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
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHost = setState;
              return Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ChatComposerWidget(
                    conversationId: 'shared-conversation',
                    assistantId: assistantId,
                    skillIds: [skill.id],
                    initialDraftText: '@Review',
                    initialDraftInlineReferences: [
                      InlineMessageReference(
                        id: skill.id,
                        name: 'Review',
                        skill: true,
                        start: 0,
                        end: 7,
                      ),
                    ],
                    onSend: (text, attachments) => sentText = text,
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

    updateHost(() => assistantId = 'second-assistant');
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    final field = tester.widget<TextField>(input);
    final controller = field.controller!;
    expect(controller.text, '@Review');
    expect(
      controller
              .buildTextSpan(
                context: tester.element(input),
                style: field.style,
                withComposing: true,
              )
              .children
              ?.whereType<WidgetSpan>() ??
          const <WidgetSpan>[],
      isEmpty,
    );

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(sentText, '@Review');
  });

  testWidgets('canceling edit restores draft reference identity', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Review',
      description: 'Review skill fixture.',
      body: 'Check claims and citations.',
    );
    String? editingMessageId;
    String? editingMessageText;
    late StateSetter updateHost;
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
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHost = setState;
              return Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ChatComposerWidget(
                    conversationId: 'test-conversation',
                    assistantId: 'test-assistant',
                    skillIds: [skill.id],
                    initialDraftText: 'draft @Review',
                    initialDraftInlineReferences: [
                      InlineMessageReference(
                        id: skill.id,
                        name: 'Review',
                        skill: true,
                        start: 6,
                        end: 13,
                      ),
                    ],
                    editingMessageId: editingMessageId,
                    editingMessageText: editingMessageText,
                    onSend: (text, attachments) {},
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

    updateHost(() {
      editingMessageId = 'message-to-edit';
      editingMessageText = 'editing message';
    });
    await tester.pumpAndSettle();
    updateHost(() {
      editingMessageId = null;
      editingMessageText = null;
    });
    await tester.pumpAndSettle();

    final input = find.byType(TextField);
    final field = tester.widget<TextField>(input);
    expect(field.controller!.text, 'draft \uFFFC');
    expect(
      field.controller!
          .buildTextSpan(
            context: tester.element(input),
            style: field.style,
            withComposing: true,
          )
          .children!
          .whereType<WidgetSpan>(),
      hasLength(1),
    );
  });

  testWidgets('late skill send cannot clear a switched conversation draft', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final skill = await SkillLibrary.instance.create(
      name: 'Review',
      description: 'Review skill fixture.',
      body: 'Check claims and citations.',
    );
    final sendResult = Completer<bool>();
    var sendCount = 0;
    var conversationId = 'first-conversation';
    var initialDraftText = '';
    var initialDraftInlineReferences = const <InlineMessageReference>[];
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
                    initialDraftInlineReferences: initialDraftInlineReferences,
                    onSend: (text, attachments) {},
                    onSendWithReferences:
                        (
                          text,
                          attachments,
                          skillIds,
                          toolNames,
                          inlineReferences,
                        ) {
                          sendCount++;
                          expect(text, '@Review');
                          expect(skillIds, [skill.id]);
                          expect(inlineReferences, hasLength(1));
                          expect(inlineReferences.single.id, skill.id);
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
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(sendCount, 1);

    updateHost(() {
      conversationId = 'second-conversation';
      assistantId = 'second-assistant';
      initialDraftText = 'second draft @Review';
      initialDraftInlineReferences = [
        InlineMessageReference(
          id: skill.id,
          name: 'Review',
          skill: true,
          start: 13,
          end: 20,
        ),
      ];
    });
    await tester.pumpAndSettle();
    sendResult.complete(true);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'second draft \uFFFC',
    );
    final switchedField = tester.widget<TextField>(find.byType(TextField));
    expect(
      switchedField.controller!
          .buildTextSpan(
            context: tester.element(find.byType(TextField)),
            style: switchedField.style,
            withComposing: true,
          )
          .children!
          .whereType<WidgetSpan>(),
      hasLength(1),
    );
  });
}
