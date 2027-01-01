import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/provider_settings_panel.dart';
import 'package:stroom/providers/provider_config.dart';

void main() {
  testWidgets('ASR compression defaults to auto and saves selected codec', (
    tester,
  ) async {
    ProviderConfigItem? saved;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await showProviderSettingsPanel(
                    context: context,
                    config: ProviderConfigItem(
                      providerName: 'ASR provider',
                      host: 'https://api.example.com',
                      key: 'test-key',
                    ),
                    providerType: 'asr',
                  );
                },
                child: const Text('Open provider settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open provider settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parameter settings'));
    await tester.pumpAndSettle();

    final compression = find.byWidgetPredicate(
      (widget) => widget is DropdownButton<String> && widget.value == 'auto',
    );
    expect(compression, findsOneWidget);
    await tester.ensureVisible(compression);
    await tester.pumpAndSettle();
    await tester.tap(compression);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FLAC (lossless, ~2x, recommended)').last);
    await tester.pumpAndSettle();
    final save = find.text('Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(saved?.typeConfig['compression'], 'flac');
    expect(tester.takeException(), isNull);
  });

  testWidgets('ASR settings normalize unsupported saved enum values', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showProviderSettingsPanel(
                  context: context,
                  config: ProviderConfigItem(
                    providerName: 'ASR provider',
                    host: 'https://api.example.com',
                    key: 'test-key',
                    typeConfig: {
                      'preprocessing': 'legacyPreprocessing',
                      'chunking': 'legacyChunking',
                      'fallbackMethod': 'legacyFallback',
                    },
                  ),
                  providerType: 'asr',
                ),
                child: const Text('Open provider settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open provider settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parameter settings'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final expected in ['none', 'silence', 'all']) {
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is DropdownButton<String> && widget.value == expected,
        ),
        findsOneWidget,
      );
    }

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('ASR preprocessing defaults to none and preserves saved choice', (
    tester,
  ) async {
    for (final testCase in [
      (saved: <String, dynamic>{}, expected: 'none'),
      (
        saved: <String, dynamic>{'preprocessing': 'resampleMono'},
        expected: 'resampleMono',
      ),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showProviderSettingsPanel(
                    context: context,
                    config: ProviderConfigItem(
                      providerName: 'ASR provider',
                      host: 'https://api.example.com',
                      key: 'test-key',
                      typeConfig: testCase.saved,
                    ),
                    providerType: 'asr',
                  ),
                  child: const Text('Open provider settings'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open provider settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parameter settings'));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is DropdownButton<String> &&
              widget.value == testCase.expected,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  test(
    'resampling label is not marked recommended in any supported locale',
    () async {
      final recommendationMarker = RegExp(
        r'recommended|recommand|recomend|empfohlen|推奨|推荐|권장|موصى',
        caseSensitive: false,
      );

      for (final locale in AppLocalizations.supportedLocales) {
        final localizations = await AppLocalizations.delegate.load(locale);
        expect(
          localizations.providerPreprocessResample,
          isNot(contains(recommendationMarker)),
          reason: 'The resampling option should not be recommended in $locale.',
        );
      }
    },
  );
}
