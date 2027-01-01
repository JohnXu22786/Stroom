import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:flutter_riverpod/legacy.dart';

import '../services/asr_service.dart';
import 'update_provider.dart';

enum LongRunningOperationKind { asr, updateDownload }

enum LongRunningOperationTitle { audioTranscription, updateDownload }

enum LongRunningOperationPhase {
  preparing,
  uploading,
  processing,
  receiving,
  downloading,
  finalizing,
}

/// An in-memory, UI-safe snapshot of a currently running operation.
class LongRunningOperation {
  const LongRunningOperation({
    required this.id,
    required this.kind,
    required this.title,
    required this.phase,
    required this.startedAt,
    required this.order,
    this.progress,
    this.hidden = false,
    this.phaseItemIndex,
    this.phaseItemCount,
  });

  final String id;
  String get key => id;
  final LongRunningOperationKind kind;
  final LongRunningOperationTitle title;
  final LongRunningOperationPhase phase;
  final DateTime startedAt;
  final int order;
  final double? progress;
  final bool hidden;
  final int? phaseItemIndex;
  final int? phaseItemCount;
}

final longRunningProgressNotifierProvider = StateNotifierProvider<
    LongRunningProgressNotifier, List<LongRunningOperation>>((ref) {
  return LongRunningProgressNotifier();
});

final _longRunningProgressUpdateBridgeProvider = Provider<void>((ref) {
  final notifier = ref.read(longRunningProgressNotifierProvider.notifier);
  ref.listen(updateProvider, (previous, next) {
    notifier.syncUpdateDownload(next);
  });
  notifier.syncUpdateDownload(ref.read(updateProvider));
});

/// Includes update downloads only when the UI consumer asks for the full feed.
/// ASR work can publish without constructing the update service.
final longRunningProgressProvider = Provider<List<LongRunningOperation>>((ref) {
  ref.watch(_longRunningProgressUpdateBridgeProvider);
  return ref.watch(longRunningProgressNotifierProvider);
});

