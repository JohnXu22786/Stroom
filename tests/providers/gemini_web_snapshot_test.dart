import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/gemini_web_snapshot.dart';

void main() {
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
