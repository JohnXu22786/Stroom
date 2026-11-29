// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/tts_provider.dart';
import 'package:stroom/utils/audio_utils.dart';

class _AudioAdapter implements HttpClientAdapter {
  _AudioAdapter(this.audio);

  final Uint8List audio;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<dynamic>? cancelFuture,
  ) async =>
      ResponseBody.fromBytes(audio, 200);

  @override
  void close({bool force = false}) {}
}

class _ChunkedAudioAdapter implements HttpClientAdapter {
  _ChunkedAudioAdapter(this.audio);

  final Uint8List audio;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<dynamic>? cancelFuture,
  ) async {
    final chunks = <Uint8List>[];
    for (var offset = 0; offset < audio.length; offset += 11) {
      final end = (offset + 11).clamp(0, audio.length);
      chunks.add(Uint8List.sublistView(audio, offset, end));
    }
    return ResponseBody(Stream<Uint8List>.fromIterable(chunks), 200);
  }

  @override
  void close({bool force = false}) {}
}

Uint8List _wavWithSamples(List<int> samples) {
  final pcm = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    pcm.setInt16(i * 2, samples[i], Endian.little);
  }
  return pcmToWav(pcm.buffer.asUint8List());
}

Uint8List _extensibleWavWithSamples(List<int> samples) {
  final pcm = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    pcm.setInt16(i * 2, samples[i], Endian.little);
  }
  final pcmBytes = pcm.buffer.asUint8List();
  final wav = Uint8List(68 + pcmBytes.length);
  final bytes = ByteData.sublistView(wav);

  void writeTag(int offset, String tag) {
    wav.setRange(offset, offset + 4, tag.codeUnits);
  }

  writeTag(0, 'RIFF');
  bytes.setUint32(4, wav.length - 8, Endian.little);
  writeTag(8, 'WAVE');
  writeTag(12, 'fmt ');
  bytes.setUint32(16, 40, Endian.little);
  bytes.setUint16(20, 0xfffe, Endian.little);
  bytes.setUint16(22, 1, Endian.little);
  bytes.setUint32(24, 24000, Endian.little);
  bytes.setUint32(28, 48000, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  bytes.setUint16(36, 22, Endian.little);
  bytes.setUint16(38, 16, Endian.little);
  bytes.setUint32(40, 4, Endian.little);
  bytes.setUint32(44, 1, Endian.little);
  bytes.setUint16(48, 0, Endian.little);
  bytes.setUint16(50, 0x0010, Endian.little);
  wav.setRange(52, 60, [0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71]);
  writeTag(60, 'data');
  bytes.setUint32(64, pcmBytes.length, Endian.little);
  wav.setRange(68, wav.length, pcmBytes);
  return wav;
}

List<int> _wavSamples(Uint8List wav) {
  final pcm = ByteData.sublistView(wav, 44);
  return List.generate(
    pcm.lengthInBytes ~/ 2,
    (index) => pcm.getInt16(index * 2, Endian.little),
  );
}

List<int> _pcmSamples(Uint8List pcmBytes) {
  final pcm = ByteData.sublistView(pcmBytes);
  return List.generate(
    pcm.lengthInBytes ~/ 2,
    (index) => pcm.getInt16(index * 2, Endian.little),
  );
}

