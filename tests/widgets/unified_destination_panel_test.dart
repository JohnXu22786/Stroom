import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart' show idbFactoryBrowser;
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/widgets/unified_destination_panel.dart';

import '../qa/round14_qa_font_loader.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0;
      i < 200 && find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
      i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(find.byType(LinearProgressIndicator), findsNothing);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await _settle(tester);
}

void main() {
  late DirectoryStore store;
  String? destination;
  UnifiedConflictDecision? decision;
  setUp(() async {
    destination = 'pending';
    decision = null;
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase('destination_panel_test');
      store =
          DirectoryStore.web('files', databaseName: 'destination_panel_test');
      addTearDown(
          () => idbFactoryBrowser.deleteDatabase('destination_panel_test'));
    } else {
      final directory = await Directory.systemTemp.createTemp();
      store = DirectoryStore.native('files', documentsPath: directory.path);
      addTearDown(() => directory.delete(recursive: true));
    }
    DirectoryMode.open = (root) {
      expect(root, 'files');
      return store;
    };
    addTearDown(() => DirectoryMode.open = null);
    await store.createFolder('Source');
    await store.createFolder('Source/Child');
    await store.createFolder('Target');
    await store.write('note.txt', Uint8List.fromList([42]));
  });

  Future<void> open(
    WidgetTester tester, {
    UnifiedDestinationOperation operation = UnifiedDestinationOperation.copy,
    String initial = '',
    String sourceFile = 'note.txt',
    bool? canReplace,
    Brightness brightness = Brightness.light,
    double scale = 1,
    Locale locale = const Locale('en', 'US'),
  }) async {
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      theme: ThemeData(brightness: brightness),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale), disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                    onPressed: () async {
                      if (canReplace == null) {
                        destination = await showUnifiedDestinationPanel(context,
                            initialFolder: initial,
                            operation: operation,
                            sourceFolders: ['Source'],
                            sourceFiles: [sourceFile],
                            count: 2);
                      } else {
                        decision = await showUnifiedConflictDialog(context,
                            name: 'note.txt',
                            canReplace: canReplace,
                            hasRemaining: true);
                      }
                    },
                    child: const Text('Open'),
                  ))),
    ));
    await _tap(tester, find.text('Open'));
  }

  final create = find.byIcon(Icons.create_new_folder_outlined);
  final confirm = find.byType(FilledButton).last;
  bool enabled(WidgetTester tester) =>
      tester.widget<FilledButton>(confirm).onPressed != null;

  testWidgets('wide top destination panel visual contract', (tester) async {
    await loadRound14QaFonts();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, initial: 'Target');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/unified_destination_panel_top_wide.png'),
    );
  });

  for (final operation in UnifiedDestinationOperation.values) {
    testWidgets('$operation creates nested destinations before confirmation',
        (tester) async {
      final events = <DirectoryChange>[];
      final subscription = DirectoryMode.changes.listen(events.add);
      addTearDown(subscription.cancel);
      await open(tester, operation: operation);
      await _tap(tester, find.text('Target'));
      for (final name in ['First', 'Second']) {
        await _tap(tester, create);
        await tester.enterText(find.byType(TextField), name);
        await tester.pump();
        if (name == 'First') {
          // Hold the write and try both dismissals before a rebuild.
          final gate = Completer<void>();
          final pending = DirectoryMode.read(() => gate.future);
          await tester.tap(confirm);
          await tester.tap(find.text('Cancel').last);
          await tester.tapAt(const Offset(5, 5));
          await tester.idle();
          final current =
              ModalRoute.of(tester.element(find.byType(TextField)))!.isCurrent;
          gate.complete();
          await pending;
          await _settle(tester);
          expect(current, isTrue);
        } else {
          await _tap(tester, confirm);
        }
        expect(destination, 'pending');
        expect(find.text(name), findsOneWidget);
      }
      await _tap(tester, confirm);
      expect(destination, 'Target/First/Second');
      expect(events.last.from, destination);
      await tester.runAsync(() async {
        expect((await store.list('Target/First')).single.path, destination);
        expect(await store.read('note.txt'), [42]);
      });
    });
  }

  testWidgets(
      'invalid and colliding names retain input and allow correction or escape',
      (tester) async {
    await open(tester);
    await _tap(tester, create);
    final field = find.byType(TextField);
    for (final name in [' ', 'a/b', 'CON', '..', 'NOTE.txt', 'target']) {
      await tester.enterText(field, name);
      await tester.pump();
      expect(enabled(tester), isFalse, reason: name);
      expect(tester.widget<TextField>(field).controller!.text, name);
    }
    await tester.enterText(field, 'Next');
    await tester.pump();
    expect(enabled(tester), isTrue);
    await tester.runAsync(() => store.createFolder('Next'));
    await _tap(tester, confirm);
    expect(find.text('A file or folder with this name already exists.'),
        findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, 'Next');
    expect(enabled(tester), isFalse);
    for (final name in ['Next', 'Target']) {
      if (name == 'Target') {
        await tester.enterText(field, name);
        await tester.pump();
      }
      expect(enabled(tester), isFalse);
      await tester.runAsync(() =>
          DirectoryMode.change('files', name, null, () => store.delete(name)));
      await _settle(tester);
      expect(tester.widget<TextField>(field).controller!.text, name);
      expect(enabled(tester), isTrue,
          reason: 'A deleted entry must no longer block creation');
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(destination, isNull);
    await tester.runAsync(() async {
      expect(await store.read('note.txt'), [42]);
      expect((await store.list()).length, 2);
      await store.createFolder('Parent');
    });
    await open(tester, initial: 'Parent');
    await _tap(tester, create);
    await tester.enterText(field, 'Retained');
    await tester.pump();
    expect(enabled(tester), isTrue);
    await tester.runAsync(() => DirectoryMode.change(
        'files', 'Parent', null, () => store.delete('Parent')));
    await _settle(tester);
    expect(enabled(tester), isFalse, reason: 'Parent no longer exists');
    expect(tester.widget<TextField>(field).decoration!.error, isNotNull);
    await tester.runAsync(() => DirectoryMode.change(
        'files', 'Parent', 'Parent', () => store.createFolder('Parent')));
    await _settle(tester);
    expect(tester.widget<TextField>(field).controller!.text, 'Retained');
    expect(enabled(tester), isTrue);
    await _tap(tester, confirm);
    await _tap(tester, confirm);
    expect(destination, 'Parent/Retained');
  });

  testWidgets(
      'descendants and same-location moves are unavailable but root copy is legal',
      (tester) async {
    await open(tester,
        operation: UnifiedDestinationOperation.move, initial: 'Source/Child');
    expect(enabled(tester), isFalse);
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull);
    await _tap(tester, find.byIcon(Icons.more_horiz));
    await tester.runAsync(() => DirectoryMode.change('files', 'Elsewhere',
        'Elsewhere', () => store.createFolder('Elsewhere')));
    await tester.pump();
    expect(find.text('Source'), findsOneWidget,
        reason: 'Background changes should not close the ancestor list');
    await _settle(tester);
    await _tap(tester, find.text('Source'));
    expect(enabled(tester), isFalse);
    await _tap(tester, find.byIcon(Icons.home_outlined));
    expect(enabled(tester), isFalse);
    await _tap(tester, find.text('Target'));
    expect(enabled(tester), isTrue);
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.tap(confirm);
    await _settle(tester);
    expect(destination, 'pending',
        reason: 'Navigation invalidates the old confirmation immediately');
    await _tap(tester, find.text('Elsewhere'));
    expect(enabled(tester), isTrue);
    await tester.runAsync(() => DirectoryMode.change(
        'files', 'Elsewhere', null, () => store.delete('Elsewhere')));
    await tester.pump();
    expect(enabled(tester), isFalse,
        reason: 'Do not confirm a deleted destination while refreshing');
    await _settle(tester);
    expect(enabled(tester), isFalse);
    await _tap(tester, find.text('Cancel'));
    expect(destination, isNull);
    await open(tester);
    await _tap(tester, confirm);
    expect(destination, '');
    await tester.runAsync(
        () => store.write('Target/other.txt', Uint8List.fromList([1])));
    await open(tester,
        operation: UnifiedDestinationOperation.move,
        sourceFile: 'Target/other.txt');
    expect(enabled(tester), isTrue,
        reason: 'Moving a mixed selection still changes one parent');
    await _tap(tester, confirm);
    expect(destination, '');
  });

  testWidgets(
      'conflict decisions default to keep both, gate and reconfirm replacement',
      (tester) async {
    await open(tester, canReplace: false);
    await _tap(tester, find.text('Cancel'));
    expect(decision, isNull);
    await open(tester, canReplace: false);
    expect(find.text('Replace'), findsNothing);
    await _tap(tester, confirm);
    expect(decision,
        (action: UnifiedConflictAction.keepBoth, applyToRemaining: false));
    await open(tester, canReplace: true);
    await _tap(tester, find.text('Skip'));
    await _tap(tester, find.byType(Checkbox));
    await _tap(tester, confirm);
    expect(
        decision, (action: UnifiedConflictAction.skip, applyToRemaining: true));
    decision = null;
    await open(tester, canReplace: true);
    // No frame between changing the radio and confirming the choice.
    await tester.tap(find.text('Replace'));
    await tester.tap(confirm);
    await _settle(tester);
    expect(decision, isNull);
    await _tap(tester, find.text('Cancel').last);
    expect(decision, isNull);
    await _tap(tester, confirm);
    await _tap(tester, confirm);
    expect(decision,
        (action: UnifiedConflictAction.replace, applyToRemaining: false));
  });

  testWidgets(
      'top panel stays usable across viewports with scaled text and keyboard',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(844, 390),
      Size(768, 1024),
      Size(1024, 768),
      Size(1440, 900),
      Size(1536, 920)
    ]) {
      tester.view.physicalSize = size;
      await open(tester,
          scale: 1.5,
          brightness: size.width > 350 ? Brightness.dark : Brightness.light,
          locale: const Locale('de', 'DE'));
      final panel =
          find.ancestor(of: create, matching: find.byType(Material)).last;
      expect(tester.getTopLeft(panel).dy, lessThan(40));
      expect(tester.getSize(panel).width, lessThanOrEqualTo(640));
      await _tap(tester, create);
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * .48);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Item${size.width}');
      await tester.pump();
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(confirm).dy,
          lessThanOrEqualTo(size.height - tester.view.viewInsets.bottom));
      expect(confirm.hitTestable(), findsOneWidget);
      await tester.tap(confirm);
      await _settle(tester);
      tester.view.resetViewInsets();
      await _settle(tester);
      await _tap(tester, confirm);
      expect(destination, 'Item${size.width}');
      expect(tester.takeException(), isNull);
    }
  });
}
