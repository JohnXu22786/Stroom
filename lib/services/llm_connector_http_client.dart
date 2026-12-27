import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/llm_account.dart';
import '../models/ai_stream_event.dart';
import 'conol_chat.dart';
import 'freebuff_run.dart';
import 'qwenwork.dart';
import 'visible_chat.dart';
import 'deepseek_chat_request.dart';
import 'huggingchat_client.dart';
import 'yuanbao_chat.dart';
import 'notrack_chat.dart';
import 'arena_web.dart';
import 'claude_web.dart';
import 'gemini_web.dart';
import 'website_cookie_turn.dart';
import 'muse_web.dart';
import 'blackbox_web.dart';
import '../providers/m365_graph_chat_provider.dart';
import 'hyperagent_chat.dart';
import 'poe_web_http.dart';
import 'dola_web_chat.dart';
import 'notion_web_http.dart';
import 'grok_web_chat.dart';
import 'perplexity_web_chat.dart';
import 't3_endpoint.dart';
import 't3_web_chat.dart';
import 'adapta_chat.dart';
import 'uc_persona_socket.dart';
import 'uc_session.dart';
import 'venice_web_chat.dart';
import 'kimi_web_chat.dart';
import '../providers/kimi_web_stream.dart';
import '../ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) '../ai_gateway/realtime_channel_io.dart';
import 'inner_ai_chat.dart';
import 'syntx_chat.dart';
import 'm365_web.dart';
import 'twinmind_chat.dart';
import 'copilot_web_socket.dart';
import 'chatplayground_http.dart';
import 'promptql_transport.dart';
import '../providers/huggingchat_stream.dart';
import 'aws_bedrock_converse.dart';
import 'aws_bedrock_event_stream.dart';
import 'aws_credential_chain.dart';
import 'aws_sigv4.dart';
import 'llm_connector_service.dart';
import 'llm_output_modalities.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';
export 'llm_connector_authentication.dart';
export 'llm_connector_cancellation.dart';
import 'zenmux_studio_request.dart';
import 'llm_provider_preset_catalog.dart';
import 'omniroute_transport.dart'
    if (dart.library.js_interop) 'omniroute_transport_web.dart';
import 'agentrouter_claude_version_resolver.dart';
import 'ai_horde_connector.dart';
import 'llm_oauth_flow.dart';
import 'devin_connect_rpc.dart';
import 'cursor_connect_rpc.dart';
import 'cursor_http2_transport.dart';
import 'cursor_api_key_auth.dart';
import 'trae_solo_connector.dart';
import 'zed_hosted_connector.dart';
import 'amazon_q_connector.dart';
import 'oneminai_protocol.dart';
import '../ai_gateway/ai_gateway_contracts.dart';
import '../ai_gateway/ai_gateway_realtime_session.dart';

/// A connector response contains the upstream payload and request-level usage.
/// Account quota is populated only when a connector supplies a comparable,
/// explicitly supported observation.
class LlmConnectorResponse {
  final int statusCode;
  final Map<String, List<String>> headers;
  final Object? body;
  final LlmConnectorObservation observation;
  final Future<LlmConnectorObservation>? completedObservation;

  const LlmConnectorResponse({
    required this.statusCode,
    required this.body,
    required this.observation,
    this.headers = const {},
    this.completedObservation,
  });
}

/// Sends connector-native requests. Each connector retains its own protocol
/// path, authentication headers, and request body; no protocol conversion is
/// performed here.
class LlmConnectorHttpClient {
  static const nativeCookieEvents = {conolBase, huggingChatBase, yuanbaoBase, museBase, geminiWebBase, claudeWebBase, arenaBase, notrackBase, blackboxBase, hyperAgentBase, poeWebBase, innerAiBase, notionBase, dolaBase, grokBase, perplexityBase, vercelBase, t3Base};
  final LlmAccountConnectorService accountService;
  final Dio _dio;
  final Future<RealtimeChannelConnection> Function(Uri,Map<String,String>,Duration,{bool followRedirects}) ucSocket;
  final CopilotSocketOpener copilotSocket;
  final HttpClientAdapter Function()? syntxTransport;
  final LlmNativeRequestBuilder _requestBuilder;
  final AgentRouterClaudeVersionResolver _agentRouterVersionResolver;
  late final ZedHostedApiClient _zedHostedApi = ZedHostedApiClient(dio: _dio);

