import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/long_running_progress_provider.dart';
import 'package:stroom/providers/update_provider.dart';
import 'package:stroom/services/asr_service.dart';

void main() {
  group('LongRunningProgressNotifier', () {
    test('ASR source does not initialize update services until full feed read',
        () {
      var updateProviderCreated = false;
      final container = ProviderContainer(
        overrides: [
          updateProvider.overrideWith((ref) {
            updateProviderCreated = true;
            return UpdateNotifier();
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(longRunningProgressNotifierProvider);
      expect(updateProviderCreated, isFalse);
      container.read(longRunningProgressProvider);
      expect(updateProviderCreated, isTrue);
    });

    test('delays visibility, throttles updates, and removes finished tasks',
        () {
      fakeAsync((async) {
        var now = DateTime.utc(2026);
        final notifier = LongRunningProgressNotifier(clock: () => now);
        final emissions = <List<LongRunningOperation>>[];
        notifier.addListener(emissions.add);

        notifier.startAsr('asr-1', startedAt: now);
        expect(notifier.operations, isEmpty);
        now = now.add(const Duration(seconds: 2));
        async.elapse(const Duration(seconds: 2));
        expect(notifier.operations.single.title,
            LongRunningOperationTitle.audioTranscription);
        expect(notifier.operations.single.key, 'asr-1');

        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        notifier.reportAsr(
          'asr-1',
          const AsrRequestProgress(
            phase: AsrRequestPhase.uploading,
            sentBytes: 25,
            totalSendBytes: 100,
          ),
        );
        final emissionCount = emissions.length;
        now = now.add(const Duration(milliseconds: 100));
        notifier.reportAsr(
          'asr-1',
          const AsrRequestProgress(
            phase: AsrRequestPhase.uploading,
            sentBytes: 50,
            totalSendBytes: 100,
          ),
        );
        expect(emissions, hasLength(emissionCount));
        expect(notifier.operations.single.progress, 0.25);

        now = now.add(const Duration(milliseconds: 100));
        async.elapse(const Duration(milliseconds: 100));
        expect(notifier.operations.single.progress, 0.5);
        final temporaryOwner = Object();
        final countBeforeVisibilityChanges = emissions.length;
        notifier.setHidden('asr-1', true, owner: temporaryOwner);
        notifier.setHidden('asr-1', false, owner: temporaryOwner);
        expect(emissions, hasLength(countBeforeVisibilityChanges));
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        expect(emissions, hasLength(countBeforeVisibilityChanges + 1));
        expect(notifier.operations.single.progress, 0.5);

        notifier.reportAsr(
          'asr-1',
          const AsrRequestProgress(
            phase: AsrRequestPhase.waiting,
            chunkIndex: 2,
            chunkCount: 3,
          ),
        );
        expect(notifier.operations.single.phase,
            LongRunningOperationPhase.uploading);
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        notifier.reportAsr(
          'asr-1',
          const AsrRequestProgress(
            phase: AsrRequestPhase.waiting,
            chunkIndex: 2,
            chunkCount: 3,
          ),
        );
        expect(notifier.operations.single.phase,
            LongRunningOperationPhase.processing);
        expect(notifier.operations.single.phaseItemIndex, 2);
        expect(notifier.operations.single.phaseItemCount, 3);
        expect(notifier.operations.single.progress, isNull);

        notifier.startAsr(
          'asr-2',
          startedAt: now.subtract(LongRunningProgressNotifier.visibilityDelay),
        );
        notifier.reportAsr(
          'asr-2',
          const AsrRequestProgress(phase: AsrRequestPhase.waiting),
        );
        for (var index = 0; index < 3; index++) {
          now = now.add(const Duration(milliseconds: 100));
          notifier.reportAsr(
            'asr-1',
            const AsrRequestProgress(
              phase: AsrRequestPhase.uploading,
              sentBytes: 80,
              totalSendBytes: 100,
            ),
          );
          async.elapse(const Duration(milliseconds: 100));
        }
        expect(notifier.operations.map((operation) => operation.key),
            ['asr-1', 'asr-2']);
        expect(notifier.operations.last.phase,
            LongRunningOperationPhase.processing);
        final pageOwner = Object();
        final cardOwner = Object();
        notifier.setHidden('asr-1', true, owner: pageOwner);
        notifier.setHidden('asr-1', true, owner: cardOwner);
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        expect(
            notifier.operations.map((operation) => operation.key), ['asr-2']);
        notifier.setHidden('asr-1', false, owner: pageOwner);
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        expect(
            notifier.operations.map((operation) => operation.key), ['asr-2']);
        notifier.setHidden('asr-1', false, owner: cardOwner);
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        expect(notifier.operations.map((operation) => operation.key),
            ['asr-1', 'asr-2']);

        notifier.finish('asr-1');
        notifier.finish('asr-2');
        expect(notifier.operations, isEmpty);
        notifier.dispose();
      });
    });

    test('tracks foreground app downloads and removes hidden or ended ones',
        () {
      fakeAsync((async) {
        var now = DateTime.utc(2026);
        final notifier = LongRunningProgressNotifier(clock: () => now);
        notifier.syncUpdateDownload(const UpdateState(isDownloading: true));
        expect(
            notifier.operations, isEmpty); // The dialog owns visible progress.

        now = now.add(const Duration(seconds: 2));
        async.elapse(const Duration(seconds: 2));
        notifier.syncUpdateDownload(const UpdateState(
          isDownloading: true,
          downloadInBackground: true,
          downloadReceivedBytes: 25,
          downloadTotalBytes: 100,
        ));
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        expect(notifier.operations.single.kind,
            LongRunningOperationKind.updateDownload);
        expect(notifier.operations.single.progress, 0.25);

        notifier.syncUpdateDownload(const UpdateState(
          isDownloading: true,
          downloadInBackground: false,
        ));
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        expect(notifier.operations, isEmpty);
        notifier.syncUpdateDownload(const UpdateState(
          isDownloading: true,
          downloadInBackground: true,
        ));
        now = now.add(const Duration(milliseconds: 200));
        async.elapse(const Duration(milliseconds: 200));
        expect(notifier.operations.single.progress, isNull);
        notifier.syncUpdateDownload(const UpdateState(isDownloading: false));
        expect(notifier.operations, isEmpty);
        notifier.dispose();
      });
    });
  });
}
