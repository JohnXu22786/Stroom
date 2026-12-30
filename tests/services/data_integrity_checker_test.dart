import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/data_integrity_checker.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/startup_data_validation_unavailable.dart';
import 'package:stroom/startup/startup_check_service.dart';
import 'package:stroom/utils/web_file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String appDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    AppStorage.resetCache();
    appDir = await AppStorage.directory;
  });

  tearDown(() async {
    DataIntegrityChecker.debugScanDirectoryForTesting = null;
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    // 清理本测试创建的脏数据文件
    for (final rel in [
      'synthesis/tasks.json',
      'catcatch/tasks.json',
      'background/tasks.json',
      'task_flows/flows.json',
      'task_flows/executions.json',
      'browser_cookies.json',
    ]) {
      final f = File(p.join(appDir, rel));
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  });

  group('DataIntegrityChecker', () {
    test('clean data reports no corruption', () async {
      SharedPreferences.setMockInitialValues({
        'conversations': '[]',
        'provider_entries': '[{"id":"a","type":"x","name":"n"}]',
        'data_format_versions': '{"chat":1}',
      });
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.hasCorruption, isFalse, reason: '${report.issues}');
    });

    test('corrupt conversations JSON is reported', () async {
      SharedPreferences.setMockInitialValues({
        'conversations': '{not-valid-json',
      });
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.hasCorruption, isTrue);
      final hit = report.corruptions
          .where((i) => i.message.contains('conversations'))
          .toList();
      expect(hit, isNotEmpty);
    });

    test(
      'checks persisted JSON syntax and semantics in one batch',
      () async {
        SharedPreferences.setMockInitialValues({
          'provider_entries': '[{"id":"","type":"llm","name":"p"}]',
          'conversations': '[{"id":1,"messages":"not-a-list"}]',
          'data_format_versions': 1,
        });
        await File(p.join(appDir, 'browser_cookies.json'))
            .writeAsString('{not-valid-json');
        var separateSemanticValidationStarted = false;
        final previousRunner = debugStartupIsolateRunnerForTesting;
        debugStartupIsolateRunnerForTesting = (computation) async {
          separateSemanticValidationStarted = true;
          return computation();
        };

        try {
          final report = await DataIntegrityChecker.checkCurrentData();
          final messages =
              report.corruptions.map((issue) => issue.message).toList();

          expect(
            messages,
            contains('provider_entries[0]: id 字段缺失或为空'),
          );
          expect(messages, contains('conversations[0]: id 字段缺失'));
          expect(
            messages,
            contains('conversations[0]: messages 字段不是合法列表'),
          );
          expect(messages.join('\n'), contains('browser_cookies.json 无法解析'));
          expect(
            separateSemanticValidationStarted,
            isFalse,
            reason:
                'semantic validation should consume the JSON batch parse result',
          );
        } finally {
          debugStartupIsolateRunnerForTesting = previousRunner;
        }
      },
    );

    test(
        'corrupt provider_entries structure is reported (as Map crash '
        'guard)', () async {
      SharedPreferences.setMockInitialValues({
        'provider_entries': '[{"id":123,"type":"x"}]', // id 非字符串
      });
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.hasCorruption, isTrue);
    });

    test('corrupt data_format_versions is reported', () async {
      SharedPreferences.setMockInitialValues({
        'data_format_versions': 'not-json{{{',
      });
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(
          report.corruptions
              .any((i) => i.message.contains('data_format_versions')),
          isTrue);
    });

    test('corrupt persisted web manifest is reported', () async {
      await WebFileStore.write(
        'manifest_database_data',
        Uint8List.fromList('{not-valid-json'.codeUnits),
      );

      final invalidJsonReport = await DataIntegrityChecker.checkCurrentData();
      expect(
        invalidJsonReport.corruptions.any((issue) => issue.part == 'media'),
        isTrue,
      );

      await WebFileStore.write('manifest_database_data', Uint8List(0));
      final emptyReport = await DataIntegrityChecker.checkCurrentData();

      expect(
        emptyReport.corruptions.any((issue) => issue.part == 'media'),
        isTrue,
        reason: 'a present empty manifest should not be treated as missing',
      );
    });

    test('corrupt synthesis/tasks.json is reported', () async {
      final f = File(p.join(appDir, 'synthesis', 'tasks.json'));
      await f.create(recursive: true);
      await f.writeAsString('[{broken');
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.corruptions.any((i) => i.message.contains('synthesis')),
          isTrue);
    });

    test('corrupt task_flows/executions.json is reported', () async {
      final f = File(p.join(appDir, 'task_flows', 'executions.json'));
      await f.create(recursive: true);
      await f.writeAsString('not json at all');
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.corruptions.any((i) => i.message.contains('executions')),
          isTrue);
    });

    test('corrupt browser_cookies.json is reported', () async {
      final f = File(p.join(appDir, 'browser_cookies.json'));
      await f.writeAsString('{oops');
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(
          report.corruptions.any((i) => i.message.contains('browser_cookies')),
          isTrue);
    });

    test('large startup JSON validation yields to the UI isolate', () async {
      final largeJson =
          '[${List<String>.filled(1000000, '"payload"').join(',')}]';
      SharedPreferences.setMockInitialValues({
        'data_format_versions': largeJson,
      });

      // Observe where decoding happens, independent of host scheduling delays.
      final probe = ReceivePort();
      final previousProbe = debugJsonBatchProbeForTesting;
      debugJsonBatchProbeForTesting = probe.sendPort;
      addTearDown(() {
        debugJsonBatchProbeForTesting = previousProbe;
        probe.close();
      });

      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.hasCorruption, isFalse, reason: '${report.issues}');
      final (parser, lengths) = await probe.first as (SendPort, List<int>);
      expect(lengths, contains(largeJson.length));
      expect(parser, isNot(Isolate.current.controlPort));
    });

    test('missing files are not corruption (fresh install)', () async {
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.hasCorruption, isFalse);
    });

    test('valid JSON in files is not corruption', () async {
      final f = File(p.join(appDir, 'catcatch', 'tasks.json'));
      await f.create(recursive: true);
      await f.writeAsString('[]');
      final report = await DataIntegrityChecker.checkCurrentData();
      expect(report.hasCorruption, isFalse);
    });

    test('unreadable directory storage blocks validation as retryable',
        () async {
      DirectoryMode.enabled = true;
      DataIntegrityChecker.debugScanDirectoryForTesting = (root) async {
        throw FileSystemException('permission denied', root);
      };

      await expectLater(
        DataIntegrityChecker.checkCurrentData(),
        throwsA(isA<StartupDataValidationUnavailable>()),
      );
    });

    test('unified directory storage is scanned once', () async {
      DirectoryMode.enabled = true;
      DirectoryMode.unified = true;
      final scannedRoots = <String>[];
      DataIntegrityChecker.debugScanDirectoryForTesting = (root) async {
        scannedRoots.add(root);
      };

      final report = await DataIntegrityChecker.checkCurrentData();

      expect(report.hasCorruption, isFalse);
      expect(scannedRoots, ['files', 'attachments']);
    });

    test('legacy directory storage keeps each root separate', () async {
      DirectoryMode.enabled = true;
      final scannedRoots = <String>[];
      DataIntegrityChecker.debugScanDirectoryForTesting = (root) async {
        scannedRoots.add(root);
      };

      final report = await DataIntegrityChecker.checkCurrentData();

      expect(report.hasCorruption, isFalse);
      expect(
        scannedRoots,
        ['pictures', 'videos', 'texts', 'tts_audio', 'attachments'],
      );
    });
  });
}
