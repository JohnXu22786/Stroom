import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

import '../models/ai_stream_event.dart';
import '../services/conol_chat.dart';
import '../services/llm_connector_authentication.dart';
import '../services/llm_connector_cancellation.dart';
import '../services/m365_graph_auth.dart';
import '../services/m365_graph_http.dart';
import 'chat_api_shared.dart';

/// Each submission creates a retained organizational conversation.
/// The caller exposes only the currently authorized, licensed account grant.
final class M365GraphChatProvider extends BaseChatProvider {
  static Future<M365GraphChatProvider> fromSession({
    required GraphAccountSession session,
    required http.Client authorizationClient,
    required Dio client,
    required String timeZone,
  }) async {
    final grant = await session.restore(authorizationClient);
    return M365GraphChatProvider(
      client: client,
      tenantId: session.tenantId,
      timeZone: timeZone,
      currentGrant: () => identical(session.current, grant) ? grant : null,
    );
  }

  final Dio client;
  final String tenantId;
  final String timeZone;
  final GraphChatGrant? Function() currentGrant;
  M365GraphChatProvider({
    required this.client,
    required this.tenantId,
    required this.timeZone,
    required this.currentGrant,
  });
  @override
  String get name => 'Microsoft 365 Copilot';
  @override
  List<String> get supportedModelIds => const ['m365-copilot'];
  @override
  Map<String, dynamic> get defaultParams => const {};

  @override
  Future<String> chat(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    CancelToken? cancelToken,
    Map<String, dynamic>? extraParams,
    String? system,
  }) =>
      _submit(
        messages,
        model,
        system,
        reasoning,
        extraParams,
        null,
        cancelToken ?? CancelToken(),
        false,
      );
  @override
  Stream<AIStreamEvent> chatStream(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extraParams,
    CancelToken? cancelToken,
    String? system,
  }) {
    final grant = currentGrant();
    Stream<AIStreamEvent> events() async* {
      if (grant == null || !identical(grant, currentGrant())) {
        throw const LlmConnectorAuthenticationRequired();
      }
      yield AIStreamEvent(
        await _submit(
          messages,
          model,
          system,
          reasoning,
          extraParams,
          tools,
          cancelToken ?? CancelToken(),
          true,
        ),
      );
    }

    return events();
  }

  Future<String> _submit(
    List<Map<String, dynamic>> messages,
    String? model,
    String? system,
    bool reasoning,
    Map<String, dynamic>? extra,
    List<Map<String, dynamic>>? tools,
    CancelToken token,
    bool stream,
  ) async {
    if (model != null && !supportedModelIds.contains(model) ||
        reasoning ||
        tools?.isNotEmpty == true ||
        timeZone.trim().isEmpty ||
        timeZone.length > 128 ||
        timeZone.contains(RegExp(r'[^ -~]')) ||
        messages.isEmpty ||
        messages.last['role'] != 'user') {
      throw const FormatException('Invalid Graph chat request');
    }
    final prompt = conolPrompt({
      ...?extra,
      'messages': [
        if (system != null && system.trim().isNotEmpty)
          {'role': 'system', 'content': system},
        ...messages,
      ],
    });
    if ((messages.last['content'] as String).trim().isEmpty) {
      throw const FormatException('Empty Graph prompt');
    }
    final grant = currentGrant();
    if (grant == null || grant.tenantId != tenantId) {
      throw const LlmConnectorAuthenticationRequired();
    }
    void check() {
      if (token.isCancelled) throw const LlmConnectorRequestCancelled();
      if (!identical(grant, currentGrant()) || !grant.isUsable) {
        throw const LlmConnectorAuthenticationRequired();
      }
    }

    check();
    final id = await createM365GraphConversation(
      client,
      token: token,
      grant: grant,
    );
    check();
    final answer = await sendM365GraphTurn(
      client,
      conversationId: id,
      expectedTurn: 1,
      prompt: prompt,
      timeZone: timeZone,
      token: token,
      grant: grant,
      stream: stream,
    );
    check();
    return answer;
  }
}
