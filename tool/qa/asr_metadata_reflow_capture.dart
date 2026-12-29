import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/asr_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sandbox =
      kIsWeb ? null : await Directory.systemTemp.createTemp('qa-asr-');
  final databaseName = 'qa_asr_${DateTime.now().microsecondsSinceEpoch}';
  DirectoryMode.enabled = true;
  DirectoryMode.unified = true;
  DirectoryMode.open = (root) => kIsWeb
      ? DirectoryStore.web(root, databaseName: databaseName)
      : DirectoryStore.native(root, documentsPath: sandbox!.path);
  final store = await DirectoryMode.store('tts_audio');
  await store.writeCreatedWithVersion(
    'ASR sample audio.wav',
    _longWavFixture(),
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
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const AsrPage(),
      ),
    ),
  );
}

Uint8List _longWavFixture() {
  const headerLength = 44;
  const sampleRate = 408;
  const dataLength = 123456 * sampleRate;
  const length = headerLength + dataLength;
  final bytes = Uint8List(length);
  bytes.fillRange(headerLength, length, 0x80); // 8-bit PCM silence.
  final header = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, 'RIFF'.codeUnits);
  header.setUint32(4, length - 8, Endian.little);
  bytes.setRange(8, 12, 'WAVE'.codeUnits);
  bytes.setRange(12, 16, 'fmt '.codeUnits);
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // mono
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate, Endian.little);
  header.setUint16(32, 1, Endian.little);
  header.setUint16(34, 8, Endian.little);
  bytes.setRange(36, 40, 'data'.codeUnits);
  header.setUint32(40, dataLength, Endian.little);
  return bytes;
}
