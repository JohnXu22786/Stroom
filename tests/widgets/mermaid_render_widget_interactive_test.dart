import 'dart:convert';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/widgets/mermaid_canvas.dart';
import 'package:stroom/widgets/folder_picker_dialog.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

import '../fake_file_picker.dart';

void main() {
  testWidgets('renders the diagram with native MermaidDiagram', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MermaidRenderWidget(mermaidCode: 'graph TD\nA-->B'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(MermaidDiagram), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows source and restores diagram from toolbar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MermaidRenderWidget(mermaidCode: 'graph TD\nA-->B'),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.code));
    await tester.pumpAndSettle();
    expect(find.text('graph TD\nA-->B'), findsOneWidget);
    expect(find.byIcon(Icons.zoom_in, skipOffstage: false), findsNothing);
    expect(tester.getSize(find.byIcon(Icons.image).last).height,
        lessThanOrEqualTo(20));
    await tester.tap(find.byTooltip('View diagram').last);
    await tester.pumpAndSettle();
    expect(find.byType(MermaidDiagram), findsOneWidget);
  });

  testWidgets('empty source presents an intentional empty state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MermaidRenderWidget(mermaidCode: '  ')),
      ),
    );
    expect(find.byType(MermaidDiagram), findsNothing);
    expect(find.byIcon(Icons.insert_chart_outlined), findsOneWidget);
    expect(find.byIcon(Icons.save), findsNothing);
  });

  testWidgets('invalid source presents renderer diagnostics', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MermaidRenderWidget(
              height: 160, mermaidCode: 'not a mermaid diagram'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Diagram rendering error'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);
    await tester.ensureVisible(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(find.byType(OutlinedButton).hitTestable(), findsOneWidget);
    final canvasKey =
        tester.widget<MermaidCanvas>(find.byType(MermaidCanvas)).key;
    await tester.tap(find.byType(OutlinedButton));
    await tester.pump();
    expect(
      tester.widget<MermaidCanvas>(find.byType(MermaidCanvas)).key,
      isNot(same(canvasKey)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Diagram rendering error'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('View source exports the original UTF-8 Mermaid file',
      (tester) async {
    final picker = FakeFilePicker();
    final originalPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = originalPicker);

    const code = 'graph TD\n  A[导出] --> B\n';
    await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MermaidRenderWidget(mermaidCode: code))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.code));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();
    expect(picker.lastBytes, utf8.encode(code));
    expect(picker.lastFileName, 'code.mmd');
    expect(find.byType(FolderPickerDialog), findsNothing);
  });

  testWidgets('save action writes Mermaid source into text storage',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    TextManifest.invalidateCache();
    addTearDown(TextManifest.invalidateCache);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MermaidRenderWidget(mermaidCode: 'graph TD\nA-->B'),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();
    expect(find.byType(FolderPickerDialog), findsOneWidget);
    await tester.tap(find.text('Root'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final record = (await TextManifest.loadRecordsUncached())
        .singleWhere((item) => item.format == 'mmd');
    expect(record.name, 'graph TD');
    expect(await TextManifest.readText(record.storagePath), 'graph TD\nA-->B');
    expect(tester.takeException(), isNull);
  });
}
