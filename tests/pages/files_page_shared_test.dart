import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/files_page_shared.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

class _RefreshHarness extends ConsumerStatefulWidget {
  const _RefreshHarness({required this.load});

  final Future<void> Function() load;

  @override
  ConsumerState<_RefreshHarness> createState() => _RefreshHarnessState();
}

class _RefreshHarnessState extends ConsumerState<_RefreshHarness> {
  late final LibraryRefreshController _controller;

  @override
  void initState() {
    super.initState();
    _controller = listenForLibraryRefresh(
      context,
      ref,
      widget.load,
      roots: const {'texts'},
      isActiveTab: true,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox());
}

class _ScanCursorFixture {
  const _ScanCursorFixture(this.documents, this.cursor);

  final Directory documents;
  final DirectorySnapshotScanCursor cursor;

  Future<void> dispose() async {
    await cursor.dispose();
    await documents.delete(recursive: true);
  }
}

class _PagedSnapshotStore extends Fake implements DirectoryStore {
  _PagedSnapshotStore({
    required this.cursor,
    required this.entryCount,
    this.gatedCalls = const {},
    this.throwCalls = const {},
  });

  final DirectorySnapshotScanCursor cursor;
  final int entryCount;
  final Map<int, Completer<void>> gatedCalls;
  final Set<int> throwCalls;
  int scanPageCalls = 0;
  int activeScanPageCalls = 0;
  int maximumConcurrentScanPageCalls = 0;
  int completedSweeps = 0;
  int _entriesScanned = 0;
  int watchCalls = 0;

  @override
  Stream<FileSystemEvent>? watch() {
    watchCalls++;
    return null;
  }

