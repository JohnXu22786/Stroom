import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../ai_gateway/ai_gateway_contracts.dart';
import '../../ai_gateway/ai_gateway_realtime_session.dart';
import '../../models/llm_account.dart';
import '../../services/llm_account_migration_service.dart';
import '../../services/llm_connector_service.dart';
import '../../services/freebuff_run.dart';
import '../../services/qwenwork.dart';
import '../../services/google_desktop_clients.dart';
import '../../services/personal_code_assist.dart';
import '../../services/personal_google_ultra.dart';
import '../../services/personal_claude.dart';
import '../../services/llm_provider_preset_catalog.dart';
import '../../services/devin_cli_acp_service.dart';
import '../../services/auggie_cli_service.dart';
import '../../services/codex_app_server_service.dart';
import '../../services/claude_cli_service.dart';
import '../../services/google_cli_service.dart';
import '../../services/zcode_cli_service.dart';
import '../../services/qoder_cli_service.dart';
import '../../services/llm_connector_http_client.dart';
import '../../services/llm_connector_model_catalog.dart';
import '../../services/llm_credential_store.dart';
import '../../services/llm_oauth_flow.dart';
import '../../services/llm_oauth_loopback.dart';
import '../../services/amazon_q_connector.dart';
import '../../services/amazon_q_device.dart';
import '../../services/llm_oauth_token_client.dart';
import '../../services/zed_hosted_connector.dart';
import '../../services/llm_routing_service.dart';

/// Reproduces M1's stable identity for a legacy account/model reference.
String stableLlmModelGroupId(String accountId, String localModelId) {
  final encodedAccountId = Uri.encodeComponent(accountId);
  final encodedLocalModelId = Uri.encodeComponent(localModelId);
  return 'stroom.model-group.${encodedAccountId.length}:$encodedAccountId'
      '${encodedLocalModelId.length}:$encodedLocalModelId';
}

String? stableLlmModelGroupLocalModelId(String groupId) {
  const prefix = 'stroom.model-group.';
  if (!groupId.startsWith(prefix)) return null;
  final accountLengthEnd = groupId.indexOf(':', prefix.length);
  if (accountLengthEnd < 0) return null;
  final accountLength = int.tryParse(
    groupId.substring(prefix.length, accountLengthEnd),
  );
  if (accountLength == null || accountLength < 1) return null;
  final accountStart = accountLengthEnd + 1;
  final accountEnd = accountStart + accountLength;
  if (accountEnd >= groupId.length) return null;
  final localLengthEnd = groupId.indexOf(':', accountEnd);
  if (localLengthEnd < 0) return null;
  final localLength = int.tryParse(
    groupId.substring(accountEnd, localLengthEnd),
  );
  if (localLength == null || localLength < 1) return null;
  final localStart = localLengthEnd + 1;
  final localEnd = localStart + localLength;
  if (localEnd != groupId.length) return null;
  try {
    return Uri.decodeComponent(groupId.substring(localStart, localEnd));
  } on FormatException {
    return null;
  }
}

/// Shared account/model-group boundary used by ChatAdapter and direct LLM
/// callers. UI code may use the same account service for configuration, while
/// routing stays in [LlmRoutingService].
class LlmChatRoutingRuntime implements AiGatewayFacade {
  static bool usesNativeCookieEvents(Object? endpoint) =>
      LlmConnectorHttpClient.nativeCookieEvents.contains(endpoint);
  static Future<LlmChatRoutingRuntime>? _sharedPlatformRuntime;

  // Only the process-wide gateway owns a listener. Catalog readers are short-lived.
  AppLifecycleListener? _websiteLifecycle;
  Timer? _websiteTimer;

  void _startWebsiteMaintenance() {
    if (_websiteLifecycle != null) return;
    final binding = WidgetsBinding.instance;
    bool active() => binding.lifecycleState == AppLifecycleState.resumed;
    void maintain() {
      if (active())
        unawaited(_accountService.maintainWebsiteSessions(active: active));
    }

    void update(AppLifecycleState state) {
      _websiteTimer?.cancel();
      if (state != AppLifecycleState.resumed) return;
      maintain();
      _websiteTimer =
          Timer.periodic(const Duration(minutes: 1), (_) => maintain());
    }

    _websiteLifecycle =
        AppLifecycleListener(binding: binding, onStateChange: update);
    if (active()) update(AppLifecycleState.resumed);
  }

  static AiGatewayProviderCatalog get defaultProviderCatalog =>
      _LlmGatewayProviderCatalog();

  final LlmAccountConnectorService _accountService;
  final Dio? _oauthDio;
  final AiGatewayOAuthAuthorization? _oauthAuthorizationOverride;
  @override
  final AiGatewayAccountManagement accountManagement;
  final DevinCliAcpService _devinCliAcp;
  final AuggieCliService _auggieCli;
  final CodexAppServerService _codexAppServer;
  final GoogleCliService _googleCli;
  final ClaudeCliService _claudeCli;
  final ZcodeCliService _zcodeCli;
  final QoderCliService _qoderCli;
  @override
  late final AiGatewayLocalCliAuthentication localCliAuthentication =
      _devinCliAcp;
  @override
  late final AiGatewayOAuthAuthorization oauthAuthorization =
      _oauthAuthorizationOverride ??
          _LlmGatewayOAuthAuthorization(
            _accountService,
            accountManagement as _LlmGatewayAccountManagement,
            dio: _oauthDio,
          );
  @override
  late final AiGatewayProviderCatalog providerCatalog = defaultProviderCatalog;
  @override
  late final AiGatewayModelDiscovery modelDiscovery = _LlmGatewayModelDiscovery(
    _accountService,
    _codexAppServer,
    _googleCli,
    _claudeCli,
    _zcodeCli,
  );
  final LlmRoutingService _routingService;
  final LlmConnectorHttpClient _connectorClient;
  @override
  late final AiGatewayExecutor executor = _LlmGatewayExecutor(
    _connectorClient,
    _devinCliAcp,
    _qoderCli,
    _auggieCli,
    _codexAppServer,
    _googleCli,
    _claudeCli,
    _zcodeCli,
  );

  LlmChatRoutingRuntime({
    required LlmAccountConnectorService accountService,
    required LlmRoutingService routingService,
    LlmConnectorHttpClient? connectorClient,
    Dio? oauthDio,
    AiGatewayOAuthAuthorization? oauthAuthorization,
    DevinCliAcpService? devinCliAcpService,
    QoderCliService? qoderCliService,
    AuggieCliService? auggieCliService,
    CodexAppServerService? codexAppServerService,
    GoogleCliService? googleCliService,
    ClaudeCliService? claudeCliService,
    ZcodeCliService? zcodeCliService,
  })  : _accountService = accountService,
        _oauthDio = oauthDio,
        _oauthAuthorizationOverride = oauthAuthorization,
        _devinCliAcp = devinCliAcpService ?? DevinCliAcpService(),
        _auggieCli = auggieCliService ?? AuggieCliService(),
        _codexAppServer = codexAppServerService ?? CodexAppServerService(),
        _googleCli = googleCliService ?? const GoogleCliService(),
        _claudeCli = claudeCliService ?? const ClaudeCliService(),
        _zcodeCli = zcodeCliService ?? ZcodeCliService(),
        _qoderCli = qoderCliService ??
            QoderCliService(readCredential: accountService.readCredential),
        accountManagement = _LlmGatewayAccountManagement(accountService),
        _routingService = routingService,
        _connectorClient = connectorClient ??
            LlmConnectorHttpClient(accountService: accountService);

  @override
  Future<AiGatewayRoutingSnapshot> loadRoutingState() async {
    final state = await LlmRoutingStateStore(
      preferences: _accountService.preferences,
    ).load();
    return AiGatewayRoutingSnapshot(
      events: state.events
          .map(
            (event) => AiGatewayUsageEvent(
              accountId: event.accountId,
              groupId: event.groupId,
              measurements: event.measurements
                  .map(
                    (measurement) => AiGatewayUsageMeasurement(
                      unit: measurement.unit,
                      value: measurement.value,
                    ),
                  )
                  .toList(growable: false),
            ),
          )
          .toList(growable: false),
    );
  }

  static Future<LlmChatRoutingRuntime> createPlatform() async {
    final preferences = _SharedPreferencesLlmAccountPreferences(
      await SharedPreferences.getInstance(),
    );
    const claudeClient = String.fromEnvironment(
        'STROOM_CLAUDE_PERSONAL_CLIENT_ID',
        defaultValue: LlmOAuthAuthorizationAttempt.claudeCodeClientId);
    final personalPlans =
        const String.fromEnvironment('STROOM_CLAUDE_PERSONAL_PLANS')
            .split(',')
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
    const agClient = String.fromEnvironment('STROOM_ANTIGRAVITY_CLIENT_ID');
    const agSecret = String.fromEnvironment('STROOM_ANTIGRAVITY_CLIENT_SECRET');
    const ultraClient = String.fromEnvironment('STROOM_GOOGLE_ULTRA_CLIENT_ID',
        defaultValue: GoogleDesktopClients.ultraId);
    const ultraSecret =
        String.fromEnvironment('STROOM_GOOGLE_ULTRA_CLIENT_SECRET');
    const ultraVersion = String.fromEnvironment(
        'STROOM_GOOGLE_ULTRA_CLIENT_VERSION',
        defaultValue: 'hermes-agent');
    const geminiClient =
        String.fromEnvironment('STROOM_GEMINI_PERSONAL_CLIENT_ID');
    final personalTiers =
        const String.fromEnvironment('STROOM_GEMINI_PERSONAL_TIERS')
            .split(',')
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
    PersonalCodeAssist geminiAdapter(String id) => PersonalCodeAssist(
          id,
          Dio(),
          personalTierIds: personalTiers,
          desktopClientSecret: id == geminiClient.trim() && id.isNotEmpty
              ? const String.fromEnvironment(
                  'STROOM_GEMINI_PERSONAL_CLIENT_SECRET')
              : '',
        );
    final accountService = LlmAccountConnectorService(
      personalFactories: {
        if (!kIsWeb)
          'claude': (id) =>
              PersonalClaude(id, Dio(), personalPlans: personalPlans),
        if (!kIsWeb) 'gemini': geminiAdapter,
      },
      personalAdapters: [
        if (!kIsWeb && agClient.trim().isNotEmpty && agSecret.trim().isNotEmpty)
          PersonalAntigravity(agClient.trim(), Dio(), agSecret.trim()),
        if (!kIsWeb && claudeClient.trim().isNotEmpty)
          PersonalClaude(claudeClient.trim(), Dio(),
              personalPlans: personalPlans),
        if (!kIsWeb && geminiClient.trim().isNotEmpty)
          geminiAdapter(geminiClient.trim()),
        if (!kIsWeb &&
            ultraClient.trim().isNotEmpty &&
            (ultraClient == GoogleDesktopClients.ultraId ||
                ultraSecret.trim().isNotEmpty) &&
            RegExp(r'^[ -~]{1,200}$').hasMatch(ultraVersion.trim()))
          PersonalGoogleUltra(ultraClient.trim(), Dio(), ultraSecret.trim(),
              ultraVersion.trim()),
      ],
      preferences: preferences,
      credentialStore: PlatformLlmCredentialStore(),
    );
    return LlmChatRoutingRuntime(
      accountService: accountService,
      routingService: LlmRoutingService(accountService: accountService),
    );
  }

