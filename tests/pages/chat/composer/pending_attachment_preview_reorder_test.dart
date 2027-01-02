import 'dart:io';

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
import 'package:stroom/widgets/pending_video_thumbnail.dart';
import 'package:stroom/utils/pending_video_thumbnail_loader.dart';

void _dummyOnSend(String text, List<Attachment> attachments) {}
void _dummyOnStop() {}
void _dummyOnToolsChanged(Set<String> tools) {}
void _dummyOnModelSelected(int index) {}

/// 测试用 PathProvider：把"应用文档目录"指向临时目录，让
/// AttachmentStorage 的磁盘读写落到真实临时文件上（与
/// draft_attachments_test.dart 同一模式）。
class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;

  @override
  Future<String> getTemporaryPath() async => root;
}

ProviderContainer _buildContainer() {
  SharedPreferences.setMockInitialValues({});
  return ProviderContainer(
    overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [
          Conversation(id: 'test-conv-id', title: 'Test', messages: []),
        ];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
      providerEntriesProvider.overrideWith(
        (ref) => ProviderEntriesNotifier(),
      ),
    ],
  );
}

Widget _composer({
  required ProviderContainer container,
  required List<Attachment> initialDraftAttachments,
  required void Function(String text, List<Attachment> attachments) onSend,
  void Function(Attachment attachment)? onPreviewAttachment,
  Locale locale = const Locale('zh', 'CN'),
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: ChatComposerWidget(
          conversationId: 'test-conv-id',
          initialDraftAttachments: initialDraftAttachments,
          onSend: onSend,
          onStop: _dummyOnStop,
          onEnabledToolsChanged: _dummyOnToolsChanged,
          onModelSelected: _dummyOnModelSelected,
          onPreviewAttachment: onPreviewAttachment,
        ),
      ),
    ),
  );
}

/// 文档附件：待发芯片无需文件 IO 即可渲染（图标 + 文件名），
/// 恢复草稿时 readFile 读不到文件也只是静默返回 null。
Attachment _docAttachment(String id, String fileName) {
  return Attachment(
    id: id,
    fileName: fileName,
    mimeType: 'text/plain',
    fileType: 'document',
    hash: 'hash-$id',
    storagePath: 'attachments/$id.txt',
    fileSize: 1024,
    conversationId: 'test-conv-id',
  );
}

Attachment _videoAttachment(String id, String fileName) {
  return Attachment(
    id: id,
    fileName: fileName,
    mimeType: 'video/mp4',
    fileType: 'video',
    hash: 'hash-$id',
    storagePath: 'attachments/$id.mp4',
    fileSize: 19234,
    conversationId: 'test-conv-id',
  );
}