  LlmConnectorHttpClient({
    required this.accountService,
    this.syntxTransport,
    this.ucSocket = connectRealtimeChannel,
    this.copilotSocket = openCopilotSocket,
    Dio? dio,
    LlmNativeRequestBuilder? requestBuilder,
    AgentRouterClaudeVersionResolver? agentRouterVersionResolver,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 60),
              ),
            ),
        _requestBuilder = requestBuilder ?? LlmNativeRequestBuilder(),
        _agentRouterVersionResolver =
            agentRouterVersionResolver ?? AgentRouterClaudeVersionResolver();

  /// Opens a source-defined Realtime session for a catalogued API-key model.
  /// The account credential remains inside the connector service and the
  /// provider adapter pins the socket to its public API host.
  Future<AiGatewayRealtimeSession> connectRealtime({
    required AiGatewayAccount account,
    required String modelId,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const LlmConnectorRequestCancelled();
    }
    final storedAccount = await accountService.getAccount(account.id);
    if (storedAccount == null ||
        storedAccount.connectorType != account.connectorType ||
        storedAccount.authType != 'api_key' ||
        !storedAccount.models.any(
          (model) => model.upstreamModelId == modelId,
        )) {
      throw const LlmConnectorAuthenticationRequired();
    }
    final providerId = AiGatewayRealtimeProtocol.providerForModel(
      storedAccount.connectorType,
      modelId,
    );
    if (providerId == null) {
      throw const LlmConnectorHttpException();
    }
    final credential = await accountService.readCredential(storedAccount.id);
    if (credential == null || credential.trim().isEmpty) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (cancelToken?.isCancelled == true) {
      throw const LlmConnectorRequestCancelled();
    }
    var sessionCredential = credential;
    if (providerId == 'openai') {
      try {
        final response = await _dio.post<Object?>(
          'https://api.openai.com/v1/realtime/client_secrets',
          data: AiGatewayOpenAiRealtimeAdapter.buildClientSecretRequest(
            modelId,
          ),
          options: Options(
            headers: {'Authorization': 'Bearer $credential'},
            followRedirects: false,
            validateStatus: (status) =>
                status != null && status >= 200 && status < 300,
          ),
          cancelToken: cancelToken,
        );
        if (response.data is! Map ||
            (response.data as Map)['value'] is! String ||
            ((response.data as Map)['value'] as String).trim().isEmpty) {
          throw const LlmConnectorHttpException();
        }
        sessionCredential = ((response.data as Map)['value'] as String).trim();
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) {
          throw const LlmConnectorRequestCancelled();
        }
        if (error.response?.statusCode == 401 ||
            error.response?.statusCode == 403) {
          throw const LlmConnectorAuthenticationRequired();
        }
        throw LlmConnectorHttpException(statusCode: error.response?.statusCode);
      }
    }
    if (cancelToken?.isCancelled == true) {
      throw const LlmConnectorRequestCancelled();
    }
    final options = AiGatewayRealtimeProtocol.prepareConnection(
      providerId: providerId,
      authType: storedAccount.authType,
      apiKey: sessionCredential,
      modelId: modelId,
    );
    return AiGatewayRealtimeProtocol.connect(options, cancelToken: cancelToken);
  }

  Future<LlmConnectorResponse> request({
    required LlmAccount account,
    required String modelId,
    required Object? body,
    String? conversationId,
    bool stream = false,
    String? nativeFormat,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    Future<void> Function()? onRequestSent,
    Duration? connectTimeout,
    Duration? sendTimeout,
    Duration? receiveTimeout,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const LlmConnectorRequestCancelled();
    }
    var requestSentMarkerStarted = false;
    Future<void>? requestSentMarker;
    var requestSentMarkerFailed = false;
    void markRequestSent() {
      if (requestSentMarkerStarted) return;
      requestSentMarkerStarted = true;
      requestSentMarker = Future<void>.sync(() async {
        await onRequestSent?.call();
      }).then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          requestSentMarkerFailed = true;
        },
      );
    }

    Future<void> waitForRequestSentMarker() async {
      final marker = requestSentMarker;
      if (marker != null) await marker;
      if (requestSentMarkerFailed) {
        throw const LlmConnectorHttpException();
      }
    }

    void reportSendProgress(int sent, int total) {
      if (sent > 0) markRequestSent();
      onSendProgress?.call(sent, total);
    }

    if (modelId.trim().isEmpty) {
      throw const LlmConnectorHttpException();
    }
    var storedAccount = await accountService.getAccount(account.id);
    if (storedAccount == null ||
        LlmConnectorRegistry.canonicalId(storedAccount.connectorType) !=
            LlmConnectorRegistry.canonicalId(account.connectorType)) {
      throw const LlmConnectorHttpException();
    }
    if ((account.authType == 'cookie' || storedAccount.authType == 'cookie') &&
        (storedAccount.authType != account.authType ||
            storedAccount.credentialRef != account.credentialRef ||
            storedAccount.endpointConfig['baseUrl'] != account.endpointConfig['baseUrl'])) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (visibleSites.containsKey(storedAccount.connectorType)) {
      throw const LlmConnectorHttpException();
    }
    if (storedAccount.connectorType == 'm365-graph') {
      final session = accountService.graphSession(account.id);
      if (account.credentialRef != session.reference || storedAccount.credentialRef != session.reference ||
          account.authType != 'graph_delegated' || storedAccount.authType != account.authType ||
          !stream || modelId != 'm365-copilot' || body is! Map || body['model'] != modelId) {
        throw const LlmConnectorHttpException();
      }
      conolPrompt(body);
      final messages = [for (final m in body['messages'] as List) Map<String,dynamic>.from(m as Map)];
      Stream<AIStreamEvent> graphEvents() async* {
        final auth = accountService.graphHttp();
        try {
          final provider = await M365GraphChatProvider.fromSession(session: session,
              authorizationClient: auth, client: _dio, timeZone: 'UTC');
          if ((await accountService.getAccount(account.id))?.credentialRef != session.reference) {
            throw const LlmConnectorAuthenticationRequired();
          }
          if (cancelToken?.isCancelled == true) throw const LlmConnectorRequestCancelled();
          markRequestSent();
          await waitForRequestSentMarker();
          yield* provider.chatStream(messages, model: modelId, cancelToken: cancelToken);
        } finally { auth.close(); }
      }
      return LlmConnectorResponse(statusCode: 200, body: graphEvents(), observation: LlmConnectorObservation());
    }
    if (LlmConnectorRegistry.isTextOnlyWebsiteSession(storedAccount.connectorType)) {
      final saved = storedAccount;
      if (account.credentialRef != saved.credentialRef ||
          account.authType != 'session_token' || saved.authType != account.authType) {
        throw const LlmConnectorAuthenticationRequired();
      }
      if (!stream || body is! Map || body['model'] != modelId) {
        throw const LlmConnectorHttpException();
      }
      final prompt = conolPrompt(body);
      final effort = body['reasoning_effort'];
      final messages = const {'chatplayground', 'adapta-web', 'venice-web', 'kimi-web', 'uc'}.contains(saved.connectorType) ? [
        for (final m in body['messages'] as List)
          <String,String>{'role': m['role'] as String, 'content': m['content'] as String},
      ] : null;
      final token = cancelToken ?? CancelToken();
      Future<LlmAccount> checkedSession() async {
        final current = await accountService.getAccount(saved.id);
        if (current == null || current.credentialRef != saved.credentialRef ||
            current.status == LlmAccountStatus.paused ||
            current.status == LlmAccountStatus.needsAttention ||
            !current.models.any((m) => m.upstreamModelId == modelId)) {
          throw const LlmConnectorHttpException();
        }
        return current;
      }
      Future<String> credential() async {
        final secret = await accountService.readWebsiteSession(await checkedSession());
        await checkedSession();
        return secret;
      }
      if (saved.connectorType == 'deepseek-web') {
        Stream<List<int>> completion() async* {
          if (token.isCancelled) throw const LlmConnectorRequestCancelled();
          final secret = await credential();
          await onRequestSent?.call();
          await checkedSession();
          for (var attempt = 0; attempt < 2; attempt++) {
            var exchanged = false;
            var started = false;
            if (attempt > 0 && await credential() != secret) throw const LlmConnectorHttpException();
            final client = _dio.clone(options: BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              headers: {'Authorization': 'Bearer $secret'},
            ));
            try {
              final current = await client.get<Object?>(
                'https://chat.deepseek.com/api/v0/users/current',
                options: Options(followRedirects: false, receiveTimeout: const Duration(seconds: 15)),
                cancelToken: token,
              );
              final profile = current.data;
              if (profile is Map && profile['code'] == 40003) {
                throw const LlmConnectorAuthenticationRequired();
              }
              if (current.statusCode != 200 || profile is! Map ||
                  (profile['code'] != null && profile['code'] != 0)) {
                throw const LlmConnectorHttpException();
              }
              final data = profile['data'];
              if (data is Map && data['biz_code'] != null && data['biz_code'] != 0) {
                throw const LlmConnectorHttpException();
              }
              final info = data is Map ? data['biz_data'] : profile['biz_data'];
              final access = info is Map ? info['token'] : null;
              if (access is! String || !RegExp(r'^[!-~]+$').hasMatch(access)) {
                throw const LlmConnectorHttpException();
              }
              if (await credential() != secret) throw const LlmConnectorHttpException();
              if (token.isCancelled) throw const LlmConnectorRequestCancelled();
              client.options.headers['Authorization'] = 'Bearer $access';
              exchanged = true;
              await for (final bytes in DeepSeekChatRequest.granted(
                authorizedClient: client,
                model: modelId,
                eligibleModes: const {'standard': DeepSeekChatMode.standard, 'expert': DeepSeekChatMode.expert},
                body: body,
                cancelToken: token,
              )) {
                started = true;
                yield bytes;
              }
              return;
            } on LlmConnectorAuthenticationRequired {
              if (exchanged) {
                if (!started && attempt == 0) continue;
                throw const LlmConnectorHttpException();
              }
              accountService.noteRejectedWebsiteSession(saved);
              rethrow;
            } on DioException catch (error) {
              if (token.isCancelled) throw const LlmConnectorRequestCancelled();
              if (error.response?.statusCode == 401 || error.response?.statusCode == 403) {
                final denial = error.response?.data;
                final rejected = error.response?.statusCode == 401 ||
                    (denial is Map && denial['code'] == 40003);
                if (exchanged) {
                  if (!started && attempt == 0 && rejected) continue;
                  throw const LlmConnectorHttpException();
                }
                // Generic 403 can reflect a site restriction.
                if (!rejected) {
                  throw const LlmConnectorHttpException();
                }
                accountService.noteRejectedWebsiteSession(saved);
                throw const LlmConnectorAuthenticationRequired();
              }
              if (error.response?.statusCode == 429) throw DeepSeekRateLimited();
              throw const LlmConnectorHttpException();
            }
          }
        }
        return LlmConnectorResponse(statusCode: 200, body: completion(), observation: LlmConnectorObservation());
      }
      Stream<AIStreamEvent> events() async* {
        if (token.isCancelled) throw const LlmConnectorRequestCancelled();
        late void Function() rejectAccess;
        Future<String> requestCredential() async {
          final access = await credential();
          rejectAccess = accountService.websiteRejectionHandler(saved, access);
          return access;
        }
        final session = await requestCredential();
        await onRequestSent?.call();
        try {
          if (saved.connectorType == 'promptql') {
            final String text;
            try {
              text = await sendPromptQl(_dio, session, token, () async {
                await checkedSession();
                if (token.isCancelled) throw const LlmConnectorRequestCancelled();
              }, modelId, prompt);
            } catch (_) {
              if (token.isCancelled) throw const LlmConnectorRequestCancelled();
              rethrow;
            }
            yield AIStreamEvent(text);
            return;
          }
          if (saved.connectorType == 'kimi-web') {
            await checkedSession();
            try {
              await for (final event in KimiWebChat.send(
                authorizedClient: _dio,
                session: session,
                body: {
                  'model': modelId,
                  'messages': messages,
                  if (effort != null) 'reasoning_effort': effort,
                },
                cancelToken: token,
              )) {
                yield event;
              }
            } on KimiUnauthenticated {
              throw const LlmConnectorAuthenticationRequired();
            } on DioException catch (error) {
              if (token.isCancelled) throw const LlmConnectorRequestCancelled();
              if (error.response?.statusCode == 401) {
                throw const LlmConnectorAuthenticationRequired();
              }
              rethrow;
            }
            return;
          }
          if (saved.connectorType == 'venice-web') {
            await for (final event in sendVeniceWeb(client: _dio, token: token,
                credential: credential, model: modelId, messages: messages!,
                grantedModels: saved.models.map((m) => m.upstreamModelId).toSet())) {
              yield event;
            }
            return;
          }
          if (saved.connectorType == 'uc') {
            await for (final event in sendUcPersona(uid: ucSessionUid(session),
                model: modelId, grantedModels: saved.models.map((m)=>m.upstreamModelId).toSet(),
                messages: messages!, credential: credential, cancelToken: token, connect: ucSocket)) {
              yield event;
            }
            return;
          }
          if (saved.connectorType == 'adapta-web') {
            await for (final event in sendAdapta(client: _dio, token: token,
                sessionToken: credential, model: modelId, messages: messages!)) {
              yield event;
            }
            return;
          }
          if (messages != null) {
            await for (final text in sendChatPlaygroundRoute(client: _dio, token: token,
                credential: credential, route: modelId, messages: messages)) {
              yield AIStreamEvent(text);
            }
            return;
          }
          if (saved.connectorType == 'copilot-web') {
            await for (final event in sendCopilotSession(client: _dio,
                credential: credential, prompt: prompt, model: modelId,
                cancelToken: token, connect: copilotSocket)) {
              yield event;
            }
            return;
          }
          if (saved.connectorType == 'copilot-m365-web') {
            if (modelId != 'm365-web-chat') throw const LlmConnectorHttpException();
            await for (final event in sendM365Web(session: session, prompt: prompt, credential: requestCredential,
                token: token, connect: ucSocket)) {
              yield event;
            }
            return;
          }
          if (saved.connectorType == 'twinmind') {
            await for (final event in sendTwinMind(client: _dio, token: token,
                credential: requestCredential, model: modelId, prompt: prompt)) {
              yield event;
            }
            return;
          }
          await for (final event in sendSyntx(openClient: () {
            final client = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 60)));
            if (syntxTransport != null) client.httpClientAdapter = syntxTransport!();
            return client;
          }, openStreamTransport: syntxTransport, credential: credential,
              token: token, model: modelId, prompt: prompt)) {
            yield event;
          }
        } on LlmConnectorAuthenticationRequired {
          if (!token.isCancelled) {
            rejectAccess();
          }
          rethrow;
        } on LlmConnectorRequestCancelled {
          rethrow;
        } catch (_) {
          throw const LlmConnectorHttpException();
        }
      }
      return LlmConnectorResponse(statusCode: 200, body: events(), observation: LlmConnectorObservation());
    }
    final cookieBase = storedAccount.endpointConfig['baseUrl'];
    if (storedAccount.authType == 'cookie' && nativeCookieEvents.contains(cookieBase)) {
      final saved = storedAccount;
      if (!stream || body is! Map || body['model'] != modelId ||
          !saved.models.any((m) => m.upstreamModelId == modelId)) {
        throw const LlmConnectorHttpException();
      }
      if (cookieBase == yuanbaoBase && !supportsYuanbao(modelId)) {
        throw const LlmConnectorHttpException();
      }
      final prompt = conolPrompt(body);
      final t3Messages = const {t3Base, vercelBase, blackboxBase}.contains(cookieBase) ? [
        for (final m in body['messages'] as List)
          <String,String>{'role': m['role'] as String, 'content': m['content'] as String},
      ] : null;
      if (cookieBase == dolaBase && !dolaModels.contains(modelId)) {
        throw const LlmConnectorHttpException();
      }
      if (cookieBase == grokBase && !grokModes.contains(modelId)) {
        throw const LlmConnectorHttpException();
      }
      if (cookieBase == perplexityBase && !perplexityModels.containsKey(modelId)) {
        throw const LlmConnectorHttpException();
      }
      if (cookieBase == notrackBase &&
          (modelId != notrackModel || prompt.length > 3800)) {
        throw const LlmConnectorHttpException();
      }
      final effort = body['reasoning_effort'];
      final token = cancelToken ?? CancelToken();
      Future<LlmAccount> checkedCookie() async {
        final active = await accountService.getAccount(saved.id);
        if (active == null || active.authType != 'cookie' ||
            active.endpointConfig['baseUrl'] != cookieBase ||
            active.credentialRef != saved.credentialRef ||
            active.status == LlmAccountStatus.paused ||
            active.status == LlmAccountStatus.needsAttention ||
            !active.models.any((m) => m.upstreamModelId == modelId)) {
          throw const LlmConnectorAuthenticationRequired();
        }
        return active;
      }
      Future<Map<String, String>> headers() async {
        final cookie = await accountService.readCookieCredential(await checkedCookie());
        await checkedCookie();
        return {'Cookie': cookie};
      }
      Stream<AIStreamEvent> events() async* {
        if (token.isCancelled) throw const LlmConnectorRequestCancelled();
        await checkedCookie();
        if (token.isCancelled) throw const LlmConnectorRequestCancelled();
        await onRequestSent?.call();
        WebsiteCookieTurn? turn;
        void rejectSession() {
          if (token.isCancelled) return;
          final pending = turn;
          if (pending != null) {
            // Compare the original value under the same lease as a rotation.
            pending.revoked = true;
          } else if (!LlmAccountConnectorService.rotatingCookieSites.contains(cookieBase)) {
            accountService.noteRejectedCookie(saved);
          }
        }
        final client = _dio.clone();
        try {
          if (LlmAccountConnectorService.rotatingCookieSites.contains(cookieBase)) {
            final raw = (await headers())['Cookie']!;
            turn = WebsiteCookieTurn(Uri.parse(cookieBase as String).origin, raw);
            client.interceptors.add(turn);
          }
          if (cookieBase == museBase) {
            if (modelId != museModel) throw const LlmConnectorHttpException();
            Future<String> credential() async => (await headers())['Cookie']!;
            await for (final event in sendMuseWeb(session: await credential(), credential: credential,
                prompt: prompt, token: token, connect: ucSocket)) {
              yield event;
            }
            return;
          }
          if (cookieBase == geminiWebBase) {
            await for (final event in sendGeminiWeb(client: client, headers: headers, prompt: prompt, model: modelId, token: token)) {
              yield event;
            }
            return;
          }
          if (cookieBase == claudeWebBase) {
            await for (final event in sendClaudeWeb(client: client, cookie: (await headers())['Cookie']!,
              token: token, model: modelId, prompt: prompt)) {
              yield event;
            }
            return;
          }
          if (cookieBase == arenaBase) {
            await for (final event in sendArena(client: client, cookie: (await headers())['Cookie']!,
              token: token, model: modelId, prompt: prompt)) {
              yield event;
            }
            return;
          }
          if (cookieBase == blackboxBase) {
            if (modelId != blackboxModel) throw const LlmConnectorHttpException();
            await for (final event in sendBlackbox(client: client, secret: (await headers())['Cookie']!,
              token: token, messages: t3Messages!)) {
              yield event;
            }
            return;
          }
          if (cookieBase == hyperAgentBase) {
            await for (final event in sendHyperAgent(client: client, headers: headers, token: token,
              prompt: prompt, model: modelId,
              selectedModels: saved.models.map((m) => m.upstreamModelId).toSet())) {
              yield event;
            }
            return;
          }
          if (cookieBase == poeWebBase) {
            if (modelId != poeWebModel) throw const LlmConnectorHttpException();
            try {
              final text = await sendPoeWeb(
                client: client, cookie: (await headers())['Cookie']!, token: token,
                bot: 'Assistant', grantedBots: const {'Assistant'}, completedState: 'complete',
                messages: [{'role': 'user', 'content': prompt}],
              );
              yield AIStreamEvent(text);
            } on LlmConnectorAuthenticationRequired {
              rejectSession();
              rethrow;
            }
            return;
          }
          if (cookieBase == notionBase) {
            final cookie = (await headers())['Cookie']!;
            final session = notionSession(cookie);
            if (session == null) throw const LlmConnectorAuthenticationRequired();
            final String text;
            try {
              text = await sendFreshNotionThread(client: client, cookie: cookie,
                spaceId: session.space, userId: session.user, routeId: modelId,
                grantedModels: const {'notion-ai'}, text: prompt, token: token);
            } on LlmConnectorAuthenticationRequired {
              rejectSession();
              rethrow;
            }
            await checkedCookie();
            yield AIStreamEvent(text);
            return;
          }
          if (cookieBase == dolaBase) {
            final session = dolaSession((await headers())['Cookie']!);
            if (session == null) throw const LlmConnectorAuthenticationRequired();
            await for (final event in sendDolaWeb(client: client, token: token,
                model: modelId, query: prompt, deviceId: session.deviceId,
                onUnauthorized: () => rejectSession(),
                cookie: () async {
                  await checkedCookie();
                  return session.cookie;
                })) {
              yield event;
            }
            return;
          }
          final hugging = cookieBase == huggingChatBase
              ? HuggingChatClient(client, token, headers, onUnauthorized: () {
                  if (!token.isCancelled) rejectSession();
                }) : null;
          final replies = hugging != null
              ? sendHuggingChat(hugging, cleanup: hugging.cleanup,
                  model: modelId, text: prompt, cancelled: () => token.isCancelled)
              : cookieBase == innerAiBase
              ? InnerAiChat(client, token, () async => innerAiToken((await headers())['Cookie']!)!)
                  .send(modelId, prompt)
              : t3Messages != null
              ? sendT3Web(vercelV0: cookieBase == vercelBase, client: client, token: token, model: modelId, messages: t3Messages,
                  onUnauthorized: () => rejectSession(),
                  cookie: () async => (await headers())['Cookie']!)
              : cookieBase == grokBase
              ? sendGrokWeb(client: client, token: token, model: modelId, query: prompt,
                  onUnauthorized: () => rejectSession(),
                  cookie: () async => (await headers())['Cookie']!)
              : cookieBase == perplexityBase
              ? sendPerplexityWeb(client: client, token: token, model: modelId, query: prompt,
                  onUnauthorized: () => rejectSession(),
                  cookie: () async => (await headers())['Cookie']!)
              : cookieBase == notrackBase
              ? sendNotrack(client: client, headers: headers, token: token, prompt: prompt)
              : cookieBase == yuanbaoBase
              ? sendYuanbao(client: client, headers: headers, model: modelId,
                  prompt: prompt, token: token)
              : sendConol(
            authorizedClient: client, headers: headers, prompt: prompt,
            model: modelId, effort: effort == 'none' ? null : effort as String?,
            cancelToken: token,
          );
          await for (final event in replies) {
            yield event;
          }
        } on LlmConnectorAuthenticationRequired {
          if (token.isCancelled) throw const LlmConnectorRequestCancelled();
          rejectSession();
          rethrow;
        } on DioException catch (error) {
          if (token.isCancelled) throw const LlmConnectorRequestCancelled();
          if (error.response?.statusCode == 401) {
            rejectSession();
            throw const LlmConnectorAuthenticationRequired();
          }
          throw const LlmConnectorHttpException();
        } catch (_) {
          if (token.isCancelled) throw const LlmConnectorRequestCancelled();
          throw const LlmConnectorHttpException();
        } finally {
          if (turn != null && turn.touched && !token.isCancelled) {
            await accountService.finishCookieTurn(saved, turn);
          }
        }
      }
      return LlmConnectorResponse(statusCode: 200, body: events(), observation: LlmConnectorObservation());
    }
    if (LlmAccountConnectorService.poeGrantExpired(storedAccount)) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (storedAccount.authType == 'personal' || account.authType == 'personal') {
      if (storedAccount.authType != account.authType ||
          storedAccount.credentialRef != account.credentialRef) {
        throw const LlmConnectorAuthenticationRequired();
      }
      try {
        final result = await accountService.submitPersonal(
          storedAccount, modelId, body,
          stream: stream,
          cancelToken: cancelToken,
          onRequestSent: onRequestSent,
        );
        return LlmConnectorResponse(
          statusCode: 200, body: result, observation: LlmConnectorObservation(),
        );
      } on InvalidPersonalRequest {
        throw const LlmConnectorHttpException();
      } on LlmAccountConnectorException {
        throw const LlmConnectorAuthenticationRequired();
      }
    }
    // DeepSeek Flash accepts image inputs but produces text replies.
    if (storedAccount.connectorType == 'deepseek' && body is Map) {
      try {
        requireTextOutput(body);
      } on FormatException {
        throw const LlmConnectorHttpException();
      }
    }
    if (storedAccount.connectorType == 'aistudio' &&
        storedAccount.authType == 'relay') {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (LlmConnectorRegistry.canonicalId(storedAccount.connectorType) ==
            'claude' &&
        storedAccount.authType == 'setup_token') {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (storedAccount.authType == 'oauth' &&
        !LlmOAuthProviderPolicy.forProvider(
          storedAccount.connectorType,
        ).supported) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (storedAccount.connectorType == 'qoder' &&
        storedAccount.authType == 'oauth' &&
        storedAccount.status == LlmAccountStatus.needsAttention) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (storedAccount.connectorType == 'antigravity') {
      try {
        storedAccount = await accountService.ensureAntigravityProjectId(
          storedAccount,
          cancelToken: cancelToken,
        );
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) {
          throw const LlmConnectorRequestCancelled();
        }
        throw const LlmConnectorHttpException();
      } catch (_) {
        throw const LlmConnectorHttpException();
      }
    }
    final accountForRefresh = storedAccount;
    var didPrepareCredential = false;
    var didRetry = false;
    var didCursorApiKeyRetry = false;
    Future<bool> refreshTraeCredential() async {
      try {
        return await accountService.refreshCredential(
          accountForRefresh,
          cancelToken: cancelToken,
        );
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) {
          throw const LlmConnectorRequestCancelled();
        }
        throw const LlmConnectorAuthenticationRequired();
      } catch (_) {
        throw const LlmConnectorAuthenticationRequired();
      }
    }

    var didRetryZedToken = false;
    while (true) {
      final requestCancelToken = _requestCancelToken(cancelToken);
      final credential =
          await accountService.readRequestCredential(storedAccount);
      final bedrockStreamingCapability =
          storedAccount.connectorType == 'bedrock'
              ? storedAccount.models
                  .where((model) => model.upstreamModelId == modelId)
                  .map((model) => model.capabilities['streaming'])
                  .firstOrNull
              : null;
      final useConverse =
          storedAccount.connectorType == 'bedrock' && nativeFormat == null;
      final useBedrockEventStream = useConverse &&
          stream &&
          bedrockStreamingCapability != false;
      final useAmazonQEventStream = storedAccount.connectorType == 'amazon-q';
      if (storedAccount.connectorType == 'trae') {
        if (storedAccount.authType != 'session_token' ||
            !storedAccount.models.any(
              (model) => model.upstreamModelId == modelId,
            ) ||
            credential == null ||
            body is! Map ||
            body['messages'] is! List) {
          throw const LlmConnectorAuthenticationRequired();
        }
        final requestMessages = body['messages'] as List;
        final traeCredential = TraeSoloCredential.fromPastedValue(credential);
        if (!didPrepareCredential &&
            !traeCredential.expiresAt.isAfter(DateTime.now().toUtc())) {
          didPrepareCredential = true;
          if (traeCredential.refreshToken != null &&
              await refreshTraeCredential()) {
            continue;
          }
          throw const LlmConnectorAuthenticationRequired();
        }
        final requestTools = body['tools'];
        final requestFunctions = body['functions'];
        if ((requestTools is Iterable && requestTools.isNotEmpty) ||
            (requestFunctions is Iterable && requestFunctions.isNotEmpty) ||
            body['function_call'] != null ||
            requestMessages.any(
              (message) =>
                  message is Map &&
                  (message['role'] == 'tool' ||
                      message['tool_calls'] != null ||
                      message['function_call'] != null),
            )) {
          throw const LlmConnectorHttpException(code: 'unsupported_capability');
        }
        try {
          final result = await TraeSoloHttpAdapter(_dio).request(
            baseUrl: TraeSoloConnector.defaultBaseUrl,
            credential: credential,
            modelId: modelId,
            messages: requestMessages.cast<dynamic>(),
            stream: stream,
            cancelToken: requestCancelToken,
            onRequestSent: () {
              markRequestSent();
              return waitForRequestSentMarker();
            },
          );
          return LlmConnectorResponse(
            statusCode: result.statusCode,
            headers: result.headers,
            body: result.body,
            observation: LlmConnectorObservation(),
          );
        } on TraeSoloAuthenticationException {
          throw const LlmConnectorAuthenticationRequired();
        } on TraeSoloHttpException catch (error) {
          if (error.statusCode == 401 || error.statusCode == 403) {
            if (!didRetry && traeCredential.refreshToken != null) {
              didRetry = true;
              if (await refreshTraeCredential()) {
                continue;
              }
            }
            throw const LlmConnectorAuthenticationRequired();
          }
          throw LlmConnectorHttpException(
            statusCode: error.statusCode == 0 ? null : error.statusCode,
            code: 'upstream_error',
          );
        } on DioException catch (error) {
          if (CancelToken.isCancel(error)) {
            throw const LlmConnectorRequestCancelled();
          }
          throw const LlmConnectorHttpException();
        } on FormatException {
          throw const LlmConnectorHttpException(code: 'invalid_request');
        } catch (_) {
          throw const LlmConnectorHttpException();
        }
      }
      if (!didPrepareCredential &&
          _needsInitialCredentialRefresh(storedAccount, credential)) {
        didPrepareCredential = true;
        try {
          if (await accountService.refreshCredential(
            storedAccount,
            cancelToken: cancelToken,
          )) {
            continue;
          }
        } on DioException catch (error) {
          if (CancelToken.isCancel(error)) {
            throw const LlmConnectorRequestCancelled();
          }
          throw const LlmConnectorHttpException();
        } catch (_) {
          throw const LlmConnectorHttpException();
        }
      }
      late final LlmPreparedNativeRequest prepared;
      try {
        AwsSigV4Credentials? awsCredentials;
        String? zedLlmToken;
        if (storedAccount.connectorType == 'zed-hosted') {
          final decoded = jsonDecode(credential ?? '');
          if (decoded is! Map) {
            throw const LlmConnectorAuthenticationRequired();
          }
          final zedCredentials = Map<String, dynamic>.from(decoded);
          zedCredentials['account_id'] = storedAccount.id;
          zedLlmToken = await _zedHostedApi.fetchInferenceToken(
            zedCredentials,
            forceRefresh: didRetryZedToken,
            cancelToken: requestCancelToken,
          );
        }
        if (storedAccount.connectorType == 'bedrock') {
          if (storedAccount.authType != 'api_key') {
            try {
              if (storedAccount.authType == 'aws_credentials') {
                final decoded = jsonDecode(credential ?? '');
                if (decoded is! Map) {
                  throw const LlmConnectorHttpException();
                }
                awsCredentials = AwsSigV4Credentials.fromJson(
                  Map<String, dynamic>.from(decoded),
                );
              } else {
                awsCredentials = await AwsCredentialChain.resolve();
              }
            } catch (_) {
              throw const LlmConnectorHttpException(
                code: 'aws_credentials_unavailable',
              );
            }
            if (awsCredentials == null) {
              throw const LlmConnectorHttpException(
                code: 'aws_credentials_unavailable',
              );
            }
          }
        }
        final endpointConfig = storedAccount.endpointConfig;
        final selectedModel = storedAccount.models
            .where((model) => model.upstreamModelId == modelId)
            .firstOrNull;
        final configuredProtocol =
            selectedModel?.config['apiProtocolOverride'] ??
                endpointConfig['apiProtocol'];
        final effectiveNativeFormat = nativeFormat ??
            (endpointConfig['providerPresetId'] == 'agentrouter' &&
                    (configuredProtocol == 'anthropic.messages' ||
                        configuredProtocol == null)
                ? 'anthropic'
                : configuredProtocol);
        final useAgentRouterClaudeProfile =
            storedAccount.connectorType == 'openai-compatibility' &&
                endpointConfig['providerPresetId'] == 'agentrouter' &&
                (effectiveNativeFormat == 'anthropic' ||
                    effectiveNativeFormat == 'anthropic.messages');
        final agentRouterVersion = useAgentRouterClaudeProfile
            ? await _agentRouterVersionResolver.resolve()
            : null;
        prepared = _requestBuilder.build(
          account: storedAccount,
          credential: credential,
          awsCredentials: awsCredentials,
          zedLlmToken: zedLlmToken,
          modelId: modelId,
          body: body,
          conversationId: conversationId,
          // Devin's source contract exposes unary Connect-RPC. The app's
          // chat stream adapter still expects SSE, which is synthesized from
          // the completed unary response below.
          stream: storedAccount.connectorType == 'devin'
              ? false
              : useAmazonQEventStream
                  ? true
                  : useConverse
                      ? useBedrockEventStream
                      : stream,
          nativeFormat: useAgentRouterClaudeProfile
              ? effectiveNativeFormat
              : nativeFormat,
          agentRouterClaudeVersion: agentRouterVersion,
        );
      } on LlmConnectorHttpException {
        rethrow;
      } on ZedHostedAuthorizationException {
        throw const LlmConnectorAuthenticationRequired();
      } on ZedHostedUnsupportedRequest {
        throw const LlmConnectorHttpException(code: 'unsupported_capability');
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) {
          throw const LlmConnectorRequestCancelled();
        }
        if (_isConnectionFailure(error)) {
          throw const LlmConnectorHttpException(code: 'connection_error');
        }
        throw const LlmConnectorHttpException();
      } on CursorConnectRpcException catch (error) {
        throw LlmConnectorHttpException(
          code: error.code == 'unsupported_images'
              ? 'cursor_inline_images_only'
              : error.code.startsWith('unsupported_')
                  ? 'unsupported_capability'
                  : 'invalid_request',
        );
      } catch (_) {
        throw const LlmConnectorHttpException();
      }
      if (storedAccount.connectorType == 'cursor') {
        try {
          final apiKey =
              storedAccount.authType == 'api_key' ? credential?.trim() : null;
          final accessToken = storedAccount.authType == 'api_key'
              ? apiKey == null
                  ? null
                  : await CursorApiKeyAuth.resolveAccessToken(
                      apiKey,
                      dio: _dio,
                      cancelToken: requestCancelToken,
                    )
              : LlmNativeRequestBuilder.credentialBundleString(
                  credential,
                  const ['access_token', 'accessToken'],
                );
          if (accessToken == null || prepared.body is! List<int>) {
            throw const LlmConnectorAuthenticationRequired();
          }
          final response = await CursorHttp2Transport.open(
            dio: _dio,
            accessToken: accessToken,
            modelId: modelId,
            requestBody: prepared.body as List<int>,
            requestBlobs: prepared.requestBlobs,
            cancelToken: requestCancelToken,
            onRequestSent: () {
              markRequestSent();
              return waitForRequestSentMarker();
            },
          );
          await waitForRequestSentMarker();
          if (response.statusCode < 200 || response.statusCode >= 300) {
            if (response.statusCode == 401 &&
                storedAccount.authType == 'api_key') {
              final apiKey = credential?.trim();
              if (apiKey != null &&
                  CursorApiKeyAuth.retryAfterUnauthorizedResponse(
                    apiKey,
                    statusCode: response.statusCode,
                    alreadyRetried: didCursorApiKeyRetry,
                  )) {
                didCursorApiKeyRetry = true;
                continue;
              }
              throw const LlmConnectorHttpException(
                code: 'cursor_api_key_session_rejected',
              );
            }
            if (response.statusCode == 401 &&
                !didRetry &&
                storedAccount.authType == 'oauth' &&
                _canRefresh(storedAccount)) {
              didRetry = true;
              if (await accountService.refreshCredential(
                storedAccount,
                cancelToken: cancelToken,
              )) {
                continue;
              }
            }
            throw LlmConnectorHttpException(
              code: response.statusCode == 401 || response.statusCode == 403
                  ? 'authentication_required'
                  : 'upstream_error',
            );
          }
          if (stream) {
            final completed = Completer<LlmConnectorObservation>();
            final chunks = _cursorSse(response.deltas, modelId, completed);
            return LlmConnectorResponse(
              statusCode: response.statusCode,
              headers: response.headers,
              body: chunks,
              observation: LlmConnectorObservation(),
              completedObservation: completed.future,
            );
          }
          final text = StringBuffer();
          final reasoning = StringBuffer();
          Map<String, int>? usage;
          await for (final delta in response.deltas) {
            if (delta.text != null) text.write(delta.text);
            if (delta.reasoning != null) reasoning.write(delta.reasoning);
            usage = delta.usage ?? usage;
          }
          if (_isCursorComposerModel(modelId)) {
            text.write(
              CursorConnectFrameDecoder.visibleComposerReply(
                reasoning.toString(),
              ),
            );
            reasoning.clear();
          }
          final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          final decoded = <String, dynamic>{
            'id': 'cursor-${now.toRadixString(16)}',
            'object': 'chat.completion',
            'created': now,
            'model': modelId,
            'choices': [
              {
                'index': 0,
                'message': {
                  'role': 'assistant',
                  'content': text.toString(),
                  if (reasoning.isNotEmpty)
                    'reasoning_content': reasoning.toString(),
                },
                'finish_reason': 'stop',
              },
            ],
          };
          if (usage != null) decoded['usage'] = usage;
          return LlmConnectorResponse(
            statusCode: response.statusCode,
            headers: response.headers,
            body: decoded,
            observation: LlmConnectorObservation(),
          );
        } on LlmConnectorHttpException {
          rethrow;
        } on LlmConnectorRequestCancelled {
          rethrow;
        } on CursorApiKeyAuthException catch (error) {
          throw LlmConnectorHttpException(
            code: error.code == 'api_key_rejected'
                ? 'cursor_api_key_rejected'
                : 'cursor_api_key_exchange_failed',
          );
        } on DioException catch (error) {
          if (CancelToken.isCancel(error)) {
            throw const LlmConnectorRequestCancelled();
          }
          throw const LlmConnectorHttpException(
            code: 'cursor_api_key_exchange_failed',
          );
        } on CursorConnectRpcException catch (error) {
          if (error.code == 'unsupported_capability' ||
              error.code.startsWith('unsupported_')) {
            throw const LlmConnectorHttpException(
              code: 'unsupported_capability',
            );
          }
          if (error.code == 'authentication_required') {
            throw const LlmConnectorAuthenticationRequired();
          }
          if (error.code == 'request_cancelled') {
            throw const LlmConnectorRequestCancelled();
          }
          throw LlmConnectorHttpException(
            code: error.code == 'http2_unavailable' ||
                    error.code == 'transport_error'
                ? 'connection_error'
                : 'upstream_error',
          );
        } catch (_) {
          await waitForRequestSentMarker();
          throw const LlmConnectorHttpException();
        }
      }
      try {
        final transport = storedAccount.connectorType == 'openai-compatibility' &&
                isGatewayPreset(storedAccount.endpointConfig['providerPresetId'])
            ? omniRouteTransport(_dio)
            : _dio;
        final studio = storedAccount.authType == 'cookie' &&
            storedAccount.endpointConfig['baseUrl'] == zenMuxStudioBase;
        if (studio) {
          final latest = await accountService.getAccount(storedAccount.id);
          if (latest == null || latest.status != LlmAccountStatus.ready ||
              latest.credentialRef != storedAccount.credentialRef ||
              latest.authType != 'cookie' ||
              latest.endpointConfig['baseUrl'] != zenMuxStudioBase ||
              latest.endpointConfig['apiProtocol'] != 'anthropic.messages' ||
              !latest.models.any((m) => m.upstreamModelId == modelId)) {
            throw const LlmConnectorHttpException();
          }
        }
        if (studio && (prepared.uri.toString() != '$zenMuxStudioBase/messages' ||
            storedAccount.endpointConfig['apiProtocol'] != 'anthropic.messages' ||
            !storedAccount.models.any((m) => m.upstreamModelId == modelId) ||
            !stream || prepared.body is! Map ||
            (prepared.body as Map)['model'] != modelId)) {
          throw const LlmConnectorHttpException();
        }
        final subscription = studio
            ? zenMuxStudioRequest(prepared.headers['Cookie'] as String)
            : null;
        final run = storedAccount.connectorType == 'freebuff'
            ? await FreebuffRun.start(transport, prepared.headers['Authorization'] as String,
                modelId, requestCancelToken)
            : null;
        late final Response<Object?> response;
        var accepted = false;
        try {
          response = await transport.requestUri<Object?>(
          subscription?.uri ?? prepared.uri,
          data: run == null ? prepared.body : {
            ...prepared.body as Map, 'codebuff_metadata': run.metadata,
          },
          options: Options(
            method: prepared.method,
            headers: run != null ? {...prepared.headers, ...run.headers} : subscription == null ? prepared.headers : {
              ...prepared.headers, ...subscription.headers,
            },
            // Keep the response streamed until its status is known so an
            // oversized error body can be cancelled before Dio buffers it.
            responseType: ResponseType.stream,
            validateStatus: (status) => status != null,
            followRedirects:
                run == null && storedAccount.connectorType != 'codex-device' && storedAccount.connectorType != 'inf-code' &&
                !qwenWorkTypes.contains(storedAccount.connectorType) &&
                !storedAccount.connectorType.startsWith('minimax-code') &&
                storedAccount.authType != 'cookie' &&
                !(storedAccount.connectorType == 'openai-compatibility' &&
                    featuredAccountPreset(storedAccount.endpointConfig) !=
                        null) &&
                storedAccount.connectorType != 'command-code' &&
                storedAccount.connectorType != 'aihorde' &&
                storedAccount.connectorType != 'amazon-q',
            connectTimeout: connectTimeout,
            sendTimeout: sendTimeout,
            receiveTimeout: receiveTimeout ??
                (storedAccount.connectorType == 'aihorde'
                    ? kAiHordeChatTimeout
                    : null),
          ),
          cancelToken: requestCancelToken,
          onSendProgress: reportSendProgress,
        );
          final payload = response.data;
          if (run != null && payload is ResponseBody && (response.statusCode ?? 0) ~/ 100 == 2) {
            payload.stream = run.observe(payload.stream);
            unawaited(requestCancelToken.whenCancel.then((_) => run.finish(false)));
            accepted = true;
          }
        } finally {
          if (run != null && !accepted) unawaited(run.finish(false));
        }
        // A response confirms dispatch, including when Dio did not report an
        // upload callback (for example, an empty request body).
        markRequestSent();
        await waitForRequestSentMarker();
        final status = response.statusCode ?? 0;
        if (studio) {
          // The Studio URI contains a session token. Do not forward arbitrary
          // headers that can echo the request target.
          final mime = response.headers.value('content-type')?.split(';').first.trim().toLowerCase();
          final updates = response.headers['set-cookie']?.toList();
          response.headers.clear();
          if (status >= 200 && status < 300) {
            if (status != 200 || mime != 'text/event-stream') {
              requestCancelToken.cancel();
              throw const LlmConnectorHttpException();
            }
            response.headers.set('content-type', 'text/event-stream');
            if (updates != null && updates.isNotEmpty && !requestCancelToken.isCancelled &&
                response.redirects.isEmpty && response.requestOptions.uri == subscription!.uri &&
                response.requestOptions.headers['Cookie'] == prepared.headers['Cookie']) {
              final turn = WebsiteCookieTurn(prepared.uri.origin, prepared.headers['Cookie'] as String);
              turn.absorbResponse(prepared.uri, updates);
              await accountService.finishCookieTurn(storedAccount, turn);
            }
          }
        } else if (storedAccount.authType == 'cookie') {
          // Even successful responses can echo session URLs in metadata.
          for (final name in const [
            'set-cookie', 'cookie', 'location', 'content-location', 'link',
            'refresh', 'referer',
          ]) {
            response.headers.removeAll(name);
          }
        }
        if (status < 200 || status >= 300) {
          if (status == 401 && studio && !requestCancelToken.isCancelled) {
            final rejected = WebsiteCookieTurn(
              prepared.uri.origin, prepared.headers['Cookie'] as String,
            )..revoked = true;
            await accountService.finishCookieTurn(storedAccount, rejected);
          }
          final failure = await _failureFromResponse(
            status,
            response.headers.map,
            response.data,
            discardBody: stream || storedAccount.authType == 'cookie',
            onErrorBodyLimitReached: () {
              requestCancelToken.cancel('Error response body limit reached');
            },
          );
          if (storedAccount.connectorType == 'zed-hosted' &&
              zedHostedInferenceTokenRejected(status, response.headers.map)) {
            ZedHostedApiClient.clearAccountTokenCache(storedAccount.id);
            if (!didRetryZedToken) {
              didRetryZedToken = true;
              continue;
            }
          }
          if (status == 401 && !didRetry && _canRefresh(storedAccount)) {
            didRetry = true;
            try {
              if (await accountService.refreshCredential(
                storedAccount,
                cancelToken: cancelToken,
              )) {
                continue;
              }
            } on DioException catch (error) {
              if (CancelToken.isCancel(error)) {
                throw const LlmConnectorRequestCancelled();
              }
            } catch (_) {
              // Preserve the authentication response's safe classification
              // data when credential refresh itself cannot complete.
            }
          }
          throw failure;
        }
        final headerObservation = parseLlmConnectorHeaderObservation(
          storedAccount.connectorType,
          response.headers.map,
        );
        if (useAmazonQEventStream) {
          final responseData = response.data;
          final responseStream = responseData is ResponseBody
              ? responseData.stream
              : responseData is Stream<List<int>>
                  ? responseData
                  : null;
          if (responseStream == null) {
            throw const LlmConnectorHttpException();
          }
          if (stream) {
            final completed = Completer<LlmConnectorObservation>();
            final converted = AmazonQConnector.toOpenAiSse(
              responseStream,
              modelId: modelId,
            );
            final observed = _observeResponseStream(
              storedAccount.connectorType,
              converted,
              headerObservation,
              completed,
            );
            return LlmConnectorResponse(
              statusCode: status,
              headers: response.headers.map,
              body: observed,
              observation: headerObservation,
              completedObservation: completed.future,
            );
          }
          final completion = await AmazonQConnector.toOpenAiCompletion(
            responseStream,
            modelId: modelId,
          );
          final bodyObservation = parseLlmConnectorObservation(
            storedAccount.connectorType,
            completion,
          );
          return LlmConnectorResponse(
            statusCode: status,
            headers: response.headers.map,
            body: completion,
            observation: mergeLlmConnectorObservations(
              headerObservation,
              bodyObservation,
            ),
          );
        }
        if (storedAccount.connectorType == 'oneminai') {
          final responseData = response.data;
          final responseStream = responseData is ResponseBody
              ? responseData.stream
              : responseData is Stream<List<int>>
                  ? responseData
                  : null;
          if (stream) {
            if (responseStream == null) {
              throw const LlmConnectorHttpException();
            }
            final completed = Completer<LlmConnectorObservation>();
            final converted = OneMinAiProtocol.translateSse(
              responseStream,
              modelId: modelId,
            );
            final observed = _observeResponseStream(
              storedAccount.connectorType,
              converted,
              headerObservation,
              completed,
            );
            return LlmConnectorResponse(
              statusCode: status,
              headers: response.headers.map,
              body: observed,
              observation: headerObservation,
              completedObservation: completed.future,
            );
          }
          final rawResponse = responseStream == null
              ? responseData
              : await _readResponseStream(responseStream);
          final normalized = OneMinAiProtocol.toChatCompletion(
            _decodeResponseBody(rawResponse),
            modelId: modelId,
          );
          final bodyObservation = parseLlmConnectorObservation(
            storedAccount.connectorType,
            normalized,
          );
          return LlmConnectorResponse(
            statusCode: status,
            headers: response.headers.map,
            body: normalized,
            observation: mergeLlmConnectorObservations(
              headerObservation,
              bodyObservation,
            ),
          );
        }
        if (storedAccount.connectorType == 'devin' &&
            storedAccount.authType == 'oauth') {
          final responseData = response.data;
          final responseBytes = responseData is ResponseBody
              ? await _readResponseStream(responseData.stream)
              : responseData is Stream<List<int>>
                  ? await _readResponseStream(responseData)
                  : responseData;
          if (responseBytes is! Uint8List && responseBytes is! List<int>) {
            throw const LlmConnectorHttpException();
          }
          final decoded = DevinConnectRpc.decodeChatResponse(
            responseBytes as List<int>,
          );
          final bodyObservation = parseLlmConnectorObservation(
            storedAccount.connectorType,
            decoded,
          );
          final observation = mergeLlmConnectorObservations(
            headerObservation,
            bodyObservation,
          );
          if (!stream) {
            return LlmConnectorResponse(
              statusCode: status,
              headers: response.headers.map,
              body: decoded,
              observation: observation,
            );
          }
          final choice = (decoded['choices'] as List).first as Map;
          final message = choice['message'] as Map;
          final messageToolCalls = message['tool_calls'];
          final toolCalls = messageToolCalls is Iterable
              ? messageToolCalls.indexed.map((entry) {
                  final item = entry.$2 as Map;
                  final fn = item['function'] as Map;
                  return {
                    'index': entry.$1,
                    'id': item['id'],
                    'type': 'function',
                    'function': {
                      'name': fn['name'],
                      'arguments': fn['arguments'],
                    },
                  };
                }).toList(growable: false)
              : null;
          final chunk = {
            'id': decoded['id'],
            'object': 'chat.completion.chunk',
            'created': decoded['created'],
            'model': decoded['model'],
            'choices': [
              {
                'index': 0,
                'delta': {
                  'content': message['content'],
                  ...?(toolCalls == null ? null : {'tool_calls': toolCalls}),
                },
                'finish_reason': choice['finish_reason'],
              },
            ],
          };
          final encoded = utf8.encode(
            'data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n',
          );
          return LlmConnectorResponse(
            statusCode: status,
            headers: response.headers.map,
            body: Stream<List<int>>.value(encoded),
            observation: observation,
          );
        }
        if (useConverse) {
          final responseData = response.data;
          final responseStream = responseData is ResponseBody
              ? responseData.stream
              : responseData is Stream<List<int>>
                  ? responseData
                  : null;
          if (useBedrockEventStream) {
            if (responseStream == null) {
              throw const LlmConnectorHttpException();
            }
            final converted = AwsBedrockEventStreamAdapter.toOpenAiSse(
              responseStream,
            );
            final completed = Completer<LlmConnectorObservation>();
            final chunks = _observeResponseStream(
              storedAccount.connectorType,
              converted,
              headerObservation,
              completed,
            );
            return LlmConnectorResponse(
              statusCode: status,
              headers: response.headers.map,
              body: chunks,
              observation: headerObservation,
              completedObservation: completed.future,
            );
          }
          final raw = _decodeResponseBody(
            responseStream == null
                ? responseData
                : await _readResponseStream(responseStream),
          );
          final chatResponse = AwsBedrockConverseAdapter.fromConverse(raw);
          final bodyObservation = parseLlmConnectorObservation(
            storedAccount.connectorType,
            chatResponse,
          );
          final observation = mergeLlmConnectorObservations(
            headerObservation,
            bodyObservation,
          );
          return LlmConnectorResponse(
            statusCode: status,
            headers: response.headers.map,
            body: stream
                ? Stream<List<int>>.value(
                    _encodeOpenAiChatCompletionStream(chatResponse),
                  )
                : chatResponse,
            observation: observation,
          );
        }
        if (storedAccount.connectorType == 'gitlab-duo') {
          final responseData = response.data;
          final rawResponse = responseData is ResponseBody
              ? await _readResponseStream(responseData.stream)
              : responseData is Stream<List<int>>
                  ? await _readResponseStream(responseData)
                  : responseData;
          final normalized = _normalizeGitLabDuoResponse(
            _decodeResponseBody(rawResponse),
            modelId,
          );
          final bodyObservation = parseLlmConnectorObservation(
            storedAccount.connectorType,
            normalized,
          );
          return LlmConnectorResponse(
            statusCode: status,
            headers: response.headers.map,
            body: stream
                ? Stream<List<int>>.value(
                    _encodeOpenAiChatCompletionStream(normalized),
                  )
                : normalized,
            observation: mergeLlmConnectorObservations(
              headerObservation,
              bodyObservation,
            ),
          );
        }
        if (stream &&
            storedAccount.connectorType == 'vertex-partner' &&
            modelId.toLowerCase().startsWith('claude-')) {
          final responseData = response.data;
          final rawResponse = responseData is ResponseBody
              ? await _readResponseStream(responseData.stream)
              : responseData is Stream<List<int>>
                  ? await _readResponseStream(responseData)
                  : responseData;
          final decoded = _decodeResponseBody(rawResponse);
          final sse = _vertexClaudeResponseSse(decoded);
          final completed = Completer<LlmConnectorObservation>();
          final chunks = _observeResponseStream(
            storedAccount.connectorType,
            Stream<List<int>>.value(Uint8List.fromList(utf8.encode(sse))),
            headerObservation,
            completed,
          );
          return LlmConnectorResponse(
            statusCode: status,
            headers: response.headers.map,
            body: chunks,
            observation: headerObservation,
            completedObservation: completed.future,
          );
        }
        if (stream) {
          final responseBody = response.data;
          final source = responseBody is ResponseBody
              ? responseBody.stream
              : responseBody as Stream<List<int>>;
          final completed = Completer<LlmConnectorObservation>();
          final normalizedSource = qwenWorkTypes.contains(storedAccount.connectorType)
              ? qwenWorkEvents(source)
              : storedAccount.connectorType == 'zed-hosted'
              ? zedHostedCompletionEvents(source)
              : source;
          final chunks = _observeResponseStream(
            storedAccount.connectorType,
            normalizedSource,
            headerObservation,
            completed,
            requireResponsesCompletion:
                const {'codex', 'codex-device'}.contains(storedAccount.connectorType) &&
                    storedAccount.authType == 'oauth',
          );
          return LlmConnectorResponse(
            statusCode: status,
            headers: response.headers.map,
            body: chunks,
            observation: headerObservation,
            completedObservation: completed.future,
          );
        }
        final responseData = response.data;
        final rawResponse = qwenWorkTypes.contains(storedAccount.connectorType) && responseData is ResponseBody
            ? await _readResponseStream(qwenWorkEvents(responseData.stream))
            : responseData is ResponseBody
            ? await _readResponseStream(responseData.stream)
            : responseData is Stream<List<int>>
                ? await _readResponseStream(responseData)
                : responseData;
        final isSseResponse = response.headers
                .value('content-type')
                ?.toLowerCase()
                .contains('text/event-stream') ??
            false;
        if (const {'codex', 'codex-device'}.contains(storedAccount.connectorType) &&
            storedAccount.authType == 'oauth' &&
            !isSseResponse) {
          throw const LlmConnectorHttpException();
        }
        final decoded = qwenWorkTypes.contains(storedAccount.connectorType)
            ? _bufferOpenAiChatSse(rawResponse)
            : !stream &&
                const {'codex', 'codex-device'}.contains(storedAccount.connectorType) &&
                storedAccount.authType == 'oauth' &&
                isSseResponse
            ? _bufferOpenAiResponsesSse(rawResponse, requireCompleted: true)
            : !stream &&
                    storedAccount.connectorType == 'ghe-copilot' &&
                    isSseResponse
                ? nativeFormat == 'anthropic'
                    ? _bufferAnthropicMessagesSse(rawResponse)
                    : nativeFormat == 'responses' ||
                            (nativeFormat == null &&
                                modelId.toLowerCase().contains('codex'))
                        ? _bufferOpenAiResponsesSse(rawResponse)
                        : _bufferOpenAiChatSse(rawResponse)
                : !stream &&
                        const {
                          'codebuddy-cn',
                          'codebuddy-intl',
                          'workbuddy',
                          'cline',
                          'clinepass',
                        }.contains(storedAccount.connectorType) &&
                        isSseResponse
                    ? _bufferOpenAiChatSse(rawResponse)
                    : _decodeResponseBody(rawResponse);
        final bodyObservation = decoded is Uint8List || decoded is List<int>
            ? mergeLlmConnectorObservations(
                parseLlmConnectorObservation(
                  storedAccount.connectorType,
                  decoded,
                ),
                parseLlmConnectorSseObservation(
                  storedAccount.connectorType,
                  decoded as List<int>,
                ),
              )
            : parseLlmConnectorObservation(
                storedAccount.connectorType,
                decoded,
              );
        return LlmConnectorResponse(
          statusCode: status,
          headers: response.headers.map,
          body: decoded,
          observation: mergeLlmConnectorObservations(
            headerObservation,
            bodyObservation,
          ),
        );
      } on LlmConnectorHttpException {
        rethrow;
      } on LlmConnectorRequestCancelled {
        rethrow;
      } on DioException catch (error) {
        if (error.response != null) markRequestSent();
        await waitForRequestSentMarker();
        if (CancelToken.isCancel(error)) {
          throw const LlmConnectorRequestCancelled();
        }
        if (_isConnectionFailure(error)) {
          throw const LlmConnectorHttpException(code: 'connection_error');
        }
        throw const LlmConnectorHttpException();
      } catch (_) {
        await waitForRequestSentMarker();
        throw const LlmConnectorHttpException();
      }
    }
  }

  static Stream<List<int>> _cursorSse(
    Stream<CursorAgentDelta> source,
    String modelId,
    Completer<LlmConnectorObservation> completed,
  ) async* {
    final id =
        'cursor-${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}';
    Map<String, int>? usage;
    final composerReply = CursorComposerReplyDecoder();
    final isComposer = _isCursorComposerModel(modelId);
    try {
      await for (final delta in source) {
        usage = delta.usage ?? usage;
        final composerText = isComposer && delta.reasoning != null
            ? composerReply.add(delta.reasoning!)
            : null;
        if (composerText != null && composerText.isNotEmpty) {
          yield CursorConnectFrameDecoder.encodeSseChunk(
            id: id,
            model: modelId,
            text: composerText,
          );
        }
        if (delta.text != null || (!isComposer && delta.reasoning != null)) {
          yield CursorConnectFrameDecoder.encodeSseChunk(
            id: id,
            model: modelId,
            text: delta.text,
            reasoning: isComposer ? null : delta.reasoning,
          );
        }
      }
      if (isComposer) {
        final finalText = composerReply.finish();
        if (finalText.isNotEmpty) {
          yield CursorConnectFrameDecoder.encodeSseChunk(
            id: id,
            model: modelId,
            text: finalText,
          );
        }
      }
      yield CursorConnectFrameDecoder.encodeSseChunk(
        id: id,
        model: modelId,
        usage: usage,
        done: true,
      );
      yield Uint8List.fromList(utf8.encode('data: [DONE]\n\n'));
      if (!completed.isCompleted) {
        completed.complete(LlmConnectorObservation());
      }
    } on CursorConnectRpcException catch (error) {
      if (!completed.isCompleted) {
        completed.complete(LlmConnectorObservation());
      }
      if (error.code.startsWith('unsupported_')) {
        yield CursorConnectFrameDecoder.encodeSseErrorChunk(
          'unsupported_capability',
        );
        return;
      }
      rethrow;
    } catch (_) {
      if (!completed.isCompleted) {
        completed.complete(LlmConnectorObservation());
      }
      rethrow;
    }
  }

  static bool _isCursorComposerModel(String modelId) => RegExp(
        r'^composer(?:-|$)',
        caseSensitive: false,
      ).hasMatch(modelId.split('/').last);

  static bool _canRefresh(LlmAccount account) {
    final connector = LlmConnectorRegistry.find(account.connectorType);
    return connector?.canRefreshCredentials == true &&
        ((account.authType == 'oauth' &&
                (account.connectorType != 'vertex' ||
                    LlmOAuthProviderPolicy.forProvider(
                      account.connectorType,
                    ).supported)) ||
            ({'vertex', 'vertex-partner'}.contains(account.connectorType) &&
                account.authType == 'service_account'));
  }

  static bool _isConnectionFailure(DioException error) =>
      error.type == DioExceptionType.connectionTimeout ||
      error.type == DioExceptionType.sendTimeout ||
      error.type == DioExceptionType.receiveTimeout ||
      error.type == DioExceptionType.connectionError;

  static CancelToken _requestCancelToken(CancelToken? parent) {
    final requestToken = CancelToken();
    if (parent == null) return requestToken;
    if (parent.isCancelled) {
      requestToken.cancel(parent.cancelError);
      return requestToken;
    }
    final requestTokenReference = WeakReference(requestToken);
    parent.whenCancel.then((error) {
      requestTokenReference.target?.cancel(error);
    });
    return requestToken;
  }

  static Stream<List<int>> _observeResponseStream(
    String connectorType,
    Stream<List<int>> source,
    LlmConnectorObservation initialObservation,
    Completer<LlmConnectorObservation> completed, {
    bool requireResponsesCompletion = false,
  }) async* {
    var observation = initialObservation;
    var sawCompleted = false;
    var sawFailure = false;
    var partialLine = '';
    final dataLines = <String>[];
    var dataLinesLength = 0;
    var discardingOversizedFrame = false;
    const maxSseFrameCharacters = 1048576;
    final usageAccumulator = LlmConnectorSseObservationAccumulator(
      connectorType,
    );

    void discardCurrentFrame() {
      partialLine = '';
      dataLines.clear();
      dataLinesLength = 0;
      discardingOversizedFrame = true;
    }

    void addDataLine(String data) {
      if (discardingOversizedFrame) return;
      // Count one delimiter per data line as well, bounding empty-line floods.
      if (dataLinesLength + data.length + 1 > maxSseFrameCharacters) {
        discardCurrentFrame();
        return;
      }
      dataLines.add(data);
      dataLinesLength += data.length + 1;
    }

    void observeFrame() {
      if (discardingOversizedFrame) {
        dataLines.clear();
        dataLinesLength = 0;
        discardingOversizedFrame = false;
        return;
      }
      if (dataLines.isEmpty) return;
      final data = dataLines.join('\n').trim();
      dataLines.clear();
      dataLinesLength = 0;
      if (data.isEmpty) return;
      if (data == '[DONE]') {
        // Downstream consumers may stop immediately at this sentinel, which
        // cancels the upstream stream before its end-of-stream check runs.
        if (requireResponsesCompletion && (!sawCompleted || sawFailure)) {
          throw const LlmConnectorHttpException();
        }
        return;
      }
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) {
          if (requireResponsesCompletion) {
            final type = decoded['type'];
            if (type == 'response.completed') {
              final response = decoded['response'];
              if (response is Map && response['status'] == 'completed') {
                sawCompleted = true;
              } else {
                sawFailure = true;
              }
            }
            if (type == 'response.failed' ||
                type == 'response.incomplete' ||
                type == 'error') {
              sawFailure = true;
            }
          }
          observation = mergeLlmConnectorObservations(
            observation,
            usageAccumulator.observe(decoded),
          );
        }
      } catch (_) {
        // Non-JSON event data is not an observation.
      }
    }

    void processLine(String line) {
      if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
      if (line.isEmpty) {
        observeFrame();
      } else if (line.startsWith('data:')) {
        var data = line.substring(5);
        if (data.startsWith(' ')) data = data.substring(1);
        addDataLine(data);
      }
    }

    void acceptText(String text) {
      var start = 0;
      while (start < text.length) {
        final newline = text.indexOf('\n', start);
        if (newline < 0) {
          final remainingLength = text.length - start;
          if (partialLine.length + remainingLength > maxSseFrameCharacters) {
            discardCurrentFrame();
          } else {
            partialLine += text.substring(start);
          }
          return;
        }

        final lineLength = newline - start;
        if (partialLine.length + lineLength > maxSseFrameCharacters) {
          discardCurrentFrame();
        } else {
          final line = '$partialLine${text.substring(start, newline)}';
          partialLine = '';
          processLine(line);
        }
        start = newline + 1;
      }
    }

    try {
      await for (final chunk in source) {
        acceptText(utf8.decode(chunk, allowMalformed: true));
        yield chunk;
      }
      if (partialLine.isNotEmpty) {
        processLine(partialLine);
        partialLine = '';
      }
      observeFrame();
      if (requireResponsesCompletion && (!sawCompleted || sawFailure)) {
        throw const LlmConnectorHttpException();
      }
    } on LlmConnectorRequestCancelled {
      rethrow;
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        throw const LlmConnectorRequestCancelled();
      }
      if (_isConnectionFailure(error)) {
        throw const LlmConnectorHttpException(code: 'connection_error');
      }
      throw const LlmConnectorHttpException();
    } catch (_) {
      throw const LlmConnectorHttpException();
    } finally {
      if (!completed.isCompleted) completed.complete(observation);
    }
  }

  static bool _needsInitialCredentialRefresh(
    LlmAccount account,
    String? credential,
  ) {
    if (!_canRefresh(account) || credential == null) return false;
    Map? bundle;
    try {
      final decoded = jsonDecode(credential);
      if (decoded is Map) bundle = decoded;
    } catch (_) {
      return false;
    }
    if (bundle == null) return false;
    if (account.connectorType == 'muse-code') {
      final dcaToken = bundle['dca_token'] ?? bundle['dcaToken'];
      final accessToken = bundle['access_token'] ?? bundle['accessToken'];
      final apiKey = bundle['api_key'] ?? bundle['apiKey'];
      return (dcaToken is String && dcaToken.trim().isNotEmpty ||
              accessToken is String && accessToken.trim().startsWith('dca:')) &&
          (apiKey is! String || apiKey.trim().isEmpty);
    }
    if ({'vertex', 'vertex-partner'}.contains(account.connectorType) &&
        account.authType == 'service_account') {
      final token = bundle['access_token'] ?? bundle['accessToken'];
      if (token is! String || token.trim().isEmpty) return true;
    }
    if (account.authType == 'oauth' && account.connectorType != 'muse-code') {
      final token = bundle['access_token'] ?? bundle['accessToken'];
      if (token is! String || token.trim().isEmpty) return true;
    }
    final expiryValue = bundle['expires_at'] ?? bundle['expired'];
    DateTime? expiry;
    if (expiryValue is String) expiry = DateTime.tryParse(expiryValue);
    if (expiryValue is num) {
      expiry = DateTime.fromMillisecondsSinceEpoch(
        expiryValue.toInt() * 1000,
        isUtc: true,
      );
    }
    return expiry != null &&
        !expiry.isAfter(
          DateTime.now().toUtc().add(const Duration(seconds: 30)),
        );
  }

  static Object? _decodeResponseBody(Object? data) {
    if (data == null) return null;
    if (data is Map) return data;
    if (data is Uint8List || data is List<int>) {
      final bytes =
          data is Uint8List ? data : Uint8List.fromList(data as List<int>);
      try {
        return jsonDecode(utf8.decode(bytes));
      } catch (_) {
        return bytes;
      }
    }
    if (data is String) {
      try {
        return jsonDecode(data);
      } catch (_) {
        return data;
      }
    }
    if (data is List) return data;
    return data;
  }

  static Map<String, dynamic> _bufferOpenAiChatSse(Object? data) {
    final bytes = data is Uint8List
        ? data
        : data is List<int>
            ? Uint8List.fromList(data)
            : null;
    if (bytes == null) throw const LlmConnectorHttpException();
    final text = utf8.decode(bytes, allowMalformed: true);
    final content = StringBuffer();
    final reasoning = StringBuffer();
    final calls = <int, Map<String, dynamic>>{};
    String? id;
    String? model;
    String? finishReason;
    Map<String, dynamic>? usage;
    for (final line in const LineSplitter().convert(text)) {
      if (!line.startsWith('data:')) continue;
      final dataLine = line.substring(5).trim();
      if (dataLine.isEmpty || dataLine == '[DONE]') continue;
      Object? parsed;
      try {
        parsed = jsonDecode(dataLine);
      } catch (_) {
        continue;
      }
      if (parsed is! Map) continue;
      final chunk = Map<String, dynamic>.from(parsed);
      if (chunk['error'] != null) throw const LlmConnectorHttpException();
      id ??= chunk['id'] is String ? chunk['id'] as String : null;
      model ??= chunk['model'] is String ? chunk['model'] as String : null;
      if (chunk['usage'] is Map) {
        usage = Map<String, dynamic>.from(chunk['usage'] as Map);
      }
      final choices = chunk['choices'];
      if (choices is! List || choices.isEmpty || choices.first is! Map) {
        continue;
      }
      final choice = Map<String, dynamic>.from(choices.first as Map);
      final delta = choice['delta'];
      if (delta is Map) {
        final text = delta['content'];
        if (text is String) content.write(text);
        final thought = delta['reasoning_content'] ?? delta['reasoning'];
        if (thought is String) reasoning.write(thought);
        final toolCalls = delta['tool_calls'];
        if (toolCalls is List) {
          for (final rawCall in toolCalls) {
            if (rawCall is! Map) continue;
            final call = Map<String, dynamic>.from(rawCall);
            final index = call['index'] is int ? call['index'] as int : 0;
            final saved = calls.putIfAbsent(
              index,
              () => {
                'id': '',
                'type': 'function',
                'function': {'name': '', 'arguments': ''},
              },
            );
            if (call['id'] is String) saved['id'] = call['id'];
            final function = call['function'];
            if (function is Map) {
              final mergedFunction = saved['function'] as Map<String, dynamic>;
              if (function['name'] is String) {
                mergedFunction['name'] =
                    '${mergedFunction['name']}${function['name']}';
              }
              if (function['arguments'] is String) {
                mergedFunction['arguments'] =
                    '${mergedFunction['arguments']}${function['arguments']}';
              }
            }
          }
        }
      }
      if (choice['finish_reason'] is String) {
        finishReason = choice['finish_reason'] as String;
      }
    }
    final usageField = usage == null ? null : <String, dynamic>{'usage': usage};
    return {
      'id': id ?? 'buffered-chat-completion',
      'object': 'chat.completion',
      'model': model ?? '',
      ...?usageField,
      'choices': [
        {
          'index': 0,
          'message': {
            'role': 'assistant',
            'content': content.toString(),
            if (reasoning.isNotEmpty) 'reasoning_content': reasoning.toString(),
            if (calls.isNotEmpty)
              'tool_calls': [
                for (final i in calls.keys.toList()..sort()) calls[i],
              ],
          },
          'finish_reason': finishReason ?? 'stop',
        },
      ],
    };
  }

  static Map<String, dynamic> _bufferAnthropicMessagesSse(Object? data) {
    final bytes = data is Uint8List
        ? data
        : data is List<int>
            ? Uint8List.fromList(data)
            : null;
    if (bytes == null) throw const LlmConnectorHttpException();
    final text = utf8.decode(bytes, allowMalformed: true);
    final blocks = <int, Map<String, dynamic>>{};
    String? id;
    String? model;
    String? stopReason;
    String? stopSequence;
    var inputTokens = 0;
    var outputTokens = 0;
    for (final line in const LineSplitter().convert(text)) {
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;
      Object? decoded;
      try {
        decoded = jsonDecode(payload);
      } catch (_) {
        continue;
      }
      if (decoded is! Map) continue;
      final event = Map<String, dynamic>.from(decoded);
      switch (event['type']) {
        case 'error':
          throw const LlmConnectorHttpException();
        case 'message_start':
          final message = event['message'];
          if (message is Map) {
            id = message['id'] as String?;
            model = message['model'] as String?;
            final usage = message['usage'];
            if (usage is Map) {
              inputTokens = (usage['input_tokens'] as num?)?.toInt() ?? 0;
              outputTokens = (usage['output_tokens'] as num?)?.toInt() ?? 0;
            }
          }
          break;
        case 'content_block_start':
          final index = (event['index'] as num?)?.toInt();
          final block = event['content_block'];
          if (index != null && block is Map) {
            blocks[index] = Map<String, dynamic>.from(block);
          }
          break;
        case 'content_block_delta':
          final index = (event['index'] as num?)?.toInt();
          final block = index == null ? null : blocks[index];
          final delta = event['delta'];
          if (block == null || delta is! Map) continue;
          if (delta['type'] == 'text_delta' && delta['text'] is String) {
            block['text'] = '${block['text'] ?? ''}${delta['text']}';
          } else if (delta['type'] == 'thinking_delta' &&
              delta['thinking'] is String) {
            block['thinking'] =
                '${block['thinking'] ?? ''}${delta['thinking']}';
          } else if (delta['type'] == 'signature_delta' &&
              delta['signature'] is String) {
            block['signature'] =
                '${block['signature'] ?? ''}${delta['signature']}';
          } else if (delta['type'] == 'input_json_delta' &&
              delta['partial_json'] is String) {
            block['input'] = '${block['input'] ?? ''}${delta['partial_json']}';
          }
          break;
        case 'message_delta':
          final delta = event['delta'];
          if (delta is Map) {
            stopReason = delta['stop_reason'] as String?;
            stopSequence = delta['stop_sequence'] as String?;
          }
          final usage = event['usage'];
          if (usage is Map) {
            inputTokens =
                (usage['input_tokens'] as num?)?.toInt() ?? inputTokens;
            outputTokens =
                (usage['output_tokens'] as num?)?.toInt() ?? outputTokens;
          }
          break;
      }
    }
    if (blocks.isEmpty) throw const LlmConnectorHttpException();
    final content = <Map<String, dynamic>>[];
    for (final index in blocks.keys.toList()..sort()) {
      final block = Map<String, dynamic>.from(blocks[index]!);
      if (block['type'] == 'tool_use' && block['input'] is String) {
        try {
          final input = jsonDecode(block['input'] as String);
          block['input'] = input is Map ? Map<String, dynamic>.from(input) : {};
        } catch (_) {
          throw const LlmConnectorHttpException();
        }
      }
      content.add(block);
    }
    return {
      'id': id ?? 'msg_${DateTime.now().millisecondsSinceEpoch}',
      'type': 'message',
      'role': 'assistant',
      'model': model,
      'content': content,
      'stop_reason': stopReason,
      'stop_sequence': stopSequence,
      'usage': {'input_tokens': inputTokens, 'output_tokens': outputTokens},
    };
  }

  static Map<String, dynamic> _bufferOpenAiResponsesSse(
    Object? data, {
    bool requireCompleted = false,
  }) {
    final bytes = data is Uint8List
        ? data
        : data is List<int>
            ? Uint8List.fromList(data)
            : null;
    if (bytes == null) throw const LlmConnectorHttpException();
    final text = utf8.decode(bytes, allowMalformed: true);
    for (final line in const LineSplitter().convert(text)) {
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;
      Object? decoded;
      try {
        decoded = jsonDecode(payload);
      } catch (_) {
        continue;
      }
      if (decoded is! Map) continue;
      final event = Map<String, dynamic>.from(decoded);
      if (event['type'] == 'response.failed' || event['error'] != null) {
        throw const LlmConnectorHttpException();
      }
      if (event['type'] == 'response.completed' ||
          (!requireCompleted && event['type'] == 'response.done')) {
        final response = event['response'];
        if (response is Map &&
            (!requireCompleted || response['status'] == 'completed')) {
          return Map<String, dynamic>.from(response);
        }
      }
      if (!requireCompleted &&
          event['object'] == 'response' &&
          event['status'] == 'completed') {
        return event;
      }
    }
    throw const LlmConnectorHttpException();
  }

  static Future<Uint8List> _readResponseStream(Stream<List<int>> stream) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  static String _vertexClaudeResponseSse(Object? value) {
    if (value is! Map) throw const LlmConnectorHttpException();
    final response = Map<String, dynamic>.from(value);
    final message = <String, dynamic>{
      'id': response['id'] ?? 'msg_vertex',
      'type': 'message',
      'role': 'assistant',
      'model': response['model'] ?? '',
      'content': <Object>[],
      'stop_reason': null,
      'stop_sequence': null,
      'usage': response['usage'] is Map ? response['usage'] : const {},
    };
    final events = <Map<String, dynamic>>[
      {'type': 'message_start', 'message': message},
    ];
    final content = response['content'];
    if (content is List) {
      for (var index = 0; index < content.length; index++) {
        final block = content[index];
        if (block is! Map) continue;
        switch (block['type']) {
          case 'text':
            final text = block['text'];
            if (text is! String) continue;
            events
              ..add({
                'type': 'content_block_start',
                'index': index,
                'content_block': {'type': 'text', 'text': ''},
              })
              ..add({
                'type': 'content_block_delta',
                'index': index,
                'delta': {'type': 'text_delta', 'text': text},
              })
              ..add({'type': 'content_block_stop', 'index': index});
          case 'thinking':
            final thinking = block['thinking'];
            if (thinking is! String) continue;
            events
              ..add({
                'type': 'content_block_start',
                'index': index,
                'content_block': {'type': 'thinking', 'thinking': ''},
              })
              ..add({
                'type': 'content_block_delta',
                'index': index,
                'delta': {'type': 'thinking_delta', 'thinking': thinking},
              })
              ..add({'type': 'content_block_stop', 'index': index});
          case 'tool_use':
            final id = block['id'];
            final name = block['name'];
            if (id is! String || name is! String) continue;
            final input = block['input'];
            events
              ..add({
                'type': 'content_block_start',
                'index': index,
                'content_block': {
                  'type': 'tool_use',
                  'id': id,
                  'name': name,
                  'input': <String, dynamic>{},
                },
              })
              ..add({
                'type': 'content_block_delta',
                'index': index,
                'delta': {
                  'type': 'input_json_delta',
                  'partial_json': jsonEncode(input ?? const {}),
                },
              })
              ..add({'type': 'content_block_stop', 'index': index});
        }
      }
    }
    events
      ..add({
        'type': 'message_delta',
        'delta': {
          'stop_reason': response['stop_reason'] ?? 'end_turn',
          'stop_sequence': response['stop_sequence'],
        },
        'usage': response['usage'] is Map
            ? {'output_tokens': (response['usage'] as Map)['output_tokens']}
            : const {},
      })
      ..add({'type': 'message_stop'});
    return events
        .map((event) =>
            'event: ${event['type']}\ndata: ${jsonEncode(event)}\n\n')
        .join();
  }

  static const _classificationHeaderNames = {
    'retry-after',
    'x-ratelimit-reset',
    'x-rate-limit-reset',
    'x-quota-reset',
    'x-reset-at',
  };

  static Future<LlmConnectorHttpException> _failureFromResponse(
    int statusCode,
    Map<String, List<String>> headers,
    Object? body, {
    bool discardBody = false,
    void Function()? onErrorBodyLimitReached,
  }) async {
    final safeHeaders = <String, String>{};
    for (final entry in headers.entries) {
      final name = entry.key.toLowerCase();
      if (!_classificationHeaderNames.contains(name) || entry.value.isEmpty) {
        continue;
      }
      final value = entry.value.first.trim();
      if (value.isEmpty ||
          value.length > 256 ||
          value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
        continue;
      }
      safeHeaders[name] = value;
    }

    Object? decodedBody;
    try {
      if (discardBody) {
        onErrorBodyLimitReached?.call();
      } else {
        decodedBody = await _readFailureBody(body);
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        throw const LlmConnectorRequestCancelled();
      }
      // Status and allowlisted headers still classify the request if the
      // upstream error body is malformed or its stream fails while draining.
    } catch (_) {
      // Status and allowlisted headers still classify the request if the
      // upstream error body is malformed or its stream fails while draining.
    }

    return LlmConnectorHttpException(
      statusCode: statusCode,
      code: _errorCode(decodedBody),
      headers: Map.unmodifiable(safeHeaders),
    );
  }

  static Future<Object?> _readFailureBody(Object? body) async {
    if (body is ResponseBody) {
      return _decodeResponseBody(await _readBoundedFailureStream(body.stream));
    }
    if (body is Stream<List<int>>) {
      return _decodeResponseBody(await _readBoundedFailureStream(body));
    }
    return _decodeResponseBody(body);
  }

  static Future<Uint8List> _readBoundedFailureStream(
    Stream<List<int>> stream,
  ) async {
    const maxErrorBodyBytes = 32768;
    final bytes = BytesBuilder(copy: false);
    var retained = 0;
    final iterator = StreamIterator<List<int>>(stream);
    try {
      while (await iterator.moveNext()) {
        final chunk = iterator.current;
        final available = maxErrorBodyBytes - retained;
        if (available <= 0) break;
        final take = chunk.length < available ? chunk.length : available;
        bytes.add(take == chunk.length ? chunk : chunk.sublist(0, take));
        retained += take;
        if (retained >= maxErrorBodyBytes) {
          break;
        }
      }
    } finally {
      // Wait for cancellation to reach the adapter before releasing the
      // routed request and its concurrency reservation.
      await iterator.cancel();
    }
    return bytes.takeBytes();
  }

  static String? _errorCode(Object? body) {
    if (body is! Map) return null;
    final error = body['error'];
    final candidates = [
      if (error is Map) error['code'],
      if (error is Map) error['type'],
      body['code'],
      body['type'],
    ];
    final codePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$');
    for (final candidate in candidates) {
      if (candidate is! String) continue;
      final code = candidate.trim();
      if (codePattern.hasMatch(code)) return code;
    }
    return null;
  }
}