  @override
  Future<DirectorySnapshotPage> scanSnapshotPage({
    DirectorySnapshotScanCursor? cursor,
    int maxEntries = 256,
  }) async {
    final pageNumber = ++scanPageCalls;
    activeScanPageCalls++;
    if (activeScanPageCalls > maximumConcurrentScanPageCalls) {
      maximumConcurrentScanPageCalls = activeScanPageCalls;
    }
    try {
      await gatedCalls[pageNumber]?.future;
      if (throwCalls.contains(pageNumber)) {
        throw StateError('simulated snapshot page failure');
      }
      if (cursor == null) _entriesScanned = 0;
      final remaining = entryCount - _entriesScanned;
      _entriesScanned += remaining < maxEntries ? remaining : maxEntries;
      final done = _entriesScanned >= entryCount;
      if (done) completedSweeps++;
      return DirectorySnapshotPage(
        snapshot: (files: const {}, folders: const {}),
        cursor: done ? null : this.cursor,
      );
    } finally {
      activeScanPageCalls--;
    }
  }
}

Future<_ScanCursorFixture> _createScanCursorFixture() async {
  final documents = await Directory.systemTemp.createTemp(
    'stroom-refresh-scan-',
  );
  final root = Directory('${documents.path}/texts');
  await root.create();
  await File('${root.path}/seed.txt').writeAsString('seed');
  final page = await DirectoryStore.native(
    'texts',
    documentsPath: documents.path,
  ).scanSnapshotPage(maxEntries: 1);
  final cursor = page.cursor;
  if (cursor == null) {
    await documents.delete(recursive: true);
    throw StateError('expected a continuation cursor for the scan fixture');
  }
  return _ScanCursorFixture(documents, cursor);
}

void main() {
  testWidgets(
    'large metadata sweeps progress without watchers or per-page timer waits',
    (tester) async {
      for (final entryCount in [10000, 30000]) {
        final fixture = (await tester.runAsync(_createScanCursorFixture))!;
        final store = _PagedSnapshotStore(
          cursor: fixture.cursor,
          entryCount: entryCount,
        );
        DirectoryMode.open = (_) => store;
        try {
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                home: _RefreshHarness(load: () async {}),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 1));

          final pagesPerSweep = (entryCount + 255) ~/ 256;
          expect(store.watchCalls, greaterThan(0));
          expect(store.completedSweeps, 1);
          expect(store.scanPageCalls, pagesPerSweep);
          expect(store.maximumConcurrentScanPageCalls, 1);

          // The null watch result must keep the two-second fallback sweep.
          await tester.pump(const Duration(seconds: 2));
          expect(store.completedSweeps, 2);
          expect(store.scanPageCalls, pagesPerSweep * 2);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          DirectoryMode.open = null;
          await tester.runAsync(fixture.dispose);
        }
      }
    },
  );

  testWidgets('events during a metadata sweep coalesce without a second scan', (
    tester,
  ) async {
    final fixture = (await tester.runAsync(_createScanCursorFixture))!;
    final scanGate = Completer<void>();
    final store = _PagedSnapshotStore(
      cursor: fixture.cursor,
      entryCount: 1024,
      gatedCalls: {1: scanGate},
    );
    DirectoryMode.open = (_) => store;
    var loads = 0;
    try {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: _RefreshHarness(load: () async => loads++),
          ),
        ),
      );
      await tester.pump();
      expect(store.scanPageCalls, 1);

      final controller = tester
          .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
          ._controller;
      // ignore: invalid_use_of_visible_for_testing_member
      controller.notifyNativeEventForTesting('first.txt');
      // ignore: invalid_use_of_visible_for_testing_member
      controller.notifyNativeEventForTesting('second.txt');
      await tester.pump(const Duration(milliseconds: 300));

      expect(loads, 2);
      expect(store.scanPageCalls, 1);
      expect(store.maximumConcurrentScanPageCalls, 1);

      scanGate.complete();
      await tester.pump(const Duration(milliseconds: 1));
      expect(store.completedSweeps, 1);
      expect(store.scanPageCalls, 4);
      expect(store.maximumConcurrentScanPageCalls, 1);
    } finally {
      if (!scanGate.isCompleted) scanGate.complete();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      DirectoryMode.open = null;
      await tester.runAsync(fixture.dispose);
    }
  });

  testWidgets(
    'reactivation restarts after stale scan errors and disposal stops scans',
    (tester) async {
      final fixture = (await tester.runAsync(_createScanCursorFixture))!;
      final failingPageGate = Completer<void>();
      final disposalPageGate = Completer<void>();
      final store = _PagedSnapshotStore(
        cursor: fixture.cursor,
        entryCount: 512,
        gatedCalls: {2: failingPageGate, 5: disposalPageGate},
        throwCalls: {2},
      );
      DirectoryMode.open = (_) => store;
      try {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: _RefreshHarness(load: () async {}),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 1));
        expect(store.scanPageCalls, 2);

        final controller = tester
            .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
            ._controller;
        controller.setTabActive(false);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        controller.setTabActive(true);
        tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        expect(store.scanPageCalls, 2);

        failingPageGate.complete();
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.byType(SnackBar), findsNothing);
        expect(store.completedSweeps, 1);
        expect(store.scanPageCalls, 4);

        await tester.pump(const Duration(seconds: 2));
        expect(store.scanPageCalls, 5);
        await tester.pumpWidget(const SizedBox.shrink());
        disposalPageGate.complete();
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump(const Duration(seconds: 3));

        expect(store.scanPageCalls, 5);
        expect(store.maximumConcurrentScanPageCalls, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!failingPageGate.isCompleted) failingPageGate.complete();
        if (!disposalPageGate.isCompleted) disposalPageGate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        DirectoryMode.open = null;
        await tester.runAsync(fixture.dispose);
      }
    },
  );

  testWidgets('refresh failure keeps retry available after another failure', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(
            load: () async {
              calls++;
              if (calls < 3) throw StateError('disk unavailable');
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(SnackBarAction), findsOneWidget);

    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(SnackBarAction), findsOneWidget);
  });

  testWidgets('app resume starts one refresh after the initial load', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(load: () async => calls++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(calls, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls, 2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls, 3);
  });

  testWidgets('external event after manual refresh still reloads', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(load: () async => calls++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);

    final controller = tester
        .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
        ._controller;
    await controller.refresh();
    await DirectoryMode.change(
      'texts',
      'edited.txt',
      'edited.txt',
      () async {},
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(calls, 3);
  });

  testWidgets('simultaneous internal and native events share one reload', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(load: () async => calls++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);

    final controller = tester
        .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
        ._controller;
    await DirectoryMode.change(
      'texts',
      'shared.txt',
      'shared.txt',
      () async {},
    );
    // ignore: invalid_use_of_visible_for_testing_member
    controller.notifyNativeEventForTesting('shared.txt');
    // Both notifications enter the same trailing debounce.
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(calls, 2);
  });

  testWidgets('native event for an internally named path still refreshes', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(load: () async => calls++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);

    final controller = tester
        .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
        ._controller;
    // ignore: invalid_use_of_visible_for_testing_member
    controller.notifyNativeEventForTesting('shared.txt');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(calls, 2);
  });

  test(
    'native directory watch reports create edit rename and delete',
    () async {
      if (kIsWeb) return;
      final base = await Directory.systemTemp.createTemp('stroom-watch-test-');
      final root = Directory('${base.path}/texts');
      await root.create();
      try {
        final store = DirectoryStore.native('texts', documentsPath: base.path);
        final watch = store.watch();
        expect(watch, isNotNull);
        Future<FileSystemEvent> nextEvent() =>
            watch!.first.timeout(const Duration(seconds: 3));

        final created = File('${root.path}/external.txt');
        var event = nextEvent();
        await created.writeAsString('first');
        expect((await event).path, contains('external.txt'));

        event = nextEvent();
        await created.writeAsString('edited contents');
        expect((await event).path, contains('external.txt'));

        final renamed = File('${root.path}/renamed.txt');
        event = nextEvent();
        await created.rename(renamed.path);
        expect((await event).path, isNotEmpty);

        event = nextEvent();
        await renamed.delete();
        expect((await event).path, contains('renamed.txt'));
      } finally {
        await base.delete(recursive: true);
      }
    },
  );

  testWidgets('disposed library view ignores later internal changes', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(load: () async => calls++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await DirectoryMode.change('texts', 'gone.txt', null, () async {});
    await tester.pump(const Duration(milliseconds: 300));

    expect(calls, 1);
  });

  testWidgets('a burst during refresh causes one follow-up load', (
    tester,
  ) async {
    var calls = 0;
    Completer<void>? holdNextLoad;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(
            load: () async {
              calls++;
              final gate = holdNextLoad;
              holdNextLoad = null;
              if (gate != null) await gate.future;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final controller = tester
        .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
        ._controller;
    final gate = Completer<void>();
    holdNextLoad = gate;
    final activeLoad = controller.refresh();
    await DirectoryMode.change(
      'texts',
      'edited.txt',
      'edited.txt',
      () async {},
    );
    await tester.pump(const Duration(milliseconds: 300));
    gate.complete();
    await activeLoad;
    await tester.pumpAndSettle();

    expect(calls, 3);
  });

  testWidgets('paused app defers a queued follow-up until resume', (
    tester,
  ) async {
    var calls = 0;
    Completer<void>? holdNextLoad;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(
            load: () async {
              calls++;
              final gate = holdNextLoad;
              holdNextLoad = null;
              if (gate != null) await gate.future;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final controller = tester
        .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
        ._controller;
    final gate = Completer<void>();
    holdNextLoad = gate;
    final activeLoad = controller.refresh();
    await DirectoryMode.change(
      'texts',
      'edited.txt',
      'edited.txt',
      () async {},
    );
    await tester.pump(const Duration(milliseconds: 300));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    gate.complete();
    await activeLoad;
    expect(calls, 2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls, 3);
  });

  testWidgets('route return does not repeat a completed change refresh', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: _RefreshHarness(load: () async => calls++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 900));
    final controller = tester
        .state<_RefreshHarnessState>(find.byType(_RefreshHarness))
        ._controller;
    final generation = controller.changeGeneration;

    await DirectoryMode.change(
      'texts',
      'edited.txt',
      'edited.txt',
      () async {},
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(calls, 2);

    await controller.refreshOnReturn(generation);
    expect(calls, 2);
  });
}
