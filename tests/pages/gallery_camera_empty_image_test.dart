import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/gallery_page.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/image_manifest.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    ImageManifest.invalidateCache();
  });

  testWidgets('empty camera image is not saved or reported as success', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: GalleryPage(
            testCameraPicker: () async =>
                XFile.fromData(Uint8List(0), name: 'empty.jpg'),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Take photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(await ImageManifest.loadRecords(), isEmpty);
    expect(
      await ImageManifest.readFile('d41d8cd98f00b204e9800998ecf8427e.jpg'),
      isNull,
    );
    expect(
      await ImageManifest.readFile(
        'd41d8cd98f00b204e9800998ecf8427e_thumb_v2.png',
      ),
      isNull,
    );
    expect(find.text('Photo saved'), findsNothing);
    expect(
      find.text(
        'Could not take a photo: The operation could not be completed. Please try again.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('FormatException'), findsNothing);

    final surface = find.byKey(const ValueKey('island-feedback-surface'));
    expect(surface, findsOneWidget);
    final indicator = tester
        .widgetList<CustomPaint>(
          find.descendant(of: surface, matching: find.byType(CustomPaint)),
        )
        .firstWhere((paint) => paint.painter != null);
    final canvas = _RecordingCanvas();
    indicator.painter!.paint(canvas, const Size.square(22));
    expect(canvas.colors, hasLength(1));
    expect(
      canvas.colors.single.toARGB32(),
      Theme.of(tester.element(surface)).colorScheme.error.toARGB32(),
    );
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('camera save shows its localized confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: GalleryPage(
            testCameraPicker: () async => XFile.fromData(
              Uint8List.fromList([1, 2, 3]),
              name: 'camera.png',
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Take photo'));
    await _pumpUntil(
      tester,
      () async => find
          .byKey(const ValueKey('island-feedback-surface'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text('Photo saved'), findsOneWidget);
    expect(await ImageManifest.loadRecords(), hasLength(1));
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('rapid camera saves count photos separately from imports', (
    tester,
  ) async {
    var cameraSave = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: GalleryPage(
            testCameraPicker: () async {
              cameraSave++;
              return XFile.fromData(
                Uint8List.fromList([cameraSave, 2, 3]),
                name: 'camera-$cameraSave.png',
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Take photo'));
    await _pumpUntil(
      tester,
      () async => find.text('Photo saved').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Take photo'));
    await _pumpUntil(
      tester,
      () async => find.text('Photo saved ×2').evaluate().isNotEmpty,
    );

    expect(await ImageManifest.loadRecords(), hasLength(2));
    expect(find.text('Photo saved ×2'), findsOneWidget);
    expect(find.textContaining('Imported'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
    'rapid gallery imports aggregate their localized count',
    (tester) async {
      var importBatch = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: GalleryPage(
              testGalleryPicker: () async {
                importBatch++;
                return [
                  XFile.fromData(
                    Uint8List.fromList([importBatch, 5, 6]),
                    name: 'image-$importBatch.png',
                  ),
                ];
              },
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Import'));
      await _pumpUntil(
        tester,
        () async => find
            .byKey(const ValueKey('island-feedback-surface'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.text('Imported 1 image'), findsOneWidget);

      await tester.tap(find.text('Import'));
      await _pumpUntil(
        tester,
        () async => find.text('Imported 2 images').evaluate().isNotEmpty,
      );
      expect(importBatch, 2);
      expect(await ImageManifest.loadRecords(), hasLength(2));
      expect(find.byType(SnackBar), findsNothing);
    },
  );
}

Future<void> _pumpUntil(
  WidgetTester tester,
  Future<bool> Function() condition,
) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (await condition()) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump();
  if (await condition()) return;
  final visibleText = tester
      .widgetList<Text>(find.byType(Text))
      .map((widget) => widget.data)
      .whereType<String>()
      .toList();
  fail(
    'Condition did not become true after 10 seconds. Visible text: $visibleText; '
    'island surfaces: ${find.byKey(const ValueKey("island-feedback-surface")).evaluate().length}',
  );
}

class _RecordingCanvas implements Canvas {
  final colors = <Color>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #drawArc) {
      for (final argument in invocation.positionalArguments) {
        if (argument is Paint) colors.add(argument.color);
      }
    }
    return null;
  }
}
