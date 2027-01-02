import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, Link, Platform;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show
        debugDefaultTargetPlatformOverride,
        defaultTargetPlatform,
        TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter/widgets.dart' show AppLifecycleState, Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/locale_provider.dart';
import 'package:stroom/providers/update_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/startup/startup_update_recovery.dart';

final _validUpdateZipBytes = ZipEncoder().encode(
  Archive()..addFile(ArchiveFile('payload.bin', 3, <int>[1, 2, 3])),
)!;

class _RejectPendingRestartWriteStore extends InMemorySharedPreferencesStore {
  _RejectPendingRestartWriteStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.pending_update_restart') return false;
    return super.setValue(valueType, key, value);
  }
}

class _ApplicationCachePathProvider extends PathProviderPlatform {
  _ApplicationCachePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationCachePath() async => path;
}

/// Creates a mock [Dio] that intercepts all requests and returns [jsonResponse]
/// wrapped in a list (matching the [/releases] array response).
///
/// The [jsonResponse] string is pre-parsed into a [List] before setting it on the
/// response, simulating the new unified update check that always calls
/// the [/releases?per_page=100] endpoint.
Dio _createMockDio(String jsonResponse) {
  final dio = Dio(BaseOptions());
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      handler.resolve(
        Response(
          requestOptions: options,
          statusCode: 200,
          data: jsonDecode('[$jsonResponse]') as List<dynamic>,
        ),
      );
    },
  ));
  return dio;
}

/// Creates a mock [Dio] that returns a JSON array response.
/// Used for the /releases endpoint which returns a list of releases.
Dio _createMockDioForList(String jsonResponse) {
  final dio = Dio(BaseOptions());
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      handler.resolve(
        Response(
          requestOptions: options,
          statusCode: 200,
          data: jsonDecode(jsonResponse) as List<dynamic>,
        ),
      );
    },
  ));
  return dio;
}

/// Creates a mock [Dio] that always fails with an exception.
Dio _createFailingDio() {
  final dio = Dio(BaseOptions());
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      handler.reject(DioException(
        requestOptions: options,
        message: 'Connection refused',
        type: DioExceptionType.connectionTimeout,
      ));
    },
  ));
  return dio;
}

/// Creates a mock [Dio] that returns a non-200 HTTP status.
Dio _createNon200Dio(int statusCode) {
  final dio = Dio(BaseOptions());
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      handler.resolve(
        Response(
          requestOptions: options,
          statusCode: statusCode,
          data: 'Not Found',
        ),
      );
    },
  ));
  return dio;
}

enum _ExecutableHeaderFormat { pe, elf, machO }

List<int> _validApplicationExecutableHeader({
  bool universalMachO = false,
  _ExecutableHeaderFormat? format,
}) {
  format ??= Platform.isWindows
      ? _ExecutableHeaderFormat.pe
      : Platform.isMacOS
          ? _ExecutableHeaderFormat.machO
          : _ExecutableHeaderFormat.elf;
  final bytes = Uint8List(switch (format) {
    _ExecutableHeaderFormat.pe => 228,
    _ExecutableHeaderFormat.machO => 133,
    _ExecutableHeaderFormat.elf => 128,
  });
  final data = ByteData.sublistView(bytes);
  if (format == _ExecutableHeaderFormat.pe) {
    bytes[0] = 0x4d;
    bytes[1] = 0x5a;
    data.setUint32(60, 64, Endian.little);
    bytes.setRange(64, 68, const [0x50, 0x45, 0, 0]);
    data.setUint16(70, 1, Endian.little);
    data.setUint16(86, 0x0002, Endian.little);
    data.setUint16(84, 96, Endian.little);
    data.setUint16(88, 0x10b, Endian.little);
    data.setUint32(104, 0x1000, Endian.little);
    data.setUint32(192, 4, Endian.little);
    data.setUint32(196, 0x1000, Endian.little);
    data.setUint32(200, 4, Endian.little);
    data.setUint32(204, 224, Endian.little);
    data.setUint32(220, 0x20000000, Endian.little);
    bytes[224] = 0xc3;
    return bytes;
  }
  if (format == _ExecutableHeaderFormat.machO) {
    bytes.setRange(0, 4, const [0xcf, 0xfa, 0xed, 0xfe]);
    data.setUint32(4, 0x0100000c, Endian.little);
    data.setUint32(12, 2, Endian.little);
    data.setUint32(16, 2, Endian.little);
    data.setUint32(20, 96, Endian.little);
    data.setUint32(32, 0x19, Endian.little);
    data.setUint32(36, 72, Endian.little);
    data.setUint64(72, 0, Endian.little);
    data.setUint64(80, bytes.length, Endian.little);
    data.setUint32(92, 5, Endian.little);
    data.setUint32(104, 0x80000028, Endian.little);
    data.setUint32(108, 24, Endian.little);
    data.setUint64(112, 128, Endian.little);
    bytes.setRange(128, 132, const [0xc0, 0x03, 0x5f, 0xd6]);
    if (universalMachO) {
      final fat = Uint8List(32 + bytes.length);
      final fatData = ByteData.sublistView(fat);
      fat.setRange(0, 4, const [0xca, 0xfe, 0xba, 0xbe]);
      fatData.setUint32(4, 1, Endian.big);
      fatData.setUint32(8, 0x01000007, Endian.big);
      fatData.setUint32(12, 3, Endian.big);
      fatData.setUint32(16, 32, Endian.big);
      fatData.setUint32(20, bytes.length, Endian.big);
      fat.setRange(32, fat.length, bytes);
      return fat;
    }
    return bytes;
  }
  bytes.setRange(0, 4, const [0x7f, 0x45, 0x4c, 0x46]);
  bytes[4] = 2;
  bytes[5] = 1;
  bytes[6] = 1;
  data.setUint16(16, 2, Endian.little);
  data.setUint16(18, 62, Endian.little);
  data.setUint32(20, 1, Endian.little);
  data.setUint64(24, 0x400000, Endian.little);
  data.setUint64(32, 64, Endian.little);
  data.setUint16(52, 64, Endian.little);
  data.setUint16(54, 56, Endian.little);
  data.setUint16(56, 1, Endian.little);
  data.setUint32(64, 1, Endian.little);
  data.setUint32(68, 5, Endian.little);
  data.setUint64(72, 120, Endian.little);
  data.setUint64(80, 0x400000, Endian.little);
  data.setUint64(96, 8, Endian.little);
  data.setUint64(104, 8, Endian.little);
  bytes[120] = 0xc3;
  return bytes;
}

/// Build a GitHub releases API response for the given tag.
String _githubRelease(String tagName,
    {String body = '',
    String? htmlUrl,
    List<Map<String, String>>? assets,
    String publishedAt = '2024-01-15T10:00:00Z'}) {
  htmlUrl ??= 'https://github.com/JohnXu22786/Stroom/releases/tag/$tagName';
  final assetsJson = assets != null
      ? ',\n  "assets": [${assets.map((a) => '{\n      "name": "${a['name']}",\n      "browser_download_url": "${a['browser_download_url']}"\n    }').join(',\n    ')}]'
      : '';
  return '''
{
  "tag_name": "$tagName",
  "published_at": "$publishedAt",
  "body": "$body",
  "html_url": "$htmlUrl"$assetsJson
}
''';
}

/// Build a list of release assets for all platforms.
List<Map<String, String>> _allPlatformAssets(String tagName) {
  final version = tagName.replaceAll(RegExp(r'^v'), '');
  return [
    {
      'name': 'stroom-android-release-v$version.apk',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-android-release-v$version.apk'
    },
    {
      'name': 'stroom-windows-x64-installer-v$version.exe',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-windows-x64-installer-v$version.exe'
    },
    {
      'name': 'stroom-macos-arm64-release-v$version.zip',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-macos-arm64-release-v$version.zip'
    },
    {
      'name': 'stroom-linux-x64-release-v$version.zip',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-linux-x64-release-v$version.zip'
    },
    {
      'name': 'stroom-web-release-v$version.zip',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-web-release-v$version.zip'
    },
  ];
}

/// Build a list of GitHub releases API response (for /releases endpoint).
/// Each entry is a (tagName, isPrerelease, body, publishedAt) tuple.
String _githubReleases(List<(String, bool, String, String)> releases) {
  final items = releases.map((r) {
    final (tagName, isPrerelease, body, publishedAt) = r;
    return '''{
    "tag_name": "$tagName",
    "prerelease": $isPrerelease,
    "published_at": "$publishedAt",
    "body": "$body",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/$tagName"
  }''';
  }).join(',\n  ');
  return '[\n  $items\n]';
}

