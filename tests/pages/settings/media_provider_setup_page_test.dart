import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/media_provider_setup_page.dart';

void main() {
  test('module endpoints match their production OpenAI routes', () {
    expect(mediaModuleEndpointPath('ocr'), '/v1/chat/completions');
    expect(mediaModuleEndpointPath('asr'), '/v1/audio/transcriptions');
    expect(mediaModuleEndpointPath('tts'), '/v1/audio/speech');
  });

  testWidgets('directory returns a module-specific official OpenAI preset', (
    tester,
  ) async {
    MediaProviderPreset? selected;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                selected = await showMediaProviderSetup(
                  context: context,
                  providerType: 'asr',
                );
              },
              child: const Text('Add'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();

    expect(selected?.id, 'openai-api');
    expect(selected?.endpointType, 'openai');
    expect(selected?.credentialConnector, 'openai-api');
    expect(selected?.host, 'https://api.openai.com/v1/audio/transcriptions');
  });
}
