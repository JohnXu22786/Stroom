import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app asset manifest excludes the Mermaid library', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();
    expect(assets, isNot(contains('assets/vendor/mermaid.min.js')));
    expect(assets, isNot(contains('assets/vendor/mermaid.min.js.gz')));
    expect(assets, contains('assets/vendor/mermaid_render.html'));
    expect(assets, contains('assets/vendor/mermaid/EMBEDDED-NOTICES.txt'));
  });

  testWidgets('remote rendering does not wait for a bundled asset', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var mermaidAssetReads = 0;
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = utf8.decode(
        message!.buffer.asUint8List(
          message.offsetInBytes,
          message.lengthInBytes,
        ),
      );
      if (key.contains('mermaid.min.js')) mermaidAssetReads++;
      return null;
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    final previousPlatform = InAppWebViewPlatform.instance;
    final platform = _DelayedAssetWebViewPlatform();
    InAppWebViewPlatform.instance = platform;
    addTearDown(() {
      InAppWebViewPlatform.instance =
          previousPlatform ?? _DelayedAssetWebViewPlatform();
    });
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: MermaidRenderWidget(mermaidCode: 'graph TD\nA-->B'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(platform.webView, isNotNull);
    expect(mermaidAssetReads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _DelayedAssetWebViewPlatform extends InAppWebViewPlatform {
  _DelayedAssetWebView? webView;

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) =>
      webView = _DelayedAssetWebView(params);
}

class _DelayedAssetWebView extends PlatformInAppWebViewWidget {
  _DelayedAssetWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}