  /// Returns the process-wide platform runtime so independent task services
  /// share routing state such as the round-robin cursor.
  static Future<LlmChatRoutingRuntime> sharedPlatform() {
    final existing = _sharedPlatformRuntime;
    if (existing != null) return existing;

    late final Future<LlmChatRoutingRuntime> sharedRuntime;
    sharedRuntime = createPlatform().then((runtime) {
      if (!kIsWeb) runtime._startWebsiteMaintenance();
      return runtime;
    }).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      if (identical(_sharedPlatformRuntime, sharedRuntime)) {
        _sharedPlatformRuntime = null;
      }
      Error.throwWithStackTrace(error, stackTrace);
    });
    _sharedPlatformRuntime = sharedRuntime;
    return sharedRuntime;
  }

  Future<LlmModelGroup> _resolveGroupForModelReference({
    required String accountId,
    required String localModelId,
  }) async {
    final groups = await _accountService.listModelGroups();
    final stableId = stableLlmModelGroupId(accountId, localModelId);
    for (final group in groups) {
      if (group.id == stableId) return group;
    }

    final matchingGroups = groups
        .where(
          (group) => group.members.any(
            (member) =>
                member.accountId == accountId &&
                member.localModelId == localModelId,
          ),
        )
        .toList(growable: false);
    if (matchingGroups.length == 1) return matchingGroups.single;
    throw AiGatewayRoutingException([
      AiGatewayRouteDecision(
        subjectId: accountId,
        reason: matchingGroups.isEmpty
            ? 'model_group_missing'
            : 'model_group_ambiguous',
      ),
    ]);
  }

  Future<AiGatewayRoutingExecution<T>> executeForModelReference<T>({
    required String accountId,
    required String localModelId,
    required Future<T> Function(
      AiGatewayRouteCandidate candidate,
      AiGatewayRouteProgress progress,
    ) request,
    Set<String> requiredCapabilities = const {},
    Map<String, num> estimatedUsage = const {},
    Set<String>? supportedConnectorTypes,
    String? conversationId,
    String? selectedAccountId,
  }) async {
    final stableId = stableLlmModelGroupId(accountId, localModelId);
    final LlmModelGroup group;
    try {
      group = await _resolveGroupForModelReference(
        accountId: accountId,
        localModelId: localModelId,
      );
    } on AiGatewayRoutingException catch (error) {
      LlmChatRouteDiagnostics.record(
        groupId: stableId,
        localModelId: localModelId,
        decisions: error.decisions,
      );
      rethrow;
    }
    final execution = await _executeGroup(
      group: group,
      localModelId: localModelId,
      request: (candidate, progress) => request(
        _gatewayCandidate(candidate),
        _GatewayRouteProgressAdapter(progress),
      ),
      requiredCapabilities: requiredCapabilities,
      estimatedUsage: estimatedUsage,
      supportedConnectorTypes: supportedConnectorTypes,
      conversationId: conversationId,
      selectedAccountId: selectedAccountId,
    );
    return _gatewayExecution(execution);
  }

  /// Executes through one exact saved group identity. Used for selector and
  /// Task Flow references whose config ID is already the stable group ID.
  @override
  Future<AiGatewayRoutingExecution<T>> executeForGroupId<T>({
    required String groupId,
    required String localModelId,
    required Future<T> Function(
      AiGatewayRouteCandidate candidate,
      AiGatewayRouteProgress progress,
    ) request,
    Set<String> requiredCapabilities = const {},
    Map<String, num> estimatedUsage = const {},
    Set<String>? supportedConnectorTypes,
    bool Function(AiGatewayRouteCandidate candidate)? candidateFilter,
    String? conversationId,
    String? selectedAccountId,
  }) async {
    final matching = (await _accountService.listModelGroups())
        .where((group) => group.id == groupId)
        .toList(growable: false);
    if (matching.length != 1) {
      final decisions = [
        LlmRouteDecision(
          subjectId: groupId,
          reason: matching.isEmpty
              ? 'model_group_missing'
              : 'model_group_ambiguous',
        ),
      ];
      LlmChatRouteDiagnostics.record(
        groupId: groupId,
        localModelId: localModelId,
        decisions: _gatewayRouteDecisions(decisions),
      );
      throw AiGatewayRoutingException(_gatewayRouteDecisions(decisions));
    }
    final execution = await _executeGroup(
      group: matching.single,
      localModelId: localModelId,
      request: (candidate, progress) => request(
        _gatewayCandidate(candidate),
        _GatewayRouteProgressAdapter(progress),
      ),
      requiredCapabilities: requiredCapabilities,
      estimatedUsage: estimatedUsage,
      supportedConnectorTypes: supportedConnectorTypes,
      candidateFilter: candidateFilter == null
          ? null
          : (candidate) => candidateFilter(_gatewayCandidate(candidate)),
      conversationId: conversationId,
      selectedAccountId: selectedAccountId,
    );
    return _gatewayExecution(execution);
  }

  /// Upgrades a selected legacy OCR provider model into a secure account and
  /// exact stable group before its first routed request. The generated account
  /// ID is namespaced by [llmOcrAccountIdForConfig] so it cannot collide with
  /// an ordinary account that happens to reuse the provider config ID.
  @override
  Future<void> ensureLegacyOcrModelGroup({
    required String accountId,
    required String groupId,
    required String localModelId,
    required String upstreamModelId,
    required String displayName,
    required String baseUrl,
    required String apiKey,
    bool synchronizeEndpoint = false,
    bool synchronizeCredential = false,
    bool synchronizeModel = false,
  }) async {
    final expectedGroupId = stableLlmModelGroupId(accountId, localModelId);
    if (accountId.length <= 4 ||
        !accountId.startsWith('ocr-') ||
        groupId != expectedGroupId ||
        localModelId.trim().isEmpty ||
        upstreamModelId.trim().isEmpty ||
        baseUrl.trim().isEmpty) {
      throw AiGatewayRoutingException([
        AiGatewayRouteDecision(
          subjectId: groupId,
          reason: 'model_group_missing',
        ),
      ]);
    }
    final sourceConfigId = accountId.substring(4);
    try {
      await _accountService.ensureLegacyOcrModelGroup(
        accountId: accountId,
        sourceConfigId: sourceConfigId,
        groupId: groupId,
        localModelId: localModelId,
        upstreamModelId: upstreamModelId,
        displayName: displayName,
        baseUrl: baseUrl,
        apiKey: apiKey,
        synchronizeEndpoint: synchronizeEndpoint,
        synchronizeCredential: synchronizeCredential,
        synchronizeModel: synchronizeModel,
      );
    } on LlmRoutingUnavailableException catch (error) {
      throw _gatewayRoutingFailure(error);
    }
  }

  @override
  Future<void> synchronizeLegacyOcrModelSet({
    required String accountId,
    required Set<String> localModelIds,
  }) async {
    if (!accountId.startsWith('ocr-') || accountId.length <= 4) {
      throw AiGatewayRoutingException([
        AiGatewayRouteDecision(
          subjectId: accountId,
          reason: 'model_group_missing',
        ),
      ]);
    }
    try {
      await _accountService.synchronizeLegacyOcrModelSet(
        accountId: accountId,
        sourceConfigId: accountId.substring(4),
        localModelIds: localModelIds,
      );
    } on LlmRoutingUnavailableException catch (error) {
      throw _gatewayRoutingFailure(error);
    }
  }

  Future<LlmRoutingExecution<T>> _executeGroup<T>({
    required LlmModelGroup group,
    required String localModelId,
    required Future<T> Function(
      LlmRouteCandidate candidate,
      LlmRouteProgress progress,
    ) request,
    required Set<String> requiredCapabilities,
    required Map<String, num> estimatedUsage,
    required Set<String>? supportedConnectorTypes,
    bool Function(LlmRouteCandidate candidate)? candidateFilter,
    String? conversationId,
    String? selectedAccountId,
  }) async {
    // Every routed connector invocation sends one HTTP request. Keep that
    // known usage estimate available to account/group request-count policies
    // while preserving any more specific estimates supplied by a caller.
    final routeEstimatedUsage = Map<String, num>.from(estimatedUsage)
      ..['requests'] = 1;
    final excluded = <LlmRouteDecision>[];
    final failedRequests = <LlmRouteDecision>[];
    LlmRouteCandidate? lastAttemptedCandidate;
    try {
      var routeGroup = group;
      final allowedConnectorTypes = supportedConnectorTypes ??
          LlmConnectorRegistry.all
              .where(
                (connector) =>
                    LlmConnectorRegistry.chatAdapterEndpointType(
                      connector.id,
                    ) !=
                    null,
              )
              .map((connector) => connector.id)
              .toSet();
      {
        final accounts = {
          for (final account in await _accountService.listAccounts())
            account.id: account,
        };
        // Restored groups can predate validation at save time. Do not let
        // filtering remove an unavailable personal route and pick a paid one.
        if (group.members.length > 1 &&
            group.members.any((member) =>
                accounts[member.accountId]?.authType == 'personal')) {
          throw LlmRoutingUnavailableException(const []);
        }
        final eligibleMembers = <LlmModelGroupMember>[];
        for (final entry in group.members.indexed) {
          final member = entry.$2;
          final account = accounts[member.accountId];
          final connectorType = account == null
              ? null
              : LlmConnectorRegistry.canonicalId(account.connectorType);
          final candidateIsSupported = account == null ||
              candidateFilter == null ||
              candidateFilter(
                LlmRouteCandidate(
                  account: account,
                  member: member,
                  localModelId: member.localModelId ?? localModelId,
                  upstreamModelId: member.upstreamModelId,
                  priorityTier: member.priorityTier,
                  memberIndex: entry.$1,
                ),
              );
          if (connectorType != null &&
              (!allowedConnectorTypes.contains(connectorType) ||
                  !candidateIsSupported ||
                  !LlmConnectorRegistry.isChatAdapterAuthTypeSupported(
                    connectorType,
                    account!.authType,
                  ))) {
            excluded.add(
              LlmRouteDecision(
                subjectId: member.accountId,
                reason: 'connector_protocol_incompatible',
              ),
            );
            continue;
          }
          eligibleMembers.add(member);
        }
        routeGroup = LlmModelGroup(
          id: group.id,
          displayName: group.displayName,
          members: eligibleMembers,
          policy: group.policy,
          legacyModelId: group.legacyModelId,
          legacyProviderName: group.legacyProviderName,
        );
      }
      final selectedAccountIsIneligible = selectedAccountId != null &&
          group.members.any(
            (member) => member.accountId == selectedAccountId,
          ) &&
          !routeGroup.members.any(
            (member) => member.accountId == selectedAccountId,
          );

      final execution = await _routingService.execute<T>(
        group: routeGroup,
        requestedModelId: localModelId,
        request: (candidate, progress) async {
          lastAttemptedCandidate = candidate;
          try {
            return await request(candidate, progress);
          } on AiGatewayExecutionException catch (error) {
            if (error.kind != AiGatewayFailureKind.request) rethrow;
            throw LlmRouteRequestException(
              statusCode: error.statusCode,
              code: error.code,
              headers: error.headers,
            );
          } catch (error) {
            final classification = LlmRequestErrorClassifier.classify(
              error,
              now: DateTime.now().toUtc(),
            );
            failedRequests.add(
              LlmRouteDecision(
                subjectId: candidate.account.id,
                reason: 'request_${classification.kind.name}',
              ),
            );
            rethrow;
          }
        },
        requiredCapabilities: requiredCapabilities,
        estimatedUsage: routeEstimatedUsage,
        conversationId: conversationId,
        selectedAccountId: selectedAccountId,
        selectedAccountIsIneligible: selectedAccountIsIneligible,
      );
      final result = LlmRoutingExecution<T>(
        value: execution.value,
        candidate: execution.candidate,
        attemptedAccountIds: execution.attemptedAccountIds,
        decisions: [...excluded, ...execution.decisions],
      );
      LlmChatRouteDiagnostics.record(
        groupId: group.id,
        localModelId: localModelId,
        selectedAccountId: result.candidate.account.id,
        decisions: _gatewayRouteDecisions(result.decisions),
        requestSucceeded: true,
      );
      return result;
    } on LlmRoutingUnavailableException catch (error) {
      final decisions = [...excluded, ...error.decisions];
      LlmChatRouteDiagnostics.record(
        groupId: group.id,
        localModelId: localModelId,
        decisions: _gatewayRouteDecisions(decisions),
      );
      throw AiGatewayRoutingException(_gatewayRouteDecisions(decisions));
    } catch (error) {
      final candidate = lastAttemptedCandidate;
      final decisions = [...excluded, ...failedRequests];
      if (failedRequests.isEmpty && candidate != null) {
        final classification = LlmRequestErrorClassifier.classify(
          error,
          now: DateTime.now().toUtc(),
        );
        decisions.add(
          LlmRouteDecision(
            subjectId: candidate.account.id,
            reason: 'request_${classification.kind.name}',
          ),
        );
      }
      LlmChatRouteDiagnostics.record(
        groupId: group.id,
        localModelId: localModelId,
        selectedAccountId: candidate?.account.id,
        decisions: _gatewayRouteDecisions(decisions),
      );
      if (error is LlmRouteRequestException) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          statusCode: error.statusCode,
          code: error.code,
          headers: error.headers,
        );
      }
      rethrow;
    }
  }
}

