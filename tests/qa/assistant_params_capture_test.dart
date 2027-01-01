import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/assistant_selection_page.dart';
import 'package:stroom/providers/assistant_provider.dart';

const captureBoundary = ValueKey('assistant-params-capture');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    final cjkFont = File(
      '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
    );
    if (cjkFont.existsSync()) {
      await (FontLoader('NotoSansCJK')
            ..addFont(
              Future.value(ByteData.sublistView(cjkFont.readAsBytesSync())),
            ))
          .load();
    }
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot != null) {
      final icons = File(
        '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      );
      if (icons.existsSync()) {
        await (FontLoader('MaterialIcons')
              ..addFont(
                Future.value(ByteData.sublistView(icons.readAsBytesSync())),
              ))
            .load();
      }
    }
  });

  Future<void> capture(WidgetTester tester, String name) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(captureBoundary),
    );
    final image = await boundary.toImage(pixelRatio: 1);
    await tester.runAsync(() async {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(
        'build/assistant-params-captures',
      )..createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    image.dispose();
  }

  for (final dark in [false, true]) {
    testWidgets(
      'assistant parameter dialog screenshot ${dark ? 'dark' : 'light'}',
      (tester) async {
        tester.view.physicalSize = const Size(380, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final assistant = Assistant(name: '参数助手', prompt: 'P1', emoji: '🤖');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              assistantProvider.overrideWith((ref) {
                final notifier = AssistantsNotifier();
                notifier.createAssistant(
                  name: assistant.name,
                  prompt: assistant.prompt,
                  emoji: assistant.emoji,
                  settings: assistant.settings,
                );
                return notifier;
              }),
            ],
            child: RepaintBoundary(
              key: captureBoundary,
              child: MaterialApp(
                locale: const Locale('zh', 'CN'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                debugShowCheckedModeBanner: false,
                theme: ThemeData(
                  useMaterial3: true,
                  fontFamily: 'NotoSansCJK',
                  colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
                ),
                darkTheme: ThemeData(
                  useMaterial3: true,
                  fontFamily: 'NotoSansCJK',
                  brightness: Brightness.dark,
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: Colors.blue,
                    brightness: Brightness.dark,
                  ),
                ),
                themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: child!,
                ),
                home: const AssistantSelectionPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('参数设置'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await capture(
          tester,
          'assistant-params-zh_CN-380x820-scale1_5-${dark ? 'dark' : 'light'}',
        );
        await tester.tap(find.text('推理力度'));
        await tester.pumpAndSettle();
        expect(find.text('X-High'), findsOneWidget);
        expect(find.text('Max'), findsOneWidget);
        expect(find.byIcon(Icons.remove_circle), findsNothing);
        await Scrollable.ensureVisible(tester.element(find.text('Low')),
            alignment: 0.12);
        await tester.pumpAndSettle();
        await capture(tester,
            'assistant-effort-zh_CN-380x820-scale1_5-${dark ? 'dark' : 'light'}');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
