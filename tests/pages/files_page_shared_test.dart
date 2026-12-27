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

void main() {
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