Uint8List _joinChunks(List<Uint8List> chunks) {
  final bytes = BytesBuilder();
  for (final chunk in chunks) {
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

void main() {
  test('applies a string volume override to streamed PCM WAV output', () async {
    final source = _wavWithSamples([1000, -2000, 12000, -16000]);
    final provider = CustomTTSProvider(
      baseUrl: 'https://tts.example.com/speech',
      apiKey: 'test-key',
      dio: Dio()..httpClientAdapter = _ChunkedAudioAdapter(source),
    );

    final streamed = await provider
        .streamSynthesize('hello', params: {'volume': '0.5'}).toList();

    expect(_wavSamples(_joinChunks(streamed)), [500, -1000, 6000, -8000]);
  });

  test('uses unity gain for an invalid string volume override', () async {
    final source = _wavWithSamples([1000, -2000]);
    final provider = CustomTTSProvider(
      baseUrl: 'https://tts.example.com/speech',
      apiKey: 'test-key',
      dio: Dio()..httpClientAdapter = _ChunkedAudioAdapter(source),
    );

    final streamed = await provider
        .streamSynthesize('hello', params: {'volume': 'loud'}).toList();

    expect(_wavSamples(_joinChunks(streamed)), [1000, -2000]);
  });

  test(
    'applies configured volume to PCM WAV output and preserves 1.0',
    () async {
      final source = _wavWithSamples([1000, -2000, 12000, -16000]);

      Future<Uint8List> synthesizeAt(double volume) async {
        final provider = CustomTTSProvider(
          baseUrl: 'https://tts.example.com/speech',
          apiKey: 'test-key',
          dio: Dio()..httpClientAdapter = _AudioAdapter(source),
        );
        return provider.synthesize('hello', params: {'volume': volume});
      }

      expect(_wavSamples(await synthesizeAt(0.5)), [500, -1000, 6000, -8000]);
      expect(_wavSamples(await synthesizeAt(1.5)), [
        1500,
        -3000,
        18000,
        -24000,
      ]);
      expect(await synthesizeAt(1.0), source);

      final streamingProvider = CustomTTSProvider(
        baseUrl: 'https://tts.example.com/speech',
        apiKey: 'test-key',
        dio: Dio()..httpClientAdapter = _ChunkedAudioAdapter(source),
      );
      final streamed = await streamingProvider
          .streamSynthesize('hello', params: {'volume': 0.5}).toList();
      expect(streamed, hasLength(greaterThan(1)));
      expect(_wavSamples(_joinChunks(streamed)), [500, -1000, 6000, -8000]);

      final extensibleWav = _extensibleWavWithSamples([
        1000,
        -2000,
        12000,
        -16000,
      ]);
      final extensibleProvider = CustomTTSProvider(
        baseUrl: 'https://tts.example.com/speech',
        apiKey: 'test-key',
        dio: Dio()..httpClientAdapter = _ChunkedAudioAdapter(extensibleWav),
      );
      final extensibleChunks = await extensibleProvider
          .streamSynthesize('hello', params: {'volume': 0.5}).toList();
      final scaledExtensible = _joinChunks(extensibleChunks);
      expect(scaledExtensible.sublist(0, 68), extensibleWav.sublist(0, 68));
      expect(_pcmSamples(Uint8List.sublistView(scaledExtensible, 68)), [
        500,
        -1000,
        6000,
        -8000,
      ]);

      final webm = Uint8List.fromList([
        0x1a,
        0x45,
        0xdf,
        0xa3,
        0x93,
        0x42,
        0x82,
        0x84,
        0x77,
        0x65,
        0x62,
        0x6d,
      ]);
      final webmProvider = CustomTTSProvider(
        baseUrl: 'https://tts.example.com/speech',
        apiKey: 'test-key',
        dio: Dio()..httpClientAdapter = _ChunkedAudioAdapter(webm),
      );
      final webmChunks = await webmProvider
          .streamSynthesize('hello', params: {'volume': 0.5}).toList();
      expect(_joinChunks(webmChunks), webm);

      final rawPcm = Uint8List.sublistView(source, 44);
      final pcmProvider = CustomTTSProvider(
        baseUrl: 'https://tts.example.com/speech',
        apiKey: 'test-key',
        dio: Dio()..httpClientAdapter = _ChunkedAudioAdapter(rawPcm),
      );
      final pcmChunks = await pcmProvider.streamSynthesize('hello',
          params: {'format': 'pcm', 'volume': 0.5}).toList();
      expect(_pcmSamples(_joinChunks(pcmChunks)), [500, -1000, 6000, -8000]);
    },
  );
}
