import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/asr_page.dart';
import 'package:stroom/pages/catcatch_page.dart';
import 'package:stroom/pages/ocr_page.dart';

Widget _app(
  Widget home, {
  TextScaler textScaler = TextScaler.noScaling,
  Brightness brightness = Brightness.light,
}) =>
    ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        theme: ThemeData(brightness: brightness),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: home,
      ),
    );

void _useNarrowLargeTextViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 560);
  tester.view.devicePixelRatio = 1;
}

void _expectAtViewportBottom(WidgetTester tester, Key key) {
  final box = tester.renderObject<RenderBox>(find.byKey(key));
  final bottom = box.localToGlobal(Offset.zero).dy + box.size.height;
  final viewportHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  expect(bottom, closeTo(viewportHeight, 1));
}

void main() {
  testWidgets('OCR bar stays at the viewport bottom with and without images', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final png = Uint8List.fromList(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lXcAAAAASUVORK5CYII=',
      ),
    );

    await tester.pumpWidget(_app(const OcrPage()));
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('ocr_bottom_bar'));

    _useNarrowLargeTextViewport(tester);
    await tester.pumpWidget(
      _app(
        const OcrPage(),
        textScaler: TextScaler.linear(2),
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('ocr_bottom_bar'));

    await tester.pumpWidget(
      _app(
        OcrPage(
          testImages: [SelectedImage(bytes: png, format: 'png')],
        ),
        textScaler: TextScaler.linear(2),
      ),
    );
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('ocr_bottom_bar'));
  });

  testWidgets('ASR bar stays at the viewport bottom with and without audio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(const AsrPage()));
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('asr_bottom_bar'));

    _useNarrowLargeTextViewport(tester);
    await tester.pumpWidget(
      _app(
        const AsrPage(),
        textScaler: TextScaler.linear(2),
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('asr_bottom_bar'));

    await tester.pumpWidget(
      _app(
        const AsrPage(
          retryData: {
            'audios': [
              {'url': 'https://example.test/audio.wav'},
            ],
          },
        ),
        textScaler: TextScaler.linear(2),
      ),
    );
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('asr_bottom_bar'));
  });

  testWidgets('Web Download bar stays pinned in empty and populated states', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(const CatCatchPage()));
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('catcatch_bottom_bar'));

    await tester.tap(find.byKey(const Key('catcatch_add_task')));
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('catcatch_bottom_bar'));

    _useNarrowLargeTextViewport(tester);
    await tester.pumpWidget(
      _app(
        const CatCatchPage(),
        textScaler: TextScaler.linear(2),
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('catcatch_bottom_bar'));

    await tester.tap(find.byKey(const Key('catcatch_add_task')));
    await tester.pumpAndSettle();
    _expectAtViewportBottom(tester, const Key('catcatch_bottom_bar'));
  });
}
