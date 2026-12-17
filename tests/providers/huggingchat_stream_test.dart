import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/huggingchat_stream.dart';

void main() {
  for (final id in ['0123456789abcdef01234567', 'unknown']) {
    test('HuggingChat cancellation cleanup $id', () async {
      var created = false;
      final removed = <String>[];
      final client = MockClient((_) async {
        created = true;
        return http.Response(jsonEncode({'conversationId': id}), 201);
      });
      await expectLater(
        sendHuggingChat(
          client,
          model: 'demo',
          text: 'hello',
          cancelled: () => created,
          cleanup: (thread) async {
            removed.add(thread);
            throw StateError('private');
          },
        ).toList(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'HuggingChat cancelled',
          ),
        ),
      );
      expect(removed, id == 'unknown' ? [] : [id]);
    });
  }

  for (final fields in [
    {},
    {'model': 'other'},
    {'modelId': 'other', 'model': 'demo'},
  ]) {
    test(
      'HuggingChat prevents submission for unconfirmed model $fields',
      () async {
        var calls = 0;
        final client = MockClient(
          (_) async => http.Response(
            ++calls == 1
                ? '{"conversationId":"thread"}'
                : jsonEncode({
                    'json': {'rootMessageId': 'root', ...fields},
                  }),
            200,
          ),
        );
        await expectLater(
          sendHuggingChat(client, model: 'demo', text: 'private').toList(),
          throwsStateError,
        );
        expect(calls, 2);
      },
    );
  }

  test('list HuggingChat public model identifiers', () async {
    final requests = <http.Request>[];
    final models = await listHuggingChatModels(
      MockClient((r) async {
        requests.add(r);
        return http.Response.bytes(
          utf8.encode(
            '{"json":[{"id":"org/model","displayName":"中文"},{"id":"fallback"}]}',
          ),
          200,
        );
      }),
    );
    expect(
      requests.single.url.toString(),
      'https://huggingface.co/chat/api/v2/models',
    );
    expect(requests.single.followRedirects, isFalse);
    expect(models, {'org/model': '中文', 'fallback': 'fallback'});
  });
  for (final body in [
    '{"json":[]}',
    '{"json":[{"id":"a"},{"id":"a"}]}',
    '{"json":[{}]}',
    'private',
  ]) {
    test('invalid HuggingChat catalog $body', () async {
      await expectLater(
        listHuggingChatModels(
          MockClient((_) async => http.Response(body, 200)),
        ),
        throwsStateError,
      );
    });
  }
  test('cancellation after root lookup prevents message submission', () async {
    var calls = 0;
    final client = MockClient(
      (_) async => http.Response(
        ++calls == 1
            ? '{"conversationId":"thread"}'
            : '{"rootMessageId":"root","model":"demo"}',
        200,
      ),
    );
    final events = sendHuggingChat(
      client,
      model: 'demo',
      text: 'hello',
      cancelled: () => calls >= 2,
    );
    await expectLater(events.toList(), throwsStateError);
    expect(calls, 2);
  });
  test(
    'HuggingChat creates a thread and sends one multipart message',
    () async {
      var calls = 0;
      final client = MockClient((request) async {
        expect(request.followRedirects, isFalse);
        expect(request.url.host, 'huggingface.co');
        calls++;
        switch (request.url.path) {
          case '/chat/conversation':
            expect(jsonDecode(request.body)['model'], 'demo');
            return http.Response('{"conversationId":"thread"}', 201);
          case '/chat/api/v2/conversations/thread':
            expect(request.method, 'GET');
            return http.Response(
              '{"json":{"rootMessageId":"root","model":"demo"}}',
              200,
            );
          case '/chat/conversation/thread':
            expect(request.body, contains('name="data"'));
            expect(request.body, contains('"inputs":"hello"'));
            expect(request.body, contains('"id":"root"'));
            return http.Response('{"type":"finalAnswer","text":"ok"}', 200);
          default:
            fail('unexpected route');
        }
      });
      expect(
        (await sendHuggingChat(
          client,
          model: 'demo',
          text: 'hello',
        ).single).text,
        'ok',
      );
      expect(calls, 3);
    },
  );
  test('HuggingChat stops after rejected creation', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('private', 401);
    });
    await expectLater(
      sendHuggingChat(client, model: 'demo', text: 'hello').toList(),
      throwsStateError,
    );
    expect(calls, 1);
  });
  const token = {'type': 'stream', 'token': '好🙂\u0000'};
  const finalAnswer = {'type': 'finalAnswer', 'text': '好🙂 ！'};
  Stream<List<int>> packets(List<Object> rows) => Stream.fromIterable(
    utf8.encode(rows.map(jsonEncode).join('\r\n')).map((b) => [b]),
  );
  test(
    'HuggingChat reads split UTF-8, reasoning and the final suffix',
    () async {
      final events = await decodeHuggingChat(
        packets([
          {'type': 'status', 'status': 'keepAlive'},
          {'type': 'reasoning', 'subtype': 'stream', 'token': '想\u0000'},
          token,
          finalAnswer,
        ]),
      ).toList();
      expect(events.map((e) => (e.text, e.isReasoning)), [
        ('想', true),
        ('好🙂', false),
        (' ！', false),
      ]);
    },
  );
  test('HuggingChat handles final-only updates', () async {
    expect(
      (await decodeHuggingChat(packets([finalAnswer])).single).text,
      '好🙂 ！',
    );
  });
  test(
    'HuggingChat rejects incomplete, conflicting and failed replies',
    () async {
      for (final rows in [
        [token],
        [
          token,
          {'type': 'finalAnswer', 'text': 'different'},
        ],
        [
          {'type': 'status', 'status': 'error', 'message': 'private'},
          finalAnswer,
        ],
      ]) {
        await expectLater(
          decodeHuggingChat(packets(rows)).toList(),
          throwsStateError,
        );
      }
    },
  );
}
