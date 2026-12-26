import '../support/directory_fixtures.dart';

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/models/task_flow_exception.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/task_flow/services/block_executors/audio_separation_executor.dart';
import 'package:stroom/utils/file_manifest.dart';

const _executionId = 'execution-id';

class _MockTaskFlowExecutionNotifier extends Mock
    implements TaskFlowExecutionNotifier {}

class _MockBackgroundTaskNotifier extends Mock
    implements BackgroundTaskNotifier {}

void main() {
  useTestDirectories();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('executeAudioSeparationBlock cancellation before extraction', () {
    late Directory inputDirectory;
    late String inputPath;
    late FlowSubTask flowSubTask;
    late TaskFlowExecution execution;
    late _MockTaskFlowExecutionNotifier execNotifier;
    late _MockBackgroundTaskNotifier bgNotifier;
    var backgroundTaskCreated = false;

    setUp(() async {
      inputDirectory = await Directory.systemTemp.createTemp(
        'audio-separation-cancellation-',
      );
      inputPath = '${inputDirectory.path}/source.mp4';
      await File(inputPath).writeAsBytes([0]);

      flowSubTask = FlowSubTask(
        id: 'audio-step',
        blockTypeKey: BlockType.audioSeparation.name,
        blockLabel: BlockTypeDefinition.audioSeparation.label,
        subTaskId: 'pending-audio',
        subTaskType: 'background',
        status: TaskStatus.waiting,
      );
      execution = TaskFlowExecution(
        id: _executionId,
        flowId: 'flow-id',
        flowName: 'flow',
        subTasks: [flowSubTask],
      );
      execNotifier = _MockTaskFlowExecutionNotifier();
      when(() => execNotifier.execution(_executionId))
          .thenAnswer((_) => execution);

      bgNotifier = _MockBackgroundTaskNotifier();
      backgroundTaskCreated = false;
      when(
        () => bgNotifier.addTask(
          type: BackgroundTaskType.audioSeparation,
          title: '音频分离_source',
          taskId: any(named: 'taskId'),
        ),
      ).thenAnswer((_) {
        backgroundTaskCreated = true;
        return 'audio-task-id';
      });
    });

    tearDown(() async {
      await inputDirectory.delete(recursive: true);
    });

    test(
      'does not start the extractor when canceled after task creation',
      () async {
        var extractorCalls = 0;
        final operation = _execute(
          inputPath: inputPath,
          flowSubTask: flowSubTask,
          execNotifier: execNotifier,
          bgNotifier: bgNotifier,
          extractAudio: (path, format) async {
            extractorCalls++;
            return Uint8List.fromList([1]);
          },
        );

        expect(backgroundTaskCreated, isTrue);
        execution = execution.copyWith(status: FlowExecutionStatus.cancelled);

        await expectLater(operation, throwsA(isA<BlockExecutionException>()));
        expect(extractorCalls, 0);
      },
    );

    test('starts the extractor while the flow is active', () async {
      final extractionStarted = Completer<void>();
      final extraction = Completer<Uint8List>();
      var extractorCalls = 0;
      final operation = _execute(
        inputPath: inputPath,
        flowSubTask: flowSubTask,
        execNotifier: execNotifier,
        bgNotifier: bgNotifier,
        extractAudio: (path, format) {
          extractorCalls++;
          extractionStarted.complete();
          return extraction.future;
        },
      );

      expect(backgroundTaskCreated, isTrue);
      await extractionStarted.future;
      expect(execution.isTerminal, isFalse);

      execution = execution.copyWith(status: FlowExecutionStatus.cancelled);
      extraction.complete(Uint8List.fromList([1]));
      await expectLater(operation, throwsA(isA<BlockExecutionException>()));
      expect(extractorCalls, 1);
    });
  });

  group('executeAudioSeparationBlock title deduplication', () {
    late Directory inputDirectory;
    late String firstInputPath;
    late String secondInputPath;
    late FlowSubTask firstSubTask;
    late FlowSubTask secondSubTask;
    late TaskFlowExecution firstExecution;
    late TaskFlowExecution secondExecution;
    late _MockTaskFlowExecutionNotifier execNotifier;
    late _MockBackgroundTaskNotifier bgNotifier;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      ManifestDatabase.enableTestMode();
      await FileManifest.addFolder('Shared');

      inputDirectory = await Directory.systemTemp.createTemp(
        'audio-separation-title-dedup-',
      );
      final firstInputDirectory = Directory('${inputDirectory.path}/first');
      final secondInputDirectory = Directory('${inputDirectory.path}/second');
      await firstInputDirectory.create();
      await secondInputDirectory.create();
      firstInputPath = '${firstInputDirectory.path}/source.mp4';
      secondInputPath = '${secondInputDirectory.path}/source.mp4';
      await File(firstInputPath).writeAsBytes([0]);
      await File(secondInputPath).writeAsBytes([0]);

      firstSubTask = FlowSubTask(
        id: 'first-audio-step',
        blockTypeKey: BlockType.audioSeparation.name,
        blockLabel: BlockTypeDefinition.audioSeparation.label,
        subTaskId: 'pending-first-audio',
        subTaskType: 'background',
        status: TaskStatus.waiting,
      );
      secondSubTask = FlowSubTask(
        id: 'second-audio-step',
        blockTypeKey: BlockType.audioSeparation.name,
        blockLabel: BlockTypeDefinition.audioSeparation.label,
        subTaskId: 'pending-second-audio',
        subTaskType: 'background',
        status: TaskStatus.waiting,
      );
      firstExecution = TaskFlowExecution(
        id: 'first-execution',
        flowId: 'first-flow',
        flowName: 'First flow',
        subTasks: [firstSubTask],
      );
      secondExecution = TaskFlowExecution(
        id: 'second-execution',
        flowId: 'second-flow',
        flowName: 'Second flow',
        subTasks: [secondSubTask],
      );
      execNotifier = _MockTaskFlowExecutionNotifier();
      when(() => execNotifier.execution('first-execution'))
          .thenAnswer((_) => firstExecution);
      when(() => execNotifier.execution('second-execution'))
          .thenAnswer((_) => secondExecution);

      bgNotifier = _MockBackgroundTaskNotifier();
      when(
        () => bgNotifier.addTask(
          type: BackgroundTaskType.audioSeparation,
          title: '音频分离_source',
          taskId: any(named: 'taskId'),
        ),
      ).thenAnswer((_) => 'audio-task-id');
    });

    tearDown(() async {
      await inputDirectory.delete(recursive: true);
    });

    Future<String> separate({
      required String inputPath,
      required String executionId,
      required FlowSubTask subTask,
      required Uint8List outputBytes,
      Future<void> Function()? onAudioFileWritten,
    }) {
      return executeAudioSeparationBlock(
        def: BlockTypeDefinition.audioSeparation,
        block: TaskFlowBlock(
          typeKey: BlockType.audioSeparation,
          params: {'saveFolder': 'Shared'},
        ),
        input: inputPath,
        execId: executionId,
        execNotifier: execNotifier,
        flowSubTask: subTask,
        bgNotifier: bgNotifier,
        extractAudio: (_, __) async => outputBytes,
        onAudioFileWritten: onAudioFileWritten,
      );
    }

    test('concurrent outputs receive independent names and files', () async {
      final inputs = [
        Uint8List.fromList([1, 2, 3]),
        Uint8List.fromList([4, 5, 6]),
      ];
      final outputs = await Future.wait([
        separate(
          inputPath: firstInputPath,
          executionId: 'first-execution',
          subTask: firstSubTask,
          outputBytes: inputs.first,
        ),
        separate(
          inputPath: secondInputPath,
          executionId: 'second-execution',
          subTask: secondSubTask,
          outputBytes: inputs.last,
        ),
      ]);
      expect(outputs.toSet(), hasLength(2));
      for (var i = 0; i < 2; i++) {
        expect(await File(outputs[i]).readAsBytes(), inputs[i]);
      }
      expect((await FileManifest.loadRecords()).map((e) => e.name).toSet(), {
        '音频分离_source',
        '音频分离_source (2)',
      });
    });
    test(
      'cancel while a sibling is publishing leaves only the sibling',
      () async {
        final entered = Completer<void>();
        final release = Completer<void>();
        final first = separate(
          inputPath: firstInputPath,
          executionId: 'first-execution',
          subTask: firstSubTask,
          outputBytes: Uint8List.fromList([1]),
          onAudioFileWritten: () async {
            entered.complete();
            await release.future;
          },
        );
        await entered.future;
        final second = separate(
          inputPath: secondInputPath,
          executionId: 'second-execution',
          subTask: secondSubTask,
          outputBytes: Uint8List.fromList([2]),
        );
        final canceled = expectLater(
          second,
          throwsA(isA<BlockExecutionException>()),
        );
        secondExecution = secondExecution.copyWith(
          status: FlowExecutionStatus.cancelled,
        );
        release.complete();
        expect(await File(await first).readAsBytes(), [1]);
        await canceled;
        expect(await FileManifest.loadRecords(), hasLength(1));
      },
    );

    test(
      'sequential saves keep the base name then use the (2) suffix',
      () async {
        final firstBytes = Uint8List.fromList([7, 8, 9]);
        final secondBytes = Uint8List.fromList([10, 11, 12]);

        await separate(
          inputPath: firstInputPath,
          executionId: 'first-execution',
          subTask: firstSubTask,
          outputBytes: firstBytes,
        );
        await separate(
          inputPath: secondInputPath,
          executionId: 'second-execution',
          subTask: secondSubTask,
          outputBytes: secondBytes,
        );

        final records = await FileManifest.loadRecords();
        expect(records.map((record) => record.name).toSet(), {
          '音频分离_source',
          '音频分离_source (2)',
        });
        expect(records.every((record) => record.folder == 'Shared'), isTrue);
      },
    );
  });
}

Future<String> _execute({
  required String inputPath,
  required FlowSubTask flowSubTask,
  required TaskFlowExecutionNotifier execNotifier,
  required BackgroundTaskNotifier bgNotifier,
  required Future<Uint8List> Function(String, String) extractAudio,
}) {
  return executeAudioSeparationBlock(
    def: BlockTypeDefinition.audioSeparation,
    block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
    input: inputPath,
    execId: _executionId,
    execNotifier: execNotifier,
    flowSubTask: flowSubTask,
    bgNotifier: bgNotifier,
    extractAudio: extractAudio,
  );
}
