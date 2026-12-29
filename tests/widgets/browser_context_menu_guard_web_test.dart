import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/widgets/browser_context_menu_guard.dart';

class _WebGuardStore extends DirectoryStore {
  _WebGuardStore()
      : super.web('files', databaseName: 'context_menu_guard_test');

  @override
  Future<DirectorySnapshot> scanSnapshot() async => (
        files: {'root.txt': (size: 4, modified: DateTime(2025))},
        folders: {'Archive'},
      );
}

void main() {
  test('prevents context menus only inside a registered browser area', () {
    final token = Object();
    BrowserContextMenuGuard.register(
      token,
      (position) => position.dx >= 40 && position.dx < 160 && position.dy >= 50,
    );
    addTearDown(() => BrowserContextMenuGuard.unregister(token));

    final inside = web.MouseEvent(
      'contextmenu',
      web.MouseEventInit(
        bubbles: true,
        cancelable: true,
        clientX: 80,
        clientY: 90,
      ),
    );
    web.document.dispatchEvent(inside);
    expect(inside.defaultPrevented, isTrue);

    final outside = web.MouseEvent(
      'contextmenu',
      web.MouseEventInit(
        bubbles: true,
        cancelable: true,
        clientX: 20,
        clientY: 90,
      ),
    );
    web.document.dispatchEvent(outside);
    expect(outside.defaultPrevented, isFalse);

    BrowserContextMenuGuard.unregister(token);
    final afterRemoval = web.MouseEvent(
      'contextmenu',
      web.MouseEventInit(
        bubbles: true,
        cancelable: true,
        clientX: 80,
        clientY: 90,
      ),
    );
    web.document.dispatchEvent(afterRemoval);
    expect(afterRemoval.defaultPrevented, isFalse);
  });

  testWidgets('narrow Files drawer tree is inside the guarded area', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (_) => _WebGuardStore();
    addTearDown(() {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UnifiedFilesBrowserPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.folder_outlined));
    await tester.pumpAndSettle();
    final folder = find.byKey(const Key('unified-folder-tree:Archive'));
    final center = tester.getRect(folder).center;
    final event = web.MouseEvent(
      'contextmenu',
      web.MouseEventInit(
        bubbles: true,
        cancelable: true,
        clientX: center.dx.toInt(),
        clientY: center.dy.toInt(),
      ),
    );
    web.document.dispatchEvent(event);
    expect(event.defaultPrevented, isTrue);
  });
}
