import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// Helper that creates a MaterialApp wrapped in ProviderScope with
/// all providers needed to render ChatPage.
Widget createChatTestApp({String? activeConversationId}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) {
        return ConversationsNotifier(ref);
      }),
      activeConversationIdProvider.overrideWith(
        (ref) => activeConversationId ?? 'test-conv-id',
      ),
      providerEntriesProvider.overrideWith((ref) {
        return ProviderEntriesNotifier();
      }),
    ],
    child: const MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: ChatPage(),
    ),
  );
}

/// Creates a minimal test wrapper for ChatComposerWidget in isolation.
/// This allows precise control over callbacks.
Widget wrapComposerInApp({
  String? editingMessageId,
  String? editingMessageText,
  List<Attachment>? editingMessageAttachments,
  void Function(String messageId, String text, List<Attachment>)? onEditSend,
  void Function(
    String,
    String,
    List<Attachment>,
    List<String>,
    Map<String, String>,
    List<String>,
    Map<String, String>,
    List<InlineMessageReference>,
  )? onEditSendWithReferences,
  List<String> editingReferencedSkillIds = const [],
  Map<String, String> editingReferencedSkillNames = const {},
  List<String> editingReferencedToolNames = const [],
  List<InlineMessageReference> editingInlineReferences = const [],
  Map<String, String> editingManualSkillContentSnapshots = const {},
  VoidCallback? onEditCancel,
  void Function(String text, List<Attachment> attachments)? onSend,
  String? conversationId,
  Set<String> streamingConversations = const {},
  bool showEditWarningOnEntry = false,
  int editWarningArmCount = 0,
  Locale locale = const Locale('zh', 'CN'),
  double textScaleFactor = 1,
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      streamingConversationsProvider.overrideWith(
        (ref) => streamingConversations,
      ),
      conversationsProvider.overrideWith((ref) {
        return ConversationsNotifier(ref);
      }),
      activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
      providerEntriesProvider.overrideWith((ref) {
        return ProviderEntriesNotifier();
      }),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScaleFactor)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ChatComposerWidget(
            onSend: onSend ?? (text, attachments) {},
            onStop: () {},
            onEnabledToolsChanged: (_) {},
            modelNames: const ['model-a', 'model-b'],
            selectedModelIndex: 0,
            onModelSelected: (_) {},
            conversationId: conversationId,
            editingMessageId: editingMessageId,
            editingMessageText: editingMessageText,
            editingMessageAttachments: editingMessageAttachments,
            editingReferencedSkillIds: editingReferencedSkillIds,
            editingReferencedSkillNames: editingReferencedSkillNames,
            editingReferencedToolNames: editingReferencedToolNames,
            editingInlineReferences: editingInlineReferences,
            editingManualSkillContentSnapshots:
                editingManualSkillContentSnapshots,
            onEditSend: onEditSend,
            onEditSendWithReferences: onEditSendWithReferences,
            onEditCancel: onEditCancel,
            showEditWarningOnEntry: showEditWarningOnEntry,
            editWarningArmCount: editWarningArmCount,
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('composer clips its rounded content at narrow short heights', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 340));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      wrapComposerInApp(
        editingMessageId: 'msg-1',
        editingMessageText: 'draft',
        showEditWarningOnEntry: true,
      ),
    );
    await tester.pumpAndSettle();

    final surface = find.byKey(const ValueKey('chat-composer-surface'));
    expect(
      tester
          .widget<Container>(
            find
                .descendant(of: surface, matching: find.byType(Container))
                .first,
          )
          .clipBehavior,
      Clip.antiAlias,
    );
    expect(tester.takeException(), isNull);
  });

  // ═══════════════════════════════════════════════════════════
  // Widget tests: UI rendering
  // ═══════════════════════════════════════════════════════════

  group('Edit mode capsule UI', () {
    testWidgets('edit capsule NOT visible when editingMessageId is null', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(createChatTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // The edit capsule should NOT appear in normal mode
      expect(find.text('编辑消息'), findsNothing);
    });

    testWidgets(
      'edit capsule visible with X button when editingMessageId is set',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            onEditCancel: () {},
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        // The edit capsule should be visible
        expect(find.text('编辑消息'), findsOneWidget);

        expect(find.text('取消'), findsOneWidget);
        expect(find.byKey(const Key('editModeCancelButton')), findsOneWidget);
      },
    );

    testWidgets('cancel action on capsule triggers onEditCancel', (
      tester,
    ) async {
      String? cancelResult;
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-1',
          editingMessageText: 'original text',
          onEditCancel: () => cancelResult = 'cancelled',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      await tester.tap(find.byKey(const Key('editModeCancelButton')));
      await tester.pump();

      expect(cancelResult, 'cancelled');
    });

    testWidgets(
      'localized edit capsule stays within a narrow composer and remains cancelable',
      (tester) async {
        var cancelled = false;
        await tester.binding.setSurfaceSize(const Size(320, 640));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            locale: const Locale('fr'),
            onEditCancel: () => cancelled = true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final capsuleRect = tester.getRect(
          find.byKey(const Key('editModeCapsule')),
        );
        expect(capsuleRect.left, greaterThanOrEqualTo(0));
        expect(capsuleRect.right, lessThanOrEqualTo(320));
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('editModeCancelButton')));
        await tester.pump();
        expect(cancelled, isTrue);

        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.binding.setSurfaceSize(null);
      },
    );

    testWidgets(
      'text field is pre-filled with editingMessageText in edit mode',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'this is the message being edited',
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        // The text field should contain the editing message text
        final textField = find.byType(TextField);
        expect(textField, findsOneWidget);

        // Verify the text field contains the pre-filled text
        final widget = tester.widget<TextField>(textField);
        expect(widget.controller?.text, 'this is the message being edited');
      },
    );

    testWidgets('send button triggers edit send in edit mode', (tester) async {
      String? editId;
      String? editText;
      List<Attachment>? editAtts;
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-editing',
          editingMessageText: 'edit this',
          onEditSend: (id, text, atts) {
            editId = id;
            editText = text;
            editAtts = atts;
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // Send button should be present
      final sendButton = find.byIcon(Icons.arrow_upward_rounded);
      expect(sendButton, findsOneWidget);

      // Tap the send button
      await tester.tap(sendButton);
      await tester.pump();

      // onEditSend should have been called with correct params
      expect(editId, 'msg-editing');
      expect(editText, 'edit this');
      expect(editAtts, isNotNull);
    });

    testWidgets('editing keeps per-message skill and MCP references', (
      tester,
    ) async {
      List<String>? skills;
      List<String>? tools;
      List<InlineMessageReference>? references;
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-ref',
          editingMessageText: 'Translate @Translate and use @read_file',
          editingReferencedSkillIds: const ['translate'],
          editingReferencedSkillNames: const {'translate': 'Translate'},
          editingReferencedToolNames: const ['read_file'],
          editingInlineReferences: const [
            InlineMessageReference(
              id: 'translate',
              name: 'Translate',
              skill: true,
              start: 10,
              end: 20,
            ),
            InlineMessageReference(
              id: 'read_file',
              name: 'read_file',
              skill: false,
              start: 29,
              end: 39,
            ),
          ],
          editingManualSkillContentSnapshots: const {
            'translate':
                '<skill_content id="translate">original</skill_content>',
          },
          onEditSendWithReferences:
              (id, text, atts, skillIds, names, toolNames, snapshots, refs) {
            skills = skillIds;
            tools = toolNames;
            references = refs;
            expect(
              snapshots['translate'],
              '<skill_content id="translate">original</skill_content>',
            );
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pump();
      expect(skills, ['translate']);
      expect(tools, ['read_file']);
      expect(references, hasLength(2));
      expect(references!.first.id, 'translate');
      expect(references!.last.id, 'read_file');
    });

    testWidgets('pre-populated attachments show in pending area in edit mode', (
      tester,
    ) async {
      final testAtts = [
        Attachment(
          fileName: 'doc.pdf',
          mimeType: 'application/pdf',
          fileType: 'document',
          hash: 'abc',
          storagePath: '/path/doc.pdf',
          fileSize: 100,
        ),
        Attachment(
          fileName: 'image.png',
          mimeType: 'image/png',
          fileType: 'image',
          hash: 'def',
          storagePath: '/path/image.png',
          fileSize: 200,
        ),
      ];

      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-1',
          editingMessageText: 'edit with attachments',
          editingMessageAttachments: testAtts,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // The pending attachment area should show the attachments
      expect(find.text('doc.pdf'), findsOneWidget);
      // Non-image files show a file icon in the pending area
      // (image atts may show loading state since bytes not available in test)
    });

    testWidgets('send in edit mode passes attachments to callback', (
      tester,
    ) async {
      List<Attachment>? sentAtts;
      final testAtts = [
        Attachment(
          fileName: 'report.pdf',
          mimeType: 'application/pdf',
          fileType: 'document',
          hash: '123',
          storagePath: '/path',
          fileSize: 500,
        ),
      ];

      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-1',
          editingMessageText: 'edit text',
          editingMessageAttachments: testAtts,
          onEditSend: (id, text, atts) {
            sentAtts = atts;
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // Tap the send button
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pump();

      // Attachments should be passed through
      expect(sentAtts, hasLength(1));
      expect(sentAtts![0].fileName, 'report.pdf');
    });
  });

  // ═══════════════════════════════════════════════════════════
  // Chaos / Lifecycle tests
  // ═══════════════════════════════════════════════════════════

  group('Edit mode lifecycle', () {
    testWidgets('enter edit mode, cancel, re-enter works correctly', (
      tester,
    ) async {
      int cancelCount = 0;
      String? lastEditId;
      await tester.binding.setSurfaceSize(const Size(1200, 2000));

      // First: enter edit mode
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-1',
          editingMessageText: 'first edit',
          onEditCancel: () => cancelCount++,
          onEditSend: (id, text, atts) => lastEditId = id,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // Edit capsule should be visible
      expect(find.text('编辑消息'), findsOneWidget);

      // Cancel (simulate by tapping X)
      await tester.tap(find.byKey(const Key('editModeCancelButton')));
      await tester.pump();
      expect(cancelCount, 1);

      // Second: re-enter edit mode with a different message
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-2',
          editingMessageText: 'second edit',
          onEditCancel: () => cancelCount++,
          onEditSend: (id, text, atts) => lastEditId = id,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // Edit capsule should be visible again
      expect(find.text('编辑消息'), findsOneWidget);

      // Send the edit
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pump();
      expect(lastEditId, 'msg-2');
    });
  });

  // ═══════════════════════════════════════════════════════════
  // Fullscreen editor dialog exit behavior
  // ═══════════════════════════════════════════════════════════
  // Regression: exiting the fullscreen editor with the system back key
  // (navigation key) must behave like clicking the top-right X button —
  // the edited text is written back to the main input instead of being
  // discarded. Before the fix, back/pop discarded the content.

  group('Fullscreen editor dialog exit behavior', () {
    /// Pumps the composer, opens the fullscreen editor, and settles the
    /// dialog entrance animation.
    Future<void> openFullscreenEditor(
      WidgetTester tester, {
      String? editingMessageId,
      String? editingMessageText,
      String? conversationId,
      Set<String> streamingConversations = const {},
      void Function(String text, List<Attachment> attachments)? onSend,
      List<InlineMessageReference> editingInlineReferences = const [],
      TextSelection? initialSelection,
      Locale locale = const Locale('zh', 'CN'),
    }) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: editingMessageId,
          editingMessageText: editingMessageText,
          editingInlineReferences: editingInlineReferences,
          conversationId: conversationId,
          streamingConversations: streamingConversations,
          onSend: onSend,
          locale: locale,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Consume the pre-existing benign framework exceptions the other
      // tests in this file tolerate; fail loudly if anything else is thrown.
      expect(tester.takeException(), isNull);
      if (initialSelection != null) {
        final mainInput = find
            .descendant(
              of: find.byType(ChatComposerWidget),
              matching: find.byType(TextField),
            )
            .first;
        tester.widget<TextField>(mainInput).controller!.selection =
            initialSelection;
        await tester.pump();
      }
      if (find.byIcon(Icons.fullscreen).evaluate().isEmpty) {
        final input = find
            .descendant(
              of: find.byType(ChatComposerWidget),
              matching: find.byType(TextField),
            )
            .first;
        await tester.showKeyboard(input);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.ensureVisible(find.byIcon(Icons.fullscreen));
      final fullscreenButton = find.ancestor(
        of: find.byIcon(Icons.fullscreen),
        matching: find.byType(IconButton),
      );
      tester.widget<IconButton>(fullscreenButton).onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    /// The TextField inside the fullscreen editor dialog.
    Finder dialogTextField() => find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        );

    /// The main composer input TextField (outside the dialog).
    Finder mainInputField() => find.descendant(
          of: find.byType(ChatComposerWidget),
          matching: find.byType(TextField),
        );

    testWidgets(
      'localized editor heading stays within a narrow dialog at increased text scale',
      (tester) async {
        await openFullscreenEditor(
          tester,
          editingMessageText: 'message being edited',
          locale: const Locale('fr', 'FR'),
        );
        await tester.binding.setSurfaceSize(const Size(320, 640));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1100));

        final title = find.descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ConstrainedText &&
                widget.data == 'Modifier le message',
          ),
        );
        expect(title, findsOneWidget);
        expect(tester.getRect(title).right, lessThanOrEqualTo(320));
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byIcon(Icons.close),
          ),
          findsOneWidget,
        );
        expect(dialogTextField(), findsOneWidget);
        expect(tester.takeException(), isNull);
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.binding.setSurfaceSize(null);
      },
    );

    testWidgets('short keyboard viewport keeps editor actions reachable', (
      tester,
    ) async {
      await openFullscreenEditor(tester, editingMessageText: 'draft');
      await tester.binding.setSurfaceSize(const Size(320, 240));
      tester.view.viewInsets = const FakeViewPadding(bottom: 80);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final send = find.widgetWithIcon(
        FilledButton,
        Icons.arrow_upward_rounded,
      );
      expect(send, findsOneWidget);
      expect(
        tester.getRect(send).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(Dialog)).bottom),
      );
      expect(dialogTextField(), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets(
      'ultra-compact keyboard viewport keeps send visible while editor scrolls',
      (tester) async {
        await openFullscreenEditor(tester, editingMessageText: 'draft');
        await tester.binding.setSurfaceSize(null);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 160);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.view.viewInsets = const FakeViewPadding(bottom: 80);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final send = find.widgetWithIcon(
          FilledButton,
          Icons.arrow_upward_rounded,
        );
        final dialogRect = tester.getRect(find.byType(Dialog));
        expect(send, findsOneWidget);
        expect(send.hitTestable(), findsOneWidget);
        expect(tester.getRect(send).top, greaterThanOrEqualTo(dialogRect.top));
        expect(
          tester.getRect(send).bottom,
          lessThanOrEqualTo(dialogRect.bottom),
        );
        expect(tester.takeException(), isNull);

        tester.view.viewInsets = FakeViewPadding.zero;
      },
    );

    String mainInputText(WidgetTester tester) =>
        tester.widget<TextField>(mainInputField()).controller?.text ?? '';

    testWidgets('opening fullscreen editor preserves the draft cursor', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(wrapComposerInApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.enterText(mainInputField(), 'alpha beta');
      await tester.pump();
      final mainInput = tester.widget<TextField>(mainInputField());
      mainInput.controller!.value = const TextEditingValue(
        text: 'alpha beta',
        selection: TextSelection.collapsed(offset: 5),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final fullscreenButton = find.ancestor(
        of: find.byIcon(Icons.fullscreen),
        matching: find.byType(IconButton),
      );
      tester.widget<IconButton>(fullscreenButton).onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final dialogInput = tester.widget<TextField>(dialogTextField());
      expect(dialogInput.controller!.text, 'alpha beta');
      expect(dialogInput.controller!.selection.baseOffset, 5);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'fullscreen editor maps both selection ends across inline references',
      (tester) async {
        const messageText = 'alpha @Writing Polish omega';
        await openFullscreenEditor(
          tester,
          editingMessageId: 'message-with-reference',
          editingMessageText: messageText,
          editingInlineReferences: const [
            InlineMessageReference(
              id: 'skill-polish',
              name: 'Writing Polish',
              skill: true,
              start: 6,
              end: 21,
            ),
          ],
          initialSelection: const TextSelection(baseOffset: 2, extentOffset: 8),
        );

        final dialogField = tester.widget<TextField>(dialogTextField());
        expect(dialogField.controller!.text, messageText);
        expect(dialogField.controller!.selection.baseOffset, 2);
        expect(dialogField.controller!.selection.extentOffset, 22);

        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byIcon(Icons.close),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final mainField = tester.widget<TextField>(mainInputField());
        expect(mainField.controller!.text, 'alpha \uFFFC omega');
        expect(mainField.controller!.selection.baseOffset, 2);
        expect(mainField.controller!.selection.extentOffset, 8);
      },
    );

    for (final (locale, title, close, hint, send) in [
      (
        const Locale('en', 'US'),
        'Edit message',
        'Close',
        'Enter a message...',
        'Send',
      ),
      (const Locale('zh', 'CN'), '编辑消息', '关闭', '输入消息...', '发送'),
    ]) {
      testWidgets('$locale localizes the editor and preserves edited text', (
        tester,
      ) async {
        String? sentText;
        await openFullscreenEditor(
          tester,
          locale: locale,
          onSend: (text, _) => sentText = text,
        );

        expect(find.text(title), findsOneWidget);
        expect(find.byTooltip(close), findsOneWidget);
        expect(
          tester.widget<TextField>(dialogTextField()).decoration?.hintText,
          hint,
        );
        expect(find.text(send), findsOneWidget);

        await tester.enterText(dialogTextField(), 'edited message content');
        await tester.tap(find.text(send));
        await tester.pump();

        expect(sentText, 'edited message content');
      });
    }

    testWidgets('X button preserves edited text back to main input', (
      tester,
    ) async {
      await openFullscreenEditor(tester);
      await tester.enterText(dialogTextField(), 'edited in dialog');

      // Tap the top-right X button
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Dialog closed and content preserved in the main input
      expect(find.byType(Dialog), findsNothing);
      expect(mainInputText(tester), 'edited in dialog');
    });

    testWidgets('closing fullscreen editor preserves the cursor position', (
      tester,
    ) async {
      await openFullscreenEditor(tester);
      final editor = tester.widget<TextField>(dialogTextField());
      editor.controller!.value = const TextEditingValue(
        text: 'alpha beta',
        selection: TextSelection.collapsed(offset: 5),
      );

      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final mainInput = tester.widget<TextField>(mainInputField());
      expect(mainInput.controller!.text, 'alpha beta');
      expect(mainInput.controller!.selection.baseOffset, 5);
    });

    testWidgets('system back key preserves edited text like the X button', (
      tester,
    ) async {
      await openFullscreenEditor(tester);
      await tester.enterText(dialogTextField(), 'typed in fullscreen');

      // Simulate the system back navigation key
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Dialog closed and content preserved — same as the X button,
      // NOT discarded.
      expect(find.byType(Dialog), findsNothing);
      expect(mainInputText(tester), 'typed in fullscreen');
    });

    testWidgets('barrier tap preserves edited text like the X button', (
      tester,
    ) async {
      await openFullscreenEditor(tester);
      await tester.enterText(dialogTextField(), 'typed before barrier tap');

      // Tap the 8px barrier ring outside the dialog (insetPadding: 8).
      // Barrier dismiss flows through Navigator.maybePop, so it must end
      // up in the same preserve-on-close path as the X button.
      await tester.tapAt(const Offset(4, 1000));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(Dialog), findsNothing);
      expect(mainInputText(tester), 'typed before barrier tap');
    });

    testWidgets('back key with unchanged text keeps the original text', (
      tester,
    ) async {
      await openFullscreenEditor(
        tester,
        editingMessageId: 'msg-1',
        editingMessageText: 'original text',
      );

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(Dialog), findsNothing);
      expect(mainInputText(tester), 'original text');
    });

    testWidgets('send button still works with back-key guard in place', (
      tester,
    ) async {
      String? sentText;
      await openFullscreenEditor(
        tester,
        onSend: (text, atts) {
          sentText = text;
        },
      );
      await tester.enterText(dialogTextField(), 'hello from fullscreen');

      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.arrow_upward_rounded),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Dialog closed, message sent, composer input cleared (send behavior
      // must not be broken by the PopScope guard).
      expect(find.byType(Dialog), findsNothing);
      expect(sentText, 'hello from fullscreen');
      expect(mainInputText(tester), isEmpty);
    });

    testWidgets('send during streaming is blocked but typed text is kept', (
      tester,
    ) async {
      bool sendCalled = false;
      await openFullscreenEditor(
        tester,
        conversationId: 'test-conv-id',
        streamingConversations: {'test-conv-id'},
        onSend: (text, atts) {
          sendCalled = true;
        },
      );
      await tester.enterText(dialogTextField(), 'typed during stream');

      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.arrow_upward_rounded),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The streaming guard inside _handleSubmitted blocks the send, but
      // the dialog's write-back must not lose the typed text — it stays
      // in the main input instead of being discarded.
      expect(find.byType(Dialog), findsNothing);
      expect(sendCalled, false);
      expect(mainInputText(tester), 'typed during stream');
    });

    testWidgets('double back during exit animation does not pop the page', (
      tester,
    ) async {
      await openFullscreenEditor(tester);
      await tester.enterText(dialogTextField(), 'typed text');

      // First back press starts the exit animation...
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 50));
      expect(mainInputText(tester), 'typed text');

      // ...second back press mid-animation: the _closed guard (plus the
      // framework) must keep this from closing anything else. The dialog
      // closes exactly once and the composer page beneath survives.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(Dialog), findsNothing);
      // The composer page must still be present (not popped twice).
      expect(find.byType(ChatComposerWidget), findsOneWidget);
      expect(mainInputText(tester), 'typed text');
    });

    testWidgets('re-opening the editor starts fresh and keeps the text', (
      tester,
    ) async {
      await openFullscreenEditor(tester);
      await tester.enterText(dialogTextField(), 'round trip text');
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(mainInputText(tester), 'round trip text');

      // Re-open: a fresh dialog State seeded from the written-back text.
      await tester.ensureVisible(find.byIcon(Icons.fullscreen));
      final fullscreenButton = find.ancestor(
        of: find.byIcon(Icons.fullscreen),
        matching: find.byType(IconButton),
      );
      tester.widget<IconButton>(fullscreenButton).onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<TextField>(dialogTextField()).controller?.text,
        'round trip text',
      );

      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(Dialog), findsNothing);
      expect(mainInputText(tester), 'round trip text');
    });
  });

  // ═══════════════════════════════════════════════════════════
  // Edit data-loss warning (composer-owned state machine)
  // ═══════════════════════════════════════════════════════════

  group('Edit data-loss warning', () {
    const warningText = '重新编辑发送后下面所有的消息将丢失';
    const closeKey = Key('editWarningCloseButton');
    const pillKey = Key('editWarningPill');
    const capsuleKey = Key('editModeCapsule');

    /// The opacity of the fade wrapper directly around [key] — the pill's
    /// / capsule's own fade-in/out Opacity (nearest Opacity ancestor).
    double fadeOpacity(WidgetTester tester, Key key) {
      return tester
          .widget<Opacity>(
            find
                .ancestor(of: find.byKey(key), matching: find.byType(Opacity))
                .first,
          )
          .opacity;
    }

    /// Pumps a direct-mount composer in edit mode with the warning armed.
    Future<void> pumpArmedComposer(
      WidgetTester tester, {
      String? editingMessageId = 'msg-1',
      String conversationId = 'conv-a',
      int editWarningArmCount = 1,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: editingMessageId,
          editingMessageText: 'original text',
          conversationId: conversationId,
          showEditWarningOnEntry: true,
          editWarningArmCount: editWarningArmCount,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Consume any pre-existing framework exceptions from flutter_chat_ui
      // (same pattern as the other composer tests).
      tester.takeException();
    }

    testWidgets('armed warning appears above the edit row on entry (no wait)', (
      tester,
    ) async {
      await pumpArmedComposer(tester);

      // Shown at once — no fallback delay, no keyboard wait.
      expect(find.text(warningText), findsOneWidget);
      expect(find.text('编辑消息'), findsOneWidget);

      // Dismiss via close: the pill fades out first, then the capsule
      // returns.
      await tester.tap(find.byKey(closeKey));
      await tester.pump();
      expect(find.text(warningText), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(warningText), findsNothing);
      expect(find.text('编辑消息'), findsOneWidget);
    });

    testWidgets(
      'long localized warning wraps in a narrow composer and editing stays usable',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        tester.view.viewInsets = FakeViewPadding(
          bottom: 260 * tester.view.devicePixelRatio,
        );
        addTearDown(() {
          tester.view.viewInsets = FakeViewPadding.zero;
          tester.binding.setSurfaceSize(null);
        });
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            showEditWarningOnEntry: true,
            editWarningArmCount: 1,
            locale: const Locale('fr', 'FR'),
            textScaleFactor: 1.2,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final localizedWarning = AppLocalizations.of(
          tester.element(find.byType(ChatComposerWidget)),
        )!
            .chatEditWarning;
        final warningFinder = find.text(localizedWarning);
        expect(warningFinder, findsOneWidget);
        expect(tester.getSize(warningFinder).height, greaterThan(24));
        expect(tester.takeException(), isNull);
        final closeButton = find.byKey(closeKey);
        expect(tester.getRect(closeButton).bottom, lessThanOrEqualTo(380));

        // The warning remains available while the native editor is focused
        // and the user changes its contents. The keyboard inset bounds the
        // composer, so the editor scrolls into view without clipping.
        final editor = find.byType(TextField).first;
        await tester.ensureVisible(editor);
        expect(tester.getRect(editor).bottom, lessThanOrEqualTo(380));
        await tester.tap(editor);
        await tester.enterText(editor, 'edited draft');
        await tester.pump();
        expect(
          tester.widget<TextField>(editor).controller!.text,
          'edited draft',
        );
        expect(tester.widget<TextField>(editor).focusNode!.hasFocus, isTrue);
        expect(warningFinder, findsOneWidget);
        expect(tester.takeException(), isNull);

        // The close affordance remains available after the editor interaction.
        await tester.ensureVisible(closeButton);
        await tester.tap(closeButton);
        await tester.pump(const Duration(milliseconds: 250));
        expect(warningFinder, findsNothing);
      },
    );

    testWidgets(
      'very short large-text viewport keeps warning text scrollable and controls reachable',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 200));
        tester.view.viewInsets = FakeViewPadding(
          bottom: 80 * tester.view.devicePixelRatio,
        );
        addTearDown(() async {
          tester.view.viewInsets = FakeViewPadding.zero;
          await tester.binding.setSurfaceSize(null);
        });
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            showEditWarningOnEntry: true,
            editWarningArmCount: 1,
            locale: const Locale('fr', 'FR'),
            textScaleFactor: 3,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final localizedWarning = AppLocalizations.of(
          tester.element(find.byType(ChatComposerWidget)),
        )!
            .chatEditWarning;
        expect(find.text(localizedWarning), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 3));
        expect(find.text(localizedWarning), findsOneWidget);

        final textScrollView = find.byKey(
          const Key('editWarningTextScrollView'),
        );
        final warningScrollable = find.descendant(
          of: textScrollView,
          matching: find.byType(Scrollable),
        );
        expect(warningScrollable, findsOneWidget);
        final warningScrollState = tester.state<ScrollableState>(
          warningScrollable,
        );
        expect(warningScrollState.position.maxScrollExtent, greaterThan(0));
        await tester.drag(textScrollView, const Offset(0, -40));
        await tester.pump();
        expect(warningScrollState.position.pixels, greaterThan(0));

        final closeButton = find.byKey(closeKey);
        expect(tester.getRect(closeButton).bottom, lessThanOrEqualTo(120));
        final editor = find.byType(TextField).first;
        await tester.ensureVisible(editor);
        final editorRect = tester.getRect(editor);
        expect(editorRect.top, lessThan(120));
        expect(editorRect.bottom, greaterThan(0));
        await tester.tapAt(const Offset(160, 80));
        await tester.enterText(editor, 'edited draft');
        await tester.pump();
        expect(
          tester.widget<TextField>(editor).controller!.text,
          'edited draft',
        );
        expect(tester.widget<TextField>(editor).focusNode!.hasFocus, isTrue);
        expect(tester.takeException(), isNull);

        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.binding.setSurfaceSize(const Size(1200, 2000));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text(localizedWarning), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('the warning fades while the edit row stays available', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-1',
          editingMessageText: 'original text',
          showEditWarningOnEntry: true,
          editWarningArmCount: 1,
        ),
      );
      await tester.pump();

      // Just inserted: the fade-in starts at opacity ~0.
      expect(find.text(warningText), findsOneWidget);
      expect(fadeOpacity(tester, pillKey), lessThan(0.05));
      await tester.pump(const Duration(milliseconds: 300));
      expect(fadeOpacity(tester, pillKey), greaterThan(0.95));

      // Close: fade-out over 200ms while the pill stays in the tree.
      // (The rebuild with the fade-out tween happens on the first pump;
      // the animation then progresses on the following pumps.)
      await tester.tap(find.byKey(closeKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(fadeOpacity(tester, pillKey), lessThan(1.0));
      expect(find.text(warningText), findsOneWidget);
      expect(find.text('编辑消息'), findsOneWidget);

      // Fade-out finished, then the pill is removed; the capsule enters
      // and fades in.
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text(warningText), findsNothing);
      expect(find.text('编辑消息'), findsOneWidget);
      expect(fadeOpacity(tester, capsuleKey), greaterThan(0.95));
    });

    testWidgets('auto-hide fades out the warning while edit stays available', (
      tester,
    ) async {
      await pumpArmedComposer(tester);
      expect(find.text(warningText), findsOneWidget);

      // The countdown starts after the fade-in completes: 2s of full
      // visibility, then the fade-out starts (the pill is still in the
      // tree).
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(warningText), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      // Fade-in (300ms) + 2s hold = 2.3s: the countdown has just fired,
      // the fade-out is underway but the pill is not removed yet.
      expect(find.text(warningText), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(warningText), findsNothing);
      expect(find.text('编辑消息'), findsOneWidget);
    });

    testWidgets('the edit capsule is horizontally centered in its row', (
      tester,
    ) async {
      await pumpArmedComposer(tester);

      // Dismiss so the capsule returns.
      await tester.tap(find.byKey(closeKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('编辑消息'), findsOneWidget);

      final composerCenter = tester.getCenter(find.byType(ChatComposerWidget));
      final capsuleCenter = tester.getCenter(find.byKey(capsuleKey));
      expect((capsuleCenter.dx - composerCenter.dx).abs(), lessThan(1.0));
    });

    testWidgets(
      're-entering edit during the fade-out cancels it and re-shows the '
      'pill with a fresh countdown',
      (tester) async {
        await pumpArmedComposer(tester);
        expect(find.text(warningText), findsOneWidget);

        // Start the dismissal (fade-out in progress), then re-enter while
        // fading.
        await tester.tap(find.byKey(closeKey));
        await tester.pump();
        expect(find.text(warningText), findsOneWidget);

        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            conversationId: 'conv-a',
            showEditWarningOnEntry: true,
            editWarningArmCount: 2,
          ),
        );
        await tester.pump();
        // The fade-out is cancelled: the pill is back and still visible
        // well past the original fade-out window (fresh countdown).
        expect(find.text(warningText), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(warningText), findsOneWidget);

        await tester.tap(find.byKey(closeKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text(warningText), findsNothing);
      },
    );

    testWidgets(
      'switching the edit target from a warned to an unwarned message '
      'hides the warning immediately',
      (tester) async {
        await pumpArmedComposer(tester);
        expect(find.text(warningText), findsOneWidget);

        // User taps edit on the LAST message (nothing below it): the page
        // passes a new message id with showEditWarningOnEntry: false.
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-2',
            editingMessageText: 'other text',
            conversationId: 'conv-a',
            showEditWarningOnEntry: false,
            editWarningArmCount: 2,
          ),
        );
        await tester.pump();
        // No stale pill for the new target — the capsule shows instead.
        expect(find.text(warningText), findsNothing);
        expect(find.text('编辑消息'), findsOneWidget);

        // Nothing reappears later.
        await tester.pump(const Duration(seconds: 2));
        expect(find.text(warningText), findsNothing);
      },
    );

    testWidgets(
      'an unrelated rebuild during the fade-out does not interrupt it',
      (tester) async {
        await pumpArmedComposer(tester);
        expect(find.text(warningText), findsOneWidget);

        await tester.tap(find.byKey(closeKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(fadeOpacity(tester, pillKey), lessThan(1.0));

        // Ordinary rebuild (identical props, no entry bump): the fade-out
        // continues and the capsule still returns when it completes.
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            conversationId: 'conv-a',
            showEditWarningOnEntry: true,
            editWarningArmCount: 1,
          ),
        );
        await tester.pump();
        expect(fadeOpacity(tester, pillKey), lessThan(1.0));

        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text(warningText), findsNothing);
        expect(find.text('编辑消息'), findsOneWidget);
      },
    );

    testWidgets('leaving edit mode disarms the warning', (tester) async {
      await pumpArmedComposer(tester);
      expect(find.text(warningText), findsOneWidget);

      // Cancel edit mode (editingMessageId → null): the warning and the
      // capsule both disappear and nothing reappears afterwards.
      await tester.pumpWidget(
        wrapComposerInApp(editingMessageId: null, showEditWarningOnEntry: true),
      );
      await tester.pump();
      expect(find.text(warningText), findsNothing);
      expect(find.text('编辑消息'), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text(warningText), findsNothing);
    });

    testWidgets('switching conversations disarms the warning', (tester) async {
      await pumpArmedComposer(tester);
      expect(find.text(warningText), findsOneWidget);

      // Conversation switch while still in edit mode: the pill refers to
      // the previous conversation's messages and must disappear.
      await tester.pumpWidget(
        wrapComposerInApp(
          editingMessageId: 'msg-1',
          editingMessageText: 'original text',
          conversationId: 'conv-b',
          showEditWarningOnEntry: true,
          editWarningArmCount: 1,
        ),
      );
      await tester.pump();
      expect(find.text(warningText), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text(warningText), findsNothing);
    });

    testWidgets(
      're-entering edit on the same message (arm count bump) re-shows the '
      'warning after a dismissal',
      (tester) async {
        await pumpArmedComposer(tester);
        expect(find.text(warningText), findsOneWidget);

        // Dismiss via the close button (fade-out completes).
        await tester.tap(find.byKey(closeKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text(warningText), findsNothing);
        expect(find.text('编辑消息'), findsOneWidget);

        // Same message id, but the page bumped the arm count (user tapped
        // the edit button again): the warning re-arms and re-appears.
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            conversationId: 'conv-a',
            showEditWarningOnEntry: true,
            editWarningArmCount: 2,
          ),
        );
        await tester.pump();
        expect(find.text(warningText), findsOneWidget);
        expect(find.text('编辑消息'), findsOneWidget);

        await tester.tap(find.byKey(closeKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text(warningText), findsNothing);
      },
    );

    testWidgets(
        'a composer created directly in edit mode shows the warning '
        'immediately', (tester) async {
      // No keyboard involved: arming is synchronous with the first build.
      await pumpArmedComposer(tester);
      expect(find.text(warningText), findsOneWidget);
      expect(find.text('编辑消息'), findsOneWidget);

      await tester.tap(find.byKey(closeKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(warningText), findsNothing);
    });

    testWidgets(
      'a rebuild without any entry bump does not re-show the warning',
      (tester) async {
        await pumpArmedComposer(tester);
        expect(find.text(warningText), findsOneWidget);

        // Dismiss; the capsule returns.
        await tester.tap(find.byKey(closeKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text(warningText), findsNothing);
        expect(find.text('编辑消息'), findsOneWidget);

        // Ordinary rebuild (e.g. a keystroke) with the same arm count:
        // the warning stays dismissed.
        await tester.pumpWidget(
          wrapComposerInApp(
            editingMessageId: 'msg-1',
            editingMessageText: 'original text',
            conversationId: 'conv-a',
            showEditWarningOnEntry: true,
            editWarningArmCount: 1,
          ),
        );
        await tester.pump();
        expect(find.text(warningText), findsNothing);
        expect(find.text('编辑消息'), findsOneWidget);
      },
    );
  });
}
