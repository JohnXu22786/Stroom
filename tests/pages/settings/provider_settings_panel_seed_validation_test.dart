import 'package:stroom/pages/llm_param_settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/provider_settings_panel.dart';
import 'package:stroom/providers/provider_config.dart';

Future<ProviderConfigItem?> _openAndSave(
  WidgetTester tester, {
  required bool enableSeed,
  String? seed,
}) async {
  ProviderConfigItem? saved;
  tester.view.physicalSize = const Size(1600, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () async {
                saved = await showProviderSettingsPanel(
                  context: context,
                  config: ProviderConfigItem(
                    providerName: 'Test Provider',
                    host: 'https://api.example.com/v1',
                    key: 'test-key',
                    typeConfig: {
                      'enableSeed': enableSeed,
                      if (seed != null) 'seed': int.parse(seed),
                    },
                  ),
                  providerType: 'llm',
                );
              },
              child: const Text('Open provider settings'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open provider settings'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Parameter settings'));
  await tester.pumpAndSettle();

  if (enableSeed && seed != null) {
    final row = find.byWidgetPredicate((widget) =>
        widget is LlmParamSettingRow && widget.subtitle.startsWith('seed ·'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(
        find.descendant(of: row, matching: find.byIcon(Icons.expand_more)));
    await tester.pumpAndSettle();
    final seedField = find
        .byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.keyboardType == TextInputType.number,
        )
        .last;
    await tester.enterText(seedField, seed);
  }
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
  return saved;
}

void main() {
  testWidgets('enabled provider seed cannot be saved empty', (tester) async {
    final saved = await _openAndSave(tester, enableSeed: true);

    expect(saved, isNull);
    expect(find.text('Random seed is enabled but empty.'), findsOneWidget);
  });

  testWidgets('enabled provider seed saves a valid integer', (tester) async {
    final saved = await _openAndSave(tester, enableSeed: true, seed: '42');

    expect(saved, isNotNull);
    expect(saved!.typeConfig['enableSeed'], isTrue);
    expect(saved.typeConfig['seed'], 42);
  });

  testWidgets('disabled provider seed may remain empty', (tester) async {
    final saved = await _openAndSave(tester, enableSeed: false);

    expect(saved, isNotNull);
    expect(saved!.typeConfig['enableSeed'], isFalse);
    expect(saved.typeConfig.containsKey('seed'), isFalse);
  });
}