class _LlmGatewayOAuthAuthorization
    implements
        AiGatewayOAuthAuthorization,
        PersonalGrantAvailability,
        GraphGrantAvailability,
        M365WebGrantAvailability,
        M365WebRecovery,
        PersonalClientConfiguration {
  @override
  Future<bool> canReconnectM365Web(String id, String reference) =>
      _accounts.canReconnectM365Web(id, reference);

  @override
  bool needsPersonalClient(String provider) =>
      _accounts.needsPersonalClient(provider);

  @override
  Future<Map<String, String>> personalLoginSettings(
          String accountId, String provider) =>
      _accounts.personalLoginSettings(accountId, provider);

  @override
  bool get supportsM365WebGrant =>
      !kIsWeb && _accounts.webAuthorization.configured;
  @override
  bool get supportsGraphGrant =>
      !kIsWeb &&
      _accounts.graphTenant.isNotEmpty &&
      _accounts.graphClient.isNotEmpty;
  @override
  bool supportsPersonalGrant(String provider) =>
      !kIsWeb && _accounts.supportsPersonalGrant(provider);

  static const _hostIdPreferenceKey = 'stroom.llm.oauth.openai.host_id';

  final LlmAccountConnectorService _accounts;
  final _LlmGatewayAccountManagement _accountManagement;
  final LlmOAuthTokenClient _tokenClient;
  final Dio _dio;

  _LlmGatewayOAuthAuthorization(
    this._accounts,
    this._accountManagement, {
    Dio? dio,
    LlmOAuthTokenClient? tokenClient,
  })  : _dio = dio ?? _createOAuthDio(),
        _tokenClient =
            tokenClient ?? LlmOAuthTokenClient(dio: dio ?? _createOAuthDio());

  static Dio _createOAuthDio() => Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );

  @override
  Future<AiGatewayAccount> authorize(
    AiGatewayAccount account, {
    CancelToken? personalCancelToken,
    Future<String?> Function()? requestPersonalProject,
    Map<String, String> configuration = const {},
    Future<bool> Function(
      Uri authorizationUri,
      Uri callbackUri,
      Future<void> cancelSignal,
    )? openInAppAuthorization,
    Future<Uri?> Function(
      Uri authorizationUri,
      Future<Uri> callback,
      Future<void> cancelSignal,
    )? openExternalAuthorization,
  }) async {
    final personal = account.authType == 'personal';
    final graph = account.connectorType == 'm365-graph' &&
        account.authType == 'graph_delegated' &&
        supportsGraphGrant;
    final web = account.connectorType == 'copilot-m365-web' &&
        account.authType == 'session_token' &&
        supportsM365WebGrant;
    if (!personal &&
        !graph &&
        !web &&
        (account.authType != 'oauth' ||
            !LlmOAuthProviderPolicy.forProvider(account.connectorType)
                .supported)) {
      throw const AiGatewayOAuthException();
    }
    LlmOAuthLoopback? listener;
    ZedHostedAuthorizationAttempt? zedAttempt;
    Completer<void>? cancelBrowser;
    try {
      if (graph || web) {
        if (openExternalAuthorization == null)
          throw const AiGatewayOAuthException();
        final loopback = await LlmOAuthLoopback.bind('/auth/callback');
        listener = loopback;
        final closed = Completer<void>();
        cancelBrowser = closed;
        Future<Uri?> open(Uri uri) async {
          final callback =
              loopback.nextCallback().timeout(const Duration(minutes: 5));
          callback.ignore();
          final result =
              await openExternalAuthorization(uri, callback, closed.future);
          return personalCancelToken?.isCancelled == true ? null : result;
        }

        final saved = web
            ? await _accounts.connectM365Web(
                id: account.id,
                name: account.displayName,
                expectedReference: account.credentialRef,
                cancelToken: personalCancelToken,
                redirect: loopback.redirectUri,
                open: open)
            : await _accounts.connectGraph(
                id: account.id,
                name: account.displayName,
                cancelToken: personalCancelToken,
                redirect: loopback.redirectUri,
                open: open);
        if (saved == null) throw const AiGatewayOAuthException();
        await loopback.respond(accepted: true);
        return _gatewayAccount(saved);
      }
      if (personal) {
        if (!supportsPersonalGrant(account.connectorType)) {
          throw const AiGatewayOAuthException();
        }
        final useClaudeCallback = account.connectorType == 'claude' &&
            (configuration['personalClientId'] ??
                    _accounts.defaultPersonalClient('claude')) ==
                LlmOAuthAuthorizationAttempt.claudeCodeClientId;
        final useUltraCallback = account.connectorType == 'google-ultra' &&
            _accounts.defaultPersonalClient('google-ultra') ==
                GoogleDesktopClients.ultraId;
        final loopback = await (switch (account.connectorType) {
          'claude' when useClaudeCallback =>
            LlmOAuthLoopback.bind('/callback', host: 'localhost', port: 54545),
          'google-ultra' when useUltraCallback => LlmOAuthLoopback.bind(
              GoogleDesktopClients.ultraCallbackPath,
              port: GoogleDesktopClients.ultraCallbackPort),
          'antigravity-personal' => LlmOAuthLoopback.bind('/oauth-callback',
              host: 'localhost', port: 51121),
          'gemini' when configuration['personalClientId'] == null =>
            LlmOAuthLoopback.bind('/oauth2callback'),
          _ => LlmOAuthLoopback.bind('/auth/callback'),
        });
        listener = loopback;
        final closed = Completer<void>();
        cancelBrowser = closed;
        final saved = await _accounts.connectPersonal(
          personalClientId: configuration['personalClientId'],
          personalClientSecret: configuration['personalClientSecret'],
          requestPersonalProject: requestPersonalProject,
          fallbackProject: account.connectorType == 'gemini'
              ? configuration['googleCloudProjectId']
              : null,
          cancelToken: personalCancelToken,
          provider: account.connectorType,
          accountId: account.id,
          displayName: account.displayName,
          redirectUri: loopback.redirectUri,
          open: (uri) async {
            final callback = loopback.nextCallback().timeout(
                  const Duration(minutes: 5),
                );
            callback.ignore();
            if (openInAppAuthorization != null &&
                canUseInAppOAuthBrowser(account.connectorType)) {
              return Future.any<Uri?>([
                callback,
                openInAppAuthorization(uri, loopback.redirectUri, closed.future)
                    .then<Uri?>((ok) async => ok ? await callback : null),
              ]);
            }
            if (openExternalAuthorization == null) return null;
            return openExternalAuthorization(uri, callback, closed.future);
          },
        );
        if (saved == null) throw const AiGatewayOAuthException();
        await loopback.respond(accepted: true);
        return _gatewayAccount(saved);
      }
      final isOpenAi = account.connectorType == 'codex';
      final isGemini = account.connectorType == 'gemini' ||
          account.connectorType == 'aistudio';
      final isClaude = account.connectorType == 'claude';
      final isDevin = account.connectorType == 'devin';
      final isQoder = account.connectorType == 'qoder';
      final isGitLabDuo = account.connectorType == 'gitlab-duo';
      final isOpenference = account.connectorType == 'openference';
      final isCline = account.connectorType == 'cline' ||
          account.connectorType == 'clinepass';
      final isZedHosted = account.connectorType == 'zed-hosted';
      if (!isOpenAi &&
          !isGemini &&
          !isClaude &&
          !isDevin &&
          !isQoder &&
          !isGitLabDuo &&
          !isOpenference &&
          !isCline &&
          !isZedHosted) {
        throw const AiGatewayOAuthException();
      }
      if (isGemini &&
          !_isGoogleCloudProjectId(
            account.endpointConfig['googleCloudProjectId'],
          )) {
        throw const AiGatewayOAuthException();
      }
      if (kIsWeb) throw const AiGatewayOAuthException();

      final callbackPath = isZedHosted
          ? '/'
          : isCline
              ? LlmOAuthAuthorizationAttempt.newClineCallbackPath()
              : isGemini
                  ? '/'
                  : isOpenference
                      ? '/callback'
                      : isGitLabDuo || isClaude || isDevin
                          ? '/callback'
                          : '/auth/callback';
      listener = await LlmOAuthLoopback.bind(
        callbackPath,
        host: isClaude || isGitLabDuo ? 'localhost' : '127.0.0.1',
        port: isClaude
            ? 54545
            : isOpenference
                ? 56123
                : isGitLabDuo
                    ? 20128
                    : 0,
      );
      if (isZedHosted) {
        zedAttempt = ZedHostedAuthorizationAttempt.create(
          callbackUri: listener.redirectUri,
        );
        if (openInAppAuthorization == null) {
          throw const AiGatewayOAuthException();
        }
        final callbackFuture = listener.nextCallback().timeout(
              const Duration(minutes: 5),
            );
        final browserResult = Completer<bool>();
        cancelBrowser = Completer<void>();
        unawaited(
          openInAppAuthorization(
            zedAttempt.authorizationUri,
            listener.redirectUri,
            cancelBrowser.future,
          ).then(browserResult.complete, onError: browserResult.completeError),
        );
        final callback = await Future.any<Uri>([
          callbackFuture,
          browserResult.future.then((opened) {
            if (!opened) throw const AiGatewayOAuthException();
            return callbackFuture;
          }),
        ]);
        final callbackCredentials = zedAttempt.consumeCallback(callback);
        final rawCredentials = {
          'user_id': callbackCredentials.userId,
          'access_token': callbackCredentials.accessToken,
          'system_id': callbackCredentials.systemId,
        };
        ZedHostedIdentity? identity;
        try {
          identity = await ZedHostedApiClient(
            dio: _dio,
          ).fetchIdentity(rawCredentials);
        } catch (_) {
          // Identity metadata is optional; the authenticated model catalog
          // resolves the account's organization when it is next refreshed.
        }
        final tokenBundle = callbackCredentials.toCredentialBundle(
          email: identity?.email,
          name: identity?.name,
          organizationId: identity?.organizationId,
        );
        final saved = await _accountManagement.saveAuthorizedOAuthAccount(
          AiGatewayAccount(
            id: account.id,
            connectorType: account.connectorType,
            authType: account.authType,
            displayName:
                identity?.name ?? identity?.email ?? account.displayName,
            status: AiGatewayAccountStatus.ready,
            hasCredential: true,
            credentialRef: account.credentialRef,
            endpointConfig: account.endpointConfig,
            models: account.models,
            policy: account.policy,
            usageByWindow: account.usageByWindow,
            remainingQuota: account.remainingQuota,
            quotaSignals: account.quotaSignals,
          ),
          secret: jsonEncode(tokenBundle),
        );
        await listener.respond(accepted: true);
        return saved;
      }
      final redirectUri = isGemini
          ? listener.redirectUri.replace(path: '')
          : listener.redirectUri;
      final previousBundle = isGemini ||
              isOpenAi ||
              isClaude ||
              isDevin ||
              isQoder ||
              isGitLabDuo ||
              isOpenference ||
              isCline
          ? await _existingOAuthBundle(account)
          : null;
      final previousOpenAiBundle =
          previousBundle?['oauth_contract'] == 'openai-siwc-v1'
              ? previousBundle
              : null;
      late final LlmOAuthAuthorizationAttempt attempt;
      if (isOpenAi) {
        attempt = LlmOAuthAuthorizationAttempt.openAiChatGpt(
          redirectUri: listener.redirectUri,
          hostId: await _openAiHostId(),
          existingClientId: previousOpenAiBundle?['client_id'] as String?,
          idTokenHint: previousOpenAiBundle?['id_token'] as String?,
        );
      } else if (isGemini) {
        final clientId = (configuration['clientId'] ?? '').trim().isNotEmpty
            ? configuration['clientId']!.trim()
            : previousBundle?['client_id'] as String? ?? '';
        attempt = LlmOAuthAuthorizationAttempt.geminiDeveloperApi(
          redirectUri: redirectUri,
          clientId: clientId,
        );
      } else if (isDevin) {
        attempt = LlmOAuthAuthorizationAttempt.devin(redirectUri: redirectUri);
      } else if (isQoder) {
        final authorizeUrl = (configuration['authorizeUrl'] ??
                previousBundle?['authorize_url'] as String? ??
                account.endpointConfig['qoderLoginUrl'] as String? ??
                '')
            .trim();
        final clientId = (configuration['clientId'] ??
                previousBundle?['client_id'] as String? ??
                account.endpointConfig['qoderClientId'] as String? ??
                '')
            .trim();
        attempt = LlmOAuthAuthorizationAttempt.qoder(
          redirectUri: listener.redirectUri,
          authorizeUrl: authorizeUrl,
          clientId: clientId,
        );
      } else if (isGitLabDuo) {
        attempt = LlmOAuthAuthorizationAttempt.gitlabDuo(
          redirectUri: listener.redirectUri,
          baseUrl: account.endpointConfig['baseUrl'] as String? ?? '',
          clientId: configuration['clientId'] ??
              previousBundle?['client_id'] as String? ??
              account.endpointConfig['clientId'] as String? ??
              '',
        );
      } else if (isOpenference) {
        attempt = LlmOAuthAuthorizationAttempt.openference(
          redirectUri: listener.redirectUri,
        );
      } else if (isCline) {
        attempt = LlmOAuthAuthorizationAttempt.cline(
          redirectUri: listener.redirectUri,
        );
      } else {
        attempt = LlmOAuthAuthorizationAttempt.claudeCode(
          redirectUri: redirectUri,
        );
      }
      late final Uri callbackUri;
      if (openInAppAuthorization != null &&
          canUseInAppOAuthBrowser(account.connectorType)) {
        final callbackFuture = listener.nextCallback().timeout(
              const Duration(minutes: 5),
            );
        cancelBrowser = Completer<void>();
        final browserResult = Future<bool>.sync(() => openInAppAuthorization(
              attempt.authorizationUri,
              listener!.redirectUri,
              cancelBrowser!.future,
            ));
        callbackUri = await Future.any<Uri>([
          callbackFuture,
          browserResult.then((opened) {
            if (!opened) throw const AiGatewayOAuthException();
            return callbackFuture;
          }),
        ]);
      } else {
        if (openExternalAuthorization != null) {
          final callbackFuture = listener.nextCallback().timeout(
                const Duration(minutes: 5),
              );
          // Observe timeout/listener errors even if the user cancels before
          // the external-browser UI starts listening to this future.
          unawaited(callbackFuture.then<void>((_) {}, onError: (Object _) {}));
          cancelBrowser = Completer<void>();
          final result = await openExternalAuthorization(
            attempt.authorizationUri,
            callbackFuture,
            cancelBrowser.future,
          );
          if (result == null) throw const AiGatewayOAuthException();
          callbackUri = result;
        } else {
          if (!await launchUrl(
            attempt.authorizationUri,
            mode: LaunchMode.externalApplication,
          )) {
            throw const AiGatewayOAuthException();
          }
          callbackUri = await listener.nextCallback().timeout(
                const Duration(minutes: 5),
              );
        }
      }
      final callback = attempt.consumeCallback(callbackUri);
      late final Map<String, dynamic> tokenBundle;
      if (isOpenAi) {
        tokenBundle = await _tokenClient.exchangeOpenAiChatGpt(
          attempt: attempt,
          callback: callback,
          expectedSubject: previousOpenAiBundle?['identity_sub'] as String?,
        );
      } else if (isGemini) {
        tokenBundle = await _tokenClient.exchangeGeminiDeveloperApi(
          attempt: attempt,
          callback: callback,
          clientSecret: (configuration['clientSecret'] ?? '').trim().isNotEmpty
              ? configuration['clientSecret']!.trim()
              : previousBundle?['client_secret'] as String? ?? '',
        );
      } else if (isDevin) {
        tokenBundle = await _tokenClient.exchangeDevinCode(
          attempt: attempt,
          callback: callback,
          accountId: account.id,
          expectedUserId: previousBundle?['user_id'] as String?,
        );
      } else if (isQoder) {
        final qoderConfiguration = <String, String>{
          'authorizeUrl': configuration['authorizeUrl'] ??
              previousBundle?['authorize_url'] as String? ??
              account.endpointConfig['qoderLoginUrl'] as String? ??
              '',
          'tokenUrl': configuration['tokenUrl'] ??
              previousBundle?['token_url'] as String? ??
              account.endpointConfig['qoderExchangeUrl'] as String? ??
              '',
          'userInfoUrl': configuration['userInfoUrl'] ??
              previousBundle?['user_info_url'] as String? ??
              account.endpointConfig['qoderUserInfoUrl'] as String? ??
              '',
          'clientId': configuration['clientId'] ??
              previousBundle?['client_id'] as String? ??
              account.endpointConfig['qoderClientId'] as String? ??
              '',
          'clientSecret': configuration['clientSecret'] ??
              previousBundle?['client_secret'] as String? ??
              '',
        };
        tokenBundle = await _tokenClient.exchangeQoderCode(
          attempt: attempt,
          callback: callback,
          configuration: qoderConfiguration,
        );
      } else if (isGitLabDuo) {
        final baseUrl = account.endpointConfig['baseUrl'] as String? ?? '';
        tokenBundle = await _tokenClient.exchangeGitLabDuoCode(
          attempt: attempt,
          callback: callback,
          baseUrl: baseUrl,
          clientSecret: configuration['clientSecret'] ??
              previousBundle?['client_secret'] as String? ??
              '',
        );
      } else if (isOpenference) {
        tokenBundle = await _tokenClient.exchangeOpenferenceCode(
          attempt: attempt,
          callback: callback,
        );
      } else if (isCline) {
        tokenBundle = await _tokenClient.exchangeClineCode(
          attempt: attempt,
          callback: callback,
          provider: account.connectorType,
        );
      } else {
        tokenBundle = await _tokenClient.exchangeClaudeCode(
          attempt: attempt,
          callback: callback,
        );
      }
      final saved = await _accountManagement.saveAuthorizedOAuthAccount(
        AiGatewayAccount(
          id: account.id,
          connectorType: account.connectorType,
          authType: account.authType,
          displayName: isDevin
              ? _devinAccountDisplayName(account.displayName, tokenBundle)
              : isQoder
                  ? (tokenBundle['display_name'] is String &&
                          (tokenBundle['display_name'] as String).isNotEmpty
                      ? tokenBundle['display_name'] as String
                      : account.displayName)
                  : account.displayName,
          status: AiGatewayAccountStatus.ready,
          hasCredential: true,
          credentialRef: account.credentialRef,
          endpointConfig: account.endpointConfig,
          models: account.models,
          policy: account.policy,
          usageByWindow: account.usageByWindow,
          remainingQuota: account.remainingQuota,
          quotaSignals: account.quotaSignals,
        ),
        secret: jsonEncode(tokenBundle),
      );
      await listener.respond(accepted: true);
      return saved;
    } catch (_) {
      if (listener != null) await listener.respond(accepted: false);
      throw const AiGatewayOAuthException();
    } finally {
      if (cancelBrowser != null && !cancelBrowser.isCompleted) {
        cancelBrowser.complete();
      }
      zedAttempt?.cancel();
      await listener?.close();
    }
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginKimiCodeDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    if (account.connectorType != 'kimi-coding' ||
        account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      throw const AiGatewayOAuthException();
    }
    try {
      final deviceId = const Uuid().v4();
      final code = await _tokenClient.startKimiDeviceAuthorization(
        deviceId: deviceId,
      );
      return _LlmKimiCodeDeviceAuthorization(
        account: account,
        deviceCode: code,
        deviceId: deviceId,
        tokenClient: _tokenClient,
        accountManagement: _accountManagement,
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<AiGatewayOAuthCursorAuthorization> beginCursorAuthorization(
    AiGatewayAccount account,
  ) async {
    if (account.connectorType != 'cursor' ||
        account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider('cursor').supported) {
      throw const AiGatewayOAuthException();
    }
    try {
      final session = _tokenClient.startCursorAuthorization();
      return _LlmCursorOAuthAuthorization(
        account: account,
        session: session,
        tokenClient: _tokenClient,
        accountManagement: _accountManagement,
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginKiloDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    if (!const {
          'amazon-q',
          'kilocode',
          'megabrain',
          'mistral-vibe',
          ...qwenWorkTypes,
          'codex-device',
          'inf-code',
          'freebuff',
          'minimax-code',
          'minimax-code-cn'
        }.contains(account.connectorType) ||
        account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      throw const AiGatewayOAuthException();
    }
    try {
      if (account.connectorType == 'amazon-q') {
        if (kIsWeb) throw const AiGatewayOAuthException();
        return _LlmKiloDeviceAuthorization(
          account: account,
          amazon: await _tokenClient.startAmazonQDevice(
            account.endpointConfig['region'],
            startUrl: account.endpointConfig['idcStartUrl'],
            oidcRegion: account.endpointConfig['idcRegion'],
            socialProvider: account.endpointConfig['kiroSocialProvider'],
          ),
          tokenClient: _tokenClient,
          accountManagement: _accountManagement,
        );
      }
      if (account.connectorType == 'codex-device') {
        return _LlmKiloDeviceAuthorization(
          account: account,
          codex: await _tokenClient.startCodexDevice(),
          tokenClient: _tokenClient,
          accountManagement: _accountManagement,
        );
      }
      if (account.connectorType == 'inf-code') {
        return _LlmKiloDeviceAuthorization(
          account: account,
          infCode: await InfCodeGrant.start(
            inApp: !kIsWeb &&
                const {TargetPlatform.android, TargetPlatform.iOS}
                    .contains(defaultTargetPlatform),
          ),
          tokenClient: _tokenClient,
          accountManagement: _accountManagement,
        );
      }
      if (qwenWorkTypes.contains(account.connectorType)) {
        return _LlmKiloDeviceAuthorization(
          account: account,
          qwen: QwenWorkGrant(
              account.connectorType, account.endpointConfig['baseUrl']),
          tokenClient: _tokenClient,
          accountManagement: _accountManagement,
        );
      }
      if (account.connectorType == 'freebuff') {
        return _LlmKiloDeviceAuthorization(
          account: account,
          freebuff: await _tokenClient.startFreebuffAuthorization(),
          tokenClient: _tokenClient,
          accountManagement: _accountManagement,
        );
      }
      if (account.connectorType.startsWith('minimax-code')) {
        return _LlmKiloDeviceAuthorization(
          account: account,
          miniMax: await _tokenClient.startMiniMaxAuthorization(
            clientId: const String.fromEnvironment(
                'STROOM_MINIMAX_CODE_CLIENT_ID',
                defaultValue: 'mcode-public'),
            china: account.connectorType == 'minimax-code-cn',
          ),
          tokenClient: _tokenClient,
          accountManagement: _accountManagement,
        );
      }
      if (account.connectorType == 'mistral-vibe') {
        return _LlmKiloDeviceAuthorization(
          account: account,
          vibe: await _tokenClient.startVibeAuthorization(),
          tokenClient: _tokenClient,
          accountManagement: _accountManagement,
        );
      }
      final deviceCode = await _tokenClient.startKiloDeviceAuthorization(
        megaBrain: account.connectorType == 'megabrain',
      );
      return _LlmKiloDeviceAuthorization(
        account: account,
        deviceCode: deviceCode,
        tokenClient: _tokenClient,
        accountManagement: _accountManagement,
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginMetaMuseDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    if (account.connectorType != 'muse-code' ||
        account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      throw const AiGatewayOAuthException();
    }
    try {
      String? expectedEmail;
      final existing = await _accounts.getAccount(account.id);
      if (existing != null) {
        if (existing.connectorType != 'muse-code' ||
            existing.authType != 'oauth') {
          throw const AiGatewayOAuthException();
        }
        final raw = await _accounts.readCredential(account.id);
        if (raw == null) throw const AiGatewayOAuthException();
        expectedEmail = _decodeOAuthBundle(raw)['email'] as String?;
        if (expectedEmail == null || expectedEmail.trim().isEmpty) {
          throw const AiGatewayOAuthException();
        }
      }
      final deviceCode = await _tokenClient.startMetaMuseDeviceAuthorization();
      return _LlmMetaMuseDeviceAuthorization(
        account: account,
        deviceCode: deviceCode,
        expectedEmail: expectedEmail,
        tokenClient: _tokenClient,
        accounts: _accounts,
        accountManagement: _accountManagement,
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginXaiDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    if (!{'grok-cli', 'xai-oauth'}.contains(account.connectorType) ||
        account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      throw const AiGatewayOAuthException();
    }
    try {
      String? expectedSubject;
      final existing = await _accounts.getAccount(account.id);
      if (existing != null) {
        if (existing.connectorType != account.connectorType ||
            existing.authType != 'oauth') {
          throw const AiGatewayOAuthException();
        }
        final raw = await _accounts.readCredential(account.id);
        if (raw == null) throw const AiGatewayOAuthException();
        expectedSubject = _decodeOAuthBundle(raw)['identity_sub'] as String?;
        if (expectedSubject == null || expectedSubject.trim().isEmpty) {
          throw const AiGatewayOAuthException();
        }
      }
      final deviceCode = await _tokenClient.startXaiDeviceAuthorization(
        connectorType: account.connectorType,
      );
      return _LlmXaiDeviceAuthorization(
        account: account,
        deviceCode: deviceCode,
        expectedSubject: expectedSubject,
        tokenClient: _tokenClient,
        accounts: _accounts,
        accountManagement: _accountManagement,
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginTencentDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    if (!{
          'codebuddy-cn',
          'codebuddy-intl',
          'workbuddy',
        }.contains(account.connectorType) ||
        account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      throw const AiGatewayOAuthException();
    }
    try {
      final existing = await _accounts.getAccount(account.id);
      if (existing != null &&
          (existing.connectorType != account.connectorType ||
              existing.authType != 'oauth')) {
        throw const AiGatewayOAuthException();
      }
      final deviceCode = await _tokenClient.startTencentDeviceAuthorization(
        connectorType: account.connectorType,
      );
      return _LlmTencentDeviceAuthorization(
        account: account,
        deviceCode: deviceCode,
        tokenClient: _tokenClient,
        accountManagement: _accountManagement,
        accounts: _accounts,
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<AiGatewayOAuthDeviceAuthorization> beginGithubDeviceAuthorization(
    AiGatewayAccount account,
  ) async {
    if (!{'github', 'ghe-copilot'}.contains(account.connectorType) ||
        account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      throw const AiGatewayOAuthException();
    }
    try {
      String? expectedUserId;
      String? machineId;
      final existing = await _accounts.getAccount(account.id);
      if (existing != null) {
        if (existing.connectorType != account.connectorType ||
            existing.authType != 'oauth') {
          throw const AiGatewayOAuthException();
        }
        final raw = await _accounts.readCredential(account.id);
        if (raw == null) throw const AiGatewayOAuthException();
        final existingBundle = _decodeOAuthBundle(raw);
        expectedUserId = existingBundle['github_user_id']?.toString();
        machineId = existingBundle['copilot_machine_id'] as String?;
        if (expectedUserId == null || expectedUserId.isEmpty) {
          throw const AiGatewayOAuthException();
        }
      }
      final deviceCode = await _tokenClient.startGithubDeviceAuthorization(
        connectorType: account.connectorType,
        enterpriseUrl: account.endpointConfig['gheUrl'] as String?,
        clientId: account.endpointConfig['copilotClientId'] as String?,
      );
      return _LlmGithubDeviceAuthorization(
        account: account,
        deviceCode: deviceCode,
        expectedUserId: expectedUserId,
        machineId: machineId,
        tokenClient: _tokenClient,
        accounts: _accounts,
        accountManagement: _accountManagement,
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<void> revoke(AiGatewayAccount account) async {
    try {
      if (account.authType != 'oauth') {
        throw const AiGatewayOAuthException();
      }
      if (!LlmOAuthProviderPolicy.forProvider(
        account.connectorType,
      ).supported) {
        return;
      }
      final raw = await _accounts.readCredential(account.id);
      if (raw == null) throw const AiGatewayOAuthException();
      final bundle = _decodeOAuthBundle(raw);
      await _revokeBundle(account, bundle);
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  @override
  Future<bool> deleteAccountAndRevoke(AiGatewayAccount account) async {
    if (account.authType != 'oauth' ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      await _accountManagement.deleteAccount(account.id);
      return true;
    }
    if (account.connectorType == 'claude' ||
        account.connectorType == 'kimi-coding' ||
        account.connectorType == 'muse-code' ||
        account.connectorType == 'codebuddy-cn' ||
        account.connectorType == 'codebuddy-intl' ||
        account.connectorType == 'workbuddy') {
      // These OAuth contracts provide token refresh but no revocation endpoint.
      await _accountManagement.deleteAccount(account.id);
      return true;
    }

    Map<String, dynamic>? bundle;
    try {
      final raw = await _accounts.readCredential(account.id);
      if (raw != null) bundle = _decodeOAuthBundle(raw);
    } catch (_) {
      // Preserve local deletion even when the credential cannot be read for
      // provider revocation. The caller will report the revocation failure.
    }

    // The account service can restore its record and credential if deletion
    // fails. Revoke only after it succeeds so the retained account stays
    // usable on that failure path.
    await _accountManagement.deleteAccount(account.id);
    if (bundle == null) return false;
    try {
      await _revokeBundle(account, bundle);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _revokeBundle(
    AiGatewayAccount account,
    Map<String, dynamic> bundle,
  ) async {
    try {
      final refreshToken = bundle['refresh_token'];
      if (refreshToken is! String || refreshToken.isEmpty) {
        throw const AiGatewayOAuthException();
      }
      late final Uri revocationEndpoint;
      late final Map<String, String> body;
      if (account.connectorType == 'codex') {
        final discovery = await _dio.getUri<Object?>(
          Uri.parse('https://auth.openai.com/.well-known/openid-configuration'),
        );
        final discoveryBody = _decodeOAuthBundle(jsonEncode(discovery.data));
        final endpoint = discoveryBody['revocation_endpoint'];
        final parsed = endpoint is String ? Uri.tryParse(endpoint) : null;
        if (parsed == null ||
            parsed.scheme != 'https' ||
            parsed.host != 'auth.openai.com') {
          throw const AiGatewayOAuthException();
        }
        revocationEndpoint = parsed;
        final clientId = bundle['client_id'];
        if (clientId is! String || clientId.isEmpty) {
          throw const AiGatewayOAuthException();
        }
        body = {
          'client_id': clientId,
          'token': refreshToken,
          'token_type_hint': 'refresh_token',
        };
      } else if (account.connectorType == 'grok-cli' ||
          account.connectorType == 'xai-oauth') {
        final discovery = await _dio.getUri<Object?>(
          Uri.parse('https://auth.x.ai/.well-known/openid-configuration'),
        );
        final discoveryBody = _decodeOAuthBundle(jsonEncode(discovery.data));
        if (discoveryBody['issuer'] != 'https://auth.x.ai') {
          throw const AiGatewayOAuthException();
        }
        final endpoint = discoveryBody['revocation_endpoint'];
        final parsed = endpoint is String ? Uri.tryParse(endpoint) : null;
        if (parsed == null ||
            parsed.scheme != 'https' ||
            parsed.host != 'auth.x.ai' ||
            parsed.userInfo.isNotEmpty ||
            parsed.hasQuery ||
            parsed.hasFragment) {
          throw const AiGatewayOAuthException();
        }
        revocationEndpoint = parsed;
        body = {
          'client_id': LlmOAuthTokenClient.xaiClientId,
          'token': refreshToken,
          'token_type_hint': 'refresh_token',
        };
      } else if (account.connectorType == 'gemini' ||
          account.connectorType == 'aistudio') {
        revocationEndpoint = Uri.parse('https://oauth2.googleapis.com/revoke');
        body = {'token': refreshToken};
      } else {
        throw const AiGatewayOAuthException();
      }
      final response = await _dio.postUri<Object?>(
        revocationEndpoint,
        data: body,
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          validateStatus: (status) => status != null,
        ),
      );
      if ((response.statusCode ?? 0) < 200 ||
          (response.statusCode ?? 0) >= 300) {
        throw const AiGatewayOAuthException();
      }
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }

  Future<String> _openAiHostId() async {
    final preferences = _accounts.preferences;
    final existing = await preferences.getString(_hostIdPreferenceKey);
    if (existing != null && existing.trim().isNotEmpty) return existing;
    final created = 'urn:uuid:${const Uuid().v4()}';
    if (!await preferences.setString(_hostIdPreferenceKey, created)) {
      throw const AiGatewayOAuthException();
    }
    return created;
  }

  static String _devinAccountDisplayName(
    String fallback,
    Map<String, dynamic> bundle,
  ) {
    final name = bundle['user_name'];
    final email = bundle['email'];
    final identity = name is String && name.trim().isNotEmpty
        ? name.trim()
        : email is String && email.trim().isNotEmpty
            ? email.trim()
            : bundle['user_id'] is String
                ? bundle['user_id'] as String
                : fallback;
    return identity.startsWith('Devin') ? identity : 'Devin ($identity)';
  }

  Future<Map<String, dynamic>?> _existingOAuthBundle(
    AiGatewayAccount account,
  ) async {
    final raw = await _accounts.readCredential(account.id);
    if (raw == null) return null;
    try {
      return _decodeOAuthBundle(raw);
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _decodeOAuthBundle(String raw) {
    final value = jsonDecode(raw);
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const AiGatewayOAuthException();
  }

  static bool _isGoogleCloudProjectId(Object? value) =>
      value is String &&
      RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(value.trim());
}

class _LlmKimiCodeDeviceAuthorization
    implements AiGatewayOAuthDeviceAuthorization {
  final AiGatewayAccount _account;
  final LlmKimiDeviceCode _deviceCode;
  final String _deviceId;
  final LlmOAuthTokenClient _tokenClient;
  final _LlmGatewayAccountManagement _accountManagement;
  final CancelToken _cancelToken = CancelToken();
  bool _approvalReceived = false;
  final Completer<void> _approvalCompleter = Completer<void>();
  late final Future<AiGatewayAccount> _completed;

  _LlmKimiCodeDeviceAuthorization({
    required AiGatewayAccount account,
    required LlmKimiDeviceCode deviceCode,
    required String deviceId,
    required LlmOAuthTokenClient tokenClient,
    required _LlmGatewayAccountManagement accountManagement,
  })  : _account = account,
        _deviceCode = deviceCode,
        _deviceId = deviceId,
        _tokenClient = tokenClient,
        _accountManagement = accountManagement {
    _completed = _complete();
  }

  @override
  Uri get verificationUri => _deviceCode.verificationUri;

  @override
  Uri get verificationUriComplete => _deviceCode.verificationUriComplete;

  @override
  bool get hasCompleteVerificationUri =>
      _deviceCode.verificationUriComplete != _deviceCode.verificationUri;

  @override
  String get userCode => _deviceCode.userCode;

  @override
  DateTime? get expiresAt => null;

  @override
  bool get approvalReceived => _approvalReceived;

  @override
  Future<void> get approvalSignal => _approvalCompleter.future;

  void _markApprovalReceived() {
    _approvalReceived = true;
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete();
  }

  @override
  Future<AiGatewayAccount> get completed => _completed;

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('User cancelled');
  }

  Future<AiGatewayAccount> _complete() async {
    try {
      final tokenBundle = await _tokenClient.pollKimiDeviceAuthorization(
        deviceCode: _deviceCode,
        deviceId: _deviceId,
        cancelToken: _cancelToken,
      );
      if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
      _markApprovalReceived();
      final models = _account.models.isNotEmpty
          ? _account.models
          : [
              for (var index = 0; index < kPinnedKimiCodeModels.length; index++)
                AiGatewayUpstreamModel(
                  id: '${_account.id}:catalog:$index',
                  upstreamModelId: kPinnedKimiCodeModels[index],
                  displayName: kPinnedKimiCodeModels[index],
                  capabilities: const {'chat': true, 'streaming': true},
                  config: const {
                    'catalogSource':
                        'CLIProxyAPI@$kLlmConnectorReferenceRevision',
                  },
                ),
            ];
      return await _accountManagement.saveAuthorizedOAuthAccount(
        AiGatewayAccount(
          id: _account.id,
          connectorType: _account.connectorType,
          authType: _account.authType,
          displayName: _account.displayName,
          status: AiGatewayAccountStatus.ready,
          hasCredential: true,
          credentialRef: _account.credentialRef,
          endpointConfig: _account.endpointConfig,
          models: models,
          policy: _account.policy,
          usageByWindow: _account.usageByWindow,
          remainingQuota: _account.remainingQuota,
          quotaSignals: _account.quotaSignals,
        ),
        secret: jsonEncode(tokenBundle),
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }
}

class _LlmCursorOAuthAuthorization
    implements AiGatewayOAuthCursorAuthorization {
  final AiGatewayAccount _account;
  final LlmCursorOAuthSession _session;
  final LlmOAuthTokenClient _tokenClient;
  final _LlmGatewayAccountManagement _accountManagement;
  final CancelToken _cancelToken = CancelToken();
  late final Future<AiGatewayAccount> _completed;

  _LlmCursorOAuthAuthorization({
    required AiGatewayAccount account,
    required LlmCursorOAuthSession session,
    required LlmOAuthTokenClient tokenClient,
    required _LlmGatewayAccountManagement accountManagement,
  })  : _account = account,
        _session = session,
        _tokenClient = tokenClient,
        _accountManagement = accountManagement {
    _completed = _complete();
  }

  @override
  Uri get authorizationUri => _session.authorizationUri;

  @override
  Future<AiGatewayAccount> get completed => _completed;

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('User cancelled');
  }

  Future<AiGatewayAccount> _complete() async {
    try {
      while (!_session.isExpired()) {
        if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
        final credentials = await _tokenClient.pollCursorAuthorization(
          _session,
          cancelToken: _cancelToken,
        );
        if (credentials != null) {
          if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
          final models = _account.models.isNotEmpty
              ? _account.models
              : [
                  for (var index = 0;
                      index < kPinnedCursorModels.length;
                      index++)
                    AiGatewayUpstreamModel(
                      id: '${_account.id}:catalog:$index',
                      upstreamModelId: kPinnedCursorModels[index],
                      displayName: kPinnedCursorModels[index],
                      capabilities: const {
                        'chat': true,
                        'streaming': true,
                        'vision': true,
                      },
                      config: const {
                        'catalogSource': 'cursor_provider_registry',
                        'imageInputSupport':
                            'Inline PNG, JPEG, GIF, or WebP data only; maximum 12 images at 1 MiB each. Remote URLs and other image representations are unsupported.',
                      },
                    ),
                ];
          return await _accountManagement.saveAuthorizedOAuthAccount(
            AiGatewayAccount(
              id: _account.id,
              connectorType: 'cursor',
              authType: 'oauth',
              displayName: _account.displayName,
              status: AiGatewayAccountStatus.ready,
              hasCredential: true,
              credentialRef: _account.credentialRef,
              endpointConfig: _account.endpointConfig,
              models: models,
              policy: _account.policy,
              usageByWindow: _account.usageByWindow,
              remainingQuota: _account.remainingQuota,
              quotaSignals: _account.quotaSignals,
            ),
            secret: jsonEncode(credentials),
          );
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      throw const AiGatewayOAuthException();
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }
}

class _LlmKiloDeviceAuthorization
    implements AiGatewayOAuthDeviceAuthorization, InAppDeviceRedirect {
  @override
  bool Function(Uri)? get redirectHandler =>
      _infCode?.inApp == true ? _infCode!.handleRedirect : null;

  final AiGatewayAccount _account;
  final LlmKiloDeviceCode? _deviceCode;
  final VibeAuthorization? _vibe;
  final MiniMaxDeviceGrant? _miniMax;
  final FreebuffGrant? _freebuff;
  final QwenWorkGrant? _qwen;
  final InfCodeGrant? _infCode;
  final AmazonQDeviceGrant? _amazon;
  final CodexDeviceGrant? _codex;
  final LlmOAuthTokenClient _tokenClient;
  final _LlmGatewayAccountManagement _accountManagement;
  final CancelToken _cancelToken = CancelToken();
  bool _approvalReceived = false;
  final Completer<void> _approvalCompleter = Completer<void>();
  late final Future<AiGatewayAccount> _completed;

  _LlmKiloDeviceAuthorization({
    required AiGatewayAccount account,
    LlmKiloDeviceCode? deviceCode,
    VibeAuthorization? vibe,
    MiniMaxDeviceGrant? miniMax,
    FreebuffGrant? freebuff,
    QwenWorkGrant? qwen,
    InfCodeGrant? infCode,
    AmazonQDeviceGrant? amazon,
    CodexDeviceGrant? codex,
    required LlmOAuthTokenClient tokenClient,
    required _LlmGatewayAccountManagement accountManagement,
  })  : _account = account,
        _deviceCode = deviceCode,
        _vibe = vibe,
        _miniMax = miniMax,
        _freebuff = freebuff,
        _qwen = qwen,
        _infCode = infCode,
        _amazon = amazon,
        _codex = codex,
        _tokenClient = tokenClient,
        _accountManagement = accountManagement {
    _completed = _complete();
  }

  @override
  Uri get verificationUri =>
      _amazon?.login ??
      _codex?.login ??
      _infCode?.login ??
      _qwen?.login ??
      _freebuff?.verificationUri ??
      _miniMax?.verificationUri ??
      _vibe?.verificationUri ??
      _deviceCode!.verificationUri;

  @override
  Uri get verificationUriComplete =>
      _amazon?.login ??
      _codex?.login ??
      _infCode?.login ??
      _qwen?.login ??
      _freebuff?.verificationUri ??
      _miniMax?.verificationUriComplete ??
      _vibe?.verificationUri ??
      _deviceCode!.verificationUriComplete;

  @override
  bool get hasCompleteVerificationUri =>
      _infCode != null ||
      _qwen != null ||
      _freebuff != null ||
      _vibe != null ||
      verificationUriComplete != verificationUri;

  @override
  String get userCode =>
      _amazon?.userCode ??
      _codex?.userCode ??
      _miniMax?.userCode ??
      _deviceCode?.userCode ??
      '';

  @override
  DateTime? get expiresAt =>
      _amazon?.expiresAt ??
      _codex?.expiresAt ??
      _infCode?.expiresAt ??
      _qwen?.expiresAt ??
      _freebuff?.expiresAt ??
      _miniMax?.expiresAt ??
      _vibe?.expiresAt;

  @override
  bool get approvalReceived => _approvalReceived;

  @override
  Future<void> get approvalSignal => _approvalCompleter.future;

  void _markApprovalReceived() {
    _approvalReceived = true;
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete();
  }

  @override
  Future<AiGatewayAccount> get completed => _completed;

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('User cancelled');
  }

  Future<AiGatewayAccount> _complete() async {
    try {
      final amazon = await _amazon?.complete(_cancelToken);
      final tokenBundle = amazon != null
          ? amazon.bundle
          : _codex != null
              ? await _tokenClient.pollCodexDevice(_codex, _cancelToken)
              : _infCode != null
                  ? await _tokenClient.completeInfCode(_infCode, _cancelToken)
                  : _qwen != null
                      ? await _tokenClient.pollQwenWorkAuthorization(
                          _qwen, _cancelToken)
                      : _freebuff != null
                          ? await _tokenClient.pollFreebuffAuthorization(
                              _freebuff, _cancelToken)
                          : _miniMax != null
                              ? await _tokenClient.pollMiniMaxAuthorization(
                                  _miniMax, _cancelToken)
                              : _vibe != null
                                  ? await _tokenClient.pollVibeAuthorization(
                                      _vibe,
                                      cancelToken: _cancelToken)
                                  : await _tokenClient
                                      .pollKiloDeviceAuthorization(
                                      _deviceCode!,
                                      cancelToken: _cancelToken,
                                    );
      if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
      _markApprovalReceived();
      final defaults = _codex != null
          ? kPinnedCodexModels
          : _infCode != null
              ? infCodeModels
              : _qwen != null
                  ? (tokenBundle['qwork'] as Map).keys.cast<String>().toList()
                  : _freebuff != null
                      ? freebuffAgents.keys.toList()
                      : _miniMax != null
                          ? const ['MiniMax-M3.1-Flash', 'MiniMax-M3']
                          : _vibe != null
                              ? const ['mistral-vibe-cli-latest']
                              : _account.connectorType == 'megabrain'
                                  ? const ['mb-auto/free']
                                  : kPinnedKiloCodeModels;
      final models = amazon != null
          ? AmazonQConnector.authorizedModels(
              _account.id,
              amazon.models,
              _account.models.map(_legacyModel),
            ).map(_gatewayModel).toList()
          : _account.models.isNotEmpty && _account.connectorType == 'kilocode'
              ? _account.models
              : [
                  for (var index = 0; index < defaults.length; index++)
                    AiGatewayUpstreamModel(
                      id: '${_account.id}:catalog:$index',
                      upstreamModelId: defaults[index],
                      displayName: defaults[index],
                      capabilities: const {'chat': true, 'streaming': true},
                      config: const {
                        'catalogSource': 'provider_model_registry'
                      },
                    ),
                ];
      return await _accountManagement.saveAuthorizedOAuthAccount(
        AiGatewayAccount(
          id: _account.id,
          connectorType: _account.connectorType,
          authType: _account.authType,
          displayName: _account.displayName,
          status: AiGatewayAccountStatus.ready,
          hasCredential: true,
          credentialRef: _account.credentialRef,
          endpointConfig: _account.endpointConfig,
          models: models,
          policy: _account.policy,
          usageByWindow: _account.usageByWindow,
          remainingQuota: _account.remainingQuota,
          quotaSignals: _account.quotaSignals,
        ),
        secret: jsonEncode(tokenBundle),
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }
}

class _LlmMetaMuseDeviceAuthorization
    implements AiGatewayOAuthDeviceAuthorization {
  final AiGatewayAccount _account;
  final LlmMetaMuseDeviceCode _deviceCode;
  final String? _expectedEmail;
  final LlmOAuthTokenClient _tokenClient;
  final LlmAccountConnectorService _accounts;
  final _LlmGatewayAccountManagement _accountManagement;
  final CancelToken _cancelToken = CancelToken();
  bool _approvalReceived = false;
  final Completer<void> _approvalCompleter = Completer<void>();
  final DateTime _startedAt = DateTime.now();
  late final Future<AiGatewayAccount> _completed;

  _LlmMetaMuseDeviceAuthorization({
    required AiGatewayAccount account,
    required LlmMetaMuseDeviceCode deviceCode,
    required String? expectedEmail,
    required LlmOAuthTokenClient tokenClient,
    required LlmAccountConnectorService accounts,
    required _LlmGatewayAccountManagement accountManagement,
  })  : _account = account,
        _deviceCode = deviceCode,
        _expectedEmail = expectedEmail,
        _tokenClient = tokenClient,
        _accounts = accounts,
        _accountManagement = accountManagement {
    _completed = _complete();
  }

  @override
  Uri get verificationUri => _deviceCode.verificationUri;

  @override
  Uri get verificationUriComplete => _deviceCode.verificationUriComplete;

  @override
  bool get hasCompleteVerificationUri =>
      _deviceCode.verificationUriComplete != _deviceCode.verificationUri;

  @override
  String get userCode => _deviceCode.userCode;

  @override
  DateTime get expiresAt => _startedAt.add(_deviceCode.expiresIn);

  @override
  bool get approvalReceived => _approvalReceived;

  @override
  Future<void> get approvalSignal => _approvalCompleter.future;

  void _markApprovalReceived() {
    _approvalReceived = true;
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete();
  }

  @override
  Future<AiGatewayAccount> get completed => _completed;

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('User cancelled');
  }

  Future<AiGatewayAccount> _complete() async {
    try {
      final tokenBundle = await _tokenClient.pollMetaMuseDeviceAuthorization(
        deviceCode: _deviceCode,
        onApproval: _markApprovalReceived,
        expectedEmail: _expectedEmail,
        cancelToken: _cancelToken,
      );
      if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
      _markApprovalReceived();
      final saved = await _accountManagement.saveAuthorizedOAuthAccount(
        AiGatewayAccount(
          id: _account.id,
          connectorType: _account.connectorType,
          authType: _account.authType,
          displayName: _account.displayName,
          status: AiGatewayAccountStatus.ready,
          hasCredential: true,
          credentialRef: _account.credentialRef,
          endpointConfig: _account.endpointConfig,
          // Muse access is account-specific; publish only the authenticated
          // model list populated below, never the pinned superset.
          models: const [],
          policy: _account.policy,
          usageByWindow: _account.usageByWindow,
          remainingQuota: _account.remainingQuota,
          quotaSignals: _account.quotaSignals,
        ),
        secret: jsonEncode(tokenBundle),
      );
      try {
        final models = await _accounts.discoverModels(
          _legacyAccount(saved),
          refreshRemote: true,
        );
        return await _accountManagement.saveAccount(
          AiGatewayAccount(
            id: saved.id,
            connectorType: saved.connectorType,
            authType: saved.authType,
            displayName: saved.displayName,
            status: AiGatewayAccountStatus.ready,
            hasCredential: true,
            credentialRef: saved.credentialRef,
            endpointConfig: saved.endpointConfig,
            models: [for (final model in models) _gatewayModel(model)],
            policy: saved.policy,
            usageByWindow: saved.usageByWindow,
            remainingQuota: saved.remainingQuota,
            quotaSignals: saved.quotaSignals,
          ),
        );
      } catch (_) {
        // Keep the secure account. The editor can retry entitlement discovery.
        return saved;
      }
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }
}

class _LlmGithubDeviceAuthorization
    implements AiGatewayOAuthDeviceAuthorization {
  final AiGatewayAccount _account;
  final LlmGithubDeviceCode _deviceCode;
  final String? _expectedUserId;
  final String? _machineId;
  final LlmOAuthTokenClient _tokenClient;
  final LlmAccountConnectorService _accounts;
  final _LlmGatewayAccountManagement _accountManagement;
  final CancelToken _cancelToken = CancelToken();
  bool _approvalReceived = false;
  final Completer<void> _approvalCompleter = Completer<void>();
  final DateTime _startedAt = DateTime.now();
  late final Future<AiGatewayAccount> _completed;

  _LlmGithubDeviceAuthorization({
    required AiGatewayAccount account,
    required LlmGithubDeviceCode deviceCode,
    required String? expectedUserId,
    required String? machineId,
    required LlmOAuthTokenClient tokenClient,
    required LlmAccountConnectorService accounts,
    required _LlmGatewayAccountManagement accountManagement,
  })  : _account = account,
        _deviceCode = deviceCode,
        _expectedUserId = expectedUserId,
        _machineId = machineId,
        _tokenClient = tokenClient,
        _accounts = accounts,
        _accountManagement = accountManagement {
    _completed = _complete();
  }

  @override
  Uri get verificationUri => _deviceCode.verificationUri;
  @override
  Uri get verificationUriComplete => _deviceCode.verificationUriComplete;

  @override
  bool get hasCompleteVerificationUri => _deviceCode.hasCompleteVerificationUri;
  @override
  String get userCode => _deviceCode.userCode;

  @override
  DateTime get expiresAt => _startedAt.add(_deviceCode.expiresIn);

  @override
  bool get approvalReceived => _approvalReceived;

  @override
  Future<void> get approvalSignal => _approvalCompleter.future;

  void _markApprovalReceived() {
    _approvalReceived = true;
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete();
  }

  @override
  Future<AiGatewayAccount> get completed => _completed;
  @override
  void cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('User cancelled');
  }

  Future<AiGatewayAccount> _complete() async {
    try {
      final bundle = await _tokenClient.pollGithubDeviceAuthorization(
        connectorType: _account.connectorType,
        deviceCode: _deviceCode,
        onApproval: _markApprovalReceived,
        enterpriseUrl: _account.endpointConfig['gheUrl'] as String?,
        clientId: _account.endpointConfig['copilotClientId'] as String?,
        cancelToken: _cancelToken,
      );
      if (_cancelToken.isCancelled ||
          _expectedUserId != null &&
              _expectedUserId != bundle['github_user_id']?.toString()) {
        throw const AiGatewayOAuthException();
      }
      _markApprovalReceived();
      bundle['copilot_machine_id'] = _machineId ?? const Uuid().v4();
      var models = <AiGatewayUpstreamModel>[];
      final temporaryId = '${_account.id}:discovery:${const Uuid().v4()}';
      try {
        final temporary = await _accountManagement.saveAuthorizedOAuthAccount(
          AiGatewayAccount(
            id: temporaryId,
            connectorType: _account.connectorType,
            authType: 'oauth',
            displayName: _account.displayName,
            status: AiGatewayAccountStatus.ready,
            hasCredential: true,
            endpointConfig: _account.endpointConfig,
            models: const [],
          ),
          secret: jsonEncode(bundle),
        );
        final discovered = await _accounts.discoverModels(
          _legacyAccount(temporary),
          refreshRemote: true,
        );
        models = [for (final model in discovered) _gatewayModel(model)];
      } finally {
        await _accountManagement.deleteAccount(temporaryId);
      }
      if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
      return await _accountManagement.saveAuthorizedOAuthAccount(
        AiGatewayAccount(
          id: _account.id,
          connectorType: _account.connectorType,
          authType: 'oauth',
          displayName: _account.displayName,
          status: AiGatewayAccountStatus.ready,
          hasCredential: true,
          credentialRef: _account.credentialRef,
          endpointConfig: _account.endpointConfig,
          models: models,
          policy: _account.policy,
          usageByWindow: _account.usageByWindow,
          remainingQuota: _account.remainingQuota,
          quotaSignals: _account.quotaSignals,
        ),
        secret: jsonEncode(bundle),
      );
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }
}

class _LlmTencentDeviceAuthorization
    implements AiGatewayOAuthDeviceAuthorization {
  final AiGatewayAccount _account;
  final LlmTencentDeviceCode _deviceCode;
  final LlmOAuthTokenClient _tokenClient;
  final LlmAccountConnectorService _accounts;
  final _LlmGatewayAccountManagement _accountManagement;
  final CancelToken _cancelToken = CancelToken();
  bool _approvalReceived = false;
  final Completer<void> _approvalCompleter = Completer<void>();
  late final Future<AiGatewayAccount> _completed;

  _LlmTencentDeviceAuthorization({
    required AiGatewayAccount account,
    required LlmTencentDeviceCode deviceCode,
    required LlmOAuthTokenClient tokenClient,
    required LlmAccountConnectorService accounts,
    required _LlmGatewayAccountManagement accountManagement,
  })  : _account = account,
        _deviceCode = deviceCode,
        _tokenClient = tokenClient,
        _accounts = accounts,
        _accountManagement = accountManagement {
    _completed = _complete();
  }

  @override
  Uri get verificationUri => _deviceCode.verificationUri;
  @override
  Uri get verificationUriComplete => _deviceCode.verificationUriComplete;

  @override
  bool get hasCompleteVerificationUri =>
      _deviceCode.verificationUriComplete != _deviceCode.verificationUri;
  @override
  String get userCode => _deviceCode.userCode;

  @override
  DateTime? get expiresAt => null;

  @override
  bool get approvalReceived => _approvalReceived;

  @override
  Future<void> get approvalSignal => _approvalCompleter.future;

  void _markApprovalReceived() {
    _approvalReceived = true;
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete();
  }

  @override
  Future<AiGatewayAccount> get completed => _completed;
  @override
  void cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('User cancelled');
  }

  Future<AiGatewayAccount> _complete() async {
    try {
      final bundle = await _tokenClient.pollTencentDeviceAuthorization(
        connectorType: _account.connectorType,
        deviceCode: _deviceCode,
        cancelToken: _cancelToken,
      );
      if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
      _markApprovalReceived();
      var models = _account.models;
      if (_account.connectorType == 'workbuddy') {
        final temporaryId = '${_account.id}:discovery:${const Uuid().v4()}';
        try {
          final temporary = await _accountManagement.saveAuthorizedOAuthAccount(
            AiGatewayAccount(
              id: temporaryId,
              connectorType: _account.connectorType,
              authType: _account.authType,
              displayName: _account.displayName,
              status: AiGatewayAccountStatus.ready,
              hasCredential: true,
              endpointConfig: _account.endpointConfig,
              models: const [],
            ),
            secret: jsonEncode(bundle),
          );
          if (_cancelToken.isCancelled) {
            throw const AiGatewayOAuthException();
          }
          try {
            final discovered = await _accounts.discoverModels(
              _legacyAccount(temporary),
              refreshRemote: true,
            );
            if (_cancelToken.isCancelled) {
              throw const AiGatewayOAuthException();
            }
            models = [for (final model in discovered) _gatewayModel(model)];
          } catch (_) {
            if (_cancelToken.isCancelled) {
              throw const AiGatewayOAuthException();
            }
            models = const [];
          }
        } finally {
          await _accountManagement.deleteAccount(temporaryId);
        }
      } else {
        final catalog = _account.connectorType == 'codebuddy-cn'
            ? kPinnedCodeBuddyCnModels
            : kPinnedCodeBuddyIntlModels;
        models = [
          for (var i = 0; i < catalog.length; i++)
            AiGatewayUpstreamModel(
              id: '${_account.id}:catalog:$i',
              upstreamModelId: catalog[i],
              displayName: catalog[i],
              capabilities: _tencentCatalogCapabilities(
                _account.connectorType,
                catalog[i],
              ),
              config: const {'catalogSource': 'OmniRoute pinned registry'},
            ),
        ];
      }
      if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
      final saved = await _accountManagement.saveAuthorizedOAuthAccount(
        AiGatewayAccount(
          id: _account.id,
          connectorType: _account.connectorType,
          authType: _account.authType,
          displayName: _account.displayName,
          status: AiGatewayAccountStatus.ready,
          hasCredential: true,
          credentialRef: _account.credentialRef,
          endpointConfig: _account.endpointConfig,
          models: models,
          policy: _account.policy,
          usageByWindow: _account.usageByWindow,
          remainingQuota: _account.remainingQuota,
          quotaSignals: _account.quotaSignals,
        ),
        secret: jsonEncode(bundle),
      );
      return saved;
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }
}

Map<String, Object?> _tencentCatalogCapabilities(
  String connectorType,
  String modelId,
) {
  final vision = connectorType == 'codebuddy-cn'
      ? const {
          'glm-5v-turbo',
          'minimax-m3',
          'minimax-m2.7',
          'kimi-k2.7',
          'kimi-k2.6',
          'kimi-k2.5',
          'hy3-preview',
          'hy3',
          'deepseek-v4-pro',
          'deepseek-v4-flash',
        }
      : const {
          'hy4-preview',
          'hy3',
          'gemini-3.5-flash',
          'glm-5v-turbo',
          'minimax-m3',
          'kimi-k3',
          'kimi-k2.7',
          'kimi-k2.6',
          'deepseek-v4.1-flash',
        };
  return {
    'chat': true,
    'streaming': true,
    'reasoning': true,
    if (vision.contains(modelId)) 'vision': true,
  };
}

class _LlmXaiDeviceAuthorization implements AiGatewayOAuthDeviceAuthorization {
  final AiGatewayAccount _account;
  final LlmXaiDeviceCode _deviceCode;
  final String? _expectedSubject;
  final LlmOAuthTokenClient _tokenClient;
  final LlmAccountConnectorService _accounts;
  final _LlmGatewayAccountManagement _accountManagement;
  final CancelToken _cancelToken = CancelToken();
  bool _approvalReceived = false;
  final Completer<void> _approvalCompleter = Completer<void>();
  final DateTime _startedAt = DateTime.now();
  late final Future<AiGatewayAccount> _completed;

  _LlmXaiDeviceAuthorization({
    required AiGatewayAccount account,
    required LlmXaiDeviceCode deviceCode,
    required String? expectedSubject,
    required LlmOAuthTokenClient tokenClient,
    required LlmAccountConnectorService accounts,
    required _LlmGatewayAccountManagement accountManagement,
  })  : _account = account,
        _deviceCode = deviceCode,
        _expectedSubject = expectedSubject,
        _tokenClient = tokenClient,
        _accounts = accounts,
        _accountManagement = accountManagement {
    _completed = _complete();
  }

  @override
  Uri get verificationUri => _deviceCode.verificationUri;

  @override
  Uri get verificationUriComplete => _deviceCode.verificationUriComplete;

  @override
  bool get hasCompleteVerificationUri =>
      _deviceCode.verificationUriComplete != _deviceCode.verificationUri;

  @override
  String get userCode => _deviceCode.userCode;

  @override
  DateTime get expiresAt => _startedAt.add(_deviceCode.expiresIn);

  @override
  bool get approvalReceived => _approvalReceived;

  @override
  Future<void> get approvalSignal => _approvalCompleter.future;

  void _markApprovalReceived() {
    _approvalReceived = true;
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete();
  }

  @override
  Future<AiGatewayAccount> get completed => _completed;

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) _cancelToken.cancel('User cancelled');
  }

  Future<AiGatewayAccount> _complete() async {
    try {
      final tokenBundle = await _tokenClient.pollXaiDeviceAuthorization(
        deviceCode: _deviceCode,
        onApproval: _markApprovalReceived,
        expectedSubject: _expectedSubject,
        cancelToken: _cancelToken,
      );
      if (_cancelToken.isCancelled) throw const AiGatewayOAuthException();
      _markApprovalReceived();
      var saved = await _accountManagement.saveAuthorizedOAuthAccount(
        AiGatewayAccount(
          id: _account.id,
          connectorType: _account.connectorType,
          authType: _account.authType,
          displayName: _account.displayName,
          status: AiGatewayAccountStatus.ready,
          hasCredential: true,
          credentialRef: _account.credentialRef,
          endpointConfig: _account.endpointConfig,
          models: _account.models,
          policy: _account.policy,
          usageByWindow: _account.usageByWindow,
          remainingQuota: _account.remainingQuota,
          quotaSignals: _account.quotaSignals,
        ),
        secret: jsonEncode(tokenBundle),
      );
      try {
        final models = await _accounts.discoverModels(
          LlmAccount(
            id: saved.id,
            connectorType: saved.connectorType,
            authType: saved.authType,
            displayName: saved.displayName,
            status: LlmAccountStatus.ready,
            credentialRef: saved.credentialRef,
            endpointConfig: saved.endpointConfig,
            policy: _legacyPolicy(saved.policy),
          ),
          refreshRemote: true,
        );
        saved = await _accountManagement.saveAccount(
          AiGatewayAccount(
            id: saved.id,
            connectorType: saved.connectorType,
            authType: saved.authType,
            displayName: saved.displayName,
            status: AiGatewayAccountStatus.ready,
            hasCredential: true,
            credentialRef: saved.credentialRef,
            endpointConfig: saved.endpointConfig,
            models: [
              for (final model in models)
                AiGatewayUpstreamModel(
                  id: model.id,
                  upstreamModelId: model.upstreamModelId,
                  displayName: model.displayName,
                  capabilities: model.capabilities,
                  config: model.config,
                ),
            ],
            policy: saved.policy,
            usageByWindow: saved.usageByWindow,
            remainingQuota: saved.remainingQuota,
            quotaSignals: saved.quotaSignals,
          ),
        );
      } catch (_) {
        // Preserve the secure OAuth account; model discovery can be retried
        // from the account editor without exposing credentials.
      }
      return saved;
    } catch (_) {
      throw const AiGatewayOAuthException();
    }
  }
}

class LlmChatRouteDiagnostic {
  final String groupId;
  final String localModelId;
  final String? selectedAccountId;
  final List<AiGatewayRouteDecision> decisions;
  final bool requestSucceeded;
  final DateTime recordedAt;

  LlmChatRouteDiagnostic({
    required this.groupId,
    required this.localModelId,
    this.selectedAccountId,
    required Iterable<AiGatewayRouteDecision> decisions,
    this.requestSucceeded = false,
    DateTime? recordedAt,
  })  : decisions = List.unmodifiable(decisions),
        recordedAt = (recordedAt ?? DateTime.now()).toUtc();
}

class LlmChatRouteDiagnostics {
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static final Map<String, LlmChatRouteDiagnostic> _latest = {};

  static LlmChatRouteDiagnostic? latestForGroup(String groupId) =>
      _latest[groupId];

  static void record({
    required String groupId,
    required String localModelId,
    String? selectedAccountId,
    required Iterable<AiGatewayRouteDecision> decisions,
    bool requestSucceeded = false,
  }) {
    _latest[groupId] = LlmChatRouteDiagnostic(
      groupId: groupId,
      localModelId: localModelId,
      selectedAccountId: selectedAccountId,
      decisions: decisions,
      requestSucceeded: requestSucceeded,
    );
    revision.value++;
  }
}

String llmRouteDecisionLabel(String reason) => switch (reason) {
      'session_affinity' => '沿用此对话最近成功的账号',
      'session_affinity_persistence_failed' => '本次账号连续性未能保存',
      'explicit_account_selection' => '按用户选择的账号路由',
      'selected_account_outside_group' => '所选账号不属于当前模型组',
      'conversation_id_invalid' => '对话标识无效，未使用会话亲和',
      'model_group_missing' => '没有找到此模型的稳定模型组',
      'model_group_ambiguous' => '此模型同时关联多个模型组',
      'connector_protocol_incompatible' => '连接器协议不适用于此聊天模型',
      'connection_unknown' => '连接状态未知',
      'account_missing' => '账号已删除',
      'account_id_invalid' => '账号标识无效',
      'account_unavailable' => '账号已暂停或需要重新认证',
      'model_mapping_mismatch' => '账号没有映射到所选模型',
      'model_not_mapped' => '账号中找不到对应的上游模型',
      'capability_mismatch' => '账号模型不支持此请求所需能力',
      'fallback_scope' => '回退范围不允许切换到此连接器',
      'cooldown' => '账号仍在故障冷却期',
      'concurrency_limit' => '账号或模型组已达到并发上限',
      'balance_unknown_or_incomparable' => '额度未知或计量单位不可比较',
      'balance_at_or_below_reserve' => '余额已达到或低于保留线',
      'usage_unknown' => '使用量未知，无法判断限制',
      'reserve_balance_unknown' => '剩余额度未知，无法判断保留线',
      'reserve_unit_unknown_or_incomparable' => '保留线计量单位未知或不可比较',
      'reserve_total_unknown_or_incomparable' => '额度总量未知或不可比较',
      'reserve_total_unknown' => '额度总量未知，无法计算保留线',
      'reserve_usage_estimate_unknown' => '请求用量估算未知，无法判断保留线',
      'reserve_in_flight_usage_unknown' => '进行中的请求用量未知，无法判断保留线',
      'reserve_floor_reached' => '剩余额度低于保留线',
      'usage_ceiling_reached' => '已达到使用上限',
      'usage_ceiling_total_unknown' => '使用总额未知，无法判断上限',
      'usage_unit_mismatch' => '使用量计量单位不匹配',
      'usage_source_mismatch' => '使用量与额度数据来源不匹配',
      'usage_in_flight_unknown' => '进行中的请求用量未知，无法判断上限',
      'usage_estimate_unknown' => '请求用量估算未知，无法判断上限',
      'invalid_window_timezone' => '额度窗口时区配置无效',
      'reserve_floor' => '剩余额度低于保留线',
      'usage_ceiling' => '已达到使用上限',
      'request_authentication' => '上游拒绝了认证',
      'request_quotaExhausted' => '上游报告额度耗尽',
      'request_rateLimited' => '上游限流',
      'request_connection' => '连接上游失败',
      'request_server' => '上游服务错误',
      'request_invalidRequest' => '上游拒绝了请求参数',
      'request_cancelled' => '请求已取消',
      'request_other' => '上游请求失败',
      _ => '账号未被选择：$reason',
    };

class _LlmGatewayAccountManagement implements AiGatewayAccountManagement {
  final LlmAccountConnectorService _accounts;

  const _LlmGatewayAccountManagement(this._accounts);

  @override
  Future<List<AiGatewayAccount>> listAccounts() async =>
      (await _accounts.listAccounts()).map(_gatewayAccount).toList();

  @override
  Future<List<AiGatewayModelGroup>> listModelGroups() async =>
      (await _accounts.listModelGroups()).map(_gatewayModelGroup).toList();

  @override
  Future<AiGatewayAccount> saveAccount(
    AiGatewayAccount account, {
    Map<String, int> cookieDeadlines = const {},
    String? secret,
    bool traeCallbackIssued = false,
    bool confirmSharedCredentialRotation = false,
  }) async {
    final existing = (await _accounts.listAccounts())
        .where((item) => item.id == account.id)
        .firstOrNull;
    if (LlmConnectorRegistry.canonicalId(account.connectorType) == 'claude' &&
        account.authType == 'setup_token' &&
        (existing?.authType != 'setup_token' ||
            LlmConnectorRegistry.canonicalId(existing!.connectorType) !=
                'claude' ||
            secret != null)) {
      throw const AiGatewayOAuthException();
    }
    if (account.authType == 'oauth') {
      final alreadyOAuthForConnector = existing?.authType == 'oauth' &&
          existing?.connectorType == account.connectorType;
      if (!alreadyOAuthForConnector || secret != null) {
        throw const AiGatewayOAuthException();
      }
    }
    final saved = await _accounts.saveAccount(
      _legacyAccount(account, credentialRef: existing?.credentialRef),
      secret: secret,
      cookieDeadlines: cookieDeadlines,
      traeCallbackIssued: traeCallbackIssued,
      confirmSharedCredentialRotation: confirmSharedCredentialRotation,
    );
    return _gatewayAccount(saved);
  }

  @override
  Future<AiGatewayAccount> linkCredentialReference({
    required String accountId,
    required String credentialRef,
    required bool allowDifferentOrigin,
  }) async =>
      _gatewayAccount(await _accounts.linkCredentialReference(
        accountId,
        credentialRef,
        allowDifferentOrigin: allowDifferentOrigin,
      ));

  @override
  Future<AiGatewayAccount> createAccountWithCredentialReference({
    required AiGatewayAccount account,
    required String credentialRef,
    required bool allowDifferentOrigin,
  }) async =>
      _gatewayAccount(await _accounts.createAccountWithCredentialReference(
        _legacyAccount(account),
        credentialRef,
        allowDifferentOrigin: allowDifferentOrigin,
      ));

  Future<AiGatewayAccount> saveAuthorizedOAuthAccount(
    AiGatewayAccount account, {
    required String secret,
  }) async {
    if (account.authType != 'oauth' ||
        secret.isEmpty ||
        !LlmOAuthProviderPolicy.forProvider(account.connectorType).supported) {
      throw const AiGatewayOAuthException();
    }
    final existing = (await _accounts.listAccounts())
        .where((item) => item.id == account.id)
        .firstOrNull;
    final saved = await _accounts.saveAccount(
      _legacyAccount(account, credentialRef: existing?.credentialRef),
      secret: secret,
    );
    return _gatewayAccount(saved);
  }

  @override
  Future<void> deleteAccount(String accountId) =>
      _accounts.deleteAccount(accountId);

  @override
  Future<void> saveModelGroup(AiGatewayModelGroup group) async {
    await _accounts.saveModelGroup(_legacyModelGroup(group));
  }

  @override
  Future<void> deleteModelGroup(String groupId) =>
      _accounts.deleteModelGroup(groupId);

  @override
  Future<void> recordQuotaObservation({
    required String accountId,
    required AiGatewayMetricObservation remainingQuota,
    required Map<String, AiGatewayMetricObservation> quotaSignals,
  }) =>
      _accounts.recordQuotaObservation(
        accountId: accountId,
        remainingQuota: _llmMetricObservation(remainingQuota),
        quotaSignals: {
          for (final entry in quotaSignals.entries)
            entry.key: _llmMetricObservation(entry.value),
        },
      );
}

class _LlmGatewayProviderCatalog implements AiGatewayProviderCatalog {
  @override
  Iterable<AiGatewayProviderDefinition> get providers =>
      LlmConnectorRegistry.all.map(
        (connector) => AiGatewayProviderDefinition(
          id: connector.id,
          displayName: connector.displayName,
          supportedAuthTypes: Set.unmodifiable(connector.authTypes),
          capabilities:
              LlmConnectorRegistry.chatAdapterEndpointType(connector.id) == null
                  ? const {}
                  : const {'chat'},
          supportsChatAdapter:
              LlmConnectorRegistry.chatAdapterEndpointType(connector.id) !=
                  null,
          chatProtocolId: LlmConnectorRegistry.chatAdapterEndpointType(
            connector.id,
          ),
          authTypeLimitations: _oauthLimitations(connector),
        ),
      );

  @override
  AiGatewayProviderDefinition? findProvider(String providerId) {
    final connector = LlmConnectorRegistry.find(providerId);
    if (connector == null) return null;
    final supportsChatAdapter =
        LlmConnectorRegistry.chatAdapterEndpointType(connector.id) != null;
    return AiGatewayProviderDefinition(
      id: connector.id,
      displayName: connector.displayName,
      supportedAuthTypes: Set.unmodifiable(connector.authTypes),
      capabilities: supportsChatAdapter ? const {'chat'} : const {},
      supportsChatAdapter: supportsChatAdapter,
      chatProtocolId: LlmConnectorRegistry.chatAdapterEndpointType(
        connector.id,
      ),
      authTypeLimitations: _oauthLimitations(connector),
    );
  }

  static Map<String, String> _oauthLimitations(
    LlmConnectorDefinition connector,
  ) {
    final policy = LlmOAuthProviderPolicy.forProvider(connector.id);
    return {
      if (!policy.supported) 'oauth': policy.reason!,
      if (LlmConnectorRegistry.canonicalId(connector.id) == 'claude')
        'setup_token': policy.reason!,
    };
  }
}

class _LlmGatewayModelDiscovery
    implements AiGatewayModelDiscovery, AiGatewayApiKeyConnectionTester {
  final LlmAccountConnectorService _accounts;
  final CodexAppServerService _codexAppServer;
  final GoogleCliService _googleCli;
  final ClaudeCliService _claudeCli;
  final ZcodeCliService _zcodeCli;

  const _LlmGatewayModelDiscovery(
    this._accounts,
    this._codexAppServer,
    this._googleCli,
    this._claudeCli,
    this._zcodeCli,
  );

  @override
  Future<void> testConnection(AiGatewayAccount account) async {
    if (account.connectorType == 'openai-compatibility' &&
        isGatewayPreset(account.endpointConfig['providerPresetId'])) {
      await discoverModels(account, refreshRemote: true);
      return;
    }
    if (account.connectorType == 'agy-cli') {
      if (!await _googleCli.signedIn()) {
        throw AiGatewayExecutionException(
            kind: AiGatewayFailureKind.authenticationRequired);
      }
      return;
    }
    if (account.connectorType == 'gemini-cli') {
      return _googleCli.checkInstallation();
    }
    if (account.connectorType == 'claude-cli') {
      if (!await _claudeCli.signedIn()) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.authenticationRequired,
          code: 'claude_cli_authenticationRequired',
        );
      }
      return;
    }
    if (account.connectorType == 'zcode-cli') {
      if (account.authType != 'none' || account.hasCredential) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          code: 'unsupported_capability',
        );
      }
      final result = await _zcodeCli.status();
      if (result.status != ZcodeServerStatus.ready) {
        throw AiGatewayExecutionException(
          kind: result.status == ZcodeServerStatus.signedOut
              ? AiGatewayFailureKind.authenticationRequired
              : result.status == ZcodeServerStatus.noEnabledCodingPlanModel
                  ? AiGatewayFailureKind.request
                  : AiGatewayFailureKind.transportUnavailable,
          code: 'zcode_${result.code}',
        );
      }
      return;
    }
    if (account.connectorType == 'codex-app-server') {
      if (account.authType != 'none' || account.hasCredential) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          code: 'unsupported_capability',
        );
      }
      final result = await _codexAppServer.status();
      if (result.status != CodexAppServerStatus.authenticated) {
        throw AiGatewayExecutionException(
          kind: switch (result.status) {
            CodexAppServerStatus.signedOut =>
              AiGatewayFailureKind.authenticationRequired,
            CodexAppServerStatus.unavailable ||
            CodexAppServerStatus.unknown =>
              AiGatewayFailureKind.transportUnavailable,
            CodexAppServerStatus.authenticated => AiGatewayFailureKind.request,
          },
          code: result.code,
        );
      }
      return;
    }
    if (account.connectorType != 'auggie' || account.authType != 'none') {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.request,
        code: 'unsupported_capability',
      );
    }
    try {
      await _accounts.testAuggieCliConnection(_legacyAccount(account));
    } on AuggieCliException catch (error) {
      throw AiGatewayExecutionException(
        kind: error.code == 'desktop_only'
            ? AiGatewayFailureKind.transportUnavailable
            : AiGatewayFailureKind.request,
        code: error.code,
      );
    } catch (_) {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.transportUnavailable,
      );
    }
  }

  @override
  bool supportsApiKeyDraftConnection(AiGatewayAccount account) =>
      _accounts.supportsApiKeyConnectionTest(_legacyAccount(account));

  @override
  Future<void> testApiKeyDraftConnection(
    AiGatewayAccount account, {
    String? apiKey,
  }) async {
    final legacy = _legacyAccount(account);
    if (!supportsApiKeyDraftConnection(account)) {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.request,
        code: 'unsupported_capability',
      );
    }
    try {
      await _accounts.testApiKeyConnection(legacy, apiKey: apiKey);
    } catch (_) {
      // The connector-service exception intentionally carries no transport or
      // credential details across the Gateway boundary.
      throw AiGatewayExecutionException(kind: AiGatewayFailureKind.request);
    }
  }

  @override
  Future<List<AiGatewayUpstreamModel>> discoverModels(
    AiGatewayAccount account, {
    bool refreshRemote = false,
  }) async {
    if (account.connectorType == 'zcode-cli') {
      if (account.authType != 'none' || account.hasCredential) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          code: 'unsupported_capability',
        );
      }
      final models = await _zcodeCli.discoverModels();
      return [
        for (final model in models)
          AiGatewayUpstreamModel(
            id: '${account.id}:zcode:${model.id}',
            upstreamModelId: model.id,
            displayName: model.displayName,
            capabilities: {
              'chat': true,
              'streaming': true,
              'reasoning': true,
              'tools': true,
              'vision': model.supportsVision,
              'audio': false,
              'contextLength': model.contextLength,
              'supportedApiProtocols': ['openai.chat_completions'],
            },
            config: const {
              'catalogSource': 'native_zcode_registry',
              'availability': 'enabled',
            },
          ),
      ];
    }
    return (await _accounts.discoverModels(
      _legacyAccount(account),
      refreshRemote: refreshRemote,
    ))
        .map(_gatewayModel)
        .toList(growable: false);
  }

  @override
  Future<List<AiGatewayUpstreamModel>> discoverGroupModels({
    required String groupId,
    required String localModelId,
    Set<String> requiredCapabilities = const {},
    bool refreshRemote = false,
  }) async {
    final groups = await _accounts.listModelGroups();
    final group = groups.where((item) => item.id == groupId).firstOrNull;
    if (group == null) return const [];
    final accounts = {
      for (final account in await _accounts.listAccounts()) account.id: account,
    };
    final models = <AiGatewayUpstreamModel>[];
    for (final member in group.members.where(
      (item) => (item.localModelId ?? group.id) == localModelId,
    )) {
      final account = accounts[member.accountId];
      if (account == null || account.status != LlmAccountStatus.ready) continue;
      final definition = LlmConnectorRegistry.find(account.connectorType);
      if (definition == null ||
          LlmConnectorRegistry.chatAdapterEndpointType(account.connectorType) ==
              null ||
          !LlmConnectorRegistry.isChatAdapterAuthTypeSupported(
            account.connectorType,
            account.authType,
          )) {
        continue;
      }
      final discovered = await _accounts.discoverModels(
        account,
        refreshRemote: refreshRemote,
      );
      final model = discovered
          .where((item) => item.upstreamModelId == member.upstreamModelId)
          .firstOrNull;
      if (model == null ||
          !LlmConnectorRegistry.isConversationalModel(
            model.upstreamModelId,
            model.capabilities,
          ) ||
          !_hasRequiredModelCapabilities(
            model.capabilities,
            requiredCapabilities,
            definition.protocol,
          )) {
        continue;
      }
      models.add(_gatewayModel(model));
    }
    return List.unmodifiable(models);
  }
}

bool _hasRequiredModelCapabilities(
  Map<String, dynamic> capabilities,
  Set<String> required,
  LlmNativeProtocol protocol,
) {
  const streamingProtocols = {
    LlmNativeProtocol.openAIResponses,
    LlmNativeProtocol.anthropicMessages,
    LlmNativeProtocol.geminiGenerateContent,
    LlmNativeProtocol.geminiInteractions,
    LlmNativeProtocol.openAIChatCompletions,
    LlmNativeProtocol.kiloCodeChatCompletions,
    LlmNativeProtocol.ollamaChat,
    LlmNativeProtocol.oneMinAiChat,
    LlmNativeProtocol.kimiChatCompletions,
    LlmNativeProtocol.xaiResponses,
    LlmNativeProtocol.grokBuildResponses,
    LlmNativeProtocol.xaiOAuthResponses,
    LlmNativeProtocol.metaResponses,
    LlmNativeProtocol.devinCliAcp,
    LlmNativeProtocol.auggieCli,
    LlmNativeProtocol.zcodeCli,
  };
  for (final capability in required) {
    final explicitlyEnabled = capabilities[capability] == true;
    final explicitlyDisabled =
        capabilities.containsKey(capability) && !explicitlyEnabled;
    final methods = capabilities['supportedGenerationMethods'];
    final chatMethodsExplicitlyUnsupported = capability == 'chat' &&
        methods is Iterable &&
        !methods.contains('generateContent') &&
        !methods.contains('streamGenerateContent');
    final inputModalities = capabilities['inputModalities'];
    final methodSupported = methods is Iterable &&
        switch (capability) {
          'chat' => methods.contains('generateContent') ||
              methods.contains('streamGenerateContent'),
          'streaming' => methods.contains('streamGenerateContent'),
          _ => false,
        };
    final modalitySupported = inputModalities is Iterable &&
        switch (capability) {
          'vision' => inputModalities.contains('image'),
          'audio' => inputModalities.contains('audio'),
          _ => false,
        };
    final protocolObserved = capability == 'chat' &&
            const {
              LlmNativeProtocol.openAIResponses,
              LlmNativeProtocol.anthropicMessages,
              LlmNativeProtocol.geminiGenerateContent,
              LlmNativeProtocol.geminiInteractions,
              LlmNativeProtocol.openAIChatCompletions,
              LlmNativeProtocol.ollamaChat,
              LlmNativeProtocol.oneMinAiChat,
              LlmNativeProtocol.kimiChatCompletions,
              LlmNativeProtocol.xaiResponses,
              LlmNativeProtocol.grokBuildResponses,
              LlmNativeProtocol.xaiOAuthResponses,
              LlmNativeProtocol.metaResponses,
              LlmNativeProtocol.devinCliAcp,
              LlmNativeProtocol.auggieCli,
              LlmNativeProtocol.zcodeCli,
              LlmNativeProtocol.bedrockConverse,
            }.contains(protocol) ||
        capability == 'streaming' && streamingProtocols.contains(protocol);
    final geminiMethodListOverridesProtocol = !explicitlyEnabled &&
        methods is Iterable &&
        const {
          LlmNativeProtocol.geminiGenerateContent,
          LlmNativeProtocol.geminiInteractions,
        }.contains(protocol) &&
        (capability == 'chat'
            ? !(methods.contains('generateContent') ||
                methods.contains('streamGenerateContent'))
            : capability == 'streaming' &&
                !methods.contains('streamGenerateContent'));
    if (explicitlyDisabled ||
        chatMethodsExplicitlyUnsupported ||
        geminiMethodListOverridesProtocol ||
        !explicitlyEnabled &&
            !methodSupported &&
            !modalitySupported &&
            !protocolObserved) {
      return false;
    }
  }
  return true;
}

class _LlmGatewayExecutor
    implements AiGatewayExecutor, AiGatewayRealtimeExecutor {
  final LlmConnectorHttpClient _client;
  final DevinCliAcpService _devinCliAcp;
  final QoderCliService _qoderCli;
  final AuggieCliService _auggieCli;
  final CodexAppServerService _codexAppServer;
  final GoogleCliService _googleCli;
  final ClaudeCliService _claudeCli;
  final ZcodeCliService _zcodeCli;

  const _LlmGatewayExecutor(
    this._client,
    this._devinCliAcp,
    this._qoderCli,
    this._auggieCli,
    this._codexAppServer,
    this._googleCli,
    this._claudeCli,
    this._zcodeCli,
  );

  @override
  Future<AiGatewayRealtimeSession> connectRealtime({
    required AiGatewayAccount account,
    required String modelId,
    CancelToken? cancelToken,
  }) async {
    try {
      return await _client.connectRealtime(
        account: account,
        modelId: modelId,
        cancelToken: cancelToken,
      );
    } on LlmConnectorHttpException catch (error) {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.request,
        statusCode: error.statusCode,
        code: error.code,
        headers: error.headers,
      );
    } on LlmConnectorRequestCancelled {
      throw AiGatewayExecutionException(kind: AiGatewayFailureKind.cancelled);
    } on AiGatewayRealtimeConnectionCancelled {
      throw AiGatewayExecutionException(kind: AiGatewayFailureKind.cancelled);
    } on AiGatewayRealtimeHandshakeFailure catch (error) {
      throw AiGatewayExecutionException(
        kind: error.statusCode == 401 || error.statusCode == 403
            ? AiGatewayFailureKind.authenticationRequired
            : AiGatewayFailureKind.request,
        statusCode: error.statusCode,
      );
    } on LlmConnectorAuthenticationRequired {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.authenticationRequired,
      );
    } catch (_) {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.transportUnavailable,
      );
    }
  }

  @override
  Future<AiGatewayResponse> request({
    required AiGatewayAccount account,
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
    if (account.connectorType == 'claude-cli' ||
        googleCliModels.containsKey(account.connectorType)) {
      if (account.authType != 'none' ||
          account.hasCredential ||
          account.endpointConfig.isNotEmpty) {
        throw AiGatewayExecutionException(kind: AiGatewayFailureKind.request);
      }
      if (account.connectorType != 'claude-cli') {
        return _googleCli.request(account.connectorType, modelId, body, stream,
            cancelToken, onRequestSent);
      }
      return _claudeCli.request(
          modelId, body, stream, cancelToken, onRequestSent);
    }
    if (account.connectorType == 'zcode-cli') {
      if (account.authType != 'none' || account.hasCredential) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          code: 'unsupported_capability',
        );
      }
      try {
        final response = await _zcodeCli.request(
          modelId: modelId,
          body: body is Map ? Map<String, dynamic>.from(body) : const {},
          stream: stream,
          cancelToken: cancelToken,
          onRequestSent: onRequestSent,
        );
        return AiGatewayResponse(
          statusCode: response.statusCode,
          headers: response.headers,
          body: response.body,
        );
      } on ZcodeCliException catch (error) {
        final kind = switch (error.code) {
          'cancelled' => AiGatewayFailureKind.cancelled,
          'signed_out' => AiGatewayFailureKind.authenticationRequired,
          'binary_missing' ||
          'server_unavailable' ||
          'hello_timeout' ||
          'startup_timeout' ||
          'model_service_not_ready' ||
          'protocol_error' =>
            AiGatewayFailureKind.transportUnavailable,
          _ => AiGatewayFailureKind.request,
        };
        throw AiGatewayExecutionException(
          kind: kind,
          statusCode: error.code == 'request_timeout' ? 504 : null,
          code: 'zcode_${error.code}',
        );
      } on ProcessException catch (error) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.transportUnavailable,
          code: error.errorCode == 2 || error.errorCode == -2
              ? 'zcode_binary_missing'
              : 'zcode_server_unavailable',
        );
      } catch (_) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.transportUnavailable,
          code: 'zcode_server_unavailable',
        );
      }
    }
    if (account.connectorType == 'codex-app-server') {
      if (account.authType != 'none' || account.hasCredential) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          code: 'unsupported_capability',
        );
      }
      try {
        final response = await _codexAppServer.request(
          body: body is Map ? Map<String, dynamic>.from(body) : const {},
          modelId: modelId,
          stream: stream,
          cancelToken: cancelToken,
        );
        return AiGatewayResponse(
          statusCode: response.statusCode,
          headers: {
            'content-type': [
              stream ? 'text/event-stream; charset=utf-8' : 'application/json',
            ],
          },
          body: response.body,
        );
      } on CodexAppServerUnsupportedRequest catch (error) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          code: error.code == 'desktop_only'
              ? 'codex_app_server_unavailable'
              : 'codex_app_server_unsupported_request',
        );
      } on ProcessException catch (error) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.transportUnavailable,
          code: error.errorCode == 2 || error.errorCode == -2
              ? 'codex_cli_not_installed'
              : 'codex_app_server_unavailable',
        );
      } on CodexAppServerRpcException catch (error) {
        throw AiGatewayExecutionException(
          kind: error.code == -32001
              ? AiGatewayFailureKind.authenticationRequired
              : AiGatewayFailureKind.request,
          code: error.code == -32001
              ? 'codex_cli_not_signed_in'
              : 'codex_app_server_unavailable',
        );
      } catch (_) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.transportUnavailable,
          code: 'codex_app_server_unavailable',
        );
      }
    }
    if (account.connectorType == 'auggie') {
      try {
        final response = await _auggieCli.request(
          modelId: modelId,
          knownModelIds: account.models.map((model) => model.upstreamModelId),
          body: body,
          stream: stream,
          cancelToken: cancelToken,
          onRequestSent: onRequestSent,
        );
        return AiGatewayResponse(
          statusCode: response.statusCode,
          headers: response.headers,
          body: response.body,
        );
      } on AuggieCliException catch (error) {
        throw AiGatewayExecutionException(
          kind: switch (error.code) {
            'cancelled' => AiGatewayFailureKind.cancelled,
            'desktop_only' ||
            'auggie_not_installed' =>
              AiGatewayFailureKind.transportUnavailable,
            'auggie_not_logged_in' =>
              AiGatewayFailureKind.authenticationRequired,
            _ => AiGatewayFailureKind.request,
          },
          statusCode: error.code == 'timeout' ? 504 : null,
          code: error.code,
        );
      } catch (_) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.transportUnavailable,
          code: 'auggie_process_failure',
        );
      }
    }
    if (account.connectorType == 'qoder' && account.authType == 'pat') {
      try {
        final responseBody = await _qoderCli.request(
          accountId: account.id,
          modelId: modelId,
          body: body,
          stream: stream,
          cancelToken: cancelToken,
        );
        return AiGatewayResponse(
          statusCode: 200,
          headers: const {},
          body: responseBody,
        );
      } on QoderCliAuthenticationException {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.authenticationRequired,
        );
      } on QoderCliRequestCancelled {
        throw AiGatewayExecutionException(kind: AiGatewayFailureKind.cancelled);
      } on QoderCliTimeoutException {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          statusCode: 504,
          code: 'qoder_cli_timeout',
        );
      } on QoderCliUpstreamBusyException {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          statusCode: 503,
          code: 'upstream_busy',
        );
      } on QoderCliRequestException catch (error) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.request,
          code: error is QoderCliToolsUnsupportedException
              ? 'unsupported_capability'
              : 'qoder_cli_error',
        );
      }
    }
    if (account.connectorType == 'devin-cli-agentic') {
      try {
        return await _devinCliAcp.request(
          account: account,
          modelId: modelId,
          body: body,
          stream: stream,
          cancelToken: cancelToken,
          onRequestSent: onRequestSent,
        );
      } on AiGatewayExecutionException {
        rethrow;
      } catch (_) {
        throw AiGatewayExecutionException(
          kind: AiGatewayFailureKind.transportUnavailable,
        );
      }
    }
    try {
      final response = await _client.request(
        account: _legacyAccount(account),
        modelId: modelId,
        body: body,
        conversationId: conversationId,
        stream: stream,
        nativeFormat: nativeFormat,
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
        onRequestSent: onRequestSent,
        connectTimeout: connectTimeout,
        sendTimeout: sendTimeout,
        receiveTimeout: receiveTimeout,
      );
      return AiGatewayResponse(
        statusCode: response.statusCode,
        headers: response.headers,
        body: response.body,
        observation: _gatewayObservation(response.observation),
        completedObservation: response.completedObservation?.then(
          _gatewayObservation,
        ),
      );
    } on LlmConnectorHttpException catch (error) {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.request,
        statusCode: error.statusCode,
        code: error.code,
        headers: error.headers,
      );
    } on LlmConnectorRequestCancelled {
      throw AiGatewayExecutionException(kind: AiGatewayFailureKind.cancelled);
    } on LlmConnectorAuthenticationRequired {
      throw AiGatewayExecutionException(
        kind: AiGatewayFailureKind.authenticationRequired,
      );
    }
  }
}

