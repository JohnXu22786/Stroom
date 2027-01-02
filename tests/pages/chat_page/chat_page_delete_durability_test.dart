// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:stroom/pages/chat/widgets/message_action_row.dart'
    show UserMessageMenu;
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/attachment_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AttachmentStorage.resetOverridesForTesting();
  });

  tearDown(AttachmentStorage.resetOverridesForTesting);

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
      'conversations': jsonEncode([conversation.toMap()]),
      'active_conversation_id': conversation.id,
    });
    final container = ProviderContainer(
      overrides: [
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
    await tester.pumpAndSettle();

    AttachmentStorage.deleteCompressedImageOverrideForTesting =
        ({required conversationId, required hash}) async => true;
    final finishDeletion = Completer<bool>();
    Map<String, dynamic>? persistedAtDelete;
    AttachmentStorage.readFileOverrideForTesting =
        (path) async => Uint8List.fromList([1, 2, 3, 4]);
    AttachmentStorage.deleteFileOverrideForTesting = (path) async {
      final prefs = await SharedPreferences.getInstance();
      final json = prefs.getString('conversations');
      if (json != null) {
        final conversations = jsonDecode(json) as List<dynamic>;
        persistedAtDelete = (conversations.single as Map<String, dynamic>);
      }
      return finishDeletion.future;
    };

    await tester.tap(find.descendant(
        of: find.byType(UserMessageMenu).first,
        matching: find.byIcon(Icons.more_horiz)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();

    expect(persistedAtDelete, isNotNull);
    expect(persistedAtDelete!['messages'], isEmpty);
    container.read(conversationsProvider.notifier).createConversation();
    await tester.pumpAndSettle();
    container.read(activeConversationIdProvider.notifier).state =
        conversation.id;
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'wait for deletion');
    await tester.pumpAndSettle();
    IconButton send() => tester.widget<IconButton>(find.ancestor(
        of: find.byIcon(Icons.arrow_upward_rounded),
        matching: find.byType(IconButton)));
    expect(send().onPressed, isNull);
    finishDeletion.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('wait for deletion'), findsOneWidget);
    expect(send().onPressed, isNotNull);
    await tester
        .pump(const Duration(seconds: 1)); // Flush debounced draft persistence.
  });
}
