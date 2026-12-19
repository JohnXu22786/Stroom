import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/muse_spark_turn.dart';

void main() {
  Map full(String text) => {
    'type': 'full',
    'response': {
      'sections': [
        {
          'view_model': {
            'primitive': {'text': text},
          },
        },
      ],
    },
  };
  Map patch(
    String text, {
    String path = '/sections/0/view_model/primitive/text',
  }) => {
    'type': 'patch',
    'operations': [
      {'op': 'delta', 'path': path, 'value': text},
    ],
  };
  Future<String> decode(List<Object?> events, {int? code = 1000}) =>
      decodeMuseSparkTurn(Stream.fromIterable(events), closeCode: () => code);
  test('snapshots replace text before deltas', () async {
    expect(
      await decode([full('old'), full('新'), full('新'), patch(' reply')]),
      '新 reply',
    );
  });
  test('patch-only turn preserves whitespace', () async {
    expect(await decode([patch(' a'), patch(' b ')]), ' a b ');
  });
  test('limit counts snapshots and deltas together', () async {
    await expectLater(
      decode([full('x' * (8 * 1024 * 1024)), patch('y')]),
      throwsStateError,
    );
  });
  for (final code in [null, 1006, 1011]) {
    test(
      'reject close $code',
      () =>
          expectLater(decode([full('partial')], code: code), throwsStateError),
    );
  }
  for (final entry in <String, Object?>{
    'error': {'error': 'private'},
    'unknown': {'type': 'other'},
    'wrong path': patch('x', path: '/secret'),
    'malformed': null,
    'empty replacement': full(' '),
    'nested error': {
      'type': 'full',
      'response': {...full('valid')['response'] as Map, 'error': true},
    },
  }.entries) {
    test(
      'reject late ${entry.key}',
      () =>
          expectLater(decode([full('partial'), entry.value]), throwsStateError),
    );
  }
}
