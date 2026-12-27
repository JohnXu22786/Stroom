import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stroom/services/promptql_chat.dart';
import 'package:stroom/services/llm_connector_authentication.dart';

void main() {
  for (final status in [200, 400, 403, 429]) {
    for (final code in ['invalid-jwt', 'UNAUTHENTICATED', 'permission-denied']) {
      test('GraphQL account classification $status $code', () async {
        final api = PromptQlChat(MockClient((_) async => http.Response(jsonEncode({
          'errors': [{'extensions': {'code': code}}],
        }), status)), projectId: 'demo');
        await expectLater(api.models(), throwsA(status != 429 && code != 'permission-denied'
            ? isA<LlmConnectorAuthenticationRequired>() : isA<StateError>()));
      });
    }
  }

  test('malformed responses keep private payloads out of errors', () async {
    final api = PromptQlChat(
      MockClient((_) async => http.Response('private-response', 200)),
      projectId: 'demo',
    );
    await expectLater(
      api.models(),
      throwsA(
        isA<StateError>().having(
          (e) => e.toString(),
          'message',
          isNot(contains('private-response')),
        ),
      ),
    );
  });

  const model = {
    'model_reference': 'alpha',
    'id': 'config-a',
    'display_label': 'Alpha',
    'model_id': 'upstream',
  };
  final catalog = {
    'llm_config': [model],
  };
  final start = {
    'start_thread': {
      'thread_id': 'thread-a',
      'thread_events': [
        {
          'thread_event_id': '9007199254740993',
          'event_data': {
            'UserMessage': {
              'final_response': {'message': 'ignore'},
            },
          },
        },
      ],
    },
  };
  final events = {
    'thread_events': [
      {
        'thread_event_id': '9007199254740994',
        'event_data': {
          'AgentMessage': {'progress': 'wait'},
        },
      },
    ],
  };
  final answer = {
    'thread_events': [
      {
        'thread_event_id': '9007199254740995',
        'event_data': {
          'AgentMessage': {
            'output': [
              {
                'final_response': {'message': 'yes'},
              },
            ],
          },
        },
      },
    ],
  };
  String credential([Map<String, Object?> changes = const {}]) {
    final payload = utf8.encode(
      jsonEncode({
        'iss': 'enrich-token',
        'exp': 4102444800,
        'https://promptql.hasura.io': {'x-hasura-project-id': 'project-a'},
        ...changes,
      }),
    );
    return 'mock.${base64Url.encode(payload).replaceAll('=', '')}.mock';
  }

  test(
    'Playground sends the project token only to fixed GraphQL requests',
    () async {
      final token = credential();
      var starts = 0;
      final responses = [catalog, catalog, start, events, answer];
      final api = PromptQlChat.playground(
        MockClient((request) async {
          expect(
            request.url.toString(),
            'https://data.prompt.ql.app/promptql/playground-v2-hge/v1/graphql',
          );
          expect(request.followRedirects, isFalse);
          expect(request.headers['authorization'], 'Bearer $token');
          final body = jsonDecode(request.body);
          if (body['operationName'] == 'StartThreadWithModel') {
            starts++;
            expect(body['variables']['projectId'], 'project-a');
          }
          return http.Response(
            jsonEncode({'data': responses.removeAt(0)}),
            200,
          );
        }),
        token,
      );
      expect(await api.complete((await api.models()).single, 'hello'), 'yes');
      expect(responses, isEmpty);
      expect(starts, 1);
    },
  );
  test('Playground rejects malformed, expired, DDN and mismatched project metadata', () {
    for (final token in [
      'private',
      'mock.x.mock',
      credential({'exp': 1}),
      credential({'iss': 'https://auth.pro.ql.app'}),
      credential({'project_id': 'other'}),
      credential({'https://promptql.hasura.io': null}),
    ]) {
      expect(
        () => PromptQlChat.projectFor(token),
        throwsA(isA<LlmConnectorAuthenticationRequired>()),
      );
    }
  });
  test(
    'Playground maps unauthorized replies to reauthorization without replay',
    () async {
      var calls = 0;
      final api = PromptQlChat.playground(
        MockClient((_) async {
          calls++;
          return http.Response('private', 401);
        }),
        credential(),
      );
      await expectLater(
        api.models(),
        throwsA(isA<LlmConnectorAuthenticationRequired>()),
      );
      expect(calls, 1);
    },
  );
  test('route identity includes project and model configuration', () async {
    Future<String> route(String project, String config) async {
      final api = PromptQlChat(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': {
                'llm_config': [
                  {...model, 'id': config},
                ],
              },
            }),
            200,
          ),
        ),
        projectId: project,
      );
      return (await api.models()).single.routeId;
    }

    final original = await route('a', 'one');
    expect(await route('a', 'one'), original);
    expect(await route('b', 'one'), isNot(original));
    expect(await route('a', 'two'), isNot(original));
  });
  late List<Map> calls;
  PromptQlChat client(List<Object> responses) {
    calls = [];
    return PromptQlChat(
      MockClient((request) async {
        expect(request.url.host, 'data.prompt.ql.app');
        expect(request.followRedirects, isFalse);
        final body = jsonDecode(request.body) as Map;
        calls.add(body);
        final value = responses.removeAt(0);
        return http.Response(
          jsonEncode(
            value is List
                ? {'errors': value, 'data': catalog}
                : {'data': value},
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      projectId: 'project-a',
      pollInterval: Duration.zero,
      maxPolls: 2,
    );
  }

  for (final scenario in ['tag', 'priority', 'empty', 'duplicate', 'partial']) {
    test('PromptQL response_text $scenario', () async {
      final tagged = switch (scenario) {
        'empty' => '<final_response> </final_response>',
        'duplicate' => '<final_response>a</final_response><final_response>b</final_response>',
        'partial' => '<final_response>unfinished',
        _ => 'private <FINAL_RESPONSE> 你好\nworld </FINAL_RESPONSE> private',
      };
      final api = client([
        catalog,
        catalog,
        start,
        {
          'thread_events': [
            {
              'thread_event_id': '9007199254740994',
              'event_data': {
                'AgentMessage': {
                  'output': [
                    {'response_text': tagged},
                    if (scenario == 'priority')
                      {
                        'final_response': {'message': 'preferred'},
                      },
                  ],
                },
              },
            },
          ],
        },
      ]);
      final result = api.complete((await api.models()).single, 'hello');
      if (scenario == 'tag' || scenario == 'priority') {
        expect(
          await result,
          scenario == 'priority' ? 'preferred' : '你好\nworld',
        );
      } else {
        await expectLater(result, throwsStateError);
      }
      expect(calls, hasLength(4));
    });
  }
  test('allow an ordered progress event after the answer', () async {
    final api = client([
      catalog,
      catalog,
      start,
      {
        'thread_events': [
          answer['thread_events']!.single,
          {
            ...events['thread_events']!.single,
            'thread_event_id': '9007199254740996',
          },
        ],
      },
    ]);
    expect(await api.complete((await api.models()).single, 'hello'), 'yes');
    expect(calls, hasLength(4));
  });
  for (final suffix in ['4', '5', '6']) {
    test('reject invalid event after final answer ending in $suffix', () async {
      final first = answer['thread_events']!.single;
      final api = client([
        catalog,
        catalog,
        start,
        {
          'thread_events': [
            first,
            {...first, 'thread_event_id': '900719925474099$suffix'},
          ],
        },
      ]);
      final choice = (await api.models()).single;
      await expectLater(api.complete(choice, 'hello'), throwsStateError);
      expect(calls, hasLength(4));
    });
  }
  test('catalog selection and final answer preserve bigint cursors', () async {
    final api = client([catalog, catalog, start, events, answer]);
    final choice = (await api.models()).single;
    expect(choice.label, 'Alpha');
    expect(choice.reference, 'alpha');
    expect(await api.complete(choice, 'hello'), 'yes');
    expect(calls[2]['variables']['llmConfigId'], 'config-a');
    expect(calls[2]['variables']['projectId'], 'project-a');
    expect(calls[3]['variables']['after_event_id'], '9007199254740993');
    expect(calls[4]['variables']['after_event_id'], '9007199254740994');
    expect(
      calls.where((c) => c['operationName'] == 'StartThreadWithModel'),
      hasLength(1),
    );
  });
  test('partial GraphQL errors invalidate the previous selection', () async {
    final api = client([
      catalog,
      [
        {'message': 'sensitive'},
      ],
    ]);
    final choice = (await api.models()).single;
    await expectLater(api.models(), throwsStateError);
    await expectLater(api.complete(choice, 'hello'), throwsStateError);
    expect(calls, hasLength(2));
  });
  test(
    'cancellation stops polling and expired selections are isolated',
    () async {
      final api = client([catalog, catalog, start]);
      final choice = (await api.models()).single;
      await expectLater(
        api.complete(choice, 'hello', cancelled: () => calls.length >= 3),
        throwsStateError,
      );
      final other = client([catalog]);
      await other.models();
      await expectLater(other.complete(choice, 'hello'), throwsStateError);
      expect(calls, hasLength(1));
    },
  );
  for (final change in [
    {'id': 'new'},
    {'model_reference': 'other'},
    <String, String>{},
  ]) {
    test('no thread after model change or cancellation $change', () async {
      final api = client([
        catalog,
        {
          'llm_config': [
            {...model, ...change},
          ],
        },
      ]);
      final choice = (await api.models()).single;
      await expectLater(
        api.complete(
          choice,
          'hello',
          cancelled: () => change.isEmpty && calls.length == 2,
        ),
        throwsStateError,
      );
      expect(calls.map((c) => c['operationName']), [
        'FetchLlmConfigs',
        'FetchLlmConfigs',
      ]);
    });
  }
  test(
    'parallel preflight checks preserve the same project selection',
    () async {
      final done = {
        'start_thread': {'thread_id': 'one', ...answer},
      };
      final api = client([catalog, catalog, catalog, done, done]);
      final choice = (await api.models()).single;
      expect(
        await Future.wait([
          api.complete(choice, 'first'),
          api.complete(choice, 'second'),
        ]),
        ['yes', 'yes'],
      );
      expect(
        calls
            .where((c) => c['operationName'] == 'StartThreadWithModel')
            .map((c) => c['variables']['message']),
        unorderedEquals(['first', 'second']),
      );
    },
  );
  test('missing final event times out without repeating submission', () async {
    final api = client([
      catalog,
      catalog,
      start,
      events,
      {'thread_events': []},
    ]);
    final choice = (await api.models()).single;
    await expectLater(api.complete(choice, 'hello'), throwsStateError);
    expect(calls, hasLength(5));
  });
}
