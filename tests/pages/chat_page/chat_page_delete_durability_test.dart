// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/stroom_conversation.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/chat/widgets/message_action_row.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/conversation_record_adapter.dart';
import 'package:stroom/services/conversation_repository.dart';
import 'package:stroom/services/conversation_repository_memory.dart';
import 'package:stroom/services/attachment_storage.dart';

class _ReadFailureRepository extends MemoryConversationRepository {
  bool fail = false;

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) {
    if (fail && limit == 100) throw StateError('history unavailable');
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }
}

Future<void> _pumpChatFrames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AttachmentStorage.resetOverridesForTesting();
  });

  tearDown(AttachmentStorage.resetOverridesForTesting);

  test('cleanup scans unopened conversations without loading their windows',
      () async {
    final repository = MemoryConversationRepository();
    await repository.initialize();
    addTearDown(repository.close);
    final attachment = Attachment(
      id: 'shared-file',
      fileName: 'shared.txt',
      mimeType: 'text/plain',
      fileType: 'file',
      hash: 'shared-hash',
      storagePath: 'attachments/shared.txt',
      fileSize: 4,
    );
    for (final id in ['deleted', 'retained']) {
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': id,
          'title': id,
          'messages': [
            ChatMessage(
              id: 'ref-$id',
              role: 'user',
              content: id,
              attachments: [attachment],
            ).toMap(),
          ],
        }),
      );
    }
    final container = ProviderContainer(overrides: [
      conversationRepositoryProvider.overrideWithValue(repository),
      activeConversationIdProvider.overrideWith((ref) => 'deleted'),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    expect(await notifier.deleteConversation('deleted', cleanupFiles: false),
        isTrue);
    expect(
        await notifier.retainedAttachmentPaths(notifier.currentConversations),
        contains(attachment.storagePath));
    expect(notifier.currentConversations.single.messages, isEmpty);
  });

  testWidgets('persists message removal before deleting its attachment', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final conversation = Conversation(
      id: 'delete-durability-conversation',
      title: 'Delete durability',
      messages: [
        ChatMessage(
          id: 'attached-message',
          role: 'user',
          content: 'Attached message',
          attachments: [
            Attachment(
              id: 'attachment',
              fileName: 'file.txt',
              mimeType: 'text/plain',
              fileType: 'file',
              hash: 'file-hash',
              storagePath: 'attachments/file.txt',
              fileSize: 4,
            ),
          ],
        ),
      ],
    );
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': conversation.id,
    });
    final repository = MemoryConversationRepository();
    await repository.initialize();
    await repository.importConversation(
      ConversationRecordAdapter.fromLegacyMap(conversation.toMap()),
    );
    addTearDown(repository.close);
    final container = ProviderContainer(
      overrides: [
        conversationRepositoryProvider.overrideWithValue(repository),
        activeConversationIdProvider.overrideWith((ref) => conversation.id),
        providerEntriesProvider.overrideWith(
          (ref) => ProviderEntriesNotifier(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ChatPage(),
        ),
      ),
    );
    await _pumpChatFrames(tester);

    int? persistedMessageCountAtDelete;
    AttachmentStorage.readFileOverrideForTesting =
        (path) async => Uint8List.fromList([1, 2, 3, 4]);
    AttachmentStorage.deleteFileOverrideForTesting = (path) async {
      persistedMessageCountAtDelete = await repository.countMessages(
        conversationId: conversation.id,
      );
      return true;
    };

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await _pumpChatFrames(tester);
    await tester.tap(find.text('删除').last);
    await _pumpChatFrames(tester);

    expect(persistedMessageCountAtDelete, 0);
  });

  for (final fail in [false, true])
    testWidgets(
      fail
          ? 'attachment read failure preserves the message and reports failure'
          : 'deleting an attachment keeps bytes referenced by older history aliases',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'shared-attachment-history',
        });
        final repository = _ReadFailureRepository();
        await repository.initialize();
        final attachment = Attachment(
          id: 'shared-attachment',
          fileName: 'file.txt',
          mimeType: 'text/plain',
          fileType: 'file',
          hash: 'file-hash',
          storagePath: 'attachments/shared-file.txt',
          fileSize: 4,
        );
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'shared-attachment-history',
            'title': 'Shared attachment history',
            'messages': [
              ChatMessage(
                id: 'older-reference',
                role: 'user',
                content: 'Older reference',
                attachments: [attachment],
              ).toMap(),
              for (var index = 1; index < 20; index++)
                ChatMessage(
                  id: 'm$index',
                  role: 'user',
                  content: 'Message $index',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
              ChatMessage(
                id: 'latest-reference',
                role: 'user',
                content: 'Latest reference',
                attachments: [
                  attachment.copyWith(
                      storagePath: 'temp_edited/shared-file.txt')
                ],
                createdAt: DateTime(2025, 1, 1).add(const Duration(hours: 20)),
              ).toMap(),
            ],
          }),
        );
        addTearDown(repository.close);
        final container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith(
              (ref) => 'shared-attachment-history',
            ),
            providerEntriesProvider.overrideWith(
              (ref) => ProviderEntriesNotifier(),
            ),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: Scaffold(body: ChatPage()),
            ),
          ),
        );
        await _pumpChatFrames(tester);
        expect(
          container
              .read(conversationsProvider)
              .single
              .messages
              .map((message) => message.id),
          isNot(contains('older-reference')),
          reason:
              'the older attachment reference should remain outside the page',
        );

        var deleteCalls = 0;
        AttachmentStorage.readFileOverrideForTesting =
            (path) async => Uint8List.fromList([1, 2, 3, 4]);
        AttachmentStorage.deleteFileOverrideForTesting = (path) async {
          deleteCalls++;
          return true;
        };
        final latestRow = find.byWidgetPredicate(
          (widget) =>
              widget is MessageActionRow &&
              widget.messageText == 'Latest reference',
        );
        expect(latestRow, findsOneWidget);
        await tester.tap(
          find.descendant(
            of: latestRow,
            matching: find.byIcon(Icons.delete_outline),
          ),
        );
        await _pumpChatFrames(tester);
        repository.fail = fail;
        await tester.tap(find.text('删除').last);
        await _pumpChatFrames(tester);

        expect(deleteCalls, 0);
        repository.fail = false;
        final ids = (await repository.getMessages('shared-attachment-history'))
            .map((m) => m.id);
        expect(ids, contains('older-reference'));
        if (fail) {
          final l10n =
              AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
          expect(
              find.text(
                  l10n.fileManagerDeleteFailed(l10n.textStorageReadFailed)),
              findsOneWidget);
          expect(ids, contains('latest-reference'));
        } else {
          expect(ids, isNot(contains('latest-reference')));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
}
