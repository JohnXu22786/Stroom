import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/ai_gateway/ai_gateway.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/chat_stream_manager.dart';
import 'package:stroom/services/conversation_repository_memory.dart';
import 'package:visibility_detector/visibility_detector.dart';

// `tests/` is the repository's test root; analyzer otherwise treats the
// standard test-only setup APIs below as production callers.
// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member

class _AccountAdapter extends ChatAdapter {
  @override
  List<AvailableModel> availableModels(ProviderEntriesState entriesState) => [
        const AvailableModel(
          displayName: 'Selected model | Provider',
          modelId: 'selected-model',
          providerName: 'Provider',
          providerConfigId: 'config',
          configIndex: 0,
          modelIndex: 0,
        ),
      ];

  @override
  void selectModel(
      ProviderEntriesState entriesState, int configIndex, int modelIndex) {
    currentConfigIndex = configIndex;
    currentModelIndex = modelIndex;
  }

  @override
  (String, String, String)? routedModelIdentityForAssistant(
    Assistant? assistant,
    ProviderEntriesState entriesState,
  ) =>
      ('group', 'model', 'protocol');

  @override
  Future<List<AiGatewayAccount>> routedAccountChoicesForSelectedModel() async =>
      [
        AiGatewayAccount(
          id: 'account-a',
          connectorType: 'openai',
          authType: 'api_key',
          displayName: 'Account A',
        ),
      ];
}

class _RecordingManager extends ChatStreamManager {
  _RecordingManager() : super(null);
  final _accountAdapter = _AccountAdapter();
  final accountIds = <String?>[];
  final pending = Completer<StreamResult>();

  @override
  ChatAdapter get adapter => _accountAdapter;

  @override
  Future<StreamResult> startStreaming({
    required String text,
    required String convId,
    required List<ChatMessage> history,
    List<ChatMessage>? requestHistoryOverride,
    List<ChatMessage>? historyOnSuccess,
    bool replaceHistoryOnError = false,
    List<ToolDefinition> tools = const [],
    bool reasoning = false,
    String reasoningEffort = 'medium',
    Map<String, String> reasoningParamValues = const {},
    String? selectedAccountId,
    String? streamingMsgId,
    Assistant? assistant,
    Map<String, String>? customParamValues,
    ProviderEntriesState? entriesStateOverride,
  }) {
    accountIds.add(selectedAccountId);
    return pending.future;
  }
}

void main() {
  for (final returnToDraft in [false, true]) {
    testWidgets(
        returnToDraft
            ? 'switching away and back during a new draft send preserves the draft'
            : 'switching away during a new draft send preserves text and attachments without sending to another conversation',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([
          Conversation(
                  id: 'other',
                  title: 'Other',
                  createdAt: DateTime(2026),
                  updatedAt: DateTime(2026))
              .toMap(),
        ]),
      });
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      addTearDown(() => VisibilityDetectorController.instance.updateInterval =
          const Duration(milliseconds: 500));
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final attachmentDir =
          Directory.systemTemp.createTempSync('stroom-draft-race-');
      addTearDown(() => attachmentDir.deleteSync(recursive: true));
      final attachmentSubdir = Directory('${attachmentDir.path}/attachments')
        ..createSync();
      final attachmentFile = File('${attachmentSubdir.path}/note.txt')
        ..writeAsBytesSync([97, 98, 99]);
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          pathChannel, (call) async => attachmentDir.path);
      addTearDown(() => messenger.setMockMethodCallHandler(pathChannel, null));
      final manager = _RecordingManager();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          chatStreamManagerProvider.overrideWith((ref) => manager),
          conversationRepositoryProvider
              .overrideWithValue(MemoryConversationRepository()),
          activeConversationIdProvider.overrideWith((ref) => null),
          providerEntriesProvider
              .overrideWith((ref) => ProviderEntriesNotifier()),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate
          ],
          home: ChatPage(),
        ),
      ));
      final container =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      await tester
          .runAsync(() => container.read(conversationsProvider.notifier).ready);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.byIcon(Icons.account_circle_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account A'));
      await tester.pumpAndSettle();
      final composer =
          tester.widget<ChatComposerWidget>(find.byType(ChatComposerWidget));
      final attachment = Attachment(
          id: 'draft-file',
          fileName: 'note.txt',
          mimeType: 'text/plain',
          fileType: 'file',
          hash: 'file-hash',
          storagePath: 'attachments/note.txt',
          fileSize: 3,
          base64Data: 'YWJj');
      composer.onSend('keep this', [attachment]);
      final createdId = container.read(activeConversationIdProvider);
      expect(createdId, isNotNull);
      expect(createdId, isNot('other'));
      // Navigate before the first asynchronous send step completes; both
      // conversations expose the same model identity in this fixture.
      container.read(activeConversationIdProvider.notifier).state = 'other';
      if (returnToDraft) {
        container.read(activeConversationIdProvider.notifier).state = createdId;
      }
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(container.read(activeConversationIdProvider),
          returnToDraft ? createdId : 'other');
      expect(manager.accountIds, isEmpty);
      final conversations = container.read(conversationsProvider);
      final draft = conversations.singleWhere((item) => item.id == createdId);
      final other = conversations.singleWhere((item) => item.id == 'other');
      expect(draft.draftText, 'keep this');
      expect(draft.draftAttachments.single.id, 'draft-file');
      expect(draft.draftAttachments.single.base64Data, 'YWJj');
      expect(draft.lastUsedModelId, 'selected-model');
      expect(draft.messages, isEmpty);
      expect(other.messages, isEmpty);
      expect(other.draftText, isEmpty);
      expect(attachmentFile.existsSync(), isTrue);
      // Persistence and the repository journal run on real asynchronous I/O,
      // not the widget test's simulated clock.
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 25));
      }
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('conversations')!) as List;
      final storedDraft =
          stored.cast<Map>().singleWhere((item) => item['id'] == createdId);
      expect(storedDraft['draftText'], 'keep this');
      final storedAttachment =
          (storedDraft['draftAttachments'] as List).single as Map;
      expect(storedAttachment['id'], 'draft-file');
      expect(storedAttachment['storagePath'], 'attachments/note.txt');
      expect(storedAttachment['base64Data'], 'YWJj');
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    });
  }
}