/// Holds transient task progress and coalesces updates to at most 5 Hz/task.
class LongRunningProgressNotifier
    extends StateNotifier<List<LongRunningOperation>> {
  LongRunningProgressNotifier({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now,
        super(const []);

  static const visibilityDelay = Duration(seconds: 2);
  static const _updateId = 'update-download';
  static const _minimumUpdateInterval = Duration(milliseconds: 200);

  final DateTime Function() _clock;
  final Map<String, LongRunningOperation> _operations = {};
  final Map<String, LongRunningOperation> _publishedOperations = {};
  final Map<String, DateTime> _lastPublished = {};
  final Map<String, Timer> _timers = {};
  final Map<String, Timer> _flushTimers = {};
  final Map<String, Set<Object>> _hiddenOwners = {};
  int _nextOrder = 0;

  List<LongRunningOperation> get operations => state;

  void startAsr(String id, {DateTime? startedAt}) {
    _start(
      id: id,
      kind: LongRunningOperationKind.asr,
      title: LongRunningOperationTitle.audioTranscription,
      phase: LongRunningOperationPhase.preparing,
      startedAt: startedAt ?? _clock(),
    );
  }

  void reportAsr(String id, AsrRequestProgress event) {
    final current = _operations[id];
    if (current == null) return;
    final phase = switch (event.phase) {
      AsrRequestPhase.uploading => LongRunningOperationPhase.uploading,
      AsrRequestPhase.waiting => LongRunningOperationPhase.processing,
      AsrRequestPhase.receiving ||
      AsrRequestPhase.responseReceived ||
      AsrRequestPhase.chunkCompleted =>
        LongRunningOperationPhase.receiving,
    };
    final progress = switch (event.phase) {
      AsrRequestPhase.uploading when event.totalSendBytes > 0 =>
        (event.sentBytes / event.totalSendBytes).clamp(0.0, 1.0),
      AsrRequestPhase.receiving
          when event.chunkIndex == event.chunkCount &&
              event.totalReceiveBytes > 0 =>
        (event.receivedBytes / event.totalReceiveBytes).clamp(0.0, 1.0),
      _ => null,
    };
    _update(current.copyWith(
      phase: phase,
      progress: progress,
      phaseItemIndex: event.chunkIndex,
      phaseItemCount: event.chunkCount,
    ));
  }

  void setPhase(String id, LongRunningOperationPhase phase,
      {double? progress}) {
    final current = _operations[id];
    if (current == null) return;
    _update(current.copyWith(phase: phase, progress: progress));
  }

  /// Suppresses an operation while its owning task UI is visibly showing it.
  void setHidden(String id, bool hidden, {Object? owner}) {
    final current = _operations[id];
    if (current == null) return;
    final owners = _hiddenOwners.putIfAbsent(id, () => <Object>{});
    final visibilityOwner = owner ?? this;
    final changed =
        hidden ? owners.add(visibilityOwner) : owners.remove(visibilityOwner);
    if (!changed) return;
    if (owners.isEmpty) _hiddenOwners.remove(id);
    _publishWhenAllowed(id);
  }

  void finish(String id) {
    if (!_operations.containsKey(id)) return;
    _timers.remove(id)?.cancel();
    _flushTimers.remove(id)?.cancel();
    _lastPublished.remove(id);
    _hiddenOwners.remove(id);
    _operations.remove(id);
    _publishedOperations.remove(id);
    _publish();
  }

  void syncUpdateDownload(UpdateState update) {
    if (!update.isDownloading) {
      finish(_updateId);
      return;
    }
    final progress =
        update.downloadTotalBytes == null || update.downloadTotalBytes! <= 0
            ? null
            : (update.downloadReceivedBytes / update.downloadTotalBytes!)
                .clamp(0.0, 1.0);
    final current = _operations[_updateId];
    if (current == null) {
      _start(
        id: _updateId,
        kind: LongRunningOperationKind.updateDownload,
        title: LongRunningOperationTitle.updateDownload,
        phase: LongRunningOperationPhase.downloading,
        startedAt: _clock(),
        progress: progress,
        hidden: !update.downloadInBackground,
      );
    } else {
      _update(current.copyWith(
        progress: progress,
        phase: LongRunningOperationPhase.downloading,
        hidden: !update.downloadInBackground,
      ));
    }
  }

  void _start({
    required String id,
    required LongRunningOperationKind kind,
    required LongRunningOperationTitle title,
    required LongRunningOperationPhase phase,
    required DateTime startedAt,
    double? progress,
    bool hidden = false,
  }) {
    _timers.remove(id)?.cancel();
    final operation = LongRunningOperation(
      id: id,
      kind: kind,
      title: title,
      phase: phase,
      startedAt: startedAt,
      order: _nextOrder++,
      progress: progress,
      hidden: hidden,
    );
    _operations[id] = operation;
    final delay = visibilityDelay - _clock().difference(startedAt);
    if (delay <= Duration.zero) {
      _publish(publishedId: id);
    } else {
      _timers[id] = Timer(delay, () {
        _timers.remove(id);
        _publish(publishedId: id);
      });
    }
  }

  void _update(LongRunningOperation operation) {
    _operations[operation.id] = operation;
    _publishWhenAllowed(operation.id);
  }

  void _publishWhenAllowed(String id) {
    final last = _lastPublished[id];
    final elapsed =
        last == null ? _minimumUpdateInterval : _clock().difference(last);
    if (elapsed < _minimumUpdateInterval) {
      _flushTimers.putIfAbsent(
        id,
        () => Timer(_minimumUpdateInterval - elapsed, () {
          _flushTimers.remove(id);
          _publish(publishedId: id);
        }),
      );
      return;
    }
    _flushTimers.remove(id)?.cancel();
    _publish(publishedId: id);
  }

  void _publish({String? publishedId}) {
    final now = _clock();
    if (publishedId != null) {
      final operation = _operations[publishedId];
      if (operation == null) {
        _publishedOperations.remove(publishedId);
      } else {
        _lastPublished[publishedId] = now;
        final visible = !operation.hidden &&
            (_hiddenOwners[publishedId]?.isEmpty ?? true) &&
            now.difference(operation.startedAt) >= visibilityDelay;
        if (visible) {
          _publishedOperations[publishedId] = operation;
        } else {
          _publishedOperations.remove(publishedId);
        }
      }
    }
    final published = _publishedOperations.values.toList()
      ..sort((left, right) => left.order.compareTo(right.order));
    state = List.unmodifiable(published);
  }

  @override
  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    for (final timer in _flushTimers.values) {
      timer.cancel();
    }
    _flushTimers.clear();
    _operations.clear();
    _publishedOperations.clear();
    _hiddenOwners.clear();
    super.dispose();
  }
}

extension on LongRunningOperation {
  static const _preserveProgress = Object();

  LongRunningOperation copyWith({
    LongRunningOperationPhase? phase,
    Object? progress = _preserveProgress,
    bool? hidden,
    int? phaseItemIndex,
    int? phaseItemCount,
  }) =>
      LongRunningOperation(
        id: id,
        kind: kind,
        title: title,
        phase: phase ?? this.phase,
        startedAt: startedAt,
        order: order,
        progress: identical(progress, _preserveProgress)
            ? this.progress
            : progress as double?,
        hidden: hidden ?? this.hidden,
        phaseItemIndex: phaseItemIndex ?? this.phaseItemIndex,
        phaseItemCount: phaseItemCount ?? this.phaseItemCount,
      );
}
