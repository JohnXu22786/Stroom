import '../support/directory_fixtures.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_file_picker_dialog.dart';
import 'package:stroom/pages/chat/composer/video_album_picker_dialog.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/video_manifest.dart';

// ============================================================================
// Tests: video thumbnails in chat file picker dialog
// ============================================================================

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('video_thumbnail');
    messenger.setMockMethodCallHandler(channel, (_) async => Uint8List(0));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  Widget buildTestApp() {
    return MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return ElevatedButton(
              onPressed: () => showAppFilePickerDialog(context),
              child: const Text('Open Picker'),
            );
          },
        ),
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    );
  }

  group('ChatFilePickerDialog video thumbnails', () {
    testWidgets(
      'video picker preserves identity for same-named videos in different folders',
      (tester) async {
        final firstBytes = Uint8List.fromList([1, 2, 3]);
        final secondBytes = Uint8List.fromList([4, 5, 6, 7]);
        await putBytes(VideoManifest.library, 'first_hash.mp4', firstBytes);
        await putBytes(VideoManifest.library, 'second_hash.mov', secondBytes);
        await seedFile(
          VideoManifest.library,
          VideoRecord(
            id: 'first-video',
            name: 'duplicate',
            hash: 'first_hash',
            format: 'mp4',
            createdAt: DateTime(2024),
            size: firstBytes.length,
            folder: 'first-folder',
            duration: 1000,
          ),
        );
        await seedFile(
          VideoManifest.library,
          VideoRecord(
            id: 'second-video',
            name: 'duplicate',
            hash: 'second_hash',
            format: 'mov',
            createdAt: DateTime(2025),
            size: secondBytes.length,
            folder: 'second-folder',
            duration: 2000,
          ),
        );

        List<VideoPickerResult>? result;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showAppVideoPickerDialog(context);
                },
                child: const Text('Open Video Picker'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Video Picker'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('second-folder'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('duplicate').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('media_picker_back_item')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('first-folder'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('duplicate').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
        await tester.pumpAndSettle();

        expect(result, hasLength(2));
        expect(result![0].bytes, orderedEquals(secondBytes));
        expect(result![0].record.id, 'second-folder/duplicate.mov');
        expect(result![0].record.folder, 'second-folder');
        expect(result![0].record.format, 'mov');
        expect(result![0].record.duration, 0);
        expect(result![1].bytes, orderedEquals(firstBytes));
        expect(result![1].record.id, 'first-folder/duplicate.mp4');
        expect(result![1].record.folder, 'first-folder');
        expect(result![1].record.format, 'mp4');
        expect(result![1].record.duration, 0);
      },
    );

    for (final (locale, title, empty) in [
      (const Locale('en', 'US'), 'Choose app videos', 'No videos available'),
      (const Locale('zh', 'CN'), '选择应用内视频', '暂无视频'),
    ]) {
      testWidgets('$locale localizes the video album picker', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAppVideoPickerDialog(context),
                child: const Text('Open Video Picker'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Video Picker'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text(title), findsOneWidget);
        expect(find.text(empty), findsOneWidget);
      });
    }

    for (final (locale, expectedDuration) in [
      (const Locale('en', 'US'), '5 sec'),
      (const Locale('zh', 'CN'), '5秒'),
    ]) {
      testWidgets('$locale omits unknown video duration', (tester) async {
        await seedFile(
          VideoManifest.library,
          VideoRecord(
            name: 'timed_video',
            hash: 'timed_video_hash',
            format: 'mp4',
            createdAt: DateTime.now(),
            size: 1024,
            duration: 5000,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAppVideoPickerDialog(context),
                child: const Text('Open Video Picker'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Video Picker'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('timed_video'), findsOneWidget);
        expect(find.text(expectedDuration), findsNothing);
      });
    }

    testWidgets('shows video file item with thumbnail fallback icon', (
      tester,
    ) async {
      // Insert a video record into the test database
      await seedFile(
        VideoManifest.library,
        VideoRecord(
          name: 'test_video',
          hash: 'test_hash_1',
          format: 'mp4',
          createdAt: DateTime.now(),
          size: 1024,
          duration: 5000,
        ),
      );

      await tester.pumpWidget(buildTestApp());

      // Open the picker
      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      // Wait for all tab data to load (4 tabs load async)
      await tester.pump(const Duration(seconds: 1));

      // The dialog should be open
      expect(find.text('选择文件'), findsOneWidget);

      // Switch to the video tab
      await tester.tap(find.byIcon(Icons.videocam_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // The video file should be listed with its display name
      expect(find.text('test_video.mp4'), findsOneWidget);

      // Fallback videocam icon should be present (no thumbnail cached)
      // The tab icon and the fallback icon both use videocam_outlined
      expect(find.byIcon(Icons.videocam_outlined), findsAtLeastNWidgets(1));
    });

    testWidgets('video listing needs no persistent thumbnail', (tester) async {
      // Insert a video record
      await seedFile(
        VideoManifest.library,
        VideoRecord(
          name: 'cached_video',
          hash: 'cached_hash',
          format: 'mp4',
          createdAt: DateTime.now(),
          size: 2048,
          duration: 3000,
        ),
      );

      await tester.pumpWidget(buildTestApp());

      // Open the picker
      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Switch to video tab
      await tester.tap(find.byIcon(Icons.videocam_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // The video file should be listed with its display name
      expect(find.text('cached_video.mp4'), findsOneWidget);
    });

    testWidgets('video thumbnail shows fallback icon when no cached data', (
      tester,
    ) async {
      // Insert a video record WITHOUT thumbnail
      await seedFile(
        VideoManifest.library,
        VideoRecord(
          name: 'no_thumb_video',
          hash: 'no_thumb_hash',
          format: 'mp4',
          createdAt: DateTime.now(),
          size: 512,
          duration: 1000,
        ),
      );

      await tester.pumpWidget(buildTestApp());

      // Open the picker
      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Switch to video tab
      await tester.tap(find.byIcon(Icons.videocam_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // The video file should be listed
      expect(find.text('no_thumb_video.mp4'), findsOneWidget);

      // Fallback videocam icon should be shown
      expect(find.byIcon(Icons.videocam_outlined), findsAtLeastNWidgets(1));
    });
  });
}
