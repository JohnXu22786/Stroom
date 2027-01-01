import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;

import 'package:flutter/material.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:stroom/application.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/extended_image_editor_page.dart';
import 'package:stroom/pages/image_editor_page.dart';
import 'package:stroom/pages/image_editor_route.dart';

void main() {
  testWidgets('Pro export keeps pending image and action accessible', (
    tester,
  ) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final saving = ValueNotifier(false);
    addTearDown(saving.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: Application.localizationsDelegates,
        home: Scaffold(
          body: Column(
            children: [
              ValueListenableBuilder(
                valueListenable: saving,
                builder: (context, pending, child) => ImageSaveProgress(
                  saving: pending,
                  child: const SizedBox.square(dimension: 72),
                ),
              ),
              TextButton(onPressed: () {}, child: const Text('continue')),
            ],
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    final result = openImageEditor(
      context,
      onSaving: () => saving.value = true,
      action: ImageEditAction.edit,
      imageBytes: bytes,
      fileName: 'photo.png',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final render = Completer<Uint8List>();
    await tester
        .widget<ImageEditorPage>(find.byType(ImageEditorPage))
        .onExport!(() => render.future);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(find.semantics.byLabel('continue'), findsOne);
    expect(
      find.semantics.byLabel(
        AppLocalizations.of(context)!.imageEditorDoneLoading,
      ),
      findsOne,
    );
    render.complete(bytes);
    await result;
    await tester.pump();
  });

  testWidgets(
    'camera Pro export starts attachment motion while render remains live',
    (tester) async {
      tester.view.physicalSize = const Size(390, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
        '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      var saving = false;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: Application.localizationsDelegates,
          home: const Scaffold(body: Text('composer')),
        ),
      );
      final context = tester.element(find.byType(Scaffold));
      final result = openImageEditor(
        context,
        action: ImageEditAction.edit,
        imageBytes: bytes,
        fileName: 'camera.png',
        cameraSourceRect: const Rect.fromLTWH(100, 300, 240, 320),
        cameraImageSize: const Size(3, 4),
        cameraTransitionDuration: const Duration(milliseconds: 420),
        onSaving: () => saving = true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      final transitionImage = find.byKey(
        const ValueKey('camera-transition-image'),
      );
      expect(transitionImage, findsOneWidget);
      expect(
        tester.getRect(transitionImage),
        const Rect.fromLTWH(0, 160, 390, 520),
      );
      final editor = tester.state<ProImageEditorState>(
        find.byType(ProImageEditor),
      );
      final render = Completer<Uint8List>();
      await tester
          .widget<ImageEditorPage>(find.byType(ImageEditorPage))
          .onExport!(() => render.future);
      await tester.pump();

      expect(saving, isTrue);
      expect(
        editor.mounted,
        isTrue,
        reason: 'Pro must remain alive until the live render completes',
      );
      expect(
        find.text('composer'),
        findsOneWidget,
        reason:
            'the underlying composer remains available for the pending chip',
      );

      render.complete(bytes);
      expect((await result)?.editedBytes, isNotEmpty);
      await tester.pump();
      expect(editor.mounted, isFalse);
    },
  );

  testWidgets('camera editor cancellation waits for its reverse transition', (
    tester,
  ) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: Application.localizationsDelegates,
        home: const Scaffold(body: Text('camera')),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    var returned = false;
    final result = openImageEditor(
      context,
      action: ImageEditAction.edit,
      imageBytes: bytes,
      fileName: 'camera.png',
      cameraSourceRect: const Rect.fromLTWH(100, 300, 240, 320),
      cameraImageSize: const Size(3, 4),
      cameraTransitionDuration: const Duration(milliseconds: 420),
    ).whenComplete(() => returned = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    final editorContext = tester.element(find.byType(ImageEditorPage));
    Navigator.of(editorContext).pop();
    await tester.pump();
    expect(returned, isFalse);
    await tester.pump(const Duration(milliseconds: 210));
    expect(returned, isFalse);
    await tester.pumpAndSettle();
    await result;
    expect(returned, isTrue);
  });

  testWidgets('camera editor uses the root navigator from nested chat routes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    late BuildContext nestedContext;
    var navigationTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: Application.localizationsDelegates,
        home: Scaffold(
          bottomNavigationBar: SizedBox(
            height: 64,
            child: TextButton(
              onPressed: () => navigationTapped = true,
              child: const Text('home navigation'),
            ),
          ),
          body: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) {
                nestedContext = context;
                return const Scaffold(body: Text('nested chat'));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final result = openImageEditor(
      nestedContext,
      action: ImageEditAction.edit,
      imageBytes: bytes,
      fileName: 'camera.png',
      cameraSourceRect: const Rect.fromLTWH(100, 300, 240, 320),
      cameraImageSize: const Size(3, 4),
      cameraTransitionDuration: const Duration(milliseconds: 420),
      useRootNavigator: true,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));

    expect(find.byType(ImageEditorPage), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('camera-transition-image'))),
      const Rect.fromLTWH(0, 160, 390, 520),
    );
    expect(Navigator.of(nestedContext).canPop(), isFalse);
    expect(Navigator.of(nestedContext, rootNavigator: true).canPop(), isTrue);
    await tester.tap(find.text('home navigation'), warnIfMissed: false);
    expect(navigationTapped, isFalse);
    Navigator.of(tester.element(find.byType(ImageEditorPage))).pop();
    await tester.pumpAndSettle();
    await result;
  });

  for (final gallery in [false, true]) {
    testWidgets(
      'Pro returns control before a fresh history export completes (gallery $gallery)',
      (tester) async {
        final bytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
          '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
        var taps = 0;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: Application.localizationsDelegates,
            home: Scaffold(
              body: TextButton(
                onPressed: () => taps++,
                child: const Text('continue'),
              ),
            ),
          ),
        );
        final context = tester.element(find.byType(Scaffold));
        final result = openImageEditor(
          context,
          showSaveDialog: gallery,
          action: ImageEditAction.edit,
          imageBytes: bytes,
          fileName: 'photo.png',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        Future<void> waitUntil(bool Function() ready) async {
          for (var i = 0; i < 150 && !ready(); i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump(const Duration(milliseconds: 30));
          }
          expect(ready(), isTrue);
        }

        await waitUntil(() => find.byIcon(Icons.save).evaluate().isNotEmpty);
        final editor = tester.state<ProImageEditorState>(
          find.byType(ProImageEditor),
        );
        editor.addHistory(blur: 1);
        await tester.pump();
        await tester.tap(find.byIcon(Icons.save));
        await tester.pump();
        if (gallery) {
          await tester.pump(const Duration(milliseconds: 400));
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          expect(editor.canUndo, isTrue, reason: 'dialog must freeze the edit');
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          expect(editor.canUndo, isFalse, reason: 'cancel restores shortcuts');
          editor.addHistory(blur: 1);
          await tester.pump();
          await tester.tap(find.byIcon(Icons.save));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text('Overwrite'));
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 32));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(
          editor.canUndo,
          isTrue,
          reason: 'the hidden editor must ignore undo',
        );
        await tester.tap(find.text('continue'));
        expect(taps, 1);
        expect(editor.mounted, isTrue);
        await waitUntil(() => !editor.mounted);
        expect((await result)!.editedBytes, isNotEmpty);
      },
    );
  }
  testWidgets('quick editor supports edge swipe cancellation', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          platform: TargetPlatform.android,
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: CupertinoPageTransitionsBuilder(),
            },
          ),
        ),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: Application.localizationsDelegates,
        home: const Scaffold(),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    final result = openImageEditor(
      context,
      action: ImageEditAction.crop,
      imageBytes: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
        '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
      fileName: 'source.png',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    final route = ModalRoute.of(
      tester.element(find.byType(ExtendedImageEditorPage)),
    )!;
    expect(route.popGestureEnabled, isTrue);
    await tester.pump();
    await tester.flingFrom(const Offset(2, 240), const Offset(650, 0), 1200);
    expect(route.popGestureInProgress, isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(ExtendedImageEditorPage), findsNothing);
    expect(await result, isNull);
  });

  testWidgets('gallery crop honors cancellation and save as', (tester) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: Application.localizationsDelegates,
        home: const Scaffold(),
      ),
    );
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
      if (!saveAs) {
        for (
          var i = 0;
          i < 100 && find.byType(ExtendedImageEditor).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.tap(find.byIcon(Icons.save));
        await tester.pumpAndSettle();
        tester.element(find.byType(ExtendedImageEditorPage)).markNeedsBuild();
        await tester.pump();
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.byType(ExtendedImageEditorPage), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close))
              .onPressed,
          isNotNull,
        );
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(await result, isNull);
        continue;
      }
      var rendered = false;
      final editor = tester.widget<ExtendedImageEditorPage>(
        find.byType(ExtendedImageEditorPage),
      );
      final save = editor.onExport!(() async {
        rendered = true;
        return bytes;
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('另存为'));
      await tester.pumpAndSettle();
      await save;
      expect(rendered, isTrue);
      final saved = await result;
      expect(saved!.editedBytes, same(bytes));
      expect(saved.isSaveAs, isTrue);
    }
  });
}