AiGatewayConnectorObservation _gatewayObservation(
  LlmConnectorObservation observation,
) =>
    AiGatewayConnectorObservation(
      requestUsage: _gatewayMetricObservation(observation.requestUsage),
      remainingQuota: _gatewayMetricObservation(observation.remainingQuota),
      quotaSignals: {
        for (final entry in observation.quotaSignals.entries)
          entry.key: _gatewayMetricObservation(entry.value),
      },
    );

AiGatewayMetricObservation _gatewayMetricObservation(
  LlmMetricObservation observation,
) =>
    AiGatewayMetricObservation(
      unit: observation.unit,
      value: observation.value,
      isKnown: observation.isKnown,
      source: observation.source,
      observedAt: observation.observedAt,
      resetAt: observation.resetAt,
    );

LlmMetricObservation _llmMetricObservation(
  AiGatewayMetricObservation observation,
) =>
    observation.isKnown
        ? LlmMetricObservation.reported(
            observation.value,
            unit: observation.unit,
            source: observation.source,
            observedAt: observation.observedAt,
            resetAt: observation.resetAt,
          )
        : const LlmMetricObservation.unknown();

AiGatewayAccount _gatewayAccount(LlmAccount account) => AiGatewayAccount(
      id: account.id,
      connectorType: account.connectorType,
      authType: account.authType,
      displayName: account.displayName,
      status: AiGatewayAccountStatus.values.byName(account.status.name),
      hasCredential:
          account.connectorType != 'auggie' && account.credentialRef != null,
      credentialRef:
          account.connectorType == 'auggie' ? null : account.credentialRef,
      endpointConfig: account.endpointConfig,
      models: account.models.map(_gatewayModel).toList(growable: false),
      policy: _gatewayPolicy(account.policy),
      usageByWindow: {
        for (final entry in account.usageByWindow.entries)
          AiGatewayUsageWindow.values.byName(
            entry.key.name,
          ): AiGatewayUsageWindowState(
            quota: _gatewayMetricObservation(entry.value.quota),
            used: _gatewayMetricObservation(entry.value.used),
            remaining: _gatewayMetricObservation(entry.value.remaining),
            resetAt: entry.value.resetAt,
            source: entry.value.source,
          ),
      },
      remainingQuota: _gatewayMetricObservation(account.remainingQuota),
      quotaSignals: {
        for (final entry in account.quotaSignals.entries)
          entry.key: _gatewayMetricObservation(entry.value),
      },
    );

