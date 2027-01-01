import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stroom/pages/chat/message_view/dsh_message_view.dart';
import 'package:stroom/pages/chat/message_view/message_web_host.dart';
import 'tool_acceptance.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native message document renders and applies message patches',
    (tester) async {
      if (defaultTargetPlatform == TargetPlatform.macOS) {
        final probeEvents = <Map<String, dynamic>>[];
        final probeCommands = ValueNotifier<Map<String, dynamic>?>(null);
        debugPrint('DSH native smoke: macOS minimal document probe mounting');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MessageWebHost(
                html: '''<!doctype html>
<script>
window.StroomMessageView = {};
let bridgeAnnounced = false;
function announceBridgeReady() {
  if (bridgeAnnounced) return true;
  const bridge = window.flutter_inappwebview;
  if (!bridge || typeof bridge.callHandler !== "function") return false;
  bridgeAnnounced = true;
  bridge.callHandler("StroomMessageView", { type: "ready" });
  bridge.callHandler("StroomMessageView", {
    type: "probeBridge",
    marker: "macos-local-document"
  });
  return true;
}
window.addEventListener("flutterInAppWebViewPlatformReady", announceBridgeReady);
const probeTimer = setInterval(() => {
  if (announceBridgeReady()) clearInterval(probeTimer);
}, 25);
</script>''',
                commands: probeCommands,
                onEvent: probeEvents.add,
              ),
            ),
          ),
        );
        bool bridgeReady() =>
            probeEvents.any((e) => e['type'] == 'ready') &&
            probeEvents.any(
              (e) =>
                  e['type'] == 'probeBridge' &&
                  e['marker'] == 'macos-local-document',
            );
        for (var i = 0; i < 300 && !bridgeReady(); i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (!bridgeReady()) {
          InAppWebViewController? blankController;
          final blankEvents = <String>[];
          debugPrint(
            'DSH native smoke: local document stalled; testing about:blank on a fresh WKWebView',
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: InAppWebView(
                  initialUrlRequest: URLRequest(
                    url: WebUri('about:blank'),
                  ),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    useShouldOverrideUrlLoading: true,
                  ),
                  onWebViewCreated: (controller) {
                    blankController = controller;
                  },
                  onLoadStart: (controller, url) {
                    blankEvents.add('start:$url');
                  },
                  onLoadStop: (controller, url) {
                    blankEvents.add('stop:$url');
                  },
                  shouldOverrideUrlLoading: (controller, action) async =>
                      NavigationActionPolicy.ALLOW,
                ),
              ),
            ),
          );
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          debugPrint(
            'DSH native smoke: about:blank url=${await blankController?.getUrl()} progress=${await blankController?.getProgress()} events=$blankEvents',
          );
          await blankController?.loadUrl(
            urlRequest: URLRequest(url: WebUri('about:blank')),
          );
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          debugPrint(
            'DSH native smoke: explicit about:blank load url=${await blankController?.getUrl()} progress=${await blankController?.getProgress()} events=$blankEvents',
          );
        }
        expect(
          probeEvents.any((e) => e['type'] == 'ready'),
          isTrue,
          reason:
              'A minimal local document must load before testing the DSH bundle',
        );
        expect(
          probeEvents.any(
            (e) =>
                e['type'] == 'probeBridge' &&
                e['marker'] == 'macos-local-document',
          ),
          isTrue,
          reason: 'The macOS document must call through the JavaScript bridge',
        );
        debugPrint('DSH native smoke: macOS minimal document probe passed');
        await tester.pumpWidget(const SizedBox());
        probeCommands.dispose();
      }

      if (defaultTargetPlatform == TargetPlatform.android) {
        final bridgeEvents = <dynamic>[];
        dynamic recordBridgeEvent(JavaScriptHandlerFunctionData data) =>
            bridgeEvents.add(data.args.single);
        debugPrint('DSH native smoke: Android minimal WebView bridge probe');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InAppWebView(
                initialData: InAppWebViewInitialData(
                  data: '<!doctype html><html><body>bridge probe</body></html>',
                  baseUrl: WebUri(
                    'file:///assets/vendor/dsh_message_view/index.html',
                  ),
                ),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  javaScriptHandlersForMainFrameOnly: true,
                ),
                onWebViewCreated: (controller) {
                  controller.addJavaScriptHandler(
                    handlerName: 'StroomMessageView',
                    callback: recordBridgeEvent,
                  );
                },
                onLoadStop: (controller, url) async {
                  await controller.evaluateJavascript(
                    source: '''window.flutter_inappwebview.callHandler(
                  "StroomMessageView", {type: "probeBridge"}
                )''',
                  );
                },
              ),
            ),
          ),
        );
        for (var i = 0; i < 300 && bridgeEvents.isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          bridgeEvents,
          isNotEmpty,
          reason:
              'Android WebView must load a minimal document and call its bridge',
        );
        debugPrint('DSH native smoke: Android minimal bridge probe passed');
        await tester.pumpWidget(const SizedBox());
      }

      final key = GlobalKey<DshMessageViewState>();
      final events = <Map<String, dynamic>>[];

      Widget render(
        String text, {
        String conversationId = 'native-smoke',
        String messageId = 'assistant-1',
      }) =>
          MaterialApp(
            home: Scaffold(
              body: DshMessageView(
                key: key,
                conversationId: conversationId,
                messages: [
                  {
                    'id': messageId,
                    'role': 'assistant',
                    'blocks': [
                      {'type': 'text', 'text': text},
                    ],
                    'actions': <String>[],
                  },
                ],
                theme: const {'dark': false, 'fontSize': 16},
                hasOlder: false,
                onEvent: events.add,
              ),
            ),
          );

      Future<void> waitFor(bool Function() ready, String reason) async {
        for (var i = 0; i < 300 && !ready(); i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(ready(), isTrue, reason: reason);
      }

      Future<List<dynamic>> search(
        String query, {
        String? messageId,
        int? occurrence,
        bool requireCurrentMatchVisible = false,
      }) async {
        events.clear();
        key.currentState!.send({
          'type': 'search',
          'query': query,
          if (messageId != null) 'messageId': messageId,
          if (occurrence != null) 'occurrence': occurrence,
        });
        await waitFor(
          () => events.any(
            (e) => e['type'] == 'searchResults' && e['query'] == query,
          ),
          'The native document must return search results for $query',
        );
        final result = events.lastWhere(
          (e) => e['type'] == 'searchResults' && e['query'] == query,
        );
        if (requireCurrentMatchVisible) {
          expect(
            result['currentMatchVisible'],
            isTrue,
            reason:
                'The current search match must be visible in the transcript',
          );
        }
        return result['matches'] as List<dynamic>;
      }

      debugPrint('DSH native smoke: mounting DSH document');
      final longResponse = '''# Native smoke

Top of long response: scroll-target-top.

${List.generate(80, (index) => 'Paragraph ${index + 1}: long response scrolling keeps the rendered message available while the conversation moves away from and back to this answer.').join('\n\n')}

Bottom of long response: scroll-target-bottom.

''';
      const richMessage = '''# Native smoke

This **formatted paragraph** has a [link](https://example.com).

| Column | Value |
| --- | --- |
| status | ready |

```dart
final nativeValue = 1;
```''';
      await tester.pumpWidget(render(richMessage));
      debugPrint(
        'DSH native smoke: DSH document mounted; waiting for ready bridge',
      );
      await waitFor(
        () => events.any((e) => e['type'] == 'ready'),
        'The bundled document must initialize its real WebView bridge',
      );
      debugPrint('DSH native smoke: document ready');
      final matches = await search('formatted paragraph');
      expect(matches, hasLength(1));
      expect(matches.single['messageId'], 'assistant-1');
      expect(await search('status'), hasLength(1));
      debugPrint('DSH native smoke: rich Markdown search passed');

      await tester.pumpWidget(
        render(
          richMessage.replaceFirst(
            'formatted paragraph',
            'patched paragraph',
          ),
        ),
      );
      await tester.pump();
      final commands =
          tester.widget<MessageWebHost>(find.byType(MessageWebHost)).commands;
      final oldPatch = commands.value!;
      expect(oldPatch['type'], 'patch');
      final patched = await search('patched paragraph');
      expect(patched, hasLength(1));
      expect(patched.single['messageId'], 'assistant-1');
      expect(await search('formatted paragraph'), isEmpty);

      await tester.pumpWidget(
        render(
          '**updated smoke**',
          conversationId: 'native-smoke-next',
          messageId: 'assistant-2',
        ),
      );
      await tester.pump();
      final updated = await search('updated smoke');
      expect(updated, hasLength(1));
      expect(updated.single['messageId'], 'assistant-2');
      // Replay the actual previous session's patch at the host boundary.
      // DshMessageView.send would overwrite its session with the active one.
      expect(commands.value!['session'], isNot(oldPatch['session']));
      commands.value = oldPatch;
      await tester.pump();
      expect(await search('patched paragraph'), isEmpty);
      expect(
          (await search('updated smoke')).single['messageId'], 'assistant-2');
      expect(await search('status'), isEmpty);
      expect(await search('formatted paragraph'), isEmpty);
      debugPrint('DSH native smoke: conversation snapshot replacement passed');

      await tester.pumpWidget(render(longResponse));
      await tester.pump();
      expect(
        (await search(
          'scroll-target-bottom',
          messageId: 'assistant-1',
          occurrence: 0,
          requireCurrentMatchVisible: true,
        ))
            .single['messageId'],
        'assistant-1',
      );
      expect(
        (await search(
          'scroll-target-top',
          messageId: 'assistant-1',
          occurrence: 0,
          requireCurrentMatchVisible: true,
        ))
            .single['messageId'],
        'assistant-1',
      );
      debugPrint(
        'DSH native smoke: long-response top/bottom navigation passed',
      );
      expect(tester.takeException(), isNull);
      debugPrint('DSH native smoke: disposing document');
      await tester.pumpWidget(const SizedBox());
      debugPrint('DSH native smoke: document disposed');
      await verifyTools();
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
