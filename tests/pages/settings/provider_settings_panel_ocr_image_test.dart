import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/provider_settings_panel.dart';
import 'package:stroom/providers/provider_config.dart';

void main() {
  testWidgets(
      'OCR provider image defaults persist custom dimensions and quality',
      (tester) async {
    ProviderConfigItem? saved;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                saved = await showProviderSettingsPanel(
                  context: context,
                  providerType: 'ocr',
                  config: ProviderConfigItem(
                    providerName: 'OCR provider',
                    host: 'https://example.invalid',
                    key: 'key',
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parameter settings'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const Key('ocr_provider_image_processing_mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom…').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('ocr_provider_image_max_dimension')),
      '1800',
    );
    await tester.enterText(
      find.byKey(const Key('ocr_provider_image_quality')),
      '88',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved?.typeConfig['ocrImageProcessingMode'], 'custom');
    expect(saved?.typeConfig['ocrImageMaxDimension'], 1800);
    expect(saved?.typeConfig['ocrImageQuality'], 88);
  });
}
