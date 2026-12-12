
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('remote rendering does not wait for a bundled asset', (tester) async {
    final previousPlatform = InAppWebViewPlatform.instance;
    final platform = _DelayedAssetWebViewPlatform();
    InAppWebViewPlatform.instance = platform;
    addTearDown(() {
      InAppWebViewPlatform.instance = previousPlatform ?? _DelayedAssetWebViewPlatform();
    });
    await tester.pumpWidget(const MaterialApp(
      locale: Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: MermaidRenderWidget(mermaidCode: 'graph TD\nA-->B')),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(platform.webView, isNotNull);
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
