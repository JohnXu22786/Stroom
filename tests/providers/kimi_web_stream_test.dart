import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/kimi_web_stream.dart';

List<int> frame(Map<String, Object> value, {int flags = 0}) {
  final payload = utf8.encode(jsonEncode(value));
  final header = ByteData(5)
    ..setUint8(0, flags)
    ..setUint32(1, payload.length);
  return [...header.buffer.asUint8List(), ...payload];
}

List<int> delta(String kind, String text, {bool append = false}) => frame({
      'op': append ? 'append' : 'set',
      'mask': 'block.$kind${append ? '.content' : ''}',
      'block': {
        kind: {'content': text},
      },
    });

void main() {
  final answer = delta('text', '你好');
  final done = frame({}, flags: 2);
  for (final split in [true, false]) {
    test('Kimi separates reasoning and answer split=$split', () async {
      final data = [
        ...delta('think', 'a'),
        ...delta('think', 'b', append: true),
        ...answer,
        ...delta('text', '!', append: true),
        ...done,
      ];
      final chunks = split ? data.map((byte) => [byte]) : [data];
      final events = await decodeKimiWeb(Stream.fromIterable(chunks)).toList();
      expect(events.map((e) => (e.text, e.isReasoning)), [
        ('a', true),
        ('b', true),
        ('你好', false),
        ('!', false),
      ]);
    });
  }
  for (final entry in <String, List<int>>{
    'missing trailer': answer,
    'truncated payload': [...answer, ...done.take(6)],
    'failed trailer': [
      ...answer,
      ...frame({
        'error': {'message': 'private'},
      }, flags: 2),
    ],
    'oversized': [0, 0, 128, 0, 1],
    'unsupported flags': [1, 0, 0, 0, 1, 0],
    'invalid JSON': [0, 0, 0, 0, 1, 255],
    'reasoning only': [...delta('think', 'private'), ...done],
  }.entries) {
    test('Kimi rejects ${entry.key}', () async {
      await expectLater(
        decodeKimiWeb(Stream.value(entry.value)).toList(),
        throwsA(
          isA<StateError>().having(
            (e) => e.toString(),
            'message',
            isNot(contains('private')),
          ),
        ),
      );
    });
  }
}
