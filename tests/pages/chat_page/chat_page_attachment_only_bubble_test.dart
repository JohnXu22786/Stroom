// Tests for user message bubble visibility based on text content:
// a user message that carries only attachments (files/images) and no
// text must NOT render an empty blue text bubble — the bubble is shown
// only when the message actually has text (trimmed), while the
// attachment previews stay visible regardless. Editing a message to
// add text re-shows the bubble (same render path, covered by the
// text+attachment case).
import 'package:stroom/pages/chat/widgets/message_action_row.dart'
    show UserMessageMenu;
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart' show SimpleTextMessage;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/widgets/message_attachment_preview.dart';
import 'package:stroom/widgets/sent_file_card.dart';
import 'package:stroom/widgets/pending_video_thumbnail.dart';
import 'package:stroom/utils/pending_video_thumbnail_loader.dart';
import 'package:stroom/widgets/sent_media_strip.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Creates a ChatPage app with a conversation pre-populated with [messages].
///
/// Seeds [conversationsProvider] state directly (the async `_load()` is
/// library-private and skipped by provider overrides) — this is the
/// established pattern used by other conversation-seeded tests.
Widget createChatTestAppWithMessages(
  List<ChatMessage> messages, {
  Size? viewportSize,
}) {
  SharedPreferences.setMockInitialValues({});
  final conversation = Conversation(
    id: 'test-conv-id',
    title: 'Test Conversation',
    createdAt: DateTime(2025, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
    messages: messages,
  );
  return ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [conversation];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
      providerEntriesProvider.overrideWith((ref) {
        return ProviderEntriesNotifier();
      }),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: ChatPage(),
      builder: (context, child) => viewportSize == null
          ? child!
          : MediaQuery(
              data: MediaQuery.of(context).copyWith(size: viewportSize),
              child: child!,
            ),
    ),
  );
}

ChatMessage _userMessage({
  required String id,
  required String content,
  List<Attachment> attachments = const [],
}) {
  return ChatMessage(
    id: id,
    role: 'user',
    content: content,
    attachments: attachments,
    createdAt: DateTime(2025, 1, 1),
  );
}

/// A document attachment (renders synchronously as an icon chip, no async
/// file IO in tests).
Attachment _documentAttachment() {
  return Attachment(
    fileName: 'doc.txt',
    mimeType: 'text/plain',
    fileType: 'document',
    hash: 'doc123',
    storagePath: '/tmp/doc.txt',
    fileSize: 2048,
  );
}

/// A document attachment with a distinct [fileName] (and hash) so tests can
/// assert which attachment rendered where.
Attachment _namedDocumentAttachment(String fileName) {
  return Attachment(
    fileName: fileName,
    mimeType: 'text/plain',
    fileType: 'document',
    hash: 'hash-$fileName',
    storagePath: '/tmp/$fileName',
    fileSize: 2048,
  );
}

Attachment _mediaAttachment(String id, String fileType) {
  return Attachment(
    id: id,
    fileName: '$id.${fileType == 'video' ? 'mp4' : 'jpg'}',
    mimeType: fileType == 'video' ? 'video/mp4' : 'image/jpeg',
    fileType: fileType,
    hash: 'hash-$id',
    storagePath: '/tmp/$id',
    fileSize: 2048,
  );
}

Attachment _generatedImageAttachment() {
  return Attachment(
    fileName: 'generated-1.png',
    mimeType: 'image/png',
    fileType: 'image',
    hash: 'generated-image',
    storagePath: '/tmp/generated-1.png',
    fileSize: 2048,
  );
}

/// Pumps until messages are loaded (same cadence as the existing tests).
Future<void> _pumpLoadedChatPage(
  WidgetTester tester,
  List<ChatMessage> messages, {
  Size size = const Size(1200, 2000),
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    createChatTestAppWithMessages(messages, viewportSize: size),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  // Consume any pre-existing framework exceptions from flutter_chat_ui.
  tester.takeException();
}

Future<void> _tapUserMessageMore(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(UserMessageMenu),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Icon &&
            widget.icon == Icons.more_horiz &&
            widget.size != 20,
      ),
    ),
  );
}

