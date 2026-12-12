import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/message_block.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

class _PreviewWebViewPlatform extends InAppWebViewPlatform {
  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) =>
      _PreviewWebView(params);
}

class _PreviewWebView extends PlatformInAppWebViewWidget {
  _PreviewWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'HTML and Mermaid preview exit preserves composer and active document',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final oldWebViewPlatform = InAppWebViewPlatform.instance;
    InAppWebViewPlatform.instance = _PreviewWebViewPlatform();
    if (oldWebViewPlatform != null) {
      addTearDown(() => InAppWebViewPlatform.instance = oldWebViewPlatform);
    }
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;

    const htmlFence = '```html-preview\n<h1>Preview</h1>\n```';
    const mermaidFence = '```mermaid\ngraph TD\nA-->B\n```';
    final now = DateTime(2026, 1, 1);
    late void Function(Map<String, dynamic>) sendEvent;
    ValueNotifier<Map<String, dynamic>?>? subscribedCommands;
    final commands = <Map<String, dynamic>>[];

    Widget hostBuilder(
      String _,
      ValueNotifier<Map<String, dynamic>?> nextCommands,
      void Function(Map<String, dynamic>) nextSendEvent,
    ) {
      sendEvent = nextSendEvent;
      if (!identical(subscribedCommands, nextCommands)) {
        subscribedCommands = nextCommands;
        nextCommands.addListener(() {
          final command = nextCommands.value;
          if (command != null) commands.add(Map.of(command));
        });
      }
      return const SizedBox.shrink();
    }

    final messages = [
      for (var i = 0; i < 30; i++)
        ChatMessage(
          id: 'user-$i',
          role: 'user',
          content: 'Question $i with enough text to occupy a message row.',
          createdAt: now.add(Duration(minutes: i)),
        ),
      ChatMessage(
        id: 'assistant-preview',
        role: 'assistant',
        content: '$htmlFence\n\n$mermaidFence',
        createdAt: now.add(const Duration(hours: 1)),
        blocks: const [
          TextBlock(text: htmlFence),
          TextBlock(text: mermaidFence),
        ],
      ),
    ];
    final conversation = Conversation(
      id: 'preview-state',
      title: 'Preview state',
      createdAt: now,
      updatedAt: now,
      messages: messages,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationsProvider.overrideWith((ref) {
            final notifier = ConversationsNotifier(ref);
            notifier.state = [conversation];
            return notifier;
          }),
          activeConversationIdProvider.overrideWith((ref) => 'preview-state'),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(body: ChatPage(messageHostBuilder: hostBuilder)),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    sendEvent({'type': 'ready'});
    await tester.pump();

    final composer = find.byType(TextField);
    await tester.enterText(composer, 'draft stays in chat');
    await tester.pump();
    final snapshot = commands.lastWhere(
      (command) => command['type'] == 'snapshot',
    );

    final originalBounds = tester.getRect(composer);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();
    expect(tester.getRect(composer).bottom, lessThanOrEqualTo(380));
    expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.getRect(composer), originalBounds);

    Future<void> openPreview({
      required String action,
      required int blockIndex,
      required String source,
    }) async {
      sendEvent({
        'type': 'action',
        'session': snapshot['session'],
        'messageId': 'assistant-preview',
        'action': action,
        'blockIndex': blockIndex,
        'sourceStart': 0,
        'sourceEnd': source.length,
      });
      await tester.pump();
      expect(find.byType(Dialog), findsOneWidget);
    }

    Future<void> closeAndCheckChat() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(tester.widget<TextField>(composer).controller!.text,
          'draft stays in chat');
      expect(
          commands.where((c) => c['type'] == 'snapshot').last, same(snapshot));
      expect(tester.takeException(), isNull);
    }

    await openPreview(action: 'html', blockIndex: 0, source: htmlFence);
    expect(find.text('HTML 预览'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭预览'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.widget<TextField>(composer).controller!.text,
        'draft stays in chat');
    expect(commands.where((c) => c['type'] == 'snapshot').last, same(snapshot));

    await openPreview(action: 'mermaid', blockIndex: 1, source: mermaidFence);
    await closeAndCheckChat();
  });
}