void main() {
  setUp(() {
    // These historical release fixtures model an installed 0.2.13 build.
    UpdateNotifier.debugAppVersionOverride = '0.2.13';
  });

  tearDown(() {
    UpdateNotifier.debugAppVersionOverride = null;
  });

  group('UpdateState', () {
    test('copyWith preserves an omitted error and explicitly clears it', () {
      const state = UpdateState(error: 'previous check failed');

      expect(state.copyWith().error, 'previous check failed');
      expect(state.copyWith(clearError: true).error, isNull);
    });
  });

  group('ZIP self-update extraction', () {
    test('selects a named app executable from a valid package layout',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final outputDir = Directory('${tempDir.path}/update');
      await outputDir.create();
      final zipFile = File('${tempDir.path}/update.zip');
      final executableName = Platform.isWindows ? 'stroom.exe' : 'stroom';
      final executableBytes = _validApplicationExecutableHeader();
      final executable = ArchiveFile(
        'Stroom.app/Contents/MacOS/$executableName',
        executableBytes.length,
        executableBytes,
      )..mode = 0x1ed;
      final archive = Archive()
        ..addFile(ArchiveFile('README.txt', 4, utf8.encode('info')))
        ..addFile(executable);
      await zipFile.writeAsBytes(ZipEncoder().encode(archive));

      final notifier = UpdateNotifier();
      await notifier.extractZipForTesting(zipFile.path, outputDir.path);

      expect(
        notifier.findExecutableForTesting(
          outputDir.path,
          currentExecutableName: executableName,
        ),
        '${outputDir.path}/Stroom.app/Contents/MacOS/$executableName',
      );
    });

    test('uses a valid executable fallback when the app name differs',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final outputDir = Directory('${tempDir.path}/update');
      await outputDir.create();
      final zipFile = File('${tempDir.path}/update.zip');
      final executableName = Platform.isWindows ? 'other-app.exe' : 'other-app';
      final executableBytes = _validApplicationExecutableHeader();
      final executable = ArchiveFile(
        'bundle/$executableName',
        executableBytes.length,
        executableBytes,
      )..mode = 0x1ed;
      final archive = Archive()..addFile(executable);
      await zipFile.writeAsBytes(ZipEncoder().encode(archive));
      final notifier = UpdateNotifier();

      await notifier.extractZipForTesting(zipFile.path, outputDir.path);

      expect(
        notifier.findExecutableForTesting(
          outputDir.path,
          currentExecutableName: Platform.isWindows ? 'stroom.exe' : 'stroom',
        ),
        '${outputDir.path}/bundle/$executableName',
      );
    });

    test('rejects a valid executable from another platform format', () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final outputDir = Directory('${tempDir.path}/update');
      await outputDir.create();
      final foreignFormat = Platform.isMacOS
          ? _ExecutableHeaderFormat.elf
          : _ExecutableHeaderFormat.machO;
      final executableName = Platform.isWindows ? 'stroom.exe' : 'stroom';
      final executableBytes =
          _validApplicationExecutableHeader(format: foreignFormat);
      final executable = ArchiveFile(
        'bundle/$executableName',
        executableBytes.length,
        executableBytes,
      )..mode = 0x1ed;
      final archive = Archive()..addFile(executable);
      final zipFile = File('${tempDir.path}/update.zip');
      await zipFile.writeAsBytes(ZipEncoder().encode(archive));
      final notifier = UpdateNotifier();

      await notifier.extractZipForTesting(zipFile.path, outputDir.path);

      expect(
        () => notifier.findExecutableForTesting(
          outputDir.path,
          currentExecutableName: executableName,
        ),
        throwsA(isA<FormatException>()),
      );
    }, skip: !Platform.isWindows && !Platform.isMacOS && !Platform.isLinux);

    test(
      'accepts a valid universal Mach-O executable package',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('stroom_zip_test_');
        addTearDown(() => tempDir.delete(recursive: true));
        final outputDir = Directory('${tempDir.path}/update');
        await outputDir.create();
        final zipFile = File('${tempDir.path}/update.zip');
        final executableBytes =
            _validApplicationExecutableHeader(universalMachO: true);
        final executable = ArchiveFile(
          'Stroom.app/Contents/MacOS/stroom',
          executableBytes.length,
          executableBytes,
        )..mode = 0x1ed;
        final archive = Archive()..addFile(executable);
        await zipFile.writeAsBytes(ZipEncoder().encode(archive));
        final notifier = UpdateNotifier();

        await notifier.extractZipForTesting(zipFile.path, outputDir.path);

        expect(
          notifier.findExecutableForTesting(
            outputDir.path,
            currentExecutableName: 'stroom',
          ),
          '${outputDir.path}/Stroom.app/Contents/MacOS/stroom',
        );
      },
      skip: !Platform.isMacOS,
    );

    test(
        'rejects packages without an app executable before update side effects',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final outputDir = Directory('${tempDir.path}/update');
      await outputDir.create();
      final installDir = Directory('${tempDir.path}/install');
      await installDir.create();
      final installedFile = File('${installDir.path}/stroom');
      await installedFile.writeAsString('installed app');
      final zipFile = File('${tempDir.path}/update.zip');
      final helperScript = ArchiveFile.string(
        'Stroom.app/Contents/MacOS/install.sh',
        '#!/bin/sh\necho helper\n',
      )..mode = 0x1ed;
      final truncatedExecutable = ArchiveFile(
        'Stroom.app/Contents/MacOS/${Platform.isWindows ? 'stroom.exe' : 'stroom'}',
        4,
        Platform.isWindows
            ? [0x4d, 0x5a, 0, 0]
            : Platform.isMacOS
                ? [0xcf, 0xfa, 0xed, 0xfe]
                : [0x7f, 0x45, 0x4c, 0x46],
      )..mode = 0x1ed;
      final archive = Archive()
        ..addFile(ArchiveFile(
            'Stroom.app/Contents/Resources/data.txt', 4, utf8.encode('data')))
        ..addFile(helperScript)
        ..addFile(truncatedExecutable);
      await zipFile.writeAsBytes(ZipEncoder().encode(archive));
      final notifier = UpdateNotifier();
      var createScriptCalled = false;
      var startScriptCalled = false;

      await expectLater(
        notifier.selfUpdateFromZipForTesting(
          zipFile.path,
          installDir.path,
          createScript: (_, __, ___) async {
            createScriptCalled = true;
            return '${tempDir.path}/replacement.sh';
          },
          startScript: (_) async {
            startScriptCalled = true;
          },
        ),
        throwsA(isA<FormatException>()),
      );

      expect(createScriptCalled, isFalse);
      expect(startScriptCalled, isFalse);
      expect(await installedFile.readAsString(), 'installed app');
    });

    test(
        'removes the temporary update directory when executable discovery fails',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final zipFile = File('${tempDir.path}/update.zip');
      final archive = Archive()
        ..addFile(ArchiveFile.string('README.txt', 'no executable'));
      await zipFile.writeAsBytes(ZipEncoder().encode(archive));
      final updateDirsBefore = Directory.systemTemp
          .listSync()
          .whereType<Directory>()
          .where((dir) => dir.path
              .split(Platform.pathSeparator)
              .last
              .startsWith('stroom_update_'))
          .map((dir) => dir.path)
          .toSet();
      var createScriptCalled = false;
      var startScriptCalled = false;
      File? preexistingScript;

      await expectLater(
        UpdateNotifier().selfUpdateFromZipForTesting(
          zipFile.path,
          tempDir.path,
          createScript: (_, _, _) async {
            createScriptCalled = true;
            return '${tempDir.path}/replacement.sh';
          },
          startScript: (_) async {
            startScriptCalled = true;
          },
          onUpdateDirCreated: (updateDir) {
            preexistingScript = File(
              '${updateDir}_update.${Platform.isWindows ? 'bat' : 'sh'}',
            )..writeAsStringSync('unrelated file');
          },
        ),
        throwsA(isA<FormatException>()),
      );

      final updateDirsAfter = Directory.systemTemp
          .listSync()
          .whereType<Directory>()
          .where((dir) => dir.path
              .split(Platform.pathSeparator)
              .last
              .startsWith('stroom_update_'))
          .map((dir) => dir.path)
          .toSet();
      expect(updateDirsAfter.difference(updateDirsBefore), isEmpty);
      expect(createScriptCalled, isFalse);
      expect(startScriptCalled, isFalse);
      expect(await preexistingScript!.readAsString(), 'unrelated file');
      await preexistingScript!.delete();
    });

    test(
        'removes extracted files after script startup fails and preserves error',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final zipFile = File('${tempDir.path}/update.zip');
      final executableName = Platform.isWindows ? 'stroom.exe' : 'stroom';
      final executableBytes = _validApplicationExecutableHeader();
      final archive = Archive()
        ..addFile(ArchiveFile.string('data.txt', 'update data'))
        ..addFile(ArchiveFile(
          'Stroom.app/Contents/MacOS/$executableName',
          executableBytes.length,
          executableBytes,
        )..mode = 0x1ed);
      await zipFile.writeAsBytes(ZipEncoder().encode(archive));
      final startupError = StateError('script failed to start');
      String? updateDirPath;
      final scriptFile = File('${tempDir.path}/replacement.sh');

      await expectLater(
        UpdateNotifier().selfUpdateFromZipForTesting(
          zipFile.path,
          tempDir.path,
          createScript: (_, updateDir, _) async {
            updateDirPath = updateDir;
            await scriptFile.writeAsString('update script');
            return scriptFile.path;
          },
          startScript: (_) async => throw startupError,
        ),
        throwsA(same(startupError)),
      );

      expect(updateDirPath, isNotNull);
      expect(await Directory(updateDirPath!).exists(), isFalse);
      expect(await scriptFile.exists(), isFalse);

      final creationError = StateError('script creation failed');
      String? creationUpdateDir;
      File? partiallyCreatedScript;
      await expectLater(
        UpdateNotifier().selfUpdateFromZipForTesting(
          zipFile.path,
          tempDir.path,
          createScript: (_, updateDir, _) async {
            creationUpdateDir = updateDir;
            partiallyCreatedScript = File(
              '${updateDir}_update.${Platform.isWindows ? 'bat' : 'sh'}',
            );
            await partiallyCreatedScript!.writeAsString('partial script');
            throw creationError;
          },
          startScript: (_) async => fail('script startup must not be reached'),
        ),
        throwsA(same(creationError)),
      );

      expect(creationUpdateDir, isNotNull);
      expect(await Directory(creationUpdateDir!).exists(), isFalse);
      expect(await partiallyCreatedScript!.exists(), isFalse);
    });

    test('retains extracted files after script startup succeeds', () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final zipFile = File('${tempDir.path}/update.zip');
      final executableName = Platform.isWindows ? 'stroom.exe' : 'stroom';
      final executableBytes = _validApplicationExecutableHeader();
      final archive = Archive()
        ..addFile(ArchiveFile.string('data.txt', 'update data'))
        ..addFile(ArchiveFile(
          'Stroom.app/Contents/MacOS/$executableName',
          executableBytes.length,
          executableBytes,
        )..mode = 0x1ed);
      await zipFile.writeAsBytes(ZipEncoder().encode(archive));
      String? updateDirPath;

      await UpdateNotifier().selfUpdateFromZipForTesting(
        zipFile.path,
        tempDir.path,
        createScript: (_, updateDir, _) async {
          updateDirPath = updateDir;
          return '${tempDir.path}/replacement.sh';
        },
        startScript: (_) async {},
      );

      expect(updateDirPath, isNotNull);
      expect(await Directory(updateDirPath!).exists(), isTrue);
      expect(await File('${updateDirPath!}/data.txt').readAsString(),
          'update data');
      await Directory(updateDirPath!).delete(recursive: true);
    });

    test('Windows replacement cleans extracted files only after xcopy succeeds',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_update_');
      addTearDown(() => tempDir.delete(recursive: true));
      final updateDir = '${tempDir.path}/extracted';
      final scriptPath =
          await UpdateNotifier().createWindowsUpdateScriptForTesting(
        tempDir.path,
        updateDir,
        '$updateDir/stroom.exe',
      );
      final script = await File(scriptPath).readAsString();
      final copyIndex = script.indexOf('xcopy /E /Y');
      final failureGuardIndex = script.indexOf('if errorlevel 1 exit /b');
      final cleanupIndex = script.indexOf('rmdir /S /Q "$updateDir"');

      expect(copyIndex, greaterThanOrEqualTo(0));
      expect(failureGuardIndex, greaterThan(copyIndex));
      expect(cleanupIndex, greaterThan(failureGuardIndex));
      expect(script.indexOf('start ""'), greaterThan(cleanupIndex));
      expect(script.indexOf('del "%~f0"'), greaterThan(cleanupIndex));
    });

    test('Unix replacement cleans extracted files only after cp succeeds',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_update_');
      addTearDown(() => tempDir.delete(recursive: true));
      final updateDir = '${tempDir.path}/extracted';
      final scriptPath =
          await UpdateNotifier().createUnixUpdateScriptForTesting(
        tempDir.path,
        updateDir,
        '$updateDir/stroom',
      );
      final script = await File(scriptPath).readAsString();
      final copyIndex =
          script.indexOf('cp -R "$updateDir/"* "${tempDir.path}/"');
      final failureGuardIndex = script.indexOf(r'|| exit $?');
      final cleanupIndex = script.indexOf('rm -rf -- "$updateDir"');

      expect(copyIndex, greaterThanOrEqualTo(0));
      expect(failureGuardIndex, greaterThan(copyIndex));
      expect(cleanupIndex, greaterThan(failureGuardIndex));
      expect(script.indexOf('chmod +x'), greaterThan(cleanupIndex));
      expect(script.indexOf(r'rm -- "$0"'), greaterThan(cleanupIndex));
    });

    test('rejects archive entries that escape the extraction directory',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('stroom_zip_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final outputDir = Directory('${tempDir.path}/update');
      await outputDir.create();
      final outsideFile = File('${tempDir.path}/outside.txt');
      final absoluteFile = File('${tempDir.path}/outside_absolute.txt');
      final trailingSpaceFile =
          File('${tempDir.path}/outside_trailing_space.txt');
      final zipFile = File('${tempDir.path}/update.zip');

      for (final entryName in [
        '../outside.txt',
        absoluteFile.path,
        '.. /outside_trailing_space.txt',
      ]) {
        final archive = Archive()
          ..addFile(ArchiveFile(entryName, 6, utf8.encode('escape')));
        await zipFile.writeAsBytes(ZipEncoder().encode(archive));
        await expectLater(
          UpdateNotifier().extractZipForTesting(zipFile.path, outputDir.path),
          throwsA(isA<FormatException>()),
        );
      }
      expect(await outsideFile.exists(), isFalse);
      expect(await absoluteFile.exists(), isFalse);
      expect(await trailingSpaceFile.exists(), isFalse);
    });
  });

  group('Version', () {
    test('parse standard semver "0.2.12"', () {
      final v = Version.parse('0.2.12');
      expect(v.major, 0);
      expect(v.minor, 2);
      expect(v.patch, 12);
      expect(v.isPreRelease, false);
      expect(v.preRelease, isNull);
    });

    test('parse with v prefix "v0.2.12"', () {
      final v = Version.parse('v0.2.12');
      expect(v.major, 0);
      expect(v.minor, 2);
      expect(v.patch, 12);
      expect(v.isPreRelease, false);
    });

    test('parse with build metadata "0.2.12+1"', () {
      final v = Version.parse('0.2.12+1');
      expect(v.major, 0);
      expect(v.minor, 2);
      expect(v.patch, 12);
      expect(v.isPreRelease, false);
    });

    test('parse with pre-release "0.2.12-alpha" preserves pre-release', () {
      final v = Version.parse('0.2.12-alpha');
      expect(v.major, 0);
      expect(v.minor, 2);
      expect(v.patch, 12);
      expect(v.isPreRelease, true);
      expect(v.preRelease, 'alpha');
    });

    test('parse with pre-release builds "0.2.12-beta.1"', () {
      final v = Version.parse('0.2.12-beta.1');
      expect(v.major, 0);
      expect(v.minor, 2);
      expect(v.patch, 12);
      expect(v.isPreRelease, true);
      expect(v.preRelease, 'beta.1');
    });

    test('parse with pre-release plus build metadata "0.2.12-alpha+001"', () {
      final v = Version.parse('0.2.12-alpha+001');
      expect(v.major, 0);
      expect(v.minor, 2);
      expect(v.patch, 12);
      expect(v.isPreRelease, true);
      expect(v.preRelease, 'alpha');
    });

    test('parse empty string defaults to 0.0.0', () {
      final v = Version.parse('');
      expect(v.major, 0);
      expect(v.minor, 0);
      expect(v.patch, 0);
      expect(v.isPreRelease, false);
    });

    test('parse non-numeric parts defaults to 0', () {
      final v = Version.parse('x.y.z');
      expect(v.major, 0);
      expect(v.minor, 0);
      expect(v.patch, 0);
      expect(v.isPreRelease, false);
    });

    // ---------- Pre-release compareTo logic ----------

    test('release > same base version with pre-release (1.1.0 > 1.1.0-alpha)',
        () {
      final release = Version.parse('1.1.0');
      final preRel = Version.parse('1.1.0-alpha');
      expect(release > preRel, true);
      expect(preRel < release, true);
      expect(release == preRel, false);
      expect(release >= preRel, true);
      expect(preRel <= release, true);
    });

    test('pre-release < same base version release (1.1.0-alpha < 1.1.0)', () {
      final preRel = Version.parse('1.1.0-alpha');
      final release = Version.parse('1.1.0');
      expect(preRel < release, true);
      expect(release > preRel, true);
    });

    test(
        'different major.minor.patch overrides pre-release (1.2.0-alpha > 1.1.0)',
        () {
      final preRel = Version.parse('1.2.0-alpha');
      final release = Version.parse('1.1.0');
      expect(preRel > release, true);
      expect(release < preRel, true);
    });

    test('pre-release order by identifier (1.1.0-beta > 1.1.0-alpha)', () {
      final beta = Version.parse('1.1.0-beta');
      final alpha = Version.parse('1.1.0-alpha');
      expect(beta > alpha, true);
      expect(alpha < beta, true);
    });

    test('same pre-release versions are equal (1.1.0-alpha == 1.1.0-alpha)',
        () {
      final a = Version.parse('1.1.0-alpha');
      final b = Version.parse('1.1.0-alpha');
      expect(a == b, false); // different instances
      expect(a > b, false);
      expect(a < b, false);
      expect(a >= b, true);
      expect(a <= b, true);
    });

    test('beta.2 > beta.1 in pre-release', () {
      final b2 = Version.parse('1.0.0-beta.2');
      final b1 = Version.parse('1.0.0-beta.1');
      expect(b2 > b1, true);
    });

    test('pre-release identifiers follow SemVer precedence rules', () {
      expect(Version.parse('1.0.0-beta.10') > Version.parse('1.0.0-beta.2'),
          isTrue);
      expect(Version.parse('1.0.0-beta.2') < Version.parse('1.0.0-beta.alpha'),
          isTrue);
      expect(
          Version.parse('1.0.0-beta.alpha') < Version.parse('1.0.0-beta.beta'),
          isTrue);
      expect(
          Version.parse('1.0.0-beta') < Version.parse('1.0.0-beta.1'), isTrue);
    });

    test('rc.1 > beta.5 in pre-release ordering (lexicographic)', () {
      // 'beta.5' vs 'rc.1': 'b' < 'r' → beta < rc
      final rc = Version.parse('1.0.0-rc.1');
      final beta = Version.parse('1.0.0-beta.5');
      expect(rc > beta, true);
    });

    // ---------- Legacy compareTo tests ----------

    test('0.2.14 > 0.2.13', () {
      final a = Version.parse('0.2.14');
      final b = Version.parse('0.2.13');
      expect(a > b, true);
    });

    test('0.2.13 == 0.2.13 (value equality via compareTo)', () {
      final a = Version.parse('0.2.13');
      final b = Version.parse('0.2.13');
      expect(a > b, false);
      expect(a < b, false);
      expect(a >= b, true);
      expect(a <= b, true);
    });

    test('v0.2.13 == 0.2.13 (v prefix ignored)', () {
      final a = Version.parse('v0.2.13');
      final b = Version.parse('0.2.13');
      expect(a > b, false);
      expect(a < b, false);
    });
  });

  group('UpdateNotifier', () {
    test('localizes update check errors and preserves HTTP status', () async {
      SharedPreferences.setMockInitialValues({});

      final english = UpdateNotifier(
        dio: _createNon200Dio(503),
        localizations: () =>
            appLocalizationsForLocale(const Locale('en', 'US')),
      );
      await english.checkForUpdate();
      expect(english.state.error, 'Failed to check for updates: HTTP 503');

      final chinese = UpdateNotifier(
        dio: _createNon200Dio(503),
        localizations: () =>
            appLocalizationsForLocale(const Locale('zh', 'CN')),
      );
      await chinese.checkForUpdate();
      expect(chinese.state.error, '检查更新失败：HTTP 503');
    });

    test('restored update failures reject the installed version', () {
      UpdateNotifier.debugAppVersionOverride = '0.2.14';
      addTearDown(() => UpdateNotifier.debugAppVersionOverride = null);
      final notifier = UpdateNotifier(dio: _createFailingDio());

      expect(
        notifier.restoreFailedUpdateAttempt(
          attemptId: 'stale-attempt',
          version: 'v0.2.14',
          verificationFailed: false,
        ),
        false,
      );
      expect(notifier.state.updateAttemptId, isNull);
      expect(notifier.state.downloadError, isNull);
      expect(
        notifier.restoreFailedUpdateAttempt(
          attemptId: 'older-attempt',
          version: '0.2.13',
          verificationFailed: false,
        ),
        false,
      );
      expect(notifier.state.updateAttemptId, isNull);

      UpdateNotifier.debugAppVersionOverride = '0.2.13';
      final staleUrlNotifier = UpdateNotifier(dio: _createFailingDio())
        ..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.15',
          downloadUrl: 'https://example.com/other-version.zip',
          error: 'offline',
        );
      expect(
        staleUrlNotifier.restoreFailedUpdateAttempt(
          attemptId: 'stale-attempt',
          version: '0.2.14',
          verificationFailed: false,
        ),
        true,
      );
      expect(staleUrlNotifier.state.latestVersion, '0.2.14');
      expect(staleUrlNotifier.state.downloadUrl, isNull);
    });

    test('failed restored retry preserves verification status while offline',
        () async {
      SharedPreferences.setMockInitialValues({});
      UpdateNotifier.debugAppVersionOverride = '0.2.13';
      addTearDown(() => UpdateNotifier.debugAppVersionOverride = null);
      final notifier = UpdateNotifier(dio: _createFailingDio())
        ..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.14',
          updateAttemptId: 'cold-attempt',
          downloadError: 'Update verification failed',
        );

      expect(
        await notifier.retryFailedUpdate(
          attemptId: 'cold-attempt',
          version: '0.2.14',
        ),
        true,
      );
      expect(notifier.state.updateAttemptId, 'cold-attempt');
      expect(notifier.state.downloadError, 'Update verification failed');
      expect(notifier.state.downloadUrl, isNull);
    });

    test('restored update failure refreshes its exact release before retry',
        () async {
      SharedPreferences.setMockInitialValues({});
      UpdateNotifier.debugAppVersionOverride = '0.2.13';
      addTearDown(() => UpdateNotifier.debugAppVersionOverride = null);
      final notifier = UpdateNotifier(
        dio: _createMockDio(_githubRelease('v0.2.14')),
      )..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.14',
          updateAttemptId: 'cold-attempt',
          downloadError: 'download failed',
        );

      expect(
        await notifier.retryFailedUpdate(
          attemptId: 'cold-attempt',
          version: '0.2.14',
        ),
        true,
      );
      expect(notifier.state.updateAttemptId, isNot('cold-attempt'));
      expect(notifier.state.latestVersion, '0.2.14');
      expect(notifier.state.downloadUrl, contains('/releases/tag/v0.2.14'));
      expect(notifier.state.downloadError, isNotNull);
    });

    test('localizes download errors and preserves exception details', () async {
      SharedPreferences.setMockInitialValues({});
      final english = UpdateNotifier(
        dio: _createFailingDio(),
        localizations: () =>
            appLocalizationsForLocale(const Locale('en', 'US')),
      );
      english.state = const UpdateState(
        downloadUrl: 'https://example.com/update.zip',
      );
      await english.downloadUpdate(downloadDir: Directory.systemTemp.path);
      expect(english.state.downloadError, contains('Download failed: '));
      expect(english.state.downloadError, contains('Connection refused'));

      final chinese = UpdateNotifier(
        dio: _createFailingDio(),
        localizations: () =>
            appLocalizationsForLocale(const Locale('zh', 'CN')),
      );
      chinese.state = const UpdateState(
        downloadUrl: 'https://example.com/update.zip',
      );
      await chinese.downloadUpdate(downloadDir: Directory.systemTemp.path);
      expect(chinese.state.downloadError, contains('下载失败：'));
      expect(chinese.state.downloadError, contains('Connection refused'));
    });

    test('checkForUpdate sets isChecking immediately', () {
      final dio = Dio(BaseOptions());
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          // Never resolve — keep checking
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(error: 'previous failure');

      final future = notifier.checkForUpdate();
      expect(notifier.state.isChecking, true);
      expect(notifier.state.error, isNull);

      future.ignore();
    });

    test('detects update when latest release > current version', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14', body: 'Bug fixes'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.isChecking, false);
      expect(notifier.state.latestVersion, '0.2.14');
      expect(notifier.state.error, isNull);
      expect(notifier.state.releaseNotes, 'Bug fixes');
    });

    test('no update when latest release equals current version', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.13'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.isChecking, false);
      expect(notifier.state.latestVersion, isNull);
      expect(notifier.state.error, isNull);
    });

    test('manual check still exposes a skipped release', () async {
      SharedPreferences.setMockInitialValues({
        'update_skipped_version': '0.2.14',
      });
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
      expect(notifier.state.isChecking, false);
    });

    test('automatic check does not fall back below a skipped latest release',
        () async {
      SharedPreferences.setMockInitialValues({
        'update_skipped_version': '0.2.15',
      });
      final releases = _githubReleases([
        ('v0.2.15', false, 'Skipped release', '2024-07-25T10:00:00Z'),
        ('v0.2.14', false, 'Older release', '2024-07-20T10:00:00Z'),
      ]);
      final notifier = UpdateNotifier(dio: _createMockDioForList(releases));

      await notifier.checkForUpdate(manual: false);

      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test('automatic skipped check uses the selected stable release', () async {
      SharedPreferences.setMockInitialValues({
        'update_skipped_version': '0.2.15',
      });
      final releases = _githubReleases([
        ('v0.2.16-rc.1', true, 'Hidden prerelease', '2024-07-27T10:00:00Z'),
        ('v0.2.15', false, 'Skipped stable release', '2024-07-25T10:00:00Z'),
        ('v0.2.14', false, 'Older stable release', '2024-07-20T10:00:00Z'),
      ]);
      final notifier = UpdateNotifier(dio: _createMockDioForList(releases));

      await notifier.checkForUpdate(manual: false);

      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test('sets error on HTTP failure', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createFailingDio();
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: false);

      expect(notifier.state.isChecking, false);
      expect(notifier.state.error, isNotNull);
      expect(notifier.state.error, contains('Connection refused'));
    });

    test('resets state on HTTP failure when silent', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createFailingDio();
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: true);

      expect(notifier.state.isChecking, false);
      expect(notifier.state.error, isNull);
      expect(notifier.state.updateAvailable, false);
    });

    test('sets error on non-200 response', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createNon200Dio(404);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: false);

      expect(notifier.state.isChecking, false);
      expect(notifier.state.error, isNotNull);
      expect(notifier.state.error, contains('HTTP 404'));
    });

    test('resets state on non-200 response when silent', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createNon200Dio(500);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: true);

      expect(notifier.state.isChecking, false);
      expect(notifier.state.error, isNull);
      expect(notifier.state.updateAvailable, false);
    });

    test('handles 200 response with non-list body without crashing', () async {
      // GitHub 限流（HTTP 403 带 JSON 对象）等异常数据：旧代码直接
      // `as List` 抛 TypeError 并显示误导性错误；现在应优雅降级。
      SharedPreferences.setMockInitialValues({});
      final dio = Dio(BaseOptions());
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'message': 'API rate limit exceeded',
              'documentation_url': 'https://docs.github.com/rest',
            },
          ));
        },
      ));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: false);

      expect(notifier.state.isChecking, false);
      expect(notifier.state.error, isNotNull);
      expect(notifier.state.error, isNot(contains('is not a subtype')));
      expect(notifier.state.updateAvailable, false);
    });

    test('skips non-Map elements inside a valid list without crashing',
        () async {
      // 200 响应是数组，但混入了非 Map 元素：旧代码
      // `release['tag_name']` 抛 TypeError；现在应跳过并正常处理合法项。
      SharedPreferences.setMockInitialValues({});
      final dio = Dio(BaseOptions());
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(Response(
            requestOptions: options,
            statusCode: 200,
            data: [
              'garbage-string',
              42,
              jsonDecode(_githubRelease('v0.2.14')),
            ],
          ));
        },
      ));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: false);

      expect(notifier.state.isChecking, false);
      expect(notifier.state.error, isNull);
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
    });

    test('skips releases with wrong-typed fields without crashing', () async {
      // Map 元素内部的字段值类型错误（tag_name 为 int、assets 为 Map、
      // prerelease 为字符串）：旧代码逐个 TypeError 中断整个检查并
      // 显示误导性的「网络错误」；现在跳过损坏条目、保留合法条目。
      SharedPreferences.setMockInitialValues({});
      final dio = Dio(BaseOptions());
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(Response(
            requestOptions: options,
            statusCode: 200,
            data: [
              {
                'tag_name': 12345, // 非 String
                'published_at': '2024-01-15T10:00:00Z',
              },
              {
                'tag_name': 'v0.2.13-garbage!',
                'assets': {'not': 'a list'}, // 非 List
              },
              jsonDecode(_githubRelease('v0.2.14')),
            ],
          ));
        },
      ));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: false);

      expect(notifier.state.isChecking, false);
      expect(notifier.state.error, isNull, reason: '损坏条目应被跳过而不是报「网络错误」');
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
    });

    test('non-semver installed version skips the check without prompting',
        () async {
      // 回归：自定义构建版本（如 "dev"）被 Version.parse 宽松解析为
      // 0.0.0，旧代码会把所有发布版都当作新版本并弹出更新对话框；
      // 现在应跳过本次检查（不弹窗、不报错）。
      UpdateNotifier.debugAppVersionOverride = 'dev';
      try {
        SharedPreferences.setMockInitialValues({});
        final dio = Dio(BaseOptions());
        dio.interceptors.add(InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: [jsonDecode(_githubRelease('v0.2.14'))],
            ));
          },
        ));
        final notifier = UpdateNotifier(dio: dio);
        notifier.state = notifier.state.copyWith(error: 'previous failure');

        await notifier.checkForUpdate(silent: false);

        expect(notifier.state.isChecking, false);
        expect(notifier.state.updateAvailable, false,
            reason: '非 semver 版本号不得把 0.0.0 当作当前版本');
        expect(notifier.state.error, isNull);
      } finally {
        UpdateNotifier.debugAppVersionOverride = null;
      }
    });

    test('concurrent checkForUpdate awaits the in-flight check', () async {
      // 回归：错误边界「重试」重新挂载 Application 后可能发起第二次
      // 检查 —— 必须等待同一个在途检查并共享结果，否则更新弹窗被
      // 静默吞掉。
      SharedPreferences.setMockInitialValues({});
      final completer = Completer<Response<dynamic>>();
      final dio = Dio(BaseOptions());
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          completer.future.then((r) => handler.resolve(r));
        },
      ));
      final notifier = UpdateNotifier(dio: dio);

      final first = notifier.checkForUpdate();
      // 等一拍让第一次检查进入挂起状态（isChecking=true 已置位）。
      await Future<void>.delayed(Duration.zero);
      final second = notifier.checkForUpdate();

      completer.complete(Response(
        requestOptions: RequestOptions(path: ''),
        statusCode: 200,
        data: [jsonDecode(_githubRelease('v0.2.14'))],
      ));

      await first;
      await second;

      expect(notifier.state.isChecking, false);
      expect(notifier.state.updateAvailable, true,
          reason: '并发调用方应等到在途检查完成并看到其结果');
    });

    test('recovers from error on subsequent check', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createFailingDio();
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate(silent: false);
      expect(notifier.state.error, isNotNull);

      final workingDio = _createMockDio(_githubRelease('v0.2.14'));
      final recovered = UpdateNotifier(dio: workingDio);
      await recovered.checkForUpdate(silent: false);

      expect(recovered.state.error, isNull);
      expect(recovered.state.updateAvailable, true);
      expect(recovered.state.latestVersion, '0.2.14');
    });

    test('isChecking prevents concurrent checks', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      notifier.state = notifier.state.copyWith(isChecking: true);

      await notifier.checkForUpdate();

      expect(notifier.state.isChecking, true);
    });

    test('getPendingUpdate returns null when no pending update', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      final result = await notifier.getPendingUpdate();
      expect(result, isNull);
    });

    test('getPendingUpdate returns saved update data', () async {
      SharedPreferences.setMockInitialValues({
        'update_available_data':
            '{"latest_version":"0.2.14","release_notes":"","download_url":"https://github.com/JohnXu22786/Stroom/releases"}',
      });
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      final result = await notifier.getPendingUpdate();
      expect(result, isNotNull);
      expect(result!['latest_version'], '0.2.14');
    });

    test('skipVersion saves skipped version and clears state', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.skipVersion('0.2.14');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_skipped_version'), '0.2.14');
      expect(prefs.containsKey('update_available_data'), false);
      expect(notifier.state.updateAvailable, false);
    });

    test('clearPendingUpdate clears persisted data', () async {
      SharedPreferences.setMockInitialValues({
        'update_available_data': '{"latest_version":"0.2.14"}',
      });
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.clearPendingUpdate();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('update_available_data'), false);
      expect(notifier.state.updateAvailable, false);
    });

    test('persists update data to SharedPreferences on detection', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('update_available_data');
      expect(raw, isNotNull);
      expect(raw, contains('0.2.14'));

      final pending = await notifier.getPendingUpdate();
      expect(pending, isNotNull);
      expect(pending!['latest_version'], '0.2.14');
    });

    test('downloadUrl is browser_download_url when asset found for platform',
        () async {
      SharedPreferences.setMockInitialValues({});
      final assets = _allPlatformAssets('v0.2.14');
      final dio = _createMockDio(
          _githubRelease('v0.2.14', body: 'Bug fixes', assets: assets));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.downloadUrl, isNotNull);
      // Should be a direct download URL, not the html_url
      expect(notifier.state.downloadUrl,
          contains('github.com/JohnXu22786/Stroom/releases/download'));
      expect(notifier.state.downloadUrl, isNot(contains('releases/tag')));
    });

    test(
        'startup rollback lookup isolates exact source release from update state',
        () async {
      final assets = _allPlatformAssets('v0.2.12-hotfix.1');
      final dio = _createMockDio(_githubRelease(
        'v0.2.12-hotfix.1',
        body: 'Recorded source release',
        assets: assets,
      ));
      final notifier = UpdateNotifier(dio: dio);
      final originalState = notifier.state;

      final candidate =
          await notifier.findStartupRollbackCandidate('0.2.12-hotfix.1');

      expect(candidate?.version, '0.2.12-hotfix.1');
      expect(candidate?.releaseNotes, 'Recorded source release');
      expect(candidate?.downloadUrl, contains('/releases/download/'));
      expect(identical(notifier.state, originalState), isTrue);
    });

    test('startup rollback lookup never falls back to a release page',
        () async {
      final dio = _createMockDio(_githubRelease('v0.2.12'));
      final notifier = UpdateNotifier(dio: dio);

      expect(
        await notifier.findStartupRollbackCandidate('0.2.12'),
        isNull,
      );
      expect(notifier.state.updateAvailable, isFalse);
      expect(notifier.state.availableVersions, isNull);
    });

    test('startup rollback lookup excludes iOS installer-less candidates',
        () async {
      final originalPlatform =
          debugDefaultTargetPlatformOverride ?? defaultTargetPlatform;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final dio = _createMockDio(_githubRelease(
          'v0.2.12',
          assets: [
            {
              'name': 'stroom-ios-release-v0.2.12.ipa',
              'browser_download_url':
                  'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.12/stroom-ios-release-v0.2.12.ipa',
            },
          ],
        ));
        final notifier = UpdateNotifier(dio: dio);

        expect(
          await notifier.findStartupRollbackCandidate('0.2.12'),
          isNull,
        );
      } finally {
        debugDefaultTargetPlatformOverride = originalPlatform;
      }
    });

    test('downloadUrl falls back to html_url when no assets provided',
        () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.downloadUrl, isNotNull);
      // Fallback to html_url when no assets
      expect(notifier.state.downloadUrl, contains('releases/tag'));
    });

    test('downloadUrl falls back to html_url when assets list is empty',
        () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14', assets: []));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.downloadUrl, isNotNull);
      expect(notifier.state.downloadUrl, contains('releases/tag'));
    });

    test('finds android asset when name contains android', () async {
      final assets = _allPlatformAssets('v0.2.14');
      final url = UpdateNotifier.findAssetDownloadUrl(assets, 'android');
      expect(url, isNotNull);
      expect(url, contains('.apk'));
      expect(url, contains('android'));
    });

    test('finds windows asset when name contains windows', () async {
      final assets = _allPlatformAssets('v0.2.14');
      final url = UpdateNotifier.findAssetDownloadUrl(assets, 'windows');
      expect(url, isNotNull);
      expect(url, contains('windows'));
    });

    test('finds macos asset when name contains macos', () async {
      final assets = _allPlatformAssets('v0.2.14');
      final url = UpdateNotifier.findAssetDownloadUrl(assets, 'macos');
      expect(url, isNotNull);
      expect(url, contains('macos'));
    });

    test('finds linux asset when name contains linux', () async {
      final assets = _allPlatformAssets('v0.2.14');
      final url = UpdateNotifier.findAssetDownloadUrl(assets, 'linux');
      expect(url, isNotNull);
      expect(url, contains('linux'));
    });

    test('returns null when no asset matches platform key', () async {
      final assets = _allPlatformAssets('v0.2.14');
      final url = UpdateNotifier.findAssetDownloadUrl(assets, 'nonexistent');
      expect(url, isNull);
    });

    test('returns null when assets list is empty', () async {
      final url = UpdateNotifier.findAssetDownloadUrl([], 'windows');
      expect(url, isNull);
    });
  });

  group('UpdateNotifier - Pre-release toggle', () {
    test('setAcceptPreRelease(true) updates state and persists', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.setAcceptPreRelease(true);

      expect(notifier.state.acceptPreRelease, true);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('update_accept_pre_release'), true);
    });

    test('setAcceptPreRelease(false) persists false', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.setAcceptPreRelease(false);

      expect(notifier.state.acceptPreRelease, false);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('update_accept_pre_release'), false);
    });

    test('preview preference preserves progress and verified installer',
        () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = UpdateNotifier(dio: _createMockDio('v0.2.14'));
      notifier.state = const UpdateState(
        latestVersion: '0.5.8',
        downloadUrl: 'https://example.com/update.zip',
        updateAvailable: true,
        isDownloading: true,
        downloadProgress: 0.42,
        downloadReceivedBytes: 42,
        updateAttemptId: 'active-attempt',
      );
      await notifier.setAcceptPreRelease(true);
      await notifier.checkForUpdate();
      expect(notifier.state.acceptPreRelease, isTrue);
      expect(notifier.state.isDownloading, isTrue);
      expect(notifier.state.downloadProgress, 0.42);
      expect(notifier.state.latestVersion, '0.5.8');
      expect(notifier.state.updateAttemptId, 'active-attempt');

      notifier.state = notifier.state.copyWith(
        isDownloading: false,
        downloadComplete: true,
        downloadedFilePath: '/tmp/verified-installer.zip',
      );
      await notifier.checkForUpdate();
      expect(notifier.state.downloadComplete, isTrue);
      expect(notifier.state.downloadedFilePath, '/tmp/verified-installer.zip');
      expect(notifier.state.latestVersion, '0.5.8');
    });

    test('loadAcceptPreRelease loads persisted true from SharedPreferences',
        () async {
      SharedPreferences.setMockInitialValues({
        'update_accept_pre_release': true,
      });
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.loadAcceptPreRelease();

      expect(notifier.state.acceptPreRelease, true);
    });

    test('loadAcceptPreRelease defaults to false when not persisted', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.loadAcceptPreRelease();

      expect(notifier.state.acceptPreRelease, false);
    });

    test(
        'checkForUpdate with acceptPreRelease=true fetches all releases and finds latest prerelease',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.15-alpha', true, 'Alpha test', '2024-06-15T10:00:00Z'),
        ('v0.2.14', false, 'Stable release', '2024-06-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      // Should find 0.2.15-alpha (newer than installed 0.2.13)
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.15-alpha');
      // acceptPreRelease should be preserved after check
      expect(notifier.state.acceptPreRelease, true);
    });

    test('checkForUpdate with acceptPreRelease=false finds stable updates',
        () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDio(_githubRelease('v0.2.14'));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: false);

      await notifier.checkForUpdate();

      // 0.2.14 > installed 0.2.13
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
      expect(notifier.state.availableVersions, isNotNull);
      expect(notifier.state.availableVersions!.length, 1);
    });

    test(
        'checkForUpdate with acceptPreRelease=true, only older prereleases → no update',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.12-alpha', true, 'Older alpha', '2024-01-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      // 0.2.12-alpha < installed 0.2.13 → no update
      expect(notifier.state.updateAvailable, false);
      // acceptPreRelease should survive "no update" path
      expect(notifier.state.acceptPreRelease, true);
    });

    test(
        'checkForUpdate with acceptPreRelease=true picks latest regardless of prerelease status',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.15-beta', true, 'Beta', '2024-07-20T10:00:00Z'),
        ('v0.2.15-alpha', true, 'Alpha', '2024-07-15T10:00:00Z'),
        ('v0.2.14', false, 'Stable', '2024-07-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      // 0.2.15-beta > other versions → should be selected
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.15-beta');
    });

    test('acceptPreRelease survives error during pre-release check', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createFailingDio();
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate(silent: false);

      // Even on error, acceptPreRelease should be preserved
      expect(notifier.state.error, isNotNull);
      expect(notifier.state.acceptPreRelease, true);
    });

    test('acceptPreRelease survives silent error during pre-release check',
        () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createFailingDio();
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate(silent: true);

      // Even on silent error, acceptPreRelease should be preserved
      expect(notifier.state.isChecking, false);
      expect(notifier.state.acceptPreRelease, true);
    });
  });

  group('UpdateNotifier - Download', () {
    late Dio dio;
    late String tempDir;
    late TargetPlatform originalPlatform;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      dio = Dio(BaseOptions());
      // Create a real temp directory for download tests
      tempDir = Directory.systemTemp.createTempSync('stroom_test_').path;
      // Save original platform and override to avoid auto-install side effects
      originalPlatform =
          debugDefaultTargetPlatformOverride ?? defaultTargetPlatform;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });

    test('verification failure clears the active verification status',
        () async {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(const <int>[], 200),
            ),
          );
        },
      ));
      final notifier = UpdateNotifier(dio: dio)
        ..state = const UpdateState(
          latestVersion: '0.5.8',
          downloadUrl: 'https://example.com/update.zip',
        );

      await notifier.downloadUpdate(downloadDir: tempDir);

      expect(notifier.state.isDownloading, isFalse);
      expect(notifier.state.isVerifying, isFalse);
      expect(notifier.state.downloadError, isNotNull);
    });

    tearDown(() {
      // Clean up temp directory
      try {
        Directory(tempDir).deleteSync(recursive: true);
      } catch (_) {}
      debugDefaultTargetPlatformOverride = originalPlatform;
    });

    test('downloadUpdate returns error when downloadUrl is null', () async {
      final notifier = UpdateNotifier(dio: dio);
      // No downloadUrl set
      await notifier.downloadUpdate(downloadDir: tempDir);
      expect(notifier.state.downloadError, isNotNull);
      expect(notifier.state.isDownloading, false);
    });

    test('downloadUpdate completes the package and waits for user installation',
        () async {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          // Simulate download by resolving immediately
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl:
            'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.14/test.zip',
        releaseNotes: '',
      );

      await notifier.downloadUpdate(downloadDir: tempDir);

      expect(notifier.state.isDownloading, false);
      expect(notifier.state.downloadComplete, true);
      expect(notifier.state.downloadedFilePath, isNotNull);
      expect(notifier.state.isInstalling, false);
      expect(notifier.state.downloadError, isNull);
    });

    test('empty staged package fails before publication', () async {
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: ResponseBody.fromBytes([], 200),
        ));
      }));
      final notifier = UpdateNotifier(dio: dio)
        ..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.14',
          downloadUrl: 'https://example.com/update.zip',
        );

      await notifier.downloadUpdate(downloadDir: tempDir);

      expect(notifier.state.downloadComplete, false);
      expect(notifier.state.downloadError, isNotNull);
      expect(Directory(tempDir).listSync(), isEmpty);
    });

    test('invalid zip is not published and emits a verification failure',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'in_app_notifications_enabled': true,
        'notifications_enabled': true,
      });
      final events = <NotificationPayload>[];
      NotificationService().onNotificationEvent = (payload, _) {
        events.add(payload);
        return NotificationEventResult.stored;
      };
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: ResponseBody.fromBytes(
            utf8.encode('<html>not a zip</html>'),
            200,
          ),
        ));
      }));
      final notifier = UpdateNotifier(dio: dio)
        ..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.14',
          downloadUrl: 'https://example.com/update.zip',
        );

      final downloading = notifier.downloadUpdate(downloadDir: tempDir);
      notifier.downloadInBackground();
      await downloading;

      expect(notifier.state.downloadComplete, false);
      expect(notifier.state.downloadInBackground, false);
      expect(notifier.state.downloadError, isNotNull);
      expect(Directory(tempDir).listSync(), isEmpty);
      expect(events, hasLength(1));
      expect(events.single.type, NotificationType.updateVerificationFailed);
      expect(events.single.toJson(), isNot(contains('error')));
    });

    test('background release-page fallback emits a typed failure event',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'in_app_notifications_enabled': true,
        'notifications_enabled': true,
      });
      final service = NotificationService();
      final events = <NotificationPayload>[];
      service.onNotificationEvent = (payload, _) {
        events.add(payload);
        return NotificationEventResult.stored;
      };
      addTearDown(() => service.onNotificationEvent = null);
      final notifier = UpdateNotifier(dio: dio)
        ..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.14',
          downloadUrl:
              'https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14',
        );

      final downloading = notifier.downloadUpdate(downloadDir: tempDir);
      notifier.downloadInBackground();
      await downloading;

      expect(notifier.state.isDownloading, false);
      expect(notifier.state.downloadInBackground, false);
      expect(events, hasLength(1));
      expect(events.single.source, NotificationSource.appUpdate);
      expect(events.single.type, NotificationType.updateFailed);
      expect(events.single.toJson(), isNot(contains('error')));
    });

    test('background download sends one in-app ready event without OS notice',
        () async {
      SharedPreferences.setMockInitialValues({
        'in_app_notifications_enabled': true,
        'notifications_enabled': true,
      });
      final service = NotificationService();
      final events = <NotificationPayload>[];
      service
        ..onNotificationEvent = (payload, announce) {
          events.add(payload);
          expect(announce, isFalse);
          return NotificationEventResult.stored;
        }
        ..onInAppNotification = (_) => fail('Background completion replayed');
      TestWidgetsFlutterBinding.ensureInitialized()
          .handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(() {
        service
          ..onNotificationEvent = null
          ..onInAppNotification = null;
        TestWidgetsFlutterBinding.ensureInitialized()
            .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      });
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
        ));
      }));
      final notifier = UpdateNotifier(dio: dio)
        ..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.14',
          downloadUrl: 'https://example.com/update.zip',
        );

      final downloading = notifier.downloadUpdate(downloadDir: tempDir);
      notifier.downloadInBackground();
      await downloading;

      expect(notifier.state.downloadComplete, true);
      expect(events, hasLength(1));
      expect(events.single.source, NotificationSource.appUpdate);
      expect(events.single.type, NotificationType.updateReady);
    });

    test('pending downloaded package restores across a cold startup', () async {
      UpdateNotifier.debugAppVersionOverride = '0.2.13';
      addTearDown(() => UpdateNotifier.debugAppVersionOverride = null);
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
        ));
      }));
      final notifier = UpdateNotifier(dio: dio)
        ..state = const UpdateState(
          updateAvailable: true,
          latestVersion: '0.2.14',
          downloadUrl: 'https://example.com/update.zip',
        );
      final downloading = notifier.downloadUpdate(downloadDir: tempDir);
      notifier.downloadInBackground();
      await downloading;
      final attemptId = notifier.state.updateAttemptId!;
      final path = notifier.state.downloadedFilePath!;

      final restarted = UpdateNotifier(dio: dio);
      await restarted.cleanupStaleInstallerFiles(
        resumableAttempts: {attemptId: '0.2.14'},
      );
      expect(await File(path).exists(), true);
      expect(
        await restarted.restoreCompletedUpdateAttempt(
          attemptId: attemptId,
          version: '0.2.14',
        ),
        true,
      );
      expect(restarted.state.downloadComplete, true);
      expect(restarted.state.downloadedFilePath, path);
      UpdateNotifier.debugAppVersionOverride = '0.2.14';
      expect(
        await UpdateNotifier(dio: dio).restoreCompletedUpdateAttempt(
          attemptId: attemptId,
          version: '0.2.14',
        ),
        false,
      );
      expect(await File(path).exists(), false);
    });

    test('persists exact update attempt before installer flow starts',
        () async {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        latestVersion: '0.2.14-rc.2+build.4',
        downloadUrl:
            'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.14-rc.2/update.zip',
      );

      await notifier.downloadUpdate(downloadDir: tempDir);
      expect(notifier.state.downloadComplete, isTrue);
      expect(await StartupUpdateAttempt.load(), isNull);
      await notifier.installDownloadedFile();

      final attempt = await StartupUpdateAttempt.load();
      expect(attempt?.targetVersion, '0.2.14-rc.2+build.4');
      expect(attempt?.sourceVersion, isNotEmpty);
    });

    test('rollback installer attempt preserves the failed-update evidence',
        () async {
      await StartupUpdateAttempt.record(
        sourceVersion: '0.2.12',
        targetVersion: '0.2.13',
      );
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));
      final notifier = UpdateNotifier(dio: dio);

      await notifier.downloadUpdate(
        downloadDir: tempDir,
        downloadUrlOverride:
            'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.12/update.zip',
        targetVersion: '0.2.12',
        recordStartupAttempt: false,
      );

      final attempt = await StartupUpdateAttempt.load();
      expect(attempt?.sourceVersion, '0.2.12');
      expect(attempt?.targetVersion, '0.2.13');
    });

    test('does not start installer when the exact attempt cannot be recorded',
        () async {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        latestVersion: 'dev',
        downloadUrl: 'https://example.com/update.zip',
      );

      await notifier.downloadUpdate(downloadDir: tempDir);

      expect(notifier.state.downloadComplete, isTrue);
      await notifier.installDownloadedFile();
      expect(
        notifier.state.downloadError,
        'The update attempt could not be recorded, so the installer was not started. Check storage permissions and try again.',
      );
    });

    test('downloadUpdate uses the app cache instead of shared temp storage',
        () async {
      final previousPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _ApplicationCachePathProvider(tempDir);
      addTearDown(() => PathProviderPlatform.instance = previousPathProvider);
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        downloadUrl: 'https://example.com/releases/update.zip',
      );

      await notifier.downloadUpdate();

      expect(notifier.state.downloadedFilePath,
          '${tempDir}${Platform.pathSeparator}update.zip');
      expect(
        await File(notifier.state.downloadedFilePath!).readAsBytes(),
        _validUpdateZipBytes,
      );
    });

    test('downloadUpdate rejects encoded path traversal filenames', () async {
      var requestCount = 0;
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          requestCount++;
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));
      final downloadDirectory = Directory('$tempDir/downloads')..createSync();
      final victim = File('$tempDir/victim');
      await victim.writeAsString('keep me');
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        downloadUrl: 'https://example.com/releases/..%2Fvictim',
      );

      await notifier.downloadUpdate(downloadDir: downloadDirectory.path);

      expect(requestCount, 0);
      expect(await victim.readAsString(), 'keep me');
      expect(notifier.state.downloadComplete, false);
      expect(notifier.state.downloadedFilePath, isNull);
      expect(notifier.state.downloadError, isNotNull);
    });

    test('downloadUpdate replaces a destination symlink safely', () async {
      if (Platform.isWindows) return;

      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));
      final downloadDirectory = Directory('$tempDir/downloads')..createSync();
      final victim = File('$tempDir/victim');
      await victim.writeAsString('keep me');
      await Link('${downloadDirectory.path}/update.zip').create(victim.path);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        downloadUrl: 'https://example.com/releases/update.zip',
      );

      await notifier.downloadUpdate(downloadDir: downloadDirectory.path);

      expect(await victim.readAsString(), 'keep me');
      expect(
        await File('${downloadDirectory.path}/update.zip').readAsBytes(),
        _validUpdateZipBytes,
      );
      expect(notifier.state.downloadComplete, true);
    },
        skip: Platform.isWindows
            ? 'Symlink creation may require privileges'
            : false);

    test('downloadUpdate transitions through download lifecycle states',
        () async {
      // Use Completer to control when download resolves
      final completer = Completer<Response>();
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          // Store the handler for later resolution
          completer.future.then((response) {
            handler.resolve(response);
          });
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl:
            'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.14/test.zip',
        releaseNotes: '',
      );

      final future = notifier.downloadUpdate(downloadDir: tempDir);

      // During download, isDownloading should be true immediately
      expect(notifier.state.isDownloading, true);
      expect(notifier.state.downloadComplete, false);
      expect(notifier.state.isInstalling, false);

      // Complete the download by resolving the completer
      completer.complete(Response(
        requestOptions: RequestOptions(path: ''),
        statusCode: 200,
        data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
      ));
      await future;

      expect(notifier.state.isDownloading, false);
      expect(notifier.state.downloadComplete, true);
      // After auto-install completes, isInstalling should be false
      expect(notifier.state.isInstalling, false);
    });

    test('cancelDownload removes staging data and allows retry', () async {
      final requestStarted = Completer<void>();
      var requestCount = 0;
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          requestCount++;
          if (requestCount == 1) {
            requestStarted.complete();
            // Leave the first request pending until its token is cancelled.
          } else {
            handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ));
          }
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl: 'https://example.com/update.zip',
        downloadError: 'Download failed: previous attempt',
      );

      final download = notifier.downloadUpdate(downloadDir: tempDir);
      await requestStarted.future;
      expect(notifier.state.isDownloading, true);
      expect(notifier.state.downloadError, isNull);
      notifier.cancelDownload();
      await download;

      expect(notifier.state.isDownloading, false);
      expect(notifier.state.downloadComplete, false);
      expect(notifier.state.downloadError, isNull);
      expect(notifier.state.downloadedFilePath, isNull);
      expect(Directory(tempDir).listSync(), isEmpty);

      await notifier.downloadUpdate(downloadDir: tempDir);
      expect(notifier.state.downloadComplete, true);
      expect(requestCount, 2);
    });

    test('cancelDownload before cleanup completes prevents the request',
        () async {
      var requestCount = 0;
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          requestCount++;
          handler.resolve(Response(
            requestOptions: options,
            statusCode: 200,
            data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
          ));
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl: 'https://example.com/update.zip',
      );

      final download = notifier.downloadUpdate(downloadDir: tempDir);
      notifier.cancelDownload();
      await download;

      expect(requestCount, 0);
      expect(notifier.state.isDownloading, false);
      expect(notifier.state.downloadComplete, false);
      expect(notifier.state.downloadError, isNull);
      expect(Directory(tempDir).listSync(), isEmpty);
    });

    test('background download completes without starting installation',
        () async {
      final requestStarted = Completer<void>();
      final response = Completer<Response<dynamic>>();
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          requestStarted.complete();
          response.future.then(handler.resolve);
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = const UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl: 'https://example.com/update.zip',
      );

      final download = notifier.downloadUpdate(downloadDir: tempDir);
      await requestStarted.future;
      notifier.downloadInBackground();
      response.complete(Response(
        requestOptions: RequestOptions(path: 'https://example.com/update.zip'),
        statusCode: 200,
        data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
      ));
      await download;

      expect(notifier.state.downloadComplete, true);
      expect(notifier.state.downloadInBackground, true);
      expect(notifier.state.isInstalling, false);
      expect(notifier.state.downloadError, isNull);
      expect(await File(notifier.state.downloadedFilePath!).readAsBytes(),
          _validUpdateZipBytes);
    });

    test('downloadUpdate handles network error', () async {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.reject(DioException(
            requestOptions: options,
            message: 'Connection refused',
            type: DioExceptionType.connectionTimeout,
          ));
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl:
            'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.14/test.zip',
        releaseNotes: '',
      );

      await notifier.downloadUpdate(downloadDir: tempDir);

      expect(notifier.state.isDownloading, false);
      expect(notifier.state.downloadError, isNotNull);
      expect(notifier.state.downloadError, contains('Connection refused'));
    });

    test('downloadUpdate handles non-200 response', () async {
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 404,
              data: ResponseBody.fromString('Not Found', 404),
            ),
          );
        },
      ));
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl:
            'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.14/test.zip',
        releaseNotes: '',
      );

      await notifier.downloadUpdate(downloadDir: tempDir);

      expect(notifier.state.isDownloading, false);
      expect(notifier.state.downloadError, isNotNull);
    });
  });

  group('UpdateNotifier - Install Flow', () {
    late TargetPlatform originalPlatform;
    late String tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir =
          Directory.systemTemp.createTempSync('stroom_test_install_').path;
      originalPlatform =
          debugDefaultTargetPlatformOverride ?? defaultTargetPlatform;
      // Use iOS to avoid Android MethodChannel dependency in unit tests
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = originalPlatform;
      try {
        Directory(tempDir).deleteSync(recursive: true);
      } catch (_) {}
    });

    test('installDownloadedFile does nothing when downloadedFilePath is null',
        () async {
      final notifier = UpdateNotifier(dio: Dio(BaseOptions()));
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl: 'https://example.com/test.apk',
      );

      // downloadedFilePath is null → early return, no install attempt
      await notifier.installDownloadedFile();
      expect(notifier.state.downloadError, isNull);
    });

    test('launches Linux AppImage files with mixed-case extensions', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final appImagePath = '$tempDir/fake.AppImage';
      final markerPath = '$tempDir/launched';
      await File(appImagePath).writeAsString(
        '#!/bin/sh\nprintf launched > "$markerPath"\n',
      );
      final notifier = UpdateNotifier(dio: Dio(BaseOptions()))
        ..state = UpdateState(
          latestVersion: '0.2.14',
          downloadedFilePath: appImagePath,
        );

      await notifier.installDownloadedFile();

      expect(await File(markerPath).readAsString(), 'launched');
      expect(await File(appImagePath).exists(), isFalse);
      expect(notifier.state.downloadError, isNull);
    });

    test('localizes APK install fallback in English and Simplified Chinese',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.johntsui.stroom/install');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'install_failed');
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      try {
        final english = UpdateNotifier(
          dio: Dio(BaseOptions()),
          localizations: () =>
              appLocalizationsForLocale(const Locale('en', 'US')),
        )..state = UpdateState(
            latestVersion: '0.2.14',
            downloadedFilePath: '$tempDir/update.apk',
          );
        await english.installDownloadedFile();
        expect(
          english.state.downloadError,
          'Installation failed. Open the APK manually.',
        );

        final chinese = UpdateNotifier(
          dio: Dio(BaseOptions()),
          localizations: () =>
              appLocalizationsForLocale(const Locale('zh', 'CN')),
        )..state = UpdateState(
            latestVersion: '0.2.14',
            downloadedFilePath: '$tempDir/update.apk',
          );
        await chinese.installDownloadedFile();
        expect(chinese.state.downloadError, '安装失败，请手动打开 APK 安装');
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = originalPlatform;
      }
    });

    test('does not launch Android installer when restart flag write fails',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesStorePlatform.instance =
          _RejectPendingRestartWriteStore();
      setPendingRestartInMemory(false);
      const channel = MethodChannel('com.johntsui.stroom/install');
      var installerCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        installerCalls++;
        return 'ok';
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      try {
        final notifier = UpdateNotifier(
          dio: Dio(BaseOptions()),
          localizations: () => appLocalizationsForLocale(const Locale('en')),
        )..state = UpdateState(
            latestVersion: '0.2.14',
            downloadedFilePath: '$tempDir/update.apk',
          );

        await notifier.installDownloadedFile();

        expect(installerCalls, 0);
        expect(isPendingRestartInMemory, isFalse);
        expect(await hasPendingUpdateRestart(), isFalse);
        expect(
          notifier.state.downloadError,
          'The update attempt could not be recorded, so the installer was not started. Check storage permissions and try again.',
        );
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = originalPlatform;
      }
    });

    test(
        'localizes Android installer error codes without showing platform text',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.johntsui.stroom/install');
      var errorCode = 'ACTIVITY_NOT_FOUND';
      var platformMessage = '未找到 APK 安装程序，请手动安装';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: errorCode, message: platformMessage);
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      try {
        final cases = [
          (
            'ACTIVITY_NOT_FOUND',
            '未找到 APK 安装程序，请手动安装',
            'Could not find an app to install this APK. Open it manually.',
            '未找到可安装 APK 的应用，请手动打开 APK 安装。',
          ),
          (
            'SECURITY_EXCEPTION',
            '缺少安装权限，请在设置中允许安装未知来源应用',
            'Allow Stroom to install unknown apps in system settings.',
            '请在系统设置中允许 Stroom 安装未知来源应用。',
          ),
          (
            'INSTALL_FAILED',
            'APK 安装失败: private platform details',
            'Installation failed. Open the APK manually.',
            '安装失败，请手动打开 APK 安装',
          ),
          (
            'NULL_FILEPATH',
            '安装文件路径为空',
            'Installation failed. Open the APK manually.',
            '安装失败，请手动打开 APK 安装',
          ),
          (
            'UNRECOGNIZED_CODE',
            'unrecognized private platform details',
            'Installation failed. Open the APK manually.',
            '安装失败，请手动打开 APK 安装',
          ),
        ];
        for (final (code, message, englishText, chineseText) in cases) {
          errorCode = code;
          platformMessage = message;
          for (final (locale, expected) in [
            (const Locale('en', 'US'), englishText),
            (const Locale('zh', 'CN'), chineseText),
          ]) {
            final notifier = UpdateNotifier(
              dio: Dio(BaseOptions()),
              localizations: () => appLocalizationsForLocale(locale),
            )..state = UpdateState(
                latestVersion: '0.2.14',
                downloadedFilePath: '$tempDir/update.apk',
              );

            await notifier.installDownloadedFile();

            expect(notifier.state.downloadError, expected);
            expect(
              notifier.state.downloadError,
              isNot(contains(platformMessage)),
            );
          }
        }
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = originalPlatform;
      }
    });

    test('installDownloadedFile does nothing when downloadedFilePath is empty',
        () async {
      final notifier = UpdateNotifier(dio: Dio(BaseOptions()));
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl: 'https://example.com/test.apk',
        downloadComplete: true,
        downloadedFilePath: '',
      );

      await notifier.installDownloadedFile();
      expect(notifier.state.downloadError, isNull);
    });

    test(
        'installDownloadedFile clears previous downloadError before attempting install',
        () async {
      final notifier = UpdateNotifier(dio: Dio(BaseOptions()));
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl: 'https://example.com/test.apk',
        downloadComplete: true,
        downloadedFilePath: '/tmp/nonexistent.zip',
        downloadError: '之前的错误',
      );

      await notifier.installDownloadedFile();

      // The error should be cleared first (even if install later fails with a new error)
      expect(notifier.state.downloadError, isNot(contains('之前的错误')));
    });
  });

  group('UpdateNotifier - Multi-version support', () {
    test(
        'checkForUpdate with acceptPreRelease=false populates availableVersions with all versions, selects first stable',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.16', false, 'Version 0.2.16', '2024-08-01T10:00:00Z'),
        ('v0.2.15-alpha', true, 'Alpha 0.2.15', '2024-07-25T10:00:00Z'),
        ('v0.2.15', false, 'Version 0.2.15', '2024-07-20T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-15T10:00:00Z'),
        ('v0.2.12', false, 'Older version', '2024-07-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: false);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions, isNotNull);
      // All versions (including pre-release) are in availableVersions
      expect(notifier.state.availableVersions!.length, 4);
      // Should be sorted descending (newest first, stable before pre-release of same base)
      expect(notifier.state.availableVersions![0].version, '0.2.16');
      expect(notifier.state.availableVersions![1].version, '0.2.15');
      expect(notifier.state.availableVersions![2].version, '0.2.15-alpha');
      expect(notifier.state.availableVersions![3].version, '0.2.14');
      // Selected version defaults to newest stable (index 0, v0.2.16)
      expect(notifier.state.latestVersion, '0.2.16');
      expect(notifier.state.selectedVersionIndex, 0);
    });

    test(
        'checkForUpdate with acceptPreRelease=true includes pre-release versions in availableVersions',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.16', false, 'Version 0.2.16', '2024-08-01T10:00:00Z'),
        ('v0.2.15-alpha', true, 'Alpha 0.2.15', '2024-07-25T10:00:00Z'),
        ('v0.2.15', false, 'Version 0.2.15', '2024-07-20T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions, isNotNull);
      expect(notifier.state.availableVersions!.length, 4);
      // Sorted descending: same base version, stable sorts before pre-release
      expect(notifier.state.availableVersions![0].version, '0.2.16');
      expect(notifier.state.availableVersions![1].version,
          '0.2.15'); // stable before pre-release
      expect(notifier.state.availableVersions![2].version, '0.2.15-alpha');
      expect(notifier.state.availableVersions![3].version, '0.2.14');
      // The prerelease flag from GitHub should be preserved
      expect(notifier.state.availableVersions![2].isPreRelease, true);
      expect(notifier.state.availableVersions![0].isPreRelease, false);
    });

    test('checkForUpdate sorts numeric prerelease identifiers by SemVer order',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.17-beta.2', true, 'Beta 2', '2024-08-02T10:00:00Z'),
        ('v0.2.17-beta.10', true, 'Beta 10', '2024-08-03T10:00:00Z'),
        ('v0.2.17-beta.alpha', true, 'Beta alpha', '2024-08-04T10:00:00Z'),
      ]);
      final notifier = UpdateNotifier(dio: _createMockDioForList(releases));
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      expect(
        notifier.state.availableVersions!.map((update) => update.version),
        ['0.2.17-beta.alpha', '0.2.17-beta.10', '0.2.17-beta.2'],
      );
      expect(notifier.state.latestVersion, '0.2.17-beta.alpha');
    });

    test('no update when no versions are newer than current', () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.12', false, 'Older', '2024-07-10T10:00:00Z'),
        ('v0.2.11', false, 'Even older', '2024-07-05T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
      expect(notifier.state.latestVersion, isNull);
    });

    test('availableVersions is null when no releases found at all', () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDioForList('[]');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test('manual availableVersions retains skipped releases', () async {
      SharedPreferences.setMockInitialValues({
        'update_skipped_version': '0.2.15',
      });
      final releases = _githubReleases([
        ('v0.2.16', false, 'Version 0.2.16', '2024-08-01T10:00:00Z'),
        ('v0.2.15', false, 'Version 0.2.15', '2024-07-25T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-20T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 3);
      expect(notifier.state.availableVersions![0].version, '0.2.16');
      expect(notifier.state.availableVersions![1].version, '0.2.15');
      expect(notifier.state.availableVersions![2].version, '0.2.14');
      expect(notifier.state.latestVersion, '0.2.16');
    });

    test('manual pre-release versions retain skipped releases', () async {
      SharedPreferences.setMockInitialValues({
        'update_skipped_version': '0.2.15-alpha',
      });
      final releases = _githubReleases([
        ('v0.2.16', false, 'Version 0.2.16', '2024-08-01T10:00:00Z'),
        ('v0.2.15-alpha', true, 'Alpha 0.2.15', '2024-07-25T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-20T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 3);
      expect(notifier.state.availableVersions![0].version, '0.2.16');
      expect(notifier.state.availableVersions![1].version, '0.2.15-alpha');
    });

    test('selectVersion updates latestVersion, releaseNotes, downloadUrl',
        () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = UpdateNotifier(dio: Dio(BaseOptions()));
      notifier.state = UpdateState(
        updateAvailable: true,
        availableVersions: [
          AvailableUpdate(
            version: '0.2.16',
            releaseNotes: 'Version 0.2.16 notes',
            downloadUrl: 'https://example.com/v0.2.16.zip',
            isPreRelease: false,
          ),
          AvailableUpdate(
            version: '0.2.15',
            releaseNotes: 'Version 0.2.15 notes',
            downloadUrl: 'https://example.com/v0.2.15.zip',
            isPreRelease: false,
          ),
        ],
        selectedVersionIndex: 0,
        latestVersion: '0.2.16',
        releaseNotes: 'Version 0.2.16 notes',
        downloadUrl: 'https://example.com/v0.2.16.zip',
      );

      notifier.selectVersion(1);

      expect(notifier.state.selectedVersionIndex, 1);
      expect(notifier.state.latestVersion, '0.2.15');
      expect(notifier.state.releaseNotes, 'Version 0.2.15 notes');
      expect(notifier.state.downloadUrl, 'https://example.com/v0.2.15.zip');
    });

    test('selectVersion with invalid index does nothing', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = UpdateNotifier(dio: Dio(BaseOptions()));
      notifier.state = UpdateState(
        updateAvailable: true,
        availableVersions: [
          AvailableUpdate(
            version: '0.2.16',
            releaseNotes: 'Notes',
            downloadUrl: 'https://example.com/zip',
            isPreRelease: false,
          ),
        ],
        selectedVersionIndex: 0,
        latestVersion: '0.2.16',
        releaseNotes: 'Notes',
        downloadUrl: 'https://example.com/zip',
      );

      notifier.selectVersion(5); // Invalid index
      expect(notifier.state.selectedVersionIndex, 0);
      expect(notifier.state.latestVersion, '0.2.16');

      notifier.selectVersion(-1); // Negative index
      expect(notifier.state.selectedVersionIndex, 0);
      expect(notifier.state.latestVersion, '0.2.16');
    });

    test('AvailableUpdate isPreRelease reflects GitHub prerelease field',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.16-beta', true, 'Beta', '2024-08-01T10:00:00Z'),
        ('v0.2.15-rc', true, 'RC', '2024-07-20T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      expect(notifier.state.availableVersions!.length, 2);
      expect(notifier.state.availableVersions![0].isPreRelease, true);
      expect(notifier.state.availableVersions![1].isPreRelease, true);
    });

    test(
        'checkForUpdate with acceptPreRelease=false: no update when only prerelease is newer',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.15-alpha', true, 'Alpha', '2024-07-01T10:00:00Z'),
        (
          'v0.2.13',
          false,
          'Stable same as current version',
          '2024-06-15T10:00:00Z'
        ),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: false);

      await notifier.checkForUpdate();

      // The prerelease (v0.2.15-alpha) exists in data, but since acceptPreRelease=false
      // and there are no stable versions → no visible update → no dialog
      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test(
        'acceptPreRelease=false: selectedVersionIndex defaults to first stable when newest is prerelease',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.16-alpha', true, 'Alpha', '2024-08-01T10:00:00Z'),
        ('v0.2.15', false, 'Stable', '2024-07-20T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: false);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 2);
      // Sorted: v0.2.16-alpha (index 0), v0.2.15 (index 1)
      expect(notifier.state.availableVersions![0].version, '0.2.16-alpha');
      expect(notifier.state.availableVersions![1].version, '0.2.15');
      // Default should be v0.2.15 (first stable, index 1)
      expect(notifier.state.selectedVersionIndex, 1);
      expect(notifier.state.latestVersion, '0.2.15');
    });

    test(
        'acceptPreRelease=true: selectedVersionIndex defaults to 0 (newest, may be prerelease)',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.16-alpha', true, 'Alpha', '2024-08-01T10:00:00Z'),
        ('v0.2.15', false, 'Stable', '2024-07-20T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: true);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 2);
      // Newest is v0.2.16-alpha → should be default selection
      expect(notifier.state.selectedVersionIndex, 0);
      expect(notifier.state.latestVersion, '0.2.16-alpha');
    });
  });

  group('UpdateNotifier - Version matching with hotfix suffixes', () {
    test(
        'exact match with date-based comparison correctly excludes v39 published before cutoff',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current app version "0.2.13" exactly matches tag "v0.2.13"
      // Date-based comparison correctly excludes v39.0.0 published before cutoff
      final releases = _githubReleases([
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-20T10:00:00Z'),
        ('v0.2.13', false, 'Current base version', '2024-06-15T10:00:00Z'),
        ('v39.0.0', false, 'Version 39', '2024-06-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      // Override appVersion via default; simulate hotfix version
      await notifier.checkForUpdate();

      // The cutover from GitHub API might use exact match of '0.2.13'
      // which is the DEFAULT appVersion. The test uses default appVersion.
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test(
        'base-version skip: hotfix tag with same base as current version is excluded via fallback',
        () async {
      SharedPreferences.setMockInitialValues({});
      // GitHub has "v0.2.13-hotfix" (a hotfix build of 0.2.13) but the
      // current app version is "0.2.13" with no suffix. Exact match fails
      // ("0.2.13" != "0.2.13-hotfix"), so we fall back to version comparison.
      // The base-version skip prevents the hotfix from being offered as an
      // update (same major.minor.patch = same version, different build).
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.14",
    "prerelease": false,
    "published_at": "2024-07-20T10:00:00Z",
    "body": "Newer version",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14"
  },
  {
    "tag_name": "v0.2.13-hotfix",
    "prerelease": true,
    "published_at": "2024-07-10T10:00:00Z",
    "body": "Hotfix",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.13-hotfix"
  },
  {
    "tag_name": "v0.2.12",
    "prerelease": false,
    "published_at": "2024-06-01T10:00:00Z",
    "body": "Older",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.12"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // Current version 0.2.13 - not in releases by exact match
      // Fallback to version comparison. v0.2.13-hotfix has the same base
      // (0,2,13) as the current version → excluded by base-version skip.
      // v0.2.14 (0,2,14) > (0,2,13) → included
      // v0.2.12 (0,2,12) < (0,2,13) → excluded
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test(
        'version comparison fallback handles pre-release suffix (same base versions compared as equal)',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current version "0.2.13-hotfix" not found in releases at all
      // Fallback to version comparison: should NOT treat 0.2.13 > 0.2.13-hotfix
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.14",
    "prerelease": false,
    "published_at": "2024-07-20T10:00:00Z",
    "body": "Newer",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // 0.2.14 > 0.2.13 → included (valid)
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });
  });

  group('UpdateNotifier - Date-based comparison', () {
    test(
        'uses published_at date to filter releases when current version is found in releases list',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current version (0.2.13) is in the list with published_at 2024-06-15
      // Only releases published after that date should be included
      final releases = _githubReleases([
        ('v0.2.16', false, 'Version 0.2.16', '2024-08-01T10:00:00Z'),
        ('v0.2.15', false, 'Version 0.2.15', '2024-07-20T10:00:00Z'),
        ('v0.2.13', false, 'Current version', '2024-06-15T10:00:00Z'),
        ('v0.2.12', false, 'Older version', '2024-06-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // Should include 0.2.16 and 0.2.15 (published after 0.2.13)
      // Should NOT include 0.2.12 (published before 0.2.13)
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions, isNotNull);
      expect(notifier.state.availableVersions!.length, 2);
      expect(notifier.state.availableVersions![0].version, '0.2.16');
      expect(notifier.state.availableVersions![1].version, '0.2.15');
      expect(notifier.state.latestVersion, '0.2.16');
    });

    test('releases published after current version cutoff are included',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current version 0.2.13 at 2024-06-15
      // Both v39.0.0 and v0.2.14 were published after cutoff → included
      final releases = _githubReleases([
        ('v39.0.0', false, 'Version 39', '2024-07-01T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-06-20T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 2);
      expect(notifier.state.availableVersions![0].version, '39.0.0');
      expect(notifier.state.availableVersions![1].version, '0.2.14');
    });

    test(
        'higher version number published before current version cutoff is excluded',
        () async {
      SharedPreferences.setMockInitialValues({});
      // This is the key bug fix scenario: v39.0.0 is a higher version number
      // but was published BEFORE the current version's cutoff date → excluded
      // The current version 0.2.13 has cutoff 2024-06-15
      // v39.0.0 at 2024-06-10 is BEFORE cutoff → excluded
      // v0.2.14 at 2024-06-20 is AFTER cutoff → included
      // v0.2.12 at 2024-06-10 is BEFORE cutoff → excluded
      final releases = _githubReleases([
        ('v39.0.0', false, 'Version 39', '2024-06-10T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-06-20T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
        ('v0.2.12', false, 'Old', '2024-06-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // v39.0.0 at 2024-06-10 → before cutoff → excluded!
      // v0.2.14 at 2024-06-20 → after cutoff → included
      // v0.2.12 at 2024-06-10 → before cutoff → excluded
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test(
        'falls back to version comparison when current version is not in releases list',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current version 0.2.13 is NOT in the list
      // Should fall back to version-based comparison
      final releases = _githubReleases([
        ('v0.2.16', false, 'Version 0.2.16', '2024-08-01T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-01T10:00:00Z'),
        ('v0.2.12', false, 'Version 0.2.12', '2024-06-01T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // Fallback: 0.2.16 and 0.2.14 > 0.2.13 → included
      // 0.2.12 < 0.2.13 → excluded
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 2);
      expect(notifier.state.availableVersions![0].version, '0.2.16');
      expect(notifier.state.availableVersions![1].version, '0.2.14');
    });

    test(
        'falls back to version comparison when current version has no published_at',
        () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.14",
    "body": "New version",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14"
  },
  {
    "tag_name": "v0.2.13",
    "body": "Current version (no published_at)",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.13"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // Current version 0.2.13 found but has no published_at → fallback
      // 0.2.14 > 0.2.13 → included
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
    });

    test('no update when no releases published after current version date',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.12', false, 'Older', '2024-06-10T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // All remaining releases published before or at the same time as current
      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test('pre-release toggle works with date-based filtering', () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.16-alpha', true, 'Alpha', '2024-08-01T10:00:00Z'),
        ('v0.2.15', false, 'Stable', '2024-07-20T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);
      notifier.state = notifier.state.copyWith(acceptPreRelease: false);

      await notifier.checkForUpdate();

      // availableVersions always includes all versions (pre-release + stable)
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 2);
      expect(notifier.state.availableVersions![0].version, '0.2.16-alpha');
      expect(notifier.state.availableVersions![0].isPreRelease, true);
      expect(notifier.state.availableVersions![1].version, '0.2.15');
      expect(notifier.state.availableVersions![1].isPreRelease, false);
      // Default selection is first stable version (v0.2.15)
      expect(notifier.state.selectedVersionIndex, 1);
      expect(notifier.state.latestVersion, '0.2.15');
    });

    test(
        'release at same timestamp as current version is excluded (isAfter exclusive)',
        () async {
      SharedPreferences.setMockInitialValues({});
      final releases = _githubReleases([
        ('v0.2.14', false, 'Same timestamp', '2024-06-15T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // v0.2.14 has the SAME timestamp as current (2024-06-15T10:00:00Z)
      // isAfter returns false for same timestamp → excluded
      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test(
        'non-current release without published_at falls back to version comparison in date mode',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current version 0.2.13 is found with published_at (date mode active).
      // v0.2.14 has NO published_at field → should fall back to version
      // comparison instead of being silently skipped.
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.14",
    "body": "No published_at",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14"
  },
  {
    "tag_name": "v0.2.13",
    "body": "Current with published_at",
    "published_at": "2024-06-15T10:00:00Z",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.13"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // v0.2.14 has no published_at → fallback to version comparison
      // 0.2.14 > 0.2.13 → included
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
      expect(notifier.state.availableVersions, isNotNull);
      expect(notifier.state.availableVersions!.length, 1);
    });

    test(
        'non-current release with unparseable published_at falls back to version comparison in date mode',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current version 0.2.13 is found with valid published_at (date mode).
      // v0.2.14 has an invalid published_at string that fails DateTime.tryParse.
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.14",
    "body": "Bad date",
    "published_at": "not-a-valid-date",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14"
  },
  {
    "tag_name": "v0.2.13",
    "body": "Current with published_at",
    "published_at": "2024-06-15T10:00:00Z",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.13"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // v0.2.14 has unparseable published_at → fallback to version comparison
      // 0.2.14 > 0.2.13 → included
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
      expect(notifier.state.availableVersions, isNotNull);
      expect(notifier.state.availableVersions!.length, 1);
    });

    test(
        'older release without published_at in date mode is excluded by version fallback',
        () async {
      SharedPreferences.setMockInitialValues({});
      // v0.2.12 is older than current 0.2.13 and has no published_at.
      // Date mode is active (current version found).
      // Fallback to version comparison: 0.2.12 < 0.2.13 → excluded
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.12",
    "body": "Older no date",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.12"
  },
  {
    "tag_name": "v0.2.13",
    "body": "Current with published_at",
    "published_at": "2024-06-15T10:00:00Z",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.13"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // 0.2.12 < 0.2.13 → excluded
      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test(
        'current version not in releases but same base version exists uses its date as cutoff',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current app version is "0.2.13-hotfix" (pre-release suffix).
      // Exact tag match fails but "v0.2.13" (same base) exists with published_at.
      // Should use v0.2.13's date as cutoff and include releases after it.
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.14",
    "prerelease": false,
    "published_at": "2024-07-20T10:00:00Z",
    "body": "Newer version",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14"
  },
  {
    "tag_name": "v0.2.13",
    "prerelease": false,
    "published_at": "2024-06-15T10:00:00Z",
    "body": "Current base version",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.13"
  },
  {
    "tag_name": "v39.0.0",
    "prerelease": false,
    "published_at": "2024-01-01T10:00:00Z",
    "body": "Old version line",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v39.0.0"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // v0.2.14 published after cutoff → included
      // v39.0.0 published before cutoff → excluded
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions, isNotNull);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test(
        'same-base version found without published_at falls back to version comparison',
        () async {
      SharedPreferences.setMockInitialValues({});
      // Current app version is "0.2.13-hotfix". The release with tag "v0.2.13"
      // (same base) exists but has no published_at. Since cutoffDate is null,
      // should fall back to version comparison.
      final dio = _createMockDioForList('''
[
  {
    "tag_name": "v0.2.14",
    "prerelease": false,
    "published_at": "2024-07-20T10:00:00Z",
    "body": "Newer version",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.14"
  },
  {
    "tag_name": "v0.2.13",
    "prerelease": false,
    "body": "Same base no published_at",
    "html_url": "https://github.com/JohnXu22786/Stroom/releases/tag/v0.2.13"
  }
]
''');
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // Same-base version (0.2.13) found but has no published_at → cutoffDate is null
      // Falls back to version comparison: 0.2.14 > 0.2.13 → included
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.latestVersion, '0.2.14');
      expect(notifier.state.availableVersions, isNotNull);
      expect(notifier.state.availableVersions!.length, 1);
    });
  });

  group('UpdateNotifier - CD-baked release time cutoff', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() {
      UpdateNotifier.debugAppVersionOverride = null;
      UpdateNotifier.debugAppReleaseTimeOverride = null;
    });

    test(
        'uses the CD-baked release time as cutoff even when the installed '
        'version is absent from the releases list', () async {
      // CD 构建把发布时间写进应用（appReleaseTime）。当前安装版本号
      // 0.2.13 甚至不在 release 列表中 —— 内置时间基准仍然有效。
      UpdateNotifier.debugAppReleaseTimeOverride = '2024-06-15T10:00:00Z';
      final releases = _githubReleases([
        ('v0.2.14', false, 'Version 0.2.14', '2024-06-20T10:00:00Z'),
        ('v39.0.0', false, 'Version 39', '2024-06-10T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // v39.0.0 发布于 cutoff 之前 → 排除；v0.2.14 发布于之后 → 包含
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test(
        'everything published after the baked time counts, including same-base hotfixes',
        () async {
      // 核心行为变化：有内置发布时间时，晚于该时间的同 base 版本
      // （hotfix）同样算新版本，由用户在更新面板中选择。
      UpdateNotifier.debugAppReleaseTimeOverride = '2024-06-15T10:00:00Z';
      final releases = _githubReleases([
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-20T10:00:00Z'),
        ('v0.2.13-hotfix', true, 'Hotfix', '2024-07-10T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // 自身（v0.2.13，发布时间 == cutoff）排除；hotfix 与 0.2.14 包含
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 2);
      // 按版本号降序：0.2.14 在前
      expect(notifier.state.availableVersions![0].version, '0.2.14');
      expect(notifier.state.availableVersions![1].version, '0.2.13-hotfix');
    });

    test('non-semver installed version still checks when a baked time exists',
        () async {
      // 回归：自定义构建版本（非 semver）原本会直接跳过检查；
      // 有内置发布时间时，时间基准足以判断新旧，检查应照常进行。
      UpdateNotifier.debugAppVersionOverride = 'dev';
      UpdateNotifier.debugAppReleaseTimeOverride = '2024-06-15T10:00:00Z';
      final releases = _githubReleases([
        ('v0.2.14', false, 'Version 0.2.14', '2024-06-20T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test('invalid baked time falls back to the release-list matching logic',
        () async {
      UpdateNotifier.debugAppReleaseTimeOverride = 'not-a-date';
      final releases = _githubReleases([
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-20T10:00:00Z'),
        ('v0.2.13', false, 'Current', '2024-06-15T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      // 回退到列表匹配：v0.2.13 提供 cutoff → v0.2.14 包含，自身排除
      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test('re-created release on the current tag is not offered as an update',
        () async {
      // 回归：同 tag 被删除后重建（GitHub 更新 published_at，晚于内置
      // 时间）时，版本号完全一致的 release 不得当作「更新」再次提示。
      // 只有真正的更新版本 v0.2.14 被包含。显式固定当前版本号，
      // 不依赖 appVersion 的编译期默认值。
      UpdateNotifier.debugAppVersionOverride = '0.2.13';
      UpdateNotifier.debugAppReleaseTimeOverride = '2024-06-15T10:00:00Z';
      final releases = _githubReleases([
        ('v0.2.13', false, 'Re-created current tag', '2024-07-25T10:00:00Z'),
        ('v0.2.14', false, 'Version 0.2.14', '2024-07-26T10:00:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test('current release with a v-prefixed installed version is not offered',
        () async {
      // A build from a v-prefixed tag can report the installed version as
      // "v0.2.13". The release list uses the normalized "0.2.13" version,
      // and its published_at can be later than the timestamp baked from the
      // release draft. The current release must still be excluded.
      UpdateNotifier.debugAppVersionOverride = 'v0.2.13';
      UpdateNotifier.debugAppReleaseTimeOverride = '2024-06-15T10:00:00Z';
      final releases = _githubReleases([
        ('v0.2.13', false, 'Current version', '2024-06-15T10:05:00Z'),
      ]);
      final notifier = UpdateNotifier(dio: _createMockDioForList(releases));

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, false);
      expect(notifier.state.availableVersions, isNull);
    });

    test(
        'baked time with explicit offset is normalized to UTC+0 before comparing',
        () async {
      // 写入端与 GitHub published_at 的时区来源可能不同：内置时间带
      // +08:00 偏移（2024-06-15T18:00+08:00 == 10:00 UTC），比对前必须
      // 统一转 UTC+0。10:30 UTC 之后 → 包含；09:30 UTC 之前 → 排除。
      UpdateNotifier.debugAppReleaseTimeOverride = '2024-06-15T18:00:00+08:00';
      final releases = _githubReleases([
        ('v0.2.14', false, 'Version 0.2.14', '2024-06-15T10:30:00Z'),
        ('v39.0.0', false, 'Version 39', '2024-06-15T09:30:00Z'),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 1);
      expect(notifier.state.availableVersions![0].version, '0.2.14');
    });

    test(
        'baked mode falls back to version comparison for releases without published_at',
        () async {
      // 内置时间存在时，个别 release 缺 published_at 走版本号回退：
      // 版本号更高 → 包含；更低 → 排除。GitHub 对已发布 release
      // 总是提供 published_at，此分支仅防御异常数据。
      UpdateNotifier.debugAppReleaseTimeOverride = '2024-06-15T10:00:00Z';
      final releases = _githubReleases([
        ('v0.2.14', false, 'Version 0.2.14', '2024-06-20T10:00:00Z'),
        ('v0.2.15', false, 'No date', ''),
        ('v0.2.12', false, 'Older no date', ''),
      ]);
      final dio = _createMockDioForList(releases);
      final notifier = UpdateNotifier(dio: dio);

      await notifier.checkForUpdate();

      expect(notifier.state.updateAvailable, true);
      expect(notifier.state.availableVersions!.length, 2);
      // 版本号降序：0.2.15（无日期，版本回退包含）在前，0.2.14（日期包含）在后
      expect(notifier.state.availableVersions![0].version, '0.2.15');
      expect(notifier.state.availableVersions![1].version, '0.2.14');
    });
  });

  group('UpdateNotifier - Cleanup downloaded file', () {
    late String tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir =
          Directory.systemTemp.createTempSync('stroom_test_cleanup_').path;
    });

    tearDown(() {
      try {
        Directory(tempDir).deleteSync(recursive: true);
      } catch (_) {}
    });

    test('cleanupDownloadedFile deletes the downloaded file when it exists',
        () async {
      final dio = Dio(BaseOptions());
      final notifier = UpdateNotifier(dio: dio);

      // Create a real file to clean up
      final testFile = File('$tempDir/test_cleanup.apk');
      await testFile.writeAsBytes([1, 2, 3]);
      expect(await testFile.exists(), true);

      notifier.state = UpdateState(
        downloadComplete: true,
        downloadedFilePath: testFile.path,
      );

      await notifier.cleanupDownloadedFile();

      expect(await testFile.exists(), false);
    });

    test('cleanupDownloadedFile handles non-existent file gracefully',
        () async {
      final dio = Dio(BaseOptions());
      final notifier = UpdateNotifier(dio: dio);

      notifier.state = UpdateState(
        downloadComplete: true,
        downloadedFilePath: '$tempDir/nonexistent_file.zip',
      );

      // Should not throw
      await notifier.cleanupDownloadedFile();
    });

    test('cleanupDownloadedFile handles null downloadedFilePath', () async {
      final dio = Dio(BaseOptions());
      final notifier = UpdateNotifier(dio: dio);

      // No downloadedFilePath set
      await notifier.cleanupDownloadedFile();
      // Should not throw
    });

    test('cleanupStaleInstallerFiles cleans up persisted file path', () async {
      // Set up SharedPreferences with a stored file path
      final testFile = File('$tempDir/stale_installer.exe');
      await testFile.writeAsBytes([1, 2, 3]);
      expect(await testFile.exists(), true);

      SharedPreferences.setMockInitialValues({
        'update_downloaded_file_path': testFile.path,
      });

      final dio = Dio(BaseOptions());
      final notifier = UpdateNotifier(dio: dio);

      await notifier.cleanupStaleInstallerFiles();

      // File should be deleted
      expect(await testFile.exists(), false);

      // SharedPreferences key should be removed
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('update_downloaded_file_path'), false);
    });

    test('cleanupStaleInstallerFiles removes unannounced foreground package',
        () async {
      UpdateNotifier.debugAppVersionOverride = '0.2.13';
      addTearDown(() => UpdateNotifier.debugAppVersionOverride = null);
      final testFile = File('$tempDir/foreground_update.zip');
      await testFile.writeAsBytes(_validUpdateZipBytes);
      SharedPreferences.setMockInitialValues({
        'update_downloaded_file_path': testFile.path,
        'update_download_attempt_id': 'foreground-attempt',
        'update_download_version': '0.2.14',
      });

      final notifier = UpdateNotifier(dio: Dio(BaseOptions()));
      await notifier.cleanupStaleInstallerFiles();

      expect(await testFile.exists(), false);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('update_downloaded_file_path'), false);
    });

    test('cleanupStaleInstallerFiles handles non-existent persisted path',
        () async {
      SharedPreferences.setMockInitialValues({
        'update_downloaded_file_path': '$tempDir/nonexistent_stale.zip',
      });

      final dio = Dio(BaseOptions());
      final notifier = UpdateNotifier(dio: dio);

      // Should not throw
      await notifier.cleanupStaleInstallerFiles();

      // Key should be removed even if file doesn't exist
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('update_downloaded_file_path'), false);
    });

    test('cleanupStaleInstallerFiles does nothing when no path is persisted',
        () async {
      SharedPreferences.setMockInitialValues({});

      final dio = Dio(BaseOptions());
      final notifier = UpdateNotifier(dio: dio);

      // Should not throw
      await notifier.cleanupStaleInstallerFiles();
    });

    test('downloadUpdate persists downloaded file path to SharedPreferences',
        () async {
      final dio = Dio(BaseOptions());
      dio.interceptors.add(InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody.fromBytes(_validUpdateZipBytes, 200),
            ),
          );
        },
      ));

      final notifier = UpdateNotifier(dio: dio);
      notifier.state = UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl:
            'https://github.com/JohnXu22786/Stroom/releases/download/v0.2.14/test_cleanup.zip',
        releaseNotes: '',
      );

      await notifier.downloadUpdate(downloadDir: tempDir);

      // File path should be persisted in SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      final persistedPath = prefs.getString('update_downloaded_file_path');
      expect(persistedPath, isNotNull);
      expect(persistedPath, isNotEmpty);
      expect(persistedPath, contains('test_cleanup.zip'));
    });
  });

  group('Pending Update Restart Flag', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      setPendingRestartInMemory(false);
    });

    test('hasPendingUpdateRestart returns false when flag is not set',
        () async {
      final result = await hasPendingUpdateRestart();
      expect(result, isFalse);
    });

    test('hasPendingUpdateRestart returns true when flag is set in prefs',
        () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(pendingUpdateRestartKey, true);

      final result = await hasPendingUpdateRestart();
      expect(result, isTrue);
    });

    test('clearPendingUpdateRestart removes the flag from prefs', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(pendingUpdateRestartKey, true);

      await clearPendingUpdateRestart();

      final result = await hasPendingUpdateRestart();
      expect(result, isFalse);
    });

    test('clearPendingUpdateRestart is idempotent when flag not set', () async {
      // Should not throw when flag is not in prefs
      await clearPendingUpdateRestart();
      final result = await hasPendingUpdateRestart();
      expect(result, isFalse);
    });

    test('hasPendingUpdateRestart handles null SharedPreferences gracefully',
        () async {
      // Even with empty SharedPreferences, no crash
      SharedPreferences.setMockInitialValues({'some_other_key': 'value'});
      final result = await hasPendingUpdateRestart();
      expect(result, isFalse);
    });
  });
}