LlmAccount _legacyAccount(AiGatewayAccount account, {String? credentialRef}) =>
    LlmAccount(
      id: account.id,
      connectorType: account.connectorType,
      authType: account.authType,
      displayName: account.displayName,
      status: LlmAccountStatus.values.byName(account.status.name),
      credentialRef: account.connectorType == 'auggie' ||
              account.connectorType == 'codex-app-server'
          ? null
          : credentialRef ?? account.credentialRef,
      endpointConfig: account.endpointConfig,
      models: account.models.map(_legacyModel).toList(growable: false),
      policy: _legacyPolicy(account.policy),
      usageByWindow: {
        for (final entry in account.usageByWindow.entries)
          LlmUsageWindow.values.byName(entry.key.name): LlmUsageWindowState(
            quota: _llmMetricObservation(entry.value.quota),
            used: _llmMetricObservation(entry.value.used),
            remaining: _llmMetricObservation(entry.value.remaining),
            resetAt: entry.value.resetAt,
            source: entry.value.source,
          ),
      },
      remainingQuota: _llmMetricObservation(account.remainingQuota),
      quotaSignals: {
        for (final entry in account.quotaSignals.entries)
          entry.key: _llmMetricObservation(entry.value),
      },
    );

AiGatewayUpstreamModel _gatewayModel(LlmUpstreamModel model) =>
    AiGatewayUpstreamModel(
      id: model.id,
      upstreamModelId: model.upstreamModelId,
      displayName: model.displayName,
      capabilities: model.capabilities,
      config: model.config,
    );

