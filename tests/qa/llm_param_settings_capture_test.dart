import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/pages/llm_model_config_page.dart';
import 'package:stroom/pages/llm_param_settings_widgets.dart';
import 'package:stroom/pages/provider_settings_panel.dart';
import 'package:stroom/providers/provider_config.dart';

const _captureBoundary = ValueKey('llm-settings-capture');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory captureDir;

  setUpAll(() async {
    final font = File('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc');
    if (font.existsSync()) {
      await (FontLoader('NotoSansCJK')
            ..addFont(
              Future.value(ByteData.sublistView(font.readAsBytesSync())),
            ))
          .load();
    }
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    final iconFont = File(
        '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (iconFont.existsSync()) {
      await (FontLoader('MaterialIcons')
            ..addFont(
              Future.value(ByteData.sublistView(iconFont.readAsBytesSync())),
            ))
          .load();
    }
  });

  setUp(() {
    captureDir = Directory(
      Platform.environment['LLM_SETTINGS_CAPTURE_DIR'] ??
          'build/llm-settings-captures',
    )..createSync(recursive: true);
  });

  Future<void> capture(WidgetTester tester, String name) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureBoundary),
    );
    final image = await boundary.toImage(pixelRatio: 1);
    await tester.runAsync(() async {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${captureDir.path}/$name.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    image.dispose();
  }

  final provider = ProviderConfigItem(
    providerName: '演示供应商',
    host: 'https://example.test',
    key: 'local-fixture',
  );

  Future<void> renderProvider(WidgetTester tester, {bool dark = false}) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _captureBoundary,
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'NotoSansCJK',
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            fontFamily: 'NotoSansCJK',
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.blue,
              brightness: Brightness.dark,
            ),
          ),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showProviderSettingsPanel(
                    context: context,
                    config: provider,
                    providerType: 'llm',
                  ),
                  child: const Text('打开供应商设置'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开供应商设置'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    final strings = AppLocalizations.of(tester.element(find.byType(Dialog)))!;
    await tester.tap(find.text(strings.providerParameterSettingsTab));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> renderModel(WidgetTester tester, {bool dark = false}) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _captureBoundary,
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'NotoSansCJK',
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            fontFamily: 'NotoSansCJK',
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.blue,
              brightness: Brightness.dark,
            ),
          ),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: LlmModelConfigPage(
            provider: provider,
            model: ModelConfig(
              name: '演示模型',
              modelId: 'demo-model',
              typeConfig: {'context': 131072},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  testWidgets('captures provider parameter settings in zh_CN', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    await renderProvider(tester);
    await capture(tester, 'provider-params-zh_CN-430x932-light');
    expect(find.byType(LlmParamSettingRow), findsNWidgets(8));
    expect(find.text('reasoning_effort'), findsWidgets);
    for (final value in ['Low', 'Medium', 'High', 'X-High', 'Max']) {
      expect(find.text(value), findsOneWidget);
    }
  });

  testWidgets('captures narrow dark provider parameter settings', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    await renderProvider(tester, dark: true);
    expect(tester.takeException(), isNull);
    await capture(tester, 'provider-params-zh_CN-320x640-dark');
  });

  testWidgets('captures model parameter settings in zh_CN', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    await renderModel(tester);
    expect(find.byType(LlmParamSettingRow), findsNWidgets(2));
    for (final value in ['Low', 'Medium', 'High', 'X-High', 'Max']) {
      expect(find.text(value), findsOneWidget);
    }
    await capture(tester, 'model-params-zh_CN-430x932-light');
  });

  testWidgets('captures narrow dark model parameter settings', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    await renderModel(tester, dark: true);
    expect(tester.takeException(), isNull);
    await capture(tester, 'model-params-zh_CN-320x640-dark');
  });
}
