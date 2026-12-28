import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/unified_rename.dart';

void main() {
  testWidgets('rename format selector renders in a browser viewport', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'notes');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => UnifiedRenameFileDialog(
                controller: controller,
                initialFormat: 'txt',
                formatOptions: const ['txt', 'md'],
              ),
            ),
            child: const Text('rename'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('rename'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('fm_rename_file_format_dropdown')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
