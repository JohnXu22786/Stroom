import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/hyperagent_thread.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

void main() {
  for (final mode in [
    'fable-latest',
    'opus-latest',
    'sonnet-latest',
    'claude-fable-5',
    'claude-opus-4-8',
    'claude-sonnet-5',
    'bare',
    'path',
    'createError',
    'patchError',
    'rotate',
    'cancel',
    'redirect',
    'denied',
    'mismatch',
    'failed',
  ]) {
    test('HyperAgent thread $mode', () async {
      final calls = <RequestOptions>[];
      final token = CancelToken();
      var secret = 'session=mock';
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              if (mode == 'rotate') secret = 'next';
              if (mode == 'cancel') token.cancel();
              final creating = r.method == 'POST';
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: creating
                      ? (mode == 'redirect' ? 302 : 201)
                      : switch (mode) {
                          'denied' => 401,
                          'failed' => 500,
                          _ => 200,
                        },
                  data: creating
                      ? {
                          'id': mode == 'path' ? '../evil' : 'thread',
                          if (mode == 'createError') 'error': 'failed',
                        }
                      : mode == 'patchError'
                      ? {'error': 'failed'}
                      : mode == 'mismatch'
                      ? {'defaultSubagentModel': 'wrong'}
                      : r.data,
                ),
              );
            },
          ),
        );
      addTearDown(dio.close);
      final ok = mode.contains('-');
      final result = prepareHyperAgentThread(
        client: dio,
        token: token,
        cookie: () async => secret,
        model: ok
            ? mode
            : mode == 'bare'
            ? 'opus'
            : 'opus-latest',
      );
      if (ok) {
        expect(await result, 'thread');
        expect(calls.last.data, {
          'modelId': mode,
          'defaultSubagentModel': mode
              .replaceFirst('claude-', '')
              .split('-')
              .first,
          'runtimeId': 'claude-agents-sdk',
        });
      } else {
        await expectLater(
          result,
          throwsA(switch (mode) {
            'bare' => isA<FormatException>(),
            'rotate' || 'denied' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(calls.length, switch (mode) {
        'bare' => 0,
        'createError' || 'path' || 'rotate' || 'cancel' || 'redirect' => 1,
        _ => 2,
      });
      for (final r in calls) {
        expect(r.followRedirects, isFalse);
        expect(r.headers['Cookie'], 'session=mock');
        expect(r.uri.origin, 'https://hyperagent.com');
      }
      if (calls.length == 2) {
        expect(calls.last.method, 'PATCH');
        expect(calls.last.uri.path, '/api/threads/thread');
      }
    });
  }
}
