import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import '../providers/perplexity_web_stream.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

const perplexityBase = 'https://www.perplexity.ai/rest';
const perplexityModels = {'pplx-auto': 'pplx_pro', 'pplx-sonar': 'turbo'};

bool validPerplexityCookie(String session) {
  if (session.length > 8192) return false;
  const name = '__Secure-next-auth.session-token';
  final pairs = session.split(RegExp(r'; ?'));
  final expected = {
    for (var i = 0; i < pairs.length; i++)
      pairs.length == 1 ? name : '$name.$i',
  };
  final token = RegExp(r'^[A-Za-z0-9._~-]+$');
  for (final pair in pairs) {
    final separator = pair.indexOf('=');
    if (separator < 1 ||
        !expected.remove(pair.substring(0, separator)) ||
        !token.hasMatch(pair.substring(separator + 1))) {
      return false;
    }
  }
  return expected.isEmpty;
}

/// A fresh, web-search-enabled query. Never reuse a previous backend thread.
Stream<AIStreamEvent> sendPerplexityWeb({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() cookie,
  required String model,
  required String query,
  void Function()? onUnauthorized,
}) {
  final preference = perplexityModels[model] ?? (throw const FormatException());
  if (query.trim().isEmpty) throw const FormatException();
  void check() {
    if (token.isCancelled) {
      throw const LlmConnectorRequestCancelled();
    }
  }

  Stream<AIStreamEvent> events() async* {
    check();
    try {
      final session = await cookie();
      check();
      if (!validPerplexityCookie(session)) {
        throw const LlmConnectorAuthenticationRequired();
      }
      const origin = 'https://www.perplexity.ai';
      const endpoint = '$perplexityBase/sse/perplexity_ask';
      const uuid = Uuid();
      final id = uuid.v4();
      final response = await client.post<ResponseBody>(
        endpoint,
        data: {
          'query_str': query,
          'params': {
            'attachments': [],
            'language': 'en-US',
            'timezone': 'UTC',
            'search_focus': 'internet',
            'sources': ['web'],
            'frontend_uuid': id,
            'mode': 'copilot',
            'model_preference': preference,
            'is_related_query': false,
            'is_sponsored': false,
            'frontend_context_uuid': uuid.v4(),
            'prompt_source': 'user',
            'query_source': 'home',
            'is_incognito': true,
            'local_search_enabled': false,
            'use_schematized_api': true,
            'send_back_text_in_streaming_api': false,
            'supported_block_use_cases': [
              'diff_blocks',
              'workflow_steps',
              'workflow_widgets',
              'preserve_latex',
            ],
            'client_coordinates': null,
            'mentions': [],
            'dsl_query': query,
            'skip_search_enabled': true,
            'is_nav_suggestions_disabled': false,
            'source': 'default',
            'always_search_override': false,
            'override_no_search': false,
            'client_search_results_cache_key': id,
            'should_ask_for_mcp_tool_confirmation': true,
            'supports_tool_approval_modal': false,
            'browser_agent_allow_once_from_toggle': false,
            'force_enable_browser_agent': false,
            'supported_features': [],
            'extended_context': false,
            'version': '2.18',
            'rum_session_id': uuid.v4(),
          },
        },
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          contentType: 'application/json',
          headers: {
            'Cookie': session,
            'x-request-id': id,
            'x-perplexity-request-endpoint': endpoint,
            'x-perplexity-request-reason': 'ask-query-state-provider',
            'x-perplexity-request-try-number': '1',
            'Origin': origin,
            'Referer': '$origin/',
            'Accept': 'text/event-stream',
          },
        ),
      );
      final stream = response.data?.stream;
      final type = response.headers['content-type'];
      if (token.isCancelled ||
          response.statusCode != 200 ||
          type == null ||
          type.length != 1 ||
          type.single.split(';').first.trim().toLowerCase() !=
              'text/event-stream') {
        await stream?.listen(null).cancel();
        check();
        if (response.statusCode == 401) {
          onUnauthorized?.call();
          throw const LlmConnectorAuthenticationRequired();
        }
        throw const FormatException();
      }
      await for (final event in decodePerplexityWeb(stream!)) {
        check();
        yield event;
      }
      check();
    } on LlmConnectorAuthenticationRequired {
      rethrow;
    } catch (e) {
      check();
      if (e is DioException && e.response?.statusCode == 401) {
        onUnauthorized?.call();
        throw const LlmConnectorAuthenticationRequired();
      }
      throw StateError('Perplexity query failed');
    }
  }

  return events();
}
