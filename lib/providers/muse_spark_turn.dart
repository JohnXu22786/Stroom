/// Decode already unpacked events for one isolated Meta AI socket turn.
/// OmniRoute d1ba822 muse-spark-web.ts. Only a normal close can commit
/// the final snapshot. The socket transport must supply its close code.
Future<String> decodeMuseSparkTurn(
  Stream<Object?> events, {
  required int? Function() closeCode,
}) async {
  final answer = StringBuffer();
  const path = '/sections/0/view_model/primitive/text';
  const limit = 8 * 1024 * 1024;
  var remaining = limit;
  await for (final event in events) {
    if (event is! Map || event['error'] != null || event['errors'] != null) {
      throw StateError('Invalid Meta AI event');
    }
    switch (event) {
      case {
          'type': 'full',
          'response': {
            'sections': [
              {'view_model': {'primitive': {'text': final String text}}},
            ],
          },
        }:
        if (event['response']['error'] != null ||
            event['response']['errors'] != null) {
          throw StateError('Meta AI response failed');
        }
        remaining -= text.length;
        if (remaining < 0) {
          throw StateError('Meta AI response too large');
        }
        answer
          ..clear()
          ..write(text);
      case {'type': 'patch', 'operations': final List operations}:
        for (final op in operations) {
          if (op
              case {
                'op': 'delta',
                'path': path,
                'value': final String text,
              }) {
            remaining -= text.length;
            if (remaining < 0) {
              throw StateError('Meta AI response too large');
            }
            answer.write(text);
          } else {
            throw StateError('Invalid Meta AI patch');
          }
        }
      default:
        throw StateError('Unsupported Meta AI event');
    }
  }
  if (closeCode() != 1000 || answer.toString().trim().isEmpty) {
    throw StateError('Incomplete Meta AI turn');
  }
  return answer.toString();
}
