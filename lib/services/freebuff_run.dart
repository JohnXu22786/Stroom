import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

const freebuffAgents = {
  'deepseek/deepseek-v4-flash': 'base2-free-deepseek-flash',
  'deepseek/deepseek-v4-pro': 'base2-free-deepseek',
  'openai/gpt-5.6-luna': 'base2-free-luna',
  'minimax/minimax-m3': 'base2-free-minimax-m3',
  'mimo/mimo-v2.5': 'base2-free-mimo',
  'z-ai/glm-5.2': 'base2-free-glm',
};

/// Each completion owns a separate run, including parallel conversations.
class FreebuffRun {
  final Dio _dio;
  final String _auth;
  final String _instance;
  final String _run;
  final String _agent;
  FreebuffRun._(this._dio, this._auth, this._instance, this._run, this._agent);

  static Future<FreebuffRun> start(
      Dio dio, String auth, String model, CancelToken? cancelToken) async {
    final agent = freebuffAgents[model];
    if (agent == null || !auth.startsWith('Bearer '))
      throw const FormatException();
    Future<String> create(
        String path, String key, Map<String, String> data) async {
      final response = await dio.postUri<Object?>(
        Uri.https('www.codebuff.com', '/api/v1/$path'),
        options: Options(
            followRedirects: false,
            responseType: ResponseType.json,
            headers: {
              'Authorization': auth,
              if (key == 'instanceId') 'x-freebuff-model': model
            }),
        data: data,
        cancelToken: cancelToken,
      );
      final id = (response.data as Map)[key];
      if (id is! String || !RegExp(r'^[a-zA-Z0-9_.:-]{1,256}$').hasMatch(id)) {
        throw const FormatException();
      }
      return id;
    }

    final instance = await create('freebuff/session', 'instanceId', {});
    final run = await create(
        'agent-runs', 'runId', {'action': 'START', 'agentId': agent});
    return FreebuffRun._(dio, auth, instance, run, agent);
  }

  Map<String, String> get headers => {
        'x-freebuff-instance-id': _instance,
        'x-codebuff-run-id': _run,
        'x-codebuff-agent-id': _agent,
      };

  Map<String, dynamic> get metadata => {
        'run_id': _run,
        'cost_mode': 'free',
        'client_id': const Uuid().v4(),
        'freebuff_instance_id': _instance,
      };

  Stream<Uint8List> observe(Stream<Uint8List> source) async* {
    var completed = false;
    try {
      await for (final chunk in source) {
        yield chunk;
      }
      completed = true;
    } finally {
      unawaited(finish(completed));
    }
  }

  bool _finished = false;
  Future<void> finish(bool accepted) async {
    if (_finished) return;
    _finished = true;
    try {
      await _dio.postUri<Object?>(
        Uri.https('www.codebuff.com', '/api/v1/agent-runs'),
        options: Options(
            followRedirects: false,
            headers: {'Authorization': _auth},
            receiveTimeout: const Duration(seconds: 10)),
        data: {
          'action': 'FINISH',
          'runId': _run,
          'status': accepted ? 'completed' : 'failed',
          'totalSteps': 1,
          'directCredits': 0,
          'totalCredits': 0
        },
      );
    } catch (_) {
      // Cleanup must never replay an accepted completion.
    }
  }
}
