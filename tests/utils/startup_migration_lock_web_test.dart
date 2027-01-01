// ignore_for_file: invalid_use_of_visible_for_testing_member

@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/startup_migration_lock_web.dart';

@JS('navigator.locks')
external JSObject get _browserLocks;

void main() {
  tearDown(() => StartupMigrationLock.forceUnavailableForTesting = false);

  test('startup waits behind an independent browser lock holder', () async {
    const name = 'stroom-startup-directory-migration-v1';
    final holderStarted = Completer<void>();
    final releaseHolder = Completer<void>();
    final held = _browserLocks
        .callMethod<JSPromise<JSAny?>>(
          'request'.toJS,
          name.toJS,
          (() {
            holderStarted.complete();
            return releaseHolder.future.then<JSAny?>((_) => null).toJS;
          }).toJS,
        )
        .toDart;
    await holderStarted.future;

    var actionStarted = false;
    final startup = StartupMigrationLock.withLock(
      () async {
        actionStarted = true;
      },
      hasPendingWork: () async => true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(actionStarted, isFalse);

    releaseHolder.complete();
    await held;
    await startup;
    expect(actionStarted, isTrue);
  });

  test('an interrupted migration releases the lock for a retry', () async {
    Future<int> run(Future<int> Function() action) =>
        StartupMigrationLock.withLock(action, hasPendingWork: () async => true);
    await expectLater(
        run(() async => throw StateError('interrupted')), throwsStateError);
    expect(await run(() async => 42), 42);
  });

  test('missing Web Locks allow completed startup and block pending recovery',
      () async {
    StartupMigrationLock.forceUnavailableForTesting = true;
    var actionRan = false;
    await StartupMigrationLock.withLock(
      () async => actionRan = true,
      hasPendingWork: () async => false,
    );
    expect(actionRan, isTrue);

    actionRan = false;
    await expectLater(
      StartupMigrationLock.withLock(
        () async => actionRan = true,
        hasPendingWork: () async => true,
      ),
      throwsUnsupportedError,
    );
    expect(actionRan, isFalse);
  });
}