LlmUpstreamModel _legacyModel(AiGatewayUpstreamModel model) => LlmUpstreamModel(
      id: model.id,
      upstreamModelId: model.upstreamModelId,
      displayName: model.displayName,
      capabilities: model.capabilities,
      config: model.config,
    );

AiGatewayModelGroupMember _gatewayMember(LlmModelGroupMember member) =>
    AiGatewayModelGroupMember(
      accountId: member.accountId,
      upstreamModelId: member.upstreamModelId,
      priorityTier: member.priorityTier,
      localModelId: member.localModelId,
    );

LlmModelGroupMember _legacyMember(AiGatewayModelGroupMember member) =>
    LlmModelGroupMember(
      accountId: member.accountId,
      upstreamModelId: member.upstreamModelId,
      priorityTier: member.priorityTier,
      localModelId: member.localModelId,
    );

AiGatewayModelGroup _gatewayModelGroup(LlmModelGroup group) =>
    AiGatewayModelGroup(
      id: group.id,
      displayName: group.displayName,
      members: group.members.map(_gatewayMember).toList(growable: false),
      policy: _gatewayPolicy(group.policy),
      legacyModelId: group.legacyModelId,
      legacyProviderName: group.legacyProviderName,
    );

LlmModelGroup _legacyModelGroup(AiGatewayModelGroup group) => LlmModelGroup(
      id: group.id,
      displayName: group.displayName,
      members: group.members.map(_legacyMember).toList(growable: false),
      policy: _legacyPolicy(group.policy),
      legacyModelId: group.legacyModelId,
      legacyProviderName: group.legacyProviderName,
    );

