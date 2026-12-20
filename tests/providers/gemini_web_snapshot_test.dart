import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/gemini_web_snapshot.dart';

void main() {
  test('website chat rejects unfinished candidates', () {
    final inner = jsonEncode([
      null,
      null,
      null,
      null,
      [
        [
          'id',
          ['partial'],
          null,
          null,
          null,
          null,
          null,
          null,
          [1],
        ],
      ],
    ]);
    final raw =
        ")]}'\n${jsonEncode([
          ['wrb.fr', null, inner],
        ])}";
    expect(
      () => geminiWebSnapshot(raw, requireComplete: true),
      throwsFormatException,
    );
  });
  const header = ")]}'\r\n\r\n";
  List<Object?> row(List<Object?> chunks) => [
    'wrb.fr',
    null,
    jsonEncode([
      null,
      null,
      null,
      null,
      [
        [null, chunks],
      ],
    ]),
  ];
  String frame(List<Object?> chunks) {
    final data = jsonEncode([row(chunks)]);
    return '${utf8.encode(data).length}\n$data\n';
  }

  final first = header + frame(['hello']);
  test('reads split Unicode across byte boundaries', () async {
    final bytes = utf8.encode(first + frame(['中文🌍']));
    expect(
      await readGeminiWebSnapshot(Stream.fromIterable(bytes.map((b) => [b]))),
      '中文🌍',
    );
  });
  test('cancels stalled upstream after partial response', () async {
    final source = StreamController<List<int>>()..add(utf8.encode(first));
    await expectLater(
      readGeminiWebSnapshot(source.stream, idle: Duration.zero),
      throwsFormatException,
    );
    expect(source.hasListener, isFalse);
    await source.close();
  });
  test('rejects late malformed UTF-8', () async {
    await expectLater(
      readGeminiWebSnapshot(
        Stream.fromIterable([
          utf8.encode(first),
          [255],
        ]),
      ),
      throwsFormatException,
    );
  });
  test('rejects accumulated overflow before EOF', () async {
    final source = StreamController<List<int>>()
      ..add(utf8.encode(first))
      ..add(Uint8List(8 * 1024 * 1024));
    await expectLater(
      readGeminiWebSnapshot(source.stream),
      throwsFormatException,
    );
    expect(source.hasListener, isFalse);
    await source.close();
  });
  test('replaces cumulative text including revisions', () {
    expect(
      geminiWebSnapshot(
        first + frame(['hello', ' world']) + frame(['你好', '🌍']),
      ),
      '你好🌍',
    );
  });
  test('handles batched updates and empty trailing chunks', () {
    expect(
      geminiWebSnapshot(
        first +
            jsonEncode([
              row([' next ']),
              row([]),
            ]),
      ),
      ' next ',
    );
  });
  for (final entry in {
    'missing prefix': frame(['x']),
    'blank': header + frame(['  ']),
    'dangling length': '${first}100',
    'bad chunk': first + frame(['text', 5]),
    'broken JSON': '${first}[private-demo',
    'server error':
        first +
        jsonEncode([
          ['er', null, 'private-demo'],
        ]),
    'bad payload':
        first +
        jsonEncode([
          ['wrb.fr', null, 'private-demo'],
        ]),
    'missing candidate':
        first +
        jsonEncode([
          ['wrb.fr', null, '[]'],
        ]),
  }.entries) {
    test('rejects ${entry.key} without exposing raw data', () {
      expect(
        () => geminiWebSnapshot(entry.value),
        throwsA(
          isA<FormatException>().having(
            (e) => e.toString(),
            'message',
            isNot(contains('private-demo')),
          ),
        ),
      );
    });
  }
}