/// Safe failure that never forwards the upstream error body or transport
/// exception, either of which may include private prompt or credential data.
Map<String, dynamic> _normalizeGitLabDuoResponse(
  Object? value,
  String requestedModel,
) {
  if (value is! Map) throw const LlmConnectorHttpException();
  final payload = Map<String, dynamic>.from(value);
  final choices = payload['choices'];
  final firstChoice =
      choices is List && choices.isNotEmpty && choices.first is Map
          ? Map<String, dynamic>.from(choices.first as Map)
          : const <String, dynamic>{};
  final rawMessage = firstChoice['message'];
  final message =
      rawMessage is Map ? Map<String, dynamic>.from(rawMessage) : null;
  final content = firstChoice['text'] is String
      ? firstChoice['text'] as String
      : message?['content'] is String
          ? message!['content'] as String
          : payload['content'] is String
              ? payload['content'] as String
              : null;
  if (content == null) throw const LlmConnectorHttpException();
  final model = payload['model'];
  final modelName = model is String
      ? model
      : model is Map
          ? model['name'] is String
              ? model['name'] as String
              : model['id'] is String
                  ? model['id'] as String
                  : requestedModel
          : requestedModel;
  final created = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return {
    'id': 'chatcmpl-gitlab-$created',
    'object': 'chat.completion',
    'created': created,
    'model': modelName,
    'choices': [
      {
        'index': 0,
        'message': {'role': 'assistant', 'content': content},
        'finish_reason': 'stop',
      },
    ],
  };
}

