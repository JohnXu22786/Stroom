import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/muse_spark_frames.dart';
import 'package:stroom/providers/muse_spark_turn.dart';

void main() {
  String patch(String value) => jsonEncode({
    'type': 'patch',
    'operations': [
      {
        'op': 'delta',
        'path': '/sections/0/view_model/primitive/text',
        'value': value,
      },
    ],
  });
  Future<String> read(List<Object> messages) => decodeMuseSparkTurn(
    museSparkFrames(Stream.fromIterable(messages)),
    closeCode: () => 1000,
  );
  test(
    'adjacent text and binary events respect escaped quotes and braces',
    () async {
      const first = '文 }" \ [{';
      expect(
        await read([patch(first) + patch('!'), utf8.encode(patch('好'))]),
        first + '!好',
      );
    },
  );
  for (final tail in <Object>[
    '{',
    '{bad}',
    '[]',
    'noise',
    [255],
    '{' * 65,
  ]) {
    test(
      'reject invalid tail $tail',
      () => expectLater(read([patch('partial'), tail]), throwsFormatException),
    );
  }
}
