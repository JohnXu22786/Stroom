import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/storage_service.dart';

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;

  @override
  Future<String> getTemporaryPath() async => root;
}

void _dummyOnSend(String text, List<Attachment> attachments) {}
void _dummyOnStop() {}
void _dummyOnToolsChanged(Set<String> tools) {}
void _dummyOnModelSelected(int index) {}

Widget _buildEditModeComposer({
  Key? key,
  required List<Attachment> attachments,
  required void Function(String, String, List<Attachment>) onEditSend,
  String messageId = 'msg-1',
  String messageText = '原文本',
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) => ConversationsNotifier(ref)),
      activeConversationIdProvider.overrideWith((ref) => 'conv-1'),
      providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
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
      home: Scaffold(
        body: ChatComposerWidget(
          key: key,
          onSend: _dummyOnSend,
          onStop: _dummyOnStop,
          onEnabledToolsChanged: _dummyOnToolsChanged,
          onModelSelected: _dummyOnModelSelected,
          editingMessageId: messageId,
          editingMessageText: messageText,
          editingMessageAttachments: attachments,
          onEditSend: onEditSend,
        ),
      ),
    ),
  );
}

Widget _buildNormalComposer() {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) => ConversationsNotifier(ref)),
      activeConversationIdProvider.overrideWith((ref) => 'conv-1'),
      providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
    ],
    child: const MaterialApp(
      locale: Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: ChatComposerWidget(
          onSend: _dummyOnSend,
          onStop: _dummyOnStop,
          onEnabledToolsChanged: _dummyOnToolsChanged,
          onModelSelected: _dummyOnModelSelected,
        ),
      ),
    ),
  );
}

Future<void> _flushRealAsync(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    });
  }
}

void main() {
  late Directory tmpRoot;
  late PathProviderPlatform previousPathProvider;
  late Uint8List attachmentBytes;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    previousPathProvider = PathProviderPlatform.instance;
    tmpRoot =
        await Directory.systemTemp.createTemp('stroom_composer_edit_files_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
    AppStorage.resetCache();
    await Directory('${tmpRoot.path}/attachments').create(recursive: true);
    AttachmentStorage.resetOverridesForTesting();
    attachmentBytes = Uint8List.fromList([1, 2, 3, 4]);
    AttachmentStorage.readFileOverrideForTesting = (path) async {
      final file = File('${tmpRoot.path}/$path');
      return file.existsSync() ? file.readAsBytesSync() : null;
    };
    AttachmentStorage.deleteFileOverrideForTesting = (path) async {
      final file = File('${tmpRoot.path}/$path');
      if (await file.exists()) await file.delete();
      return true;
    };
  });

  tearDown(() async {
    AttachmentStorage.resetOverridesForTesting();
    PathProviderPlatform.instance = previousPathProvider;
    AppStorage.resetCache();
    await tmpRoot.delete(recursive: true);
  });

  Attachment originalAttachment(
      {String id = 'orig-1', String hash = 'hash-orig'}) {
    return Attachment(
      id: id,
      fileName: 'source.pdf',
      mimeType: 'application/pdf',
      fileType: 'document',
      hash: hash,
      storagePath: 'attachments/${hash}_1.pdf',
      fileSize: attachmentBytes.length,
      conversationId: 'conv-1',
    );
  }

  Future<void> seedFile(Attachment attachment) async {
    final file = File('${tmpRoot.path}/${attachment.storagePath}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(attachmentBytes);
  }

  bool fileExists(Attachment attachment) =>
      File('${tmpRoot.path}/${attachment.storagePath}').existsSync();

  group('编辑模式附件文件的清理时机', () {
    testWidgets('移除原附件后提交仍由消息层决定源文件清理', (tester) async {
      final attachment = originalAttachment();
      await seedFile(attachment);
      List<Attachment>? sentAttachments;

      await tester.pumpWidget(
        _buildEditModeComposer(
          attachments: [attachment],
          onEditSend: (id, text, attachments) => sentAttachments = attachments,
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('pending_att_orig-1')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pump();
      await _flushRealAsync(tester);
      expect(fileExists(attachment), isTrue);

      await tester.enterText(find.byType(TextField), '新文本');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await _flushRealAsync(tester);

      expect(sentAttachments, isEmpty);
      expect(fileExists(attachment), isTrue);
    });

    testWidgets('替换原附件后移除编辑产物会保留源文件字节', (tester) async {
      final attachment = originalAttachment();
      await seedFile(attachment);
      final key = GlobalKey<ChatComposerWidgetState>();

      await tester.pumpWidget(
        _buildEditModeComposer(
          key: key,
          attachments: [attachment],
          onEditSend: (_, __, ___) {},
        ),
      );
      await tester.pump();

      final editedBytes = Uint8List.fromList([9, 8, 7, 6]);
      await tester.runAsync(
        () => key.currentState!
            .updatePendingAttachmentAfterEditForTesting(0, editedBytes),
      );
      await tester.pump();
      final edited = key.currentState!.pendingAttachmentsForTesting.single;

      expect(edited.storagePath, startsWith('attachments/'));
      expect(edited.storagePath, isNot(attachment.storagePath));
      expect(fileExists(attachment), isTrue);
      expect(
        await tester
            .runAsync(() => AttachmentStorage.readFile(edited.storagePath)),
        editedBytes,
      );

      await tester.runAsync(
        () => key.currentState!.removePendingAttachmentForTesting(0),
      );
      await tester.pump();
      await _flushRealAsync(tester);

      expect(fileExists(attachment), isTrue);
      expect(
        await tester.runAsync(
          () => AttachmentStorage.readFile(attachment.storagePath),
        ),
        attachmentBytes,
      );
      expect(
        await tester
            .runAsync(() => AttachmentStorage.readFile(edited.storagePath)),
        isNull,
      );
    });

    testWidgets('取消编辑后原消息附件文件保持不变', (tester) async {
      final attachment = originalAttachment();
      await seedFile(attachment);

      await tester.pumpWidget(
        _buildEditModeComposer(
            attachments: [attachment], onEditSend: (_, __, ___) {}),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('pending_att_orig-1')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pump();
      await _flushRealAsync(tester);
      expect(fileExists(attachment), isTrue);

      await tester.pumpWidget(_buildNormalComposer());
      await tester.pump();
      await _flushRealAsync(tester);

      expect(find.text('编辑消息'), findsNothing);
      expect(fileExists(attachment), isTrue);
    });

    testWidgets('切换到无附件消息编辑时不清理上一消息的源文件', (tester) async {
      final attachment = originalAttachment();
      await seedFile(attachment);

      await tester.pumpWidget(
        _buildEditModeComposer(
            attachments: [attachment], onEditSend: (_, __, ___) {}),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('pending_att_orig-1')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pump();
      await _flushRealAsync(tester);

      List<Attachment>? sentAttachments;
      await tester.pumpWidget(
        _buildEditModeComposer(
          attachments: const [],
          onEditSend: (id, text, attachments) => sentAttachments = attachments,
          messageId: 'msg-2',
          messageText: '文本2',
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('pending_att_orig-1')), findsNothing);

      await tester.enterText(find.byType(TextField), '文本2');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await _flushRealAsync(tester);

      expect(sentAttachments, isEmpty);
      expect(fileExists(attachment), isTrue);
    });
  });
}