Uint8List _encodeOpenAiChatCompletionStream(Map<String, dynamic> completion) {
  final choice = (completion['choices'] as List).first as Map;
  final message = choice['message'] as Map;
  final chunk = {
    'id': completion['id'],
    'object': 'chat.completion.chunk',
    'created': completion['created'],
    'model': completion['model'],
    'choices': [
      {
        'index': 0,
        'delta': {'content': message['content']},
        'finish_reason': null,
      },
    ],
  };
  final finish = {
    'id': completion['id'],
    'object': 'chat.completion.chunk',
    'created': completion['created'],
    'model': completion['model'],
    'choices': [
      {'index': 0, 'delta': {}, 'finish_reason': 'stop'},
    ],
  };
  return Uint8List.fromList(
    utf8.encode(
      'data: ${jsonEncode(chunk)}\n\ndata: ${jsonEncode(finish)}\n\ndata: [DONE]\n\n',
    ),
  );
}

class LlmConnectorHttpException implements Exception {
  final int? statusCode;

  /// Stable classification hint; raw transport messages are never exposed.
  final String? code;

  /// Allowlisted classification headers; arbitrary upstream headers are never
  /// forwarded into routing state.
  final Map<String, String> headers;

  const LlmConnectorHttpException({
    this.statusCode,
    this.code,
    this.headers = const {},
  });

  @override
  String toString() => statusCode == null
      ? 'LLM connector request could not be completed.'
      : 'LLM connector request failed with status $statusCode.';
}
