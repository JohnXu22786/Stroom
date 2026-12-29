import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/tts_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

// Stream metadata and one short audio frame from the checked-in FLAC fixture,
// without its large padding block. Rebuild the padding below to retain the
// capture's original 1 KB file-size display.
const _ttsFlacCoreBase64 =
    'ZkxhQwAAACICQAJAAAALAAAMAfQA8AAAAyBq0A9H2K1PEgBbIrLKpI94BAAALAwAAABMYXZmNjEuNy4xMDMBAAAAFAAAAGVuY29kZXI9TGF2ZjYxLjcuMTAz//gkCADKAAAAznb/+GQIAd/lAAAAzwo=';

Uint8List _ttsFlacFixture() {
  final core = base64Decode(_ttsFlacCoreBase64);
  const metadataEnd = 90;
  const paddingLength = 907;
  return Uint8List.fromList([
    ...core.take(metadataEnd),
    0x81,
    0x00,
    0x03,
    0x8b,
    ...Uint8List(paddingLength),
    ...core.skip(metadataEnd),
  ]);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sandbox =
      kIsWeb ? null : await Directory.systemTemp.createTemp('qa-tts-badge-');
  final databaseName = 'qa_tts_badge_${DateTime.now().microsecondsSinceEpoch}';
  DirectoryMode.enabled = true;
  DirectoryMode.unified = true;
  DirectoryMode.open = (root) => kIsWeb
      ? DirectoryStore.web(root, databaseName: databaseName)
      : DirectoryStore.native(root, documentsPath: sandbox!.path);
  await (await DirectoryMode.store('tts_audio')).writeCreatedWithVersion(
    'TTS sample.flac',
    _ttsFlacFixture(),
    DateTime.utc(2026, 1, 1),
  );

  final query = Uri.base.queryParameters;
  final localeParts = (query['locale'] ?? 'en-US').split('-');
  final locale = Locale(
    localeParts.first,
    localeParts.length > 1 ? localeParts[1] : null,
  );
  final brightness =
      query['theme'] == 'dark' ? Brightness.dark : Brightness.light;
  final textScale = double.tryParse(query['scale'] ?? '') ?? 1;

  runApp(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: brightness,
          ),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const TtsPage(),
      ),
    ),
  );
}