AiGatewayRoutingPolicy _gatewayPolicy(LlmRoutingPolicy policy) =>
    AiGatewayRoutingPolicy(
      fallbackScope: AiGatewayFallbackScope.values.byName(
        policy.fallbackScope.name,
      ),
      strategy: AiGatewaySelectionStrategy.values.byName(policy.strategy.name),
      windows: {
        for (final entry in policy.windows.entries)
          AiGatewayUsageWindow.values.byName(
            entry.key.name,
          ): AiGatewayWindowPolicy(
            mode: AiGatewayWindowMode.values.byName(entry.value.mode.name),
            timeZone: entry.value.timeZone,
            reserveFloor: _gatewayThreshold(entry.value.reserveFloor),
            usageCeiling: _gatewayThreshold(entry.value.usageCeiling),
          ),
      },
      concurrencyLimit: policy.concurrencyLimit,
    );

LlmRoutingPolicy _legacyPolicy(AiGatewayRoutingPolicy policy) =>
    LlmRoutingPolicy(
      fallbackScope: LlmFallbackScope.values.byName(policy.fallbackScope.name),
      strategy: LlmSelectionStrategy.values.byName(policy.strategy.name),
      windows: {
        for (final entry in policy.windows.entries)
          LlmUsageWindow.values.byName(entry.key.name): LlmWindowPolicy(
            mode: LlmWindowMode.values.byName(entry.value.mode.name),
            timeZone: entry.value.timeZone,
            reserveFloor: _legacyThreshold(entry.value.reserveFloor),
            usageCeiling: _legacyThreshold(entry.value.usageCeiling),
          ),
      },
      concurrencyLimit: policy.concurrencyLimit,
    );

