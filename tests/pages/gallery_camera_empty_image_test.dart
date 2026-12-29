import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/gallery_page.dart';
import 'package:stroom/pages/video_gallery_page.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/widgets/file_manager_view.dart';
import '../support/directory_fixtures.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:stroom/utils/image_manifest.dart';

class _VideoStore extends Fake implements DirectoryStore {
  int writes = 0;
  int scans = 0;
  @override
  Future<List<DirectoryEntry>> list(
          [String folder = '', int? matchingSize]) async =>
      [];
  @override
  Future<DirectoryFileStat> stat(String path) async =>
      (size: 1, modified: DateTime.now());
  @override
  Future<Map<String, DirectoryFileStat>> scanFiles() async {
    if (++scans == 2) throw Exception('scan failed');
    return {};
  }

  @override
  Future<DirectorySnapshot> scanSnapshot() async => (
        files: const <String, DirectoryFileStat>{},
        folders: const <String>{},
      );

  @override
  Future<String> write(String path, Uint8List bytes,
      {bool replace = false, bool exact = false}) async {
    writes++;
    return path;
  }
}

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  testWidgets('committed video offers scan retry without recording again',
      (tester) async {
    final store = _VideoStore();
    DirectoryMode.enabled = true;
    DirectoryMode.open = (_) => store;
    addTearDown(() {
      DirectoryMode.enabled = false;
      DirectoryMode.open = null;
    });
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      locale: const Locale('en', 'US'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: VideoGalleryPage(
          testCameraPicker: () async =>
              XFile.fromData(Uint8List(1), name: 'clip.mp4', path: 'clip.mp4')),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(store.writes, 1);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(store.scans, 3);
    expect(store.writes, 1);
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
    expect(find.textContaining('Could not take a photo'), findsOneWidget);
  });

  testWidgets('gallery rename callback can undo without reopening the dialog',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const GalleryPage())));
    await tester.pump();
    await tester.runAsync(() async {
      await ImageManifest.library.save('', 'a', 'jpg', Uint8List(1));
    });
    final manager = tester.widget<FileManagerView<ImageRecord>>(
        find.byType(FileManagerView<ImageRecord>));
    await tester.runAsync(() async {
      await manager.onRefresh();
      await manager.onRenameFile('a.jpg', 'b');
      await manager.onRenameFile('b.jpg', 'a');
      expect((await ImageManifest.loadRecords()).single.id, 'a.jpg');
      for (final path in ['A', ' A', 'A/trip', 'trip']) {
        await ImageManifest.library.createFolder(path);
      }
      await ImageManifest.library.save(
        'trip',
        'inside',
        'jpg',
        Uint8List.fromList([7, 8, 9]),
      );
      await manager.onCopyFolder('trip', ' A');
      expect(await ImageManifest.getAllFolders(), contains(' A/trip'));
      expect(
        (await ImageManifest.readFile(' A/trip/inside.jpg'))?.toList(),
        [7, 8, 9],
      );
      final store = await ImageManifest.library.store;
      await expectLater(
        store.copy('trip', 'trip/backup', folder: true),
        throwsArgumentError,
      );
      expect(await store.copy('trip', 'trip', folder: true), 'trip (2)');
      final maxName = 'a' * 255;
      await store.createFolder(maxName);
      final numberedMaxName = await store.copy(
        maxName,
        maxName,
        folder: true,
      );
      expect(numberedMaxName, '${'a' * 251} (2)');
      await expectLater(
        store.copy('', 'backup', folder: true),
        throwsArgumentError,
      );
      await expectLater(
        store.copy('trip', '', folder: true),
        throwsArgumentError,
      );
      await expectLater(
        store.copy('trip', 'missing/backup', folder: true),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      expect(await store.copy('trip', 'a', folder: true), 'a (2)');
      expect(
        await store.copy('trip', ' A/trip', folder: true),
        ' A/trip (2)',
      );
      expect(await ImageManifest.getAllFolders(), contains(' A/trip (2)'));
      expect(
        (await ImageManifest.readFile(' A/trip (2)/inside.jpg'))?.toList(),
        [7, 8, 9],
      );
      await manager.onMoveFolder(' A/trip', 'trip');
      await manager.onMoveFolders(['trip'], ' A');
      expect(await ImageManifest.getAllFolders(), contains(' A/trip/trip'));
    });
    await tester.pump();
  }, skip: kIsWeb);
}