void main() {
  setUp(() {
    PendingVideoThumbnail.frameLoaderOverride = (attachment) async =>
        const PendingVideoFrame(bytes: null, duration: Duration(seconds: 42));
  });

  tearDown(() {
    PendingVideoThumbnail.frameLoaderOverride = null;
    PendingVideoThumbnail.clearCacheForTesting();
  });

  group('ChatComposerWidget pending attachments rendering', () {
    testWidgets('composer shows attachment panel when attach button is tapped',
        (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith(
              (ref) => ConversationsNotifier(ref),
            ),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
            providerEntriesProvider.overrideWith(
              (ref) => ProviderEntriesNotifier(),
            ),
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
            home: Scaffold(
              body: ChatComposerWidget(
                onSend: _dummyOnSend,
                onStop: _dummyOnStop,
                onEnabledToolsChanged: _dummyOnToolsChanged,
                onModelSelected: _dummyOnModelSelected,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('chat-add')), findsOneWidget);

      // Tap the attach button to confirm the panel opens
      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Should show the file attachment panel
      expect(find.text('附件与设置'), findsOneWidget);
    });
  });

  group('ChatComposerWidget pending attachment drag reorder', () {
    late Directory tmpRoot;
    late PathProviderPlatform previousPlatform;

    setUp(() {
      tmpRoot = Directory.systemTemp.createTempSync('stroom_pending_reorder_');
      previousPlatform = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
    });

    tearDown(() {
      PathProviderPlatform.instance = previousPlatform;
      try {
        tmpRoot.deleteSync(recursive: true);
      } catch (_) {
        // 非关键清理
      }
    });

    testWidgets('four attachments collapse and can expand into the grid',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = _buildContainer();
      await tester.pumpWidget(_composer(
        container: container,
        initialDraftAttachments: [
          _docAttachment('a', 'annual-report-v12-final.txt'),
          _docAttachment('b', 'b.txt'),
          _docAttachment('c', 'c.txt'),
          _docAttachment('d', 'd.txt'),
        ],
        onSend: (text, attachments) {},
      ));
      await tester.pump();

      expect(find.byKey(const ValueKey('pending_attachment_tray_expand')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('pending_attachment_grid_a')),
          findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('pending_attachment_tray_expand')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('pending_attachment_grid_a')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('pending_attachment_grid_d')),
          findsOneWidget);
      expect(find.text('annual-report-v12-final.txt'), findsOneWidget);
      expect(find.text('annual-report-v12-final.txt'), findsOneWidget);
      expect(find.text('1.0 KB'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('pending_attachment_grid_a')));
      await tester.pumpAndSettle();
      final fullName = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(fullName.data, 'annual-report-v12-final.txt');
      expect(tester.takeException(), isNull);
    });

    testWidgets('compact documents preserve version and extension by width',
        (tester) async {
      final container = _buildContainer();
      await tester.pumpWidget(_composer(
        container: container,
        initialDraftAttachments: [
          _docAttachment(
            'versioned',
            '夏季咖啡菜单与门店陈列设计方案_上海旗舰店_终稿_v3.csv',
          ),
        ],
        onSend: (text, attachments) {},
      ));
      await tester.pumpAndSettle();

      final compactName = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.data?.contains('v3.csv') == true,
        ),
      );
      expect(compactName.data, contains('v3.csv'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('expanded media tiles keep their minimum size when narrow',
        (tester) async {
      tester.view.physicalSize = const Size(250, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = _buildContainer();
      await tester.pumpWidget(_composer(
        container: container,
        initialDraftAttachments: [
          _videoAttachment('v1', 'one.mp4'),
          _videoAttachment('v2', 'two.mp4'),
          _docAttachment('d1', 'one.txt'),
          _docAttachment('d2', 'two.txt'),
        ],
        onSend: (text, attachments) {},
      ));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('pending_attachment_tray_expand')),
      );
      await tester.pumpAndSettle();

      final videoTile = find
          .descendant(
            of: find.byKey(const ValueKey('pending_attachment_grid_v1')),
            matching: find.byType(InkWell),
          )
          .first;
      expect(tester.getSize(videoTile).width, greaterThanOrEqualTo(52));
      expect(tester.getSize(videoTile).height, greaterThanOrEqualTo(52));
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapsed summary uses singular labels for one item',
        (tester) async {
      final container = _buildContainer();
      await tester.pumpWidget(_composer(
        container: container,
        locale: const Locale('en', 'US'),
        initialDraftAttachments: [
          _videoAttachment('v1', 'one.mp4'),
          _videoAttachment('v2', 'two.mp4'),
          _videoAttachment('v3', 'three.mp4'),
          _docAttachment('d1', 'note.txt'),
        ],
        onSend: (text, attachments) {},
      ));
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(ChatComposerWidget)),
      )!;
      expect(l10n.chatAttachmentTrayVideoCount(1), '1 video');
      expect(l10n.chatAttachmentTrayVideoCount(2), '2 videos');
      expect(l10n.chatAttachmentTrayFileCount(1), '1 file');
      final summary = '${l10n.chatAttachmentTrayVideoCount(3)} · '
          '${l10n.chatAttachmentTrayFileCount(1)}';
      expect(find.text(summary), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('expanded file rows fit at 3x text scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final container = _buildContainer();
      await tester.pumpWidget(_composer(
        container: container,
        initialDraftAttachments: [
          _docAttachment('large', 'annual-report-v12-final.txt'),
          _videoAttachment('v1', 'one.mp4'),
          _videoAttachment('v2', 'two.mp4'),
          _videoAttachment('v3', 'three.mp4'),
        ],
        onSend: (text, attachments) {},
      ));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('pending_attachment_tray_expand')),
      );
      await tester.pumpAndSettle();

      final fileRow =
          find.byKey(const ValueKey('pending_attachment_grid_large'));
      expect(tester.getSize(fileRow).height, greaterThanOrEqualTo(132));
      expect(tester.takeException(), isNull);
    });

    testWidgets('expanded tray returns to the compact row below threshold',
        (tester) async {
      final container = _buildContainer();
      final key = GlobalKey<ChatComposerWidgetState>();
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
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
              conversationId: 'test-conv-id',
              initialDraftAttachments: [
                _docAttachment('a', 'a.txt'),
                _docAttachment('b', 'b.txt'),
                _docAttachment('c', 'c.txt'),
                _docAttachment('d', 'd.txt'),
              ],
              onSend: _dummyOnSend,
              onStop: _dummyOnStop,
              onEnabledToolsChanged: _dummyOnToolsChanged,
              onModelSelected: _dummyOnModelSelected,
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('pending_attachment_tray_expand')),
      );
      await tester.pumpAndSettle();

      await key.currentState!.removePendingAttachmentForTesting(3);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pending_att_a')), findsOneWidget);
      expect(find.byKey(const ValueKey('pending_attachment_tray_collapse')),
          findsNothing);
    });

    testWidgets('video and document tap details show full names and sizes',
        (tester) async {
      final container = _buildContainer();
      final previewed = <String>[];
      await tester.pumpWidget(_composer(
        container: container,
        initialDraftAttachments: [
          _docAttachment('d', 'menu-costs-revision-v12.pdf'),
          _videoAttachment('v', 'coffee-process-final.mp4'),
        ],
        onSend: (text, attachments) {},
        onPreviewAttachment: (attachment) => previewed.add(attachment.id),
      ));
      await tester.pump();

      final videoTile = find
          .descendant(
            of: find.byKey(const ValueKey('pending_att_v')),
            matching: find.byType(InkWell),
          )
          .first;
      expect(tester.getSize(videoTile), const Size(52, 52));
      await tester.tap(find.byKey(const ValueKey('pending_att_v')));
      await tester.pumpAndSettle();
      final fileName = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(fileName.data, 'coffee-process-final.mp4');
      expect(find.text('18.8 KB'), findsOneWidget);

      final localizations = AppLocalizations.of(
        tester.element(find.byType(ChatComposerWidget)),
      )!;
      await tester.tap(find.text(localizations.mediaPreview));
      await tester.pumpAndSettle();
      expect(previewed, ['v']);

      await tester.tap(find.byKey(const ValueKey('pending_att_d')));
      await tester.pumpAndSettle();
      final documentName = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(documentName.data, 'menu-costs-revision-v12.pdf');
      expect(find.text('1.0 KB'), findsOneWidget);
      await tester.tap(find.text(localizations.mediaPreview));
      await tester.pumpAndSettle();
      expect(previewed, ['v', 'd']);
    });

    testWidgets(
      'long-press ~350ms then drag reorders pending chips; send preserves '
      'the reordered order (short drag trigger, not the 500ms default)',
      (tester) async {
        final container = _buildContainer();
        List<Attachment>? sent;
        await tester.pumpWidget(_composer(
          container: container,
          initialDraftAttachments: [
            _docAttachment('a', 'a.txt'),
            _docAttachment('b', 'b.txt'),
          ],
          onSend: (text, atts) => sent = atts,
        ));
        await tester.pump();

        final aFinder = find.byKey(const ValueKey('pending_att_a'));
        final bFinder = find.byKey(const ValueKey('pending_att_b'));
        expect(aFinder, findsOneWidget);
        expect(bFinder, findsOneWidget);

        await tester.pumpAndSettle();
        // Long press slightly past the composer reorder delay.
        final gesture = await tester.startGesture(tester.getCenter(aFinder));
        await tester.pump(const Duration(milliseconds: 350));
        // 拖动第一个芯片越过第二个（芯片宽 72 + 右边距 8 = 80 间距）
        for (var step = 0; step < 12; step++) {
          await gesture.moveBy(const Offset(20, 0));
          await tester.pump(const Duration(milliseconds: 20));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        // 发送：顺序必须与重排后的待发状态一致（b 在前）
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pump();
        // 排空 notifier 的防抖持久化计时器（500ms），避免挂起
        await tester.pump(const Duration(milliseconds: 600));

        expect(sent, isNotNull);
        expect(sent!.map((a) => a.id).toList(), ['b', 'a'],
            reason: '发送顺序必须与拖拽重排后的待发状态一致');
      },
    );

    testWidgets(
      'quick tap on a pending chip still opens the preview and does not '
      'start a drag reorder',
      (tester) async {
        final container = _buildContainer();
        List<Attachment>? sent;
        final previewed = <String>[];
        await tester.pumpWidget(_composer(
          container: container,
          initialDraftAttachments: [
            _docAttachment('a', 'a.txt'),
            _docAttachment('b', 'b.txt'),
          ],
          onSend: (text, atts) => sent = atts,
          onPreviewAttachment: (att) => previewed.add(att.id),
        ));
        await tester.pump();

        // 快速点击（远短于短延迟）→ 打开附件详情，不得触发拖拽
        await tester.tap(find.byKey(const ValueKey('pending_att_a')));
        await tester.pumpAndSettle();
        expect(find.text('a.txt'), findsWidgets);
        final localizations = AppLocalizations.of(
          tester.element(find.byType(ChatComposerWidget)),
        )!;
        await tester.tap(find.text(localizations.mediaPreview));
        await tester.pumpAndSettle();
        expect(previewed, ['a'], reason: '预览按钮必须调用附件预览回调');

        // 顺序未被意外改变
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(sent, isNotNull);
        expect(sent!.map((a) => a.id).toList(), ['a', 'b'],
            reason: '未拖拽时发送顺序保持原待发顺序');
      },
    );

    testWidgets('pending chips shrink out and reflow through the last removal',
        (tester) async {
      final container = _buildContainer();
      await tester.pumpWidget(_composer(
        container: container,
        initialDraftAttachments: [
          _docAttachment('a', 'a.txt'),
          _docAttachment('b', 'b.txt'),
          _docAttachment('c', 'c.txt'),
        ],
        onSend: (text, attachments) {},
      ));
      await tester.pump();

      final a = find.byKey(const ValueKey('pending_att_a'));
      final b = find.byKey(const ValueKey('pending_att_b'));
      final c = find.byKey(const ValueKey('pending_att_c'));
      final cBeforeRemoval = tester.getRect(c);
      await tester.tap(
        find.descendant(of: b, matching: find.byIcon(Icons.close)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 175));
      final cDuringRemoval = tester.getRect(c);
      expect(cDuringRemoval.left, lessThan(cBeforeRemoval.left));
      expect(cDuringRemoval.left, greaterThan(tester.getRect(a).right));
      await tester.pump(const Duration(milliseconds: 200));
      expect(b, findsNothing);
      expect(tester.getRect(c).left, lessThan(cDuringRemoval.left));

      await tester.tap(
        find.descendant(of: a, matching: find.byIcon(Icons.close)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(
        find.descendant(of: c, matching: find.byIcon(Icons.close)),
      );
      await tester.pump();
      expect(c, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 175));
      final exitingChip = find.byKey(
        const ValueKey('pending-attachment-exit-2'),
      );
      expect(exitingChip, findsOneWidget);
      expect(tester.getSize(exitingChip).width, lessThan(80));
      await tester.pump(const Duration(milliseconds: 200));
      expect(c, findsNothing);
    });
  });
}
