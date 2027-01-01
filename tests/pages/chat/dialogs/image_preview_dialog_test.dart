import 'dart:async';
import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:stroom/pages/chat/dialogs/image_preview_dialog.dart';

/// Create a small valid PNG (1x1 white pixel) for use in widget tests.
Uint8List _createValidPng() {
  final picture = image.fill(
    image.Image(width: 4, height: 4),
    color: image.ColorRgb8(220, 40, 70),
  );
  return Uint8List.fromList(image.encodePng(picture));
}

void main() {
  group('Chat showImagePreviewDialog', () {
    final validPng = _createValidPng();

    testWidgets('direct data starts decoding after inherited metrics exist', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showImagePreviewDialog(
                context: context,
                fileName: 'direct.png',
                data: validPng,
              ),
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 75)),
      );
      await tester.pumpAndSettle();

      expect(find.text('direct.png'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'shows loading indicator then image when using dataLoader '
        '(no blocking disk read before the dialog opens)', (tester) async {
      final pending = Completer<Uint8List?>();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showImagePreviewDialog(
                  context: context,
                  fileName: 'loaded.png',
                  dataLoader: () => pending.future,
                );
              },
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Dialog opens immediately with a loading indicator
      expect(find.text('loaded.png'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Let the loader future complete and the image decode
      pending.complete(validPng);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('loaded.png'), findsOneWidget);
    });

    testWidgets('shows error state when dataLoader returns null', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showImagePreviewDialog(
                  context: context,
                  fileName: 'failed.png',
                  dataLoader: () async => null,
                );
              },
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.broken_image), findsOneWidget);
      expect(find.text('无法加载图片'), findsOneWidget);
    });

    testWidgets('retains the warm source after original decode failure', (
      tester,
    ) async {
      final brokenBytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showImagePreviewDialog(
                context: context,
                fileName: 'broken.png',
                sourceImage: validPng,
                dataLoader: () async => brokenBytes,
              ),
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      final image = tester.widget<Image>(
        find
            .descendant(
              of: find.byType(InteractiveViewer),
              matching: find.byType(Image),
            )
            .first,
      );
      expect((image.image as MemoryImage).bytes, validPng);
    });

    testWidgets('keeps warm raster source and retry for invalid SVG', (
      tester,
    ) async {
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showImagePreviewDialog(
                context: context,
                fileName: 'broken.svg',
                sourceImage: validPng,
                dataLoader: () async {
                  attempts++;
                  return Uint8List.fromList('<svg'.codeUnits);
                },
              ),
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.text('重试'), findsOneWidget);
      final image = tester.widget<Image>(
        find
            .descendant(
              of: find.byType(InteractiveViewer),
              matching: find.byType(Image),
            )
            .first,
      );
      expect((image.image as MemoryImage).bytes, validPng);
      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(attempts, 2);
    });

    testWidgets('keeps the source preview visible while loading and retries', (
      tester,
    ) async {
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showImagePreviewDialog(
                  context: context,
                  fileName: 'retry.png',
                  sourceImage: validPng,
                  dataLoader: () async {
                    attempts++;
                    return attempts == 1 ? null : validPng;
                  },
                );
              },
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(Icons.broken_image), findsNothing);
      expect(find.byType(InteractiveViewer), findsOneWidget);

      await tester.pump();
      expect(find.byIcon(Icons.broken_image), findsNothing);
      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(attempts, 2);
      expect(find.byIcon(Icons.broken_image), findsNothing);
    });

    testWidgets('shows the hero thumbnail before delayed original data', (
      tester,
    ) async {
      final original = Completer<Uint8List?>();
      const tag = ValueKey('delayed-image');
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: Hero(
                  tag: tag,
                  child: Material(
                    child: InkWell(
                      onTap: () => showImagePreviewDialog(
                        context: context,
                        fileName: 'delayed.png',
                        sourceImage: validPng,
                        sourceHeroTag: tag,
                        dataLoader: () => original.future,
                      ),
                      child: Image.memory(validPng, width: 72, height: 72),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(Image));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('delayed.png'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      expect(
        find.byKey(const ValueKey<(bool, bool)>((false, false))),
        findsOneWidget,
      );
      expect(original.isCompleted, isFalse);

      original.complete(_createValidPng());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('delayed.png'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('重试'), findsNothing);

      await tester.tap(find.byType(InteractiveViewer));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byType(InteractiveViewer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(InteractiveViewer), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(Scaffold), findsOneWidget);
    });

    testWidgets(
        'synchronously-throwing dataLoader degrades to error state '
        'instead of crashing the dialog', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showImagePreviewDialog(
                  context: context,
                  fileName: 'throw.png',
                  dataLoader: () => throw Exception('loader boom'),
                );
              },
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.broken_image), findsOneWidget);
      expect(find.text('无法加载图片'), findsOneWidget);
    });

    testWidgets('rejected dataLoader future degrades to error state', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showImagePreviewDialog(
                  context: context,
                  fileName: 'reject.png',
                  dataLoader: () => Future.error(Exception('read failed')),
                );
              },
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.broken_image), findsOneWidget);
      expect(find.text('无法加载图片'), findsOneWidget);
    });

    testWidgets('shows error state for empty data', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showImagePreviewDialog(
                  context: context,
                  fileName: 'empty.png',
                  data: Uint8List(0),
                );
              },
              child: const Text('Open Preview'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.broken_image), findsOneWidget);
      expect(find.text('无法加载图片'), findsOneWidget);
    });
  });
}
