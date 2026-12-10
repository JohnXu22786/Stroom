// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/providers/conversation_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('null read marker survives serialized reload with unread reply', () {
    final conversation = Conversation(
      id: 'unread-reply',
      title: 'Unread reply',
      messages: [
        ChatMessage(id: 'assistant-1', role: 'assistant', content: 'Reply'),
      ],
      lastReadMessageId: null,
      isManuallyUnread: true,
    );

    final serialized = jsonEncode(conversation.toMap());
    final reloaded = Conversation.fromMap(
      Map<String, dynamic>.from(jsonDecode(serialized) as Map),
    );

    expect(reloaded.lastReadMessageId, isNull);
    expect(reloaded.isManuallyUnread, isTrue);
  });

  test(
    'legacy record without read marker migrates to latest non-streaming reply',
    () {
      final legacyMap = <String, dynamic>{
        'id': 'legacy',
        'title': 'Legacy',
        'messages': [
          ChatMessage(id: 'assistant-1', role: 'assistant', content: 'Old')
              .toMap(),
          ChatMessage(
            id: 'assistant-streaming',
            role: 'assistant',
            content: 'Still writing',
            isStreaming: true,
          ).toMap(),
        ],
      };

      final reloaded = Conversation.fromMap(legacyMap);

      expect(reloaded.lastReadMessageId, 'assistant-1');
    },
  );

  test('malformed read marker keeps the existing legacy fallback', () {
    final malformedMap = <String, dynamic>{
      'id': 'malformed',
      'title': 'Malformed',
      'lastReadMessageId': 42,
      'messages': [
        ChatMessage(id: 'assistant-1', role: 'assistant', content: 'Reply')
            .toMap(),
      ],
    };

    final reloaded = Conversation.fromMap(malformedMap);

    expect(reloaded.lastReadMessageId, 'assistant-1');
  });

  test(
    'manual unread state survives persistence reload and opens as read',
    () async {
      final conversation = Conversation(
        id: 'saved',
        title: 'Saved',
        messages: [
          ChatMessage(id: 'assistant-1', role: 'assistant', content: 'Hi'),
        ],
        lastReadMessageId: 'assistant-1',
        isManuallyUnread: true,
      );
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([conversation.toMap()]),
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).ready;
      final notifier = container.read(conversationsProvider.notifier);
      expect(notifier.state.single.isManuallyUnread, isTrue);

      notifier.selectConversation('saved');
      await Future<void>.delayed(const Duration(milliseconds: 650));
      expect(notifier.state.single.isManuallyUnread, isFalse);
      expect(notifier.state.single.lastReadMessageId, 'assistant-1');

      final saved = (jsonDecode(
        (await SharedPreferences.getInstance()).getString(
          'conversations',
        )!,
      ) as List)
          .single as Map<String, dynamic>;
      expect(saved['isManuallyUnread'], isNot(true));
    },
  );

  test('marking read advances latest successful assistant marker', () async {
    final conversation = Conversation(
      id: 'manual',
      title: 'Manual',
      messages: [
        ChatMessage(id: 'old', role: 'assistant', content: 'Old'),
        ChatMessage(id: 'new', role: 'assistant', content: 'New'),
      ],
      lastReadMessageId: 'old',
      isManuallyUnread: true,
    );
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        conversationsProvider.overrideWith((ref) {
          final notifier = ConversationsNotifier(ref);
          notifier.state = [conversation];
          return notifier;
        }),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(conversationsProvider.notifier);
    notifier.toggleConversationReadState('manual', isUnread: false);
    expect(conversation.isManuallyUnread, isTrue);
    notifier.toggleConversationReadState('manual', isUnread: true);

    expect(conversation.isManuallyUnread, isFalse);
    expect(conversation.lastReadMessageId, 'new');
  });

  test('persisting a reply does not mark it read before the chat is visible',
      () async {
    final activeConversation = Conversation(
      id: 'active',
      title: 'Active',
      messages: [
        ChatMessage(id: 'old-active', role: 'assistant', content: 'Old'),
      ],
      lastReadMessageId: 'old-active',
      isManuallyUnread: true,
    );
    final inactiveConversation = Conversation(
      id: 'inactive',
      title: 'Inactive',
      messages: [
        ChatMessage(id: 'old-inactive', role: 'assistant', content: 'Old'),
      ],
      lastReadMessageId: 'old-inactive',
    );
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [activeConversation, inactiveConversation];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => 'active'),
    ]);
    addTearDown(container.dispose);

    final notifier = container.read(conversationsProvider.notifier);
    await notifier.updateMessages('active', [
      ChatMessage(id: 'reply-active', role: 'assistant', content: 'Reply'),
    ]);
    await notifier.updateMessages('inactive', [
      ChatMessage(id: 'reply-inactive', role: 'assistant', content: 'Reply'),
    ]);

    expect(activeConversation.lastReadMessageId, 'old-active');
    expect(activeConversation.isManuallyUnread, isTrue);
    expect(inactiveConversation.lastReadMessageId, 'old-inactive');
  });

  test('removing the latest read reply preserves the previous read baseline',
      () async {
    final conversation = Conversation(
      id: 'removed-read-reply',
      title: 'Removed read reply',
      messages: [
        ChatMessage(id: 'older-read', role: 'assistant', content: 'Older'),
        ChatMessage(id: 'latest-read', role: 'assistant', content: 'Latest'),
      ],
      lastReadMessageId: 'latest-read',
      isManuallyUnread: true,
    );
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [conversation];
        return notifier;
      }),
    ]);
    addTearDown(container.dispose);

    await container.read(conversationsProvider.notifier).updateMessages(
      'removed-read-reply',
      [
        ChatMessage(id: 'older-read', role: 'assistant', content: 'Older'),
        ChatMessage(id: 'new-reply', role: 'assistant', content: 'New'),
      ],
    );

    expect(conversation.lastReadMessageId, 'older-read');
    expect(conversation.isManuallyUnread, isTrue);
  });

  test('switching away preserves a reply that was not marked read', () {
    final previousConversation = Conversation(
      id: 'previous',
      title: 'Previous',
      messages: [
        ChatMessage(id: 'old-previous', role: 'assistant', content: 'Old'),
        ChatMessage(id: 'unseen-reply', role: 'assistant', content: 'New'),
      ],
      lastReadMessageId: 'old-previous',
    );
    final targetConversation = Conversation(
      id: 'target',
      title: 'Target',
      messages: [
        ChatMessage(id: 'target-reply', role: 'assistant', content: 'Target'),
      ],
      lastReadMessageId: null,
      isManuallyUnread: true,
    );
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [previousConversation, targetConversation];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => 'previous'),
    ]);
    addTearDown(container.dispose);

    container.read(conversationsProvider.notifier).selectConversation('target');

    expect(previousConversation.lastReadMessageId, 'old-previous');
    expect(targetConversation.lastReadMessageId, 'target-reply');
    expect(targetConversation.isManuallyUnread, isFalse);
  });

  test('creating a conversation preserves an unseen reply in the previous chat',
      () {
    final previousConversation = Conversation(
      id: 'previous',
      title: 'Previous',
      messages: [
        ChatMessage(id: 'old-previous', role: 'assistant', content: 'Old'),
        ChatMessage(id: 'unseen-reply', role: 'assistant', content: 'New'),
      ],
      lastReadMessageId: 'old-previous',
    );
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [previousConversation];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => 'previous'),
    ]);
    addTearDown(container.dispose);

    final newConversationId =
        container.read(conversationsProvider.notifier).createConversation();

    expect(previousConversation.lastReadMessageId, 'old-previous');
    expect(container.read(activeConversationIdProvider), newConversationId);
  });

  test('marking an errored conversation read preserves its error marker',
      () async {
    final conversation = Conversation(
      id: 'error',
      title: 'Error',
      messages: [
        ChatMessage(
          id: 'previous-success',
          role: 'assistant',
          content: 'Succeeded',
        ),
        ChatMessage(
          id: 'failed',
          role: 'assistant',
          content: 'Failed',
          isError: true,
        ),
      ],
      lastReadMessageId: 'earlier-read',
      isManuallyUnread: true,
    );
    final container = ProviderContainer(overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [conversation];
        return notifier;
      }),
    ]);
    addTearDown(container.dispose);

    container
        .read(conversationsProvider.notifier)
        .toggleConversationReadState('error', isUnread: true);

    expect(conversation.isManuallyUnread, isFalse);
    expect(conversation.lastReadMessageId, 'previous-success');
    expect(conversation.messages.last.isError, isTrue);
  });
}
