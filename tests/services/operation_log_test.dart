import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/anki/apkg/apkg_importer.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/operation_log.dart';

void main() {
  late void Function(String? message, {int? wrapWidth}) previousDebugPrint;
  late List<String> lines;

  setUp(() {
    AppLogService.reset();
    AppLogService.disableFileLogging();
    lines = [];
    previousDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) lines.add(message);
    };
    OperationLog.resetForTesting();
  });

  tearDown(() {
    debugPrint = previousDebugPrint;
    AppLogService.reset();
    OperationLog.resetForTesting();
  });

  test(
    'writes safe lifecycle fields and permits a single terminal event',
    () async {
      final operation = OperationLog.start(
        OperationLogModule.backup,
        OperationLogAction.export,
      );
      operation.debug(OperationLogStage.copying);
      operation.success();
      operation.fail(StateError('should not be logged'));
      await Future<void>.delayed(Duration.zero);

      expect(lines, hasLength(3));
      expect(lines[0], contains('[INFO]'));
      expect(lines[0], contains('module=backup operation=export'));
      expect(lines[0], contains('stage=start'));
      expect(lines[0], contains('id=op-'));
      expect(lines[1], contains('[DEBUG]'));
      expect(lines[1], contains('stage=copying'));
      expect(lines[2], contains('[INFO]'));
      expect(lines[2], contains('result=success'));
      expect(lines[2], matches(RegExp(r'elapsed_ms=\d+')));
    },
  );

  test('exception details never appear in emitted error logs', () async {
    final operation = OperationLog.start(
      OperationLogModule.backup,
      OperationLogAction.export,
    );
    operation.fail(StateError('private-canary-value'));
    await Future<void>.delayed(Duration.zero);

    expect(lines.join('\n'), isNot(contains('private-canary-value')));
    expect(lines.join('\n'), contains('module=backup'));
    expect(lines.join('\n'), contains('error=state'));
    expect(lines.last, contains('[ERROR]'));
  });

  test('data operation labels remain fixed and error details stay private',
      () async {
    final operation = OperationLog.start(
      OperationLogModule.anki,
      OperationLogAction.ankiImport,
    );
    operation.debug(OperationLogStage.validating);
    operation.fail(StateError('/private/path/collection.anki2'));
    await Future<void>.delayed(Duration.zero);

    expect(lines, hasLength(3));
    expect(lines.first, contains('module=anki operation=ankiImport'));
    expect(lines[1], contains('stage=validating'));
    expect(lines.last, contains('result=failure'));
    expect(lines.last, contains('error=state'));
    expect(lines.join('\n'), isNot(contains('/private/path/collection.anki2')));
  });

  test('APKG importer logs a real failure without its source path', () async {
    const privatePath = '/private/path/import.canary.apkg';
    await expectLater(
      AnkiApkgImporter.import(privatePath),
      throwsA(isA<Exception>()),
    );
    await Future<void>.delayed(Duration.zero);

    expect(lines.first, contains('module=anki operation=ankiImport'));
    expect(lines.last, contains('result=failure'));
    expect(lines.join('\n'), isNot(contains(privatePath)));
  });

  test('provider persistence logs a real successful write', () async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final notifier = ProviderEntriesNotifier();
    await notifier.load();
    await notifier.addFirst(ProviderEntry(name: 'local-test'));
    await Future<void>.delayed(Duration.zero);

    expect(lines.any((line) => line.contains('module=storage')), isTrue);
    expect(lines.join('\n'), contains('operation=providerPersist'));
    expect(lines.join('\n'), contains('result=success'));
    expect(lines.join('\n'), isNot(contains('local-test')));
  });

  test('backup restore logs a real failure without its archive path', () async {
    final root = await Directory.systemTemp.createTemp('restore-log-test-');
    addTearDown(() => root.delete(recursive: true));
    final privatePath = '${root.path}/restore.canary.zip';

    await expectLater(
        BackupService.restoreBackup(privatePath), throwsA(anything));
    await Future<void>.delayed(Duration.zero);

    expect(lines.first, contains('module=backup operation=restore'));
    expect(lines.last, contains('result=failure'));
    expect(lines.last, isNot(contains(privatePath)));
  });

  test(
    'throttles repeated events per operation and preserves concurrent events',
    () async {
      final first = OperationLog.start(
        OperationLogModule.backup,
        OperationLogAction.export,
      );
      final second = OperationLog.start(
        OperationLogModule.backup,
        OperationLogAction.export,
      );
      first.warn(OperationLogStage.retry, error: Exception());
      first.warn(OperationLogStage.retry, error: Exception());
      second.warn(OperationLogStage.retry, error: Exception());
      await Future<void>.delayed(Duration.zero);

      final retryEvents = lines.where((line) => line.contains('stage=retry'));
      expect(lines.where((line) => line.contains('stage=start')), hasLength(2));
      expect(retryEvents, hasLength(2));
      expect(retryEvents.every((line) => line.contains('[WARN]')), isTrue);
    },
  );

  test(
    'preserves distinct concurrent lifecycle pairs and same-kind failures',
    () async {
      final first = OperationLog.start(
        OperationLogModule.backup,
        OperationLogAction.export,
      );
      final second = OperationLog.start(
        OperationLogModule.backup,
        OperationLogAction.export,
      );
      first.fail(StateError('first private detail'));
      second.fail(StateError('second private detail'));
      first.debug(OperationLogStage.copying);
      second.warn(OperationLogStage.retry);
      await Future<void>.delayed(Duration.zero);

      final starts = lines.where((line) => line.contains('stage=start'));
      final failures = lines.where((line) => line.contains('result=failure'));
      expect(starts, hasLength(2));
      expect(failures, hasLength(2));
      final startIds = starts.map(
        (line) => RegExp(r'id=(op-\d+)').firstMatch(line)![1],
      );
      final failureIds = failures.map(
        (line) => RegExp(r'id=(op-\d+)').firstMatch(line)![1],
      );
      expect(startIds.toSet(), hasLength(2));
      expect(failureIds.toSet(), startIds.toSet());
      expect(failures.every((line) => line.contains('error=state')), isTrue);
      expect(lines.where((line) => line.contains('stage=copying')), isEmpty);
      expect(lines.where((line) => line.contains('stage=retry')), isEmpty);
      expect(lines.join('\n'), isNot(contains('private detail')));
    },
  );

  test('ignores nonterminal events after terminal completion', () async {
    final operation = OperationLog.start(
      OperationLogModule.backup,
      OperationLogAction.export,
    );
    operation.cancel();
    operation.debug(OperationLogStage.copying);
    operation.warn(OperationLogStage.retry);
    await Future<void>.delayed(Duration.zero);

    expect(lines, hasLength(2));
    expect(lines.last, contains('result=cancelled'));
  });

  test('contains synchronous and asynchronous logger failures', () async {
    debugPrint = (message, {wrapWidth}) {
      throw StateError('logger failed');
    };
    final operation = OperationLog.start(
      OperationLogModule.backup,
      OperationLogAction.export,
    );
    operation.fail(Exception('business failure'));
    await Future<void>.delayed(Duration.zero);
    expect(() => operation.success(), returnsNormally);
  });
}
