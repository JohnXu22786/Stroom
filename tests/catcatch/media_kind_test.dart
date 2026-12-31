import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:stroom/catcatch/models/catcatch_task.dart';
import 'package:stroom/catcatch/models/media_kind.dart';
import 'package:stroom/catcatch/models/media_resource.dart';

import 'init_only_fixture.dart';

void main() {
  late Directory directory;
  late CatCatchTask task;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('catcatch_kind_');
    task = CatCatchTask(
      id: 'download',
      url: 'https://example.com/media',
      expectedDurationSec: 0,
      createdAt: DateTime(2026),
      selectedMedia: const MediaResource(
        url: 'https://example.com/media',
        name: 'media',
        ext: 'mp3',
        mimeType: 'audio/mpeg',
      ),
    );
  });

  tearDown(() async => directory.delete(recursive: true));

  test('HTML cannot pass as any single-kind media format', () async {
    for (final extension in [
      'mp3',
      'wav',
      'm4a',
      'aac',
      'wma',
      'opus',
      'weba',
      'flac',
      'ogv',
      'mkv',
      'avi',
      'flv',
      'wmv',
      'ev1',
      'mpeg',
      'mpg',
    ]) {
      final path = p.join(directory.path, 'media.$extension');
      await File(path).writeAsString('<!doctype html><html>Not found</html>');
      expect(
          await catCatchMediaKindFromFile(task, path), CatCatchMediaKind.other,
          reason: extension);
    }
  });

  test('missing file and wrong signature fail despite an audio MIME', () async {
    final missing = p.join(directory.path, 'missing.mp3');
    expect(await catCatchMediaKindFromFile(task, missing),
        CatCatchMediaKind.other);

    final wrong = p.join(directory.path, 'invalid.mp3');
    await File(wrong).writeAsBytes([0xff, 0xfb, 0, 0]);
    expect(
        await catCatchMediaKindFromFile(task, wrong), CatCatchMediaKind.other);

    final unknown = p.join(directory.path, 'unknown.bin');
    await File(unknown).writeAsString('not media');
    expect(await catCatchMediaKindFromFile(task, unknown),
        CatCatchMediaKind.other);

    final truncated = p.join(directory.path, 'truncated.wav');
    await File(truncated).writeAsBytes([
      ...'RIFF'.codeUnits,
      0,
      0,
      0,
      0,
      ...'WAVE'.codeUnits,
    ]);
    expect(await catCatchMediaKindFromFile(task, truncated),
        CatCatchMediaKind.other);
  });

  test('raw MP3 frames and audio in an M4A container remain audio', () async {
    final tagged =
        await File(p.join('tests', 'fixtures', 'catcatch', 'audio_only.mp3'))
            .readAsBytes();
    final id3Size =
        (tagged[6] << 21) | (tagged[7] << 14) | (tagged[8] << 7) | tagged[9];
    final raw = p.join(directory.path, 'raw.mp3');
    await File(raw).writeAsBytes(tagged.sublist(10 + id3Size));
    expect(await catCatchMediaKindFromFile(task, raw), CatCatchMediaKind.audio);

    final m4a = p.join(directory.path, 'audio.m4a');
    await File(p.join('tests', 'fixtures', 'catcatch', 'audio_only.mp4'))
        .copy(m4a);
    expect(await catCatchMediaKindFromFile(task, m4a), CatCatchMediaKind.audio);
  });

  test('simple audio headers without complete frames are not media', () async {
    final truncated = <String, List<int>>{
      'mp3': [0xff, 0xe3, 0x38, 0xc0, 0],
      'wav': [
        ...'RIFF'.codeUnits,
        40,
        0,
        0,
        0,
        ...'WAVEfmt '.codeUnits,
        16,
        0,
        0,
        0,
        1,
        0,
        1,
        0,
        0x40,
        0x1f,
        0,
        0,
        0x80,
        0x3e,
        0,
        0,
        2,
        0,
        16,
        0,
        ...'data'.codeUnits,
        4,
        0,
        0,
        0,
      ],
      'aac': [0xff, 0xf1, 0x6c, 0x40, 0x01, 0x1f, 0xfc, 0],
      'flac': [
        ...'fLaC'.codeUnits,
        0x80,
        0,
        0,
        34,
        ...List<int>.filled(34, 0),
      ],
    };
    for (final entry in truncated.entries) {
      final path = p.join(directory.path, 'truncated.${entry.key}');
      await File(path).writeAsBytes(entry.value);
      expect(
          await catCatchMediaKindFromFile(task, path), CatCatchMediaKind.other,
          reason: entry.key);
    }
  });

  test('actual WAV, AAC, MP3 and FLAC payloads remain audio', () async {
    for (final extension in ['wav', 'aac', 'mp3', 'flac']) {
      final path = p.join(directory.path, 'actual.$extension');
      await File(
              p.join('tests', 'fixtures', 'catcatch', 'audio_only.$extension'))
          .copy(path);
      expect(
          await catCatchMediaKindFromFile(task, path), CatCatchMediaKind.audio,
          reason: extension);
    }
  });

  test('FLAC metadata and frame header alone are not completed audio',
      () async {
    final bytes = await File(
      p.join('tests', 'fixtures', 'catcatch', 'audio_only.flac'),
    ).readAsBytes();
    var frameStart = 4;
    while (true) {
      final metadataHeader = bytes[frameStart];
      final size = (bytes[frameStart + 1] << 16) |
          (bytes[frameStart + 2] << 8) |
          bytes[frameStart + 3];
      frameStart += 4 + size;
      if ((metadataHeader & 0x80) != 0) break;
    }
    expect(bytes.sublist(frameStart, frameStart + 2), [0xff, 0xf8]);
    final path = p.join(directory.path, 'header_only.flac');
    await File(path).writeAsBytes(bytes.sublist(0, frameStart + 8));
    expect(
        await catCatchMediaKindFromFile(task, path), CatCatchMediaKind.other);
  });

  test('FLAC sample-size code 7 proves valid 32-bit audio', () async {
    final file = File(p.join(directory.path, '32_bit.flac'));
    await file.writeAsBytes(flac32BitFixture());
    expect(await catCatchVerifiedMediaFromPath(file.path),
        (kind: CatCatchMediaKind.audio, extension: '.flac'));
  });

  test('FLAC sample-size code 3 remains reserved despite valid checksums',
      () async {
    final file = File(p.join(directory.path, 'reserved.flac'));
    await file.writeAsBytes(flac32BitFixture(sampleSizeCode: 3));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  test('32-bit FLAC still requires a valid header checksum', () async {
    final bytes = flac32BitFixture();
    bytes[48] ^=
        1; // CRC-8 after the 42-byte metadata and six-byte frame header.
    final file = File(p.join(directory.path, 'bad_crc.flac'));
    await file.writeAsBytes(bytes);
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  test('FLV video command tag does not prove encoded video', () async {
    final file = File(p.join(directory.path, 'command.flv'));
    await file.writeAsBytes(flvVideoTagFixture([0x52, 0]));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  test('ASF stream type wins over WMA and WMV filenames and source MIME',
      () async {
    final audio = p.join(directory.path, 'audio_as_video.wmv');
    await File(p.join('tests', 'fixtures', 'catcatch', 'audio_only.wma'))
        .copy(audio);
    expect(
        await catCatchMediaKindFromFile(task, audio), CatCatchMediaKind.audio);

    final video = p.join(directory.path, 'video_as_audio.wma');
    await File(p.join('tests', 'fixtures', 'catcatch', 'video_only.wmv'))
        .copy(video);
    expect(
        await catCatchMediaKindFromFile(task, video), CatCatchMediaKind.video);

    final mixed = p.join(directory.path, 'mixed_as_audio.wma');
    await File(p.join('tests', 'fixtures', 'catcatch', 'video_with_audio.wmv'))
        .copy(mixed);
    expect(
        await catCatchMediaKindFromFile(task, mixed), CatCatchMediaKind.video);
  });

  test('ASF header without a provable stream is not media', () async {
    final source =
        await File(p.join('tests', 'fixtures', 'catcatch', 'audio_only.wma'))
            .readAsBytes();
    final header = source.sublist(0, 30);
    header.setRange(16, 24, [30, 0, 0, 0, 0, 0, 0, 0]);
    header.setRange(24, 28, [0, 0, 0, 0]);
    final path = p.join(directory.path, 'empty.wma');
    await File(path).writeAsBytes(header);
    expect(
        await catCatchMediaKindFromFile(task, path), CatCatchMediaKind.other);
  });

  test('ASF stream headers without Data Object packets are not media',
      () async {
    for (final fixtureName in ['audio_only.wma', 'video_only.wmv']) {
      final source = await File(
        p.join('tests', 'fixtures', 'catcatch', fixtureName),
      ).readAsBytes();
      final headerSize = source.sublist(16, 24).reversed.fold<int>(
            0,
            (size, byte) => (size << 8) | byte,
          );
      final headerOnly = p.join(directory.path, 'header_$fixtureName');
      await File(headerOnly).writeAsBytes(source.sublist(0, headerSize));
      expect(await catCatchMediaKindFromFile(task, headerOnly),
          CatCatchMediaKind.other,
          reason: fixtureName);

      final emptyData = p.join(directory.path, 'empty_data_$fixtureName');
      final bytes = source.sublist(0, headerSize + 50);
      bytes.setRange(
          headerSize + 16, headerSize + 24, [50, 0, 0, 0, 0, 0, 0, 0]);
      await File(emptyData).writeAsBytes(bytes);
      expect(await catCatchMediaKindFromFile(task, emptyData),
          CatCatchMediaKind.other,
          reason: '$fixtureName with empty Data Object');

      final partialPacket =
          p.join(directory.path, 'partial_packet_$fixtureName');
      final oneByteData = source.sublist(0, headerSize + 51);
      oneByteData.setRange(
          headerSize + 16, headerSize + 24, [51, 0, 0, 0, 0, 0, 0, 0]);
      await File(partialPacket).writeAsBytes(oneByteData);
      expect(await catCatchMediaKindFromFile(task, partialPacket),
          CatCatchMediaKind.other,
          reason: '$fixtureName with an incomplete packet');
    }
  });

  test('AVI and MPEG container tracks decide the saved media kind', () async {
    for (final (name, kind) in [
      ('audio_only.avi', CatCatchMediaKind.audio),
      ('video_only.avi', CatCatchMediaKind.video),
      ('video_with_aux.avi', CatCatchMediaKind.video),
      ('video_type1_dv.avi', CatCatchMediaKind.video),
      ('audio_only.mpg', CatCatchMediaKind.audio),
      ('video_program.mpg', CatCatchMediaKind.video),
      ('video_mpeg2_program.mpg', CatCatchMediaKind.video),
      ('video_only.mpeg', CatCatchMediaKind.video),
    ]) {
      final saved = p.join(directory.path, name);
      await File(p.join('tests', 'fixtures', 'catcatch', name)).copy(saved);
      expect(await catCatchMediaKindFromFile(task, saved), kind, reason: name);
    }
  });

  test('container probes stop at their total structural work budget', () async {
    const containerBudget = 4096;

    final aviSample = await aviFirstSampleChunk('audio_only.avi');
    final avi = File(p.join(directory.path, 'many_chunks.avi'));
    await avi.writeAsBytes(await aviWithMovieChunks(
      'audio_only.avi',
      [
        for (var i = 0; i <= containerBudget; i++)
          ...riffFixtureChunk('JUNK', const []),
        ...aviSample,
      ],
    ));
    expect(await catCatchMediaKindFromPath(avi.path), CatCatchMediaKind.other,
        reason: 'AVI sample scan is capped across movie chunks');

    final flvBytes = await File(
      p.join('tests', 'fixtures', 'catcatch', 'audio_only.flv'),
    ).readAsBytes();
    final flv = File(p.join(directory.path, 'many_tags.flv'));
    final emptyScriptTag = [18, ...List<int>.filled(10, 0), 0, 0, 0, 11];
    await flv.writeAsBytes([
      ...flvBytes.sublist(0, 13),
      for (var i = 0; i <= containerBudget; i++) ...emptyScriptTag,
      ...flvBytes.sublist(13),
    ]);
    expect(await catCatchMediaKindFromPath(flv.path), CatCatchMediaKind.other,
        reason: 'FLV tag scan is capped across the whole file');

    final mpeg = File(p.join(directory.path, 'many_packets.mpg'));
    await mpeg.writeAsBytes(await mpegProgramWithPackets([
      for (var i = 0; i <= containerBudget; i++) mpegFixturePes(0xbf, [0]),
      mpegFixturePes(0xc0, [0x0f, 0x55]),
    ]));
    expect(await catCatchMediaKindFromPath(mpeg.path), CatCatchMediaKind.other,
        reason: 'MPEG packet scan is capped across the whole program');

    final movBytes = await File(
      p.join('tests', 'fixtures', 'catcatch', 'audio_only.mov'),
    ).readAsBytes();
    final mov = File(p.join(directory.path, 'many_boxes.mov'));
    const freeBox = [0, 0, 0, 8, 102, 114, 101, 101];
    await mov.writeAsBytes([
      for (var i = 0; i < containerBudget; i++) ...freeBox,
      ...movBytes,
    ]);
    expect(await catCatchMediaKindFromPath(mov.path), CatCatchMediaKind.other,
        reason: 'QuickTime box scans share a total budget');
  });

  test('AVI samples and record wrappers survive more than 4096 chunks',
      () async {
    const sampleCount = 4097;

    for (final fixture in [
      (name: 'audio_only.avi', kind: CatCatchMediaKind.audio),
      (name: 'video_only.avi', kind: CatCatchMediaKind.video),
    ]) {
      final sample = await aviFirstSampleChunk(fixture.name);
      final path = p.join(directory.path, 'many_${fixture.name}');
      await File(path).writeAsBytes(await aviWithMovieChunks(
        fixture.name,
        [for (var i = 0; i < sampleCount; i++) ...sample],
      ));
      expect(await catCatchMediaKindFromPath(path), fixture.kind,
          reason: fixture.name);
    }

    final recordSample = await aviFirstSampleChunk('video_only.avi');
    final recordAvi = p.join(directory.path, 'many-video-records.avi');
    await File(recordAvi).writeAsBytes(await aviWithMovieChunks(
      'video_only.avi',
      [
        for (var i = 0; i < sampleCount; i++)
          ...riffFixtureChunk('LIST', [...'rec '.codeUnits, ...recordSample]),
      ],
    ));
    expect(await catCatchMediaKindFromPath(recordAvi), CatCatchMediaKind.video,
        reason: 'record wrappers around samples do not consume filler budget');
  });

  test('MPEG samples survive more than 4096 packets and find late video',
      () async {
    const sampleCount = 4097;
    for (final fixture in [
      (name: 'audio', kind: CatCatchMediaKind.audio),
      (name: 'video', kind: CatCatchMediaKind.video),
    ]) {
      final packets = fixture.kind == CatCatchMediaKind.audio
          ? [
              mpegFixturePes(0xc0, [0x0f, 0x55])
            ]
          : [await mpegVideoSamplePacket()];
      final path = p.join(directory.path, 'many_${fixture.name}.mpg');
      await File(path).writeAsBytes(await mpegProgramWithPackets([
        for (var i = 0; i < sampleCount; i++) ...packets,
      ]));
      expect(await catCatchMediaKindFromPath(path), fixture.kind,
          reason: fixture.name);
    }

    final mixedProgram = File(p.join(directory.path, 'many-audio-first.mpg'));
    await mixedProgram.writeAsBytes(await mpegProgramWithPackets([
      for (var i = 0; i < sampleCount; i++) mpegFixturePes(0xc0, [0x0f, 0x55]),
      await mpegVideoSamplePacket(),
    ]));
    expect(await catCatchMediaKindFromPath(mixedProgram.path),
        CatCatchMediaKind.video,
        reason: 'audio packets before later video do not become audio-only');
  });

  test('single-track FLV classification validates long container structure',
      () async {
    const repeatedTags = 10000;
    for (final fixture in [
      (tagType: 8, flags: 4, kind: CatCatchMediaKind.audio),
      (tagType: 9, flags: 1, kind: CatCatchMediaKind.video),
    ]) {
      final payload = [0x12, 0, 0x55, ...List<int>.filled(600, 0x55)];
      final tag = [
        fixture.tagType,
        (payload.length >> 16) & 0xff,
        (payload.length >> 8) & 0xff,
        payload.length & 0xff,
        ...List<int>.filled(7, 0),
        ...payload,
        0,
        (11 + payload.length) >> 16,
        ((11 + payload.length) >> 8) & 0xff,
        (11 + payload.length) & 0xff,
      ];
      final bytes = BytesBuilder(copy: false)
        ..add([...'FLV'.codeUnits, 1, fixture.flags, 0, 0, 0, 9, 0, 0, 0, 0]);
      for (var i = 0; i < repeatedTags; i++) {
        bytes.add(tag);
      }
      final path = p.join(directory.path, 'long_${fixture.kind.name}.flv');
      await File(path).writeAsBytes(bytes.takeBytes());
      expect(await catCatchMediaKindFromPath(path), fixture.kind,
          reason: 'one declared track is established by an early sample');
    }
  });

  test('long audio-only FLV rejects an observed final video sample', () async {
    List<int> tag(int type, List<int> payload) => [
          type,
          (payload.length >> 16) & 0xff,
          (payload.length >> 8) & 0xff,
          payload.length & 0xff,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          ((11 + payload.length) >> 16) & 0xff,
          ((11 + payload.length) >> 8) & 0xff,
          (11 + payload.length) & 0xff,
        ];
    final audioPayload = [0x12, 0, 0x55, ...List<int>.filled(600, 0x55)];
    final path = p.join(directory.path, 'long-audio-with-final-video.flv');
    final bytes = BytesBuilder(copy: false)
      ..add([...'FLV'.codeUnits, 1, 4, 0, 0, 0, 9, 0, 0, 0, 0]);
    for (var i = 0; i < 10000; i++) {
      bytes.add(tag(8, audioPayload));
    }
    bytes.add(tag(9, [0x12, 0, 0x55]));
    await File(path).writeAsBytes(bytes.takeBytes());
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('long FLV tail scan rejects an earlier video sample', () async {
    List<int> tag(int type, List<int> payload) => [
          type,
          (payload.length >> 16) & 0xff,
          (payload.length >> 8) & 0xff,
          payload.length & 0xff,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          ((11 + payload.length) >> 16) & 0xff,
          ((11 + payload.length) >> 8) & 0xff,
          (11 + payload.length) & 0xff,
        ];
    final audioPayload = [0x12, 0, 0x55, ...List<int>.filled(600, 0x55)];
    final path = p.join(directory.path, 'long-flv-earlier-video.flv');
    final bytes = BytesBuilder(copy: false)
      ..add([...'FLV'.codeUnits, 1, 4, 0, 0, 0, 9, 0, 0, 0, 0]);
    bytes.add(tag(8, audioPayload));
    bytes.add(tag(9, [0x12, 0, 0x55]));
    for (var i = 0; i < 10000; i++) {
      bytes.add(tag(8, audioPayload));
    }
    await File(path).writeAsBytes(bytes.takeBytes());
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('FLV video sequence header blocks audio-only classification', () async {
    List<int> tag(int type, List<int> payload) => [
          type,
          (payload.length >> 16) & 0xff,
          (payload.length >> 8) & 0xff,
          payload.length & 0xff,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          ((11 + payload.length) >> 16) & 0xff,
          ((11 + payload.length) >> 8) & 0xff,
          (11 + payload.length) & 0xff,
        ];
    final path = p.join(directory.path, 'long-audio-with-video-config.flv');
    final audioPayload = [0xaf, 1, 0x12, ...List<int>.filled(600, 0x55)];
    final bytes = BytesBuilder(copy: false)
      ..add([...'FLV'.codeUnits, 1, 4, 0, 0, 0, 9, 0, 0, 0, 0]);
    for (var i = 0; i < 10000; i++) {
      bytes.add(tag(8, audioPayload));
    }
    bytes.add(tag(9, [0x17, 0, 1, 0, 0]));
    await File(path).writeAsBytes(bytes.takeBytes());
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('FLV HEVC sequence header blocks audio-only classification', () async {
    List<int> tag(int type, List<int> payload) => [
          type,
          (payload.length >> 16) & 0xff,
          (payload.length >> 8) & 0xff,
          payload.length & 0xff,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          ((11 + payload.length) >> 16) & 0xff,
          ((11 + payload.length) >> 8) & 0xff,
          (11 + payload.length) & 0xff,
        ];
    final path = p.join(directory.path, 'long-audio-with-hevc-config.flv');
    final audioPayload = [0xaf, 1, 0x12, ...List<int>.filled(600, 0x55)];
    final bytes = BytesBuilder(copy: false)
      ..add([...'FLV'.codeUnits, 1, 4, 0, 0, 0, 9, 0, 0, 0, 0]);
    for (var i = 0; i < 10000; i++) {
      bytes.add(tag(8, audioPayload));
    }
    bytes.add(tag(9, [0x1c, 0, 0, 0, 0]));
    await File(path).writeAsBytes(bytes.takeBytes());
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('FLV video in the unsampled middle does not trigger full-file scan',
      () async {
    List<int> tag(int type, List<int> payload) => [
          type,
          (payload.length >> 16) & 0xff,
          (payload.length >> 8) & 0xff,
          payload.length & 0xff,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          ((11 + payload.length) >> 16) & 0xff,
          ((11 + payload.length) >> 8) & 0xff,
          (11 + payload.length) & 0xff,
        ];
    final path = p.join(directory.path, 'mid-gap-video.flv');
    final audioPayload = [0x12, 0, 0x55, ...List<int>.filled(600, 0x55)];
    final bytes = BytesBuilder(copy: false)
      ..add([...'FLV'.codeUnits, 1, 4, 0, 0, 0, 9, 0, 0, 0, 0]);
    for (var i = 0; i < 10000; i++) {
      bytes.add(
          tag(i == 5000 ? 9 : 8, i == 5000 ? [0x12, 0, 0x55] : audioPayload));
    }
    await File(path).writeAsBytes(bytes.takeBytes());
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.audio);
  });

  test('long mixed-track FLV recognizes a sampled video track', () async {
    List<int> tag(int type, List<int> payload) => [
          type,
          (payload.length >> 16) & 0xff,
          (payload.length >> 8) & 0xff,
          payload.length & 0xff,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          ((11 + payload.length) >> 16) & 0xff,
          ((11 + payload.length) >> 8) & 0xff,
          (11 + payload.length) & 0xff,
        ];
    final path = p.join(directory.path, 'long-mixed-flv.flv');
    final audioPayload = [0x12, 0, 0x55, ...List<int>.filled(600, 0x55)];
    final bytes = BytesBuilder(copy: false)
      ..add([...'FLV'.codeUnits, 1, 5, 0, 0, 0, 9, 0, 0, 0, 0]);
    for (var i = 0; i < 10000; i++) {
      bytes.add(
          tag(i == 500 ? 9 : 8, i == 500 ? [0x12, 0, 0x55] : audioPayload));
    }
    await File(path).writeAsBytes(bytes.takeBytes());
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.video);
  });

  test(
      'MPEG audio-only map validates a long container without rereading samples',
      () async {
    final map = mpegProgramMap(video: false);
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    final path = p.join(directory.path, 'mapped-long-audio.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      map,
      for (var i = 0; i < 10000; i++) audioPacket,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.audio);
  });

  test('unknown MPEG map track type blocks audio-only classification',
      () async {
    final path = p.join(directory.path, 'mapped-avs-video.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: true, videoStreamType: 0x42),
      for (var i = 0; i < 10000; i++) audioPacket,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('long mixed-track MPEG recognizes a sampled video track', () async {
    final path = p.join(directory.path, 'mapped-long-mixed.mpg');
    final audioPacket = mpegFixturePes(0xc0, [0x0f, 0x55]);
    final videoPacket = await mpegVideoSamplePacket();
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: true),
      audioPacket,
      for (var i = 0; i < 10000; i++) videoPacket,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.video);
  });

  test('conflicting PSM in MPEG tail blocks a mixed video result', () async {
    final path = p.join(directory.path, 'mapped-long-mixed-changed-tail.mpg');
    final audioPacket = mpegFixturePes(0xc0, [0x0f, 0x55]);
    final videoPacket = await mpegVideoSamplePacket();
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: true),
      audioPacket,
      for (var i = 0; i < 10000; i++) videoPacket,
      mpegProgramMap(video: false),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('observed unlisted MPEG video blocks mapped audio fast path', () async {
    final path = p.join(directory.path, 'observed-unlisted-video.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      await mpegVideoSamplePacket(),
      for (var i = 0; i < 10000; i++) audioPacket,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG video observed before its audio-only map blocks audio', () async {
    final path = p.join(directory.path, 'video-before-audio-map.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      await mpegVideoSamplePacket(),
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++) audioPacket,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('unproven MPEG video before an audio-only map still blocks audio',
      () async {
    final path = p.join(directory.path, 'unproven-video-before-map.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegFixturePes(0xe0, [0x0f, 0x55]),
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++) audioPacket,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG video map in bounded tail blocks mapped audio fast path',
      () async {
    final path = p.join(directory.path, 'tail-video-map.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++) audioPacket,
      mpegProgramMap(video: true, audio: false),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG video before a later tail pack blocks audio classification',
      () async {
    final path = p.join(directory.path, 'tail-video-before-pack.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    final packets = <List<int>>[
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++) audioPacket,
      [0, 0, 1, 0xe0, 0, 0],
      for (var i = 0; i < 12; i++) audioPacket,
    ];
    await File(path).writeAsBytes(await mpegProgramWithPackets(packets));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('malformed MPEG packet before a later tail pack is inconclusive',
      () async {
    final path = p.join(directory.path, 'tail-pack-after-malformed-pes.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    final bytes = await mpegProgramWithPackets([mpegProgramMap(video: false)]);
    bytes.removeRange(bytes.length - 4, bytes.length);
    final repeatedPack = await mpegProgramWithPackets([]);
    bytes.addAll([
      for (var i = 0; i < 10000; i++) ...audioPacket,
      ...mpegFixturePes(0xc0, [0x80, 0, 10]),
      ...repeatedPack.sublist(0, 12),
      ...audioPacket,
      0,
      0,
      1,
      0xb9,
    ]);
    await File(path).writeAsBytes(bytes);
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG malformed unlisted video in tail blocks mapped audio', () async {
    final path = p.join(directory.path, 'tail-malformed-unlisted-video.mpg');
    final filler = mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++) filler,
      [0, 0, 1, 0xe0, 0, 0],
      mpegFixturePes(0xc0, [0x0f, 0x55]),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG unlisted framed video PES blocks mapped audio fast path',
      () async {
    final path = p.join(directory.path, 'tail-unlisted-video-pes.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      mpegFixturePes(0xc0, [0x0f, 0x55]),
      mpegFixturePes(0xe0, [0x0f, 0x55]),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG audio payload start-code bytes do not fake a video packet',
      () async {
    final path = p.join(directory.path, 'mapped-audio-with-start-code.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++)
        mpegFixturePes(
            0xc0, [0x0f, 0x55, 0, 0, 1, 0xe0, ...List<int>.filled(600, 0x55)]),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.audio);
  });

  test('MPEG tail payload start code cannot fake an end-aligned PES packet',
      () async {
    final path = p.join(directory.path, 'tail-payload-fake-packet.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    final fakeTail = [
      0,
      0,
      1,
      0xc0,
      0,
      100,
      0x0f,
      0,
      0,
      1,
      0xc0,
      0,
      5,
      0x0f,
      0,
      0,
      1,
      0xb9,
    ];
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++) audioPacket,
      fakeTail,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG tail payload cannot fake a framed video PES', () async {
    final path = p.join(directory.path, 'tail-payload-fake-video.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    final payloadWithFakeVideo = mpegFixturePes(0xc0, [
      0x0f,
      0,
      0,
      1,
      0xe0,
      0,
      5,
      0x0f,
      0,
      0,
      1,
      0xb9,
    ]);
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      for (var i = 0; i < 10000; i++) audioPacket,
      payloadWithFakeVideo,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.audio);
  });

  test('MPEG pack-shaped bytes inside PES payload are not a tail anchor',
      () async {
    final path = p.join(directory.path, 'tail-payload-fake-pack.mpg');
    final audioPacket =
        mpegFixturePes(0xc0, [0x0f, ...List<int>.filled(600, 0x55)]);
    final fakePackPayload = [
      0,
      0,
      1,
      0xc0,
      0,
      100,
      0x0f,
      0,
      0,
      1,
      0xba,
      0x21,
      0,
      1,
      0,
      1,
      0xc3,
      0x33,
      0x67,
      0,
      0,
      1,
      0xc0,
      0,
      1,
      0x0f,
    ];
    final bytes = await mpegProgramWithPackets([mpegProgramMap(video: false)]);
    bytes.removeRange(bytes.length - 4, bytes.length);
    bytes.addAll([
      for (var i = 0; i < 10000; i++) ...audioPacket,
      ...fakePackPayload,
      0,
      0,
      1,
      0xb9,
    ]);
    await File(path).writeAsBytes(bytes);
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG video-only map validates long container structure', () async {
    final path = p.join(directory.path, 'mapped-long-video.mpg');
    final sample = await mpegVideoSamplePacket();
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: true, audio: false),
      for (var i = 0; i < 10000; i++) sample,
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.video);
  });

  test('single-track probes reject truncated tails after valid samples',
      () async {
    final flvTag = [
      8,
      0,
      0,
      3,
      ...List<int>.filled(7, 0),
      0x12,
      0,
      0x55,
      0,
      0,
      0,
      14,
    ];
    final flvPath = p.join(directory.path, 'truncated-tail.flv');
    await File(flvPath).writeAsBytes([
      ...'FLV'.codeUnits,
      1,
      4,
      0,
      0,
      0,
      9,
      0,
      0,
      0,
      0,
      ...flvTag,
      8,
      0,
      0,
    ]);
    expect(await catCatchMediaKindFromPath(flvPath), CatCatchMediaKind.other);

    final mpegPath = p.join(directory.path, 'truncated-tail.mpg');
    await File(mpegPath).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      mpegFixturePes(0xc0, [0x0f, 0x55]),
      [0, 0, 1, 0xc0, 0, 100, 0x0f],
    ]));
    expect(await catCatchMediaKindFromPath(mpegPath), CatCatchMediaKind.other);
  });

  test('MPEG stream map with possible video retains late-video guard',
      () async {
    final path = p.join(directory.path, 'mapped-mixed.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: true),
      for (var i = 0; i < 4097; i++) mpegFixturePes(0xc0, [0x0f, 0x55]),
      await mpegVideoSamplePacket(),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.video);
  });

  test('declared video without a recognized sample never becomes audio',
      () async {
    final map = mpegProgramMap(video: true);
    final mpegPath = p.join(directory.path, 'unaccounted-map-video.mpg');
    await File(mpegPath).writeAsBytes(await mpegProgramWithPackets([
      map,
      mpegFixturePes(0xc0, [0x0f, 0x55]),
    ]));
    expect(await catCatchMediaKindFromPath(mpegPath), CatCatchMediaKind.other);

    List<int> tag(int type, List<int> payload) => [
          type,
          0,
          0,
          payload.length,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          0,
          0,
          11 + payload.length,
        ];
    final flvPath = p.join(directory.path, 'unaccounted-flv-video.flv');
    await File(flvPath).writeAsBytes([
      ...'FLV'.codeUnits,
      1,
      5,
      0,
      0,
      0,
      9,
      0,
      0,
      0,
      0,
      ...tag(8, [0x12, 0, 0x55]),
      ...tag(9, [0x17, 0, 0, 0, 1]),
    ]);
    expect(await catCatchMediaKindFromPath(flvPath), CatCatchMediaKind.other);
  });

  test('MPEG tail video packet blocks an audio-only early decision', () async {
    final path = p.join(directory.path, 'tail-video-after-audio-map.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      mpegFixturePes(0xc0, [0x0f, 0x55]),
      await mpegVideoSamplePacket(),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG mapped AC-3 private stream is recognized as audio', () async {
    final path = p.join(directory.path, 'mapped-ac3.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(
        video: false,
        audioStreamId: 0xbd,
        audioStreamType: 0x81,
      ),
      mpegFixturePes(0xbd, [0x80, 0, 0, 0x80, 0x0b, 0x77, 1, 2, 3]),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.audio);
  });

  test('MPEG video sample must match the declared stream ID', () async {
    final path = p.join(directory.path, 'wrong-map-video-stream.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      await mpegVideoSamplePacket(),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG PES evidence must match the declared stream ID', () async {
    final path = p.join(directory.path, 'wrong-map-stream.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      mpegProgramMap(video: false),
      mpegFixturePes(0xc1, [0x0f, 0x55]),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('MPEG invalid stream map does not authorize early track decisions',
      () async {
    final map = mpegProgramMap(video: false);
    map[map.length - 1] ^= 1;
    final path = p.join(directory.path, 'bad-map.mpg');
    await File(path).writeAsBytes(await mpegProgramWithPackets([
      map,
      mpegFixturePes(0xc0, [0x0f, 0x55]),
    ]));
    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.other);
  });

  test('FLV samples survive more than 4096 tags and find late video', () async {
    const sampleCount = 4097;
    for (final fixture in [
      (tagType: 8, flags: 4, kind: CatCatchMediaKind.audio),
      (tagType: 9, flags: 1, kind: CatCatchMediaKind.video),
    ]) {
      const payload = [0x12, 0, 0x55];
      final previousTagSize = 11 + payload.length;
      final tag = [
        fixture.tagType,
        0,
        0,
        payload.length,
        ...List<int>.filled(7, 0),
        ...payload,
        0,
        0,
        0,
        previousTagSize,
      ];
      final path = p.join(directory.path, 'many_${fixture.kind.name}.flv');
      await File(path).writeAsBytes([
        ...'FLV'.codeUnits,
        1,
        fixture.flags,
        0,
        0,
        0,
        9,
        0,
        0,
        0,
        0,
        for (var i = 0; i < sampleCount; i++) ...tag,
      ]);
      expect(await catCatchMediaKindFromPath(path), fixture.kind,
          reason: fixture.kind.name);
    }

    const audioPayload = [0x12, 0, 0x55];
    const videoPayload = [0x12, 0, 0x55];
    List<int> flvTag(int type, List<int> payload) => [
          type,
          0,
          0,
          payload.length,
          ...List<int>.filled(7, 0),
          ...payload,
          0,
          0,
          0,
          11 + payload.length,
        ];
    final mixedFlv = File(p.join(directory.path, 'many-audio-first.flv'));
    await mixedFlv.writeAsBytes([
      ...'FLV'.codeUnits,
      1,
      5,
      0,
      0,
      0,
      9,
      0,
      0,
      0,
      0,
      for (var i = 0; i < sampleCount; i++) ...flvTag(8, audioPayload),
      ...flvTag(9, videoPayload),
    ]);
    expect(
        await catCatchMediaKindFromPath(mixedFlv.path), CatCatchMediaKind.video,
        reason: 'audio tags before later video do not become audio-only');
  });

  test('AVI classification survives more than 65536 valid samples', () async {
    const sampleCount = 65537;
    final sample = await aviFirstSampleChunk('video_only.avi');
    final path = p.join(directory.path, 'many-video-samples.avi');
    await File(path).writeAsBytes(await aviWithMovieChunks(
      'video_only.avi',
      [for (var i = 0; i < sampleCount; i++) ...sample],
    ));

    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.video);
  });

  test('MPEG pack headers do not consume the filler scan budget', () async {
    final fixture = await File(
      p.join('tests', 'fixtures', 'catcatch', 'video_program.mpg'),
    ).readAsBytes();
    final packHeader = fixture.sublist(0, 12);
    final path = p.join(directory.path, 'many-packs.mpg');
    await File(path).writeAsBytes([
      for (var i = 0; i < 4097; i++) ...packHeader,
      ...mpegFixturePes(0xc0, [0x0f, 0x55]),
      0,
      0,
      1,
      0xb9,
    ]);

    expect(await catCatchMediaKindFromPath(path), CatCatchMediaKind.audio);
  });

  for (final boundary in [
    'picture_start',
    'picture_header',
    'truncated_picture_with_slice',
    'slice_start',
    'slice_header',
    'slice_extra_header',
    'terminated_slice_header',
  ]) {
    test('elementary MPEG $boundary has no coded picture payload', () async {
      final saved = p.join(directory.path, 'headers.mpeg');
      await File(saved).writeAsBytes(await mpegElementaryHeaders(boundary));
      expect(await catCatchMediaKindFromFile(task, saved),
          CatCatchMediaKind.other);
    });
  }

  for (final mpeg2 in [false, true]) {
    test('real elementary MPEG-${mpeg2 ? 2 : 1} slices prove video', () async {
      final saved = p.join(directory.path, 'video.mpeg');
      await File(saved).writeAsBytes(await mpegElementaryFixture(mpeg2: mpeg2));
      expect(await catCatchMediaKindFromFile(task, saved),
          CatCatchMediaKind.video);
    });
  }

  test('AVI stream labels and MPEG pack signatures alone do not prove tracks',
      () async {
    final audioAvi = await File(
      p.join('tests', 'fixtures', 'catcatch', 'audio_only.avi'),
    ).readAsBytes();
    final emptyAvi = p.join(directory.path, 'empty.avi');
    await File(emptyAvi).writeAsBytes(audioAvi.sublist(0, 12));
    expect(await catCatchMediaKindFromFile(task, emptyAvi),
        CatCatchMediaKind.other);

    final audioMpeg = await File(
      p.join('tests', 'fixtures', 'catcatch', 'audio_only.mpg'),
    ).readAsBytes();
    final packOnly = p.join(directory.path, 'pack_only.mpg');
    await File(packOnly).writeAsBytes(audioMpeg.sublist(0, 12));
    expect(await catCatchMediaKindFromFile(task, packOnly),
        CatCatchMediaKind.other);
  });

  test('AVI with only an auxiliary stream is not classified as video',
      () async {
    final bytes = await File(
      p.join('tests', 'fixtures', 'catcatch', 'video_only.avi'),
    ).readAsBytes();
    final streamHeader = latin1.decode(bytes).indexOf('vids');
    expect(streamHeader, greaterThan(0));
    bytes.setRange(streamHeader, streamHeader + 4, 'txts'.codeUnits);
    final saved = p.join(directory.path, 'aux_only.avi');
    await File(saved).writeAsBytes(bytes);
    expect(
        await catCatchMediaKindFromFile(task, saved), CatCatchMediaKind.other);
  });

  test('zero-length MPEG-2 Program Stream PES is not accepted as video',
      () async {
    final bytes = await File(
      p.join('tests', 'fixtures', 'catcatch', 'video_mpeg2_program.mpg'),
    ).readAsBytes();
    var videoPes = -1;
    for (var i = 0; i + 6 < bytes.length; i++) {
      if (bytes[i] == 0 &&
          bytes[i + 1] == 0 &&
          bytes[i + 2] == 1 &&
          bytes[i + 3] == 0xe0) {
        videoPes = i + 3;
        break;
      }
    }
    expect(videoPes, greaterThan(3));
    expect(bytes.sublist(videoPes - 3, videoPes), [0, 0, 1]);
    bytes[videoPes + 1] = 0;
    bytes[videoPes + 2] = 0;
    final saved = p.join(directory.path, 'unbounded_program.mpg');
    await File(saved).writeAsBytes(bytes);
    // H.222.0 2.4.3.7 permits unbounded video PES only in Transport Stream.
    expect(
        await catCatchMediaKindFromFile(task, saved), CatCatchMediaKind.other);
  });

  for (final fixture in ['audio_only.avi', 'video_only.avi']) {
    final sampleType = fixture.startsWith('audio') ? '00wb' : '00dc';
    for (final caseName in [
      'junk',
      'empty_rec',
      'empty_sample',
      'wrong_index',
      'wrong_type',
      'truncated_sample',
      'missing_pad'
    ]) {
      test('$fixture $caseName movie chunks do not prove media', () async {
        final chunks = switch (caseName) {
          'junk' => riffFixtureChunk('JUNK', [1, 2]),
          'empty_rec' => riffFixtureChunk('LIST', 'rec '.codeUnits),
          'empty_sample' => riffFixtureChunk(sampleType, []),
          'wrong_index' =>
            riffFixtureChunk('99${sampleType.substring(2)}', [1]),
          'wrong_type' =>
            riffFixtureChunk(sampleType == '00wb' ? '00dc' : '00wb', [1]),
          'truncated_sample' => [...sampleType.codeUnits, 2, 0, 0, 0, 1],
          _ => [...sampleType.codeUnits, 1, 0, 0, 0, 1],
        };
        final file = File(p.join(directory.path, 'invalid.avi'));
        await file.writeAsBytes(await aviWithMovieChunks(fixture, chunks));
        expect(await catCatchMediaKindFromPath(file.path),
            CatCatchMediaKind.other);
      });
    }
    test('$fixture samples inside nested rec lists prove the declared track',
        () async {
      final sample = await aviFirstSampleChunk(fixture);
      final nested = riffFixtureChunk('LIST', [
        ...'rec '.codeUnits,
        ...riffFixtureChunk('LIST', [...'rec '.codeUnits, ...sample])
      ]);
      final file = File(p.join(directory.path, 'nested.avi'));
      await file.writeAsBytes(await aviWithMovieChunks(fixture, nested));
      expect(
          await catCatchMediaKindFromPath(file.path),
          fixture.startsWith('audio')
              ? CatCatchMediaKind.audio
              : CatCatchMediaKind.video);
    });
  }

  for (final header in [
    [0x0f], // MPEG-1 no-timestamp header, with no elementary payload.
    [0x21, 0, 1, 0, 1], // MPEG-1 PTS header only.
    [0x80, 0, 0], // MPEG-2 fixed PES header only.
    [0x80, 0, 4, 0], // Header data extends beyond the declared packet.
  ]) {
    test('MPEG PES header ${header.length} bytes alone is not media', () async {
      final file = File(p.join(directory.path, 'header_only.mpg'));
      await file.writeAsBytes(await mpegProgramWithPackets([
        mpegFixturePes(0xe0, header),
      ], mpeg2: header.first == 0x80));
      expect(
          await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
    });
  }

  for (final privateFirst in [false, true]) {
    test(
        'MPEG video with private AC3 packet keeps proven video ($privateFirst)',
        () async {
      final video = await mpegVideoSamplePacket(mpeg2: true);
      final ac3 =
          mpegFixturePes(0xbd, [0x80, 0, 0, 0x80, 1, 0, 0, 0x0b, 0x77, 1]);
      final file = File(p.join(directory.path, 'private_audio.mpg'));
      await file.writeAsBytes(await mpegProgramWithPackets(
          privateFirst ? [ac3, video] : [video, ac3],
          mpeg2: true));
      expect(
          await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.video);
    });
  }

  for (final boundary in [
    'picture_header',
    'slice_start',
    'slice_header',
    'slice_extra_header'
  ]) {
    test('video PES with only $boundary does not prove a coded picture',
        () async {
      final saved = p.join(directory.path, 'headers.mpg');
      await File(saved).writeAsBytes(await mpegProgramWithPackets([
        mpegFixturePes(0xe0, [0x0f, ...await mpegElementaryHeaders(boundary)]),
      ]));
      expect(await catCatchMediaKindFromFile(task, saved),
          CatCatchMediaKind.other);
    });
  }

  for (final mpeg2 in [false, true]) {
    for (final cut in [24, 30, 33]) {
      test('MPEG-${mpeg2 ? 2 : 1} picture framing spans video PES at $cut',
          () async {
        final sample = await mpegElementaryFixture(mpeg2: mpeg2);
        final pesHeader = mpeg2 ? [0x80, 0, 0] : [0x0f];
        final saved = p.join(directory.path, 'split.mpg');
        await File(saved).writeAsBytes(await mpegProgramWithPackets([
          mpegFixturePes(0xe0, [...pesHeader, ...sample.sublist(0, cut)]),
          mpegFixturePes(0xbf, [0, 0, 0, 0]),
          mpegFixturePes(0xe0, [...pesHeader, ...sample.sublist(cut)]),
        ], mpeg2: mpeg2));
        expect(await catCatchMediaKindFromFile(task, saved),
            CatCatchMediaKind.video);
      });
    }
  }

  test('MPEG picture headers from different PES stream IDs cannot be joined',
      () async {
    final sample = await mpegElementaryFixture();
    final saved = p.join(directory.path, 'separate.mpg');
    await File(saved).writeAsBytes(await mpegProgramWithPackets([
      mpegFixturePes(0xe0, [0x0f, ...sample.sublist(0, 33)]),
      mpegFixturePes(0xe1, [0x0f, ...sample.sublist(33, 1209)]),
    ]));
    expect(
        await catCatchMediaKindFromFile(task, saved), CatCatchMediaKind.other);
  });

  test('MPEG private packets alone remain an ambiguous media kind', () async {
    final file = File(p.join(directory.path, 'private_only.mpg'));
    await file.writeAsBytes(await mpegProgramWithPackets([
      mpegFixturePes(0xbd, [0x80, 0, 0, 0x80, 1, 0, 0, 0x0b, 0x77, 1]),
    ], mpeg2: true));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  test('malformed private PES cannot be skipped beside valid MPEG video',
      () async {
    final file = File(p.join(directory.path, 'truncated_private.mpg'));
    await file.writeAsBytes(await mpegProgramWithPackets([
      await mpegVideoSamplePacket(mpeg2: true),
      mpegFixturePes(0xbd, [0x80, 0, 4, 0]),
    ], mpeg2: true));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  for (final navigationFirst in [false, true]) {
    test('MPEG DVD navigation packet preserves proven video ($navigationFirst)',
        () async {
      final video = await mpegVideoSamplePacket(mpeg2: true);
      final navigation = mpegFixturePes(0xbf, List<int>.filled(980, 0));
      final file = File(p.join(directory.path, 'dvd_navigation.mpg'));
      await file.writeAsBytes(await mpegProgramWithPackets(
          navigationFirst ? [navigation, video] : [video, navigation],
          mpeg2: true));
      expect(
          await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.video);
    });
  }

  test('MPEG DVD navigation packets alone do not prove media', () async {
    final file = File(p.join(directory.path, 'navigation_only.mpg'));
    await file.writeAsBytes(await mpegProgramWithPackets([
      mpegFixturePes(0xbf, List<int>.filled(980, 0)),
    ], mpeg2: true));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  test('MPEG truncated DVD navigation is rejected beside proven video',
      () async {
    final file = File(p.join(directory.path, 'truncated_navigation.mpg'));
    await file.writeAsBytes(await mpegProgramWithPackets([
      await mpegVideoSamplePacket(mpeg2: true),
      [0, 0, 1, 0xbf, 0, 20, ...List<int>.filled(8, 0)],
    ], mpeg2: true));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  for (final fourCc in [null, 'hvc1', 'hev1']) {
    final layout = fourCc ?? 'legacy';
    for (final sample in [
      (
        name: 'configuration-only',
        packetType: 0,
        withPayload: true,
        kind: CatCatchMediaKind.other
      ),
      (
        name: 'end-of-sequence',
        packetType: 2,
        withPayload: true,
        kind: CatCatchMediaKind.other
      ),
      (
        name: 'empty coded packet',
        packetType: 1,
        withPayload: false,
        kind: CatCatchMediaKind.other
      ),
      (
        name: 'coded frame',
        packetType: 1,
        withPayload: true,
        kind: CatCatchMediaKind.video
      ),
    ]) {
      test('HEVC $layout ${sample.name} has only its actual payload kind',
          () async {
        final file = File(p.join(directory.path, 'hevc.flv'));
        await file.writeAsBytes(flvHevcFixture(
            fourCc: fourCc,
            packetType: sample.packetType,
            withPayload: sample.withPayload));
        expect(await catCatchMediaKindFromPath(file.path), sample.kind);
      });
    }
  }

  test('Ogg Dirac picture with Vorbis audio keeps proven video priority',
      () async {
    final file = File(p.join(directory.path, 'dirac_audio.ogg'));
    await file.writeAsBytes(await oggDiracFixture());
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.video);
  });

  test('Ogg unidentified logical stream prevents a mixed audio classification',
      () async {
    final file = File(p.join(directory.path, 'unknown_audio.ogg'));
    await file.writeAsBytes(await oggDiracFixture(unknownVideo: true));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  test('Ogg Dirac sequence header alone does not prove a video frame',
      () async {
    final file = File(p.join(directory.path, 'dirac_header.ogg'));
    await file.writeAsBytes(await oggDiracFixture(headerOnly: true));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  test('Ogg Dirac headers mixed with audio do not imply an audio-only file',
      () async {
    final file = File(p.join(directory.path, 'dirac_no_frames.ogg'));
    await file.writeAsBytes(await oggDiracFixture(omitVideoSamples: true));
    expect(await catCatchMediaKindFromPath(file.path), CatCatchMediaKind.other);
  });

  for (final codec in ['ogg', 'opus']) {
    test('normal Ogg $codec audio remains verified audio', () async {
      expect(
          await catCatchMediaKindFromPath(
              'tests/fixtures/catcatch/audio_only.$codec'),
          CatCatchMediaKind.audio);
    });
  }

  for (final lateTracks in [false, true]) {
    for (final video in [false, true]) {
      test(
          'streaming EBML later ${video ? 'video' : 'audio'} Cluster with Tracks ${lateTracks ? 'after' : 'before'}',
          () async {
        final saved = p.join(directory.path, 'streaming.webm');
        await File(saved).writeAsBytes(await ebmlStreamingFixture(
            withVideo: video, tracksAfterCluster: lateTracks));
        expect(await catCatchMediaKindFromFile(task, saved),
            video ? CatCatchMediaKind.video : CatCatchMediaKind.audio);
      });
    }
  }

  test('streaming EBML also ends before a sized video Cluster', () async {
    final saved = p.join(directory.path, 'streaming.webm');
    await File(saved)
        .writeAsBytes(await ebmlStreamingFixture(lastClusterUnknown: false));
    expect(
        await catCatchMediaKindFromFile(task, saved), CatCatchMediaKind.video);
  });

  for (final invalid in ['unmatched', 'empty_lace']) {
    test('streaming EBML later $invalid video block cannot override real audio',
        () async {
      final saved = p.join(directory.path, 'streaming.webm');
      await File(saved).writeAsBytes(await ebmlStreamingFixture(
          undeclaredVideo: invalid == 'unmatched',
          emptyVideo: invalid == 'empty_lace'));
      expect(await catCatchMediaKindFromFile(task, saved),
          CatCatchMediaKind.audio);
    });
  }

  for (final group in ['theora', 'dirac', 'audio', 'unknown', 'header_only']) {
    test('chained Ogg audio followed by $group uses all groups', () async {
      final saved = p.join(directory.path, 'chained.ogg');
      await File(saved).writeAsBytes(await oggChainedFixture(group));
      final kind = switch (group) {
        'theora' || 'dirac' => CatCatchMediaKind.video,
        'audio' => CatCatchMediaKind.audio,
        _ => CatCatchMediaKind.other,
      };
      expect(await catCatchMediaKindFromFile(task, saved), kind);
    });
  }

  test('EBML blocks must match the real declared track number', () async {
    final saved = p.join(directory.path, 'renumbered.webm');
    await File(saved).writeAsBytes(await ebmlRenumberedTrackFixture());
    expect(
        await catCatchMediaKindFromFile(task, saved), CatCatchMediaKind.other);
  });

  for (final framing in [
    'none_empty',
    'xiph_empty',
    'xiph_unterminated',
    'xiph_overflow',
    'fixed_empty',
    'fixed_unequal',
    'ebml_empty',
    'ebml_missing_size',
    'ebml_negative',
    'ebml_overflow',
    'ebml_truncated_vint',
    'unknown_track',
  ]) {
    test('EBML $framing cannot prove an audio sample', () async {
      final saved = p.join(directory.path, 'invalid.webm');
      await File(saved).writeAsBytes(await ebmlBlockFixture(framing));
      expect(await catCatchMediaKindFromFile(task, saved),
          CatCatchMediaKind.other);
    });
  }

  for (final framing in ['none', 'fixed', 'xiph', 'ebml']) {
    for (final video in [false, true]) {
      test('EBML $framing retains a real ${video ? 'video' : 'audio'} sample',
          () async {
        final saved = p.join(directory.path, 'valid.webm');
        await File(saved)
            .writeAsBytes(await ebmlBlockFixture(framing, video: video));
        expect(await catCatchMediaKindFromFile(task, saved),
            video ? CatCatchMediaKind.video : CatCatchMediaKind.audio);
      });
    }
  }

  test('EBML signed lace sizes and BlockGroup preserve real audio', () async {
    final saved = p.join(directory.path, 'group.webm');
    await File(saved)
        .writeAsBytes(await ebmlBlockFixture('ebml_signed', blockGroup: true));
    expect(
        await catCatchMediaKindFromFile(task, saved), CatCatchMediaKind.audio);
  });

  test('EBML tracks with an unknown document type are not WebM media',
      () async {
    final bytes =
        await File(p.join('tests', 'fixtures', 'catcatch', 'audio_only.webm'))
            .readAsBytes();
    final offset = latin1.decode(bytes).indexOf('webm');
    expect(offset, greaterThan(0));
    bytes.setRange(offset, offset + 4, 'xxxx'.codeUnits);
    final path = p.join(directory.path, 'unknown.weba');
    await File(path).writeAsBytes(bytes);
    expect(
        await catCatchMediaKindFromFile(task, path), CatCatchMediaKind.other);
  });

  for (final audio in [true, false]) {
    for (final withMetadata in [false, true]) {
      test(
          '${audio ? 'audio' : 'video'} FLV ${withMetadata ? 'metadata-only' : 'header-only'} is not media',
          () async {
        final file = File(p.join(directory.path, 'header.flv'));
        await file.writeAsBytes(
            flvHeaderOnly(audio: audio, withMetadata: withMetadata));
        expect(await catCatchVerifiedMediaFromPath(file.path), isNull);
      });
    }
  }

  for (final fixtureName in ['audio_only.ogg', 'audio_only.opus']) {
    test('$fixtureName codec headers without packets are not media', () async {
      final file = await writeHeaderOnlyOggFixture(directory, fixtureName);
      expect(await catCatchVerifiedMediaFromPath(file.path), isNull);
    });
  }

  for (final fixtureName in [
    'audio_only.mp4',
    'video_only.mov',
    'audio_only.webm',
    'video_only.mkv',
  ]) {
    for (final emptyMediaContainer in [false, true]) {
      test(
          '$fixtureName ${emptyMediaContainer ? 'empty media box' : 'initialization segment'} is not completed media',
          () async {
        final file = await writeInitOnlyFixture(directory, fixtureName,
            emptyMediaContainer: emptyMediaContainer);
        expect(await catCatchMediaKindFromPath(file.path),
            CatCatchMediaKind.other);
      });
    }
  }
}

List<int> mpegProgramMap({
  required bool video,
  bool audio = true,
  int audioStreamId = 0xc0,
  int audioStreamType = 0x03,
  int videoStreamType = 0x02,
}) {
  final entries = <int>[];
  if (audio) entries.addAll([audioStreamType, audioStreamId, 0, 0]);
  if (video) entries.addAll([videoStreamType, 0xe0, 0, 0]);
  final payload = [
    0xe0,
    0xff,
    0,
    0,
    entries.length >> 8,
    entries.length & 0xff,
    ...entries,
  ];
  var crc = 0xffffffff;
  for (final byte in payload) {
    crc ^= byte << 24;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 0x80000000) != 0
          ? ((crc << 1) ^ 0x04c11db7) & 0xffffffff
          : (crc << 1) & 0xffffffff;
    }
  }
  payload
      .addAll([crc >> 24, (crc >> 16) & 0xff, (crc >> 8) & 0xff, crc & 0xff]);
  return [
    0,
    0,
    1,
    0xbc,
    payload.length >> 8,
    payload.length & 0xff,
    ...payload
  ];
}
