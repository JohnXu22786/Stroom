import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/extended_image_editor_page.dart';
import 'package:stroom/pages/image_editor_route.dart';

void main() {
  testWidgets('gallery crop honors cancellation and save as', (tester) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const Scaffold(),
    ));
    final context = tester.element(find.byType(Scaffold));
    for (final saveAs in [false, true]) {
      final result = openImageEditor(
        context,
        action: ImageEditAction.crop,
        imageBytes: bytes,
        fileName: 'source.png',
        showSaveDialog: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      Navigator.pop(
          tester.element(find.byType(ExtendedImageEditorPage)), bytes);
      await tester.pumpAndSettle();
      await tester.tap(find.text(saveAs ? '另存为' : '取消'));
      await tester.pumpAndSettle();
      final saved = await result;
      if (saveAs) {
        expect(saved!.editedBytes, same(bytes));
        expect(saved.isSaveAs, isTrue);
      } else {
        expect(saved, isNull);
      }
    }
  });
}