void main() {
  setUp(() {
    // Disable visibility_detector's 500ms debounce timer in tests,
    // otherwise it leaves a pending timer that fails test teardown
    // (same pattern as chat_reentry_test.dart / edit warning test).
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    PendingVideoThumbnail.frameLoaderOverride = (attachment) async =>
        const PendingVideoFrame(bytes: null, duration: null);
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval = const Duration(
      milliseconds: 500,
    );
    PendingVideoThumbnail.frameLoaderOverride = null;
  });

  group('ChatPage user message bubble visibility', () {
    testWidgets('attachment actions show localized details and file name',
        (tester) async {
      await _pumpLoadedChatPage(tester, [
        _userMessage(id: 'u', content: '', attachments: [_documentAttachment()])
      ]);
      await tester.tap(find.descendant(
        of: find.byType(SentFileCard),
        matching: find.byIcon(Icons.more_vert),
      ));
      await tester.pumpAndSettle();

      expect(find.text('附件详情'), findsOneWidget);
      expect(find.text('doc.txt'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'attachment action sheet includes the drag handle in its height cap',
      (tester) async {
        await _pumpLoadedChatPage(
          tester,
          [
            _userMessage(
              id: 'u',
              content: '',
              attachments: [_documentAttachment()],
            ),
          ],
          size: const Size(320, 320),
        );
        await tester.tap(find.descendant(
          of: find.byType(SentFileCard),
          matching: find.byIcon(Icons.more_vert),
        ));
        await tester.pumpAndSettle();

        final sheet = tester.getRect(find.byType(BottomSheet));
        expect(sheet.height, lessThanOrEqualTo(256));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Linux attachment actions retain Save without file sharing',
        (tester) async {
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await _pumpLoadedChatPage(tester, [
          _userMessage(
            id: 'u',
            content: '',
            attachments: [_documentAttachment()],
          )
        ]);
        await tester.tap(find.descendant(
          of: find.byType(SentFileCard),
          matching: find.byIcon(Icons.more_vert),
        ));
        await tester.pumpAndSettle();

        final context = tester.element(find.byType(SentFileCard));
        final l10n = AppLocalizations.of(context)!;
        expect(find.text(l10n.actionSave), findsOneWidget);
        expect(
          find.text(MaterialLocalizations.of(context).shareButtonLabel),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = previousPlatform;
      }
    });

    testWidgets('attachment-only message can open actions from its preview',
        (tester) async {
      await _pumpLoadedChatPage(tester, [
        _userMessage(id: 'u', content: '', attachments: [_documentAttachment()])
      ]);
      expect(find.byType(UserMessageMenu), findsOneWidget);
      await _tapUserMessageMore(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    });
    testWidgets(
        'attachment-only message can open More without holding the preview',
        (tester) async {
      await _pumpLoadedChatPage(tester, [
        _userMessage(id: 'u', content: '', attachments: [_documentAttachment()])
      ]);
      expect(find.byType(UserMessageMenu), findsOneWidget);
      await _tapUserMessageMore(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    });
    testWidgets(
      'attachment-only user message (empty text) renders no text bubble '
      'but keeps the attachment preview',
      (tester) async {
        await _pumpLoadedChatPage(tester, [
          _userMessage(
            id: 'u1',
            content: '',
            attachments: [_documentAttachment()],
          ),
        ]);

        expect(find.byType(SimpleTextMessage), findsNothing);
        expect(find.text('doc.txt'), findsOneWidget);
      },
    );

    testWidgets(
      'user message with whitespace-only text renders no text bubble',
      (tester) async {
        await _pumpLoadedChatPage(tester, [
          _userMessage(id: 'u1', content: '   '),
        ]);

        expect(find.byType(SimpleTextMessage), findsNothing);
        await _tapUserMessageMore(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      },
    );

    testWidgets(
      'user message with text and attachment still renders the text bubble',
      (tester) async {
        await _pumpLoadedChatPage(tester, [
          _userMessage(
            id: 'u1',
            content: '看一下这个文件',
            attachments: [_documentAttachment()],
          ),
        ]);

        expect(find.byType(SimpleTextMessage), findsOneWidget);
        expect(find.text('doc.txt'), findsOneWidget);
      },
    );

    testWidgets(
      'text bubble appears before the attachments with a visible gap',
      (tester) async {
        await _pumpLoadedChatPage(tester, [
          _userMessage(
            id: 'u1',
            content: '看一下这个文件',
            attachments: [_documentAttachment()],
          ),
        ]);

        final bubbleRect = tester.getRect(find.byType(SimpleTextMessage));
        final previewRect = tester.getRect(find.byType(SentFileCard));
        expect(previewRect.top - bubbleRect.bottom, closeTo(8, 0.5));
      },
    );

    testWidgets(
        'attachment-only message does not add extra spacing above the '
        'previews (no bubble to separate from)', (tester) async {
      await _pumpLoadedChatPage(tester, [
        _userMessage(
          id: 'u1',
          content: '',
          attachments: [_documentAttachment()],
        ),
      ]);

      // No bubble above → the attachment area must not carry the
      // bubble-separation top padding.
      final padding = tester.widget<Padding>(
        find.byKey(const ValueKey('user-message-attachment-area')),
      );
      expect(padding.padding.resolve(TextDirection.ltr).top, 0);
    });
  });

  group('sent media attachment strip', () {
    testWidgets('a single photo stays square and is right aligned', (
      tester,
    ) async {
      await _pumpLoadedChatPage(
        tester,
        [
          _userMessage(
            id: 'u1',
            content: '',
            attachments: [_mediaAttachment('single-photo', 'image')],
          ),
        ],
        size: const Size(420, 900),
      );

      final photo = tester.getRect(
        find.byKey(const ValueKey('sent-media-attachment-single-photo')),
      );
      expect(photo.width, closeTo(72, 1));
      expect(photo.height, closeTo(72, 1));
      expect(photo.right, closeTo(408, 1));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('user-message-media-strip')),
          matching: find.byIcon(Icons.more_horiz),
        ),
        findsNothing,
      );
    });

    testWidgets(
      'mixed attachments keep media order after text and file rows',
      (tester) async {
        final first = _mediaAttachment('first', 'image');
        final video = _mediaAttachment('middle', 'video');
        final last = _mediaAttachment('last', 'image');
        await _pumpLoadedChatPage(
            tester,
            [
              _userMessage(
                id: 'u1',
                content: 'Text comes first',
                attachments: [
                  _namedDocumentAttachment('before.txt'),
                  first,
                  video,
                  _namedDocumentAttachment('between.txt'),
                  last,
                  _namedDocumentAttachment('after.txt'),
                ],
              ),
            ],
            size: const Size(420, 900));

        final textRect = tester.getRect(find.text('Text comes first'));
        final stripRect = tester.getRect(
          find.byKey(const ValueKey('user-message-media-strip')),
        );
        final firstRect = tester.getRect(
          find.byKey(const ValueKey('sent-media-attachment-first')),
        );
        final middleRect = tester.getRect(
          find.byKey(const ValueKey('sent-media-attachment-middle')),
        );
        final lastRect = tester.getRect(
          find.byKey(const ValueKey('sent-media-attachment-last')),
        );
        final beforeRect = tester.getRect(find.byTooltip('before.txt'));
        expect(textRect.bottom, lessThan(stripRect.top));
        expect(stripRect.right, closeTo(408, 1));
        expect(firstRect.left, lessThan(middleRect.left));
        expect(middleRect.left, lessThan(lastRect.left));
        expect(lastRect.bottom, lessThan(beforeRect.top));
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey('sent-file-card-surface')).first,
              )
              .right,
          closeTo(stripRect.right, 1),
        );
        expect(find.text('middle.mp4'), findsNothing);
      },
    );

    testWidgets(
      'narrow strip shows a partial next thumbnail and scrolls to later media',
      (tester) async {
        await _pumpLoadedChatPage(
          tester,
          [
            _userMessage(
              id: 'u1',
              content: '',
              attachments: [
                for (var i = 0; i < 6; i++)
                  _mediaAttachment('media$i', 'image'),
              ],
            ),
          ],
          size: const Size(320, 800),
        );

        final stripRect = tester.getRect(
          find.byKey(const ValueKey('user-message-media-strip')),
        );
        final first = tester.getRect(
          find.byKey(const ValueKey('sent-media-attachment-media0')),
        );
        final fourth = tester.getRect(
          find.byKey(const ValueKey('sent-media-attachment-media3')),
        );
        expect(first.width, closeTo(72, 1));
        final fourthVisibleWidth =
            (fourth.right.clamp(stripRect.left, stripRect.right) -
                    fourth.left.clamp(stripRect.left, stripRect.right))
                .clamp(0.0, 72.0);
        expect(fourthVisibleWidth, lessThan(72));

        await tester.drag(
          find.byKey(const ValueKey('user-message-media-strip')),
          const Offset(-400, 0),
        );
        await tester.pumpAndSettle();
        final sixth = tester.getRect(
          find.byKey(const ValueKey('sent-media-attachment-media5')),
        );
        expect(sixth.right, lessThanOrEqualTo(stripRect.right));
      },
    );

    testWidgets('tapping a sent video thumbnail opens its preview', (
      tester,
    ) async {
      var videoWasReadForPreview = false;
      PendingVideoThumbnail.frameLoaderOverride = (attachment) async =>
          const PendingVideoFrame(bytes: null, duration: null);
      AttachmentStorage.readFileOverrideForTesting = (path) async {
        videoWasReadForPreview = path == '/tmp/sent-video';
        return null;
      };
      addTearDown(() => AttachmentStorage.readFileOverrideForTesting = null);
      addTearDown(() => PendingVideoThumbnail.frameLoaderOverride = null);
      await _pumpLoadedChatPage(tester, [
        _userMessage(
          id: 'u1',
          content: '',
          attachments: [_mediaAttachment('sent-video', 'video')],
        ),
      ]);

      await tester.tap(
        find.byKey(const ValueKey('sent-media-attachment-sent-video')),
      );
      await tester.pumpAndSettle();
      expect(videoWasReadForPreview, isTrue);
    });

    testWidgets('attachment-only media keeps the general message actions', (
      tester,
    ) async {
      await _pumpLoadedChatPage(tester, [
        _userMessage(
          id: 'u1',
          content: '',
          attachments: [_mediaAttachment('action-photo', 'image')],
        ),
      ]);

      await _tapUserMessageMore(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    });

    testWidgets('long-pressing media opens its attachment actions', (
      tester,
    ) async {
      await _pumpLoadedChatPage(tester, [
        _userMessage(
          id: 'u1',
          content: '',
          attachments: [_mediaAttachment('action-photo', 'image')],
        ),
      ]);

      await tester.longPress(
        find.byKey(const ValueKey('sent-media-attachment-action-photo')),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(SentMediaStrip));
      expect(
        find.text(AppLocalizations.of(context)!.chatAttachmentDetails),
        findsOneWidget,
      );
    });
  });

  testWidgets('assistant generated image attachment is shown in the bubble', (
    tester,
  ) async {
    await _pumpLoadedChatPage(tester, [
      ChatMessage(
        id: 'a1',
        role: 'assistant',
        content: 'Here is the image',
        attachments: [_generatedImageAttachment()],
        createdAt: DateTime(2025, 1, 1),
      ),
    ]);

    expect(
      find.byKey(const ValueKey('assistant-message-attachment-area')),
      findsOneWidget,
    );
    expect(find.byType(MessageAttachmentPreview), findsOneWidget);
    expect(find.text('generated-1.png'), findsOneWidget);
  });

  group('ChatPage user message attachment preview order', () {
    testWidgets(
      'attachment previews preserve the pending/send order',
      (tester) async {
        await _pumpLoadedChatPage(tester, [
          _userMessage(
            id: 'u1',
            content: '三个文件',
            attachments: [
              _namedDocumentAttachment('alpha.txt'),
              _namedDocumentAttachment('bravo.txt'),
              _namedDocumentAttachment('charlie.txt'),
            ],
          ),
        ]);

        final names = tester
            .widgetList<SentFileCard>(find.byType(SentFileCard))
            .map((preview) => preview.attachment.fileName)
            .toList();
        expect(names, ['alpha.txt', 'bravo.txt', 'charlie.txt']);
      },
    );

    testWidgets(
      'all attachment cards stay visible in order when they wrap',
      (tester) async {
        // A narrow viewport wraps cards onto rows instead of hiding them in a strip.
        await tester.binding.setSurfaceSize(const Size(400, 800));
        await tester.pumpWidget(
          createChatTestAppWithMessages([
            _userMessage(
              id: 'u1',
              content: '一批文件',
              attachments: [
                for (var i = 0; i < 8; i++) _namedDocumentAttachment('f$i.txt'),
              ],
            ),
          ]),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();

        final names = tester
            .widgetList<SentFileCard>(find.byType(SentFileCard))
            .map((preview) => preview.attachment.fileName)
            .toList();
        expect(names, [for (var i = 0; i < 8; i++) 'f$i.txt']);
      },
    );
  });
}
