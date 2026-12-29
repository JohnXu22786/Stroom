import '../support/directory_fixtures.dart';

import 'dart:async';

import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/task_references.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/ocr_batch_execution.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/ocr_result_saver.dart';
import 'package:stroom/services/ocr_service.dart';
import 'package:stroom/services/ocr_task_runner.dart';
import 'package:stroom/utils/text_manifest.dart';

const _config = OcrConfig(
  host: 'https://ocr.test/chat',
  apiKey: 'opaque-test-api-secret-83',
);

class _ControlledAdapter implements HttpClientAdapter {
  final requested = Completer<RequestOptions>();
  final response = Completer<ResponseBody>();
  bool closed = false;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    calls++;
    if (!requested.isCompleted) requested.complete(options);
    // Deliberately permit a late response; the token must fence saving.
    return response.future;
  }

  void succeed({String finishReason = 'stop'}) => response.complete(
        ResponseBody.fromString(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'owned text'},
                'finish_reason': finishReason,
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
            'x-request-id': ['req-ocr-123'],
          },
        ),
      );

  @override
  void close({bool force = false}) => closed = true;
}

class _OutOfOrderAdapter implements HttpClientAdapter {
  final List<int> requestedImageIds = [];
  final Map<int, RequestOptions> requestOptionsByImageId = {};
  final Map<int, Completer<ResponseBody>> _responses = {};
  final firstRequest = Completer<void>();
  final twoRequests = Completer<void>();
  final threeRequests = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final body = options.data as Map;
    final content = (body['messages'] as List)[1]['content'] as List;
    final dataUri = content.first['image_url']['url'] as String;
    final imageId =
        base64Decode(dataUri.substring(dataUri.indexOf(',') + 1)).first;
    requestedImageIds.add(imageId);
    requestOptionsByImageId[imageId] = options;
    if (requestedImageIds.length == 1 && !firstRequest.isCompleted) {
      firstRequest.complete();
    }
    if (requestedImageIds.length == 2 && !twoRequests.isCompleted) {
      twoRequests.complete();
    }
    if (requestedImageIds.length == 3 && !threeRequests.isCompleted) {
      threeRequests.complete();
    }
    return _responses.putIfAbsent(imageId, Completer<ResponseBody>.new).future;
  }

  void complete(
    int imageId, {
    required String text,
    int statusCode = 200,
    String finishReason = 'stop',
  }) {
    final data = statusCode >= 400
        ? {
            'error': {'message': text},
          }
        : {
            'choices': [
              {
                'message': {'content': text},
                'finish_reason': finishReason,
              },
            ],
          };
    _responses[imageId]!.complete(
      ResponseBody.fromString(
        jsonEncode(data),
        statusCode,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  useTestDirectories();
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late BackgroundTaskNotifier notifier;
  late Locale locale;
  late _ControlledAdapter adapter;
  late OcrTaskRunner runner;
  late String id;
  late Uint8List input;
  late Map<String, dynamic> typeConfig;
  int saves = 0;
  Completer<void>? writeGate;
  bool failNextFileWrite = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    directory = await Directory.systemTemp.createTemp('ocr_owned_');
    BackgroundTaskNotifier.debugStorageDirectoryOverride = directory.path;
    locale = const Locale('zh', 'CN');
    notifier = BackgroundTaskNotifier(
      localizationsResolver: () => lookupAppLocalizations(locale),
    );
    id = notifier.addTask(type: BackgroundTaskType.ocr, title: 'owned');
    adapter = _ControlledAdapter();
    saves = 0;
    writeGate = null;
    failNextFileWrite = false;
    input = Uint8List.fromList([1, 2, 3]);
    typeConfig = {'userInstruction': 'original'};
    await TextManifest.addFolder('captured folder');
    beforeTextWrite = (name, bytes) async {
      saves++;
      await writeGate?.future;
      if (failNextFileWrite) {
        failNextFileWrite = false;
        throw const FileSystemException('injected text write failure');
      }
    };
    runner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config.copyWith(typeConfig: typeConfig),
      images: [(input, 'png')],
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = adapter,
      ),
      onSaved: () {},
    );
  });

  tearDown(() async {
    ManifestDatabase.beforeWebDataSaveForTesting = null;
    if (notifier.mounted) notifier.dispose();
    await notifier.pendingPersistence;
    BackgroundTaskNotifier.debugStorageDirectoryOverride = null;
    await directory.delete(recursive: true);
  });

  test(
    'mutating bytes read from images does not change the submitted image',
    () async {
      runner.images[0].$1[0] = 99;

      final running = runner.run();
      final request = await adapter.requested.future;
      final body = request.data as Map;
      final content = (body['messages'] as List)[1]['content'] as List;
      expect(content[0]['image_url']['url'], 'data:image/png;base64,AQID');

      adapter.succeed();
      await running;
    },
  );

  test(
    'joint request-size failures are localized and redact credentials',
    () async {
      locale = const Locale('fr', 'FR');
      final strings = lookupAppLocalizations(locale);
      final config = _config.copyWith(requestSizeBudgetBytes: 1);
      final measuringService = OcrService(config: config);
      final encodedBytes = measuringService.encodedRequestSizeBytes(
        imageBytesList: [(input, 'png')],
      );
      measuringService.close();
      final sizeRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: config,
        images: [(input, 'png')],
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        ),
        onSaved: () {},
      );

      await sizeRunner.run();

      final detail = strings.bgTaskOcrRequestSizeExceeded(encodedBytes, 1);
      expect(notifier.state.single.error, contains(detail));
      expect(notifier.state.single.error, isNot(contains(_config.apiKey)));
      expect(notifier.state.single.steps.first.error, contains(detail));
      expect(adapter.calls, 0, reason: 'size rejection must remain preflight');
      expect(saves, 0);
    },
  );

  test(
    'per-image request-size failures are localized and redact credentials',
    () async {
      locale = const Locale('fr', 'FR');
      final strings = lookupAppLocalizations(locale);
      final config = _config.copyWith(requestSizeBudgetBytes: 1);
      final measuringService = OcrService(config: config);
      final encodedBytes = measuringService.encodedRequestSizeBytes(
        imageBytesList: [(input, 'png')],
      );
      measuringService.close();
      final sizeRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: config,
        images: [(input, 'png')],
        executionMode: OcrBatchMode.perImage,
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        ),
        onSaved: () {},
      );

      await sizeRunner.run();

      final detail = strings.bgTaskOcrRequestSizeExceeded(encodedBytes, 1);
      final summary = strings.bgTaskOcrIncompleteError(
        strings.bgTaskOcrPagesIncomplete(strings.bgTaskOcrPageFailed('1')),
      );
      expect(notifier.state.single.error, summary);
      expect(notifier.state.single.error, isNot(contains(_config.apiKey)));
      expect(
        notifier.state.single.ocrPageOutcomes.single.error,
        contains(detail),
      );
      expect(adapter.calls, 0, reason: 'size rejection must remain preflight');
      expect(saves, 0);
    },
  );

  test(
    'incomplete OCR waits for failed folder move before storing result',
    () async {
      DirectoryMode.enabled = true;
      addTearDown(() {
        DirectoryMode.enabled = false;
        DirectoryMode.prepareChange = null;
      });
      notifier.setRetryData(id, {'saveFolder': 'captured folder'});
      final run = runner.run();
      await adapter.requested.future;
      DirectoryMode.prepareChange = (root, from, to) async {
        final change = TaskReferences(root, from, to);
        DirectoryMode.rollback = change.rollback;
        await notifier.updateReferences(change);
        adapter.succeed(finishReason: 'length');
        await Future<void>.delayed(const Duration(milliseconds: 50));
      };
      await expectLater(
        DirectoryMode.change<void>(
          'texts',
          'captured folder',
          'taken',
          () async => throw StateError('conflict'),
        ),
        throwsStateError,
      );
      await run;
      final task = notifier.taskById(id)!;
      expect(task.resultIsComplete, isFalse);
      expect(task.resultFolder, 'captured folder');
      expect(task.retryData?['saveFolder'], 'captured folder');
    },
  );

  test('owned runner snapshots input and duplicate run submits only once',
      () async {
    input[0] = 99;
    typeConfig['userInstruction'] = 'changed';
    final first = runner.run();
    final second = runner.run();
    final request = await adapter.requested.future;
    final body = request.data as Map;
    final content = (body['messages'] as List)[1]['content'] as List;
    expect(content[0]['image_url']['url'], 'data:image/png;base64,AQID');
    expect(content[1]['text'], 'original');
    adapter.succeed();
    await Future.wait([first, second]);
    expect(adapter.calls, 1);
    expect(saves, 1);
    expect(notifier.state.single.status, TaskStatus.completed);
    final completedTask = notifier.state.single;
    expect(completedTask.rawRequest?['host'], 'ocr.test');
    expect(completedTask.rawRequest?['imageCount'], 1);
    expect(completedTask.rawRequest?['imageBytes'], 3);
    expect(completedTask.rawRequest?['durationMs'], isA<int>());
    expect(completedTask.rawRequest?.containsKey('body'), isFalse);
    expect(completedTask.rawResponse?['statusCode'], 200);
    expect(completedTask.rawResponse?['finishReason'], 'stop');
    expect(completedTask.rawResponse?['requestId'], 'req-ocr-123');
    expect(completedTask.rawResponse?['durationMs'], isA<int>());
    await notifier.pendingPersistence;
    final persistedFile = File(
      '${directory.path}${Platform.pathSeparator}background${Platform.pathSeparator}tasks.json',
    );
    final persistedTask = (jsonDecode(
      await persistedFile.readAsString(),
    ) as List)
        .cast<Map<String, dynamic>>()
        .single;
    final persistedDiagnostics = jsonEncode(persistedTask);
    expect(persistedTask['status'], 'completed');
    expect(persistedTask['steps'], isNotEmpty);
    expect(persistedTask.containsKey('rawRequest'), isFalse);
    expect(persistedTask.containsKey('rawResponse'), isFalse);
    expect(persistedDiagnostics, isNot(contains('req-ocr-123')));
    expect(persistedDiagnostics, isNot(contains('opaque-test-api-secret-83')));
    expect(persistedDiagnostics, isNot(contains('data:image')));
    expect(persistedDiagnostics, isNot(contains('choices')));
    expect((await TextManifest.loadRecords()).single.folder, 'captured folder');
    expect(adapter.closed, isTrue);
  });

  test(
    'reentrant run from notifier listener submits and saves only once',
    () async {
      var reentered = false;
      Future<void>? reentrantRun;
      notifier.addListener((_) {
        if (reentered) return;
        reentered = true;
        reentrantRun = runner.run();
      });

      final running = runner.run();
      await adapter.requested.future;
      adapter.succeed();
      await running;
      await reentrantRun;

      expect(adapter.calls, 1);
      expect(saves, 1);
    },
  );

  test(
    'joint mode remains the default and sends every image in one request',
    () async {
      final jointRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config,
        images: [
          (Uint8List.fromList([1]), 'png'),
          (Uint8List.fromList([2]), 'png'),
        ],
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        ),
        onSaved: () {},
      );

      final running = jointRunner.run();
      final request = await adapter.requested.future;
      final content =
          ((request.data as Map)['messages'] as List)[1]['content'] as List;
      expect(content, hasLength(2));
      adapter.succeed();
      await running;
      expect(adapter.calls, 1);
    },
  );

  test('per-image outcomes retain page order when requests finish out of order',
      () async {
    final outOfOrderAdapter = _OutOfOrderAdapter();
    final pageRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
        (Uint8List.fromList([3]), 'png'),
      ],
      imageNames: ['first.png', 'second.png', 'third.png'],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 2,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = outOfOrderAdapter,
      ),
      onSaved: () {},
    );

    final running = pageRunner.run();
    await outOfOrderAdapter.twoRequests.future.timeout(
      const Duration(seconds: 2),
    );
    outOfOrderAdapter.complete(2, text: 'failed page', statusCode: 500);
    await outOfOrderAdapter.threeRequests.future.timeout(
      const Duration(seconds: 2),
    );
    outOfOrderAdapter.complete(3, text: 'third page text');
    outOfOrderAdapter.complete(1, text: 'first page text');
    await running;

    final task = notifier.state.single;
    expect(outOfOrderAdapter.requestedImageIds, [1, 2, 3]);
    expect(task.status, TaskStatus.failed);
    expect(task.resultIsComplete, isFalse);
    expect(task.result, contains('--- 第 1 张图片：first.png ---'));
    expect(task.result, contains('--- 第 3 张图片：third.png ---'));
    expect(
      task.result!.indexOf('first page text'),
      lessThan(task.result!.indexOf('third page text')),
    );
    expect(task.ocrPageOutcomes.map((outcome) => outcome.status), [
      OcrPageOutcomeStatus.succeeded,
      OcrPageOutcomeStatus.failed,
      OcrPageOutcomeStatus.succeeded,
    ]);
    expect(task.error, contains('第 2 张'));

    await notifier.pendingPersistence;
    final persistedFile = File(
      '${directory.path}${Platform.pathSeparator}background${Platform.pathSeparator}tasks.json',
    );
    final persistedTask = (jsonDecode(
      await persistedFile.readAsString(),
    ) as List)
        .cast<Map<String, dynamic>>()
        .single;
    final restoredTask = BackgroundTask.fromMap(persistedTask);
    expect(restoredTask.ocrPageOutcomes.map((outcome) => outcome.imageIndex), [
      0,
      1,
      2,
    ]);
    expect(restoredTask.ocrPageOutcomes.map((outcome) => outcome.status), [
      OcrPageOutcomeStatus.succeeded,
      OcrPageOutcomeStatus.failed,
      OcrPageOutcomeStatus.succeeded,
    ]);
  });

  test('per-image finish reasons cannot persist a credential', () async {
    const apiKey = 'provider-secret-echoed-as-finish-reason';
    final credentialAdapter = _OutOfOrderAdapter();
    final emittedSnapshots = <String>[];
    final incompleteOutcomePublished = Completer<void>();
    notifier.addListener((tasks) {
      if (tasks.isNotEmpty) {
        emittedSnapshots.add(jsonEncode(tasks.single.toMap()));
        if (!incompleteOutcomePublished.isCompleted &&
            tasks.single.ocrPageOutcomes.any(
              (outcome) => outcome.status == OcrPageOutcomeStatus.incomplete,
            )) {
          incompleteOutcomePublished.complete();
        }
      }
    }, fireImmediately: false);
    final credentialRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config.copyWith(apiKey: apiKey),
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
      ],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 2,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = credentialAdapter,
      ),
      onSaved: () {},
    );

    final running = credentialRunner.run();
    await credentialAdapter.twoRequests.future.timeout(
      const Duration(seconds: 2),
    );
    credentialAdapter.complete(1, text: 'partial text', finishReason: apiKey);
    await incompleteOutcomePublished.future.timeout(const Duration(seconds: 2));

    expect(
      emittedSnapshots.any((snapshot) => snapshot.contains(apiKey)),
      isFalse,
      reason: 'page outcomes are emitted before terminal error sanitization',
    );
    await notifier.pendingPersistence;
    final persistedFile = File(
      '${directory.path}${Platform.pathSeparator}background${Platform.pathSeparator}tasks.json',
    );
    expect(await persistedFile.readAsString(), isNot(contains(apiKey)));

    credentialAdapter.complete(2, text: 'complete page');
    await running;
    await notifier.pendingPersistence;

    expect(await persistedFile.readAsString(), isNot(contains(apiKey)));
    expect(
      notifier.state.single.ocrPageOutcomes.first.error,
      contains('unknown'),
    );
  });

  test('per-image result headings follow the current English locale', () async {
    locale = const Locale('en', 'US');
    final englishAdapter = _OutOfOrderAdapter();
    final pageRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
      ],
      imageNames: ['scan.png', '  '],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 2,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = englishAdapter,
      ),
      onSaved: () {},
    );

    final running = pageRunner.run();
    await englishAdapter.twoRequests.future.timeout(const Duration(seconds: 2));
    englishAdapter.complete(1, text: 'first page text');
    englishAdapter.complete(2, text: 'second page text');
    await running;

    expect(
      notifier.state.single.result,
      '--- Image 1: scan.png ---\nfirst page text\n\n'
      '--- Image 2 ---\nsecond page text',
    );
    expect(notifier.state.single.result, isNot(contains('第 ')));
  });

  test('failed empty per-image batch stays incomplete', () async {
    final emptyFailedAdapter = _OutOfOrderAdapter();
    var partialSaveWrites = 0;
    beforeTextWrite = (_, _) async {
      partialSaveWrites++;
    };

    final emptyFailedRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
      ],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 2,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = emptyFailedAdapter,
      ),
      onSaved: () {},
    );

    final running = emptyFailedRunner.run();
    await emptyFailedAdapter.twoRequests.future.timeout(
      const Duration(seconds: 2),
    );
    emptyFailedAdapter.complete(1, text: '', statusCode: 500);
    emptyFailedAdapter.complete(2, text: '', statusCode: 500);
    await running;

    final task = notifier.state.single;
    expect(task.status, TaskStatus.failed);
    expect(task.result, '');
    expect(task.resultIsComplete, isFalse);
    expect(task.error, contains('结果不完整'));
    expect(task.steps[3].status, BgStepStatus.failed);
    expect(task.ocrPageOutcomes.map((outcome) => outcome.status), [
      OcrPageOutcomeStatus.failed,
      OcrPageOutcomeStatus.failed,
    ]);

    final saver = OcrResultSaver(
      taskId: id,
      notifier: notifier,
      title: 'owned',
      folder: 'captured folder',
      onSaved: () {},
    );
    await expectLater(
      saver.retryTaskResult(allowPartial: true),
      throwsA(isA<StateError>()),
    );

    expect(partialSaveWrites, 0);
    expect(await TextManifest.loadRecords(), isEmpty);
    expect(notifier.state.single.status, TaskStatus.failed);
    expect(notifier.state.single.downloadedFilePath, isNull);
  });

  test(
    'queued per-image requests prevent aggregate stages from completing',
    () async {
      final stagedAdapter = _OutOfOrderAdapter();
      final parsingWithQueuedPage = Completer<List<BgTaskStep>>();
      notifier.addListener((tasks) {
        final task = tasks.single;
        if (!parsingWithQueuedPage.isCompleted &&
            task.ocrPageOutcomes.length == 2 &&
            task.ocrPageOutcomes[0].status == OcrPageOutcomeStatus.running &&
            task.ocrPageOutcomes[1].status == OcrPageOutcomeStatus.pending &&
            task.steps[3].status == BgStepStatus.running) {
          parsingWithQueuedPage.complete(List.unmodifiable(task.steps));
        }
      }, fireImmediately: false);
      final stagedRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config,
        images: [
          (Uint8List.fromList([1]), 'png'),
          (Uint8List.fromList([2]), 'png'),
        ],
        executionMode: OcrBatchMode.perImage,
        perImageConcurrency: 1,
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = stagedAdapter,
        ),
        onSaved: () {},
      );

      final running = stagedRunner.run();
      await stagedAdapter.firstRequest.future.timeout(
        const Duration(seconds: 2),
      );
      stagedAdapter.complete(1, text: 'first page');
      final stepsWhileSecondPageIsQueued = await parsingWithQueuedPage.future
          .timeout(const Duration(seconds: 2));
      await stagedAdapter.twoRequests.future.timeout(
        const Duration(seconds: 2),
      );
      stagedAdapter.complete(2, text: 'second page');
      await running;

      expect(stepsWhileSecondPageIsQueued[1].status, BgStepStatus.pending);
      expect(notifier.state.single.status, TaskStatus.completed);
      expect(
        notifier.state.single.steps.map((step) => step.status),
        everyElement(BgStepStatus.completed),
      );
    },
  );

  test('concurrent per-image requests keep upload progress visible', () async {
    final progressAdapter = _OutOfOrderAdapter();
    final progressRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
      ],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 2,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = progressAdapter,
      ),
      onSaved: () {},
    );

    final running = progressRunner.run();
    await progressAdapter.twoRequests.future.timeout(
      const Duration(seconds: 2),
    );

    progressAdapter.requestOptionsByImageId[1]!.onSendProgress!(10, 10);
    expect(notifier.state.single.steps[2].running, isTrue);

    progressAdapter.requestOptionsByImageId[2]!.onSendProgress!(5, 10);
    final uploadStep = notifier.state.single.steps[1];
    expect(uploadStep.running, isTrue);
    expect(uploadStep.label, contains('第 2/2 张图片'));

    progressAdapter.complete(1, text: 'first page text');
    progressAdapter.complete(2, text: 'second page text');
    await running;
    expect(notifier.state.single.status, TaskStatus.completed);
  });

  test('per-image upload label resets after upload completes', () async {
    final progressAdapter = _OutOfOrderAdapter();
    final progressRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
      ],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 1,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = progressAdapter,
      ),
      onSaved: () {},
    );

    final running = progressRunner.run();
    await progressAdapter.firstRequest.future.timeout(
      const Duration(seconds: 2),
    );

    final request = progressAdapter.requestOptionsByImageId[1]!;
    request.onSendProgress!(10, 10);

    expect(notifier.state.single.steps[2].running, isTrue);
    expect(notifier.state.single.steps[1].label, '上传图片');

    progressAdapter.complete(1, text: 'page text');
    await running;
  });

  test('service setup failure terminalizes the running page outcome', () async {
    var serviceCreations = 0;
    final setupFailurePublished = Completer<void>();
    notifier.addListener((tasks) {
      if (!setupFailurePublished.isCompleted &&
          tasks.single.ocrPageOutcomes.length == 2 &&
          tasks.single.ocrPageOutcomes[1].status ==
              OcrPageOutcomeStatus.failed) {
        setupFailurePublished.complete();
      }
    }, fireImmediately: false);
    final setupFailureRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
      ],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 2,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) {
        serviceCreations++;
        if (serviceCreations == 2) {
          throw StateError('injected service setup failure');
        }
        return OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        );
      },
      onSaved: () {},
    );

    final running = setupFailureRunner.run();
    final request = await adapter.requested.future;
    await setupFailurePublished.future;

    request.onSendProgress!(10, 10);
    final stepsDuringOtherPageRequest = notifier.state.single.steps;
    expect(stepsDuringOtherPageRequest[1].status, BgStepStatus.pending);
    expect(stepsDuringOtherPageRequest[2].status, BgStepStatus.running);

    adapter.succeed();
    await running;

    final task = notifier.state.single;
    expect(task.status, TaskStatus.failed);
    expect(task.ocrPageOutcomes[0].status, OcrPageOutcomeStatus.succeeded);
    expect(task.ocrPageOutcomes[1].status, OcrPageOutcomeStatus.failed);
    expect(
      task.ocrPageOutcomes.every(
        (outcome) =>
            outcome.status != OcrPageOutcomeStatus.running &&
            outcome.status != OcrPageOutcomeStatus.pending,
      ),
      isTrue,
    );
    expect(task.steps[1].status, isNot(BgStepStatus.completed));
    expect(task.steps[2].status, isNot(BgStepStatus.completed));
  });

  test(
    'pre-upload per-image failure does not complete later aggregate stages',
    () async {
      final failedBeforeUploadAdapter = _OutOfOrderAdapter();
      final failedBeforeUploadRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config,
        images: [
          (Uint8List.fromList([1]), 'png'),
          (Uint8List.fromList([2]), 'png'),
        ],
        executionMode: OcrBatchMode.perImage,
        perImageConcurrency: 1,
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = failedBeforeUploadAdapter,
        ),
        onSaved: () {},
      );

      final running = failedBeforeUploadRunner.run();
      await failedBeforeUploadAdapter.firstRequest.future.timeout(
        const Duration(seconds: 2),
      );
      // The adapter leaves this failed request's upload-progress callback
      // untouched, so the page never advances past its initial stage.
      failedBeforeUploadAdapter.complete(
        1,
        text: 'pre-upload failure',
        statusCode: 500,
      );
      await failedBeforeUploadAdapter.twoRequests.future.timeout(
        const Duration(seconds: 2),
      );
      failedBeforeUploadAdapter.requestOptionsByImageId[2]!.onSendProgress!(
        10,
        10,
      );
      failedBeforeUploadAdapter.complete(2, text: 'succeeded page');
      await running;

      final task = notifier.state.single;
      expect(task.ocrPageOutcomes[0].status, OcrPageOutcomeStatus.failed);
      expect(task.ocrPageOutcomes[1].status, OcrPageOutcomeStatus.succeeded);
      expect(task.steps[1].status, isNot(BgStepStatus.completed));
      expect(task.steps[2].status, isNot(BgStepStatus.completed));
    },
  );

  test('out-of-order page success preserves failure diagnostics', () async {
    final diagnosticsAdapter = _OutOfOrderAdapter();
    final failedPagePublished = Completer<void>();
    notifier.addListener((tasks) {
      if (!failedPagePublished.isCompleted &&
          tasks.single.ocrPageOutcomes.any(
            (outcome) => outcome.status == OcrPageOutcomeStatus.failed,
          )) {
        failedPagePublished.complete();
      }
    }, fireImmediately: false);
    final diagnosticRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
      ],
      executionMode: OcrBatchMode.perImage,
      perImageConcurrency: 2,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = diagnosticsAdapter,
      ),
      onSaved: () {},
    );

    final running = diagnosticRunner.run();
    await diagnosticsAdapter.twoRequests.future.timeout(
      const Duration(seconds: 2),
    );
    diagnosticsAdapter.complete(
      2,
      text: 'failed page response',
      statusCode: 500,
    );
    await failedPagePublished.future.timeout(const Duration(seconds: 2));
    diagnosticsAdapter.complete(1, text: 'successful page response');
    await running;

    final task = notifier.state.single;
    expect(task.status, TaskStatus.failed);
    expect(task.rawResponse?['statusCode'], 500);
  });

  test(
    'request failure diagnostics take precedence over incomplete pages',
    () async {
      final diagnosticsAdapter = _OutOfOrderAdapter();
      final incompletePagePublished = Completer<void>();
      notifier.addListener((tasks) {
        if (!incompletePagePublished.isCompleted &&
            tasks.single.ocrPageOutcomes.any(
              (outcome) => outcome.status == OcrPageOutcomeStatus.incomplete,
            )) {
          incompletePagePublished.complete();
        }
      }, fireImmediately: false);
      final diagnosticRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config,
        images: [
          (Uint8List.fromList([1]), 'png'),
          (Uint8List.fromList([2]), 'png'),
        ],
        executionMode: OcrBatchMode.perImage,
        perImageConcurrency: 2,
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = diagnosticsAdapter,
        ),
        onSaved: () {},
      );

      final running = diagnosticRunner.run();
      await diagnosticsAdapter.twoRequests.future.timeout(
        const Duration(seconds: 2),
      );
      diagnosticsAdapter.complete(
        1,
        text: 'incomplete page response',
        finishReason: 'length',
      );
      await incompletePagePublished.future.timeout(const Duration(seconds: 2));
      expect(
        notifier.state.single.ocrPageOutcomes.first.error,
        contains('length'),
      );
      diagnosticsAdapter.complete(
        2,
        text: 'failed page response',
        statusCode: 500,
      );
      await running;

      expect(notifier.state.single.status, TaskStatus.failed);
      expect(notifier.state.single.rawResponse?['statusCode'], 500);
    },
  );

  test('retry reuses completed pages and requests only failed pages', () async {
    final retryRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [
        (Uint8List.fromList([1]), 'png'),
        (Uint8List.fromList([2]), 'png'),
      ],
      imageNames: ['first.png', 'second.png'],
      executionMode: OcrBatchMode.perImage,
      initialPageOutcomes: [
        const OcrPageOutcome(
          imageIndex: 0,
          status: OcrPageOutcomeStatus.succeeded,
          text: 'retained first page',
        ),
        const OcrPageOutcome(
          imageIndex: 1,
          status: OcrPageOutcomeStatus.failed,
          error: 'temporary failure',
        ),
      ],
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = adapter,
      ),
      onSaved: () {},
    );

    final running = retryRunner.run();
    final request = await adapter.requested.future;
    final content =
        ((request.data as Map)['messages'] as List)[1]['content'] as List;
    expect(content.single['image_url']['url'], 'data:image/png;base64,Ag==');
    adapter.succeed();
    await running;

    expect(adapter.calls, 1);
    expect(notifier.state.single.status, TaskStatus.completed);
    expect(notifier.state.single.result, contains('retained first page'));
    expect(notifier.state.single.result, contains('owned text'));
  });

  test(
    'canceling per-image work prevents queued requests from starting',
    () async {
      final queuedRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config,
        images: [
          (Uint8List.fromList([1]), 'png'),
          (Uint8List.fromList([2]), 'png'),
          (Uint8List.fromList([3]), 'png'),
        ],
        executionMode: OcrBatchMode.perImage,
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        ),
        onSaved: () {},
      );

      final running = queuedRunner.run();
      final request = await adapter.requested.future;
      notifier.cancelTask(id);
      expect(request.cancelToken!.isCancelled, isTrue);
      adapter.succeed();
      await running;

      expect(adapter.calls, 1);
      expect(saves, 0);
      expect(
        notifier.state.single.ocrPageOutcomes.every(
          (outcome) =>
              outcome.status != OcrPageOutcomeStatus.pending &&
              outcome.status != OcrPageOutcomeStatus.running,
        ),
        isTrue,
      );
    },
  );

  test(
    'a late cancelled runner cannot publish into a same-ID replacement',
    () async {
      final staleRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config,
        images: [(input, 'png')],
        executionMode: OcrBatchMode.perImage,
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        ),
        onSaved: () {},
      );

      final staleRun = staleRunner.run();
      final request = await adapter.requested.future;
      notifier.removeTask(id);
      notifier.addTask(
        type: BackgroundTaskType.ocr,
        title: 'replacement',
        taskId: id,
      );
      const replacementOutcome = OcrPageOutcome(
        imageIndex: 0,
        status: OcrPageOutcomeStatus.succeeded,
        text: 'replacement page',
      );
      notifier.setOcrPageOutcomes(id, [replacementOutcome]);

      adapter.succeed();
      await staleRun;

      expect(request.cancelToken!.isCancelled, isTrue);
      expect(notifier.state.single.title, 'replacement');
      expect(
        notifier.state.single.ocrPageOutcomes.single.status,
        replacementOutcome.status,
      );
      expect(
        notifier.state.single.ocrPageOutcomes.single.text,
        replacementOutcome.text,
      );
    },
  );

  test(
      'a late cancelled runner cannot unregister same-ID replacement cancellation',
      () async {
    final staleRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [(input, 'png')],
      executionMode: OcrBatchMode.perImage,
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = adapter,
      ),
      onSaved: () {},
    );

    final staleRun = staleRunner.run();
    await adapter.requested.future;
    notifier.removeTask(id);
    notifier.addTask(
      type: BackgroundTaskType.ocr,
      title: 'replacement',
      taskId: id,
    );

    final replacementAdapter = _ControlledAdapter();
    final replacementRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [(input, 'png')],
      executionMode: OcrBatchMode.perImage,
      title: 'replacement',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = replacementAdapter,
      ),
      onSaved: () {},
    );
    final replacementRun = replacementRunner.run();
    final replacementRequest = await replacementAdapter.requested.future;

    adapter.succeed();
    await staleRun;
    notifier.cancelTask(id);

    expect(replacementRequest.cancelToken!.isCancelled, isTrue);
    replacementAdapter.succeed();
    await replacementRun;
  });

  test(
    'a same-ID replacement during result notification rejects late state',
    () async {
      var replaced = false;
      notifier.addListener((tasks) {
        if (!replaced && tasks.single.result == 'owned text') {
          replaced = true;
          notifier.removeTask(id);
          notifier.addTask(
            type: BackgroundTaskType.ocr,
            title: 'replacement',
            taskId: id,
          );
        }
      }, fireImmediately: false);

      final running = runner.run();
      await adapter.requested.future;
      adapter.succeed();
      await running;

      expect(replaced, isTrue);
      expect(notifier.state.single.title, 'replacement');
      expect(notifier.state.single.result, isNull);
      expect(notifier.state.single.rawRequest, isNull);
      expect(notifier.state.single.rawResponse, isNull);
      expect(
        notifier.state.single.steps.every(
          (step) => step.status == BgStepStatus.pending,
        ),
        isTrue,
      );
    },
  );

  test('a same-ID replacement during save completion stays running', () async {
    var replaced = false;
    notifier.addListener((tasks) {
      if (!replaced && tasks.single.steps[4].status == BgStepStatus.completed) {
        replaced = true;
        notifier.removeTask(id);
        notifier.addTask(
          type: BackgroundTaskType.ocr,
          title: 'replacement',
          taskId: id,
        );
      }
    }, fireImmediately: false);

    final running = runner.run();
    await adapter.requested.future;
    adapter.succeed();
    await running;

    expect(replaced, isTrue);
    expect(notifier.state.single.title, 'replacement');
    expect(notifier.state.single.status, TaskStatus.running);
    expect(notifier.state.single.result, isNull);
    expect(notifier.state.single.downloadedFilePath, isNull);
    expect(await TextManifest.loadRecords(), isEmpty);
  });

  test('persisted diagnostics exclude a key matching HTTP status', () async {
    const apiKey = '200';
    final credentialRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config.copyWith(apiKey: apiKey),
      images: [(input, 'png')],
      title: 'owned',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = adapter,
      ),
      onSaved: () {},
    );

    final running = credentialRunner.run();
    await adapter.requested.future;
    adapter.succeed();
    await running;
    await notifier.pendingPersistence;

    final diagnostics = notifier.state.single.rawResponse!;
    expect(diagnostics['statusCode'], isNull);
    expect(diagnostics['finishReason'], 'stop');
    expect(jsonEncode(diagnostics), isNot(contains(apiKey)));
    final persistedFile = File(
      '${directory.path}${Platform.pathSeparator}background${Platform.pathSeparator}tasks.json',
    );
    final persistedTask = (jsonDecode(
      await persistedFile.readAsString(),
    ) as List)
        .cast<Map<String, dynamic>>()
        .single;
    final persistedDiagnostics = jsonEncode(persistedTask['rawResponse']);
    expect(persistedDiagnostics, isNot(contains(apiKey)));
  });

  for (final apiKey in ['Exception', 'OCR']) {
    test('configured API key $apiKey is absent from task snapshots', () async {
      final emittedSnapshots = <String>[];
      notifier.addListener((tasks) {
        if (tasks.isNotEmpty) {
          emittedSnapshots.add(jsonEncode(tasks.single.toMap()));
        }
      }, fireImmediately: false);
      final failingRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config.copyWith(apiKey: apiKey),
        images: [(input, 'png')],
        title: 'owned',
        folder: 'captured folder',
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        ),
        onSaved: () {},
      );

      final running = failingRunner.run();
      final request = await adapter.requested.future;
      adapter.response.completeError(
        DioException(
          requestOptions: request,
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: request,
            statusCode: 401,
            data: {'error': 'unauthorized'},
          ),
        ),
      );
      await running;
      await notifier.pendingPersistence;

      expect(emittedSnapshots, isNotEmpty);
      expect(
        emittedSnapshots.every((snapshot) => !snapshot.contains(apiKey)),
        isTrue,
        reason: 'every state transition is queued for task persistence',
      );
      final task = notifier.state.single;
      expect(task.error, isNot(contains(apiKey)));
      expect(
        task.steps.map((step) => step.error ?? '').join(' '),
        isNot(contains(apiKey)),
      );
      final taskFile = File(
        '${directory.path}${Platform.pathSeparator}background${Platform.pathSeparator}tasks.json',
      );
      expect(await taskFile.exists(), isTrue);
      expect(await taskFile.readAsString(), isNot(contains(apiKey)));
    });
  }

  test(
    'text file write failure keeps the result and does not report success',
    () async {
      failNextFileWrite = true;
      final running = runner.run();
      await adapter.requested.future;
      adapter.succeed();
      await running;

      final task = notifier.state.single;
      expect(task.status, TaskStatus.failed);
      expect(task.result, 'owned text');
      expect(await TextManifest.loadRecords(), isEmpty);
      expect(task.downloadedFilePath, isNull);
      expect(adapter.calls, 1);
    },
  );

  test('empty reused result remains retryable after a save failure', () async {
    failNextFileWrite = true;
    final emptyRetryRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [(input, 'png')],
      executionMode: OcrBatchMode.perImage,
      initialPageOutcomes: const [
        OcrPageOutcome(
          imageIndex: 0,
          status: OcrPageOutcomeStatus.succeeded,
          text: '',
        ),
      ],
      title: 'owned',
      folder: 'captured folder',
      onSaved: () {},
    );

    await emptyRetryRunner.run();

    expect(notifier.state.single.status, TaskStatus.failed);
    expect(notifier.state.single.result, '');
    expect(
      notifier.state.single.error,
      startsWith(notifier.localizations.bgTaskOcrSaveError('')),
    );
    expect(await TextManifest.loadRecords(), isEmpty);

    final saver = OcrResultSaver(
      taskId: id,
      notifier: notifier,
      title: 'owned',
      folder: 'captured folder',
      onSaved: () {},
    );
    await saver.retryTaskResult();

    expect(adapter.calls, 0);
    expect(notifier.state.single.status, TaskStatus.completed);
    expect(notifier.state.single.result, '');
    expect((await TextManifest.loadRecords()).single.size, 0);
  });

  test(
    'a returned file path without published text cannot complete the task',
    () async {
      readTextBytes = (_) async => null;
      final noPublishRunner = OcrTaskRunner(
        taskId: id,
        notifier: notifier,
        config: _config,
        images: [(input, 'png')],
        title: 'owned',
        folder: 'captured folder',
        onSaved: () {},
        serviceFactory: (config) => OcrService(
          config: config,
          ownsDio: true,
          dio: Dio()..httpClientAdapter = adapter,
        ),
      );
      final running = noPublishRunner.run();
      await adapter.requested.future;
      adapter.succeed();
      await running;

      expect(notifier.state.single.status, TaskStatus.failed);
      expect(notifier.state.single.result, 'owned text');
      expect(notifier.state.single.downloadedFilePath, isNull);
      expect(await TextManifest.loadRecords(), isEmpty);
    },
  );

  test(
    'directory write failure can be retried without another OCR request',
    () async {
      failNextFileWrite = true;
      final running = runner.run();
      await adapter.requested.future;
      adapter.succeed();
      await running;

      expect(notifier.state.single.status, TaskStatus.failed);
      expect(notifier.state.single.result, 'owned text');
      expect(await TextManifest.loadRecords(), isEmpty);
      const fileName = 'captured folder/owned.txt';
      expect(await TextManifest.readText(fileName), isNull);

      final task = notifier.state.single;
      final saver = OcrResultSaver(
        taskId: id,
        notifier: notifier,
        title: task.title,
        folder: task.resultFolder,
        onSaved: () {},
      );
      await saver.retryTaskResult();

      expect(adapter.calls, 1);
      expect(notifier.state.single.status, TaskStatus.completed);
      expect((await TextManifest.loadRecords()).single.name, 'owned');
      expect(await TextManifest.readText(fileName), 'owned text');
    },
  );

  test(
    'truncated OCR result requires explicit partial save and is marked',
    () async {
      final running = runner.run();
      await adapter.requested.future;
      adapter.succeed(finishReason: 'length');
      await running;

      expect(notifier.state.single.status, TaskStatus.failed);
      expect(notifier.state.single.result, 'owned text');
      expect(notifier.state.single.resultIsComplete, isFalse);
      expect(notifier.state.single.partialSaveRequested, isFalse);
      expect(notifier.state.single.steps[3].completed, isTrue);
      expect(notifier.state.single.steps[4].skipped, isTrue);
      expect(await TextManifest.loadRecords(), isEmpty);

      final diagnostics = notifier.state.single;
      expect(diagnostics.rawRequest?['host'], 'ocr.test');
      expect(diagnostics.rawRequest?['imageCount'], 1);
      expect(diagnostics.rawRequest?['imageBytes'], 3);
      expect(diagnostics.rawRequest?['durationMs'], isA<int>());
      expect(diagnostics.rawRequest?.containsKey('body'), isFalse);
      expect(diagnostics.rawResponse?['statusCode'], 200);
      expect(diagnostics.rawResponse?['finishReason'], 'length');
      expect(diagnostics.rawResponse?['requestId'], 'req-ocr-123');
      expect(diagnostics.rawResponse?['durationMs'], isA<int>());

      final task = notifier.state.single;
      failNextFileWrite = true;
      locale = const Locale('en', 'US');
      final saver = OcrResultSaver(
        taskId: id,
        notifier: notifier,
        title: task.title,
        folder: task.resultFolder,
        onSaved: () {},
      );
      await expectLater(saver.retryTaskResult(), throwsStateError);
      await expectLater(
        saver.retryTaskResult(allowPartial: true),
        throwsA(isA<FileSystemException>()),
      );
      expect(notifier.state.single.status, TaskStatus.failed);
      expect(notifier.state.single.partialSaveRequested, isTrue);
      await saver.retryTaskResult();

      expect(adapter.calls, 1);
      expect(notifier.state.single.status, TaskStatus.completed);
      expect(notifier.state.single.partialSaveRequested, isTrue);
      expect(notifier.state.single.resultSavedAsPartial, isTrue);
      final record = (await TextManifest.loadRecords()).single;
      expect(record.name, 'owned (partial result)');
      expect(await TextManifest.readText(record.storageFileName), 'owned text');
    },
  );

  test(
    'partial-save retry resolves the locale when it writes the record',
    () async {
      notifier.setResult(id, 'owned partial text', isComplete: false);
      notifier.failTask(id, error: 'incomplete OCR result');
      failNextFileWrite = true;
      locale = const Locale('en', 'US');
      final saver = OcrResultSaver(
        taskId: id,
        notifier: notifier,
        title: 'owned',
        folder: 'captured folder',
        onSaved: () {},
      );

      await expectLater(
        saver.retryTaskResult(allowPartial: true),
        throwsA(isA<FileSystemException>()),
      );
      locale = const Locale('zh', 'CN');
      await saver.retryTaskResult();

      expect((await TextManifest.loadRecords()).single.name, 'owned（部分结果）');
    },
  );

  test('Spanish partial OCR titles include a separating space', () async {
    for (final (index, spanishLocale) in [
      const Locale('es'),
      const Locale('es', 'ES'),
    ].indexed) {
      locale = spanishLocale;
      final text = 'partial text $index';
      final taskId = notifier.addTask(
        type: BackgroundTaskType.ocr,
        title: 'Invoice',
      );
      notifier.setResult(taskId, text, isComplete: false);
      notifier.failTask(taskId, error: 'incomplete OCR result');

      final saver = OcrResultSaver(
        taskId: taskId,
        notifier: notifier,
        title: 'Invoice',
        folder: 'captured folder',
        onSaved: () {},
      );
      await saver.retryTaskResult(allowPartial: true);

      final path =
          'captured folder/Invoice (resultado parcial)${index == 0 ? '' : ' (2)'}.txt';
      expect(await TextManifest.readText(path), text);
    }
  });

  test(
      'partial save waits for durable approval and restore retains it after cancellation',
      () async {
    notifier.setResult(id, 'owned partial text', isComplete: false);
    notifier.failTask(id, error: 'incomplete OCR result');
    await notifier.pendingPersistence;

    final approvalWriteStarted = Completer<void>();
    final releaseApprovalWrite = Completer<void>();
    var snapshotWrites = 0;
    BackgroundTaskNotifier.debugBeforeTaskSnapshotWrite = () async {
      snapshotWrites++;
      if (snapshotWrites == 1) {
        approvalWriteStarted.complete();
        await releaseApprovalWrite.future;
      }
    };
    final saveWriteStarted = Completer<void>();
    final releaseSaveWrite = Completer<void>();
    beforeTextWrite = (_, _) async {
      saveWriteStarted.complete();
      await releaseSaveWrite.future;
    };
    final saver = OcrResultSaver(
      taskId: id,
      notifier: notifier,
      title: 'owned',
      folder: '',
      onSaved: () {},
    );

    try {
      final retry = saver.retryTaskResult(allowPartial: true);
      await approvalWriteStarted.future;
      expect(saveWriteStarted.isCompleted, isFalse);

      releaseApprovalWrite.complete();
      await saveWriteStarted.future;
      notifier.cancelTask(id);
      releaseSaveWrite.complete();
      await expectLater(retry, throwsA(anything));
      await notifier.pendingPersistence;

      final restored = BackgroundTaskNotifier();
      try {
        expect(await restored.restoreFromPersistence(), isTrue);
        expect(restored.taskById(id)?.partialSaveRequested, isTrue);
      } finally {
        restored.dispose();
        await restored.pendingPersistence;
      }
    } finally {
      if (!releaseApprovalWrite.isCompleted) releaseApprovalWrite.complete();
      if (!releaseSaveWrite.isCompleted) releaseSaveWrite.complete();
      BackgroundTaskNotifier.debugBeforeTaskSnapshotWrite = null;
    }
  });

  test(
    'overlapping partial-result saves publish only one output file',
    () async {
      notifier.setResult(id, 'owned partial text', isComplete: false);
      notifier.failTask(id, error: 'incomplete OCR result');
      await notifier.pendingPersistence;

      final writeStarted = Completer<void>();
      final releaseWrite = Completer<void>();
      beforeTextWrite = (_, _) async {
        if (!writeStarted.isCompleted) writeStarted.complete();
        await releaseWrite.future;
      };
      final task = notifier.state.single;
      final firstSaver = OcrResultSaver(
        taskId: id,
        notifier: notifier,
        title: task.title,
        folder: task.resultFolder,
        onSaved: () {},
      );
      final secondSaver = OcrResultSaver(
        taskId: id,
        notifier: notifier,
        title: task.title,
        folder: task.resultFolder,
        onSaved: () {},
      );

      final firstSave = firstSaver.retryTaskResult(allowPartial: true);
      final secondSave = expectLater(
          secondSaver.retryTaskResult(allowPartial: true), throwsStateError);
      try {
        await writeStarted.future;
      } finally {
        if (!releaseWrite.isCompleted) releaseWrite.complete();
      }

      await firstSave;
      await secondSave;

      final record = (await TextManifest.loadRecords()).single;
      expect(await TextManifest.readText(record.id), 'owned partial text');
      expect(notifier.state.single.status, TaskStatus.completed);
    },
  );

  test(
    'cancelling save-only retry preserves an existing shared text file',
    () async {
      final hash = legacyFixtureHash(
        Uint8List.fromList(utf8.encode('owned text')),
      );
      await putText(TextManifest.library, '$hash.txt', 'owned text');
      await seedFile(
        TextManifest.library,
        TextRecord(
          name: 'existing',
          hash: hash,
          createdAt: DateTime.now(),
          size: 10,
        ),
      );
      notifier.setResult(id, 'owned text');
      notifier.failTask(id, error: 'previous save failed');

      final published = Completer<void>();
      final release = Completer<void>();
      beforeTextWrite = (_, _) async {
        published.complete();
        await release.future;
      };
      final saver = OcrResultSaver(
        taskId: id,
        notifier: notifier,
        title: 'owned',
        folder: '',
        onSaved: () {},
      );
      final retry = saver.retryTaskResult();
      await published.future;
      notifier.cancelTask(id);
      release.complete();
      await expectLater(retry, throwsA(anything));

      expect(notifier.state.single.status, TaskStatus.failed);
      expect(await TextManifest.readText('existing.txt'), 'owned text');
      expect((await TextManifest.loadRecords()).map((record) => record.name), [
        'existing',
      ]);
    },
  );

  test(
      'a cancelled save-only retry cannot unregister same-ID replacement cancellation',
      () async {
    notifier.setResult(id, 'owned text');
    notifier.failTask(id, error: 'previous save failed');

    final writeStarted = Completer<void>();
    final releaseWrite = Completer<void>();
    beforeTextWrite = (_, _) async {
      if (!writeStarted.isCompleted) writeStarted.complete();
      await releaseWrite.future;
    };
    final saver = OcrResultSaver(
      taskId: id,
      notifier: notifier,
      title: 'owned',
      folder: '',
      onSaved: () {},
    );
    final retry = saver.retryTaskResult();
    await writeStarted.future;

    notifier.removeTask(id);
    notifier.addTask(
      type: BackgroundTaskType.ocr,
      title: 'replacement',
      taskId: id,
    );

    final replacementAdapter = _ControlledAdapter();
    final replacementRunner = OcrTaskRunner(
      taskId: id,
      notifier: notifier,
      config: _config,
      images: [(input, 'png')],
      title: 'replacement',
      folder: 'captured folder',
      serviceFactory: (config) => OcrService(
        config: config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = replacementAdapter,
      ),
      onSaved: () {},
    );
    final replacementRun = replacementRunner.run();
    final replacementRequest = await replacementAdapter.requested.future;

    releaseWrite.complete();
    await expectLater(retry, throwsA(anything));
    notifier.cancelTask(id);
    final replacementWasCancelled = replacementRequest.cancelToken!.isCancelled;
    replacementAdapter.succeed();
    await replacementRun;

    expect(replacementWasCancelled, isTrue);
    expect(notifier.state.single.title, 'replacement');
    expect(notifier.state.single.status, TaskStatus.failed);
    expect(notifier.state.single.error, '已取消');
    expect(notifier.state.single.result, isNull);
  });

  test('verification failure removes just the new OCR output', () async {
    await putText(TextManifest.library, 'other.txt', 'untouched');
    readTextBytes = (_) async => throw StateError('cannot verify');
    final running = runner.run();
    await adapter.requested.future;
    adapter.succeed();
    await running;
    readTextBytes = null;
    expect(notifier.state.single.status, TaskStatus.failed);
    expect((await TextManifest.loadRecords()).single.id, 'other.txt');
    expect(await TextManifest.readText('other.txt'), 'untouched');
  });

  test('delete aborts request and a late response cannot save', () async {
    final running = runner.run();
    final request = await adapter.requested.future;
    notifier.removeTask(id);
    expect(request.cancelToken!.isCancelled, isTrue);
    adapter.succeed();
    await running;
    expect(saves, 0);
    expect(await TextManifest.loadRecords(), isEmpty);
    expect(adapter.closed, isTrue);
  });

  for (final (stage, sent, total) in [
    ('upload', 1, 10),
    ('server wait', 10, 10),
  ]) {
    test('delete during $stage prevents a late response from saving', () async {
      final running = runner.run();
      final request = await adapter.requested.future;
      request.onSendProgress!(sent, total);
      notifier.removeTask(id);

      expect(request.cancelToken!.isCancelled, isTrue);
      expect(notifier.state, isEmpty);
      adapter.succeed();
      await running;

      expect(saves, 0);
      expect(await TextManifest.loadRecords(), isEmpty);
      expect(adapter.closed, isTrue);
    });
  }

  test('persisted deletion cancels before awaiting storage', () async {
    final running = runner.run();
    final request = await adapter.requested.future;
    final removal = notifier.removeTasksPersisted([id]);
    expect(request.cancelToken!.isCancelled, isTrue);
    adapter.succeed();
    await running;
    expect(await removal, isTrue);
    expect(saves, 0);
  });

  test(
    'batch uses one cancellable request with body-sized upload timeout',
    () async {
      final service = OcrService(
        config: _config,
        ownsDio: true,
        dio: Dio()..httpClientAdapter = adapter,
      );
      final token = CancelToken();
      final stages = <OcrRequestStage>[];
      final running = service.recognizeBatch(
        imageBytesList: [(Uint8List(2 * 1024 * 1024), 'png'), (input, 'png')],
        cancelToken: token,
        onStage: stages.add,
      );
      final assertion = expectLater(running, throwsA(isA<Exception>()));
      final request = await adapter.requested.future;
      expect(request.sendTimeout, const Duration(minutes: 1, seconds: 4));
      expect(request.connectTimeout, const Duration(seconds: 30));
      expect(request.receiveTimeout, const Duration(minutes: 60));
      request.onSendProgress!(10, 10);
      expect(stages, [OcrRequestStage.uploading, OcrRequestStage.waiting]);
      token.cancel();
      adapter.succeed();
      await assertion;
      service.close();
      expect(adapter.calls, 1);
      expect(stages, isNot(contains(OcrRequestStage.parsing)));
    },
  );

  test('notifier disposal cancels owned request and closes client', () async {
    final running = runner.run();
    final request = await adapter.requested.future;
    notifier.dispose();
    expect(request.cancelToken!.isCancelled, isTrue);
    adapter.succeed();
    await running;
    expect(saves, 0);
    expect(adapter.closed, isTrue);
  });

  test('cancel during file write prevents record commit', () async {
    writeGate = Completer<void>();
    final running = runner.run();
    await adapter.requested.future;
    adapter.succeed();
    while (saves == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    notifier.cancelTask(id);
    writeGate!.complete();
    await running;
    expect(await TextManifest.loadRecords(), isEmpty);
    expect(notifier.state.single.status, TaskStatus.failed);
    expect(notifier.state.single.error, '已取消');
    expect(adapter.closed, isTrue);
  });

  test('removing a task during file write prevents record commit', () async {
    writeGate = Completer<void>();
    final running = runner.run();
    await adapter.requested.future;
    adapter.succeed();
    while (saves == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    notifier.removeTask(id);
    writeGate!.complete();
    await running;

    final hash =
        legacyFixtureHash(Uint8List.fromList(utf8.encode('owned text')));
    expect(notifier.state, isEmpty);
    expect(await TextManifest.loadRecords(), isEmpty);
    expect(await TextManifest.readText('$hash.txt'), isNull);
    expect(adapter.closed, isTrue);
  });

  test(
    'cancel during OCR verification keeps identical sibling contents',
    () async {
      await putText(TextManifest.library, 'other.txt', 'owned text');
      final read = Completer<void>();
      final release = Completer<void>();
      readTextBytes = (_) async {
        read.complete();
        await release.future;
        return utf8.encode('owned text');
      };
      final running = runner.run();
      await adapter.requested.future;
      adapter.succeed();
      await read.future;
      notifier.cancelTask(id);
      release.complete();
      await running;
      readTextBytes = null;
      expect((await TextManifest.loadRecords()).single.id, 'other.txt');
      expect(await TextManifest.readText('other.txt'), 'owned text');
    },
  );

  test('progress follows actual upload, server wait, parse and save', () async {
    final stages = <int>[];
    notifier.addListener((tasks) {
      final index = tasks.single.steps.indexWhere((step) => step.running);
      if (index >= 0 && (stages.isEmpty || stages.last != index)) {
        stages.add(index);
      }
    }, fireImmediately: false);
    writeGate = Completer<void>();
    final running = runner.run();
    final request = await adapter.requested.future;
    expect(notifier.state.single.steps[0].running, isTrue);
    request.onSendProgress!(5, 10);
    expect(notifier.state.single.steps[1].running, isTrue);
    expect(notifier.state.single.steps[1].label, contains('50%'));
    request.onSendProgress!(10, 10);
    expect(notifier.state.single.steps[2].running, isTrue);
    adapter.succeed();
    while (saves == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(stages, [0, 1, 2, 3, 4]);
    expect(notifier.state.single.steps[4].running, isTrue);
    writeGate!.complete();
    await running;
  });

  test(
    'OCR app-authored error prefix preserves its sanitized detail',
    () async {
      final englishStrings = lookupAppLocalizations(const Locale('en', 'US'));
      final englishNotifier = BackgroundTaskNotifier(
        localizationsResolver: () => englishStrings,
      );
      final englishTaskId = englishNotifier.addTask(
        type: BackgroundTaskType.ocr,
        title: 'localized failure',
      );
      beforeTextWrite =
          (_, _) async => throw Exception('preserved storage detail');
      final englishRunner = OcrTaskRunner(
        taskId: englishTaskId,
        notifier: englishNotifier,
        config: _config,
        images: [(input, 'png')],
        executionMode: OcrBatchMode.perImage,
        initialPageOutcomes: const [
          OcrPageOutcome(
            imageIndex: 0,
            status: OcrPageOutcomeStatus.succeeded,
            text: '',
          ),
        ],
        title: 'localized failure',
        folder: 'captured folder',
        onSaved: () {},
      );

      await englishRunner.run();

      expect(
        englishNotifier.state.single.error,
        startsWith('Saving OCR results failed: '),
      );
      expect(
        englishNotifier.state.single.error,
        contains(englishStrings.bgTaskOcrErrorDetailsHidden),
      );
      englishNotifier.dispose();
      await englishNotifier.pendingPersistence;
    },
  );

  for (final timeout in [
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
  ]) {
    test(
      '$timeout fails once without saving or replay and closes client',
      () async {
        final running = runner.run();
        final request = await adapter.requested.future;
        expect(request.connectTimeout, const Duration(seconds: 30));
        expect(request.sendTimeout, const Duration(minutes: 1));
        expect(request.receiveTimeout, const Duration(minutes: 60));
        adapter.response.completeError(
          DioException(requestOptions: request, type: timeout),
        );
        await running;
        expect(adapter.calls, 1);
        expect(saves, 0);
        expect(notifier.state.single.status, TaskStatus.failed);
        expect(notifier.state.single.rawResponse?['errorType'], timeout.name);
        expect(adapter.closed, isTrue);
      },
    );
  }
}
