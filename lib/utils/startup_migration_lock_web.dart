import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show visibleForTesting;

@JS('navigator.locks')
external JSObject? get _browserLocks;

/// Serializes the complete Web startup recovery and migration window across
/// tabs sharing this origin. If Web Locks are unavailable, startup proceeds
/// only when a read-only preflight confirms that no migration or recovery is
/// pending; otherwise it fails closed through the startup retry screen.
abstract final class StartupMigrationLock {
  @visibleForTesting
  static bool forceUnavailableForTesting = false;

  static Future<T> withLock<T>(
    Future<T> Function() action, {
    required Future<bool> Function() hasPendingWork,
  }) async {
    final locks = forceUnavailableForTesting ? null : _browserLocks;
    if (locks != null) {
      T? value;
      var completed = false;
      Object? failure;
      StackTrace? failureStack;
      final callback = (() {
        return Future<T>.sync(action).then<JSAny?>((result) {
          value = result;
          completed = true;
          return null;
        }, onError: (Object error, StackTrace stack) {
          failure = error;
          failureStack = stack;
          completed = true;
          return null;
        }).toJS;
      }).toJS;
      await locks
          .callMethod<JSPromise<JSAny?>>('request'.toJS,
              'stroom-startup-directory-migration-v1'.toJS, callback)
          .toDart;
      if (failure != null) {
        Error.throwWithStackTrace(failure!, failureStack!);
      }
      if (!completed) throw StateError('Startup migration lock did not run');
      return value as T;
    }
    if (await hasPendingWork()) {
      throw UnsupportedError(
        'Startup recovery is pending, but this browser does not support '
        'cross-tab locks. Open Stroom in a browser with Web Locks to continue.',
      );
    }
    return action();
  }
}
