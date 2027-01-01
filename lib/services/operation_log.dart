import 'dart:async';
import 'dart:collection';
import 'dart:io' show IOException;

import 'app_log_service.dart';

/// Safe module names that may be written by [OperationLog].
enum OperationLogModule {
  update,
  notification,
  browser,
  chat,
  mcp,
  ocr,
  asr,
  backup,
  assistant,
  attachment,
  taskFlow,
  storage,
  backgroundTask,
  download,
  anki,
}

/// Safe operation names that may be written by [OperationLog].
enum OperationLogAction {
  check,
  deliver,
  request,
  connect,
  transcribe,
  recognize,
  export,
  import,
  restore,
  save,
  load,
  delete,
  process,
  schedule,
  execute,
  retry,
  cancel,
  download,
  ankiImport,
  ankiUpload,
  ankiDownload,
  ankiIncrementalSync,
  ankiMediaSync,
  backupRecovery,
  conversationPersist,
  providerPersist,
}

/// Safe intermediate stage names that may be written by [OperationLog].
enum OperationLogStage {
  cleanup,
  fallback,
  partial,
  transport,
  cancelling,
  preparing,
  copying,
  retry,
  validating,
  writing,
  queued,
  running,
  paused,
  resumed,
  restoring,
  merging,
  rollback,
}

/// Small, privacy-safe operation lifecycle logging built on [AppLogService].
///
/// Labels are enums, so arbitrary caller values cannot enter the log. Add a
/// new enum value when a new fixed source-code label is needed. Never pass
/// user data, file paths, URLs, payloads, or exception messages as labels.
///
/// Example:
/// ```dart
/// final log = OperationLog.start(
///   OperationLogModule.backup,
///   OperationLogAction.export,
/// );
/// log.debug(OperationLogStage.preparing);
/// try {
///   await exportBackup();
///   log.success();
/// } on Object catch (error) {
///   log.fail(error);
///   rethrow;
/// }
/// ```
/// Each handle emits at most one terminal result. Events share a short
/// process-local throttle to bound repeated events across recurring calls.
class OperationLog {
  OperationLog._(this._module, this._operation, this._id)
      : _stopwatch = Stopwatch()..start();

  static const Duration _throttleWindow = Duration(seconds: 10);
  static const int _maxThrottleKeys = 256;
  static final LinkedHashMap<String, DateTime> _recentEvents =
      LinkedHashMap<String, DateTime>();
  static int _nextId = 0;

  final String _module;
  final String _operation;
  final String _id;
  final Stopwatch _stopwatch;
  bool _isTerminal = false;

  /// Starts an operation and emits an INFO `start` event.
  factory OperationLog.start(
    OperationLogModule module,
    OperationLogAction operation,
  ) {
    final id = 'op-${++_nextId}';
    final log = OperationLog._(module.name, operation.name, id);
    log._emit(LogLevel.info, 'start', 'running', throttle: false);
    return log;
  }

  /// Emits a DEBUG event for a fixed, source-defined [stage].
  void debug(OperationLogStage stage) {
    if (_isTerminal) return;
    _emit(LogLevel.debug, stage.name, 'running', throttle: true);
  }

  /// Emits a WARN event for a fixed stage and a coarse, safe error category.
  void warn(OperationLogStage stage, {Object? error}) {
    if (_isTerminal) return;
    _emit(
      LogLevel.warning,
      stage.name,
      'warning',
      error: error,
      throttle: true,
    );
  }

  /// Marks the operation successful and emits its elapsed time.
  void success() => _finish(LogLevel.info, 'success');

  /// Marks the operation cancelled and emits its elapsed time.
  void cancel() => _finish(LogLevel.info, 'cancelled');

  /// Marks the operation failed without logging exception text or a stack.
  void fail(Object error) => _finish(LogLevel.error, 'failure', error: error);

  void _finish(LogLevel level, String result, {Object? error}) {
    if (_isTerminal) return;
    _isTerminal = true;
    _emit(
      level,
      'terminal',
      result,
      error: error,
      includeElapsed: true,
      throttle: false,
    );
  }

  void _emit(
    LogLevel level,
    String stage,
    String result, {
    Object? error,
    bool includeElapsed = false,
    required bool throttle,
  }) {
    final errorCategory = error == null ? null : _errorCategory(error);
    final signature = '$_module|$_operation|$_id|$stage|$result|$errorCategory';
    if (throttle && !_allow(signature)) return;

    final fields = <String>[
      'module=$_module',
      'operation=$_operation',
      'stage=$stage',
      'id=$_id',
      'result=$result',
      if (includeElapsed) 'elapsed_ms=${_stopwatch.elapsedMilliseconds}',
      if (errorCategory != null) 'error=$errorCategory',
    ].join(' ');
    final message = 'Operation $fields';
    try {
      final future = switch (level) {
        LogLevel.debug => AppLogService.debug('OperationLog', message),
        LogLevel.info => AppLogService.info('OperationLog', message),
        LogLevel.warning => AppLogService.warning('OperationLog', message),
        LogLevel.error => AppLogService.error('OperationLog', message),
      };
      unawaited(future.catchError((Object _) {}));
    } on Object {
      // Logging must never change the operation's control flow.
    }
  }

  static String _errorCategory(Object error) {
    if (error is TimeoutException) return 'timeout';
    if (error is IOException) return 'io';
    if (error is ArgumentError) return 'argument';
    if (error is StateError) return 'state';
    return 'unknown';
  }

  static bool _allow(String signature) {
    final now = DateTime.now();
    final previous = _recentEvents[signature];
    if (previous != null && now.difference(previous) < _throttleWindow) {
      return false;
    }
    _recentEvents.remove(signature);
    _recentEvents[signature] = now;
    if (_recentEvents.length > _maxThrottleKeys) {
      _recentEvents.remove(_recentEvents.keys.first);
    }
    return true;
  }

  /// Clears process-local throttle state; intended for deterministic tests.
  static void resetForTesting() {
    _recentEvents.clear();
    _nextId = 0;
  }
}
