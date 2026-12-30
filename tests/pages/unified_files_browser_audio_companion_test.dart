import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/audio_player_page.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/file_manifest.dart';

import '../support/directory_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDirectories(widgets: true);

  late bool previousUnified;
  setUp(() => previousUnified = DirectoryMode.unified);
  setUp(() => DirectoryMode.unified = true);
  tearDown(() => DirectoryMode.unified = previousUnified);

  Future<AudioRecord> seedCompanion() => FileManifest.library.save(
        '',
        'voice',
        'wav',
        Uint8List.fromList([1, 2, 3]),
        sourceText: Uint8List.fromList(utf8.encode('spoken source text')),
      );

  Future<void> pumpBrowser(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UnifiedFilesBrowserPage(isVisible: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('compact All row double tap opens the companion source editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final audio = await seedCompanion();
    await pumpBrowser(tester);

    await tester.tap(find.text(audio.textStoragePath));
    await tester.tap(find.text(audio.textStoragePath));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final page = tester.widget<AudioPlayerPage>(find.byType(AudioPlayerPage));
    expect(page.filePath, audio.id);
    expect(page.sourceTextPath, audio.textStoragePath);
  });

  testWidgets('wide preview Open opens the companion source editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final audio = await seedCompanion();
    await pumpBrowser(tester);

    await tester.tap(find.text(audio.textStoragePath));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final page = tester.widget<AudioPlayerPage>(find.byType(AudioPlayerPage));
    expect(page.filePath, audio.id);
    expect(page.sourceTextPath, audio.textStoragePath);
  });
}