AiGatewayLimitThreshold? _gatewayThreshold(LlmLimitThreshold? threshold) =>
    threshold == null
        ? null
        : threshold.kind == LlmLimitKind.percentage
            ? AiGatewayLimitThreshold.percentage(threshold.value)
            : AiGatewayLimitThreshold.fixed(threshold.value,
                unit: threshold.unit);

LlmLimitThreshold? _legacyThreshold(AiGatewayLimitThreshold? threshold) =>
    threshold == null
        ? null
        : threshold.kind == AiGatewayLimitKind.percentage
            ? LlmLimitThreshold.percentage(threshold.value)
            : LlmLimitThreshold.fixed(threshold.value, unit: threshold.unit);

List<AiGatewayRouteDecision> _gatewayRouteDecisions(
  Iterable<LlmRouteDecision> decisions,
) =>
    decisions
        .map(
          (decision) => AiGatewayRouteDecision(
            subjectId: decision.subjectId,
            reason: decision.reason,
          ),
        )
        .toList(growable: false);

AiGatewayRoutingException _gatewayRoutingFailure(
  LlmRoutingUnavailableException error,
) =>
    AiGatewayRoutingException(_gatewayRouteDecisions(error.decisions));

AiGatewayRouteCandidate _gatewayCandidate(LlmRouteCandidate candidate) =>
    AiGatewayRouteCandidate(
      account: _gatewayAccount(candidate.account),
      member: _gatewayMember(candidate.member),
      localModelId: candidate.localModelId,
      upstreamModelId: candidate.upstreamModelId,
      priorityTier: candidate.priorityTier,
      memberIndex: candidate.memberIndex,
    );

AiGatewayRoutingExecution<T> _gatewayExecution<T>(
  LlmRoutingExecution<T> execution,
) =>
    AiGatewayRoutingExecution(
      value: execution.value,
      candidate: _gatewayCandidate(execution.candidate),
      attemptedAccountIds: execution.attemptedAccountIds,
      decisions: _gatewayRouteDecisions(execution.decisions),
    );

class _GatewayRouteProgressAdapter implements AiGatewayRouteProgress {
  final LlmRouteProgress _progress;

  const _GatewayRouteProgressAdapter(this._progress);

  @override
  bool get requestWasSent => _progress.requestWasSent;

  @override
  bool get visibleOutput => _progress.visibleOutput;

  @override
  bool get toolSideEffect => _progress.toolSideEffect;

  @override
  Future<void> markRequestSent() => _progress.markRequestSent();

  @override
  Future<void> markOutputVisible() => _progress.markOutputVisible();

  @override
  Future<void> markToolSideEffect() => _progress.markToolSideEffect();

  @override
  Future<void> recordUsage({
    required String unit,
    required num value,
    required String source,
  }) =>
      _progress.recordUsage(unit: unit, value: value, source: source);
}

class _SharedPreferencesLlmAccountPreferences implements LlmAccountPreferences {
  final SharedPreferences _preferences;

  const _SharedPreferencesLlmAccountPreferences(this._preferences);

  @override
  Future<String?> getString(String key) async => _preferences.getString(key);

  @override
  Future<bool> remove(String key) => _preferences.remove(key);

  @override
  Future<bool> setString(String key, String value) =>
      _preferences.setString(key, value);
}
