import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/backup_location_manager.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';

class _MissingBackupPicker extends FilePickerPlatform {
  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
  }) async =>
      _MissingBackupFile();
}

base class _MissingBackupFile extends PlatformFile {
  @override
  String get name => 'missing.zip';

  @override
  Uri get uri => Uri.file('/missing-backup-service-feedback.zip');

  @override
  XFile get xFile => XFile(uri.toFilePath());

  @override
  int? lengthSync() => null;

  @override
  Future<int?> length() async => null;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List(0);

  @override
  Stream<Uint8List> readAsByteStream() => const Stream.empty();
}

Widget _testApp({
  required GlobalKey<NavigatorState> navigatorKey,
  required Locale locale,
}) =>
    MaterialApp(
      navigatorKey: navigatorKey,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Scaffold(body: SizedBox()),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppLogService.disableFileLogging();
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    TextManifest.invalidateCache();
  });

  // Unit owner: vertical_backup_error.
  // Functional suite mapping: files-data; widget feedback runs in feature-ui.
  testWidgets('backup service restore failures follow the app locale', (
    tester,
  ) async {
    final originalPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _MissingBackupPicker();
    addTearDown(() => FilePickerPlatform.instance = originalPicker);

    for (final (locale, expectedPrefix) in [
      (const Locale('en', 'US'), 'Restore failed:'),
      (const Locale('zh', 'CN'), '恢复失败:'),
    ]) {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester
          .pumpWidget(_testApp(navigatorKey: navigatorKey, locale: locale));

      await expectLater(
        BackupService.importBackup(navigatorKey.currentContext!),
        throwsA(isA<BackupValidationException>()),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(expectedPrefix), findsOneWidget);
      expect(
        find.textContaining('/missing-backup-service-feedback.zip'),
        findsOneWidget,
      );
      expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable,
          isTrue);
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }
  });

  // Unit owner: vertical_backup_error.
  // Functional suite mapping: files-data; widget feedback runs in feature-ui.
  testWidgets('backup service export success and errors follow the app locale',
      (tester) async {
    // testWidgets uses FakeAsync, which does not complete real dart:io work.
    final tempDir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('backup_feedback_'),
    );
    if (tempDir == null) fail('Could not create the backup test directory.');
    addTearDown(() async {
      await tester.runAsync(() => tempDir.delete(recursive: true));
    });
    const selectorChannel = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Object? pickerFailure;
    var selectedOutputPath = '';
    messenger.setMockMethodCallHandler(selectorChannel, (call) async {
      if (pickerFailure != null) throw pickerFailure!;
      return selectedOutputPath;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(selectorChannel, null));

    const emptySelection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
      includeMediaFiles: false,
    );

    for (final (locale, savedPrefix, failedPrefix) in [
      (
        const Locale('en', 'US'),
        'Backup saved to:',
        'Backup failed:',
      ),
      (
        const Locale('zh', 'CN'),
        '备份已保存到:',
        '备份失败:',
      ),
    ]) {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester
          .pumpWidget(_testApp(navigatorKey: navigatorKey, locale: locale));
      final outputPath =
          p.join(tempDir.path, 'backup-${locale.languageCode}.zip');
      selectedOutputPath = outputPath;
      final l10n = AppLocalizations.of(navigatorKey.currentContext!)!;
      final isEnglish = locale.languageCode == 'en';
      expect(
        l10n.backupServiceExportSavedTo(outputPath),
        isEnglish ? 'Backup saved to: $outputPath' : '备份已保存到: $outputPath',
      );
      expect(
        l10n.backupServiceExportFailed('disk detail'),
        isEnglish ? 'Backup failed: disk detail' : '备份失败: disk detail',
      );
      expect(
        l10n.backupServiceNoBackupFolderSelected,
        isEnglish
            ? 'No backup folder has been selected. Authorize one during startup.'
            : '尚未选择备份目录，请在启动流程中授权',
      );

      final exported = await tester.runAsync(
        () => BackupService.exportBackup(
          navigatorKey.currentContext!,
          selection: emptySelection,
        ),
      );
      expect(exported, isTrue);
      await tester.pump();
      expect(find.textContaining(savedPrefix), findsOneWidget);
      expect(find.textContaining(outputPath), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('island-feedback-surface')),
          matching: find.textContaining(savedPrefix),
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(
        find.byKey(const ValueKey('island-feedback-close')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(savedPrefix), findsNothing);
      pickerFailure =
          PlatformException(code: 'test', message: 'export picker detail');
      expect(
        await tester.runAsync(
          () => BackupService.exportBackup(
            navigatorKey.currentContext!,
            selection: emptySelection,
          ),
        ),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(failedPrefix), findsOneWidget);
      expect(find.textContaining('export picker detail'), findsOneWidget);
      expect(find.textContaining(savedPrefix), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable,
          isTrue);
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ));
      await tester.pumpAndSettle();

      const providerDetail = 'provider detail: SAF URI 未配置，无法写入备份文件';
      pickerFailure = PlatformException(code: 'test', message: providerDetail);
      expect(
        await tester.runAsync(
          () => BackupService.exportBackup(
            navigatorKey.currentContext!,
            selection: emptySelection,
          ),
        ),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(providerDetail), findsOneWidget);
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ));
      await tester.pumpAndSettle();

      pickerFailure = Exception(
        BackupLocationManager.noBackupDirectoryWriteErrorMessage,
      );
      expect(
        await tester.runAsync(
          () => BackupService.exportBackup(
            navigatorKey.currentContext!,
            selection: emptySelection,
          ),
        ),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.backupServiceExportFailed('')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.backupServiceNoBackupFolderSelected),
        findsOneWidget,
      );
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ));
      await tester.pumpAndSettle();

      pickerFailure = PlatformException(
        code: 'error',
        message:
            'Exception: ${BackupLocationManager.noBackupDirectoryWriteErrorMessage}',
      );
      expect(
        await tester.runAsync(
          () => BackupService.exportBackup(
            navigatorKey.currentContext!,
            selection: emptySelection,
          ),
        ),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.backupServiceExportFailed('')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.backupServiceNoBackupFolderSelected),
        findsOneWidget,
      );
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ));
      await tester.pumpAndSettle();
      pickerFailure = null;

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }
  });
}
