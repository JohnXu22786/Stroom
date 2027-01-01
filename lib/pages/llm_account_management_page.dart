import 'dart:async';
import '../services/codex_app_server_service.dart' show CodexAppServerService;
import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show WebViewEnvironment, WebViewEnvironmentSettings;
import 'dart:math';
import 'dart:math' as math;

import 'package:dio/dio.dart' show CancelToken, Dio;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:file_picker/file_picker.dart';
import 'package:googleapis_auth/googleapis_auth.dart'
    show ServiceAccountCredentials;
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../ai_gateway/ai_gateway.dart';
import '../providers/provider_config.dart'
    show ProviderCredentialCandidate, providerEntriesProvider;
import '../services/llm_connector_service.dart';
import '../services/t3_web_chat.dart' show hasT3SessionCookie;
import '../services/conol_chat.dart';
import '../services/huggingchat_client.dart';
import '../services/yuanbao_chat.dart';
import '../services/notrack_chat.dart';
import '../services/arena_web.dart';
import '../services/claude_web.dart';
import 'site_login_page.dart';
import '../services/gemini_web.dart';
import '../services/muse_web.dart';
import '../services/blackbox_web.dart';
import '../services/hyperagent_chat.dart';
import '../services/poe_web_http.dart';
import '../services/notion_web_http.dart';
import '../services/dola_web_chat.dart';
import '../services/grok_web_chat.dart';
import '../services/perplexity_web_chat.dart';
import '../services/t3_endpoint.dart';
import '../services/website_model_suggestions.dart';
import '../services/inner_ai_chat.dart';
import '../services/zenmux_studio_request.dart';
import '../services/uc_email_login.dart';
import '../services/llm_connector_model_catalog.dart';
import '../services/cloudflare_workers_ai_connector.dart';
import '../services/core_account_channels.dart';
import '../services/llm_provider_preset_catalog.dart';
import '../services/amazon_q_connector.dart';
import '../services/aws_sigv4.dart';
import '../services/azure_openai_endpoint.dart';
import '../widgets/stroom_menu_style.dart';
import '../widgets/provider_surfaces/provider_surfaces.dart';
import '../services/devin_cli_acp.dart';
import '../services/api_protocol_config.dart';
import '../services/auggie_cli_service.dart';
import '../services/claude_cli_service.dart';
import '../services/google_cli_service.dart';
import '../services/zcode_cli_service.dart';
import '../services/llm_oauth_flow.dart';
import '../services/account_browser.dart';
import '../services/openrouter_auth.dart';
import '../services/poe_auth.dart';
import '../services/llm_oauth_loopback.dart';
import '../services/zed_keychain_import.dart';
import '../services/trae_solo_connector.dart';
import '../widgets/constrained_text.dart';
import 'assistant_selection_page.dart' show rootRouteObserver;
import 'browser_page.dart';
import 'trae_solo_authorization_page.dart';

double _boundedDialogWidth(BuildContext context, double preferred) =>
    math.min(preferred, math.max(0, MediaQuery.sizeOf(context).width - 48));

double _boundedDialogHeight(BuildContext context) =>
    MediaQuery.sizeOf(context).height * 0.7;

const _localCliConnectorIds = {
  'agy-cli',
  'gemini-cli',
  'claude-cli',
  'codex-app-server',
  'zcode-cli',
  'devin-cli-agentic',
  'auggie',
};

bool localCliRouteAvailable({
  required bool isWeb,
  required TargetPlatform platform,
}) =>
    !isWeb &&
    {
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }.contains(platform);

bool _localCliRouteUnavailable(
  String connectorId,
  String authType, {
  required bool isWeb,
  required TargetPlatform platform,
}) =>
    (_localCliConnectorIds.contains(connectorId) ||
        (connectorId == 'qoder' && authType == 'pat')) &&
    !localCliRouteAvailable(isWeb: isWeb, platform: platform);

String? _localCliAlternative(String connectorId) => switch (connectorId) {
      'agy-cli' || 'gemini-cli' => 'gemini|api_key',
      'claude-cli' => 'claude|api_key',
      'codex-app-server' => 'codex|oauth',
      'zcode-cli' => 'qwen-cloud-token-plan',
      'devin-cli-agentic' => 'devin|oauth',
      'auggie' => 'custom-openai-endpoint|api_key',
      'qoder' => 'qoder|oauth',
      _ => null,
    };

String _localCliUnavailableMessage(AppLocalizations? l10n) =>
    l10n?.llmAccountUiLocalCliUnavailable ??
    'Requires a local CLI on desktop; not available on web or mobile.';

Widget _boundedAuthorizationDialogContent(BuildContext context, Widget child) =>
    SizedBox(
      width: _boundedDialogWidth(context, 460),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.55,
        ),
        child: SingleChildScrollView(child: child),
      ),
    );

@visibleForTesting
void dismissAuthorizationBrowserRoute(
  NavigatorState navigator,
  Route<bool> route,
) {
  if (route.isCurrent && navigator.canPop()) navigator.pop();
}

String _accountModelEditorLine(
  AiGatewayUpstreamModel model, {
  bool includeApiProtocolOverride = false,
}) =>
    [
      model.upstreamModelId,
      ...model.capabilities.entries.where((entry) => entry.value is bool).map(
          (entry) => entry.value == true ? entry.key : '${entry.key}=false'),
      if (includeApiProtocolOverride &&
          model.config['apiProtocolOverride'] is String)
        'apiProtocolOverride=${model.config['apiProtocolOverride']}',
    ].join(',');

List<AiGatewayUpstreamModel> _pinnedAuggieModels(String accountId) => [
      for (var index = 0; index < AuggieCliService.pinnedModels.length; index++)
        AiGatewayUpstreamModel(
          id: '$accountId:auggie:$index',
          upstreamModelId: AuggieCliService.pinnedModels[index].id,
          displayName: AuggieCliService.pinnedModels[index].displayName,
          capabilities: {
            'chat': true,
            'streaming': true,
            'textOnly': true,
            'vision': false,
            'audio': false,
            'tools': false,
            'contextLength': AuggieCliService.pinnedModels[index].contextLength,
            'supportedApiProtocols': ['auggie.cli'],
          },
          config: const {
            'catalogSource': 'pinned_auggie_registry',
            'availability': 'unknown',
          },
        ),
    ];

List<AiGatewayUpstreamModel> _pinnedCodexAppServerModels(String accountId) => [
      for (var index = 0; index < kPinnedCodexModels.length; index++)
        AiGatewayUpstreamModel(
          id: '$accountId:codex-app-server:$index',
          upstreamModelId: kPinnedCodexModels[index],
          displayName: kPinnedCodexModels[index],
          capabilities: {
            if (!kPinnedCodexModels[index].startsWith('gpt-image-')) ...{
              'chat': true,
              'streaming': true,
              'reasoning': true,
              'tools': true,
              'textOnly': true,
            },
            'vision': false,
            'audio': false,
            'contextLength': 400000,
            'supportedApiProtocols': ['openai.responses'],
          },
          config: const {
            'catalogSource': 'pinned_codex_app_server_registry',
            'availability': 'unknown',
          },
        ),
    ];

List<AiGatewayUpstreamModel> _pinnedZcodeModels(String accountId) => [
      for (var index = 0; index < zcodePinnedModels.length; index++)
        AiGatewayUpstreamModel(
          id: '$accountId:zcode:$index',
          upstreamModelId: zcodePinnedModels[index].id,
          displayName: zcodePinnedModels[index].displayName,
          capabilities: {
            'chat': true,
            'streaming': true,
            'reasoning': true,
            'tools': true,
            'vision': zcodePinnedModels[index].supportsVision,
            'audio': false,
            'contextLength': zcodePinnedModels[index].contextLength,
            'supportedApiProtocols': ['openai.chat_completions'],
          },
          config: const {
            'catalogSource': 'pinned_zcode_registry',
            'availability': 'unknown',
          },
        ),
    ];

class LlmAccountManagementPage extends StatefulWidget {
  final AiGatewayFacade? gateway;
  @visibleForTesting
  final Future<String?> Function()? pickGoogleRegistration;
  final Future<void> Function()? onConfigurationChanged;
  final Future<void> Function(AiGatewayAccount account)? onAccountSaved;
  final Future<void> Function(AiGatewayAccount account)? onAccountDeleted;

  const LlmAccountManagementPage({
    super.key,
    this.gateway,
    this.pickGoogleRegistration,
    this.onConfigurationChanged,
    this.onAccountSaved,
    this.onAccountDeleted,
  });

  @override
  State<LlmAccountManagementPage> createState() =>
      _LlmAccountManagementPageState();
}

class _LlmAccountManagementPageState extends State<LlmAccountManagementPage>
    with SingleTickerProviderStateMixin {
  late final Future<AiGatewayFacade> _gatewayFuture;
  Future<_ManagementData>? _dataFuture;
  late final TabController _tabController = TabController(
    length: 2,
    vsync: this,
  );
  final _accountsScrollController = ScrollController();
  final _groupsScrollController = ScrollController();
  final _providerSearchController = TextEditingController();
  final _modelSearchController = TextEditingController();
  final _collapsedProviderGroups = <String>{};
  String? _selectedModelFilter;
  var _lastTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _gatewayFuture = widget.gateway == null
        ? AiGateway.sharedPlatform()
        : Future.value(widget.gateway!);
    _tabController.addListener(_handleTabChanged);
    _dataFuture = _load();
    LlmChatRouteDiagnostics.revision.addListener(_refreshDiagnostics);
  }

  final _renewals = <CancelToken>{};

  void _handleTabChanged() {
    if (_tabController.index == _lastTabIndex) return;
    _lastTabIndex = _tabController.index;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final token in _renewals) {
      token.cancel();
    }
    LlmChatRouteDiagnostics.revision.removeListener(_refreshDiagnostics);
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _accountsScrollController.dispose();
    _groupsScrollController.dispose();
    _providerSearchController.dispose();
    _modelSearchController.dispose();
    super.dispose();
  }

  void _refreshDiagnostics() {
    if (!mounted) return;
    setState(() {
      _dataFuture = _load();
    });
  }

  Future<_ManagementData> _load() async {
    final gateway = await _gatewayFuture;
    final accountManagement = gateway.accountManagement;
    final results = await Future.wait([
      accountManagement.listAccounts(),
      accountManagement.listModelGroups(),
    ]);
    final gatewayAccounts = results[0] as List<AiGatewayAccount>;
    AiGatewayRoutingSnapshot? usageState;
    try {
      usageState = await gateway.loadRoutingState();
    } catch (_) {
      // Keep account and group management available if only local usage data
      // is malformed or temporarily unreadable.
    }
    final usageByAccount = <String, Map<String, num>>{};
    final usageByGroup = <String, Map<String, num>>{};
    for (final event in usageState?.events ?? const <AiGatewayUsageEvent>[]) {
      final measurements = usageByAccount.putIfAbsent(
        event.accountId,
        () => <String, num>{},
      );
      for (final measurement in event.measurements) {
        measurements.update(
          measurement.unit,
          (current) => current + measurement.value,
          ifAbsent: () => measurement.value,
        );
      }
      final groupId = event.groupId;
      final groupMeasurements = usageByGroup.putIfAbsent(
        groupId,
        () => <String, num>{},
      );
      for (final measurement in event.measurements) {
        groupMeasurements.update(
          measurement.unit,
          (current) => current + measurement.value,
          ifAbsent: () => measurement.value,
        );
      }
    }
    return _ManagementData(
      personalProviders: {
        for (final account in gatewayAccounts)
          if (account.authType == 'personal' &&
              _canAuthorizePersonal(gateway, account.connectorType))
            account.connectorType,
      },
      accounts: gatewayAccounts,
      groups: results[1] as List<AiGatewayModelGroup>,
      providerCatalog: gateway.providerCatalog,
      runtimeUsageByAccount: usageByAccount,
      runtimeUsageByGroup: usageByGroup,
      runtimeUsageAvailable: usageState != null,
    );
  }

  Future<void> _reload() async {
    if (!mounted) return;
    await widget.onConfigurationChanged?.call();
    if (mounted) await _reloadData();
  }

  Future<_ManagementData> _reloadData() {
    final future = _load();
    setState(() {
      _dataFuture = future;
    });
    return future;
  }

  Future<void> _addAccount(List<AiGatewayAccount> accounts) async {
    final gateway = await _gatewayFuture;
    final names = accounts
        .map((account) => account.displayName.trim().toLowerCase())
        .toSet();
    if (!mounted) return;
    final saved = await showDialog<AiGatewayAccount>(
      context: context,
      useSafeArea: false,
      builder: (_) => _AccountEditorDialog(
        existingNames: names,
        personalProviders: {
          for (final entry in const {
            'claude': 'Claude',
            'gemini': 'Gemini',
            'google-ultra': 'Google AI Ultra',
            'antigravity-personal': 'Antigravity',
          }.entries)
            if (_canAuthorizePersonal(gateway, entry.key))
              entry.key: entry.value,
        },
        onSave: (result) => _saveAccountResult(gateway, result),
        providerCatalog: gateway.providerCatalog,
        modelDiscovery: gateway.modelDiscovery,
        listCredentialCandidates: _listLlmCredentialCandidates,
        revealCredentialCandidate: _revealLlmCredentialCandidate,
      ),
    );
    if (saved == null || !mounted) return;
    final l10n = AppLocalizations.of(context);
    final sessionCatalog = saved.authType == 'session_token' &&
        const {
          'syntx',
          'twinmind',
          'copilot-web',
          'promptql',
          'chatplayground',
          'adapta-web',
        }.contains(saved.connectorType);
    final cookieCatalog = saved.authType == 'cookie' &&
        const {
          conolBase,
          huggingChatBase,
          innerAiBase,
        }.contains(saved.endpointConfig['baseUrl']);
    if (saved.models.isEmpty &&
        (sessionCatalog || cookieCatalog || _usesGatewayCatalog(saved))) {
      final refreshed = await _refreshModels(saved, l10n, () {}, initial: true);
      if (mounted && refreshed != null)
        await _afterSave(refreshed, initial: true);
      return;
    }
    final data = await _afterSave(saved, initial: true);
    if (!mounted || data == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n?.llmAccountSaved ?? '账号已保存'),
        action: SnackBarAction(
          label: l10n?.llmAccountUiManageCatalog ?? '管理模型目录',
          onPressed: () {
            if (mounted) _accountOverviewRow(data, saved, l10n).open(context);
          },
        ),
      ),
    );
  }

  bool _usesGatewayCatalog(AiGatewayAccount account) =>
      account.connectorType == 'openai-compatibility' &&
      account.authType == 'api_key' &&
      isGatewayPreset(account.endpointConfig['providerPresetId']);

  Future<void> _createInitialGroups(
    AiGatewayAccount account, {
    Set<String> previousIds = const {},
  }) async {
    if (account.models.isEmpty ||
        (!_usesGatewayCatalog(account) &&
            !const {'personal', 'session_token', 'cookie'}
                .contains(account.authType))) return;
    final management = (await _gatewayFuture).accountManagement;
    final groups = await management.listModelGroups();
    final ids = groups.map((group) => group.id).toSet();
    final mapped = {
      ...previousIds,
      for (final group in groups)
        for (final member in group.members)
          if (member.accountId == account.id) member.upstreamModelId,
    };
    for (final model in account.models) {
      if (model.capabilities['chat'] != true ||
          model.capabilities['streaming'] != true ||
          !mapped.add(model.upstreamModelId)) continue;
      final id = stableLlmModelGroupId(account.id, model.id);
      if (!ids.add(id)) continue;
      await management.saveModelGroup(AiGatewayModelGroup(
        id: id,
        displayName: model.displayName,
        members: [
          AiGatewayModelGroupMember(
            accountId: account.id,
            localModelId: model.id,
            upstreamModelId: model.upstreamModelId,
          )
        ],
      ));
    }
  }

  Future<_ManagementData?> _afterSave(AiGatewayAccount saved,
      {bool initial = false}) async {
    // A failed sync cannot roll back storage. Still refresh the local list.
    var syncFailed = false;
    if (initial) {
      try {
        await _createInitialGroups(saved);
      } catch (_) {
        syncFailed = true;
      }
    }
    try {
      await widget.onAccountSaved?.call(saved);
      await _showOpenAiPlanWelcomeIfNeeded(saved);
    } catch (_) {
      syncFailed = true;
    }
    if (!mounted) return null;
    try {
      await widget.onConfigurationChanged?.call();
    } catch (_) {
      syncFailed = true;
    }
    if (!mounted) return null;
    try {
      final data = await _reloadData();
      if (!syncFailed) return data;
    } catch (_) {
      // The list presents its own retry action when loading fails.
    }
    if (mounted) {
      _showError(AppLocalizations.of(context)?.llmAccountSyncFailed ??
          '账号已保存，但同步失败。请检查设置。');
    }
    return null;
  }

  Future<List<ProviderCredentialCandidate>> _listLlmCredentialCandidates(
    String connectorType,
    String targetOrigin,
  ) async {
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final notifier = container.read(providerEntriesProvider.notifier);
      await notifier.ready;
      return await notifier.eligibleLlmCredentialCandidates(
        targetConnectorType: connectorType,
        targetOrigin: targetOrigin,
      );
    } catch (_) {
      // Standalone gateway embeds can still use the ordinary key-entry flow.
      return const [];
    }
  }

  Future<String?> _revealLlmCredentialCandidate(
    ProviderCredentialCandidate candidate,
    String connectorType,
    String targetOrigin,
  ) async {
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final allowDifferentOrigin = candidate.origin != targetOrigin;
      if (allowDifferentOrigin) {
        final l10n = AppLocalizations.of(context);
        final confirmed = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(
                  l10n?.providerSurfacesReuseAccount ??
                      'Reuse an existing account',
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n?.providerSurfacesServiceUrl ?? 'Service URL'),
                    SelectableText(targetOrigin),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(l10n?.cancel ?? 'Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(l10n?.browserContinue ?? 'Continue'),
                  ),
                ],
              ),
            ) ??
            false;
        if (!confirmed || !mounted) return null;
      }
      return await container
          .read(providerEntriesProvider.notifier)
          .revealLlmCredentialCandidate(
            candidate: candidate,
            targetConnectorType: connectorType,
            targetOrigin: targetOrigin,
            allowDifferentOrigin: allowDifferentOrigin,
          );
    } catch (_) {
      return null;
    }
  }

  bool _sameRejectedWebsite(AiGatewayAccount current, AiGatewayAccount saved) =>
      current.id == saved.id &&
      current.credentialRef == saved.credentialRef &&
      current.connectorType == saved.connectorType &&
      current.authType == saved.authType &&
      current.endpointConfig['baseUrl'] == saved.endpointConfig['baseUrl'] &&
      current.status == AiGatewayAccountStatus.needsAttention;

  Future<bool> _editAccount(
    AiGatewayAccount account, {
    VoidCallback? onChanged,
  }) async {
    final gateway = await _gatewayFuture;
    if (!mounted) return false;
    final recovery = gateway.oauthAuthorization;
    final reconnectWeb = account.connectorType == 'copilot-m365-web' &&
        account.authType == 'session_token' &&
        account.credentialRef != null &&
        account.status == AiGatewayAccountStatus.needsAttention &&
        recovery is M365WebRecovery &&
        await (recovery as M365WebRecovery)
            .canReconnectM365Web(account.id, account.credentialRef!);
    if (!mounted) return false;
    if (account.authType == 'personal' || reconnectWeb) {
      final l10n = AppLocalizations.of(context);
      if (!reconnectWeb &&
          !_canAuthorizePersonal(gateway, account.connectorType)) {
        _showError(
            l10n?.llmPersonalUnavailable ?? '当前版本暂不支持个人账号登录。API 密钥无法续期此账号。');
        return false;
      }
      final token = CancelToken();
      _renewals.add(token);
      try {
        final auth = gateway.oauthAuthorization;
        final settings = !reconnectWeb && auth is PersonalClientConfiguration
            ? await (auth as PersonalClientConfiguration)
                .personalLoginSettings(account.id, account.connectorType)
            : const <String, String>{};
        if (!mounted || token.isCancelled) return false;
        final saved = await _saveAccountResult(
          gateway,
          _AccountEditResult(account, '',
              requiresOAuthAuthorization: true,
              oauthConfiguration: settings,
              personalCancelToken: token),
        );
        if (saved == null || !mounted) return false;
        await _afterSave(saved);
        onChanged?.call();
        return true;
      } on AiGatewayOAuthException {
        if (mounted) {
          _showError(
              l10n?.llmProviderAuthorizationFailed(account.displayName) ??
                  '授权失败');
        }
        return false;
      } finally {
        _renewals.remove(token);
      }
    }
    final saved = await showDialog<AiGatewayAccount>(
      context: context,
      useSafeArea: false,
      builder: (_) => _AccountEditorDialog(
        account: account,
        onSave: (result) => _saveEditedAccount(gateway, account, result),
        hasCredential: account.hasCredential,
        providerCatalog: gateway.providerCatalog,
        modelDiscovery: gateway.modelDiscovery,
      ),
    );
    if (saved == null || !mounted) return false;
    if (_usesGatewayCatalog(saved) && saved.models.isEmpty) {
      final refreshed = await _refreshModels(
        saved,
        AppLocalizations.of(context),
        () {},
        initial: true,
      );
      if (!mounted || refreshed == null) return false;
      await _afterSave(refreshed, initial: true);
    } else {
      final data = await _afterSave(saved);
      if (mounted &&
          data != null &&
          saved.status == AiGatewayAccountStatus.needsAttention &&
          _websiteLogin(saved.connectorType, saved.authType,
                  saved.endpointConfig['baseUrl']) !=
              null &&
          data.accounts.any((a) => _sameRejectedWebsite(a, saved))) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          key: const ValueKey('llm_website_retry'),
          content: Text(
              '${saved.displayName} · ${l10n?.llmAccountUiReAuthentication ?? '需要重新验证'}'),
          action: SnackBarAction(
            label: l10n?.llmReauthorize ?? '重新授权',
            onPressed: () async {
              if (!mounted) return;
              final _ManagementData latest;
              try {
                latest = await _reloadData();
              } catch (_) {
                // The account list shows the load failure and offers retry.
                return;
              }
              if (!mounted) return;
              final current = latest.accounts
                  .where((a) => _sameRejectedWebsite(a, saved))
                  .firstOrNull;
              if (current != null) await _editAccount(current);
            },
          ),
        ));
      }
    }
    onChanged?.call();
    return true;
  }

  Future<AiGatewayAccount?> _saveEditedAccount(
    AiGatewayFacade gateway,
    AiGatewayAccount account,
    _AccountEditResult result,
  ) async {
    final changingAwayFromCli = account.connectorType == 'devin-cli-agentic' &&
        result.account.connectorType != 'devin-cli-agentic';
    final groupsToRestore = changingAwayFromCli
        ? (await gateway.accountManagement.listModelGroups())
            .where(
              (group) => group.members.any(
                (member) => member.accountId == account.id,
              ),
            )
            .toList()
        : const <AiGatewayModelGroup>[];
    final saved = await _saveAccountResult(
      gateway,
      result,
      cleanupCliLoginOnSaveFailure:
          account.connectorType != 'devin-cli-agentic',
    );
    if (saved == null) return null;
    if (changingAwayFromCli && saved.connectorType != 'devin-cli-agentic') {
      try {
        await gateway.localCliAuthentication.logout(account);
      } catch (_) {
        var restored = false;
        try {
          await gateway.accountManagement.saveAccount(account);
          restored = true;
        } catch (_) {}
        if (restored) {
          for (final group in groupsToRestore) {
            try {
              await gateway.accountManagement.saveModelGroup(group);
            } catch (_) {}
          }
        }
        rethrow;
      }
    }
    return saved;
  }

  Future<void> _showOpenAiPlanWelcomeIfNeeded(AiGatewayAccount account) async {
    if (account.connectorType != 'codex' ||
        account.authType != 'oauth' ||
        !account.hasCredential) {
      return;
    }
    const preferenceKey = 'stroom.openai.siwc.welcome_seen.v1';
    try {
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getBool(preferenceKey) == true || !mounted) return;
      var launchingUsageSettings = false;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.open_in_new),
          title: Text(
            AppLocalizations.of(dialogContext)?.siwcWelcomeTitle ??
                'You’re using your ChatGPT plan',
          ),
          content: Text(
            AppLocalizations.of(dialogContext)?.siwcWelcomeMessage ??
                'Eligible AI requests in Stroom use the ChatGPT plan for this account. Manage plan usage and limits in ChatGPT settings.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                AppLocalizations.of(dialogContext)?.siwcWelcomeDismiss ??
                    'Got it',
              ),
            ),
            FilledButton(
              onPressed: () async {
                if (launchingUsageSettings) return;
                launchingUsageSettings = true;
                var opened = false;
                try {
                  opened = await launchUrl(
                    Uri.parse('https://chatgpt.com/settings/usage'),
                    mode: LaunchMode.externalApplication,
                  );
                } catch (_) {}
                launchingUsageSettings = false;
                if (opened) {
                  if (dialogContext.mounted &&
                      ModalRoute.of(dialogContext)?.isCurrent == true) {
                    Navigator.pop(dialogContext);
                  }
                } else if (dialogContext.mounted &&
                    ModalRoute.of(dialogContext)?.isCurrent == true) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text(
                        AppLocalizations.of(dialogContext)
                                ?.siwcManageUsageFailed ??
                            'Could not open ChatGPT usage settings. Please try again.',
                      ),
                    ),
                  );
                }
              },
              child: Text(
                AppLocalizations.of(dialogContext)?.siwcManageUsage ??
                    'Manage usage',
              ),
            ),
          ],
        ),
      );
      await preferences.setBool(preferenceKey, true);
    } catch (_) {
      // A notice or preference failure must not make account authorization fail.
    }
  }

  Future<AiGatewayAccount?> _saveAccountResult(
    AiGatewayFacade gateway,
    _AccountEditResult result, {
    bool cleanupCliLoginOnSaveFailure = true,
  }) async {
    if (result.reusedCredential != null) {
      final container = ProviderScope.containerOf(context, listen: false);
      return container
          .read(providerEntriesProvider.notifier)
          .createLlmAccountFromCredentialCandidate(
            account: result.account,
            candidate: result.reusedCredential!,
            allowDifferentOrigin: result.allowDifferentOrigin,
          );
    }
    if (result.requiresCliLogin &&
        result.account.connectorType == 'devin-cli-agentic') {
      await gateway.localCliAuthentication.login(result.account);
      final account = result.account;
      try {
        return await gateway.accountManagement.saveAccount(
          AiGatewayAccount(
            id: account.id,
            connectorType: account.connectorType,
            authType: account.authType,
            displayName: account.displayName,
            status: account.status == AiGatewayAccountStatus.unknown
                ? AiGatewayAccountStatus.ready
                : account.status,
            endpointConfig: account.endpointConfig,
            models: account.models,
            policy: account.policy,
            usageByWindow: account.usageByWindow,
            remainingQuota: account.remainingQuota,
            quotaSignals: account.quotaSignals,
          ),
        );
      } catch (_) {
        if (cleanupCliLoginOnSaveFailure) {
          try {
            await gateway.localCliAuthentication.logout(account);
          } catch (_) {}
        }
        rethrow;
      }
    }
    if (!result.requiresOAuthAuthorization) {
      return gateway.accountManagement.saveAccount(
        result.account,
        secret: result.secret.isEmpty ? null : result.secret,
        traeCallbackIssued: result.traeCallbackIssued,
        cookieDeadlines: result.cookieDeadlines,
      );
    }
    if (result.account.connectorType == 'cursor') {
      final browser = await _loginBrowser(
        context,
        'cursor',
        embedded: true,
      );
      if (!mounted || browser == null) return null;
      final authorization = await gateway.oauthAuthorization
          .beginCursorAuthorization(result.account);
      if (!mounted) {
        authorization.completed.ignore();
        authorization.cancel();
        return null;
      }
      if (browser != AccountBrowser.embedded) {
        var pollingFailed = false;
        unawaited(authorization.completed.then<void>(
          (_) {},
          onError: (Object _) {
            pollingFailed = true;
          },
        ));
        try {
          final saved = await showDialog<AiGatewayAccount>(
            context: context,
            barrierDismissible: false,
            builder: (_) => _ExternalOAuthGuideDialog<AiGatewayAccount>(
              connectorType: 'Cursor',
              authorizationUri: authorization.authorizationUri,
              callback: authorization.completed,
              browser: browser,
            ),
          );
          if (pollingFailed) throw const AiGatewayOAuthException();
          return saved;
        } finally {
          authorization.cancel();
        }
      }
      final navigator = Navigator.of(context, rootNavigator: true);
      final route = MaterialPageRoute<bool>(
        builder: (_) => BrowserPage(
          initialUrl: authorization.authorizationUri.toString(),
        ),
      );
      final closed = navigator.push(route);
      try {
        return await Future.any<AiGatewayAccount?>([
          authorization.completed,
          closed.then((_) => null),
        ]);
      } finally {
        authorization.cancel();
        if (route.isActive) navigator.removeRoute(route);
      }
    }
    if (const {
      'amazon-q',
      'kilocode',
      'megabrain',
      'mistral-vibe',
      'qwenwork',
      'qwenwork-enterprise',
      'codex-device',
      'inf-code',
      'freebuff',
      'minimax-code',
      'minimax-code-cn'
    }.contains(result.account.connectorType)) {
      return _showDeviceAuthorization(
        result.account,
        () => gateway.oauthAuthorization.beginKiloDeviceAuthorization(
          result.account,
        ),
      );
    }
    if (result.account.connectorType != 'kimi-coding') {
      if ({
        'codebuddy-cn',
        'codebuddy-intl',
        'workbuddy',
      }.contains(result.account.connectorType)) {
        return _showDeviceAuthorization(
          result.account,
          () => gateway.oauthAuthorization.beginTencentDeviceAuthorization(
            result.account,
          ),
        );
      }
      if (result.account.connectorType == 'grok-cli' ||
          result.account.connectorType == 'xai-oauth') {
        return _showDeviceAuthorization(
          result.account,
          () => gateway.oauthAuthorization.beginXaiDeviceAuthorization(
            result.account,
          ),
        );
      }
      if (result.account.connectorType == 'github' ||
          result.account.connectorType == 'ghe-copilot') {
        return _showDeviceAuthorization(
          result.account,
          () => gateway.oauthAuthorization.beginGithubDeviceAuthorization(
            result.account,
          ),
        );
      }
      if (result.account.connectorType == 'muse-code') {
        return _showDeviceAuthorization(
          result.account,
          () => gateway.oauthAuthorization.beginMetaMuseDeviceAuthorization(
            result.account,
          ),
        );
      }
      final provider = result.account.connectorType;
      final auth = gateway.oauthAuthorization;
      String? clientId;
      String? clientSecret;
      if (result.account.authType == 'personal' &&
          !result.oauthConfiguration.containsKey('personalClientId') &&
          auth is PersonalClientConfiguration &&
          (auth as PersonalClientConfiguration).needsPersonalClient(provider)) {
        var value = '';
        var importing = false;
        var invalidFile = false;
        clientId = await showDialog<String>(
            context: context,
            builder: (context) => StatefulBuilder(builder: (context, update) {
                  final labels = MaterialLocalizations.of(context);
                  final valid =
                      RegExp(r'^[A-Za-z0-9._-]{1,256}$').hasMatch(value);
                  void submit() {
                    if (valid && !importing) Navigator.pop(context, value);
                  }

                  Future<void> importRegistration() async {
                    update(() {
                      importing = true;
                      invalidFile = false;
                    });
                    try {
                      final picker = widget.pickGoogleRegistration;
                      final String? contents;
                      if (picker != null) {
                        contents = await picker();
                      } else {
                        final file = await FilePicker.pickFile(
                          type: FileType.custom,
                          allowedExtensions: const ['json'],
                        );
                        if (file == null) return;
                        if ((await file.length() ?? 0) > 65536)
                          throw const FormatException();
                        final bytes = await file.readAsBytes();
                        if (bytes.length > 65536) throw const FormatException();
                        contents = utf8.decode(bytes);
                      }
                      if (contents == null ||
                          !context.mounted ||
                          ModalRoute.of(context)?.isCurrent != true) return;
                      final data = jsonDecode(contents);
                      final desktop = data is Map ? data['installed'] : null;
                      if (desktop is! Map) throw const FormatException();
                      final id = desktop['client_id'];
                      final secret = desktop['client_secret'];
                      if (id is! String ||
                          !RegExp(r'^[A-Za-z0-9._-]{1,256}$').hasMatch(id) ||
                          (secret != null &&
                              (secret is! String || secret.trim().isEmpty))) {
                        throw const FormatException();
                      }
                      clientSecret = (secret as String?)?.trim();
                      Navigator.pop(context, id);
                    } catch (_) {
                      invalidFile = true;
                    } finally {
                      if (context.mounted) update(() => importing = false);
                    }
                  }

                  return AlertDialog(
                    scrollable: true,
                    title: Text(
                        provider == 'claude' ? 'Claude OAuth' : 'Gemini OAuth'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                        key: const ValueKey('personal_client_id'),
                        autofocus: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration:
                            const InputDecoration(labelText: 'OAuth Client ID'),
                        onChanged: (text) => update(() => value = text.trim()),
                        onSubmitted: (_) => submit(),
                      ),
                      if (provider == 'gemini')
                        TextField(
                          enableIMEPersonalizedLearning: false,
                          key: const ValueKey('personal_client_secret'),
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                              label: ConstrainedText(
                            AppLocalizations.of(context)
                                    ?.llmAccountGoogleClientSecret ??
                                'Google OAuth client secret',
                          )),
                          onChanged: (text) => clientSecret = text.trim(),
                          onSubmitted: (_) => submit(),
                        ),
                      if (provider == 'gemini')
                        TextButton.icon(
                          key: const ValueKey('google_registration_json'),
                          onPressed: importing ? null : importRegistration,
                          icon: const Icon(Icons.upload_file),
                          label: Text(AppLocalizations.of(context)
                                  ?.llmAccountGuideChooseJson ??
                              'Choose JSON file'),
                        ),
                      if (invalidFile)
                        Text(
                          AppLocalizations.of(context)
                                  ?.llmAccountGuideInvalidJson ??
                              'Invalid JSON',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error),
                        ),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(labels.cancelButtonLabel)),
                      TextButton(
                          onPressed: valid ? submit : null,
                          child: Text(labels.okButtonLabel)),
                    ],
                  );
                }));
        if (!mounted || clientId == null) return null;
      }
      final browser = await _loginBrowser(
        context,
        provider,
        embedded: canUseInAppOAuthBrowser(provider),
      );
      if (!mounted || browser == null) return null;
      return gateway.oauthAuthorization.authorize(
        result.account,
        configuration: {
          ...result.oauthConfiguration,
          if (clientId != null) 'personalClientId': clientId,
          if (clientSecret?.isNotEmpty == true)
            'personalClientSecret': clientSecret!,
        },
        personalCancelToken: result.personalCancelToken,
        requestPersonalProject:
            provider == 'gemini' && result.account.authType == 'personal'
                ? () async =>
                    mounted && result.personalCancelToken?.isCancelled != true
                        ? _askGeminiProject(context)
                        : null
                : null,
        openInAppAuthorization: browser == AccountBrowser.embedded
            ? (authorizationUri, callbackUri, cancelSignal) async {
                if (!mounted) return false;
                final navigator = Navigator.of(context, rootNavigator: true);
                final route = MaterialPageRoute<bool>(
                  builder: (_) => BrowserPage(
                    initialUrl: authorizationUri.toString(),
                    oauthCallbackUri: callbackUri,
                    oauthCallbackWaitForResponse:
                        result.account.connectorType != 'zed-hosted',
                  ),
                );
                final browserResult = navigator.push<bool>(route);
                unawaited(
                  cancelSignal.then((_) {
                    if (route.isActive) navigator.removeRoute(route, false);
                  }),
                );
                return await browserResult == true;
              }
            : null,
        openExternalAuthorization: (authorizationUri, callback, cancelSignal) =>
            _showExternalOAuthGuide(
          result.account.connectorType,
          authorizationUri,
          callback,
          cancelSignal,
          browser,
        ),
      );
    }

    return _showDeviceAuthorization(
      result.account,
      () => gateway.oauthAuthorization.beginKimiCodeDeviceAuthorization(
        result.account,
      ),
    );
  }

  Future<AiGatewayAccount?> _showDeviceAuthorization(
    AiGatewayAccount account,
    Future<AiGatewayOAuthDeviceAuthorization> Function() beginAuthorization,
  ) async {
    if (!mounted) return null;
    return showDialog<AiGatewayAccount>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeviceAuthorizationDialog(
        providerName: switch ((
          account.connectorType,
          account.endpointConfig['kiroSocialProvider']
        )) {
          ('amazon-q', 'google') => 'Kiro · Google',
          ('amazon-q', 'github') => 'Kiro · GitHub',
          _ => _deviceAuthorizationProviderName(account.connectorType),
        },
        onRetry: beginAuthorization,
      ),
    );
  }

  Future<Uri?> _showExternalOAuthGuide(
    String connectorType,
    Uri authorizationUri,
    Future<Uri> callback,
    Future<void> cancelSignal,
    AccountBrowser browser,
  ) async {
    if (!mounted) return null;
    return showDialog<Uri?>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _ExternalOAuthGuideDialog(
        connectorType: connectorType,
        authorizationUri: authorizationUri,
        callback: callback,
        cancelSignal: cancelSignal,
        browser: browser,
      ),
    );
  }

  Future<void> _deleteAccount(
    AiGatewayAccount account, {
    VoidCallback? onDeleted,
  }) async {
    final l10n = AppLocalizations.of(context);
    final deletionMessage =
        switch (account.authType == 'oauth' ? account.connectorType : '') {
      'codex' ||
      'gemini' ||
      'aistudio' =>
        l10n?.llmConfirmDeleteAccountWithOAuth(account.displayName) ??
            '删除“${account.displayName}”、撤销 OAuth 授权并从模型组中移除该账号？',
      _ => l10n?.llmConfirmDeleteAccount(account.displayName) ??
          '删除“${account.displayName}”并从模型组中移除该账号？',
    };
    final confirmed = await _confirm(
      title: AppLocalizations.of(context)?.llmDelete ?? '删除账号',
      message: deletionMessage,
    );
    if (!confirmed || !mounted) return;
    var revocationFailed = false;
    try {
      final gateway = await _gatewayFuture;
      if (!mounted) return;
      final groupsToRestore = account.connectorType == 'devin-cli-agentic'
          ? (await gateway.accountManagement.listModelGroups())
              .where(
                (group) => group.members.any(
                  (member) => member.accountId == account.id,
                ),
              )
              .toList()
          : const <AiGatewayModelGroup>[];
      if (account.authType == 'oauth' && account.hasCredential) {
        revocationFailed =
            !await gateway.oauthAuthorization.deleteAccountAndRevoke(account);
      } else {
        await gateway.accountManagement.deleteAccount(account.id);
      }
      if (account.connectorType == 'devin-cli-agentic') {
        try {
          await gateway.localCliAuthentication.logout(account);
        } catch (_) {
          var restored = false;
          try {
            await gateway.accountManagement.saveAccount(account);
            restored = true;
          } catch (_) {}
          if (restored) {
            for (final group in groupsToRestore) {
              try {
                await gateway.accountManagement.saveModelGroup(group);
              } catch (_) {}
            }
          }
          rethrow;
        }
      }
    } catch (_) {
      if (mounted) {
        _showError(
          AppLocalizations.of(context)?.llmAccountUiAccountDeletion ??
              '账号删除失败。',
        );
      }
      return;
    }
    try {
      await widget.onAccountDeleted?.call(account);
    } catch (_) {
      if (mounted) {
        _showError(
          AppLocalizations.of(context)?.llmAccountUiTheAccount ??
              '账号已删除，但旧配置清理失败。',
        );
      }
    }
    if (mounted && revocationFailed) {
      _showError(
        AppLocalizations.of(context)?.llmAccountUiTheAccountWas ??
            '账号已删除，但 OAuth 撤销失败。请到提供商账户设置中撤销授权。',
      );
    }
    if (mounted) {
      await _reload();
      onDeleted?.call();
    }
  }

  Future<void> _importZedKeychainAccounts() async {
    final gateway = await _gatewayFuture;
    if (!mounted) return;
    if (!kIsWeb && Platform.isMacOS) {
      final continueDiscovery = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                AppLocalizations.of(context)?.llmAccountUiCheckZed ??
                    '检查 Zed 钥匙串？',
              ),
              content: Text(
                '${AppLocalizations.of(context)?.llmAccountUiMacOSMay ?? 'macOS 可能在生成可导入清单时，逐项询问是否允许 Stroom 检查匹配的钥匙串条目。'} '
                '${AppLocalizations.of(context)?.llmAccountUiThisStep ?? '这一步不会保存账号；之后你仍需逐个确认要导入的账号。'}',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(AppLocalizations.of(context)?.llmCancel ?? '取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(
                    AppLocalizations.of(context)?.llmAccountUiKeepChecking ??
                        '继续检查',
                  ),
                ),
              ],
            ),
          ) ??
          false;
      if (!mounted || !continueDiscovery) return;
    }
    final importer = ZedKeychainImportService(
      reader: const MethodChannelZedKeychainReader(),
      saveAccount: (account, {required secret}) async {
        final existing = (await gateway.accountManagement.listAccounts())
            .where((item) => item.id == account.id)
            .firstOrNull;
        final target = existing == null
            ? account
            : AiGatewayAccount(
                id: existing.id,
                connectorType: existing.connectorType,
                authType: existing.authType,
                displayName: existing.displayName,
                status: existing.status,
                hasCredential: existing.hasCredential,
                endpointConfig: existing.endpointConfig,
                models: existing.models,
                policy: existing.policy,
                usageByWindow: existing.usageByWindow,
                remainingQuota: existing.remainingQuota,
                quotaSignals: existing.quotaSignals,
              );
        return gateway.accountManagement.saveAccount(target, secret: secret);
      },
    );

    late final List<ZedKeychainCredentialCandidate> candidates;
    try {
      candidates = await importer.discover();
    } on ZedKeychainImportException {
      if (mounted) {
        _showError(
          AppLocalizations.of(context)?.llmAccountUiUnableTo ??
              '无法读取系统钥匙串。请检查系统钥匙串访问权限后重试。',
        );
      }
      return;
    }
    if (!mounted) return;
    if (candidates.isEmpty) {
      _showError(
        '${AppLocalizations.of(context)?.llmAccountUiNoReadable ?? '没有找到可读取的 Zed OpenAI、Anthropic、Google、Mistral 或 xAI 凭据。'}'
        '${!kIsWeb && Platform.isMacOS ? ' ${AppLocalizations.of(context)?.llmAccountUiMacOSDenied ?? '如果 macOS 拒绝某个钥匙串请求，该条目将被跳过。'}' : ''}',
      );
      return;
    }

    var imported = 0;
    var stopped = false;
    var legacyCleanupFailed = false;
    for (final candidate in candidates) {
      if (!mounted) return;
      late final bool alreadyExists;
      try {
        alreadyExists = (await gateway.accountManagement.listAccounts()).any(
          (account) => account.id == _zedAccountId(candidate),
        );
      } catch (_) {
        stopped = true;
        break;
      }
      if (!mounted) return;
      final providerName = switch (candidate.provider) {
        'openai' => 'OpenAI',
        'anthropic' => 'Anthropic',
        'google' => 'Google',
        'mistral' => 'Mistral',
        'xai' => 'xAI',
        _ => '提供商',
      };
      final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                AppLocalizations.of(context)
                        ?.llmImportCredentialsConfirmTitle(providerName) ??
                    '导入 $providerName 凭据？',
              ),
              content: Text(
                '${AppLocalizations.of(context)?.llmKeychainImportAccountSource(candidate.account, providerName) ?? '将从本机钥匙串导入“${candidate.account}”到 Stroom 的 $providerName API 账号。'}'
                '${alreadyExists ? '\n${AppLocalizations.of(context)?.llmKeychainImportExistingAccountNotice ?? '这会更新该 Stroom 账号的密钥，并保留现有名称、模型和路由设置。'}' : ''}'
                '\n\n${AppLocalizations.of(context)?.llmKeychainImportSecurityNote ?? 'Stroom 会在确认后重新读取并核对该凭据。密钥不会显示在界面中。'}',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(AppLocalizations.of(context)?.skip ?? '跳过'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(
                    AppLocalizations.of(context)?.llmAccountUiImportThis ??
                        '导入此账号',
                  ),
                ),
              ],
            ),
          ) ??
          false;
      if (!mounted) return;
      if (!confirmed) continue;
      try {
        final saved = await importer.importConfirmed(candidate);
        imported++;
        try {
          await widget.onAccountSaved?.call(saved);
        } catch (_) {
          legacyCleanupFailed = true;
          stopped = true;
          break;
        }
      } on ZedKeychainImportException {
        stopped = true;
        break;
      }
    }
    if (!mounted) return;
    await _reload();
    if (!mounted) return;
    if (stopped) {
      final message = legacyCleanupFailed
          ? AppLocalizations.of(context)
                  ?.llmImportStoppedAfterLegacySyncFailure(imported) ??
              '已导入 $imported 个账号，但旧配置同步失败。'
          : imported == 0
              ? AppLocalizations.of(context)?.llmAccountUiCredentialsNot ??
                  '凭据未导入。钥匙串项目可能已更改、访问被拒绝，或安全存储不可用。'
              : AppLocalizations.of(context)
                      ?.llmImportStoppedAfterCredentialFailure(imported) ??
                  '已导入 $imported 个账号；后续凭据未导入，因为钥匙串项目已更改、访问被拒绝或安全存储不可用。';
      _showError(message);
    } else if (imported > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)?.llmImportedAccounts(imported) ??
                '已安全导入 $imported 个提供商账号。',
          ),
        ),
      );
    }
  }

  String _zedAccountId(ZedKeychainCredentialCandidate candidate) =>
      'zed-${candidate.provider}-${ZedKeychainImportService.fingerprint(candidate.service, candidate.account, '')}';

  Future<void> _addGroup(List<AiGatewayAccount> accounts) async {
    final choices = [
      for (final account in accounts)
        for (final model in account.models) (account, model),
    ];
    if (choices.isEmpty) {
      _showError(
        AppLocalizations.of(context)?.llmAccountUiPleaseAdd ??
            '请先在账号中添加模型，再创建模型组。',
      );
      return;
    }
    final (account, model) = choices.first;
    final initial = AiGatewayModelGroup(
      id: const Uuid().v4(),
      displayName: model.displayName,
      members: [
        AiGatewayModelGroupMember(
          accountId: account.id,
          upstreamModelId: model.upstreamModelId,
          localModelId: model.id,
        ),
      ],
    );
    await _editGroup(initial, accounts);
  }

  Future<bool> _editGroup(
    AiGatewayModelGroup group,
    List<AiGatewayAccount> accounts, {
    VoidCallback? onChanged,
  }) async {
    final gateway = await _gatewayFuture;
    if (!mounted) return false;
    final updated = await showDialog<AiGatewayModelGroup>(
      context: context,
      builder: (_) => _ModelGroupEditorDialog(
        group: group,
        accounts: accounts,
        providerCatalog: gateway.providerCatalog,
      ),
    );
    if (updated == null || !mounted) return false;
    try {
      final gateway = await _gatewayFuture;
      await gateway.accountManagement.saveModelGroup(updated);
      await _reload();
      onChanged?.call();
      return true;
    } catch (_) {
      if (mounted) {
        _showError(
          AppLocalizations.of(context)?.llmAccountUiTheModel ??
              '模型组保存失败。请确认成员账号中存在对应的上游模型。',
        );
      }
      return false;
    }
  }

  Future<void> _deleteGroup(
    AiGatewayModelGroup group, {
    VoidCallback? onDeleted,
  }) async {
    final confirmed = await _confirm(
      title: AppLocalizations.of(context)?.llmAccountUiDeleteModel ?? '删除模型组',
      message: AppLocalizations.of(context)
              ?.llmConfirmDeleteModelGroup(group.displayName) ??
          '删除“${group.displayName}”的路由配置？已有会话中的模型引用不会改写。',
    );
    if (!confirmed || !mounted) return;
    try {
      final gateway = await _gatewayFuture;
      await gateway.accountManagement.deleteModelGroup(group.id);
      await _reload();
      onDeleted?.call();
    } catch (_) {
      if (mounted) {
        _showError(
          AppLocalizations.of(context)?.llmAccountUiModelGroup ?? '模型组删除失败。',
        );
      }
    }
  }

  Future<void> _editPolicy({
    required AiGatewayRoutingPolicy policy,
    required String title,
    required bool showGroupOnlyControls,
    required Future<void> Function(AiGatewayRoutingPolicy) save,
  }) async {
    final updated = await showDialog<AiGatewayRoutingPolicy>(
      context: context,
      builder: (_) => _RoutingPolicyEditorDialog(
        title: title,
        policy: policy,
        showGroupOnlyControls: showGroupOnlyControls,
      ),
    );
    if (updated == null || !mounted) return;
    await save(updated);
  }

  Future<bool> _confirm({
    required String title,
    required String message,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context)?.llmCancel ?? '取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context)?.llmDelete ?? '删除'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _editAccountPolicy(
    AiGatewayAccount account,
    AppLocalizations? l10n, {
    VoidCallback? onChanged,
  }) {
    _editPolicy(
      policy: account.policy,
      title: l10n?.llmRoutingPolicyTitle(account.displayName) ??
          '${account.displayName} 路由策略',
      showGroupOnlyControls: false,
      save: (policy) async {
        try {
          final gateway = await _gatewayFuture;
          await gateway.accountManagement.saveAccount(
            AiGatewayAccount(
              id: account.id,
              connectorType: account.connectorType,
              authType: account.authType,
              displayName: account.displayName,
              status: account.status,
              hasCredential: account.hasCredential,
              endpointConfig: account.endpointConfig,
              models: account.models,
              policy: policy,
              usageByWindow: account.usageByWindow,
              remainingQuota: account.remainingQuota,
              quotaSignals: account.quotaSignals,
            ),
          );
          await _reload();
          onChanged?.call();
        } catch (_) {
          _showError(l10n?.llmAccountUiTheRouting ?? '路由策略保存失败。');
        }
      },
    );
  }

  void _editGroupPolicy(
    AiGatewayModelGroup group,
    AppLocalizations? l10n, {
    VoidCallback? onChanged,
  }) {
    _editPolicy(
      policy: group.policy,
      title: l10n?.llmRoutingPolicyTitle(group.displayName) ??
          '${group.displayName} 路由策略',
      showGroupOnlyControls: true,
      save: (policy) async {
        try {
          final gateway = await _gatewayFuture;
          await gateway.accountManagement.saveModelGroup(
            AiGatewayModelGroup(
              id: group.id,
              displayName: group.displayName,
              members: group.members,
              policy: policy,
              legacyModelId: group.legacyModelId,
              legacyProviderName: group.legacyProviderName,
            ),
          );
          await _reload();
          onChanged?.call();
        } catch (_) {
          _showError(l10n?.llmAccountUiTheRouting ?? '路由策略保存失败。');
        }
      },
    );
  }

  Future<AiGatewayAccount?> _refreshModels(
    AiGatewayAccount account,
    AppLocalizations? l10n,
    VoidCallback onChanged, {
    bool initial = false,
  }) async {
    try {
      final gateway = await _gatewayFuture;
      final discovered = await gateway.modelDiscovery.discoverModels(
        account,
        refreshRemote: true,
      );
      final subscription = subscriptionGateways
          .contains(account.endpointConfig['providerPresetId']);
      final websiteCatalog = const {
            'copilot-m365-web',
            'syntx',
            'twinmind',
            'copilot-web',
            'promptql',
            'chatplayground',
            'adapta-web'
          }.contains(account.connectorType) ||
          account.authType == 'cookie' &&
              const {conolBase, huggingChatBase, innerAiBase, notionBase}
                  .contains(account.endpointConfig['baseUrl']);
      final byUpstreamId = {
        for (final model in account.models) model.upstreamModelId: model,
      };
      final discoveredIds =
          discovered.map((model) => model.upstreamModelId).toSet();
      final refreshed = [
        for (final item in discovered)
          () {
            final old = byUpstreamId[item.upstreamModelId];
            final capabilities = Map<String, dynamic>.from(item.capabilities);
            if (old != null) {
              for (final entry in old.capabilities.entries) {
                if ((websiteCatalog || subscription) &&
                    (entry.key == 'chat' || entry.key == 'streaming')) {
                  continue;
                }
                if (entry.key != 'supportedApiProtocols' &&
                    entry.key != 'contextLength') {
                  capabilities[entry.key] = entry.value;
                }
              }
            }
            final config = Map<String, dynamic>.from(item.config);
            final oldUsesPresetProtocol =
                old?.config['apiProtocolOverrideSource'] ==
                    'provider-preset-default';
            if (old != null) {
              for (final entry in old.config.entries) {
                if ((subscription && entry.key == 'extensions') ||
                    entry.key == 'catalogSource' ||
                    (oldUsesPresetProtocol &&
                        (entry.key == 'apiProtocolOverride' ||
                            entry.key == 'apiProtocolOverrideSource'))) {
                  continue;
                }
                config[entry.key] = entry.value;
              }
            }
            return AiGatewayUpstreamModel(
              id: old?.id ?? item.id,
              upstreamModelId: item.upstreamModelId,
              displayName: old?.displayName ?? item.displayName,
              capabilities: capabilities,
              config: config,
            );
          }(),
        for (final old in account.models)
          if (!subscription &&
              !websiteCatalog &&
              !discoveredIds.contains(old.upstreamModelId))
            old,
      ];
      // Personal discovery already committed the verified catalog atomically.
      var updated = account;
      if (initial ||
          account.authType == 'personal' ||
          _usesGatewayCatalog(account)) {
        final current = (await gateway.accountManagement.listAccounts())
            .where((item) => item.id == account.id)
            .firstOrNull;
        if (current == null ||
            current.connectorType != account.connectorType ||
            current.credentialRef != account.credentialRef) return null;
        // A slow response must not restore the old gateway after an edit.
        if (_usesGatewayCatalog(account) &&
            (current.authType != account.authType ||
                current.endpointConfig['providerPresetId'] !=
                    account.endpointConfig['providerPresetId'] ||
                current.endpointConfig['baseUrl'] !=
                    account.endpointConfig['baseUrl'])) {
          return null;
        }
        if (initial && current.models.isNotEmpty) return current;
        updated = current;
      }
      if (account.authType != 'personal') {
        updated = await gateway.accountManagement.saveAccount(
          _copyAccount(updated, models: refreshed),
        );
      }
      if (!initial) {
        await _createInitialGroups(updated,
            previousIds: byUpstreamId.keys.toSet());
        await _reload();
        onChanged();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(discovered.isEmpty
                ? l10n?.llmNoModelsConfigured ?? '未配置模型'
                : l10n?.llmAccountCatalogRefreshed ?? '模型目录已刷新'),
          ),
        );
      }
      return updated;
    } catch (_) {
      if (mounted)
        _showError(l10n?.llmAccountUiFailedTo ?? '模型目录刷新失败，请检查账号后重试。');
      return initial ? account : null;
    }
  }

  Future<void> _toggleAccountPaused(
    AiGatewayAccount account,
    VoidCallback onChanged,
  ) async {
    try {
      final gateway = await _gatewayFuture;
      await gateway.accountManagement.saveAccount(
        _copyAccount(
          account,
          models: account.models,
          status: account.status == AiGatewayAccountStatus.paused
              ? AiGatewayAccountStatus.unknown
              : AiGatewayAccountStatus.paused,
        ),
      );
      await _reload();
      onChanged();
    } catch (_) {
      if (mounted) {
        _showError(
          AppLocalizations.of(context)?.llmAccountUiAccountSaving ??
              'Account status could not be updated.',
        );
      }
    }
  }

  Future<bool> _editModel(
    AiGatewayAccount account,
    AiGatewayUpstreamModel model,
    VoidCallback onChanged,
  ) async {
    var name = model.displayName;
    final l10n = AppLocalizations.of(context);
    final declaredProtocols = model.capabilities['supportedApiProtocols'];
    final accountPresetId = account.endpointConfig['providerPresetId'];
    final accountPreset = account.connectorType == 'openai-compatibility' &&
            accountPresetId is String
        ? _accountPresetForId(accountPresetId)
        : null;
    final isProviderPresetFallback = accountPreset?.fallbackModels.any(
          (fallback) =>
              '${accountPreset.modelIdPrefix}${fallback.id}' ==
              model.upstreamModelId,
        ) ==
        true;
    final supportedProtocols = _hasCloudChoices(account.connectorType)
        ? cloudApiProtocolsForModel(
            connectorType: account.connectorType,
            authType: account.authType,
            endpointConfig: account.endpointConfig,
            modelId: model.upstreamModelId,
          ).toList()
        : accountPreset != null && accountPreset.protocolRoutes.isNotEmpty
            ? accountPreset.protocolRoutes.keys.toList()
            : declaredProtocols is Iterable
                ? declaredProtocols.whereType<String>().toList()
                : const <String>[];
    var protocolChanged = false;
    var isSaving = false;
    String selectedProtocol = model.config['apiProtocolOverride'] is String &&
            supportedProtocols.contains(model.config['apiProtocolOverride'])
        ? model.config['apiProtocolOverride'] as String
        : '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 24,
          ),
          title: Text(l10n?.llmAccountUiEditModel ?? 'Edit model'),
          content: SizedBox(
            width: math.min(480, MediaQuery.sizeOf(context).width - 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  onChanged: (value) => name = value,
                  decoration: InputDecoration(
                    labelText: l10n?.llmAccountUiModelName ?? 'Model name',
                  ),
                ),
                const SizedBox(height: 12),
                if (supportedProtocols.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selectedProtocol,
                    dropdownColor: StroomMenuStyle.surface(context),
                    borderRadius: StroomMenuStyle.borderRadius,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmModelApiProtocolLabel ?? 'API protocol',
                        maxLines: 1,
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: ConstrainedText(
                          l10n?.llmAccountUiInheritProtocol ??
                              'Inherit account default',
                          maxLines: 1,
                        ),
                      ),
                      for (final item in supportedProtocols)
                        DropdownMenuItem(
                          value: item,
                          child: ConstrainedText(item, maxLines: 1),
                        ),
                    ],
                    onChanged: (value) => setDialogState(() {
                      selectedProtocol = value ?? '';
                      protocolChanged = true;
                    }),
                  )
                else
                  Text(
                    model.config['apiProtocolOverride'] is String
                        ? '${l10n?.llmModelApiProtocolLabel ?? 'API protocol'}: ${model.config['apiProtocolOverride']}'
                        : l10n?.llmAccountUiInheritProtocol ??
                            'Protocol follows account defaults.',
                  ),
                const SizedBox(height: 8),
                Text(
                  l10n?.llmAccountUiModelAPI ??
                      'Leave blank to inherit the account default.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed:
                  isSaving ? null : () => Navigator.pop(dialogContext, false),
              child: Text(l10n?.actionCancel ?? 'Cancel'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final config = Map<String, dynamic>.from(model.config);
                      if (protocolChanged) {
                        final override = selectedProtocol.trim();
                        if (override.isEmpty) {
                          config..remove('apiProtocolOverride');
                          if (isProviderPresetFallback) {
                            config['apiProtocolOverrideSource'] =
                                'provider-preset-inherit';
                          } else {
                            config.remove('apiProtocolOverrideSource');
                          }
                        } else {
                          config
                            ..['apiProtocolOverride'] = override
                            ..remove('apiProtocolOverrideSource');
                        }
                      }
                      final result = AiGatewayUpstreamModel(
                        id: model.id,
                        upstreamModelId: model.upstreamModelId,
                        displayName: name.trim().isEmpty
                            ? model.displayName
                            : name.trim(),
                        capabilities: model.capabilities,
                        config: config,
                      );
                      setDialogState(() => isSaving = true);
                      try {
                        final gateway = await _gatewayFuture;
                        final models = [
                          for (final item in account.models)
                            item.id == model.id ? result : item,
                        ];
                        await gateway.accountManagement.saveAccount(
                          _copyAccount(account, models: models),
                        );
                        await _reload();
                        onChanged();
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (_) {
                        if (mounted) {
                          _showError(
                            l10n?.llmAccountUiAccountSaving ??
                                'Model settings could not be saved.',
                          );
                        }
                        if (context.mounted) {
                          setDialogState(() => isSaving = false);
                        }
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n?.actionSave ?? 'Save'),
            ),
          ],
        ),
      ),
    );
    return saved == true;
  }

  AiGatewayAccount _copyAccount(
    AiGatewayAccount account, {
    required List<AiGatewayUpstreamModel> models,
    AiGatewayAccountStatus? status,
  }) =>
      AiGatewayAccount(
        id: account.id,
        connectorType: account.connectorType,
        authType: account.authType,
        displayName: account.displayName,
        status: status ?? account.status,
        hasCredential: account.hasCredential,
        credentialRef: account.credentialRef,
        endpointConfig: account.endpointConfig,
        models: models,
        policy: account.policy,
        usageByWindow: account.usageByWindow,
        remainingQuota: account.remainingQuota,
        quotaSignals: account.quotaSignals,
      );

  void _openModelDetails(
    AiGatewayAccount account,
    AiGatewayUpstreamModel model,
    AiGatewayProviderCatalog providerCatalog,
    VoidCallback onChanged,
  ) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _AccountModelDetailPage(
          account: account,
          model: model,
          providerCatalog: providerCatalog,
          onEditAccount: () => _editAccount(account, onChanged: onChanged),
          onEditModel: (model) => _editModel(account, model, onChanged),
        ),
      ),
    );
  }

  void _openGroupMemberDetails(
    AiGatewayModelGroup group,
    AiGatewayModelGroupMember member,
    List<AiGatewayAccount> accounts,
    AiGatewayProviderCatalog providerCatalog,
    VoidCallback onChanged,
  ) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _GroupMemberDetailPage(
          group: group,
          member: member,
          accounts: accounts,
          providerCatalog: providerCatalog,
          onEditGroup: () => _editGroup(group, accounts, onChanged: onChanged),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ManagementData>(
      future: _dataFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final l10n = AppLocalizations.of(context);
        return Scaffold(
          appBar: AppBar(
            title: ConstrainedText(
              'LLM ${l10n?.providerSurfacesProviders ?? "供应商"}',
              maxLines: 1,
            ),
            centerTitle: true,
            scrolledUnderElevation: 0,
            leading: IconButton(
              tooltip: l10n?.providerSurfacesBack ?? 'Back',
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back),
            ),
            actions: [
              IconButton(
                tooltip: _tabController.index == 0
                    ? l10n?.llmAccountAdd ?? '添加账号'
                    : l10n?.llmAccountUiAddModel ?? 'Add model group',
                onPressed: data == null
                    ? null
                    : _tabController.index == 0
                        ? () => _addAccount(data.accounts)
                        : () => _addGroup(data.accounts),
                icon: const Icon(Icons.add),
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: TabBar(
                    controller: _tabController,
                    tabs: [
                      Tab(text: l10n?.providerSurfacesProviders ?? 'Providers'),
                      Tab(text: l10n?.providerSurfacesModels ?? 'Models'),
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: data != null
              ? Column(
                  children: [
                    if (snapshot.connectionState != ConnectionState.done)
                      const LinearProgressIndicator(minHeight: 2),
                    if (snapshot.hasError)
                      MaterialBanner(
                        content: Text(
                          AppLocalizations.of(
                                context,
                              )?.unifiedTaskLoadFailed(snapshot.error ?? '') ??
                              '读取失败，请重试。',
                        ),
                        actions: [
                          TextButton(
                            onPressed: _reload,
                            child: Text(
                              AppLocalizations.of(context)?.actionRetry ?? '重试',
                            ),
                          ),
                        ],
                      ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [_buildAccounts(data), _buildGroups(data)],
                      ),
                    ),
                  ],
                )
              : snapshot.connectionState != ConnectionState.done
                  ? const Center(child: CircularProgressIndicator())
                  : _LoadFailure(onRetry: _reload),
        );
      },
    );
  }

  Widget _buildAccounts(_ManagementData data) {
    final l10n = AppLocalizations.of(context);
    final query = _providerSearchController.text.trim().toLowerCase();
    final grouped = <String, List<AiGatewayAccount>>{};
    for (final account in data.accounts) {
      grouped.putIfAbsent(_providerGroupId(account), () => []).add(account);
    }
    final visibleGroups = <(String, List<AiGatewayAccount>)>[];
    for (final items in grouped.values) {
      final brand = _providerBrandName(items.first, data);
      final visible = items
          .where(
            (account) =>
                query.isEmpty ||
                '$brand ${account.displayName} ${account.connectorType} '
                        '${account.endpointConfig['providerPresetId'] ?? ''}'
                    .toLowerCase()
                    .contains(query),
          )
          .toList(growable: false);
      if (visible.isNotEmpty) visibleGroups.add((brand, visible));
    }
    visibleGroups.sort((a, b) => _comparePickerText(a.$1, b.$1));
    return CustomScrollView(
      key: const PageStorageKey('llm-accounts-overview'),
      controller: _accountsScrollController,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          sliver: SliverToBoxAdapter(
            child: ProviderSurfaceSearchField(
              key: const ValueKey('llm_provider_search'),
              controller: _providerSearchController,
              hintText:
                  l10n?.providerSurfacesSearchProviders ?? 'Search providers',
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        if (!kIsWeb &&
            (Platform.isMacOS || Platform.isWindows || Platform.isLinux))
          SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(32, 0, 16, 8),
                child: Tooltip(
                  message: l10n?.llmAccountUiImportAPI ?? '从 Zed 导入 API 凭据',
                  child: OutlinedButton.icon(
                    onPressed: _importZedKeychainAccounts,
                    icon: const Icon(Icons.key_outlined),
                    label: Text(
                      l10n?.llmAccountUiImportAPI ?? '从 Zed 导入 API 凭据',
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (data.accounts.isEmpty ||
            (query.isNotEmpty && visibleGroups.isEmpty))
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                data.accounts.isEmpty
                    ? l10n?.llmAccountEmpty ?? '还没有 LLM 账号。'
                    : l10n?.providerSurfacesNoResults ?? 'No providers found',
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(
                    children: [
                      for (final entry in visibleGroups)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: ProviderGroupCard(
                            key: ValueKey('llm_provider_group_${entry.$1}'),
                            name: entry.$1,
                            accountCount: entry.$2.length,
                            logo: _ConnectorBrandIcon(
                              providerId: _providerBrandId(entry.$2.first),
                              size: 26,
                            ),
                            expanded: query.isNotEmpty ||
                                !_collapsedProviderGroups.contains(
                                  _providerGroupId(entry.$2.first),
                                ),
                            onToggle: () => setState(() {
                              final id = _providerGroupId(entry.$2.first);
                              if (!_collapsedProviderGroups.add(id)) {
                                _collapsedProviderGroups.remove(id);
                              }
                            }),
                            children: [
                              for (final account in entry.$2)
                                Builder(
                                  builder: (context) {
                                    final detail = _accountOverviewRow(
                                      data,
                                      account,
                                      l10n,
                                    );
                                    return ProviderAccountRow(
                                      title: account.displayName,
                                      authSummary: _authLabel(
                                        account.authType,
                                        connectorType: account.connectorType,
                                        l10n: l10n,
                                      ),
                                      modelCount: account.models.length,
                                      onTap: () => detail.open(context),
                                      onMenu: () => detail.open(context),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildGroups(_ManagementData data) {
    final l10n = AppLocalizations.of(context);
    final query = _modelSearchController.text.trim().toLowerCase();
    final allFilter = l10n?.providerSetupFilterAll ?? 'All';
    final accountPrefix = l10n?.llmAccountsTab ?? 'Accounts';
    final groupPrefix = l10n?.llmModelGroupsTab ?? 'Model groups';
    final filterLabels = {
      'all': allFilter,
      for (final account in data.accounts)
        if (account.models.isNotEmpty)
          'account:${account.id}': '$accountPrefix · ${account.displayName}',
      for (final group in data.groups)
        'group:${group.id}': '$groupPrefix · ${group.displayName}',
    };
    final counts = <String, int>{};
    for (final label in filterLabels.values) {
      counts[label] = (counts[label] ?? 0) + 1;
    }
    final index = <String, int>{};
    filterLabels.updateAll((_, label) => counts[label] == 1
        ? label
        : '$label (${index.update(label, (n) => n + 1, ifAbsent: () => 1)})');
    final selectedFilter = filterLabels.containsKey(_selectedModelFilter)
        ? _selectedModelFilter!
        : 'all';
    final selectedAccount = selectedFilter.startsWith('account:')
        ? selectedFilter.substring('account:'.length)
        : null;
    final selectedGroup = selectedFilter.startsWith('group:')
        ? selectedFilter.substring('group:'.length)
        : null;
    final groupsById = {
      for (final account in data.accounts) account.id: account,
    };
    final groupedModels = <String>{
      for (final group in data.groups)
        for (final member in group.members)
          '${member.accountId}\u0000${member.upstreamModelId}',
    };
    final visibleGroups = data.groups.where((group) {
      if (selectedGroup != null && group.id != selectedGroup) {
        return false;
      }
      if (selectedAccount != null &&
          !group.members.any(
            (member) => member.accountId == selectedAccount,
          )) {
        return false;
      }
      return query.isEmpty ||
          group.displayName.toLowerCase().contains(query) ||
          group.members.any((member) {
            final account = groupsById[member.accountId];
            final model = account?.models
                .where(
                  (item) => item.upstreamModelId == member.upstreamModelId,
                )
                .firstOrNull;
            return '${account?.displayName ?? ''} ${model?.displayName ?? ''} '
                    '${member.upstreamModelId}'
                .toLowerCase()
                .contains(query);
          });
    }).toList(growable: false);
    final ungrouped = <(AiGatewayAccount, List<AiGatewayUpstreamModel>)>[];
    for (final account in data.accounts) {
      if (selectedGroup != null ||
          selectedAccount != null && account.id != selectedAccount) {
        continue;
      }
      final models = account.models.where((model) {
        if (groupedModels.contains(
          '${account.id}\u0000${model.upstreamModelId}',
        )) {
          return false;
        }
        return query.isEmpty ||
            '${account.displayName} ${model.displayName} ${model.upstreamModelId}'
                .toLowerCase()
                .contains(query);
      }).toList(growable: false);
      if (models.isNotEmpty) ungrouped.add((account, models));
    }
    return CustomScrollView(
      key: const PageStorageKey('llm-model-groups-overview'),
      controller: _groupsScrollController,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          sliver: SliverToBoxAdapter(
            child: ProviderModelControls(
              searchController: _modelSearchController,
              filters: filterLabels.keys.toList(growable: false),
              filterLabels: filterLabels,
              selectedFilter: selectedFilter,
              onFilterChanged: (value) => setState(() {
                _selectedModelFilter = value;
              }),
              onManageGroups: () => _manageModelGroups(data),
            ),
          ),
        ),
        if (visibleGroups.isEmpty && ungrouped.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                query.isNotEmpty || selectedFilter != 'all'
                    ? l10n?.providerSurfacesNoResults ?? 'No models found'
                    : l10n?.llmNoModelGroups ?? '还没有模型组。',
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(
                    children: [
                      for (final group in visibleGroups)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _groupOverviewRow(data, group, l10n),
                        ),
                      for (final entry in ungrouped)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _ungroupedModelAccountCard(
                            data,
                            entry.$1,
                            entry.$2,
                            l10n,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _providerGroupId(AiGatewayAccount account) {
    final presetId = account.endpointConfig['providerPresetId'];
    if (account.connectorType == 'openai-compatibility' &&
        presetId is String &&
        _accountPresetForId(presetId) != null &&
        !isGatewayPreset(presetId)) {
      return '${account.connectorType}/$presetId';
    }
    return account.connectorType;
  }

  String _providerBrandName(AiGatewayAccount account, _ManagementData data) {
    final presetId = account.endpointConfig['providerPresetId'];
    final preset =
        account.connectorType == 'openai-compatibility' && presetId is String
            ? _accountPresetForId(presetId)
            : null;
    return preset?.displayName ??
        data.providerCatalog.findProvider(account.connectorType)?.displayName ??
        account.connectorType;
  }

  String _providerBrandId(AiGatewayAccount account) {
    final presetId = account.endpointConfig['providerPresetId'];
    return account.connectorType == 'openai-compatibility' &&
            presetId is String &&
            _accountPresetForId(presetId) != null &&
            !isGatewayPreset(presetId)
        ? presetId
        : account.connectorType;
  }

  Widget _ungroupedModelAccountCard(
    _ManagementData data,
    AiGatewayAccount account,
    List<AiGatewayUpstreamModel> models,
    AppLocalizations? l10n,
  ) {
    final detail = _accountOverviewRow(data, account, l10n);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var index = 0; index < models.length; index++) ...[
            if (index > 0)
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: scheme.outlineVariant,
              ),
            ListTile(
              leading: _ConnectorBrandIcon(
                providerId: account.connectorType,
                size: 24,
              ),
              title: ConstrainedText(models[index].displayName, maxLines: 1),
              subtitle: ConstrainedText(
                '${account.displayName} · ${models[index].upstreamModelId}',
                maxLines: 1,
              ),
              onTap: () => _openModelDetails(
                account,
                models[index],
                data.providerCatalog,
                _reload,
              ),
              trailing: IconButton(
                tooltip: l10n?.llmEdit ?? 'Edit model',
                onPressed: () => _editModel(account, models[index], _reload),
                icon: const Icon(Icons.edit_outlined),
              ),
            ),
          ],
          if (models.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => detail.open(context),
                icon: const Icon(Icons.manage_accounts_outlined),
                label: Text(l10n?.llmAccountEditTitleEdit ?? 'Edit account'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _manageModelGroups(_ManagementData data) async {
    final l10n = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          l10n?.providerSurfacesManageGroups ?? 'Manage model groups',
        ),
        content: SizedBox(
          width: math.min(520, MediaQuery.sizeOf(dialogContext).width - 48),
          child: data.groups.isEmpty
              ? Text(l10n?.llmNoModelGroups ?? '还没有模型组。')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final group in data.groups)
                      ListTile(
                        title: ConstrainedText(group.displayName, maxLines: 1),
                        subtitle: Text(
                          l10n?.llmGroupMemberCount(group.members.length) ??
                              '${group.members.length} members',
                        ),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_editGroup(group, data.accounts));
                        },
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n?.actionCancel ?? 'Cancel'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              unawaited(_addGroup(data.accounts));
            },
            icon: const Icon(Icons.add),
            label: Text(l10n?.llmAccountUiAddModel ?? 'Add model group'),
          ),
        ],
      ),
    );
  }

  _CompactDetail _accountOverviewRow(
    _ManagementData data,
    AiGatewayAccount account,
    AppLocalizations? l10n,
  ) {
    final recentError = _recentRequestErrorForAccount(
      account.id,
      data.groups,
      l10n,
    );
    return _CompactDetail(
      title: account.displayName,
      subtitle: data.providerCatalog
              .findProvider(account.connectorType)
              ?.displayName ??
          account.connectorType,
      status: _statusLabel(account.status, l10n),
      error: recentError,
      icon: Icons.business,
      initialData: data,
      loadLatest: () => _dataFuture ?? _load(),
      reload: _reload,
      titleForData: (detailData) =>
          detailData.accounts
              .where((item) => item.id == account.id)
              .firstOrNull
              ?.displayName ??
          account.displayName,
      detailBuilder: (detailData, onChanged, onDeleted) {
        final current = detailData.accounts
                .where((item) => item.id == account.id)
                .firstOrNull ??
            account;
        return _AccountCard(
          personalUnavailable: current.authType == 'personal' &&
              !detailData.personalProviders.contains(current.connectorType),
          account: current,
          providerCatalog: detailData.providerCatalog,
          recentError: _recentRequestErrorForAccount(
            current.id,
            detailData.groups,
            l10n,
          ),
          localUsage: detailData.runtimeUsageByAccount[current.id] ??
              const <String, num>{},
          runtimeUsageAvailable: detailData.runtimeUsageAvailable,
          onEdit: () => _editAccount(current, onChanged: onChanged),
          onDelete: () => _deleteAccount(current, onDeleted: onDeleted),
          onPolicy: () =>
              _editAccountPolicy(current, l10n, onChanged: onChanged),
          onModelSelected: (model) => _openModelDetails(
            current,
            model,
            detailData.providerCatalog,
            onChanged,
          ),
          onRefreshModels: () => _refreshModels(current, l10n, onChanged),
          onEditModel: (model) => _editModel(current, model, onChanged),
          onTogglePaused: () => _toggleAccountPaused(current, onChanged),
        );
      },
    );
  }

  Widget _groupOverviewRow(
    _ManagementData data,
    AiGatewayModelGroup group,
    AppLocalizations? l10n,
  ) {
    final preservesLegacyIdentity = _preservesGroupLegacyIdentity(group);
    final needsAttention = group.members.any(
      (member) =>
          data.accounts
              .where((account) => account.id == member.accountId)
              .firstOrNull
              ?.status !=
          AiGatewayAccountStatus.ready,
    );
    return _CompactDetail(
      title: group.displayName,
      subtitle: l10n?.llmGroupMemberCount(group.members.length) ??
          '${group.members.length} 位成员',
      icon: Icons.hub_outlined,
      status: preservesLegacyIdentity
          ? l10n?.llmKeepLegacyGroup ?? '稳定旧会话引用'
          : needsAttention
              ? (l10n?.llmGroupNeedsAttention ?? 'A member needs attention')
              : null,
      initialData: data,
      loadLatest: () => _dataFuture ?? _load(),
      reload: _reload,
      titleForData: (detailData) =>
          detailData.groups
              .where((item) => item.id == group.id)
              .firstOrNull
              ?.displayName ??
          group.displayName,
      detailBuilder: (detailData, onChanged, onDeleted) {
        final current = detailData.groups
                .where((item) => item.id == group.id)
                .firstOrNull ??
            group;
        return _ModelGroupCard(
          group: current,
          accounts: detailData.accounts,
          localUsage: detailData.runtimeUsageByGroup[current.id] ??
              const <String, num>{},
          runtimeUsageAvailable: detailData.runtimeUsageAvailable,
          onEdit: () =>
              _editGroup(current, detailData.accounts, onChanged: onChanged),
          onDelete: () => _deleteGroup(current, onDeleted: onDeleted),
          onPolicy: () => _editGroupPolicy(current, l10n, onChanged: onChanged),
          onMemberSelected: (member) => _openGroupMemberDetails(
            current,
            member,
            detailData.accounts,
            detailData.providerCatalog,
            onChanged,
          ),
        );
      },
    );
  }
}

class _CompactDetail extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final String? status;
  final String? error;
  final _ManagementData initialData;
  final Future<_ManagementData> Function() loadLatest;
  final Future<void> Function() reload;
  final String Function(_ManagementData data) titleForData;
  final Widget Function(
    _ManagementData data,
    VoidCallback onChanged,
    VoidCallback onDeleted,
  ) detailBuilder;

  const _CompactDetail({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.status,
    this.error,
    required this.initialData,
    required this.loadLatest,
    required this.reload,
    required this.titleForData,
    required this.detailBuilder,
  });

  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ListTile(
          leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
          title: ConstrainedText(title, maxLines: 1),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedText(subtitle, maxLines: 1),
              if (status != null)
                ConstrainedText(
                  status!,
                  maxLines: 2,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.secondary),
                ),
              if (error != null)
                ConstrainedText(
                  AppLocalizations.of(context)?.llmAccountRecentError(error!) ??
                      '最近错误：$error',
                  maxLines: 2,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(context),
        ),
      );

  void open(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _CompactDetailRoute(
          title: title,
          initialData: initialData,
          loadLatest: loadLatest,
          reload: reload,
          titleForData: titleForData,
          detailBuilder: detailBuilder,
        ),
      ),
    );
  }
}

class _CompactDetailRoute extends StatefulWidget {
  final String title;
  final _ManagementData initialData;
  final Future<_ManagementData> Function() loadLatest;
  final Future<void> Function() reload;
  final String Function(_ManagementData data) titleForData;
  final Widget Function(
    _ManagementData data,
    VoidCallback onChanged,
    VoidCallback onDeleted,
  ) detailBuilder;

  const _CompactDetailRoute({
    required this.title,
    required this.initialData,
    required this.loadLatest,
    required this.reload,
    required this.titleForData,
    required this.detailBuilder,
  });

  @override
  State<_CompactDetailRoute> createState() => _CompactDetailRouteState();
}

class _CompactDetailRouteState extends State<_CompactDetailRoute> {
  late Future<_ManagementData> _dataFuture;

  @override
  void initState() {
    super.initState();
    _dataFuture = Future.value(widget.initialData);
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _dataFuture = widget.loadLatest();
    });
  }

  Future<void> _reloadAndRefresh() async {
    await widget.reload();
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    void closeIfCurrent() {
      if (!context.mounted || route?.isCurrent != true) return;
      Navigator.of(context).pop();
    }

    return FutureBuilder<_ManagementData>(
      future: _dataFuture,
      initialData: widget.initialData,
      builder: (context, snapshot) {
        final data = snapshot.data ?? widget.initialData;
        return Scaffold(
          appBar: AppBar(
            title: ConstrainedText(widget.titleForData(data), maxLines: 1),
            actions: [
              IconButton(
                tooltip: AppLocalizations.of(context)?.actionRetry ?? '刷新',
                onPressed: _reloadAndRefresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Column(
            children: [
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator(minHeight: 2),
              if (snapshot.hasError)
                MaterialBanner(
                  content: Text(
                    AppLocalizations.of(context)
                            ?.unifiedTaskLoadFailed(snapshot.error ?? '') ??
                        '读取失败，请重试。',
                  ),
                  actions: [
                    TextButton(
                      onPressed: _reloadAndRefresh,
                      child: Text(
                        AppLocalizations.of(context)?.actionRetry ?? '重试',
                      ),
                    ),
                  ],
                ),
              Expanded(
                child: SingleChildScrollView(
                  key: const PageStorageKey('llm-management-detail'),
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: widget.detailBuilder(
                        data,
                        _refresh,
                        closeIfCurrent,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<String?> _askGeminiProject(BuildContext context) {
  var input = '';
  return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) {
            final labels = MaterialLocalizations.of(context);
            final valid =
                RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(input);
            return AlertDialog(
              scrollable: true,
              title: const Text('Gemini OAuth'),
              content: TextField(
                key: const ValueKey('gemini_personal_project'),
                autofocus: true,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText:
                      AppLocalizations.of(context)?.llmAccountUiGoogleCloud ??
                          'Google Cloud project ID',
                  hintText: 'my-project-123',
                ),
                onChanged: (value) => update(() => input = value.trim()),
                onSubmitted: (_) {
                  if (valid) Navigator.pop(context, input);
                },
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(labels.cancelButtonLabel)),
                TextButton(
                    onPressed:
                        valid ? () => Navigator.pop(context, input) : null,
                    child: Text(labels.okButtonLabel)),
              ],
            );
          }));
}

Future<AccountBrowser?> _loginBrowser(
  BuildContext context,
  String connectorType, {
  bool embedded = false,
  bool website = false,
}) =>
    chooseAccountBrowser(
      linuxSiteWindow: website && !kIsWeb && Platform.isLinux
          ? () => const MethodChannel('stroom/site-window')
              .invokeMethod<bool>('supported')
          : null,
      platform: Theme.of(context).platform,
      windowsVersion: () => WebViewEnvironment.getAvailableVersion(),
      embedded: embedded,
      // Zed completes via a custom scheme intercepted inside BrowserPage.
      embeddedOnly: connectorType == 'zed-hosted',
      supportsTab: () => supportsLaunchMode(LaunchMode.inAppBrowserView),
      chooseInApp: () => _askLoginBrowser(context),
    );

Future<bool?> _askLoginBrowser(BuildContext context) async {
  if (!context.mounted) return null;
  return showDialog<bool>(
    context: context,
    builder: (context) {
      final l10n = AppLocalizations.of(context);
      return AlertDialog(
        title:
            Text(l10n?.llmOAuthBrowserChoiceTitle ?? 'Choose sign-in browser'),
        content: _boundedAuthorizationDialogContent(
          context,
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.web),
                title: Text(l10n?.llmOAuthBrowserInApp ?? 'Built-in browser'),
                onTap: () => Navigator.pop(context, true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.open_in_browser),
                title: Text(l10n?.llmOAuthBrowserSystem ?? 'System browser'),
                onTap: () => Navigator.pop(context, false),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n?.cancel ?? 'Cancel'),
          ),
        ],
      );
    },
  );
}

class _ExternalOAuthGuideDialog<T> extends StatefulWidget {
  final String connectorType;
  final Uri authorizationUri;
  final Future<T> callback;
  final Future<void>? cancelSignal;
  final AccountBrowser browser;

  const _ExternalOAuthGuideDialog({
    required this.connectorType,
    required this.authorizationUri,
    required this.callback,
    this.cancelSignal,
    required this.browser,
  });

  @override
  State<_ExternalOAuthGuideDialog<T>> createState() =>
      _ExternalOAuthGuideDialogState<T>();
}

class _ExternalOAuthGuideDialogState<T>
    extends State<_ExternalOAuthGuideDialog<T>> with RouteAware {
  bool _opening = false;
  bool _systemRetry = false;
  bool? _copied;
  bool _openFailed = false;
  bool _finished = false;
  bool _hasPendingResult = false;
  T? _pendingResult;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    unawaited(
        widget.callback.then(_finish, onError: (Object _) => _finish(null)));
    unawaited(widget.cancelSignal?.then((_) => _finish(null)));
    unawaited(_openAuthorization());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _route)) return;
    if (_route != null) rootRouteObserver.unsubscribe(this);
    _route = route;
    if (route != null) rootRouteObserver.subscribe(this, route);
  }

  @override
  void didPopNext() {
    if (!_hasPendingResult) return;
    final result = _pendingResult;
    _hasPendingResult = false;
    _pendingResult = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _finish(result));
  }

  void _finish(T? result) {
    if (_finished || !mounted) return;
    if (_route?.isCurrent != true) {
      if (_route?.isActive == true) {
        // Complete this authorization without dismissing an unrelated overlay.
        _finished = true;
        _hasPendingResult = false;
        _pendingResult = null;
        Navigator.of(context).removeRoute(_route!, result);
        return;
      }
      _hasPendingResult = true;
      _pendingResult = result;
      return;
    }
    _finished = true;
    _hasPendingResult = false;
    _pendingResult = null;
    Navigator.of(context).pop<T>(result);
  }

  Future<void> _openAuthorization() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _openFailed = false;
    });
    var opened = false;
    try {
      final tab = widget.browser == AccountBrowser.tab && !_systemRetry;
      if (tab && !await supportsLaunchMode(LaunchMode.inAppBrowserView)) {
        _systemRetry = true;
      }
      if (!mounted || _finished) return;
      opened = await launchUrl(
        widget.authorizationUri,
        mode: tab && !_systemRetry
            ? LaunchMode.inAppBrowserView
            : LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _opening = false;
      if (!opened && widget.browser == AccountBrowser.tab) _systemRetry = true;
      _openFailed = !opened;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = _oauthProviderName(widget.connectorType);
    final details = switch (widget.connectorType) {
      'codex' => l10n?.llmOAuthGuideChatGpt ??
          'This connects with your ChatGPT plan. Model access and usage limits follow that plan.',
      'gemini' || 'aistudio' => l10n?.llmOAuthGuideGoogle ??
          'Use a Google Cloud project you manage, enable the Generative Language API, and provide a Desktop OAuth client. Requests are billed to that project.',
      'gitlab-duo' => l10n?.llmOAuthGuideGitLab ??
          'Register a GitLab OAuth application with the callback and scopes shown in setup. Enter its client ID and, when required, client secret.',
      'qoder' => l10n?.llmOAuthGuideQoder ??
          'Ask your Qoder service administrator for the authorization, token, user-info URLs, client ID, and client secret required by setup.',
      _ => null,
    };
    return AlertDialog(
      title: Text(l10n?.llmOAuthGuideTitle(provider) ?? 'Connect $provider'),
      content: _boundedAuthorizationDialogContent(
        context,
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.browser == AccountBrowser.systemOnly || _systemRetry)
              Text(l10n?.llmOAuthSystemOnly ??
                  'In-app sign-in is unavailable. Use the system browser.'),
            if (_openFailed) ...[
              const SizedBox(height: 8),
              Text(
                l10n?.llmOAuthGuideOpenFailed ??
                    'Could not open the system browser. Try again or cancel.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (!_openFailed) ...[
              const SizedBox(height: 12),
              Row(children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(l10n?.llmOAuthGuideWaiting ??
                        'Waiting for authorization…')),
              ]),
            ],
            if (_openFailed)
              TextButton(
                onPressed: _opening ? null : _openAuthorization,
                child:
                    Text(l10n?.llmOAuthGuideOpenAction ?? 'Open authorization'),
              ),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(l10n?.llmOAuthGuideTroubleshootTitle ??
                  'If authorization does not return'),
              children: [
                if (details != null) Text(details),
                if (!_openFailed)
                  TextButton(
                    onPressed: _opening ? null : _openAuthorization,
                    child: Text(l10n?.llmOAuthGuideOpenAgain ?? 'Open again'),
                  ),
                // A ChatGPT reauthorization URL can carry a stored ID token.
                if (!widget.authorizationUri.queryParameters.keys.any(
                  (key) =>
                      key.toLowerCase().contains('token') ||
                      key.toLowerCase().contains('secret'),
                ))
                  TextButton.icon(
                    onPressed: () async {
                      try {
                        await Clipboard.setData(
                          ClipboardData(
                              text: widget.authorizationUri.toString()),
                        );
                        if (mounted) setState(() => _copied = true);
                      } catch (_) {
                        if (mounted) setState(() => _copied = false);
                      }
                    },
                    icon: const Icon(Icons.copy),
                    label: Text(_copied == true
                        ? l10n?.chatCopied ?? 'Copied'
                        : l10n?.llmOAuthCopyLink ?? 'Copy sign-in link'),
                  ),
                if (_copied == false)
                  Text(l10n?.batchRunCopyFailed ?? 'Copy failed. Try again.'),
                Text(l10n?.llmOAuthGuideTroubleshoot ??
                    'Use the same device and leave Stroom open while you sign in. You can reopen the authorization page. If it fails, cancel and start authorization again from the account editor; the existing account is kept.'),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _finish(null),
          child: Text(l10n?.cancel ?? 'Cancel'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    rootRouteObserver.unsubscribe(this);
    super.dispose();
  }
}

class _DeviceAuthorizationDialog extends StatefulWidget {
  final String providerName;
  final Future<AiGatewayOAuthDeviceAuthorization> Function() onRetry;

  const _DeviceAuthorizationDialog({
    required this.providerName,
    required this.onRetry,
  });

  @override
  State<_DeviceAuthorizationDialog> createState() =>
      _DeviceAuthorizationDialogState();
}

class _DeviceAuthorizationDialogState
    extends State<_DeviceAuthorizationDialog> {
  AiGatewayOAuthDeviceAuthorization? _authorization;
  Timer? _expiryTimer;
  int? _remainingSeconds;
  bool _expired = false;
  bool _failed = false;
  bool _retrying = false;
  bool _completed = false;
  bool _closed = false;
  bool _codeCopied = false;
  bool _copyFailed = false;
  String? _openError;
  Route<dynamic>? _dialogRoute;
  Route<bool>? _verificationBrowserRoute;

  Widget _browserButton({
    required String actionLabel,
    required String buttonLabel,
    required Key key,
    required VoidCallback? onPressed,
    required IconData icon,
    required bool filled,
  }) {
    final label = Text(buttonLabel, semanticsLabel: actionLabel);
    final button = filled
        ? FilledButton.icon(
            key: key,
            onPressed: onPressed,
            icon: Icon(icon),
            label: label,
          )
        : OutlinedButton.icon(
            key: key,
            onPressed: onPressed,
            icon: Icon(icon),
            label: label,
          );
    return Tooltip(message: actionLabel, child: button);
  }

  Widget _deviceAuthorizationBrowserButtons(
    AppLocalizations? l10n, {
    required bool approvalReceived,
    required bool supportsInAppBrowser,
  }) {
    final enabled = !approvalReceived && !_failed && !_expired && !_retrying;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (supportsInAppBrowser)
          _browserButton(
            key: const ValueKey('device_authorization_open_in_app'),
            onPressed: enabled ? _openInApp : null,
            icon: Icons.web,
            filled: true,
            actionLabel: l10n?.llmDeviceAuthorizationOpenInApp(
                  widget.providerName,
                ) ??
                'Open ${widget.providerName} in Stroom',
            buttonLabel: l10n?.llmDeviceAuthorizationInAppShort ?? 'In Stroom',
          ),
        if (_redirectHandler == null)
          _browserButton(
            key: const ValueKey('device_authorization_open_system'),
            onPressed: enabled ? _openSystem : null,
            icon: Icons.open_in_browser,
            filled: !supportsInAppBrowser,
            actionLabel: l10n?.llmDeviceAuthorizationOpenSystem(
                  widget.providerName,
                ) ??
                'Open ${widget.providerName} in system browser',
            buttonLabel: l10n?.llmDeviceAuthorizationSystemBrowserShort ??
                'System browser',
          ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _retry();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dialogRoute ??= ModalRoute.of(context);
  }

  void _watchCompletion() {
    final authorization = _authorization;
    if (authorization == null) return;
    authorization.approvalSignal.then<void>((_) {
      if (mounted && !_closed && identical(_authorization, authorization)) {
        _expiryTimer?.cancel();
        setState(() => _remainingSeconds = null);
      }
    }, onError: (Object _) {});
    authorization.completed.then(
      (account) {
        if (mounted && !_closed && identical(_authorization, authorization)) {
          _completed = true;
          final navigator = Navigator.of(context);
          final browserRoute = _verificationBrowserRoute;
          if (browserRoute?.navigator == navigator) {
            navigator.removeRoute(browserRoute!);
          }
          final dialogRoute = _dialogRoute;
          if (dialogRoute?.navigator == navigator) {
            navigator.removeRoute(dialogRoute!, account);
          } else {
            navigator.pop(account);
          }
        }
      },
      onError: (Object _) {
        if (mounted && !_closed && identical(_authorization, authorization)) {
          setState(() => _failed = true);
          _dismissVerificationBrowser();
        }
      },
    );
  }

  void _closeDialog() {
    _closed = true;
    if (!_completed) _authorization?.cancel();
  }

  void _updateExpiry() {
    final authorization = _authorization;
    if (authorization == null || !mounted) return;
    if (authorization.approvalReceived) {
      _expiryTimer?.cancel();
      if (_remainingSeconds != null) setState(() => _remainingSeconds = null);
      return;
    }
    final expiresAt = authorization.expiresAt;
    if (expiresAt == null) return;
    final duration = expiresAt.difference(DateTime.now());
    final expired = duration <= Duration.zero;
    final remaining = expired ? 0 : (duration.inMilliseconds + 999) ~/ 1000;
    setState(() {
      _remainingSeconds = remaining > 0 ? remaining : 0;
      if (expired && !_expired) {
        _expired = true;
        _authorization?.cancel();
      }
    });
    if (expired) {
      _expiryTimer?.cancel();
      _dismissVerificationBrowser();
    }
  }

  Uri get _openUri {
    final authorization = _authorization!;
    final complete = authorization.verificationUriComplete;
    return complete == authorization.verificationUri
        ? authorization.verificationUri
        : complete;
  }

  bool Function(Uri)? get _redirectHandler {
    final auth = _authorization;
    return auth is InAppDeviceRedirect
        ? (auth as InAppDeviceRedirect).redirectHandler
        : null;
  }

  Future<void> _openInApp() async {
    setState(() => _openError = null);
    final navigator = Navigator.of(context);
    final route = MaterialPageRoute<bool>(
      builder: (_) => BrowserPage(
        initialUrl: _openUri.toString(),
        oauthRedirectHandler: _redirectHandler,
        sensitiveNavigation: true,
        closeOnInitialUrlFailure: true,
      ),
    );
    _verificationBrowserRoute = route;
    final result = await navigator.push<bool>(route);
    if (identical(_verificationBrowserRoute, route)) {
      _verificationBrowserRoute = null;
    }
    if (mounted && result == false) setState(() => _openError = 'failed');
  }

  void _dismissVerificationBrowser() {
    final route = _verificationBrowserRoute;
    final navigator = route?.navigator;
    if (route != null && navigator != null) {
      dismissAuthorizationBrowserRoute(navigator, route);
    }
  }

  Future<void> _openSystem() async {
    final authorization = _authorization;
    if (authorization == null || _closed) return;
    final uri = _openUri;
    setState(() => _openError = null);
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened &&
          mounted &&
          !_closed &&
          identical(_authorization, authorization)) {
        setState(() => _openError = 'failed');
      }
    } catch (_) {
      if (mounted && !_closed && identical(_authorization, authorization)) {
        setState(() => _openError = 'failed');
      }
    }
  }

  Future<void> _retry() async {
    if (_authorization?.approvalReceived == true && !_failed) return;
    setState(() {
      _retrying = true;
      _openError = null;
      _codeCopied = false;
      _copyFailed = false;
    });
    _expiryTimer?.cancel();
    final previous = _authorization;
    _authorization = null;
    previous?.cancel();
    setState(() {
      _remainingSeconds = null;
      _expired = false;
      _failed = false;
    });
    try {
      final next = await widget.onRetry();
      if (!mounted || _closed) {
        next.completed.ignore();
        next.cancel();
        return;
      }
      setState(() {
        _authorization = next;
        _remainingSeconds = null;
        _expired = false;
        _failed = false;
        _retrying = false;
      });
      _watchCompletion();
      _updateExpiry();
      // Let users copy a manual code before leaving Stroom. A complete
      // link needs no copy step. Keep a launch button for blocked popups.
      if (!_expired &&
          !next.approvalReceived &&
          next.hasCompleteVerificationUri &&
          !hasAccountWebView(Theme.of(context).platform)) {
        unawaited(_openSystem());
      }
      if (next.expiresAt != null) {
        _expiryTimer = Timer.periodic(
          const Duration(seconds: 1),
          (_) => _updateExpiry(),
        );
      }
    } catch (_) {
      if (mounted && !_closed) {
        setState(() {
          _failed = true;
          _retrying = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final remaining = _remainingSeconds;
    final authorization = _authorization;
    if (authorization == null) {
      return PopScope<AiGatewayAccount>(
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) _closeDialog();
        },
        child: AlertDialog(
          title: Text(
            l10n?.llmDeviceAuthorizationTitle(widget.providerName) ??
                'Connect ${widget.providerName}',
          ),
          content: _failed
              ? _boundedAuthorizationDialogContent(
                  context,
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      l10n?.llmProviderAuthorizationFailed(
                            widget.providerName,
                          ) ??
                          '${widget.providerName} authorization failed. Try again.',
                    ),
                  ),
                )
              : Semantics(
                  liveRegion: true,
                  label: l10n?.llmDeviceAuthorizationWaiting(
                        widget.providerName,
                      ) ??
                      'Starting ${widget.providerName} authorization…',
                  child: const SizedBox(
                    height: 56,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
          actions: [
            TextButton(
              onPressed: _retrying ? null : _retry,
              child: Text(
                l10n?.llmDeviceAuthorizationRetry ?? 'Get a new code',
              ),
            ),
            TextButton(
              key: const ValueKey('device_authorization_cancel'),
              onPressed: () {
                _closeDialog();
                Navigator.of(context).pop();
              },
              child: Text(l10n?.cancel ?? 'Cancel'),
            ),
          ],
        ),
      );
    }
    final timeText = remaining == null
        ? null
        : '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}';
    final completeAvailable = authorization.hasCompleteVerificationUri;
    final approvalReceived = authorization.approvalReceived;
    final progressStatus = approvalReceived
        ? (l10n?.llmDeviceAuthorizationFinishing(widget.providerName) ??
            'Approval received. Finishing ${widget.providerName} setup…')
        : (l10n?.llmDeviceAuthorizationWaiting(widget.providerName) ??
            'Waiting for ${widget.providerName}…');
    final supportsInAppBrowser = hasAccountWebView(Theme.of(context).platform);
    final guidance = _redirectHandler != null
        ? (Localizations.localeOf(context).languageCode == 'zh'
            ? '在 Stroom 内完成 Inf Code 授权，成功后将自动返回。'
            : 'Authorize Inf Code in Stroom. This page will close automatically after approval.')
        : completeAvailable
            ? (l10n?.llmDeviceAuthorizationCompleteLink(widget.providerName) ??
                'Open the ${widget.providerName} link; it may fill in the code automatically.')
            : (l10n?.llmDeviceAuthorizationPasteCode(widget.providerName) ??
                'Open ${widget.providerName} verification and enter this code.');

    return PopScope<AiGatewayAccount>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closeDialog();
        }
      },
      child: AlertDialog(
        title: Text(
          l10n?.llmDeviceAuthorizationTitle(widget.providerName) ??
              'Connect ${widget.providerName}',
        ),
        content: _boundedAuthorizationDialogContent(
          context,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              if (authorization.userCode.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          authorization.userCode,
                          key: const ValueKey('device_authorization_code'),
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        tooltip:
                            l10n?.llmDeviceAuthorizationCopyCode ?? 'Copy code',
                        onPressed: () async {
                          setState(() {
                            _codeCopied = false;
                            _copyFailed = false;
                          });
                          try {
                            await Clipboard.setData(
                              ClipboardData(text: authorization.userCode),
                            );
                          } catch (_) {
                            if (context.mounted &&
                                !_closed &&
                                identical(_authorization, authorization)) {
                              setState(() => _copyFailed = true);
                            }
                            return;
                          }
                          if (!context.mounted ||
                              _closed ||
                              !identical(_authorization, authorization)) {
                            return;
                          }
                          setState(() {
                            _codeCopied = true;
                            _copyFailed = false;
                          });
                        },
                        icon: const Icon(Icons.copy),
                      ),
                    ],
                  ),
                ),
              if (_codeCopied) ...[
                const SizedBox(height: 6),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    l10n?.llmDeviceAuthorizationCodeCopied ??
                        'Verification code copied.',
                    key: const ValueKey('device_authorization_copied'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ],
              if (_copyFailed) ...[
                const SizedBox(height: 6),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    l10n?.llmDeviceAuthorizationCopyFailed ??
                        'Could not copy the code. Select it above and copy it manually.',
                    key: const ValueKey('device_authorization_copy_error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              if (remaining != null && !approvalReceived)
                Text(
                  widget.providerName == 'Freebuff'
                      ? (Localizations.localeOf(context).languageCode == 'zh'
                          ? '本次配对链接将在 $timeText 后失效。登录后的有效期由 Freebuff 决定。'
                          : 'Pairing link expires in $timeText. Freebuff determines how long you stay signed in.')
                      : l10n?.llmDeviceAuthorizationExpiresIn(timeText!) ??
                          'Code expires in $timeText',
                  key: const ValueKey('device_authorization_countdown'),
                )
              else if (!approvalReceived)
                Text(
                  l10n?.llmDeviceAuthorizationExpiryUnavailable ??
                      'The provider does not publish a code expiry. Keep this dialog open; cancel and start again if approval stops responding.',
                ),
              const SizedBox(height: 12),
              if (!supportsInAppBrowser)
                Text(l10n?.llmOAuthSystemOnly ??
                    'In-app sign-in is unavailable. Use the system browser.'),
              if (authorization.userCode.isNotEmpty) Text(guidance),
              const SizedBox(height: 8),
              _deviceAuthorizationBrowserButtons(
                l10n,
                approvalReceived: approvalReceived,
                supportsInAppBrowser: supportsInAppBrowser,
              ),
              if (_openError != null) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    !supportsInAppBrowser
                        ? (l10n?.llmDeviceAuthorizationLinuxBrowserFailed(
                              widget.providerName,
                            ) ??
                            'Could not open ${widget.providerName}. Set a default system browser, then retry or copy the code.')
                        : (l10n?.llmDeviceAuthorizationOpenFailed ??
                            'Could not open the verification page. Try the other browser option or copy the code.'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              if (_failed || (!approvalReceived && _expired)) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _expired && !approvalReceived
                        ? (l10n?.llmDeviceAuthorizationExpired ??
                            'This code has expired. Start a new authorization to get another code.')
                        : (l10n?.llmProviderAuthorizationFailed(
                              widget.providerName,
                            ) ??
                            '${widget.providerName} authorization failed. Try again with a new code.'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Semantics(
                      label: progressStatus,
                      child: const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(progressStatus),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (_failed ||
              (!approvalReceived &&
                  (_expired || authorization.expiresAt == null)))
            TextButton(
              onPressed: _retrying ? null : _retry,
              child: _retrying
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n?.llmDeviceAuthorizationRetry ?? 'Get a new code'),
            ),
          TextButton(
            key: const ValueKey('device_authorization_cancel'),
            onPressed: () {
              _closeDialog();
              Navigator.of(context).pop();
            },
            child: Text(l10n?.cancel ?? 'Cancel'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    if (!_completed && !_closed) _authorization?.cancel();
    super.dispose();
  }
}

bool _canAuthorizePersonal(AiGatewayFacade gateway, String provider) {
  final auth = gateway.oauthAuthorization;
  return !kIsWeb &&
      auth is PersonalGrantAvailability &&
      (auth as PersonalGrantAvailability).supportsPersonalGrant(provider);
}

class _ManagementData {
  final Set<String> personalProviders;
  final List<AiGatewayAccount> accounts;
  final List<AiGatewayModelGroup> groups;
  final AiGatewayProviderCatalog providerCatalog;
  final Map<String, Map<String, num>> runtimeUsageByAccount;
  final Map<String, Map<String, num>> runtimeUsageByGroup;
  final bool runtimeUsageAvailable;

  const _ManagementData({
    required this.personalProviders,
    required this.accounts,
    required this.groups,
    required this.providerCatalog,
    required this.runtimeUsageByAccount,
    required this.runtimeUsageByGroup,
    required this.runtimeUsageAvailable,
  });
}

class _LoadFailure extends StatelessWidget {
  final VoidCallback onRetry;

  const _LoadFailure({required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AppLocalizations.of(context)?.llmAccountUiTheAccountOr ??
                  '账号或模型组无法读取。',
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(AppLocalizations.of(context)?.actionRetry ?? '重试'),
            ),
          ],
        ),
      );
}

class _IdentityIcon extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _IdentityIcon({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: color, size: 26),
      );
}

class _DetailSection extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  final List<Widget> children;

  const _DetailSection({
    required this.icon,
    required this.title,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final heading = Row(
                    children: [
                      Icon(icon, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          title,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  );
                  if (trailing == null) return heading;
                  if (constraints.maxWidth >= 900) {
                    return Row(
                      children: [
                        Expanded(child: heading),
                        const SizedBox(width: 12),
                        trailing!,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heading,
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: trailing!,
                      ),
                    ],
                  );
                },
              ),
              const Divider(height: 20),
              ...children,
            ],
          ),
        ),
      );
}

class _StatusSummary extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final AiGatewayAccountStatus status;

  const _StatusSummary({
    required this.icon,
    required this.label,
    required this.description,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final color = status == AiGatewayAccountStatus.ready
        ? Theme.of(context).colorScheme.primary
        : status == AiGatewayAccountStatus.needsAttention
            ? Theme.of(context).colorScheme.error
            : Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
                Text(description, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _KeyValueRow({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ConstrainedText(
                label,
                maxLines: 2,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: ConstrainedText(
                value,
                maxLines: 3,
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
}

class _ProtocolListDetailRow extends StatelessWidget {
  final String label;
  final List<String> protocols;

  const _ProtocolListDetailRow({required this.label, required this.protocols});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.hub_outlined,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  for (final protocol in protocols) ...[
                    const SizedBox(height: 5),
                    if (apiProtocolLabels[protocol] case final name?)
                      Text(name, style: Theme.of(context).textTheme.bodyMedium),
                    Text(
                      protocol
                          .replaceAll('.', '.\u200b')
                          .replaceAll('_', '_\u200b'),
                      softWrap: true,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontFamily: 'monospace'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}

class _DetailTextRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _DetailTextRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      );
}

class _NoticeRow extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool error;

  const _NoticeRow({
    required this.icon,
    required this.text,
    this.error = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = error
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: color)),
          ),
        ],
      ),
    );
  }
}

class _EmptySectionMessage extends StatelessWidget {
  final IconData icon;
  final String text;

  const _EmptySectionMessage({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      );
}

class _AccountModelsSection extends StatefulWidget {
  final List<AiGatewayUpstreamModel> models;
  final VoidCallback onRefresh;
  final ValueChanged<AiGatewayUpstreamModel> onModelSelected;
  final ValueChanged<AiGatewayUpstreamModel> onEditModel;

  const _AccountModelsSection({
    required this.models,
    required this.onRefresh,
    required this.onModelSelected,
    required this.onEditModel,
  });

  @override
  State<_AccountModelsSection> createState() => _AccountModelsSectionState();
}

class _AccountModelsSectionState extends State<_AccountModelsSection> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final query = _query.trim().toLowerCase();
    final models = widget.models.where(
      (model) =>
          query.isEmpty ||
          model.displayName.toLowerCase().contains(query) ||
          model.upstreamModelId.toLowerCase().contains(query),
    );
    final hasCatalogModels = widget.models.any(
      (model) => model.config['catalogSource'] is String,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.models.length >= 5) ...[
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: l10n?.llmAccountUiSearchModels ?? 'Search models',
              hintText:
                  l10n?.llmAccountUiSearchModelsHint ?? 'Name or upstream ID',
              isDense: true,
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 8),
        ],
        if (widget.models.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              hasCatalogModels
                  ? l10n?.llmAccountUiCatalogGuidance ??
                      'Provider catalog entries can be refreshed; local model settings remain editable.'
                  : l10n?.llmAccountUiManualGuidance ??
                      'Manual model entries can be managed in the catalog editor.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (widget.models.isEmpty)
          _EmptySectionMessage(
            icon: Icons.smart_toy_outlined,
            text: l10n?.llmNoModelsConfigured ?? 'No models configured.',
          )
        else if (models.isEmpty)
          _EmptySectionMessage(
            icon: Icons.search_off,
            text: l10n?.llmAccountUiNoMatchingModels ?? 'No matching models.',
          )
        else
          for (final model in models)
            _AccountModelRow(
              model: model,
              onTap: () => widget.onModelSelected(model),
              onEdit: () => widget.onEditModel(model),
            ),
      ],
    );
  }
}

class _AccountModelRow extends StatelessWidget {
  final AiGatewayUpstreamModel model;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  const _AccountModelRow({
    required this.model,
    required this.onTap,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final capabilities = model.capabilities.entries
        .where(
          (entry) => const {
            'chat',
            'vision',
            'tools',
            'reasoning',
            'audio',
          }.contains(entry.key),
        )
        .take(3)
        .toList();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.smart_toy,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: ConstrainedText(model.displayName, maxLines: 1),
      subtitle: capabilities.isEmpty
          ? Text(
              AppLocalizations.of(context)?.llmAccountUiAbilityUnknown ??
                  '能力未知',
            )
          : Wrap(
              spacing: 8,
              runSpacing: 2,
              children: [
                for (final entry in capabilities)
                  _ModelCapabilityIcon(entry.key, entry.value),
              ],
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: AppLocalizations.of(context)?.llmAccountUiEditModel ??
                'Edit model',
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}

// Never open a user-supplied endpoint or put a credential in a browser URL.
Uri? _websiteLogin(String connector, String auth, Object? base) {
  if (kIsWeb) return null;
  final address = switch (auth) {
    'session_token' => const {
        'copilot-m365-web': 'https://m365.cloud.microsoft/chat',
        'copilot-web': 'https://copilot.microsoft.com',
        'venice-web': 'https://venice.ai',
        'uc': 'https://uncensored.com',
        'adapta-web': 'https://agent.adapta.one',
        'chatplayground': 'https://app.chatplayground.ai',
        'promptql': 'https://prompt.ql.app',
        'twinmind': 'https://twinmind.com',
        'syntx': 'https://syntx.ai',
      }[connector],
    'cookie'
        when connector == 'custom-openai-endpoint' ||
            connector == 'openai-compatibility' =>
      const {
        conolBase: 'https://conol.ai',
        grokBase: 'https://grok.com',
        claudeWebBase: 'https://claude.ai',
        geminiWebBase: 'https://gemini.google.com',
        museBase: 'https://www.meta.ai',
        perplexityBase: 'https://www.perplexity.ai',
        blackboxBase: 'https://app.blackbox.ai',
        arenaBase: 'https://arena.ai',
        t3Base: 'https://t3.chat',
        innerAiBase: 'https://innerai.com',
        yuanbaoBase: 'https://yuanbao.tencent.com',
        huggingChatBase: 'https://huggingface.co/chat',
        poeWebBase: 'https://poe.com',
        vercelBase: 'https://v0.dev',
        zenMuxStudioBase: 'https://zenmux.ai',
        notionBase: 'https://www.notion.so/login',
        hyperAgentBase: 'https://hyperagent.com',
        notrackBase: 'https://notrack.ai',
      }[base],
    _ => null,
  };
  return address == null ? null : Uri.parse(address);
}

String _accountActionLabel(AiGatewayAccount account, AppLocalizations? l10n) {
  if (account.status == AiGatewayAccountStatus.needsAttention &&
      _websiteLogin(account.connectorType, account.authType,
              account.endpointConfig['baseUrl']) !=
          null) {
    return l10n?.llmReauthorize ?? '重新授权';
  }
  if (account.authType == 'personal' ||
      (account.status == AiGatewayAccountStatus.needsAttention &&
          account.authType == 'oauth')) {
    return l10n?.llmReauthorize ?? '重新授权';
  }
  if (account.status == AiGatewayAccountStatus.needsAttention &&
      (account.hasCredential ||
          account.authType == 'api_key' ||
          account.authType == 'api-key')) {
    return l10n?.llmAccountUiEditCredentials ?? '更新 API 凭据';
  }
  return l10n?.llmAccountUiEditAccount ?? '编辑账号';
}

String _capabilityDisplayName(AppLocalizations? l10n, String capability) =>
    switch (capability) {
      'chat' => l10n?.llmAccountCapabilityChat ?? 'Chat',
      'vision' => l10n?.llmAccountCapabilityVision ?? 'Vision',
      'tools' => l10n?.llmAccountCapabilityTools ?? 'Tools',
      'reasoning' => l10n?.llmAccountCapabilityReasoning ?? 'Reasoning',
      'audio' => l10n?.llmAccountCapabilityAudio ?? 'Audio',
      'streaming' => l10n?.llmAccountCapabilityStreaming ?? 'Streaming',
      'textOnly' => l10n?.llmAccountCapabilityTextOnly ?? 'Text only',
      'contextLength' => l10n?.llmContextLength ?? 'Context length',
      'supportedApiProtocols' =>
        l10n?.llmAccountUiSupportedProtocols ?? 'Supported protocols',
      _ => capability.replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (match) => '${match[1]} ${match[2]}',
        ),
    };

String _capabilityDisplayValue(AppLocalizations? l10n, Object? value) {
  if (value == true) return l10n?.llmAccountCapabilitySupported ?? 'Supported';
  if (value == false) {
    return l10n?.llmAccountCapabilityUnsupported ?? 'Unsupported';
  }
  if (value == null) return l10n?.llmAccountCapabilityUnknown ?? 'Unknown';
  if (value is Iterable) return value.map((item) => '$item').join(', ');
  return '$value';
}

class _ModelCapabilityIcon extends StatelessWidget {
  final String capability;
  final Object? value;

  const _ModelCapabilityIcon(this.capability, this.value);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final supported = value == true;
    final icon = switch (capability) {
      'chat' => Icons.chat_bubble_outline,
      'vision' => Icons.visibility_outlined,
      'tools' => Icons.handyman_outlined,
      'reasoning' => Icons.psychology_outlined,
      'audio' => Icons.graphic_eq,
      _ => Icons.help_outline,
    };
    final label =
        '${_capabilityDisplayName(l10n, capability)} · ${_capabilityDisplayValue(l10n, value)}';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        child: Icon(
          icon,
          size: 17,
          color: supported
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _AccountModelDetailPage extends StatelessWidget {
  final AiGatewayAccount account;
  final AiGatewayUpstreamModel model;
  final AiGatewayProviderCatalog providerCatalog;
  final Future<bool> Function() onEditAccount;
  final Future<bool> Function(AiGatewayUpstreamModel model) onEditModel;

  const _AccountModelDetailPage({
    required this.account,
    required this.model,
    required this.providerCatalog,
    required this.onEditAccount,
    required this.onEditModel,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = providerCatalog.findProvider(account.connectorType);
    final source = model.config['catalogSource'];
    final protocol = model.config['apiProtocolOverride'];
    final accountApiProtocol = account.endpointConfig['apiProtocol'];
    final accountLegacyProtocol = account.endpointConfig['chatProtocol'] ??
        account.endpointConfig['endpointType'];
    final effectiveProtocol = configuredApiProtocol(
      modelOverride: protocol is String ? protocol : null,
      modelLegacyEndpointType: null,
      supplierProtocol:
          accountApiProtocol is String ? accountApiProtocol : null,
      supplierLegacyEndpointType:
          accountLegacyProtocol is String ? accountLegacyProtocol : null,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l10n?.llmModelsCapabilitiesHeading ?? '模型')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          _IdentityIcon(
                            icon: Icons.smart_toy,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  model.displayName,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                Text(
                                  '${account.displayName} · ${provider?.displayName ?? account.connectorType}',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _DetailSection(
                    icon: Icons.info_outline,
                    title: l10n?.assistantBasicTab ?? '基本信息',
                    children: [
                      _KeyValueRow(
                        label: l10n?.modelIdLabel ?? '上游模型 ID',
                        value: model.upstreamModelId,
                        icon: Icons.fingerprint,
                      ),
                      _KeyValueRow(
                        label: l10n?.llmAccountLabel ?? '账号',
                        value: account.displayName,
                        icon: Icons.business,
                      ),
                      _KeyValueRow(
                        label: l10n?.llmModelApiProtocolLabel ?? 'API protocol',
                        value: protocol is String
                            ? protocol
                            : '${l10n?.llmAccountUiInheritProtocol ?? 'Inherit account default'} · $effectiveProtocol',
                        icon: Icons.hub_outlined,
                      ),
                      if (source is String)
                        _KeyValueRow(
                          label: l10n?.llmAccountUiCatalogSource ??
                              'Catalog source',
                          value: source,
                          icon: Icons.source_outlined,
                        ),
                    ],
                  ),
                  _DetailSection(
                    icon: Icons.tune,
                    title: l10n?.llmModelsCapabilitiesHeading ?? '能力',
                    children: model.capabilities.isEmpty
                        ? [
                            _EmptySectionMessage(
                              icon: Icons.help_outline,
                              text: l10n?.llmAccountUiAbilityUnknown ?? '能力未知',
                            ),
                          ]
                        : [
                            for (final entry in model.capabilities.entries)
                              if (entry.key == 'supportedApiProtocols' &&
                                  entry.value is Iterable)
                                _ProtocolListDetailRow(
                                  label: _capabilityDisplayName(
                                    l10n,
                                    entry.key,
                                  ),
                                  protocols: (entry.value as Iterable)
                                      .whereType<String>()
                                      .toList(),
                                )
                              else
                                _KeyValueRow(
                                  label: _capabilityDisplayName(
                                    l10n,
                                    entry.key,
                                  ),
                                  value: _capabilityDisplayValue(
                                    l10n,
                                    entry.value,
                                  ),
                                  icon: Icons.check_circle_outline,
                                ),
                          ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () async {
                          final route = ModalRoute.of(context);
                          final saved = await onEditModel(model);
                          if (saved &&
                              context.mounted &&
                              route?.isCurrent == true) {
                            Navigator.of(context).maybePop();
                          }
                        },
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(
                          l10n?.llmAccountUiEditModel ?? 'Edit model',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final route = ModalRoute.of(context);
                          final saved = await onEditAccount();
                          if (saved &&
                              context.mounted &&
                              route?.isCurrent == true) {
                            Navigator.of(context).maybePop();
                          }
                        },
                        icon: const Icon(Icons.settings_outlined),
                        label: Text(
                          l10n?.llmAccountUiEditAccount ?? 'Edit account',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupMemberDetailPage extends StatelessWidget {
  final AiGatewayModelGroup group;
  final AiGatewayModelGroupMember member;
  final List<AiGatewayAccount> accounts;
  final AiGatewayProviderCatalog providerCatalog;
  final Future<bool> Function() onEditGroup;

  const _GroupMemberDetailPage({
    required this.group,
    required this.member,
    required this.accounts,
    required this.providerCatalog,
    required this.onEditGroup,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final account =
        accounts.where((item) => item.id == member.accountId).firstOrNull;
    final model = account?.models
        .where((item) => item.upstreamModelId == member.upstreamModelId)
        .firstOrNull;
    final name = model?.displayName.isNotEmpty == true
        ? model!.displayName
        : member.upstreamModelId;
    final provider = account == null
        ? null
        : providerCatalog.findProvider(account.connectorType);
    return Scaffold(
      appBar: AppBar(title: Text(l10n?.llmMembersHeading ?? '模型组成员')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          _IdentityIcon(
                            icon: Icons.smart_toy,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                Text(
                                  '${account?.displayName ?? l10n?.llmRouteDecisionAccountMissing ?? '账号已删除'} · ${provider?.displayName ?? account?.connectorType ?? ''}',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (account == null ||
                      account.status == AiGatewayAccountStatus.paused)
                    _NoticeRow(
                      icon: Icons.warning_amber_outlined,
                      error: account == null,
                      text: account == null
                          ? l10n?.llmRouteDecisionAccountMissing ?? '账号已删除'
                          : _connectionExplanation(account.status, l10n),
                    ),
                  _DetailSection(
                    icon: Icons.hub_outlined,
                    title: l10n?.llmModelGroupsTab ?? '模型组',
                    children: [
                      _KeyValueRow(
                        label: l10n?.llmAccountUiModelGroupName ?? '模型组',
                        value: group.displayName,
                        icon: Icons.hub_outlined,
                      ),
                      _KeyValueRow(
                        label: l10n?.llmPriorityTierLabel ?? '优先级层级',
                        value: '${member.priorityTier}',
                        icon: Icons.low_priority,
                      ),
                      _KeyValueRow(
                        label: l10n?.llmAccountUiLocalModel ?? '本地模型引用 ID',
                        value: member.localModelId ?? group.id,
                        icon: Icons.link,
                      ),
                      _KeyValueRow(
                        label: l10n?.llmAccountUiModelID ?? '上游模型 ID',
                        value: member.upstreamModelId,
                        icon: Icons.fingerprint,
                      ),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final route = ModalRoute.of(context);
                        final saved = await onEditGroup();
                        if (saved &&
                            context.mounted &&
                            route?.isCurrent == true) {
                          Navigator.of(context).maybePop();
                        }
                      },
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(l10n?.llmEdit ?? '编辑模型组成员'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  final bool personalUnavailable;
  final AiGatewayAccount account;
  final AiGatewayProviderCatalog providerCatalog;
  final String? recentError;
  final Map<String, num> localUsage;
  final bool runtimeUsageAvailable;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onPolicy;
  final ValueChanged<AiGatewayUpstreamModel> onModelSelected;
  final VoidCallback onRefreshModels;
  final ValueChanged<AiGatewayUpstreamModel> onEditModel;
  final VoidCallback onTogglePaused;

  const _AccountCard({
    required this.personalUnavailable,
    required this.account,
    required this.providerCatalog,
    required this.recentError,
    required this.localUsage,
    required this.runtimeUsageAvailable,
    required this.onEdit,
    required this.onDelete,
    required this.onPolicy,
    required this.onModelSelected,
    required this.onRefreshModels,
    required this.onEditModel,
    required this.onTogglePaused,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final connector = providerCatalog.findProvider(account.connectorType);
    final authLimitation = connector?.authTypeLimitations[account.authType];
    final quotaRows = [
      ..._quotaRows(account.usageByWindow, l10n),
      ..._accountQuotaRows(account, l10n),
    ];
    final policyRows = _policyWindowLimitRows(account.policy, l10n);
    final unsupportedChat = connector?.supportsChatAdapter != true ||
        !LlmConnectorRegistry.isChatAdapterAuthTypeSupported(
          account.connectorType,
          account.authType,
        );
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _IdentityIcon(icon: Icons.dns, color: cs.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedText(
                        account.displayName,
                        style: Theme.of(context).textTheme.titleLarge,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 2),
                      ConstrainedText(
                        connector?.displayName ?? account.connectorType,
                        maxLines: 1,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                  onSelected: (value) {
                    if (value == 'edit') onEdit();
                    if (value == 'pause' || value == 'resume') onTogglePaused();
                    if (value == 'policy') onPolicy();
                    if (value == 'delete') onDelete();
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Text(l10n?.llmEdit ?? '编辑账号'),
                    ),
                    PopupMenuItem(
                      value: account.status == AiGatewayAccountStatus.paused
                          ? 'resume'
                          : 'pause',
                      child: Text(
                        account.status == AiGatewayAccountStatus.paused
                            ? l10n?.llmAccountUiResume ?? 'Resume account'
                            : l10n?.llmAccountUiPause ?? 'Pause account',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'policy',
                      child: Text(l10n?.llmAccountUiQuotaAnd ?? '额度与并发策略'),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        l10n?.llmDelete ?? '删除账号',
                        style: TextStyle(color: cs.error),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _DetailSection(
          icon: Icons.link,
          title: l10n?.llmConnectionStatusLabel ?? '连接状态',
          trailing: personalUnavailable
              ? null
              : FilledButton.tonalIcon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(_accountActionLabel(account, l10n)),
                ),
          children: [
            _StatusSummary(
              icon: _statusIcon(account.status),
              label: _statusLabel(account.status, l10n),
              description: personalUnavailable
                  ? l10n?.llmPersonalUnavailable ??
                      '当前版本暂不支持个人账号登录。API 密钥无法续期此账号。'
                  : _connectionExplanation(account.status, l10n),
              status: account.status,
            ),
            _KeyValueRow(
              label: l10n?.llmAuthenticationMethodLabel ?? '认证方式',
              value: _authLabel(
                account.authType,
                connectorType: account.connectorType,
                l10n: l10n,
              ),
              icon: Icons.lock_outline,
            ),
            _DetailTextRow(
              icon: Icons.verified_user_outlined,
              text: l10n?.llmAccountAuthSource(
                    _authSourceLabel(account, connector, l10n),
                  ) ??
                  '授权来源：${_authSourceLabel(account, connector, l10n)}',
            ),
            if (account.connectorType == 'openference' ||
                account.connectorType == 'openference-api')
              _NoticeRow(
                icon: Icons.info_outline,
                text: l10n?.llmOpenferenceCatalogNote ??
                    '可用模型取决于 Openference 账号计划；离线模型目录不代表已获授权。',
              ),
            if (authLimitation != null)
              _NoticeRow(
                icon: Icons.warning_amber_outlined,
                text: authLimitation,
              ),
            if (unsupportedChat)
              _NoticeRow(
                icon: Icons.chat_bubble_outline,
                text:
                    '${l10n?.llmAccountUiChatAdapterDoes ?? 'ChatAdapter 暂不支持此连接器。'} ${l10n?.llmAccountUiThisAccount ?? '该账号的模型组不会出现在聊天与 Task Flow 模型选择器中。'}',
              ),
            if (recentError != null)
              _NoticeRow(
                icon: Icons.error_outline,
                text: l10n?.llmAccountRecentError(recentError!) ??
                    '最近错误：$recentError',
                error: true,
              ),
          ],
        ),
        _DetailSection(
          icon: Icons.smart_toy_outlined,
          title: l10n?.llmModelsCapabilitiesHeading ?? '模型目录',
          trailing: Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: onRefreshModels,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l10n?.llmAccountUiRefreshModel ?? '刷新目录'),
              ),
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(l10n?.llmAccountUiManageCatalog ?? '管理模型目录'),
              ),
            ],
          ),
          children: [
            _AccountModelsSection(
              models: account.models,
              onRefresh: onRefreshModels,
              onModelSelected: onModelSelected,
              onEditModel: onEditModel,
            ),
          ],
        ),
        _DetailSection(
          icon: Icons.payments_outlined,
          title: l10n?.llmUsageQuotaHeading ?? '用量与额度',
          trailing: TextButton.icon(
            onPressed: onPolicy,
            icon: const Icon(Icons.tune, size: 18),
            label: Text(l10n?.llmAccountUiQuotaAnd ?? '策略'),
          ),
          children: [
            if (quotaRows.isEmpty)
              _KeyValueRow(
                label: l10n?.llmAccountUiRemainingQuota ?? '剩余额度',
                value: l10n?.taskFlowUiUnknown ?? '未知',
                icon: Icons.help_outline,
              )
            else
              for (final row in quotaRows)
                _DetailTextRow(icon: Icons.data_usage_outlined, text: row),
            _KeyValueRow(
              label: l10n?.llmConcurrencyLimitLabel ?? '并发上限',
              value: account.policy.concurrencyLimit?.toString() ??
                  l10n?.assistantUnlimited ??
                  '不限',
              icon: Icons.sync_alt,
            ),
            for (final row in policyRows)
              _DetailTextRow(icon: Icons.speed_outlined, text: row),
          ],
        ),
        _DetailSection(
          icon: Icons.query_stats_outlined,
          title: l10n?.llmLocalObservedUsageHeading ?? '本地观测用量',
          children: localUsage.isEmpty
              ? [
                  _DetailTextRow(
                    icon: runtimeUsageAvailable
                        ? Icons.history_toggle_off
                        : Icons.warning_amber_outlined,
                    text: runtimeUsageAvailable
                        ? l10n?.llmAccountUiNoLocal ?? '暂无本地记录（最近 62 天）'
                        : l10n?.llmAccountUiLocalObservationUsage ??
                            '本地观测用量未知（路由记录无法读取）',
                  ),
                ]
              : [
                  for (final entry in localUsage.entries)
                    _KeyValueRow(
                      label: _usageUnitLabel(entry.key, l10n),
                      value: _formatUsageValue(entry.value),
                      icon: Icons.bar_chart,
                    ),
                  _DetailTextRow(
                    icon: Icons.info_outline,
                    text: l10n?.llmAccountUiLocalStatistics ??
                        '最近 62 天的本地统计，不代表账号余额。',
                  ),
                ],
        ),
      ],
    );
  }
}

class _ModelGroupCard extends StatelessWidget {
  final AiGatewayModelGroup group;
  final List<AiGatewayAccount> accounts;
  final Map<String, num> localUsage;
  final bool runtimeUsageAvailable;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onPolicy;
  final ValueChanged<AiGatewayModelGroupMember> onMemberSelected;

  const _ModelGroupCard({
    required this.group,
    required this.accounts,
    required this.localUsage,
    required this.runtimeUsageAvailable,
    required this.onEdit,
    required this.onDelete,
    required this.onPolicy,
    required this.onMemberSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final diagnostic = LlmChatRouteDiagnostics.latestForGroup(group.id);
    final preservesLegacyIdentity = _preservesGroupLegacyIdentity(group);
    final accountById = {for (final account in accounts) account.id: account};
    final cs = Theme.of(context).colorScheme;
    final usageText = localUsage.isEmpty
        ? runtimeUsageAvailable
            ? l10n?.llmAccountUiModelGroupLocal ?? '模型组本地累计用量：暂无记录'
            : l10n?.llmAccountUiModelGroupLocalCumulative ??
                '模型组本地累计用量：未知（路由记录无法读取）'
        : l10n?.llmAccountGroupUsageSummary(
              localUsage.entries
                  .map(
                    (entry) =>
                        '${_usageUnitLabel(entry.key, l10n)} ${_formatUsageValue(entry.value)}',
                  )
                  .join(' · '),
            ) ??
            '模型组本地累计用量：${localUsage.entries.map((entry) => '${_usageUnitLabel(entry.key, l10n)} ${_formatUsageValue(entry.value)}').join(' · ')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _IdentityIcon(icon: Icons.hub_outlined, color: cs.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.displayName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      ConstrainedText(
                        l10n?.llmGroupMemberCount(group.members.length) ??
                            '${group.members.length} 位成员',
                        maxLines: 1,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n?.llmEdit ?? '编辑模型组',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                  onSelected: (value) {
                    if (value == 'policy') onPolicy();
                    if (value == 'delete') onDelete();
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'policy',
                      child: Text(
                        l10n?.llmAccountUiQuotaAndFallback ?? '额度与回退策略',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      enabled: !preservesLegacyIdentity,
                      child: Text(
                        preservesLegacyIdentity
                            ? l10n?.llmKeepLegacyGroup ?? '保留旧会话模型组'
                            : l10n?.llmAccountUiDeleteModel ?? '删除模型组',
                        style: TextStyle(
                          color: preservesLegacyIdentity
                              ? cs.onSurfaceVariant
                              : cs.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _DetailSection(
          icon: Icons.people_outline,
          title: l10n?.llmMembersHeading ?? '模型组成员',
          children: group.members.isEmpty
              ? [
                  _EmptySectionMessage(
                    icon: Icons.person_off_outlined,
                    text: l10n?.llmAccountUiThereAre ?? '没有可路由的账号成员',
                  ),
                ]
              : [
                  for (final member in group.members)
                    _GroupMemberRow(
                      group: group,
                      member: member,
                      account: accountById[member.accountId],
                      onTap: () => onMemberSelected(member),
                    ),
                ],
        ),
        _DetailSection(
          icon: Icons.tune,
          title: l10n?.llmAccountUiQuotaAndFallback ?? '回退与并发策略',
          trailing: TextButton.icon(
            onPressed: onPolicy,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(l10n?.llmEdit ?? '编辑'),
          ),
          children: [
            _KeyValueRow(
              label: l10n?.llmSamePrioritySelectionLabel ?? '同优先级策略',
              value: _strategyLabel(group.policy.strategy, l10n),
              icon: Icons.swap_horiz,
            ),
            _KeyValueRow(
              label: l10n?.llmFallbackScopeLabel ?? '回退范围',
              value: _fallbackLabel(group.policy.fallbackScope, l10n),
              icon: Icons.alt_route,
            ),
            _KeyValueRow(
              label: l10n?.llmConcurrencyLimitLabel ?? '组并发',
              value: group.policy.concurrencyLimit?.toString() ??
                  l10n?.assistantUnlimited ??
                  '不限',
              icon: Icons.sync_alt,
            ),
            for (final row in _policyWindowLimitRows(group.policy, l10n))
              _DetailTextRow(icon: Icons.speed_outlined, text: row),
            if (preservesLegacyIdentity)
              _NoticeRow(
                icon: Icons.lock_outline,
                text: l10n?.llmAccountUiTheCorresponding ??
                    '需保留旧会话模型引用对应的成员及本地引用 ID。',
              ),
          ],
        ),
        _DetailSection(
          icon: Icons.query_stats_outlined,
          title: l10n?.llmLocalObservedUsageHeading ?? '本地观测用量',
          children: [
            _DetailTextRow(icon: Icons.bar_chart, text: usageText),
            if (diagnostic != null) ...[
              const Divider(),
              _DetailTextRow(
                icon: Icons.route_outlined,
                text: diagnostic.selectedAccountId == null
                    ? l10n?.llmNoAccountCanProcessModel(
                          diagnostic.localModelId,
                        ) ??
                        '没有账号可处理 ${diagnostic.localModelId}'
                    : '${diagnostic.requestSucceeded ? l10n?.llmRequestUsedAccount ?? '本轮使用账号' : l10n?.llmLastAttemptedAccount ?? '最后尝试账号'}: ${accountById[diagnostic.selectedAccountId]?.displayName ?? l10n?.llmRouteDecisionAccountMissing ?? diagnostic.selectedAccountId}',
              ),
              for (final decision in diagnostic.decisions)
                _DetailTextRow(
                  icon: Icons.info_outline,
                  text:
                      '${accountById[decision.subjectId]?.displayName ?? l10n?.llmRouteDecisionAccountMissing ?? decision.subjectId}: ${_localizedRouteDecisionLabel(decision.reason, l10n)}',
                ),
            ],
          ],
        ),
      ],
    );
  }
}

class _GroupMemberRow extends StatelessWidget {
  final AiGatewayModelGroup group;
  final AiGatewayModelGroupMember member;
  final AiGatewayAccount? account;
  final VoidCallback onTap;

  const _GroupMemberRow({
    required this.group,
    required this.member,
    required this.account,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final model = account?.models
        .where((item) => item.upstreamModelId == member.upstreamModelId)
        .firstOrNull;
    final modelName = model?.displayName.isNotEmpty == true
        ? model!.displayName
        : member.upstreamModelId;
    final accountName =
        account?.displayName ?? l10n?.llmRouteDecisionAccountMissing ?? '账号已删除';
    final unavailable = account?.status == AiGatewayAccountStatus.paused;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.smart_toy,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: ConstrainedText(modelName, maxLines: 1),
      subtitle: ConstrainedText(
        '$accountName · ${l10n?.llmPriorityTierLabel ?? '优先级'} ${member.priorityTier}${unavailable ? ' · ${l10n?.llmAccountUiConnectionStatus ?? '不可用'}' : ''}',
        maxLines: 2,
        style: TextStyle(
          color: unavailable ? Theme.of(context).colorScheme.error : null,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

List<String> _quotaRows(
  Map<AiGatewayUsageWindow, AiGatewayUsageWindowState> usage,
  AppLocalizations? l10n,
) {
  final labels = {
    AiGatewayUsageWindow.fiveHour: l10n?.llmAccountUiHoursText ?? '5 小时',
    AiGatewayUsageWindow.day: l10n?.llmAccountUiDailyText ?? '每日',
    AiGatewayUsageWindow.week: l10n?.llmAccountUiWeeklyText ?? '每周',
    AiGatewayUsageWindow.month: l10n?.llmAccountUiMonthlyText ?? '每月',
  };
  final rows = <String>[];
  for (final window in AiGatewayUsageWindow.values) {
    final state = usage[window] ?? const AiGatewayUsageWindowState();
    final quota = state.quota;
    final used = state.used;
    final remaining = state.remaining;
    if (!quota.isKnown && !used.isKnown && !remaining.isKnown) continue;
    final parts = <String>[];
    parts.add(
      '${l10n?.llmAccountUsageUsedLabel ?? '已用'} ${used.isKnown ? _metricLabel(used, l10n) : l10n?.taskFlowUiUnknown ?? '未知'}',
    );
    parts.add(
      '${l10n?.llmAccountUsageRemainingLabel ?? '剩余'} ${remaining.isKnown ? _metricLabel(remaining, l10n) : l10n?.taskFlowUiUnknown ?? '未知'}',
    );
    parts.add(
      '${l10n?.llmAccountUsageTotalLabel ?? '总额'} ${quota.isKnown ? _metricLabel(quota, l10n) : l10n?.taskFlowUiUnknown ?? '未知'}',
    );
    rows.add('${labels[window]}: ${parts.join(' · ')}');
  }
  return rows;
}

List<String> _accountQuotaRows(
  AiGatewayAccount account,
  AppLocalizations? l10n,
) {
  final rows = <String>[];
  if (_isDisplayableQuotaMetric(account.remainingQuota)) {
    final label = (l10n?.llmAccountRemainingQuotaLabel ?? '剩余额度：').replaceFirst(
      RegExp(r'[:：]$'),
      '',
    );
    rows.add('$label ${_metricLabel(account.remainingQuota, l10n)}');
  }
  for (final entry in account.quotaSignals.entries) {
    if (!_isDisplayableQuotaMetric(entry.value)) continue;
    rows.add(
      '${_quotaSignalLabel(entry.key, l10n)}: ${_metricLabel(entry.value, l10n)}',
    );
  }
  return rows;
}

bool _isDisplayableQuotaMetric(AiGatewayMetricObservation metric) =>
    metric.isKnown &&
    metric.value != null &&
    metric.value!.isFinite &&
    metric.value! >= 0;

String _quotaSignalLabel(
  String signal,
  AppLocalizations? l10n,
) =>
    switch (signal) {
      'primaryRemainingPercent' => l10n?.llmAccountUiMainWindow ?? '主窗口额度剩余',
      'secondaryRemainingPercent' =>
        l10n?.llmAccountUiTheRemaining ?? '次窗口额度剩余',
      'dailyRemainingPercent' => l10n?.llmAccountUiDailyQuota ?? '每日额度剩余',
      'weeklyRemainingPercent' => l10n?.llmAccountUiWeeklyQuota ?? '每周额度剩余',
      'monthlyRemainingPercent' => l10n?.llmAccountUiMonthlyQuota ?? '每月额度剩余',
      'codeReviewRemainingPercent' =>
        l10n?.llmAccountUiCodeReview ?? '代码审查额度剩余',
      _ => signal,
    };

String _metricLabel(
  AiGatewayMetricObservation metric,
  AppLocalizations? l10n,
) =>
    '${metric.value ?? l10n?.taskFlowUiUnknown ?? '未知'} ${metric.unit ?? l10n?.llmAccountMetricUnitUnknown ?? '单位未知'}';

String _usageUnitLabel(String unit, AppLocalizations? l10n) => switch (unit) {
      'requests' => l10n?.llmAccountUiRequestText ?? '请求',
      'tokens' => 'tokens',
      'usd' => 'USD',
      _ => unit,
    };

String _formatUsageValue(num value) =>
    value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(2);

String _statusLabel(AiGatewayAccountStatus status, [AppLocalizations? l10n]) =>
    switch (status) {
      AiGatewayAccountStatus.unknown =>
        l10n?.llmAccountUiConnectionStatus ?? '连接状态未知',
      AiGatewayAccountStatus.ready => l10n?.llmAccountUiReadyText ?? '就绪',
      AiGatewayAccountStatus.paused => l10n?.llmAccountUiSuspendedText ?? '已暂停',
      AiGatewayAccountStatus.needsAttention =>
        l10n?.llmAccountUiReAuthentication ?? '需要重新认证',
    };

String _connectionExplanation(
  AiGatewayAccountStatus status,
  AppLocalizations? l10n,
) =>
    switch (status) {
      AiGatewayAccountStatus.unknown =>
        l10n?.llmAccountUiTheConnection ?? '连接状态未知；路由仍可尝试请求，请根据请求结果更新状态。',
      AiGatewayAccountStatus.ready =>
        l10n?.llmAccountUiAccountsCan ?? '账号可参与其模型组路由。',
      AiGatewayAccountStatus.paused =>
        l10n?.llmAccountUiTheAccountHas ?? '账号已暂停，不会参与路由。',
      AiGatewayAccountStatus.needsAttention =>
        l10n?.llmAccountUiTheAccountNeeds ?? '账号需要重新认证后才会参与路由。',
    };

String _authLabel(
  String type, {
  String? connectorType,
  AppLocalizations? l10n,
}) {
  if (connectorType == 'cursor' && type == 'api_key') {
    return 'Cursor User API Key';
  }
  if (connectorType == 'trae' && type == 'session_token') {
    return l10n?.llmAccountUiPasteCloud ?? '粘贴 Cloud-IDE-JWT';
  }
  if (connectorType == 'cline' && type == 'oauth') {
    return 'Cline WorkOS OAuth';
  }
  if (connectorType == 'clinepass' && type == 'oauth') {
    return 'ClinePass via Cline OAuth';
  }
  if (connectorType == 'cline' && type == 'api_key') {
    return 'Cline API Key';
  }
  if (connectorType == 'clinepass' && type == 'api_key') {
    return 'ClinePass API Key';
  }
  if (connectorType == 'openference' && type == 'oauth') {
    return 'Openference OAuth';
  }
  if (connectorType == 'openference-api' && type == 'api_key') {
    return 'Openference API Key';
  }
  if (connectorType == 'kilocode' && type == 'oauth') {
    return l10n?.llmAccountUiKiloCodeDevice ?? 'Kilo Code 设备 OAuth';
  }
  if (connectorType == 'kilocode' && type == 'api_key') {
    return 'Kilo Code API Key';
  }
  if (connectorType == 'kilocode' && type == 'none') {
    return l10n?.llmAccountUiAnonymousFree ?? '匿名（仅免费模型）';
  }
  if (connectorType == 'qoder' && type == 'oauth') {
    return l10n?.llmAccountUiQoderAdministrator ?? 'Qoder 管理员配置 OAuth';
  }
  if (connectorType == 'qoder' && type == 'pat') {
    return 'Qoder Personal Access Token';
  }
  if (type == 'oauth' && connectorType == 'codebuddy-cn') {
    return l10n?.llmAccountUiCodeBuddyDomestic ?? 'CodeBuddy 国内设备 OAuth';
  }
  if (type == 'oauth' && connectorType == 'codebuddy-intl') {
    return l10n?.llmAccountUiCodeBuddyInternational ??
        'CodeBuddy International 设备 OAuth';
  }
  if (type == 'oauth' && connectorType == 'workbuddy') {
    return l10n?.llmAccountUiWorkBuddyCLI ?? 'WorkBuddy CLI 设备 OAuth';
  }
  if (type == 'oauth' && connectorType == 'vertex') {
    return l10n?.llmAccountUiLegacyOAuth ?? '旧版 OAuth（不支持）';
  }
  if (type == 'oauth' && connectorType == 'claude') {
    return 'Claude Code OAuth';
  }
  return switch (type) {
    'cookie' => 'Cookie',
    'api_key' => switch (connectorType) {
        'bedrock' => 'Amazon Bedrock API Key',
        'aihorde' => 'AI Horde API Key (higher queue priority)',
        'qoder' => 'DashScope API Key',
        _ => 'API Key',
      },
    'pat' => 'Personal Access Token',
    'personal' => 'OAuth',
    'oauth' => l10n?.llmAccountUiSubscribeTo ?? '订阅 OAuth',
    'setup_token' => 'Setup Token',
    'service_account' => l10n?.llmAccountUiGoogleService ?? 'Google 服务账号',
    'aws_credentials' => l10n?.llmAccountUiAWSAccess ??
        'AWS Access + Secret Key（Session Token 可选）',
    'aws_credential_chain' => l10n?.llmAccountUiAWSDefault ?? 'AWS 默认凭据链',
    'session_token' => l10n?.llmAccountUiSessionToken ?? '会话令牌',
    'cli_session' => l10n?.llmAccountUiOfficialDevin ?? '官方 Devin CLI 独立登录',
    'relay' => l10n?.llmAccountUiLegacyAI ?? '旧版 AI Studio relay（已停用）',
    'none' => l10n?.llmAccountUiNoCertification ?? '无认证',
    _ => type,
  };
}

String _authSourceLabel(
  AiGatewayAccount account,
  AiGatewayProviderDefinition? connector,
  AppLocalizations? l10n,
) {
  final provider = connector?.displayName ?? account.connectorType;
  return switch (account.authType) {
    'personal' => '$provider OAuth',
    'oauth' => account.connectorType == 'vertex'
        ? '$provider ${l10n?.llmAccountUiLegacyOAuth ?? '旧版 OAuth（不支持）'}; ${l10n?.llmAccountUiPleaseSelect ?? '请选择受支持的认证方式后再保存此账号。'}'
        : '$provider OAuth',
    'cookie' => 'Cookie',
    'setup_token' => '$provider Setup Token',
    'api_key' => account.connectorType == 'bedrock'
        ? 'Amazon Bedrock API Key'
        : account.connectorType == 'openai-compatibility'
            ? '用户提供的上游 API Key'
            : '$provider API Key',
    'service_account' =>
      l10n?.llmProviderEnterpriseCredentials(provider) ?? '$provider 企业服务凭据',
    'aws_credentials' =>
      l10n?.llmAccountUiAWSBedrock ?? 'AWS Bedrock 用户提供的静态凭据',
    'aws_credential_chain' => l10n?.llmAccountUiAWSDefault ?? 'AWS 默认凭据链',
    'session_token' =>
      l10n?.llmProviderSessionToken(provider) ?? '$provider 用户提供的会话令牌',
    'cli_session' =>
      l10n?.llmAccountUiStroomDevin ?? 'Stroom 为此账号单独创建的 Devin CLI 登录配置',
    'relay' => l10n?.llmAccountUiLegacyAIStudio ??
        '旧版 AI Studio relay 已停用；请改用 API Key 或受支持的 OAuth。',
    'none' => l10n?.llmAccountUiNativeCompatible ?? '本地兼容端点，无凭据',
    _ => l10n?.llmProviderCredential(provider) ?? '$provider 提供的凭据',
  };
}

String? _recentRequestErrorForAccount(
  String accountId,
  Iterable<AiGatewayModelGroup> groups,
  AppLocalizations? l10n,
) {
  LlmChatRouteDiagnostic? latest;
  String? latestReason;
  for (final group in groups) {
    if (!group.members.any((member) => member.accountId == accountId)) {
      continue;
    }
    final diagnostic = LlmChatRouteDiagnostics.latestForGroup(group.id);
    if (diagnostic == null ||
        (latest != null && !diagnostic.recordedAt.isAfter(latest.recordedAt))) {
      continue;
    }
    final accountFailure = diagnostic.decisions
        .where(
          (decision) =>
              decision.subjectId == accountId &&
              decision.reason.startsWith('request_'),
        )
        .lastOrNull;
    if (accountFailure == null) continue;
    latest = diagnostic;
    latestReason = accountFailure.reason;
  }
  return latestReason == null
      ? null
      : _safeRequestErrorLabel(latestReason, l10n);
}

String _safeRequestErrorLabel(String reason, AppLocalizations? l10n) =>
    switch (reason) {
      'request_authentication' =>
        l10n?.llmAccountUiUpstreamAuthentication ?? '上游认证失败',
      'request_quotaExhausted' =>
        l10n?.llmAccountUiInsufficientUpstream ?? '上游额度不足',
      'request_rateLimited' => l10n?.llmAccountUiUpstreamRequests ?? '上游请求受限',
      'request_connection' => l10n?.llmAccountUiUpstreamConnection ?? '上游连接失败',
      'request_server' => l10n?.llmAccountUiUpstreamService ?? '上游服务错误',
      'request_invalidRequest' => l10n?.llmAccountUiUpstreamRejects ?? '上游拒绝请求',
      'request_cancelled' => l10n?.llmAccountUiRequestCanceled ?? '请求已取消',
      _ => l10n?.llmAccountUiUpstreamRequest ?? '上游请求失败',
    };

String _localizedRouteDecisionLabel(String reason, AppLocalizations? l10n) {
  final labels = <String, String?>{
    'session_affinity': l10n?.llmRouteDecisionSessionAffinity,
    'session_affinity_persistence_failed':
        l10n?.llmRouteDecisionSessionAffinityPersistenceFailed,
    'explicit_account_selection':
        l10n?.llmRouteDecisionExplicitAccountSelection,
    'selected_account_outside_group':
        l10n?.llmRouteDecisionSelectedAccountOutsideGroup,
    'conversation_id_invalid': l10n?.llmRouteDecisionConversationIdInvalid,
    'model_group_missing': l10n?.llmRouteDecisionModelGroupMissing,
    'model_group_ambiguous': l10n?.llmRouteDecisionModelGroupAmbiguous,
    'connector_protocol_incompatible':
        l10n?.llmRouteDecisionConnectorProtocolIncompatible,
    'connection_unknown': l10n?.llmRouteDecisionConnectionUnknown,
    'account_missing': l10n?.llmRouteDecisionAccountMissing,
    'account_id_invalid': l10n?.llmRouteDecisionAccountIdInvalid,
    'account_unavailable': l10n?.llmRouteDecisionAccountUnavailable,
    'model_mapping_mismatch': l10n?.llmRouteDecisionModelMappingMismatch,
    'model_not_mapped': l10n?.llmRouteDecisionModelNotMapped,
    'capability_mismatch': l10n?.llmRouteDecisionCapabilityMismatch,
    'fallback_scope': l10n?.llmRouteDecisionFallbackScope,
    'cooldown': l10n?.llmRouteDecisionCooldown,
    'concurrency_limit': l10n?.llmRouteDecisionConcurrencyLimit,
    'balance_unknown_or_incomparable':
        l10n?.llmRouteDecisionBalanceUnknownOrIncomparable,
    'balance_at_or_below_reserve':
        l10n?.llmRouteDecisionBalanceAtOrBelowReserve,
    'usage_unknown': l10n?.llmRouteDecisionUsageUnknown,
    'reserve_balance_unknown': l10n?.llmRouteDecisionReserveBalanceUnknown,
    'reserve_unit_unknown_or_incomparable':
        l10n?.llmRouteDecisionReserveUnitUnknownOrIncomparable,
    'reserve_total_unknown_or_incomparable':
        l10n?.llmRouteDecisionReserveTotalUnknownOrIncomparable,
    'reserve_total_unknown': l10n?.llmRouteDecisionReserveTotalUnknown,
    'reserve_usage_estimate_unknown':
        l10n?.llmRouteDecisionReserveUsageEstimateUnknown,
    'reserve_in_flight_usage_unknown':
        l10n?.llmRouteDecisionReserveInFlightUsageUnknown,
    'reserve_floor_reached': l10n?.llmRouteDecisionReserveFloorReached,
    'usage_ceiling_reached': l10n?.llmRouteDecisionUsageCeilingReached,
    'usage_ceiling_total_unknown':
        l10n?.llmRouteDecisionUsageCeilingTotalUnknown,
    'usage_unit_mismatch': l10n?.llmRouteDecisionUsageUnitMismatch,
    'usage_source_mismatch': l10n?.llmRouteDecisionUsageSourceMismatch,
    'usage_in_flight_unknown': l10n?.llmRouteDecisionUsageInFlightUnknown,
    'usage_estimate_unknown': l10n?.llmRouteDecisionUsageEstimateUnknown,
    'invalid_window_timezone': l10n?.llmRouteDecisionInvalidWindowTimezone,
    'reserve_floor': l10n?.llmRouteDecisionReserveFloor,
    'usage_ceiling': l10n?.llmRouteDecisionUsageCeiling,
    'request_authentication': l10n?.llmRouteDecisionRequestAuthentication,
    'request_quotaExhausted': l10n?.llmRouteDecisionRequestQuotaExhausted,
    'request_rateLimited': l10n?.llmRouteDecisionRequestRateLimited,
    'request_connection': l10n?.llmRouteDecisionRequestConnection,
    'request_server': l10n?.llmRouteDecisionRequestServer,
    'request_invalidRequest': l10n?.llmRouteDecisionRequestInvalidRequest,
    'request_cancelled': l10n?.llmRouteDecisionRequestCancelled,
    'request_other': l10n?.llmRouteDecisionRequestOther,
  };
  return labels[reason] ?? '账号未被选择：$reason';
}

IconData _statusIcon(AiGatewayAccountStatus status) => switch (status) {
      AiGatewayAccountStatus.unknown => Icons.help_outline,
      AiGatewayAccountStatus.ready => Icons.check_circle_outline,
      AiGatewayAccountStatus.paused => Icons.pause_circle_outline,
      AiGatewayAccountStatus.needsAttention => Icons.warning_amber_outlined,
    };

String _fallbackLabel(AiGatewayFallbackScope scope, AppLocalizations? l10n) =>
    switch (scope) {
      AiGatewayFallbackScope.account =>
        l10n?.llmAccountUiSameConnector ?? '同一连接器账号',
      AiGatewayFallbackScope.modelGroup =>
        l10n?.llmAccountUiCurrentModel ?? '当前模型组',
    };

String _strategyLabel(
  AiGatewaySelectionStrategy strategy,
  AppLocalizations? l10n,
) =>
    switch (strategy) {
      AiGatewaySelectionStrategy.leastUsed =>
        l10n?.llmAccountUiLeastUsed ?? '最少使用',
      AiGatewaySelectionStrategy.roundRobin =>
        l10n?.llmAccountUiPollingText ?? '轮询',
      AiGatewaySelectionStrategy.balanceHigher =>
        l10n?.llmAccountUiPrioritizeHigher ?? '优先较高余额',
      AiGatewaySelectionStrategy.balanceLower =>
        l10n?.llmAccountUiPrioritizeConsumption ?? '优先消耗较低余额',
    };

class _AccountEditResult {
  final CancelToken? personalCancelToken;
  final AiGatewayAccount account;
  final String secret;
  final Map<String, String> oauthConfiguration;
  final bool requiresOAuthAuthorization;
  final bool requiresCliLogin;
  final bool traeCallbackIssued;
  final Map<String, int> cookieDeadlines;
  final ProviderCredentialCandidate? reusedCredential;
  final bool allowDifferentOrigin;

  const _AccountEditResult(
    this.account,
    this.secret, {
    this.oauthConfiguration = const {},
    this.personalCancelToken,
    this.requiresOAuthAuthorization = false,
    this.requiresCliLogin = false,
    this.traeCallbackIssued = false,
    this.cookieDeadlines = const {},
    this.reusedCredential,
    this.allowDifferentOrigin = false,
  });
}

class _AccountEditorDialog extends StatefulWidget {
  final Map<String, String> personalProviders;
  final AiGatewayAccount? account;
  final Set<String> existingNames;
  final Future<AiGatewayAccount?> Function(_AccountEditResult) onSave;
  final bool hasCredential;
  final AiGatewayProviderCatalog providerCatalog;
  final AiGatewayModelDiscovery modelDiscovery;
  final Future<List<ProviderCredentialCandidate>> Function(String, String)?
      listCredentialCandidates;
  final Future<String?> Function(
    ProviderCredentialCandidate,
    String,
    String,
  )? revealCredentialCandidate;

  const _AccountEditorDialog({
    this.personalProviders = const {},
    this.account,
    this.existingNames = const {},
    required this.onSave,
    this.hasCredential = false,
    required this.providerCatalog,
    required this.modelDiscovery,
    this.listCredentialCandidates,
    this.revealCredentialCandidate,
  });

  @override
  State<_AccountEditorDialog> createState() => _AccountEditorDialogState();
}

enum _AccountStep { choose, configure, change, resume }

class _ProviderApiKeyDraft {
  const _ProviderApiKeyDraft({
    required this.name,
    required this.endpoint,
    required this.credential,
    required this.protocol,
    required this.nameEdited,
  });

  final String name;
  final String endpoint;
  final String credential;
  final String protocol;
  final bool nameEdited;
}

class _AccountEditorDialogState extends State<_AccountEditorDialog> {
  final Map<String, _ProviderApiKeyDraft> _providerApiKeyDrafts = {};
  ProviderCredentialCandidate? _reusedCredential;
  String? _reuseLookupKey;
  Future<List<ProviderCredentialCandidate>>? _reuseLookup;

  Future<List<ProviderCredentialCandidate>>? _credentialCandidates() {
    final origin = _endpointOrigin;
    final lookup = widget.listCredentialCandidates;
    if (widget.account != null ||
        _authType != 'api_key' ||
        origin == null ||
        lookup == null) return null;
    final key = '$_connectorType|$origin';
    if (_reuseLookupKey != key) {
      _reuseLookupKey = key;
      _reusedCredential = null;
      _reuseLookup = lookup(_connectorType, origin);
    }
    return _reuseLookup;
  }

  Future<void> _pickCredentialCandidate(
    List<ProviderCredentialCandidate> candidates,
  ) async {
    final selected = await showProviderAccountPicker(
      context: context,
      accounts: [
        for (final candidate in candidates)
          ProviderReusableAccount(
            id: candidate.reference,
            name: candidate.displayName,
            authSummary: candidate.origin,
          ),
      ],
    );
    if (!mounted || selected == null) return;
    final candidate = candidates.firstWhere(
      (item) => item.reference == selected.id,
    );
    setState(() {
      _reusedCredential = candidate;
      if (!_nameEdited) _name.text = candidate.displayName;
      _credential.clear();
      _replaceCredential = false;
      _credentialInputError = null;
      _draftChanged = true;
    });
  }

  late _AccountStep _step =
      widget.account == null ? _AccountStep.choose : _AccountStep.configure;

  void _showPicker({bool changing = false}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = changing ? _AccountStep.change : _AccountStep.resume;
    });
  }

  late final TextEditingController _name;
  late final TextEditingController _endpoint;
  late final TextEditingController _azureDeployment;
  late final TextEditingController _azureApiVersion;
  late final TextEditingController _region;
  late final TextEditingController _projectId;
  late final TextEditingController _cloudflareAccountId;
  late final TextEditingController _credential;
  late final TextEditingController _models;
  late final TextEditingController _oauthClientId;
  late final TextEditingController _oauthClientSecret;
  late final TextEditingController _qoderAuthorizeUrl;
  late final TextEditingController _qoderTokenUrl;
  late final TextEditingController _qoderUserInfoUrl;
  late final TextEditingController _googleCloudProjectId;
  late final TextEditingController _devinCliExecutable;
  String? _initialDevinCliExecutable;
  late String _connectorType;
  late String _authType;
  late String _apiProtocol;
  String? _providerPresetId;
  String? _compatibleDefaultId;
  final Set<String> _generatedPresetFallbackLines = {};
  final Set<String> _generatedPresetFallbackModelIds = {};
  final Map<String, String> _inheritedPresetProtocolOverrides = {};
  final Map<String, String> _savedPresetExplicitProtocolOverrides = {};
  final Set<String> _removedInheritedPresetProtocolOverrides = {};
  String? _selectedCommandCodeModelId;
  String _commandCodeModelProtocol = '';
  late AiGatewayAccountStatus _status;
  var _draftChanged = false;
  var _credentialInputGeneration = 0;
  ({int generation, String base, Map<String, int> deadlines})? _siteExpiry;
  String? _validatedTraeCallbackCredential;
  var _reconnectCli = false;
  var _trustDevinCliExecutable = false;
  String? _error;
  String? _testFeedback;
  bool _testPassed = false;
  String? _credentialInputError;
  String? _amazonQRegionError;
  late String _kiroMethod =
      widget.account?.endpointConfig['kiroSocialProvider']?.toString() ??
          'builder';
  late final _idcStart = TextEditingController(
    text: widget.account?.endpointConfig['idcStartUrl']?.toString() ?? '',
  );
  late final _idcRegion = TextEditingController(
    text: widget.account?.endpointConfig['idcRegion']?.toString() ?? '',
  );
  String? _autoImportedProjectId;
  String? _persistedAutoImportedProjectId;
  List<AiGatewayUpstreamModel> _discoveredModels = const [];

  bool get _isAzureConnector =>
      _connectorType == 'azure-ai' || _connectorType == 'azure-openai';

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _connectorType = account?.connectorType ?? 'openai-compatibility';
    final savedAuggieModels = account?.connectorType == 'auggie'
        ? account!.models
        : const <AiGatewayUpstreamModel>[];
    final auggieModelIds = savedAuggieModels.isEmpty
        ? AuggieCliService.pinnedModels.map((model) => model.id).join('\n')
        : savedAuggieModels.map((model) => model.upstreamModelId).join('\n');
    _authType = account?.authType ?? 'api_key';
    final savedProviderPresetId = account?.endpointConfig['providerPresetId'];
    _providerPresetId = _connectorType == 'openai-compatibility'
        ? _accountPresetForId(
            savedProviderPresetId is String ? savedProviderPresetId : null,
          )?.id
        : null;
    if (llmAccountShortcutPresets.containsKey(_providerPresetId)) {
      _compatibleDefaultId = _providerPresetId;
      if (subscriptionGateways.contains(_providerPresetId)) {
        _discoveredModels = account?.models ?? const [];
      }
    }
    final configuredProtocol = account?.endpointConfig['apiProtocol'];
    _apiProtocol = configuredProtocol is String &&
            kCustomHttpApiProtocols.contains(configuredProtocol)
        ? configuredProtocol
        : builtinDefaultApiProtocolForConnector(_connectorType);
    if ({'command-code', 'openai-compatibility'}.contains(_connectorType) &&
        account?.models.isNotEmpty == true) {
      final model = account!.models.first;
      _selectedCommandCodeModelId = model.upstreamModelId;
      final override = model.config['apiProtocolOverride'];
      if (override is String) _commandCodeModelProtocol = override;
    }
    _status = account?.status ?? AiGatewayAccountStatus.unknown;
    _name = TextEditingController(text: account?.displayName ?? '');
    _endpoint = TextEditingController(
      text: _fixedPreset?.baseUrl ?? _savedEndpoint,
    );
    _endpointFocus.addListener(() {
      if (!_endpointFocus.hasFocus) _checkDraftOrigin();
    });
    final deploymentId = account?.endpointConfig['azureDeploymentId'];
    _azureDeployment = TextEditingController(
      text: deploymentId is String ? deploymentId : '',
    );
    final apiVersion = account?.endpointConfig['apiVersion'];
    _azureApiVersion = TextEditingController(
      text: apiVersion is String && apiVersion.trim().isNotEmpty
          ? apiVersion
          : account == null
              ? 'v1'
              : AzureOpenAiEndpoint.defaultApiVersion,
    );
    if (_connectorType == 'uncloseai') {
      _endpoint.text = 'https://hermes.ai.unturf.com/v1';
    }
    final configuredLocation = account?.endpointConfig['location'];
    final configuredRegion = account?.endpointConfig['region'];
    final region = account?.connectorType == 'vertex'
        ? configuredLocation is String
            ? configuredLocation
            : configuredRegion is String
                ? configuredRegion
                : null
        : configuredRegion is String
            ? configuredRegion
            : null;
    _region = TextEditingController(
      text: region ??
          (account?.connectorType == 'bedrock' ||
                  account?.connectorType == 'amazon-q'
              ? 'us-east-1'
              : account?.connectorType == 'vertex'
                  ? 'us-central1'
                  : account?.connectorType == 'qwen-cloud'
                      ? 'ap-southeast-1'
                      : ''),
    );
    final projectId = account?.endpointConfig['projectId'];
    final projectIdWasImported =
        account?.endpointConfig['projectIdAutoImported'] == true;
    _projectId = TextEditingController(
      text: projectId is String ? projectId : '',
    );
    if (projectIdWasImported && projectId is String) {
      _autoImportedProjectId = projectId;
      _persistedAutoImportedProjectId = projectId;
    }
    final cloudflareAccountId = account?.endpointConfig['cloudflareAccountId'];
    _cloudflareAccountId = TextEditingController(
      text: cloudflareAccountId is String ? cloudflareAccountId : '',
    );
    _credential = TextEditingController()
      ..addListener(() {
        _draftOrigin = _credential.text.isEmpty ? null : _endpointOrigin;
        _partialAuthority = null;
      });
    final copilotClientId = account?.endpointConfig['copilotClientId'] ??
        account?.endpointConfig['clientId'] ??
        account?.endpointConfig['qoderClientId'];
    _oauthClientId = TextEditingController(
      text: copilotClientId is String ? copilotClientId : '',
    );
    _oauthClientSecret = TextEditingController();
    _qoderAuthorizeUrl = TextEditingController(
      text: account?.endpointConfig['qoderLoginUrl'] as String? ?? '',
    );
    _qoderTokenUrl = TextEditingController(
      text: account?.endpointConfig['qoderExchangeUrl'] as String? ?? '',
    );
    _qoderUserInfoUrl = TextEditingController(
      text: account?.endpointConfig['qoderUserInfoUrl'] as String? ?? '',
    );
    final googleCloudProjectId =
        account?.endpointConfig['googleCloudProjectId'];
    _googleCloudProjectId = TextEditingController(
      text: googleCloudProjectId is String ? googleCloudProjectId : '',
    );
    final devinCliExecutable =
        account?.endpointConfig[DevinCliAcpLaunch.executablePathKey];
    _initialDevinCliExecutable =
        devinCliExecutable is String ? devinCliExecutable : null;
    _devinCliExecutable = TextEditingController(
      text: _initialDevinCliExecutable ?? '',
    );
    _models = TextEditingController(
      text: account?.connectorType == 'devin-cli-agentic'
          ? kPinnedDevinCliModels.join('\n')
          : account?.connectorType == 'auggie'
              ? auggieModelIds
              : account?.connectorType == 'kimi-coding'
                  ? kPinnedKimiCodeModels.join('\n')
                  : account?.models
                          .map(
                            (model) => _accountModelEditorLine(
                              model,
                              includeApiProtocolOverride: {
                                'command-code',
                                'openai-compatibility',
                              }.contains(_connectorType),
                            ),
                          )
                          .join('\n') ??
                      '',
    );
    final choices = _accountApiProtocolOptions;
    if (choices.isNotEmpty && !choices.contains(_apiProtocol)) {
      _apiProtocol = choices.first;
    }
    final savedPreset = _accountPresetForId(_providerPresetId);
    for (final model in account?.models ?? const <AiGatewayUpstreamModel>[]) {
      final savedOverride = model.config['apiProtocolOverride'];
      final fallback = savedPreset?.fallbackModels
          .where(
            (item) =>
                '${savedPreset.modelIdPrefix}${item.id}' ==
                model.upstreamModelId,
          )
          .firstOrNull;
      if (savedOverride is String &&
          _models.text.split('\n').any((line) {
            final parts = line.split(',').map((part) => part.trim());
            return parts.firstOrNull == model.upstreamModelId &&
                parts.contains('apiProtocolOverride=$savedOverride');
          })) {
        if (model.config['apiProtocolOverrideSource'] ==
            'provider-preset-default') {
          _inheritedPresetProtocolOverrides[model.upstreamModelId] =
              savedOverride;
        } else if (fallback != null) {
          _savedPresetExplicitProtocolOverrides[model.upstreamModelId] =
              savedOverride;
        }
      }
      final overrideSource = model.config['apiProtocolOverrideSource'];
      final configuredOverride = model.config['apiProtocolOverride'];
      if (fallback == null ||
          model.config['catalogSource'] != 'pinned-provider-preset') {
        continue;
      }
      if (model.config['catalogSource'] == 'pinned-provider-preset' &&
          configuredOverride == fallback.apiProtocolOverride &&
          configuredOverride is String &&
          overrideSource == 'provider-preset-default') {
        _generatedPresetFallbackModelIds.add(model.upstreamModelId);
      }
      if (_accountModelEditorLine(model) !=
              fallback.accountEditorLine(
                modelIdPrefix: savedPreset!.modelIdPrefix,
              ) ||
          configuredOverride != fallback.apiProtocolOverride ||
          (configuredOverride is String &&
              overrideSource != 'provider-preset-default')) {
        continue;
      }
      _generatedPresetFallbackLines.add(
        _accountModelEditorLine(model, includeApiProtocolOverride: true),
      );
      _generatedPresetFallbackModelIds.add(model.upstreamModelId);
    }
    if (_connectorType == 'cloudflare-ai') {
      _models.text = kCloudflareWorkersAiModelIds.join('\n');
      _discoveredModels = [
        for (final model in cloudflareWorkersAiModelCatalog(
          account?.id ?? 'new',
        ))
          AiGatewayUpstreamModel(
            id: model.id,
            upstreamModelId: model.upstreamModelId,
            displayName: model.displayName,
            capabilities: model.capabilities,
            config: model.config,
          ),
      ];
    }
    if (_connectorType == 'auggie') {
      _models.text = auggieModelIds;
      _discoveredModels = savedAuggieModels.isEmpty
          ? _pinnedAuggieModels(account?.id ?? 'new')
          : List<AiGatewayUpstreamModel>.of(savedAuggieModels);
      _endpoint.clear();
    }
    if (_connectorType == 'codex-app-server') {
      _authType = 'none';
      _apiProtocol = 'openai.responses';
      _models.text = account?.models.isNotEmpty == true
          ? account!.models.map((model) => model.upstreamModelId).join('\n')
          : kPinnedCodexModels.join('\n');
      _discoveredModels = account?.models.isNotEmpty == true
          ? List<AiGatewayUpstreamModel>.of(account!.models)
          : _pinnedCodexAppServerModels(account?.id ?? 'new');
      _endpoint.clear();
    }
    if (_connectorType == 'claude-cli' ||
        googleCliModels.containsKey(_connectorType)) {
      _authType = 'none';
      _apiProtocol = 'openai.chat_completions';
      _models.text =
          (googleCliModels[_connectorType] ?? claudeCliModels).join('\n');
      _endpoint.clear();
    }
    if (_connectorType == 'zcode-cli') {
      _authType = 'none';
      _apiProtocol = 'openai.chat_completions';
      _models.text = account?.models.isNotEmpty == true
          ? account!.models.map((model) => model.upstreamModelId).join('\n')
          : zcodePinnedModelIds.join('\n');
      _discoveredModels = account?.models.isNotEmpty == true
          ? List<AiGatewayUpstreamModel>.of(account!.models)
          : _pinnedZcodeModels(account?.id ?? 'new');
      _endpoint.clear();
    }
    if (_isAzureConnector && _azureDeployment.text.trim().isNotEmpty) {
      _models.text = _azureDeployment.text.trim();
    }
    final preset = _accountPresetForId(_providerPresetId);
    if (_models.text.trim().isEmpty &&
        preset?.fallbackModels.isNotEmpty == true) {
      final fallbackLines = preset!.fallbackModels
          .map(
            (model) =>
                model.accountEditorLine(modelIdPrefix: preset.modelIdPrefix),
          )
          .toList();
      _models.text = fallbackLines.join('\n');
      _generatedPresetFallbackLines.addAll(fallbackLines);
      _generatedPresetFallbackModelIds.addAll(
        fallbackLines.map((line) => line.split(',').first.trim()),
      );
      _discoveredModels = [
        for (final model in preset.fallbackModels)
          AiGatewayUpstreamModel(
            id: '${account?.id ?? 'new'}:preset:${preset.modelIdPrefix}${model.id}',
            upstreamModelId: '${preset.modelIdPrefix}${model.id}',
            displayName: model.displayName,
            capabilities: {
              ...model.capabilities,
              if (preset.protocolRoutes.isNotEmpty)
                'supportedApiProtocols': _apiProtocolOptionsForPreset(preset),
            },
            config: {
              'catalogSource': 'pinned-provider-preset',
              if (model.apiProtocolOverride != null) ...{
                'apiProtocolOverride': model.apiProtocolOverride,
                'apiProtocolOverrideSource': 'provider-preset-default',
              },
            },
          ),
      ];
    }
  }

  final _saveErrorKey = GlobalKey();
  final _nameFocus = FocusNode();
  final _endpointFocus = FocusNode();
  final _credentialFocus = FocusNode();
  final _optionsKey = GlobalKey();
  bool _endpointInvalid = false;
  bool _nameInvalid = false;
  bool _saving = false;
  bool _testingConnection = false;
  late bool _details = widget.account != null;
  bool _nameEdited = false;
  bool _replaceCredential = false;

  CancelToken? _personalLogin;

  Future<void> _addPersonal(String provider, {bool askProject = false}) async {
    if (_saving) return;
    String? project;
    if (askProject) {
      project = await _askGeminiProject(context);
      if (!mounted || project == null || _saving) return;
    }
    final name = widget.personalProviders[provider]!;
    _suggestName('$name OAuth');
    _saving = true;
    _personalLogin = CancelToken();
    try {
      final saved = await widget.onSave(_AccountEditResult(
        AiGatewayAccount(
          id: const Uuid().v4(),
          displayName: _name.text,
          connectorType: provider,
          authType: switch (provider) {
            'm365-graph' => 'graph_delegated',
            'copilot-m365-web' => 'session_token',
            _ => 'personal',
          },
          status: AiGatewayAccountStatus.unknown,
        ),
        '',
        requiresOAuthAuthorization: true,
        personalCancelToken: _personalLogin,
        oauthConfiguration: {
          if (project != null) 'googleCloudProjectId': project
        },
      ));
      if (mounted && saved != null) Navigator.pop(context, saved);
    } on AiGatewayOAuthException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context)
                ?.llmProviderAuthorizationFailed(name) ??
            '授权失败'),
      ));
    } finally {
      _personalLogin = null;
      _saving = false;
    }
  }

  void _suggestName(String value) {
    if (_nameEdited || widget.account != null) return;
    var candidate = value;
    var suffix = 2;
    while (widget.existingNames.contains(candidate.toLowerCase())) {
      candidate = '$value ${suffix++}';
    }
    _nameInvalid = false;
    _name.text = candidate;
  }

  // Non-featured presets always restore their catalog URL when applied.
  // Show that destination before accepting a credential.
  LlmProviderPreset? get _fixedPreset {
    final id = _providerPresetId;
    if (id == null || featuredAccountPreset({'providerPresetId': id}) != null) {
      return null;
    }
    return _accountPresetForId(id);
  }

  bool get _usesProviderFormSurface =>
      _authType == 'api_key' &&
      !const {
        'aihorde',
        'bedrock',
        'cloudflare-ai',
        'cline',
        'clinepass',
        'command-code',
        'cursor',
        'kilocode',
        'mistral-vibe',
        'opencode-go',
        'opencode-zen',
        'qwen-cloud',
        'trae',
        'uncloseai',
      }.contains(_connectorType) &&
      !_connectorType.startsWith('minimax-code');

  AiGatewayApiKeyConnectionTester? get _apiKeyConnectionTester =>
      widget.modelDiscovery is AiGatewayApiKeyConnectionTester
          ? widget.modelDiscovery as AiGatewayApiKeyConnectionTester
          : null;

  AiGatewayAccount get _apiKeyCapabilityAccount => AiGatewayAccount(
        id: widget.account?.id ?? 'api-key-draft',
        connectorType: _connectorType,
        authType: _authType,
        displayName: _name.text.trim(),
        status: _status,
        endpointConfig: {
          if (_providerPresetId != null) 'providerPresetId': _providerPresetId,
        },
      );

  bool get _supportsApiKeyConnectionTest =>
      _apiKeyConnectionTester?.supportsApiKeyDraftConnection(
        _apiKeyCapabilityAccount,
      ) ??
      false;

  bool get _editingSameApiCredential =>
      widget.account != null &&
      widget.hasCredential &&
      widget.account!.connectorType == _connectorType &&
      widget.account!.authType == _authType;

  String get _savedEndpoint {
    final config = widget.account?.endpointConfig;
    final endpoint =
        config?[_connectorType == 'ghe-copilot' ? 'gheUrl' : 'baseUrl'] ??
            config?['host'] ??
            config?['apiBase'];
    return endpoint is String
        ? endpoint.trim()
        : regionalApiRoutes[_connectorType]?.baseUrls.first ?? '';
  }

  String? _draftOrigin;
  String? _partialAuthority;

  bool get _guardEndpoint =>
      _authType == 'api_key' ||
      _connectorType == 'openai-compatibility' ||
      _hasCloudChoices(_connectorType);

  void _checkDraftOrigin({bool typing = false}) {
    if (_credential.text.isEmpty || !_guardEndpoint) return;
    // A key entered before the URL belongs to the first completed origin.
    // While typing, the first hostname character is already a valid URI.
    if (_draftOrigin == null && typing) {
      final text = _endpoint.text.trim();
      final previous = _partialAuthority;
      if (previous != null && !text.startsWith(previous)) {
        _resetConnectionDraft();
        return;
      }
      final uri = Uri.tryParse(text);
      if (uri == null || _endpointOrigin == null) return;
      if (uri.path.isEmpty &&
          !uri.hasQuery &&
          !uri.hasFragment &&
          (previous != null || uri.host.length == 1)) {
        _partialAuthority = text;
        return;
      }
    }
    _partialAuthority = null;
    _draftOrigin ??= _endpointOrigin;
    if (_draftOrigin != _endpointOrigin) _resetConnectionDraft();
  }

  Uri? _credentialEndpoint(String endpoint, String region) {
    if (_connectorType == 'qwen-cloud' && endpoint.isEmpty) {
      final id = region.isEmpty ? 'ap-southeast-1' : region;
      return Uri.tryParse('https://$id.maas.qwencloudapi.com');
    }
    if (_connectorType == 'bedrock') {
      final id = region.isEmpty ? 'us-east-1' : region;
      return Uri.tryParse(
          'https://${awsRegionalEndpointHost('bedrock-runtime', id)}');
    }
    return Uri.tryParse(endpoint);
  }

  String? get _endpointOrigin {
    final endpoint = _endpoint.text.trim();
    final uri = _credentialEndpoint(endpoint, _region.text.trim());
    // Provider defaults already have a destination. Treat leaving a default
    // as a change without duplicating the runtime's provider URL catalog.
    if (endpoint.isEmpty &&
        uri?.host.isEmpty == true &&
        !_isAzureConnector &&
        _connectorType != 'openai-compatibility' &&
        _connectorType != 'ollama' &&
        _authType == 'api_key') {
      return 'default:$_connectorType';
    }
    if (uri == null ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme)) {
      return null;
    }
    return uri.origin;
  }

  String? get _apiKeyDestinationOrigin {
    final origin = _endpointOrigin;
    if (origin == null) return null;
    if (!origin.startsWith('default:')) return origin;
    final base = switch (_connectorType) {
      'openai-api' || 'openai-compatibility' => 'https://api.openai.com/v1',
      'claude' => 'https://api.anthropic.com/v1',
      'gemini' ||
      'aistudio' ||
      'gemini-interactions' =>
        'https://generativelanguage.googleapis.com',
      'openference' || 'openference-api' => 'https://api.openference.com/v1',
      'qwen-cloud-token-plan' =>
        'https://token-plan.maas.qwencloudapi.com/compatible-mode/v1',
      'opencode-go' => 'https://opencode.ai/zen/go/v1',
      'opencode-zen' => 'https://opencode.ai/zen/v1',
      _ => null,
    };
    return base == null ? null : Uri.parse(base).origin;
  }

  bool _isTrustedApiKeyDestination(String origin) {
    final preset = _connectorType == 'openai-compatibility'
        ? _accountPresetForId(_providerPresetId)
        : null;
    if (preset != null && Uri.tryParse(preset.baseUrl)?.origin == origin) {
      return true;
    }
    final routes = regionalApiRoutes[_connectorType];
    if (routes != null &&
        routes.baseUrls.any((base) => Uri.tryParse(base)?.origin == origin)) {
      return true;
    }
    return switch (_connectorType) {
      'openai-api' ||
      'openai-compatibility' =>
        origin == 'https://api.openai.com',
      'claude' => origin == 'https://api.anthropic.com',
      'gemini' ||
      'aistudio' ||
      'gemini-interactions' =>
        origin == 'https://generativelanguage.googleapis.com',
      'openference' ||
      'openference-api' =>
        origin == 'https://api.openference.com',
      'qwen-cloud-token-plan' =>
        origin == 'https://token-plan.maas.qwencloudapi.com',
      'opencode-go' || 'opencode-zen' => origin == 'https://opencode.ai',
      _ => false,
    };
  }

  void _resetConnectionDraft() {
    _draftOrigin = null;
    _partialAuthority = null;
    _testFeedback = null;
    _endpointInvalid = false;
    _credentialInputGeneration++;
    _credential.clear();
    _credentialInputError = null;
    _error = null;
    _discoveredModels = const [];
    if (_status != AiGatewayAccountStatus.paused) {
      _status = AiGatewayAccountStatus.unknown;
    }
    _selectedCommandCodeModelId = null;
    _commandCodeModelProtocol = '';
  }

  void _selectProviderPreset(String value) {
    _rememberProviderApiKeyDraft();
    final preset = _accountPresetForId(value.isEmpty ? null : value);
    final previousPreset = _accountPresetForId(_providerPresetId);
    final previousFallbackModelLines = Set<String>.of(
      _generatedPresetFallbackLines,
    );
    final previousFallbackModelIds = Set<String>.of(
      _generatedPresetFallbackModelIds,
    );
    final authTypeChanged = preset != null && _authType != preset.authType;
    setState(() {
      if (_providerPresetId != preset?.id || authTypeChanged) {
        _resetConnectionDraft();
        if (preset == null) {
          _endpoint.clear();
          _apiProtocol = builtinDefaultApiProtocolForConnector(_connectorType);
        }
      }
      _providerPresetId = preset?.id;
      _draftChanged = true;
      final inheritedDefaultOverrides = Map<String, String>.of(
        _inheritedPresetProtocolOverrides,
      );
      final normalizedLines = _models.text
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .map((line) {
        final originalLine = line.trim();
        final parts = line.split(',');
        final inheritedDefaultOverride =
            inheritedDefaultOverrides[parts.first.trim()];
        if (inheritedDefaultOverride != null &&
            preset?.id != previousPreset?.id) {
          parts.removeWhere((part) {
            final trimmed = part.trim();
            return trimmed == 'apiProtocolOverride=$inheritedDefaultOverride';
          });
        }
        final normalizedLine = parts.join(',');
        if (previousFallbackModelLines.contains(originalLine)) {
          previousFallbackModelLines.add(normalizedLine);
        }
        return normalizedLine;
      }).toList();
      if (preset == null) {
        _models.text = normalizedLines
            .where((line) => !previousFallbackModelLines.contains(line))
            .join('\n');
        _refreshInheritedPresetProtocolOverridesFromDraft();
        _generatedPresetFallbackLines.clear();
        _generatedPresetFallbackModelIds.clear();
        _discoveredModels = const [];
        return;
      }
      _authType = preset.authType;
      _apiProtocol = preset.defaultApiProtocol;
      _endpoint.text = preset.baseUrl;
      _suggestName(preset.displayName);
      if (preset.fallbackModels.isNotEmpty) {
        _selectedCommandCodeModelId =
            '${preset.modelIdPrefix}${preset.fallbackModels.first.id}';
      }
      final currentLines = normalizedLines
          .where((line) => !previousFallbackModelLines.contains(line))
          .toList();
      final currentModelIds = {
        for (final line in currentLines) line.split(',').first.trim(),
      };
      final newFallbackLines = preset.fallbackModels
          .where(
            (model) =>
                !currentModelIds.contains('${preset.modelIdPrefix}${model.id}'),
          )
          .map(
            (model) =>
                model.accountEditorLine(modelIdPrefix: preset.modelIdPrefix),
          )
          .toList();
      for (final line in newFallbackLines) {
        _savedPresetExplicitProtocolOverrides.remove(
          line.split(',').first.trim(),
        );
      }
      _removedInheritedPresetProtocolOverrides.removeAll(
        newFallbackLines.map((line) => line.split(',').first.trim()),
      );
      _models.text = [...currentLines, ...newFallbackLines].join('\n');
      _refreshInheritedPresetProtocolOverridesFromDraft();
      _generatedPresetFallbackLines
        ..clear()
        ..addAll(newFallbackLines);
      _generatedPresetFallbackModelIds
        ..clear()
        ..addAll(newFallbackLines.map((line) => line.split(',').first.trim()))
        ..addAll(
          preset.id == previousPreset?.id
              ? previousFallbackModelIds.where(
                  (modelId) => currentLines.any(
                    (line) => line.split(',').first.trim() == modelId,
                  ),
                )
              : const <String>{},
        );
      _discoveredModels = [
        for (final model in preset.fallbackModels)
          AiGatewayUpstreamModel(
            id: '${widget.account?.id ?? 'new'}:preset:${preset.modelIdPrefix}${model.id}',
            upstreamModelId: '${preset.modelIdPrefix}${model.id}',
            displayName: model.displayName,
            capabilities: {
              ...model.capabilities,
              if (preset.protocolRoutes.isNotEmpty)
                'supportedApiProtocols': _apiProtocolOptionsForPreset(preset),
            },
            config: {
              'catalogSource': 'pinned-provider-preset',
              if (model.apiProtocolOverride != null) ...{
                'apiProtocolOverride': model.apiProtocolOverride,
                'apiProtocolOverrideSource': 'provider-preset-default',
              },
            },
          ),
      ];
      _commandCodeModelProtocol = _selectedCommandCodeModelId == null
          ? ''
          : _commandCodeModelProtocolFor(_selectedCommandCodeModelId!);
    });
    _restoreProviderApiKeyDraft();
  }

  String _providerApiKeyDraftKey({
    required String connectorType,
    required String authType,
    String? presetId,
  }) =>
      '$connectorType|$authType|${presetId ?? ''}';

  void _rememberProviderApiKeyDraft() {
    if (widget.account != null || _authType != 'api_key') return;
    _providerApiKeyDrafts[_providerApiKeyDraftKey(
      connectorType: _connectorType,
      authType: _authType,
      presetId: _providerPresetId,
    )] = _ProviderApiKeyDraft(
      name: _name.text,
      endpoint: _endpoint.text,
      credential: _reusedCredential == null ? _credential.text : '',
      protocol: _apiProtocol,
      nameEdited: _nameEdited,
    );
  }

  void _restoreProviderApiKeyDraft() {
    if (widget.account != null || _authType != 'api_key') return;
    final draft = _providerApiKeyDrafts[_providerApiKeyDraftKey(
      connectorType: _connectorType,
      authType: _authType,
      presetId: _providerPresetId,
    )];
    if (draft == null) return;
    _name.text = draft.name;
    _endpoint.text = draft.endpoint;
    _credential.text = draft.credential;
    _apiProtocol = draft.protocol;
    _nameEdited = draft.nameEdited;
    _reusedCredential = null;
    _replaceCredential = false;
    _credentialInputError = null;
    _credentialInputGeneration++;
    _testFeedback = null;
  }

  void _refreshInheritedPresetProtocolOverridesFromDraft({
    bool recordUserEdits = false,
  }) {
    final currentLines = _models.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toSet();
    _generatedPresetFallbackLines.removeWhere(
      (line) => !currentLines.contains(line),
    );
    final linesByModelId = <String, List<String>>{};
    for (final line in _models.text.split('\n')) {
      final parts = line.split(',').map((part) => part.trim()).toList();
      if (parts.isNotEmpty && parts.first.isNotEmpty) {
        linesByModelId[parts.first] = parts;
      }
    }
    _generatedPresetFallbackModelIds.removeWhere(
      (modelId) => !linesByModelId.containsKey(modelId),
    );
    _inheritedPresetProtocolOverrides.removeWhere((modelId, protocol) {
      final parts = linesByModelId[modelId];
      final wasRemoved =
          parts == null || !parts.contains('apiProtocolOverride=$protocol');
      if (recordUserEdits && wasRemoved) {
        _removedInheritedPresetProtocolOverrides.add(modelId);
      }
      return wasRemoved;
    });
    if (recordUserEdits) {
      for (final modelId in _generatedPresetFallbackModelIds) {
        final override = linesByModelId[modelId]
            ?.where((part) => part.startsWith('apiProtocolOverride='))
            .map((part) => part.substring('apiProtocolOverride='.length))
            .firstOrNull;
        if (override != null) {
          _savedPresetExplicitProtocolOverrides.putIfAbsent(
            modelId,
            () => override,
          );
        }
      }
      for (final entry in _savedPresetExplicitProtocolOverrides.entries) {
        final parts = linesByModelId[entry.key];
        if (parts == null ||
            !parts.contains('apiProtocolOverride=${entry.value}')) {
          _removedInheritedPresetProtocolOverrides.add(entry.key);
        }
      }
    }
  }

  void _applyAuthTypeSelection(String value) {
    if (_localCliRouteUnavailable(
          _connectorType,
          value,
          isWeb: kIsWeb,
          platform: Theme.of(context).platform,
        ) &&
        (widget.account?.connectorType != _connectorType ||
            widget.account?.authType != value)) {
      return;
    }
    if (value != _authType) {
      _credentialInputGeneration++;
      _credentialInputError = null;
      _clearAutoImportedProjectId();
      _credential.clear();
      _error = null;
    }
    _authType = value;
    if (value == 'none' ||
        value == 'relay' ||
        value == 'aws_credential_chain') {
      _credential.clear();
    }
    if (_connectorType == 'kilocode') {
      _models.text = value == 'none'
          ? kKiloCodeAnonymousFreeModelIds.join('\n')
          : kPinnedKiloCodeModels.join('\n');
    }
  }

  bool get _usesJsonCredential =>
      (_connectorType == 'bedrock' && _authType == 'aws_credentials') ||
      (_connectorType == 'amazon-q' && _authType == 'oauth') ||
      ({'vertex', 'vertex-partner'}.contains(_connectorType) &&
          _authType == 'service_account');

  void _validateJsonCredential(String contents) {
    final decoded = jsonDecode(contents);
    if (decoded is! Map) throw const FormatException();
    try {
      if (_connectorType == 'bedrock' && _authType == 'aws_credentials') {
        AwsSigV4Credentials.fromJson(Map<String, dynamic>.from(decoded));
      } else if (_connectorType == 'amazon-q' && _authType == 'oauth') {
        AmazonQConnector.parseCredentialImport(contents);
      } else if ({'vertex', 'vertex-partner'}.contains(_connectorType) &&
          _authType == 'service_account') {
        final serviceAccount = decoded['service_account'] is Map
            ? decoded['service_account']
            : decoded;
        ServiceAccountCredentials.fromJson(serviceAccount);
      } else {
        throw const FormatException();
      }
    } catch (_) {
      throw const FormatException();
    }
  }

  void _updateImportedVertexProjectId(String contents) {
    if (!{'vertex', 'vertex-partner'}.contains(_connectorType) ||
        _authType != 'service_account') {
      return;
    }
    final decoded = jsonDecode(contents) as Map;
    final serviceAccount = decoded['service_account'] is Map
        ? decoded['service_account'] as Map
        : decoded;
    final rawProjectId = serviceAccount['project_id'] ?? decoded['project_id'];
    final importedProjectId =
        rawProjectId is String && rawProjectId.trim().isNotEmpty
            ? rawProjectId.trim()
            : null;
    final currentProjectId = _projectId.text.trim();
    if (currentProjectId.isEmpty ||
        (_autoImportedProjectId != null &&
            currentProjectId == _autoImportedProjectId)) {
      _projectId.text = importedProjectId ?? '';
      _autoImportedProjectId = importedProjectId;
    }
  }

  void _syncImportedVertexProjectId(String contents) {
    if (!{'vertex', 'vertex-partner'}.contains(_connectorType) ||
        _authType != 'service_account') {
      return;
    }
    try {
      _validateJsonCredential(contents);
      _updateImportedVertexProjectId(contents);
    } on FormatException {
      // Wait until the edited JSON is complete before updating its project ID.
    }
  }

  void _clearImportedVertexCredential() {
    if (_autoImportedProjectId == null ||
        _projectId.text.trim() != _autoImportedProjectId) {
      return;
    }
    _projectId.text = _persistedAutoImportedProjectId ?? '';
    _autoImportedProjectId = _persistedAutoImportedProjectId;
  }

  void _clearAutoImportedProjectId() {
    if (_autoImportedProjectId != null &&
        _projectId.text.trim() == _autoImportedProjectId) {
      _projectId.clear();
    }
    _autoImportedProjectId = null;
  }

  Future<void> _pasteCredential() async {
    final generation = ++_credentialInputGeneration;
    ClipboardData? value;
    try {
      value = await Clipboard.getData(Clipboard.kTextPlain);
    } catch (_) {
      if (!mounted || generation != _credentialInputGeneration) return;
      setState(
        () => _credentialInputError = AppLocalizations.of(context)
                ?.llmAccountGuideClipboardFailed ??
            'Could not read the clipboard. Copy the credential again and try Paste.',
      );
      return;
    }
    final text = value?.text;
    if (!mounted ||
        generation != _credentialInputGeneration ||
        text == null ||
        text.isEmpty) {
      return;
    }
    if (_usesJsonCredential) {
      try {
        _validateJsonCredential(text);
      } on FormatException {
        setState(() => _credentialInputError = AppLocalizations.of(context)
                ?.llmAccountGuideInvalidJson ??
            'The selected content is not valid credential JSON for this authentication method.');
        return;
      }
    }
    setState(() {
      if (_usesJsonCredential) _updateImportedVertexProjectId(text);
      _credential.text = text;
      _error = null;
      _credentialInputError = null;
      _draftChanged = true;
    });
  }

  Future<void> _pickCredentialJson() async {
    if (!_usesJsonCredential) return;
    final generation = ++_credentialInputGeneration;
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (!mounted ||
          generation != _credentialInputGeneration ||
          !_usesJsonCredential ||
          file == null) {
        return;
      }
      final contents = utf8.decode(await file.readAsBytes());
      if (!mounted ||
          generation != _credentialInputGeneration ||
          !_usesJsonCredential) {
        return;
      }
      _validateJsonCredential(contents);
      setState(() {
        _updateImportedVertexProjectId(contents);
        _credential.text = contents;
        _error = null;
        _credentialInputError = null;
        _draftChanged = true;
      });
    } on FormatException {
      if (!mounted || generation != _credentialInputGeneration) return;
      setState(() => _credentialInputError = AppLocalizations.of(context)
              ?.llmAccountGuideInvalidJson ??
          'The selected file is not valid credential JSON for this authentication method.');
    } catch (_) {
      if (!mounted || generation != _credentialInputGeneration) return;
      setState(() => _credentialInputError = AppLocalizations.of(context)
              ?.llmAccountGuideJsonImportFailed ??
          'Could not read that JSON file. Choose another file or paste the JSON.');
    }
  }

  Uri? get _officialApiKeyUri {
    final endpoint = _endpoint.text.trim();
    final preset =
        _connectorType == 'openai-compatibility' ? _providerPresetId : null;
    if (preset != null) {
      if (preset == 'openrouter') {
        if (!_isOpenRouterEndpoint(endpoint)) return null;
      } else if (endpoint != _accountPresetForId(preset)?.baseUrl &&
          !_regionalUrls.contains(endpoint)) {
        return null;
      }
    } else if (endpoint.isNotEmpty && !_regionalUrls.contains(endpoint)) {
      return null;
    }

    final host = endpoint.isEmpty
        ? regionalApiRoutes[_connectorType]?.hosts.first
        : Uri.tryParse(endpoint)?.host;
    final url = switch (preset ?? _connectorType) {
      'openai-api' => 'https://platform.openai.com/api-keys',
      'claude' => 'https://console.anthropic.com/settings/keys',
      'deepseek' => 'https://platform.deepseek.com/api_keys',
      'openrouter' => 'https://openrouter.ai/settings/keys',
      'groq' => 'https://console.groq.com/keys',
      'huggingface' => 'https://huggingface.co/settings/tokens',
      'gemini' ||
      'gemini-interactions' ||
      'aistudio' =>
        'https://aistudio.google.com/apikey',
      'glm' || 'glm-cn' || 'bigmodel' => host == 'api.z.ai'
          ? 'https://z.ai/manage-apikey/apikey-list'
          : 'https://bigmodel.cn/usercenter/proj-mgmt/apikeys',
      'moonshot' => host == 'api.moonshot.cn'
          ? 'https://platform.moonshot.cn/console/api-keys'
          : 'https://platform.moonshot.ai/console/api-keys',
      'minimax' || 'minimax-cn' => host == 'api.minimax.io'
          ? 'https://platform.minimax.io/user-center/basic-information/interface-key'
          : 'https://platform.minimaxi.com/user-center/basic-information/interface-key',
      'siliconflow' => host == 'api.siliconflow.cn'
          ? 'https://cloud.siliconflow.cn/account/ak'
          : 'https://cloud.siliconflow.com/account/ak',
      'mistral' => 'https://console.mistral.ai/api-keys',
      'fireworks' => 'https://fireworks.ai/account/api-keys',
      'together' => 'https://api.together.ai/settings/api-keys',
      _ => null,
    };
    return url == null ? null : Uri.parse(url);
  }

  Uri? get _websiteLoginUri =>
      _websiteLogin(_connectorType, _authType, _endpoint.text.trim());

  Future<void> _loginUc() async {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final http = Dio();
    final login = UcEmailLogin(http);
    var sent = false;
    var busy = false;
    var failed = false;
    var value = '';
    try {
      final grant = await showDialog<String>(
        context: context,
        builder: (dialog) => StatefulBuilder(builder: (ctx, update) {
          Future<void> submit() async {
            if (busy || value.trim().isEmpty) return;
            update(() {
              busy = true;
              failed = false;
            });
            try {
              if (sent) {
                final result = await login.verify(value);
                if (ctx.mounted) Navigator.pop(ctx, result);
              } else {
                await login.send(value);
                if (ctx.mounted)
                  update(() {
                    sent = true;
                    busy = false;
                    value = '';
                  });
              }
            } catch (_) {
              if (ctx.mounted)
                update(() {
                  busy = false;
                  failed = true;
                });
            }
          }

          return AlertDialog(
            scrollable: true,
            title: const Text('UC · uncensored.com'),
            content: TextField(
              key: ValueKey(sent),
              autofocus: true,
              enabled: !busy,
              keyboardType:
                  sent ? TextInputType.number : TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: sent,
              decoration: InputDecoration(
                labelText: sent
                    ? (zh ? '邮箱验证码' : 'Email code')
                    : (zh ? '邮箱' : 'Email'),
                errorText: failed
                    ? (zh ? '登录失败，请检查后重试' : 'Check your details and retry')
                    : null,
              ),
              onChanged: (text) => value = text,
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel)),
              FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(sent
                      ? (zh ? '验证' : 'Verify')
                      : (zh ? '发送验证码' : 'Send code'))),
            ],
          );
        }),
      );
      if (mounted &&
          grant != null &&
          _connectorType == 'uc' &&
          _authType == 'session_token') {
        setState(() {
          _credential.text = grant;
          _draftChanged = true;
        });
      }
    } finally {
      http.close(force: true);
    }
  }

  Future<void> _openOfficialApiKeyPage() => _openProviderPage(false);

  bool get _canImportWebsite {
    if (kIsWeb ||
        !(Platform.isIOS ||
            Platform.isMacOS ||
            Platform.isAndroid ||
            Platform.isLinux ||
            Platform.isWindows)) return false;
    final original = widget.account;
    final base = _endpoint.text.trim();
    return (original == null
            ? !widget.hasCredential
            : original.status == AiGatewayAccountStatus.needsAttention &&
                _status == original.status &&
                original.authType == 'cookie' &&
                original.connectorType == _connectorType &&
                original.endpointConfig['baseUrl'] == base) &&
        _credential.text.isEmpty &&
        _authType == 'cookie' &&
        const {
          claudeWebBase,
          grokBase,
          arenaBase,
          poeWebBase,
          perplexityBase,
          zenMuxStudioBase,
          conolBase,
          yuanbaoBase,
          notrackBase,
          blackboxBase,
          geminiWebBase,
          vercelBase,
        }.contains(base);
  }

  bool get _hasImportedWebsite {
    final expiry = _siteExpiry;
    return _authType == 'cookie' &&
        expiry != null &&
        _credential.text.isNotEmpty &&
        expiry.generation == _credentialInputGeneration &&
        expiry.base == _endpoint.text.trim();
  }

  Future<void> _removeLoginFolder(Directory folder) async {
    // WebView2 may briefly retain file handles after the route exits.
    for (final delay in [0, 200, 800, 2000]) {
      if (delay > 0) await Future<void>.delayed(Duration(milliseconds: delay));
      try {
        await folder.delete(recursive: true);
        break;
      } on FileSystemException {
        // This unique temporary folder is never reused.
      }
    }
  }

  Future<void> _openProviderPage(bool website) async {
    Uri? target() => website ? _websiteLoginUri : _officialApiKeyUri;
    final uri = target();
    if (uri == null) return;
    final browser = await _loginBrowser(
      context,
      _providerPresetId ?? _connectorType,
      embedded: website,
      website: website,
    );
    if (!mounted || browser == null || uri != target() || _saving) return;
    if (website && browser == AccountBrowser.embedded) {
      if (!kIsWeb &&
          (Platform.isLinux || Platform.isWindows) &&
          _canImportWebsite) {
        final generation = _credentialInputGeneration;
        final original = widget.account;
        final base = _endpoint.text.trim();
        final host = Uri.parse(base).host;
        final strings = AppLocalizations.of(context);
        bool current() =>
            mounted &&
            !_saving &&
            identical(original, widget.account) &&
            generation == _credentialInputGeneration &&
            _endpoint.text.trim() == base &&
            uri == target() &&
            _canImportWebsite &&
            ModalRoute.of(context)?.isCurrent == true;
        if (host == 'gemini.google.com' &&
            await confirmGeminiScope(context) != true) return;
        if (!current()) return;
        Directory? folder;
        try {
          if (Platform.isWindows)
            folder = await Directory.systemTemp.createTemp('stroom-login-');
          if (!current()) return;
          final label = original == null
              ? strings?.llmRouteImport ?? 'Import'
              : strings?.llmReauthorize ?? 'Reauthorize';
          final reply = await const MethodChannel('stroom/site-window')
              .invokeMapMethod<Object?, Object?>('associate', {
            'host': host,
            'label': original == null
                ? '$label · $host'
                : '$label · ${original.displayName} · $host',
            if (folder != null) 'folder': folder.path,
          });
          if (!current() || reply == null) return;
          final draft = parseSiteDraft(host, reply);
          if (draft != null && current()) {
            setState(() {
              _credential.text = draft.cookie;
              _credentialInputGeneration++;
              _siteExpiry = (
                generation: _credentialInputGeneration,
                base: base,
                deadlines: draft.deadlines
              );
              _credentialInputError = null;
              _draftChanged = true;
            });
            return;
          }
        } on Exception {
          // Never display transport details from a login window.
        } finally {
          if (folder != null) await _removeLoginFolder(folder);
        }
        if (current())
          setState(() => _error =
              strings?.llmAccountGuideOpenLinkFailed ?? 'Sign-in failed.');
        return;
      }
      if (!kIsWeb && Platform.isLinux) {
        try {
          final opened = await const MethodChannel('stroom/site-window')
              .invokeMethod<bool>('open', uri.toString());
          if (opened == true) return;
        } catch (_) {
          // Keep the draft intact if the native window could not open.
        }
        if (mounted && !_saving && uri == target()) {
          setState(() => _error = AppLocalizations.of(context)
                  ?.llmAccountGuideOpenLinkFailed ??
              'Could not open the provider console. Try opening its official address in a browser.');
        }
        return;
      }
      final base = _endpoint.text.trim();
      final original = widget.account;
      bool emptySiteDraft() =>
          identical(widget.account, original) &&
          _endpoint.text.trim() == base &&
          _canImportWebsite;
      final isolated = !kIsWeb &&
          emptySiteDraft() &&
          (Platform.isIOS ||
              Platform.isMacOS ||
              (Platform.isAndroid && await supportsAndroidSiteLogin()));
      if (!mounted || uri != target() || _saving) return;
      if (isolated && emptySiteDraft()) {
        final generation = _credentialInputGeneration;
        await Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute<void>(
              builder: (_) => SiteLoginPage(
                  host: Uri.parse(base).host,
                  reconnectName: original?.displayName,
                  onImport: (cookie, deadlines) {
                    if (!mounted ||
                        _saving ||
                        generation != _credentialInputGeneration ||
                        uri != target() ||
                        !emptySiteDraft()) return;
                    setState(() {
                      _credential.text = cookie;
                      _credentialInputGeneration++;
                      _siteExpiry = (
                        generation: _credentialInputGeneration,
                        base: base,
                        deadlines: deadlines
                      );
                      _credentialInputError = null;
                      _draftChanged = true;
                    });
                  })),
        );
        return;
      }
      bool? result;
      Directory? folder;
      WebViewEnvironment? environment;
      try {
        if (!kIsWeb && Platform.isWindows) {
          folder = await Directory.systemTemp.createTemp('stroom-login-');
          environment = await WebViewEnvironment.create(
            settings: WebViewEnvironmentSettings(userDataFolder: folder.path),
          );
        }
        if (!mounted || uri != target() || _saving) return;
        final route = MaterialPageRoute<bool>(
            builder: (_) => BrowserPage(
                  initialUrl: uri.toString(),
                  websiteLogin: true,
                  loginEnvironment: environment,
                  sensitiveNavigation: true,
                  closeOnInitialUrlFailure: true,
                ));
        result =
            await Navigator.of(context, rootNavigator: true).push<bool>(route);
        if (environment != null) await route.completed;
      } catch (_) {
        result = false;
      } finally {
        try {
          await environment?.dispose();
        } catch (_) {
          // The native window may already have been destroyed.
        }
        if (folder != null) await _removeLoginFolder(folder);
      }
      // Closing the login page does not prove the website authorized this account.
      if (!mounted || result != false || uri != target() || _saving) return;
      setState(() => _error = AppLocalizations.of(context)
              ?.llmAccountGuideOpenLinkFailed ??
          'Could not open the provider console. Try opening its official address in a browser.');
      return;
    }
    var opened = false;
    for (final mode in [
      if (browser == AccountBrowser.tab) LaunchMode.inAppBrowserView,
      LaunchMode.externalApplication,
    ]) {
      try {
        opened = await launchUrl(uri, mode: mode);
      } catch (_) {
        // A supported browser tab can still fail to open.
      }
      if (opened || !mounted) break;
    }
    if (!opened && mounted) {
      setState(() => _error = AppLocalizations.of(context)
              ?.llmAccountGuideOpenLinkFailed ??
          'Could not open the provider console. Try opening its official address in a browser.');
    }
  }

  String _amazonQRegionErrorMessage() =>
      Localizations.localeOf(context).languageCode == 'zh'
          ? 'Amazon Q 仅支持 us-east-1 或 eu-central-1。'
          : 'Amazon Q supports only us-east-1 or eu-central-1.';

  @override
  void dispose() {
    _personalLogin?.cancel();
    _credential.clear();
    _providerApiKeyDrafts.clear();
    _nameFocus.dispose();
    _endpointFocus.dispose();
    _credentialFocus.dispose();
    _name.dispose();
    _endpoint.dispose();
    _azureDeployment.dispose();
    _azureApiVersion.dispose();
    _idcStart.dispose();
    _idcRegion.dispose();
    _region.dispose();
    _projectId.dispose();
    _cloudflareAccountId.dispose();
    _credential.dispose();
    _oauthClientId.dispose();
    _oauthClientSecret.dispose();
    _qoderAuthorizeUrl.dispose();
    _qoderTokenUrl.dispose();
    _qoderUserInfoUrl.dispose();
    _googleCloudProjectId.dispose();
    _devinCliExecutable.dispose();
    _models.dispose();
    super.dispose();
  }

  List<AiGatewayUpstreamModel> get _commandCodeModels {
    final models = <String, AiGatewayUpstreamModel>{};
    if ({'command-code', 'openai-compatibility'}.contains(_connectorType) &&
        widget.account?.connectorType == _connectorType) {
      for (final model in widget.account!.models) {
        models[model.upstreamModelId] = model;
      }
    }
    for (final model in _discoveredModels) {
      models[model.upstreamModelId] = model;
    }
    return models.values.toList(growable: false);
  }

  List<String> get _regionalUrls => _providerPresetId == 'siliconflow'
      ? const [
          'https://api.siliconflow.com/v1/chat/completions',
          'https://api.siliconflow.cn/v1/chat/completions',
        ]
      : regionalApiRoutes[_connectorType]?.baseUrls.toList() ?? const [];

  String _regionLabel(String url, AppLocalizations? l10n) {
    final host = Uri.parse(url).host;
    final domestic = host.endsWith('.cn') || host == 'api.minimaxi.com';
    final region = domestic
        ? l10n?.llmDomesticRegion ?? 'China'
        : l10n?.llmInternationalRegion ?? 'International';
    return '$region · $host';
  }

  List<String> _cloudProtocols(String id) => cloudApiProtocolsForModel(
        connectorType: _connectorType,
        authType: _authType,
        endpointConfig: {
          'baseUrl': _endpoint.text.trim(),
          'region': _region.text.trim()
        },
        modelId: id,
      ).toList();

  List<String> get _accountApiProtocolOptions {
    if (_connectorType == 'command-code') {
      return kCustomHttpApiProtocols.toList(growable: false);
    }
    if (_connectorType == 'openai-compatibility') {
      return _apiProtocolOptionsForPreset(
          _accountPresetForId(_providerPresetId));
    }
    if (_hasCloudChoices(_connectorType)) {
      return _cloudProtocols(_isAzureConnector ? _azureDeployment.text : '');
    }
    return const [];
  }

  String get _effectiveAccountProtocol {
    final choices = _accountApiProtocolOptions;
    return choices.isEmpty || choices.contains(_apiProtocol)
        ? _apiProtocol
        : choices.first;
  }

  bool get _hasApiProtocolSelection => _accountApiProtocolOptions.length > 1;

  static List<String> _apiProtocolOptionsForPreset(LlmProviderPreset? preset) =>
      preset == null
          ? kCustomHttpApiProtocols.toList(growable: false)
          : preset.protocolRoutes.isNotEmpty
              ? preset.protocolRoutes.keys.toList(growable: false)
              : [preset.defaultApiProtocol];

  List<String> _commandCodeProtocolsForSelectedModel() {
    final selectedModel = _commandCodeModels
        .where((model) => model.upstreamModelId == _selectedCommandCodeModelId)
        .firstOrNull;
    final protocols = selectedModel?.capabilities['supportedApiProtocols'];
    if (_connectorType == 'openai-compatibility') {
      return _accountApiProtocolOptions;
    }
    if (protocols is! Iterable) {
      return const [];
    }
    return protocols
        .whereType<String>()
        .where(kCustomHttpApiProtocols.contains)
        .toList(growable: false);
  }

  void _selectCommandCodeModel(String modelId) {
    final override = _commandCodeModelProtocolFor(modelId);
    setState(() {
      _selectedCommandCodeModelId = modelId;
      _commandCodeModelProtocol = override;
    });
  }

  String _commandCodeModelProtocolFor(String modelId) {
    final model = _commandCodeModels
        .where((item) => item.upstreamModelId == modelId)
        .firstOrNull;
    final line = _models.text
        .split('\n')
        .map((item) => item.split(',').map((part) => part.trim()).toList())
        .where((parts) => parts.firstOrNull == modelId)
        .firstOrNull;
    final draftOverride = line
        ?.where((part) => part.startsWith('apiProtocolOverride='))
        .map((part) => part.substring('apiProtocolOverride='.length))
        .firstOrNull;
    final inheritsPresetProtocol = _removedInheritedPresetProtocolOverrides
            .contains(modelId) ||
        model?.config['apiProtocolOverrideSource'] == 'provider-preset-inherit';
    final hasTrackedPresetDefault =
        _generatedPresetFallbackModelIds.contains(modelId) ||
            _inheritedPresetProtocolOverrides.containsKey(modelId);
    final override = draftOverride ??
        (inheritsPresetProtocol || !hasTrackedPresetDefault
            ? null
            : model?.config['apiProtocolOverride']);
    return override is String ? override : '';
  }

  void _setCommandCodeModelProtocol(String protocol) {
    final modelId = _selectedCommandCodeModelId;
    if (modelId == null) return;
    if (protocol.isEmpty &&
        _generatedPresetFallbackModelIds.contains(modelId)) {
      _removedInheritedPresetProtocolOverrides.add(modelId);
      _generatedPresetFallbackModelIds.remove(modelId);
      _generatedPresetFallbackLines.removeWhere(
        (line) => line.split(',').first.trim() == modelId,
      );
    }
    final lines = _models.text.split('\n');
    for (var index = 0; index < lines.length; index++) {
      final parts = lines[index].split(',').map((part) => part.trim()).toList();
      if (parts.isEmpty || parts.first != modelId) continue;
      parts.removeWhere((part) => part.startsWith('apiProtocolOverride='));
      if (protocol.isNotEmpty) {
        parts.add('apiProtocolOverride=$protocol');
      }
      lines[index] = parts.join(',');
      break;
    }
    _models.text = lines.join('\n');
    _refreshInheritedPresetProtocolOverridesFromDraft(recordUserEdits: true);
    setState(() {
      _commandCodeModelProtocol = protocol;
      _draftChanged = true;
    });
  }

  void _handleConnectorSelection(String? value) {
    if (value == null) return;
    _rememberProviderApiKeyDraft();
    var connectorId = value;
    if (_compatibleDefaults[connectorId] case final defaults?) {
      if (_compatibleDefaultId == connectorId) return;
      _handleConnectorSelection('openai-compatibility|${defaults.auth}');
      _selectProviderPreset('');
      _resetConnectionDraft();
      _apiProtocol = builtinDefaultApiProtocolForConnector(_connectorType);
      _compatibleDefaultId = connectorId;
      _providerPresetId = connectorId;
      if (subscriptionGateways.contains(connectorId)) _models.clear();
      _endpoint.text =
          _needsGatewayUrl(context, connectorId) ? '' : defaults.url;
      _suggestName(_shortcutTitle(connectorId, AppLocalizations.of(context)));
      return;
    }
    if (connectorId.startsWith('custom-openai-endpoint')) {
      if (_compatibleDefaultId != null) {
        _resetConnectionDraft();
        _endpoint.clear();
        _apiProtocol = builtinDefaultApiProtocolForConnector(_connectorType);
      }
      final route = connectorId.split('|');
      final authType = route.length > 1 ? route[1] : null;
      _handleConnectorSelection(
        authType == null
            ? 'openai-compatibility'
            : 'openai-compatibility|$authType',
      );
      _selectProviderPreset('');
      _suggestName(AppLocalizations.of(context)?.llmAccountUiCustomOpenAI ??
          'Custom endpoint');
      return;
    }
    const presetPrefix = 'provider-preset:';
    if (connectorId.startsWith(presetPrefix)) {
      final presetId = connectorId.substring(presetPrefix.length);
      if (_accountPresetForId(presetId) == null) return;
      _handleConnectorSelection('openai-compatibility');
      _selectProviderPreset(presetId);
      return;
    }
    String? selectedAuthType;
    if (connectorId.contains('|')) {
      final route = connectorId.split('|');
      connectorId = route.first;
      selectedAuthType = route.length > 1 ? route[1] : null;
    }
    final canRunLocalCli = localCliRouteAvailable(
      isWeb: kIsWeb,
      platform: Theme.of(context).platform,
    );
    if (!canRunLocalCli &&
        _localCliConnectorIds.contains(connectorId) &&
        widget.account?.connectorType != connectorId) {
      return;
    }
    if (selectedAuthType != null &&
        _localCliRouteUnavailable(
          connectorId,
          selectedAuthType,
          isWeb: kIsWeb,
          platform: Theme.of(context).platform,
        ) &&
        (widget.account?.connectorType != connectorId ||
            widget.account?.authType != selectedAuthType)) {
      return;
    }
    final previousApiProtocol = _apiProtocol;
    setState(() {
      _draftChanged = true;
      _compatibleDefaultId = null;
      final previousConnectorType = _connectorType;
      final connectorChanged = previousConnectorType != connectorId;
      if (connectorChanged) {
        _resetConnectionDraft();
        _suggestName(
          _connectorTitle(connectorId, AppLocalizations.of(context)) ??
              widget.providerCatalog.findProvider(connectorId)!.displayName,
        );
        for (final field in [
          _endpoint,
          _region,
          _projectId,
          _cloudflareAccountId,
          _oauthClientId,
          _oauthClientSecret,
          _qoderAuthorizeUrl,
          _qoderTokenUrl,
          _qoderUserInfoUrl,
          _googleCloudProjectId,
          _devinCliExecutable,
          _azureDeployment,
        ]) {
          field.clear();
        }
        _validatedTraeCallbackCredential = null;
        _trustDevinCliExecutable = false;
        _reconnectCli = false;
        if (regionalApiRoutes[connectorId] case final routes?) {
          _endpoint.text = routes.baseUrls.first;
        }
        if (connectorId == 'amazon-q') _region.text = 'us-east-1';
      }
      _connectorType = connectorId;
      if (selectedAuthType != null) {
        _applyAuthTypeSelection(selectedAuthType);
      }
      if (connectorChanged) {
        _credential.clear();
        _credentialInputError = null;
        _amazonQRegionError = null;
        _clearAutoImportedProjectId();
        _models.clear();
        _generatedPresetFallbackLines.clear();
        _generatedPresetFallbackModelIds.clear();
        _inheritedPresetProtocolOverrides.clear();
        _savedPresetExplicitProtocolOverrides.clear();
        _removedInheritedPresetProtocolOverrides.clear();
      }
      if (connectorId != 'openai-compatibility') {
        _providerPresetId = null;
      }
      if ((connectorId == 'azure-ai' || connectorId == 'azure-openai') &&
          previousConnectorType != connectorId) {
        _azureDeployment.clear();
        _azureApiVersion.text = 'v1';
        _models.clear();
      }
      _apiProtocol = selectedAuthType != null && !connectorChanged
          ? previousApiProtocol
          : builtinDefaultApiProtocolForConnector(connectorId);
      if (connectorId == 'uncloseai') {
        if (selectedAuthType == null) _authType = 'none';
        _endpoint.text = 'https://hermes.ai.unturf.com/v1';
      }
      if (connectorId == 'trae') {
        if (connectorChanged) _models.clear();
        _endpoint.clear();
        _discoveredModels = const [];
      }
      if (connectorId == 'command-code' && connectorChanged) {
        _models.clear();
        _selectedCommandCodeModelId = null;
        _commandCodeModelProtocol = '';
        _discoveredModels = const [];
      }
      if (connectorId == 'auggie') {
        _authType = 'none';
        _endpoint.clear();
        if (connectorChanged) {
          _models.text =
              AuggieCliService.pinnedModels.map((model) => model.id).join('\n');
        }
        _discoveredModels = _pinnedAuggieModels(widget.account?.id ?? 'new');
      } else if (connectorId == 'codex-app-server') {
        _authType = 'none';
        _endpoint.clear();
        _apiProtocol = 'openai.responses';
        if (connectorChanged) _models.text = kPinnedCodexModels.join('\n');
        _discoveredModels = _pinnedCodexAppServerModels(
          widget.account?.id ?? 'new',
        );
      } else if (connectorId == 'claude-cli' ||
          googleCliModels.containsKey(connectorId)) {
        _authType = 'none';
        _endpoint.clear();
        _apiProtocol = 'openai.chat_completions';
        _models.text =
            (googleCliModels[_connectorType] ?? claudeCliModels).join('\n');
        _discoveredModels = [];
      } else if (connectorId == 'zcode-cli') {
        _authType = 'none';
        _endpoint.clear();
        _apiProtocol = 'openai.chat_completions';
        if (connectorChanged) _models.text = zcodePinnedModelIds.join('\n');
        _discoveredModels = _pinnedZcodeModels(widget.account?.id ?? 'new');
      } else if (connectorId == 'devin-cli-agentic' && connectorChanged) {
        _models.text = kPinnedDevinCliModels.join('\n');
      } else if (connectorId == 'cloudflare-ai' && connectorChanged) {
        _models.text = kCloudflareWorkersAiModelIds.join('\n');
        _discoveredModels = [
          for (final model in cloudflareWorkersAiModelCatalog(
            widget.account?.id ?? 'new',
          ))
            AiGatewayUpstreamModel(
              id: model.id,
              upstreamModelId: model.upstreamModelId,
              displayName: model.displayName,
              capabilities: model.capabilities,
              config: model.config,
            ),
        ];
      } else if (connectorId == 'qoder' && connectorChanged) {
        _models.text = kPinnedQoderModels.join('\n');
      } else if (connectorId == 'kimi-coding' && connectorChanged) {
        _models.text = kPinnedKimiCodeModels.join('\n');
      } else if (connectorId == 'kilocode' && connectorChanged) {
        _models.text = _authType == 'none'
            ? kKiloCodeAnonymousFreeModelIds.join('\n')
            : kPinnedKiloCodeModels.join('\n');
      } else if (connectorId == 'cline' && connectorChanged) {
        _models.text = kPinnedClineModels.join('\n');
      } else if (connectorId == 'clinepass' && connectorChanged) {
        _models.text = kPinnedClinePassModels.join('\n');
      } else if (connectorChanged &&
          (previousConnectorType == 'kimi-coding' ||
              previousConnectorType == 'cline' ||
              previousConnectorType == 'clinepass')) {
        _models.clear();
      } else if (connectorChanged && previousConnectorType == 'kilocode') {
        _models.clear();
      }
      if (connectorId == 'bedrock' && previousConnectorType != 'bedrock') {
        _region.text = 'us-east-1';
        if (selectedAuthType == null) _authType = 'aws_credentials';
      } else if (connectorId == 'vertex' && previousConnectorType != 'vertex') {
        _region.text = 'us-central1';
      } else if (connectorId == 'qwen-cloud' &&
          previousConnectorType != 'qwen-cloud') {
        _region.text = 'ap-southeast-1';
      }
      final available = widget.providerCatalog
          .findProvider(connectorId)!
          .supportedAuthTypes
          .where((type) =>
              widget.account != null || offersNewAuth(connectorId, type))
          .toList()
        ..sort();
      if (selectedAuthType == null &&
          connectorId == 'gitlab-duo' &&
          previousConnectorType != connectorId) {
        _authType = 'pat';
      } else if (connectorChanged &&
          _localCliRouteUnavailable(
            connectorId,
            _authType,
            isWeb: kIsWeb,
            platform: Theme.of(context).platform,
          )) {
        _authType = available.firstWhere(
          (type) => !_localCliRouteUnavailable(
            connectorId,
            type,
            isWeb: kIsWeb,
            platform: Theme.of(context).platform,
          ),
          orElse: () => available.first,
        );
      } else if (!available.contains(_authType)) {
        _authType = available.first;
      }
      if (_connectorType == 'bedrock' && _region.text.trim().isEmpty) {
        _region.text = 'us-east-1';
      } else if ({'vertex', 'vertex-partner'}.contains(_connectorType) &&
          _region.text.trim().isEmpty) {
        _region.text = 'us-central1';
      }
      if (_authType == 'none' ||
          _authType == 'cli_session' ||
          _authType == 'relay' ||
          _authType == 'aws_credential_chain') {
        _credential.clear();
      }
      if (_connectorType == 'kilocode' && connectorChanged) {
        _models.text = _authType == 'none'
            ? kKiloCodeAnonymousFreeModelIds.join('\n')
            : kPinnedKiloCodeModels.join('\n');
      } else if (_connectorType == 'cline' && connectorChanged) {
        _models.text = kPinnedClineModels.join('\n');
      } else if (_connectorType == 'clinepass' && connectorChanged) {
        _models.text = kPinnedClinePassModels.join('\n');
      }
      _restoreProviderApiKeyDraft();
    });
  }

  @override
  Widget build(BuildContext context) {
    final configuring = _step == _AccountStep.configure;
    final selectedId = _compatibleDefaultId ??
        (_providerPresetId == null
            ? _connectorType
            : 'provider-preset:$_providerPresetId');
    final content = configuring
        ? _configuration(context)
        : _ConnectorPicker(
            personalProviders: widget.personalProviders,
            providers: widget.providerCatalog.providers.toList(),
            selectedId: _step == _AccountStep.choose ? '' : selectedId,
            selectedAuth: _authType,
            allowUnavailableAuth: widget.account != null,
            onCancel: _step == _AccountStep.choose
                ? () => Navigator.pop(context)
                : () => setState(() => _step = _AccountStep.configure),
            onChanged: (value) {
              FocusScope.of(context).unfocus();
              if (const {
                'conol-web|cookie',
                'huggingchat|cookie',
                'inner-ai|cookie'
              }.contains(value)) {
                final inner = value == 'inner-ai|cookie';
                final hugging = value == 'huggingchat|cookie';
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.clear();
                  _endpoint.text = inner
                      ? innerAiBase
                      : hugging
                          ? huggingChatBase
                          : conolBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName(inner
                      ? 'Inner.ai'
                      : hugging
                          ? 'HuggingChat'
                          : 'Conol');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'notion-web|cookie') {
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.clear();
                  _endpoint.text = notionBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName('Notion AI');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'dola-web|cookie') {
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.text = dolaModels.join('\n');
                  _endpoint.text = dolaBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName('Dola');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'grok-web|cookie') {
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.text = grokModes.join('\n');
                  _endpoint.text = grokBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName('Grok');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'hyperagent|cookie') {
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.text = 'sonnet-latest\nopus-latest\nfable-latest';
                  _endpoint.text = hyperAgentBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName('HyperAgent');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'muse-spark-web|cookie' ||
                  value == 'gemini-web|cookie' ||
                  value == 'lmarena|cookie' ||
                  value == 'claude-web|cookie') {
                final claude = value == 'claude-web|cookie';
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.clear();
                  final gemini = value == 'gemini-web|cookie';
                  final muse = value == 'muse-spark-web|cookie';
                  if (muse) _models.text = museModel;
                  if (gemini) _models.text = geminiWebModel;
                  _endpoint.text = muse
                      ? museBase
                      : gemini
                          ? geminiWebBase
                          : claude
                              ? claudeWebBase
                              : arenaBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName(muse
                      ? 'Meta AI Web'
                      : gemini
                          ? 'Gemini Web'
                          : claude
                              ? 'Claude Web'
                              : 'Arena');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'blackbox-web|cookie') {
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.text = blackboxModel;
                  _endpoint.text = blackboxBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName('Blackbox');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'poe-web|cookie') {
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.text = poeWebModel;
                  _endpoint.text = poeWebBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName('Poe Web');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'v0-web|cookie' ||
                  value == 'perplexity-web|cookie' ||
                  value == 't3-web|cookie' ||
                  value == 'yuanbao-web|cookie' ||
                  value == 'notrack-web|cookie') {
                final perplexity = value == 'perplexity-web|cookie';
                final v0 = value == 'v0-web|cookie';
                final t3 = value == 't3-web|cookie';
                final notrack = value == 'notrack-web|cookie';
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.text = perplexity
                      ? perplexityModels.keys.join('\n')
                      : v0 || t3
                          ? ''
                          : notrack
                              ? notrackModel
                              : 'hunyuan';
                  _endpoint.text = perplexity
                      ? perplexityBase
                      : v0
                          ? vercelBase
                          : t3
                              ? t3Base
                              : notrack
                                  ? notrackBase
                                  : yuanbaoBase;
                  _apiProtocol = 'openai.chat_completions';
                  _suggestName(perplexity
                      ? 'Perplexity'
                      : v0
                          ? 'v0'
                          : t3
                              ? 'T3'
                              : notrack
                                  ? 'Notrack'
                                  : 'Yuanbao');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'zenmux-free|cookie') {
                _handleConnectorSelection('custom-openai-endpoint|cookie');
                setState(() {
                  _credential.clear();
                  _models.clear();
                  _endpoint.text = zenMuxStudioBase;
                  _apiProtocol = 'anthropic.messages';
                  _suggestName('ZenMux Studio');
                  _step = _AccountStep.configure;
                });
                return;
              }
              if (value == 'gemini|personal-project') {
                unawaited(_addPersonal('gemini', askProject: true));
                return;
              }
              final route = value.split('|');
              if (route.last == 'personal' ||
                  route.last == 'graph_delegated' ||
                  value == 'copilot-m365-web|delegated') {
                unawaited(_addPersonal(route.first));
                return;
              }
              final id = route.first == 'custom-openai-endpoint'
                  ? 'openai-compatibility'
                  : route.first;
              final resuming = _step == _AccountStep.resume &&
                  id == selectedId &&
                  (route.length == 1 || route.last == _authType);
              if (!resuming) _handleConnectorSelection(value);
              setState(() => _step = _AccountStep.configure);
            },
          );
    final child = PopScope(
      canPop: !_saving && (!configuring || widget.account != null),
      onPopInvokedWithResult: (didPop, _) {
        if (!_saving && !didPop && configuring) _showPicker();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Leave room for the header and actions above a landscape keyboard.
          return SingleChildScrollView(
            child: SizedBox(
              height: math.max(260, constraints.maxHeight),
              child: ExcludeFocus(
                excluding: _saving,
                child: AbsorbPointer(absorbing: _saving, child: content),
              ),
            ),
          );
        },
      ),
    );
    return SafeArea(
      child: MediaQuery.sizeOf(context).width < 600
          ? Dialog.fullscreen(child: child)
          : Dialog(
              insetPadding: const EdgeInsets.all(16),
              child: SizedBox(width: 600, height: 680, child: child),
            ),
    );
  }

  Widget _configuration(BuildContext context) {
    final connector = widget.providerCatalog.findProvider(_connectorType)!;
    final authTypes = connector.supportedAuthTypes.toList();
    if (widget.account == null) {
      authTypes.removeWhere(
        (type) =>
            !offersNewAuth(_connectorType, type) ||
            connector.authTypeLimitations.containsKey(type) ||
            (_connectorType == 'claude' && type == 'setup_token') ||
            (_connectorType == 'codex' && type == 'api_key'),
      );
    }
    if (widget.account?.connectorType == _connectorType &&
        widget.account?.authType == 'oauth' &&
        !authTypes.contains('oauth')) {
      // Keep a legacy unsupported value visible so the editor cannot silently
      // rewrite it to another credential type before the user chooses one.
      authTypes.add('oauth');
    }
    if (widget.account?.connectorType == 'aistudio' &&
        widget.account?.authType == 'relay' &&
        !authTypes.contains('relay')) {
      // Keep the retired auth mode visible until the account is explicitly
      // reconfigured; never reinterpret its page-session record as an API key.
      authTypes.add('relay');
    }
    authTypes.sort();
    final oauthLimitation = connector.authTypeLimitations['oauth'];
    if (!authTypes.contains(_authType)) {
      _authType = _connectorType == 'gitlab-duo' && authTypes.contains('pat')
          ? 'pat'
          : authTypes.first;
    }
    final authLimitation = connector.authTypeLimitations[_authType];
    final legacyAistudioRelay =
        _connectorType == 'aistudio' && _authType == 'relay';
    final currentRouteUnavailable = _localCliRouteUnavailable(
      _connectorType,
      _authType,
      isWeb: kIsWeb,
      platform: Theme.of(context).platform,
    );
    final l10n = AppLocalizations.of(context);
    final localCliPreparation = switch (_connectorType) {
      'codex-app-server' => l10n?.llmAccountUiUseThe ??
          'Use the native Codex CLI. Run codex login in the terminal first.',
      'agy-cli' => l10n?.llmAgyGuide ?? '安装 agy 后通过默认浏览器登录。仅支持文本。',
      'gemini-cli' =>
        l10n?.llmCodeAssistGuide ?? '请在桌面终端中通过 Google 登录 Code Assist。仅支持文本。',
      'claude-cli' =>
        l10n?.llmClaudeCliGuide ?? '安装原生 Claude Code 后通过默认浏览器登录。仅支持文本。',
      'zcode-cli' => l10n?.llmAccountUiUseTheNative ??
          'Use the native ZCode app-server; sign in in the official app first.',
      'auggie' => l10n?.llmAccountUiLocalCliAuggiePreparation ??
          'Install Auggie CLI and sign in with auggie login.',
      'devin-cli-agentic' => l10n?.llmAccountUiLocalCliDevinPreparation ??
          'Install the official Devin CLI, enter its full path below, and trust the executable.',
      _ => l10n?.llmAccountUiLocalCliStepActionPrepare ??
          'Install and sign in from the official app or terminal.',
    };
    final qoderPatPreparation = l10n?.llmAccountUiQoderPatPreparation ??
        'Create a Qoder Personal Access Token in the official Qoder account settings and copy the token beginning with pt-. Keep it private.';
    final qoderPatConnectAction = l10n?.llmAccountUiQoderPatConnectAction ??
        'Enter the pt- token in the Qoder PAT field below, then save the account.';
    final localCliConnectAction = _connectorType == 'devin-cli-agentic'
        ? l10n?.llmAccountUiLocalCliDevinConnectAction ??
            'New account: save to start its isolated login. Existing account: select Reconnect official Devin CLI, then save.'
        : l10n?.llmAccountUiLocalCliStepActionConnect ??
            'Save the account; run its check button first when available.';
    final qoderOauthLabel =
        '${widget.providerCatalog.findProvider('qoder')?.displayName ?? 'Qoder'} ${_connectorAuthLabel('oauth', l10n: l10n)}';
    final localCliRecovery = _connectorType == 'devin-cli-agentic'
        ? l10n?.llmAccountUiLocalCliDevinRecovery ??
            'Check the executable path and trust setting below, then save again; for an existing account, enable reconnect first.'
        : l10n?.llmAccountUiLocalCliRecoverySteps ??
            'Confirm the official CLI is installed and signed in, then retry the check or save the account.';
    final commandCodeModels = _commandCodeModels;
    final commandCodeProtocols = _commandCodeProtocolsForSelectedModel();
    final modelsReadOnly = subscriptionGateways.contains(_providerPresetId) ||
        const {
          'cloudflare-ai',
          'agy-cli',
          'gemini-cli',
          'claude-cli',
          'codex-app-server',
          'devin-cli-agentic',
          'kimi-coding',
          'mistral-vibe',
          'minimax-code',
          'minimax-code-cn',
          'qwenwork',
          'qwenwork-enterprise',
          'codex-device',
          'inf-code',
          'freebuff',
          'megabrain',
          'kilocode',
          'grok-cli',
          'xai-oauth',
          'muse-code',
          'command-code',
          'cline',
          'clinepass',
          'trae',
        }.contains(_connectorType);
    final selectedCommandCodeProtocol =
        commandCodeProtocols.contains(_commandCodeModelProtocol)
            ? _commandCodeModelProtocol
            : '';
    final gateway = isGatewayPreset(_providerPresetId);
    final title = gateway
        ? _shortcutTitle(_providerPresetId!, l10n)
        : _accountPresetForId(_providerPresetId)?.displayName ??
            _compatibleDefaults[_compatibleDefaultId]?.name ??
            _connectorTitle(
              _connectorType,
              l10n,
              subscription: _authType == 'oauth',
            ) ??
            connector.displayName;
    final custom = _connectorType == 'openai-compatibility' &&
        (_providerPresetId == null ||
            llmAccountShortcutPresets.containsKey(_providerPresetId));
    final cookie = _authType == 'cookie';
    final websiteLogin = _websiteLoginUri;
    final modelMenu = switch (_connectorType) {
      'uc' => ('uc', ucModelSuggestions),
      _ when cookie && _endpoint.text.trim() == zenMuxStudioBase => (
          'studio',
          studioModelSuggestions,
        ),
      'venice-web' => ('venice', veniceModelSuggestions),
      _ when cookie && _endpoint.text.trim() == yuanbaoBase => (
          'yuanbao',
          yuanbaoModelIds,
        ),
      _ when cookie && _endpoint.text.trim() == vercelBase => (
          'v0',
          vercelModelSuggestions,
        ),
      _ when cookie && _endpoint.text.trim() == t3Base => (
          't3',
          t3ModelSuggestions,
        ),
      _ => null,
    };
    final lmStudio = _providerPresetId == 'lmstudio';
    final urlGuide = cookie
        ? l10n?.llmAccountGuideCookieUrl ?? '请输入 HTTPS API 基础地址。'
        : lmStudio
            ? l10n?.llmAccountGuideLmStudio ?? '请填写完整的 LM Studio 聊天接口地址。'
            : l10n?.llmAccountGuideBaseUrl ??
                '请输入 API 基础地址，例如 https://api.example.com/v1。';
    final openRouter = custom &&
        _authType == 'api_key' &&
        _isOpenRouterEndpoint(_endpoint.text.trim());
    final usesProviderFormSurface = _usesProviderFormSurface;
    final embeddedAvailable = hasAccountWebView(Theme.of(context).platform);
    final zedUnavailable = _connectorType == 'zed-hosted' && !embeddedAvailable;
    final googleOAuth = _authType == 'oauth' &&
        (_connectorType == 'gemini' || _connectorType == 'aistudio');
    final builderLogin = !kIsWeb &&
        _connectorType == 'amazon-q' &&
        _authType == 'oauth' &&
        !_details &&
        widget.account == null;
    final signIn = _authType == 'oauth' &&
        (!_usesJsonCredential || builderLogin) &&
        widget.account == null &&
        authLimitation == null;
    final apiKeyLabel = switch (_connectorType) {
      _ when gateway => l10n?.llmGatewayKey ?? '网关密钥',
      'bedrock' => 'Amazon Bedrock API Key',
      'cursor' => 'Cursor User API Key',
      'cloudflare-ai' => 'Cloudflare API Token',
      'azure-ai' || 'azure-openai' => 'Azure API Key',
      'aihorde' => l10n?.llmAccountUiAIHordeAPI ?? 'AI Horde API Key（可选优先级）',
      'glm-cn' =>
        'GLM ${l10n?.llmCodingPlan ?? 'Coding Plan'} · ${l10n?.mcpApiKey ?? 'API Key'}',
      'minimax-cn' => 'MiniMax (China) API Key',
      'opencode-go' => 'OpenCode Go API Key',
      'opencode-zen' => 'OpenCode Zen API Key',
      'qwen-cloud' => 'Qwen Cloud API Key',
      'qwen-cloud-token-plan' => 'Qwen Cloud Token Plan API Key',
      _ when _details => l10n?.llmAccountUiCredentialsText ?? '凭据',
      _ => l10n?.mcpApiKey ?? 'API 密钥',
    };
    final options = KeyedSubtree(
      key: _optionsKey,
      child: ListTile(
        key: const ValueKey('llm_account_details'),
        contentPadding: EdgeInsets.zero,
        title: Text(l10n?.llmAccountOptions ?? '名称、模型与连接设置'),
        subtitle: _details || _name.text == title
            ? null
            : ConstrainedText(
                '${l10n?.llmAccountName ?? '账号名称'} · ${_name.text}',
                maxLines: 1,
              ),
        trailing: Icon(_details ? Icons.expand_less : Icons.expand_more),
        onTap: () {
          setState(() => _details = !_details);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final target = _optionsKey.currentContext;
            if (target != null) Scrollable.ensureVisible(target);
          });
        },
      ),
    );
    final providerFormProtocols = _accountApiProtocolOptions.isEmpty
        ? <String>[_apiProtocol]
        : _accountApiProtocolOptions;
    final providerForm = ProviderFormSurface(
      key: const ValueKey('llm_provider_form_surface'),
      nameController: _name,
      apiKeyController: _credential,
      urlController: _endpoint,
      protocol: _effectiveAccountProtocol,
      protocols: providerFormProtocols,
      protocolLabels: apiProtocolLabels,
      credentialIdentity:
          '${widget.account?.id ?? 'new'}|$_connectorType|$_authType|'
          '${_reusedCredential?.reference ?? ''}|'
          '${_reusedCredential?.origin ?? ''}|'
          '${_apiKeyDestinationOrigin ?? ''}',
      credentialReadOnly: _reusedCredential != null ||
          (_editingSameApiCredential &&
              _credential.text.isEmpty &&
              !_replaceCredential),
      onRevealCredential: _reusedCredential == null ||
              widget.revealCredentialCandidate == null ||
              _apiKeyDestinationOrigin == null
          ? null
          : () => widget.revealCredentialCandidate!(
                _reusedCredential!,
                _connectorType,
                _apiKeyDestinationOrigin!,
              ),
      urlReadOnly: _fixedPreset != null,
      nameFieldKey: const ValueKey('llm_account_name'),
      apiKeyFieldKey: const ValueKey('llm_account_key'),
      urlFieldKey: const ValueKey('llm_provider_form_url'),
      protocolFieldKey: const ValueKey('llm_account_protocol'),
      nameFocusNode: _nameFocus,
      apiKeyFocusNode: _credentialFocus,
      urlFocusNode: _endpointFocus,
      nameErrorText: _nameInvalid
          ? l10n?.llmAccountUiPleaseEnter ?? 'Please enter an account name.'
          : null,
      apiKeyErrorText: _credentialInputError,
      urlErrorText: _endpointInvalid ? urlGuide : null,
      onNameChanged: (value) => setState(() {
        _nameEdited = value.trim().isNotEmpty;
        _nameInvalid = false;
        _draftChanged = true;
      }),
      onApiKeyChanged: (value) => setState(() {
        _credentialInputGeneration++;
        _credentialInputError = null;
        _testFeedback = null;
        _reusedCredential = null;
        if (value.trim().isEmpty) _clearImportedVertexCredential();
        _syncImportedVertexProjectId(value);
        _draftChanged = true;
      }),
      onUrlChanged: (_) => setState(() {
        _checkDraftOrigin(typing: true);
        _endpointInvalid = false;
        _testFeedback = null;
        _draftChanged = true;
      }),
      onProtocolChanged: (value) {
        if (value == null) return;
        setState(() {
          _apiProtocol = value;
          _draftChanged = true;
        });
      },
      errorText: _error,
      advanced: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          options,
          if (_editingSameApiCredential || _reusedCredential != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('llm_provider_form_replace_key'),
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _reusedCredential = null;
                          _replaceCredential = true;
                          _credential.clear();
                          _credentialInputError = null;
                        }),
                icon: const Icon(Icons.edit_outlined),
                label: Text(l10n?.llmEdit ?? 'Enter a different key'),
              ),
            ),
          if (_authType == 'api_key')
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('llm_account_paste_credential'),
                onPressed: _saving ? null : _pasteCredential,
                icon: const Icon(Icons.content_paste),
                label: Text(l10n?.llmAccountGuidePaste ?? 'Paste'),
              ),
            ),
        ],
      ),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              if (widget.account == null) BackButton(onPressed: _showPicker),
              Expanded(
                child: ConstrainedText(
                  widget.account == null
                      ? l10n?.llmAccountAdd ?? '添加账号'
                      : l10n?.llmAccountEditTitleEdit ?? '编辑 LLM 账号',
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  key: const ValueKey('llm_connector_picker_open'),
                  contentPadding: EdgeInsets.zero,
                  leading: _providerPresetId != null
                      ? const Icon(Icons.cloud_outlined, size: 30)
                      : _ConnectorBrandIcon(
                          providerId: _connectorType,
                          size: 30,
                        ),
                  title: ConstrainedText(
                    title,
                    key: ValueKey('llm_selected_auth_$_authType'),
                    maxLines: 1,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle:
                      gateway || !_details && (signIn || _authType == 'api_key')
                          ? null
                          : Text(
                              _authLabel(
                                _authType,
                                connectorType: _connectorType,
                                l10n: l10n,
                              ),
                            ),
                  trailing: Text(
                    l10n?.llmChangeProvider ?? '更换',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  onTap: () => _showPicker(changing: true),
                ),
                if (usesProviderFormSurface) ...[
                  if (widget.account == null &&
                      widget.listCredentialCandidates != null)
                    FutureBuilder<List<ProviderCredentialCandidate>>(
                      future: _credentialCandidates(),
                      builder: (context, snapshot) {
                        final candidates = snapshot.data ??
                            const <ProviderCredentialCandidate>[];
                        if (snapshot.connectionState != ConnectionState.done ||
                            candidates.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return ProviderAccountReuseEntry(
                          accountCount: candidates.length,
                          subtitle: _reusedCredential?.displayName,
                          onPressed: () => _pickCredentialCandidate(candidates),
                        );
                      },
                    ),
                  providerForm,
                ],
                if (!usesProviderFormSurface && _details) options,
                if (!usesProviderFormSurface && _details)
                  TextField(
                    key: const ValueKey('llm_account_name'),
                    controller: _name,
                    focusNode: _nameFocus,
                    decoration: InputDecoration(
                      label: ConstrainedText(l10n?.llmAccountName ?? '账号名称'),
                      errorText: _nameInvalid
                          ? l10n?.llmAccountUiPleaseEnter ?? '请输入账号名称。'
                          : null,
                    ),
                    onChanged: (value) => setState(() {
                      _nameEdited = value.trim().isNotEmpty;
                      _nameInvalid = false;
                      _draftChanged = true;
                    }),
                  ),
                const SizedBox(height: 8),

                if (zedUnavailable)
                  Text(l10n?.llmEmbeddedUnavailable ?? '此设备无法通过应用内浏览器登录。'),
                // Web cannot listen for the localhost callback in either browser.
                if (_connectorType == 'trae' && kIsWeb)
                  Text(
                    l10n?.llmLoopbackUnavailable ?? '网页版无法接收本机登录回调，请使用客户端登录。',
                  ),
                if (_connectorType == 'trae' && !kIsWeb) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _connectTraeSolo,
                    icon: const Icon(Icons.login),
                    label: Text(
                      l10n?.llmSignInProvider('Trae SOLO') ?? '登录 Trae SOLO',
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      AppLocalizations.of(context)
                              ?.llmAccountUiLoginCallbacks ??
                          '登录回调只在本机接收并写入安全凭据存储；不会保存回调地址或浏览记录。',
                    ),
                  ),
                ],
                if (connector.supportsChatAdapter != true ||
                    !LlmConnectorRegistry.isChatAdapterAuthTypeSupported(
                      _connectorType,
                      _authType,
                    ))
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)
                              ?.llmAccountUiChatAdapterDoesNot ??
                          'ChatAdapter 暂不支持此连接器；保存后，该账号的模型组不会出现在聊天与 Task Flow 模型选择器中。',
                    ),
                  ),
                if (_connectorType == 'openference' ||
                    _connectorType == 'openference-api')
                  Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      AppLocalizations.of(context)
                              ?.llmAccountUiAvailableModels ??
                          '可用模型取决于 Openference 账号计划；离线模型目录不代表已获授权。',
                    ),
                  ),
                const SizedBox(height: 8),

                if (currentRouteUnavailable)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _localCliUnavailableMessage(AppLocalizations.of(context)),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (_connectorType == 'qoder' &&
                    currentRouteUnavailable &&
                    authTypes.contains('oauth'))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('llm_qoder_use_oauth'),
                      onPressed: () => setState(() {
                        _draftChanged = true;
                        _applyAuthTypeSelection('oauth');
                      }),
                      child: Text(
                        AppLocalizations.of(context)
                                ?.llmAccountUiLocalCliAlternative(
                              qoderOauthLabel,
                            ) ??
                            'Use $qoderOauthLabel instead',
                      ),
                    ),
                  ),
                if (!_details && signIn && !googleOAuth && !zedUnavailable)
                  Text(
                    _connectorType == 'codex'
                        ? l10n?.llmChatGptSignInGuide ??
                            '使用 ChatGPT 订阅额度。请在浏览器中登录并授权，保持 Stroom 打开。'
                        : l10n?.llmOAuthGuideStepTwo ??
                            '请在此设备上登录并授权，保持 Stroom 打开。',
                  ),
                // Web cannot listen on localhost. Keep manual key entry there.
                if (!_details && _canSignInToPoe)
                  OutlinedButton.icon(
                    key: const ValueKey('llm_poe_sign_in'),
                    onPressed: _saving ? null : () => _saveSafely(poe: true),
                    icon: const Icon(Icons.login),
                    label: Text(l10n?.llmSignInProvider('Poe') ?? '登录 Poe'),
                  ),
                if (!_details &&
                    _authType == 'api_key' &&
                    const {
                      'console.anthropic.com',
                      'platform.deepseek.com',
                      'aistudio.google.com',
                    }.contains(_officialApiKeyUri?.host))
                  Text(
                    l10n?.llmApiKeyBillingNotice ??
                        '此密钥使用 API 额度，可能产生费用。它无法用于登录个人聊天账号。',
                    key: const ValueKey('llm_api_billing_notice'),
                  ),
                if (!_details &&
                    _authType == 'api_key' &&
                    _officialApiKeyUri != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _openOfficialApiKeyPage,
                      icon: const Icon(Icons.open_in_new),
                      label: Text(
                        l10n?.llmAccountGuideOpenConsole ?? '打开官方密钥控制台',
                      ),
                    ),
                  ),
                if (!_details && _canSignInToPoe)
                  Text(l10n?.llmPoePoints ?? '使用你的 Poe 积分。也可以手动填写密钥。')
                else if (subscriptionGateways.contains(_providerPresetId))
                  Text(
                    l10n?.llmSubscriptionGatewayGuide ??
                        'OmniRoute / CLIProxyAPI',
                  )
                else if (_providerPresetId == 'omniroute')
                  Text(l10n?.llmAccountGuideOmniRoute ?? 'OmniRoute API key')
                else if (!_details &&
                    _authType == 'api_key' &&
                    _officialApiKeyUri == null)
                  Text(
                    custom
                        ? l10n?.llmAccountGuideCustomCredential ??
                            '请向服务提供方获取 API Key。'
                        : l10n?.llmAccountGuideGetCredential(
                              title,
                              l10n.mcpApiKey,
                            ) ??
                            '请从 $title 的官方控制台获取 API Key。',
                  ),
                if (cookie && websiteLogin == null)
                  Text(
                    l10n?.llmAccountGuideCookie ??
                        '仅用于直接接受 Cookie 的可信 API。请手动粘贴 Cookie 值。',
                  ),
                if (!_details && custom && !lmStudio && _authType == 'none')
                  Text(
                    l10n?.llmAccountGuideCustomNoAuth ??
                        '请在下方填写服务的基础地址。仅当服务允许匿名访问时，才选择“无需密钥”。',
                  ),
                if (_details && gateway)
                  Text(l10n?.llmGatewaySetup ?? 'HTTPS /v1 · CORS'),
                if (_details &&
                    !gateway &&
                    !cookie &&
                    !lmStudio &&
                    authLimitation == null &&
                    !legacyAistudioRelay &&
                    !currentRouteUnavailable &&
                    !_localCliConnectorIds.contains(_connectorType) &&
                    !(_connectorType == 'qoder' && _authType == 'pat')) ...[
                  const SizedBox(height: 8),
                  _AccountGuideStep(
                    title: l10n?.llmAccountGuidePrepare ?? 'Prepare',
                    body: _connectorType == 'ollama' && _authType == 'none'
                        ? l10n?.llmAccountGuideOllamaLocal ??
                            'For same-device Ollama use http://localhost:11434. On a phone, localhost means the phone; use the reachable host address and allow LAN access.'
                        : _usesJsonCredential
                            ? _connectorType == 'bedrock'
                                ? l10n?.llmAccountGuideBedrockJson ??
                                    'Create JSON with AccessKeyId and SecretAccessKey from AWS IAM security credentials; include SessionToken for temporary keys.'
                                : _connectorType == 'amazon-q'
                                    ? l10n?.llmAccountGuideAmazonQJson ??
                                        'Import AWS Builder ID OAuth JSON containing refresh_token. Do not paste browser cookies or an AWS account password.'
                                    : l10n?.llmAccountGuideJson ??
                                        'Download the matching service-account JSON from your provider’s cloud console.'
                            : _connectorType == 'openai-compatibility' &&
                                    _authType == 'none'
                                ? l10n?.llmAccountGuideCustomNoAuth ??
                                    'Enter the service base URL below. Use this option only if the service accepts requests without an API key.'
                                : _connectorType == 'kilocode' &&
                                        _authType == 'none'
                                    ? l10n?.llmAccountGuideAnonymous ??
                                        'This mode needs no credential; only confirmed free models are available.'
                                    : _authType == 'none'
                                        ? l10n?.llmAccountGuideNoCredential ??
                                            'This authentication mode needs no credential. Confirm that the provider allows access without one.'
                                        : _authType == 'oauth'
                                            ? l10n?.llmAccountGuideOAuth ??
                                                'For a new account, save to start provider authorization and follow the sign-in prompt. Existing authorization is reused; repeat it only if it expires or its configuration changes.'
                                            : _authType ==
                                                    'aws_credential_chain'
                                                ? l10n?.llmAccountGuideAwsChain ??
                                                    'Configure the host AWS profile or instance role with Bedrock invoke permission; Stroom reads the default credential chain.'
                                                : _connectorType ==
                                                            'openai-compatibility' &&
                                                        _providerPresetId ==
                                                            null
                                                    ? l10n?.llmAccountGuideCustomCredential ??
                                                        'Get the API key from the operator of the service at the configured endpoint.'
                                                    : l10n?.llmAccountGuideGetCredential(
                                                          _connectorType ==
                                                                  'openai-compatibility'
                                                              ? _accountPresetForId(
                                                                          _providerPresetId)
                                                                      ?.displayName ??
                                                                  connector
                                                                      .displayName
                                                              : connector
                                                                  .displayName,
                                                          _connectorAuthLabel(
                                                              _authType,
                                                              l10n: l10n),
                                                        ) ??
                                                        'Get the required credential for ${connector.displayName} from its official account console.',
                    action: _authType == 'api_key' && _officialApiKeyUri != null
                        ? OutlinedButton.icon(
                            onPressed: _openOfficialApiKeyPage,
                            icon: const Icon(Icons.open_in_new),
                            label: Text(
                              l10n?.llmAccountGuideOpenConsole ??
                                  'Open official key console',
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 8),
                ],
                if (_connectorType == 'cloudflare-ai') ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _cloudflareAccountId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmCloudflareAccountIdLabel ??
                          'Cloudflare Account ID',
                      helperText:
                          AppLocalizations.of(context)?.llmAccountUiFindThe ??
                              '在 Cloudflare Dashboard 右侧找到 Account ID。',
                    ),
                    onChanged: (_) => setState(() {
                      if (_projectId.text.trim() != _autoImportedProjectId) {
                        _autoImportedProjectId = null;
                      }
                      _draftChanged = true;
                    }),
                  ),
                ],
                if (_connectorType == 'kilocode')
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiAPIKeys ??
                          'API Key 可添加为多个独立连接并通过模型组轮询。匿名模式只显示并调用已确认的免费模型；不会使用账号目录。',
                    ),
                  ),
                if (_connectorType == 'cline' || _connectorType == 'clinepass')
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiEachCline ??
                          '每个 Cline API Key 需保存为独立账号。模型目录按 Cline 或 ClinePass 分开刷新；目录本身不代表账号拥有订阅授权。',
                    ),
                  ),
                if (_connectorType == 'devin-cli-agentic')
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiOnlyLaunch ??
                          '仅启动官方 devin CLI。登录配置保存在此账号独立的 Stroom 应用目录；不会读取主机 Devin 登录或 API key。',
                    ),
                  ),
                if (_connectorType == 'codex-app-server')
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiUseThe ??
                          '使用本机 Codex CLI。请先在终端运行 codex login；Stroom 不读取或保存 CLI 登录数据。',
                    ),
                  ),
                if (_connectorType == 'zcode-cli')
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiUseTheNative ??
                          '使用本机 ZCode app-server 和 GLM Coding Plan。需要时请先在官方 ZCode 应用中登录；Stroom 不读取或保存 ZCode 登录数据。',
                    ),
                  ),
                if ((_localCliConnectorIds.contains(_connectorType) ||
                        (_connectorType == 'qoder' && _authType == 'pat')) &&
                    !currentRouteUnavailable) ...[
                  const SizedBox(height: 12),
                  if (_connectorType == 'claude-cli' ||
                      googleCliModels.containsKey(_connectorType))
                    _CliSignIn(
                      key: ValueKey(_connectorType),
                      route: _connectorType,
                      guide: localCliPreparation,
                      check: widget.account != null && !_draftChanged
                          ? () async {
                              await widget.modelDiscovery.testConnection(
                                widget.account!,
                              );
                            }
                          : null,
                    )
                  else if (!_details)
                    Text(
                      _connectorType == 'qoder'
                          ? qoderPatPreparation
                          : localCliPreparation,
                    )
                  else ...[
                    _LocalCliHelp(
                      number: 1,
                      title: AppLocalizations.of(context)
                              ?.llmAccountUiLocalCliStepPrepare ??
                          'Prepare the local CLI',
                      currentAction: _connectorType == 'qoder'
                          ? qoderPatPreparation
                          : localCliPreparation,
                      expectedResult: _connectorType == 'qoder'
                          ? l10n?.llmAccountUiQoderPatPrepared ??
                              'You have a private Qoder token that starts with pt-. '
                          : l10n?.llmAccountUiLocalCliPrepared ??
                              'The local CLI is ready for Stroom to launch on this desktop.',
                      recovery: _connectorType == 'qoder'
                          ? l10n?.llmAccountUiQoderPatRecovery ??
                              'If the token is rejected, create a new pt- token in Qoder and replace the saved token.'
                          : localCliRecovery,
                    ),
                    const SizedBox(height: 8),
                    _LocalCliHelp(
                      number: 2,
                      title: AppLocalizations.of(context)
                              ?.llmAccountUiLocalCliStepConnect ??
                          'Connect in Stroom',
                      currentAction: _connectorType == 'qoder'
                          ? qoderPatConnectAction
                          : localCliConnectAction,
                      expectedResult: _connectorType == 'qoder'
                          ? l10n?.llmAccountUiQoderPatExpectedReady ??
                              'The saved token is ready for Qoder requests.'
                          : l10n?.llmAccountUiLocalCliExpectedReady ??
                              'The account is saved and Stroom can start the local CLI.',
                      recovery: _connectorType == 'qoder'
                          ? l10n?.llmAccountUiQoderPatRecovery ??
                              'If the token is rejected, create a new pt- token in Qoder and replace the saved token.'
                          : localCliRecovery,
                      action: _connectorType == 'auggie'
                          ? OutlinedButton.icon(
                              onPressed:
                                  widget.account != null && !_draftChanged
                                      ? _testAuggieCli
                                      : null,
                              icon: const Icon(Icons.terminal),
                              label: Text(
                                AppLocalizations.of(context)
                                        ?.llmAccountUiTestThe ??
                                    'Test the local Auggie CLI',
                              ),
                            )
                          : _connectorType == 'codex-app-server'
                              ? OutlinedButton.icon(
                                  key: const ValueKey(
                                      'llm_local_cli_check_codex'),
                                  onPressed:
                                      widget.account != null && !_draftChanged
                                          ? _testCodexAppServer
                                          : null,
                                  icon: const Icon(Icons.terminal),
                                  label: Text(
                                    AppLocalizations.of(context)
                                            ?.llmAccountUiCheckLocal ??
                                        'Check the local Codex CLI sign-in',
                                  ),
                                )
                              : null,
                    ),
                    if (_connectorType == 'codex-app-server' &&
                        !kIsWeb &&
                        (Platform.isWindows ||
                            Platform.isLinux ||
                            Platform.isMacOS))
                      OutlinedButton.icon(
                        onPressed: _codexSigningIn ? null : _codexDeviceLogin,
                        icon: const Icon(Icons.login),
                        label: Text(
                          Localizations.localeOf(context).languageCode == 'zh'
                              ? 'Codex CLI 设备码登录'
                              : 'Codex CLI device sign-in',
                        ),
                      ),
                  ],
                ],
                if (_connectorType == 'devin-cli-agentic') ...[
                  TextField(
                    controller: _devinCliExecutable,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAccountUiOfficialDevinCLI ??
                          '官方 Devin CLI 可执行文件绝对路径',
                      helperText:
                          AppLocalizations.of(context)?.llmAccountUiCopyThe ??
                              '从 Devin 官方安装位置复制 devin 可执行文件的完整路径。',
                    ),
                    onChanged: (_) => setState(() {
                      _trustDevinCliExecutable = false;
                      _draftChanged = true;
                    }),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _trustDevinCliExecutable,
                    title: Text(
                      widget.account != null &&
                              _devinCliExecutable.text.trim() ==
                                  _initialDevinCliExecutable
                          ? AppLocalizations.of(context)
                                  ?.llmAccountUiRetrustCurrent ??
                              '重新信任当前 CLI 可执行文件并更新 SHA-256'
                          : AppLocalizations.of(context)?.llmAccountUiIHave ??
                              '我已从 Devin 官方渠道安装并信任此可执行文件',
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context)?.llmAccountUiStroomFixes ??
                          'Stroom 固定当前文件的 SHA-256；文件改变后会拒绝启动。',
                    ),
                    onChanged: (value) => setState(() {
                      _trustDevinCliExecutable = value ?? false;
                      _draftChanged = true;
                    }),
                  ),
                ],
                if (_connectorType == 'devin-cli-agentic' &&
                    widget.account != null)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _reconnectCli,
                    title: Text(
                      AppLocalizations.of(context)?.llmAccountUiLogBack ??
                          '重新登录官方 Devin CLI',
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context)
                              ?.llmAccountUiReauthenticateThe ??
                          '重新认证此账号的独立 CLI 登录配置。',
                    ),
                    onChanged: currentRouteUnavailable
                        ? null
                        : (value) => setState(() {
                              _reconnectCli = value ?? false;
                              _draftChanged = true;
                            }),
                  ),
                if (authLimitation != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      authLimitation,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (authLimitation != null)
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiPleaseSelect ??
                          '请选择受支持的认证方式后再保存此账号。',
                    ),
                  ),
                if (_connectorType == 'aistudio' && _authType == 'relay')
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiTheLegacyAI ??
                          '旧版 AI Studio 网页会话连接已停用。请选择 API Key 或受支持的 OAuth 并重新授权。',
                    ),
                  ),
                if (_connectorType == 'qoder' && _authType == 'oauth') ...[
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)?.llmAccountUiQoderOAuth ??
                        'Qoder OAuth 需要服务管理员提供完整的 OAuth authorize、token、user-info URL 和 client credentials。授权后只将 DashScope API key 与敏感 OAuth 凭据保存在平台安全存储中；不会使用浏览器 Cookie。上游未定义 refresh grant；凭据失效时请重新授权。',
                  ),
                  TextField(
                    controller: _qoderAuthorizeUrl,
                    decoration: InputDecoration(
                      labelText: 'QODER_OAUTH_AUTHORIZE_URL',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  TextField(
                    controller: _qoderTokenUrl,
                    decoration: InputDecoration(
                      labelText: 'QODER_OAUTH_TOKEN_URL',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  TextField(
                    controller: _qoderUserInfoUrl,
                    decoration: InputDecoration(
                      labelText: 'QODER_OAUTH_USER_INFO_URL',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  TextField(
                    controller: _oauthClientId,
                    decoration: InputDecoration(
                      labelText: 'QODER_OAUTH_CLIENT_ID',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  TextField(
                    controller: _oauthClientSecret,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'QODER_OAUTH_CLIENT_SECRET',
                      helperText:
                          AppLocalizations.of(context)?.llmAccountUiSubmitTo ??
                              '只提交到平台安全存储；留空以保留现有 OAuth client secret。',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                ],
                if (_connectorType == 'qoder' && _authType == 'pat')
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      l10n?.llmAccountUiQoderPatDetails ??
                          'Enter a Qoder Personal Access Token beginning with pt-. Requests use the local qodercli, support text chat only, and can take up to 45 seconds.',
                    ),
                  ),
                if (_connectorType == 'gitlab-duo' && _authType == 'oauth') ...[
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)?.llmGitlabOAuthPrerequisites ??
                        'GitLab Duo OAuth 需要先在 GitLab 注册应用，并设置回调 http://localhost:20128/callback、权限 ai_features read_user。OAuth client ID 必填，client secret 按注册应用的类型填写；访问令牌会安全保存并在支持时自动刷新。PAT 可直接选择 Personal Access Token。',
                  ),
                  TextField(
                    controller: _oauthClientId,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmAccountGitLabClientId ??
                            'GitLab Duo OAuth client ID',
                      ),
                      helperText: AppLocalizations.of(context)
                              ?.llmAccountUiGitLabUser ??
                          'GitLab 用户设置 → Applications',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  TextField(
                    controller: _oauthClientSecret,
                    obscureText: true,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmAccountGitLabClientSecret ??
                            'GitLab Duo OAuth client secret',
                      ),
                      helperText:
                          AppLocalizations.of(context)?.llmAccountUiOnlySaved ??
                              '仅保存在平台安全存储；公开客户端可留空。',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                ],
                if (googleOAuth) ...[
                  Text(
                    l10n?.llmGoogleOAuthBilling ??
                        'Requests are billed to your Google Cloud project. Personal subscriptions do not apply.',
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      l10n?.llmGoogleOAuthSetup ?? 'Google OAuth setup',
                    ),
                    children: [
                      Text(
                        l10n?.llmGoogleOAuthPrerequisites ??
                            'Enable the Generative Language API and configure a Desktop OAuth client.',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _googleCloudProjectId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAccountUiGoogleCloud ??
                          'Google Cloud project ID',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  TextField(
                    controller: _oauthClientId,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmAccountGoogleClientId ??
                            'Google OAuth Desktop client ID',
                      ),
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  TextField(
                    controller: _oauthClientSecret,
                    obscureText: true,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmAccountGoogleClientSecret ??
                            'Google OAuth client secret',
                      ),
                      helperText: AppLocalizations.of(context)
                              ?.llmAccountUiOnlyStored ??
                          '只保存在平台安全存储中。',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                ],
                const SizedBox(height: 8),
                if (_connectorType == 'ghe-copilot' &&
                    _authType == 'oauth') ...[
                  Text(
                    AppLocalizations.of(context)
                            ?.llmAccountUiGitHubEnterprise ??
                        'GitHub Enterprise Cloud 或 Server 必须启用 Copilot，并允许 device OAuth。使用 HTTPS 实例地址；OAuth 应用客户端 ID 可由管理员提供，留空时使用公开客户端 ID。',
                  ),
                  TextField(
                    controller: _oauthClientId,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmAccountGitHubEnterpriseClientId ??
                            'GitHub Enterprise OAuth client ID (optional)',
                      ),
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_regionalUrls.length > 1) ...[
                  DropdownButtonFormField<String>(
                    key: const ValueKey('llm_account_region'),
                    itemHeight: null,
                    dropdownColor: StroomMenuStyle.surface(context),
                    borderRadius: StroomMenuStyle.borderRadius,
                    isExpanded: true,
                    initialValue: _regionalUrls.contains(_endpoint.text)
                        ? _endpoint.text
                        : null,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmApiRegion ?? 'API region',
                        maxLines: 1,
                      ),
                    ),
                    items: [
                      for (final url in _regionalUrls)
                        DropdownMenuItem(
                          value: url,
                          child: Text(_regionLabel(url, l10n)),
                        ),
                    ],
                    onChanged: (url) {
                      if (url == null || url == _endpoint.text) return;
                      setState(() {
                        _resetConnectionDraft();
                        _endpoint.text = url;
                        _draftChanged = true;
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                if (!usesProviderFormSurface &&
                    (_details ||
                        custom ||
                        _isAzureConnector ||
                        const {
                          'ollama',
                          'ghe-copilot',
                          'gitlab-duo',
                          'qwenwork-enterprise',
                        }.contains(_connectorType)) &&
                    _connectorType != 'cloudflare-ai' &&
                    _connectorType != 'codex-app-server' &&
                    !googleCliModels.containsKey(_connectorType) &&
                    _connectorType != 'claude-cli' &&
                    _connectorType != 'zcode-cli')
                  TextField(
                    controller: _endpoint,
                    maxLines: gateway ? null : 1,
                    keyboardType: gateway ? TextInputType.url : null,
                    focusNode: _endpointFocus,
                    enabled: _fixedPreset == null &&
                        _connectorType != 'devin-cli-agentic' &&
                        _connectorType != 'command-code' &&
                        _connectorType != 'aihorde' &&
                        _connectorType != 'uncloseai' &&
                        _connectorType != 'qoder' &&
                        _connectorType != 'qwenwork' &&
                        _connectorType != 'codex-device' &&
                        _connectorType != 'inf-code' &&
                        _connectorType != 'freebuff' &&
                        !_connectorType.startsWith('minimax-code') &&
                        _connectorType != 'mistral-vibe' &&
                        _connectorType != 'megabrain' &&
                        _connectorType != 'kilocode' &&
                        _connectorType != 'cline' &&
                        _connectorType != 'clinepass' &&
                        _connectorType != 'trae',
                    decoration: InputDecoration(
                      errorText: _endpointInvalid ? urlGuide : null,
                      errorMaxLines: 8,
                      label: custom && !_details
                          ? ConstrainedText(
                              l10n?.providerApiUrlLabel ?? 'API 地址',
                            )
                          : null,
                      labelText: custom && !_details
                          ? null
                          : _isAzureConnector
                              ? 'Azure resource / Foundry host'
                              : _connectorType == 'ghe-copilot'
                                  ? AppLocalizations.of(context)
                                          ?.llmAccountUiEndpointAddress ??
                                      'GitHub Enterprise instance HTTPS URL'
                                  : _connectorType == 'cline' ||
                                          _connectorType == 'clinepass'
                                      ? AppLocalizations.of(context)
                                              ?.llmAccountUiClineUses ??
                                          'Cline 使用固定服务端点'
                                      : _connectorType == 'aihorde'
                                          ? AppLocalizations.of(context)
                                                  ?.llmAccountUiAIHorde ??
                                              'AI Horde 使用固定 HTTPS Chat 端点'
                                          : _connectorType == 'uncloseai'
                                              ? AppLocalizations.of(context)
                                                      ?.llmAccountUiUncloseAIUses ??
                                                  'UncloseAI 使用固定 OpenAI Chat Completions 端点'
                                              : _connectorType == 'kilocode'
                                                  ? AppLocalizations.of(context)
                                                          ?.llmAccountUiKiloCodeUses ??
                                                      'Kilo Code 使用固定服务端点'
                                                  : _connectorType == 'qoder' ||
                                                          _connectorType ==
                                                              'trae'
                                                      ? AppLocalizations.of(
                                                                  context)
                                                              ?.llmAccountUiFixedService ??
                                                          '固定服务端点'
                                                      : AppLocalizations.of(
                                                                  context)
                                                              ?.llmAccountUiEndpointAddress ??
                                                          '端点地址（连接器需要时填写）',
                      floatingLabelBehavior:
                          gateway ? FloatingLabelBehavior.always : null,
                      hintText: gateway
                          ? 'https://gateway.example/v1'
                          : _isAzureConnector
                              ? 'https://resource.openai.azure.com'
                              : switch (_connectorType) {
                                  'ollama' => 'http://localhost:11434',
                                  'aihorde' => 'https://oai.aihorde.net/v1',
                                  'uncloseai' =>
                                    'https://hermes.ai.unturf.com/v1',
                                  'opencode-go' =>
                                    'https://opencode.ai/zen/go/v1',
                                  'opencode-zen' =>
                                    'https://opencode.ai/zen/v1',
                                  'command-code' => kCommandCodeBaseUrl,
                                  'ghe-copilot' => 'https://github.example.com',
                                  _ => 'https://api.example.com/v1',
                                },
                      helperText: _isAzureConnector
                          ? AppLocalizations.of(context)
                                  ?.llmAccountUiEnterAzure ??
                              '输入 Azure OpenAI resource 或 Azure AI Foundry host；部署和版本分别配置。'
                          : switch (_connectorType) {
                              'opencode-go' ||
                              'opencode-zen' =>
                                AppLocalizations.of(context)
                                        ?.llmAccountUiLeaveBlank ??
                                    '留空以使用此账号类型的官方模型目录和 API 端点。',
                              'command-code' => AppLocalizations.of(context)
                                      ?.llmAccountUiFixedHTTPS ??
                                  '使用 Command Code 的固定 HTTPS API 端点。',
                              'kilocode' => AppLocalizations.of(context)
                                      ?.llmAccountUiFixedHTTPSEndpoint ??
                                  '使用 Kilo Code 模型网关的固定 HTTPS 端点。',
                              'cline' ||
                              'clinepass' =>
                                AppLocalizations.of(context)
                                        ?.llmAccountUiFixedHTTPSChat ??
                                    '使用 Cline 的固定 HTTPS Chat Completions 端点。',
                              'uncloseai' => AppLocalizations.of(context)
                                      ?.llmAccountUiNoAPI ??
                                  '无需 API key；可选 key 仅用于身份标识。',
                              'aihorde' => AppLocalizations.of(context)
                                      ?.llmAccountUiAIHordeS ??
                                  'AI Horde 的匿名键或优先级 API Key 仅发送到其固定聊天服务端点。',
                              'trae' => AppLocalizations.of(context)
                                      ?.llmAccountUiSOLOUses ??
                                  'SOLO 使用固定的 Trae 服务端点；仅将 Cloud-IDE-JWT 发送到该端点。粘贴令牌约 14 天后需重新输入。',
                              _ => null,
                            },
                    ),
                    onChanged: (_) => setState(() {
                      _checkDraftOrigin(typing: true);
                      _draftChanged = true;
                      _compatibleDefaultId = null;
                      _endpointInvalid = false;
                    }),
                  ),
                if (custom && !gateway && !_endpointInvalid)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      urlGuide,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (_connectorType == 'ollama' && _authType == 'api_key')
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l10n?.llmAccountGuideOllamaLocal ??
                          'For same-device Ollama use http://localhost:11434. On a phone, localhost means the phone; use the reachable host address and allow LAN access.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (_isAzureConnector) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _azureDeployment,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAzureDeploymentIdLabel ??
                          'Azure deployment ID',
                      helperText: AppLocalizations.of(context)
                              ?.llmAccountUiTheDeployment ??
                          '部署 ID 会作为该账号唯一的上游模型 ID。',
                    ),
                    onChanged: (value) {
                      _models.text = value.trim();
                      setState(() => _draftChanged = true);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _azureApiVersion,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAzureApiVersionLabel ??
                          'Azure API version',
                      helperText: AppLocalizations.of(context)
                              ?.llmAzureApiVersionHelp ??
                          '默认值来自固定 OmniRoute Azure runtime。',
                    ),
                    onChanged: (_) => setState(() => _draftChanged = true),
                  ),
                ],
                if (_connectorType == 'amazon-q' && _authType == 'oauth') ...[
                  const SizedBox(height: 8),
                  if (builderLogin)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final method in const {
                          'builder': 'AWS Builder ID',
                          'google': 'Kiro · Google',
                          'github': 'Kiro · GitHub',
                        }.entries)
                          ChoiceChip(
                            label: Text(method.value),
                            selected: _kiroMethod == method.key,
                            onSelected: (_) => setState(() {
                              _kiroMethod = method.key;
                              _draftChanged = true;
                            }),
                          ),
                      ],
                    ),
                  if (!kIsWeb && _details) ...[
                    TextField(
                      controller: _idcStart,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'AWS IAM Identity Center · Start URL',
                        hintText: 'https://example.awsapps.com/start',
                      ),
                      onChanged: (_) => setState(() => _draftChanged = true),
                    ),
                    if (_idcStart.text.trim().isNotEmpty)
                      TextField(
                        controller: _idcRegion,
                        decoration: const InputDecoration(
                          labelText: 'AWS IAM Identity Center · Region',
                          hintText: 'us-east-1',
                        ),
                        onChanged: (_) => setState(() => _draftChanged = true),
                      ),
                  ],
                  if (!kIsWeb && _details && _idcStart.text.trim().isNotEmpty)
                    Text(
                      l10n?.llmSignInProvider('AWS IAM Identity Center') ??
                          '登录 AWS IAM Identity Center',
                    )
                  else if (!builderLogin)
                    Text(
                      AppLocalizations.of(context)
                              ?.llmAmazonQOAuthPrerequisites ??
                          '导入 AWS Builder ID OAuth 凭据 JSON，必须包含 refresh_token；也可提供 access_token、clientId 和 clientSecret。缺少客户端凭据时，Stroom 会通过 AWS OIDC 注册客户端后刷新令牌。令牌直接写入安全存储；Stroom 不读取浏览器 Cookie。仅支持 us-east-1 与 eu-central-1。',
                    ),
                  TextField(
                    controller: _region,
                    decoration: InputDecoration(
                      labelText:
                          AppLocalizations.of(context)?.llmAccountUiAmazonQ ??
                              'Amazon Q Developer 区域',
                      hintText: 'us-east-1',
                      error: _amazonQRegionError == null
                          ? null
                          : Text(
                              _amazonQRegionError!,
                              softWrap: true,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                    ),
                    onChanged: (value) => setState(() {
                      _draftChanged = true;
                      _amazonQRegionError = const {
                        'us-east-1',
                        'eu-central-1',
                      }.contains(value.trim().toLowerCase())
                          ? null
                          : _amazonQRegionErrorMessage();
                    }),
                  ),
                ],
                if (_connectorType == 'bedrock' ||
                    {'vertex', 'vertex-partner'}.contains(_connectorType)) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _region,
                    decoration: InputDecoration(
                      labelText:
                          _connectorType == 'bedrock' ? 'AWS 区域' : 'Vertex 区域',
                      hintText: _connectorType == 'bedrock'
                          ? 'us-east-1'
                          : 'us-central1',
                    ),
                    onChanged: (_) => setState(() {
                      _checkDraftOrigin();
                      _draftChanged = true;
                    }),
                  ),
                ],
                if (_connectorType == 'qwen-cloud') ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _region,
                    decoration: InputDecoration(
                      labelText:
                          AppLocalizations.of(context)?.llmAccountUiQwenCloud ??
                              'Qwen Cloud 区域 ID',
                      hintText: 'ap-southeast-1',
                      helperText: AppLocalizations.of(context)
                              ?.llmQwenCloudRegionHelp ??
                          'API Key 与区域绑定；支持 ap-southeast-1、cn-beijing、eu-central-1、cn-hongkong、ap-northeast-1、us-east-1。',
                    ),
                    onChanged: (_) => setState(() {
                      _checkDraftOrigin();
                      _draftChanged = true;
                    }),
                  ),
                ],
                if ({'vertex', 'vertex-partner'}.contains(_connectorType)) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _projectId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAccountUiGoogleCloud ??
                          'Google Cloud 项目 ID',
                      helperText: _connectorType == 'vertex-partner'
                          ? '伙伴模型需要项目 ID；服务账号可从 JSON 的 project_id 自动读取。'
                          : '可留空以使用服务账号 JSON 中的 project_id。',
                    ),
                    onChanged: (_) => setState(() {
                      if (_projectId.text.trim() != _autoImportedProjectId) {
                        _autoImportedProjectId = null;
                      }
                      _draftChanged = true;
                    }),
                  ),
                ],
                if ((_details ||
                        (!signIn &&
                            !const {
                              'none',
                              'cli_session',
                              'aws_credential_chain',
                            }.contains(_authType))) &&
                    !(_authType == 'oauth' &&
                        (oauthLimitation != null ||
                            _connectorType == 'qoder'))) ...[
                  const SizedBox(height: 8),
                  if (!kIsWeb &&
                      _connectorType == 'uc' &&
                      _authType == 'session_token')
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        onPressed: _saving ? null : _loginUc,
                        icon: const Icon(Icons.email_outlined),
                        label: Text(
                          l10n?.llmSignInProvider('UC · Email') ?? '登录 UC · 邮箱',
                        ),
                      ),
                    )
                  else if (websiteLogin != null) ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        key: const ValueKey('llm_website_login'),
                        onPressed:
                            _saving ? null : () => _openProviderPage(true),
                        icon: const Icon(Icons.open_in_browser),
                        label: Text(l10n?.llmCliLogin ?? '通过浏览器登录'),
                      ),
                    ),
                    Text(websiteLogin.host),
                    if (_connectorType == 'twinmind' &&
                        const String.fromEnvironment(
                          'STROOM_TWINMIND_FIREBASE_PROJECT',
                        ).isNotEmpty &&
                        const String.fromEnvironment(
                          'STROOM_TWINMIND_FIREBASE_API_KEY',
                        ).isNotEmpty) ...[
                      const Text('Firebase · {"refresh_token":"…"}'),
                      if (widget.account != null && l10n != null)
                        Text(l10n.llmTwinMindRecovery),
                    ],
                    if (_hasImportedWebsite)
                      Text(l10n?.llmWebsiteImported ?? '登录信息已导入。请核对账号并保存。')
                    else if (_canImportWebsite)
                      Text(
                        l10n?.llmWebsiteImportGuide ??
                            '在内置浏览器中登录并核对账号。如有导入按钮，点按后返回保存。也可以手动填写。',
                      )
                    else
                      Text(
                        l10n?.llmWebsiteManualReturn ?? '登录后请返回此处，手动填写凭据并保存。',
                      ),
                    const SizedBox(height: 8),
                  ],
                  if (cookie && _endpoint.text.trim() == t3Base)
                    const Text('Cookie · convex-session-id=…'),
                  if (cookie && _endpoint.text.trim() == museBase)
                    const Text('ecto_1_sess=…; Authorization=…'),
                  if (cookie && _endpoint.text.trim() == geminiWebBase) ...[
                    if (!_hasImportedWebsite)
                      const Text('__Secure-1PSID=…; __Secure-1PSIDTS=…'),
                    Text(
                      l10n?.llmGeminiCookieScope ??
                          '这些 Cookie 也可能用于其他 Google 服务。Stroom 仅将它们发送到 gemini.google.com。',
                    ),
                  ],
                  if (!_hasImportedWebsite &&
                      cookie &&
                      _endpoint.text.trim() == claudeWebBase)
                    const Text('sessionKey=…; lastActiveOrg=… · claude-…'),
                  if (!_hasImportedWebsite &&
                      cookie &&
                      _endpoint.text.trim() == arenaBase)
                    const Text('arena-auth-prod-v1=… · Arena model UUID'),
                  if (!_hasImportedWebsite &&
                      cookie &&
                      _endpoint.text.trim() == blackboxBase)
                    const Text('next-auth.session-token=…'),
                  if (cookie && _endpoint.text.trim() == notionBase) ...[
                    Text(
                      AppLocalizations.of(context)?.llmNotionRetention ??
                          'Each message saves a new conversation in your Notion workspace.',
                    ),
                    const Text('token_v2=…; space_id=…; notion_user_id=…'),
                  ],
                  if (cookie && _endpoint.text.trim() == dolaBase)
                    const Text(
                      'sessionid=…; ttwid=…; s_v_web_id=…; device_id=…',
                    ),
                  if (!usesProviderFormSurface) ...[
                    if (widget.account == null &&
                        _authType == 'api_key' &&
                        widget.listCredentialCandidates != null) ...[
                      FutureBuilder<List<ProviderCredentialCandidate>>(
                        future: _credentialCandidates(),
                        builder: (context, snapshot) {
                          final candidates = snapshot.data ??
                              const <ProviderCredentialCandidate>[];
                          if (snapshot.connectionState !=
                                  ConnectionState.done ||
                              candidates.isEmpty)
                            return const SizedBox.shrink();
                          return ProviderAccountReuseEntry(
                            accountCount: candidates.length,
                            subtitle: _reusedCredential?.displayName,
                            onPressed: () =>
                                _pickCredentialCandidate(candidates),
                          );
                        },
                      ),
                    ],
                    TextField(
                      controller: _credential,
                      focusNode: _credentialFocus,
                      enabled: _authType != 'none' &&
                          _authType != 'relay' &&
                          _authType != 'cli_session' &&
                          _authType != 'aws_credential_chain',
                      obscureText: true,
                      decoration: InputDecoration(
                        label: cookie
                            ? const ConstrainedText('Cookie')
                            : _authType == 'api_key'
                                ? ConstrainedText(apiKeyLabel)
                                : null,
                        labelText: _connectorType == 'amazon-q' &&
                                _authType == 'oauth'
                            ? AppLocalizations.of(context)
                                    ?.llmAccountUiAWSBuilder ??
                                'AWS Builder ID OAuth 凭据 JSON'
                            : _authType == 'none' ||
                                    _authType == 'relay' ||
                                    _authType == 'cli_session' ||
                                    _authType == 'aws_credential_chain'
                                ? AppLocalizations.of(context)
                                        ?.llmAccountUiThisAuthentication ??
                                    '该认证方式无需输入凭据'
                                : _connectorType == 'bedrock' &&
                                        _authType == 'aws_credentials'
                                    ? AppLocalizations.of(context)
                                            ?.llmAccountUiAWSCredentials ??
                                        'AWS 凭据 JSON'
                                    : _connectorType == 'vertex' &&
                                            _authType == 'service_account'
                                        ? AppLocalizations.of(context)
                                                ?.llmAccountUiServiceAccount ??
                                            '服务账号 JSON'
                                        : _authType == 'setup_token'
                                            ? 'Claude Setup Token'
                                            : cookie || _authType == 'api_key'
                                                ? null
                                                : _connectorType == 'qoder' &&
                                                        _authType == 'pat'
                                                    ? 'Qoder PAT（pt-…）'
                                                    : _connectorType == 'trae'
                                                        ? 'Trae Cloud-IDE-JWT'
                                                        : AppLocalizations.of(
                                                                    context)
                                                                ?.llmAccountUiCredentialsText ??
                                                            '凭据',
                        helperText: _connectorType == 'trae'
                            ? AppLocalizations.of(context)
                                    ?.llmAccountUiPasteThe ??
                                '粘贴 JWT 本身或完整的 “Cloud-IDE-JWT <token>” 请求头值。导入令牌不会自动刷新；应用内 Trae 登录的凭据会在到期时自动刷新。'
                            : _connectorType == 'cursor' &&
                                    _authType == 'api_key'
                                ? AppLocalizations.of(context)
                                        ?.llmAccountUiGetThe ??
                                    '从 cursor.com/dashboard/api 获取 User API Key（crsr_… 或 grok_…）。不会读取 Cursor IDE 登录。'
                                : _connectorType == 'aihorde' &&
                                        _authType == 'api_key'
                                    ? AppLocalizations.of(context)
                                            ?.llmAccountUiTheOptional ??
                                        '可选的 AI Horde API Key 只提高排队优先级（kudos），不会增加模型权限。选择“无需密钥”即可使用匿名模式。'
                                    : null,
                        hintText: _connectorType == 'trae'
                            ? 'Cloud-IDE-JWT eyJ…'
                            : _authType == 'aws_credential_chain'
                                ? AppLocalizations.of(context)
                                        ?.llmAccountUiUsingThe ??
                                    '使用运行环境的 AWS 默认凭据链'
                                : !widget.hasCredential
                                    ? AppLocalizations.of(context)
                                            ?.llmAccountUiSavedIn ??
                                        '保存在平台安全存储中'
                                    : AppLocalizations.of(context)
                                            ?.llmAccountUiLeaveBlankTo ??
                                        '留空以保留当前安全凭据',
                      ),
                      onChanged: (value) => setState(() {
                        _credentialInputGeneration++;
                        _credentialInputError = null;
                        _reusedCredential = null;
                        if (value.trim().isEmpty) {
                          _clearImportedVertexCredential();
                        }
                        _syncImportedVertexProjectId(value);
                        _draftChanged = true;
                      }),
                    ),
                    if (_authType != 'none' &&
                        _authType != 'relay' &&
                        _authType != 'cli_session' &&
                        _authType != 'aws_credential_chain')
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Wrap(
                          spacing: 8,
                          children: [
                            if (_authType != 'oauth' || _usesJsonCredential)
                              TextButton.icon(
                                key: const ValueKey(
                                  'llm_account_paste_credential',
                                ),
                                onPressed: _pasteCredential,
                                icon: const Icon(Icons.content_paste),
                                label: Text(
                                  l10n?.llmAccountGuidePaste ?? 'Paste',
                                ),
                              ),
                            if (_usesJsonCredential)
                              TextButton.icon(
                                onPressed: _pickCredentialJson,
                                icon: const Icon(Icons.file_open_outlined),
                                label: Text(
                                  l10n?.llmAccountGuideChooseJson ??
                                      'Choose JSON file',
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (_credentialInputError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _credentialInputError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
                if (_details &&
                    authLimitation == null &&
                    !legacyAistudioRelay &&
                    !_localCliConnectorIds.contains(_connectorType) &&
                    !(_connectorType == 'qoder' && _authType == 'pat')) ...[
                  const SizedBox(height: 4),
                  _AccountGuideStep(
                    title: l10n?.llmAccountGuideConnect ?? 'Enter and save',
                    body: l10n?.llmAccountGuideFillAndSave ??
                        'Fill the required fields above and save. Secrets are kept in platform secure storage. Changing authentication method clears the unsaved credential draft.',
                  ),
                ],
                if (!usesProviderFormSurface &&
                    (_details || (custom && _providerPresetId == null)) &&
                    _hasApiProtocolSelection) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('llm_account_protocol'),
                    dropdownColor: StroomMenuStyle.surface(context),
                    borderRadius: StroomMenuStyle.borderRadius,
                    isExpanded: true,
                    initialValue: _effectiveAccountProtocol,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        l10n?.llmAccountUiDefaultAPI ?? '默认 API 协议',
                        maxLines: 1,
                      ),
                    ),
                    items: [
                      for (final protocol in _accountApiProtocolOptions)
                        DropdownMenuItem(
                          value: protocol,
                          child: ConstrainedText(
                            apiProtocolLabels[protocol] ?? protocol,
                            maxLines: 1,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _apiProtocol = value;
                        _draftChanged = true;
                      });
                    },
                  ),
                ],
                if (!_details &&
                    widget.account == null &&
                    _authType == 'api_key')
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        l10n?.llmSaveBeforeModelRefresh ?? '保存账号后即可刷新模型目录。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),
                if (!_details &&
                    (const {'uc', 'venice-web'}.contains(_connectorType) ||
                        cookie &&
                            const {
                              claudeWebBase,
                              arenaBase,
                              zenMuxStudioBase,
                              yuanbaoBase,
                              vercelBase,
                              t3Base,
                            }.contains(_endpoint.text.trim())))
                  TextField(
                    key: ValueKey(
                      _endpoint.text.trim() == claudeWebBase
                          ? 'llm_claude_web_models'
                          : _endpoint.text.trim() == arenaBase
                              ? 'llm_arena_models'
                              : _connectorType == 'venice-web'
                                  ? 'llm_venice_models'
                                  : _connectorType == 'uc'
                                      ? 'llm_uc_models'
                                      : _endpoint.text.trim() == vercelBase
                                          ? 'llm_v0_models'
                                          : _endpoint.text.trim() == t3Base
                                              ? 'llm_t3_models'
                                              : _endpoint.text.trim() ==
                                                      yuanbaoBase
                                                  ? 'llm_yuanbao_models'
                                                  : 'llm_zenmux_models',
                    ),
                    controller: _models,
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(
                      labelText: l10n?.llmAccountUiUpstreamModels ?? '上游模型与能力',
                      suffixIcon: modelMenu != null
                          ? PopupMenuButton<String>(
                              key: ValueKey('${modelMenu.$1}_model_picker'),
                              tooltip:
                                  l10n?.llmAccountUiUpstreamModels ?? '上游模型与能力',
                              icon: const Icon(Icons.playlist_add_check),
                              itemBuilder: (context) {
                                final selected = _models.text
                                    .split('\n')
                                    .map((line) => line.split(',').first.trim())
                                    .toSet();
                                return [
                                  for (final id in modelMenu.$2)
                                    CheckedPopupMenuItem<String>(
                                      value: id,
                                      checked: selected.contains(id),
                                      child: ConstrainedText(id, maxLines: 1),
                                    ),
                                ];
                              },
                              onSelected: (id) {
                                final lines = _models.text.split('\n');
                                final index = lines.indexWhere(
                                  (line) => line.split(',').first.trim() == id,
                                );
                                if (index < 0) {
                                  lines.add(id);
                                } else {
                                  lines.removeAt(index);
                                }
                                _models.text = lines
                                    .where((line) => line.trim().isNotEmpty)
                                    .join('\n');
                              },
                            )
                          : null,
                      hintText:
                          const {'uc', 'venice-web'}.contains(_connectorType) ||
                                  const {
                                    vercelBase,
                                    t3Base,
                                  }.contains(_endpoint.text.trim())
                              ? null
                              : _endpoint.text.trim() == yuanbaoBase
                                  ? 'hunyuan\ndeepseek-r1'
                                  : 'deepseek/deepseek-chat',
                    ),
                  ),
                if (!usesProviderFormSurface && !_details) options,
                if (widget.account != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      l10n?.llmAccountUiConnectionStatusText ?? '连接状态',
                    ),
                    subtitle: Text(_statusLabel(_status, l10n)),
                  ),
                if (_details) ...[
                  if (const {
                        'command-code',
                        'openai-compatibility',
                      }.contains(_connectorType) &&
                      _hasApiProtocolSelection &&
                      commandCodeModels.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedCommandCodeModelId,
                      decoration: InputDecoration(
                        labelText:
                            AppLocalizations.of(context)?.llmAccountUiModelTo ??
                                '要配置的模型',
                      ),
                      items: [
                        for (final model in commandCodeModels)
                          DropdownMenuItem(
                            value: model.upstreamModelId,
                            child: Text(model.displayName),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) _selectCommandCodeModel(value);
                      },
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: selectedCommandCodeProtocol,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context)
                                ?.llmAccountUiModelAPI ??
                            '模型 API 协议',
                      ),
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: Text(
                            AppLocalizations.of(context)
                                    ?.llmAccountUiInheritAccount ??
                                '继承账号默认协议',
                          ),
                        ),
                        for (final protocol in commandCodeProtocols)
                          DropdownMenuItem(
                            value: protocol,
                            child: Text(
                              apiProtocolLabels[protocol] ?? protocol,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) _setCommandCodeModelProtocol(value);
                      },
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (!_isAzureConnector)
                    TextField(
                      controller: _models,
                      minLines: 3,
                      maxLines: 7,
                      readOnly: modelsReadOnly,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context)
                                ?.llmAccountUiUpstreamModels ??
                            '上游模型与能力',
                        hintText:
                            AppLocalizations.of(context)?.llmAccountUiOnePer ??
                                '每行一个：模型 ID,streaming,vision,tools',
                        helperText: subscriptionGateways
                                .contains(_providerPresetId)
                            ? null
                            : _connectorType == 'cloudflare-ai'
                                ? AppLocalizations.of(context)?.llmAccountUiModelID ??
                                    '模型 ID 和上下文长度来自固定目录；其他能力保持未知。'
                                : _connectorType == 'kilocode'
                                    ? _authType == 'none'
                                        ? AppLocalizations.of(context)
                                                ?.llmAccountUiAnonymousMode ??
                                            '匿名模式只允许 openrouter/free。连接账号后可使用该账号目录中的模型。'
                                        : AppLocalizations.of(context)
                                                ?.llmAccountUiModelsCome ??
                                            '模型来自 Kilo Code 目录；API Key 和设备 OAuth 使用各自保存的凭据。'
                                    : _connectorType == 'command-code'
                                        ? AppLocalizations.of(context)
                                                ?.llmAccountUiModelsAndCapabilities ??
                                            '模型和能力来自上游目录；在上方为每个模型选择其声明支持的 API 协议。'
                                        : _connectorType == 'devin-cli-agentic'
                                            ? AppLocalizations.of(context)
                                                    ?.llmAccountUiACPDoes ??
                                                'ACP 未提供稳定的模型目录；使用官方 CLI 当前默认模型。'
                                            : _connectorType == 'kimi-coding'
                                                ? AppLocalizations.of(context)
                                                        ?.llmAccountUiKimiCodeCLI ??
                                                    'Kimi Code CLI 仅开放已验证的 Coding Plan 模型目录。'
                                                : _connectorType == 'grok-cli'
                                                    ? AppLocalizations.of(context)
                                                            ?.llmAccountUiGrokBuild ??
                                                        'Grok Build 仅开放已验证的订阅模型目录。'
                                                    : _connectorType ==
                                                            'xai-oauth'
                                                        ? AppLocalizations.of(context)
                                                                ?.llmAccountUiXAIOAuth ??
                                                            'xAI OAuth 仅开放该账号从 API 获取的模型目录。'
                                                        : _connectorType == 'muse-code'
                                                            ? AppLocalizations.of(context)?.llmAccountUiMetaMuseOAuth ?? 'Meta Muse OAuth 仅开放该订阅账号从 API 获取的模型目录。'
                                                            : _connectorType == 'cline' || _connectorType == 'clinepass'
                                                                ? AppLocalizations.of(context)?.llmAccountUiModelsComeFrom ?? '模型来自 Cline 的 Chat Completions 目录；可用性由对应账号和订阅决定。'
                                                                : AppLocalizations.of(context)?.llmAccountUiTheAbility ?? '能力为显式声明；用 vision=false 显式禁用，未填写保持未知。',
                        helperMaxLines: 4,
                      ),
                      onChanged: _connectorType == 'devin-cli-agentic' ||
                              _connectorType == 'kimi-coding' ||
                              _connectorType.startsWith('qwenwork') ||
                              _connectorType == 'codex-device' ||
                              _connectorType == 'inf-code' ||
                              _connectorType == 'freebuff' ||
                              _connectorType.startsWith('minimax-code') ||
                              _connectorType == 'mistral-vibe' ||
                              _connectorType == 'megabrain' ||
                              _connectorType == 'kilocode' ||
                              _connectorType == 'grok-cli' ||
                              _connectorType == 'xai-oauth' ||
                              _connectorType == 'muse-code' ||
                              _connectorType == 'cline' ||
                              _connectorType == 'clinepass' ||
                              _connectorType == 'trae'
                          ? null
                          : (_) {
                              _refreshInheritedPresetProtocolOverridesFromDraft(
                                recordUserEdits: true,
                              );
                              setState(() {
                                _commandCodeModelProtocol =
                                    _selectedCommandCodeModelId == null
                                        ? ''
                                        : _commandCodeModelProtocolFor(
                                            _selectedCommandCodeModelId!,
                                          );
                                _draftChanged = true;
                              });
                            },
                    ),
                  const SizedBox(height: 8),
                  if (authLimitation == null &&
                      !legacyAistudioRelay &&
                      !currentRouteUnavailable)
                    _AccountGuideStep(
                      title: l10n?.llmAccountGuideVerify ?? 'Verify models',
                      body: modelsReadOnly
                          ? l10n?.llmAccountGuideCatalogManaged ??
                              'Save first and refresh the model catalog when enabled. If refresh is disabled, this connector supplies the models shown and they cannot be edited manually.'
                          : {
                              'azure-openai',
                              'azure-ai',
                            }.contains(_connectorType)
                              ? l10n?.llmAccountGuideAzureModelRecovery ??
                                  'Save first, then check that the Azure host and API version match your resource and that the key can use the deployment. This connector uses the deployment ID as its model. If verification fails, correct the host, deployment ID, API version, or permissions and retry.'
                              : l10n?.llmAccountGuideModelRecovery ??
                                  'Save first, then refresh the model catalog. If discovery fails, check the base URL, protocol, region, key permissions and model access; correct the fields and retry, or enter model IDs manually.',
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: widget.account != null &&
                              !_draftChanged &&
                              !currentRouteUnavailable &&
                              !{
                                'kimi-coding',
                                'devin-cli-agentic',
                              }.contains(_connectorType)
                          ? _discoverModels
                          : null,
                      icon: const Icon(Icons.refresh),
                      label: Text(
                        AppLocalizations.of(context)
                                ?.llmAccountUiRefreshModel ??
                            '刷新模型目录',
                      ),
                    ),
                  ),
                  if (widget.account == null || _draftChanged)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        AppLocalizations.of(context)
                                ?.llmAccountUiTheModelDirectory ??
                            '保存账号和修改后可刷新模型目录。',
                      ),
                    ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Semantics(
                    key: _saveErrorKey,
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                if (_testFeedback != null) ...[
                  const SizedBox(height: 8),
                  Semantics(
                    key: const ValueKey('llm_account_test_feedback'),
                    liveRegion: true,
                    child: Text(
                      _testFeedback!,
                      style: TextStyle(
                        color: _testPassed
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            spacing: 8,
            children: [
              if (usesProviderFormSurface)
                TextButton.icon(
                  key: const ValueKey('llm_account_test_connection'),
                  onPressed: _saving || !_supportsApiKeyConnectionTest
                      ? null
                      : () => _saveSafely(testConnection: true),
                  icon: _testingConnection
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering),
                  label: Text(
                    _testingConnection
                        ? l10n?.connectivityTestTesting ?? 'Testing…'
                        : !_supportsApiKeyConnectionTest
                            ? l10n?.connectivityTestUnsupportedMethod ??
                                'Unsupported test method'
                            : l10n?.providerConnectivityTest ??
                                'Connectivity test',
                  ),
                ),
              TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: Text(AppLocalizations.of(context)?.llmCancel ?? '取消'),
              ),
              if (openRouter && !kIsWeb)
                OutlinedButton(
                  key: const ValueKey('llm_openrouter_login'),
                  onPressed:
                      _saving ? null : () => _saveSafely(openRouter: true),
                  child: Text(
                    l10n?.llmSignInProvider('OpenRouter') ??
                        'Sign in to OpenRouter',
                  ),
                ),
              if (widget.account != null &&
                  _authType == 'oauth' &&
                  !zedUnavailable &&
                  oauthLimitation == null)
                OutlinedButton(
                  onPressed:
                      _saving ? null : () => _saveSafely(reconnectOAuth: true),
                  child: Text(
                    AppLocalizations.of(context)?.llmReauthorize ?? '重新授权',
                  ),
                ),
              FilledButton(
                key: const ValueKey('llm_account_submit'),
                onPressed: _saving ||
                        ((currentRouteUnavailable || zedUnavailable) &&
                            widget.account == null)
                    ? null
                    : _saveSafely,
                child: _saving
                    ? Semantics(
                        liveRegion: true,
                        child: Text(
                          _testingConnection
                              ? (l10n?.connectivityTestTesting ?? 'Testing…')
                              : (l10n?.modelSaving ?? '保存中…'),
                        ),
                      )
                    : Text(
                        signIn
                            ? l10n?.llmSignInProvider(
                                  _connectorType == 'codex' ? 'ChatGPT' : title,
                                ) ??
                                '登录 $title'
                            : l10n?.llmSave ?? '保存',
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _discoverModels() async {
    if (widget.account == null || _draftChanged) return;
    try {
      final models = await widget.modelDiscovery.discoverModels(
        widget.account!,
        refreshRemote: true,
      );
      if (!mounted || _draftChanged) return;
      setState(() {
        _discoveredModels = models;
        if (!models.any(
          (model) => model.upstreamModelId == _selectedCommandCodeModelId,
        )) {
          final firstModel = models.firstOrNull;
          _selectedCommandCodeModelId = firstModel?.upstreamModelId;
          final override = firstModel?.config['apiProtocolOverride'];
          _commandCodeModelProtocol = override is String ? override : '';
        }
        _models.text = models
            .map(
              (model) => [
                model.upstreamModelId,
                ...model.capabilities.entries
                    .where((entry) => entry.value is bool)
                    .map(
                      (entry) => entry.value == true
                          ? entry.key
                          : '${entry.key}=false',
                    ),
                if ({
                      'command-code',
                      'openai-compatibility',
                    }.contains(_connectorType) &&
                    model.config['apiProtocolOverride'] is String)
                  'apiProtocolOverride=${model.config['apiProtocolOverride']}',
              ].join(','),
            )
            .join('\n');
        _refreshInheritedPresetProtocolOverridesFromDraft();
        for (final model in models) {
          final override = model.config['apiProtocolOverride'];
          if (model.config['apiProtocolOverrideSource'] ==
                  'provider-preset-default' &&
              override is String) {
            _inheritedPresetProtocolOverrides[model.upstreamModelId] = override;
          }
        }
        final preset = _accountPresetForId(_providerPresetId);
        _generatedPresetFallbackLines.clear();
        _generatedPresetFallbackModelIds.clear();
        if (preset != null) {
          for (final model in models) {
            if (model.config['catalogSource'] != 'pinned-provider-preset') {
              continue;
            }
            final fallback = preset.fallbackModels
                .where(
                  (item) =>
                      '${preset.modelIdPrefix}${item.id}' ==
                      model.upstreamModelId,
                )
                .firstOrNull;
            if (fallback == null) continue;
            final override = model.config['apiProtocolOverride'];
            if (override != fallback.apiProtocolOverride ||
                (override is String &&
                    model.config['apiProtocolOverrideSource'] !=
                        'provider-preset-default')) {
              continue;
            }
            final line = _accountModelEditorLine(
              model,
              includeApiProtocolOverride: true,
            );
            final lineWithoutOverride = line
                .split(',')
                .where((part) => !part.startsWith('apiProtocolOverride='))
                .join(',');
            if (lineWithoutOverride !=
                fallback.accountEditorLine(
                  modelIdPrefix: preset.modelIdPrefix,
                )) {
              continue;
            }
            _generatedPresetFallbackModelIds.add(model.upstreamModelId);
            _generatedPresetFallbackLines.add(line);
          }
        }
        _commandCodeModelProtocol = _selectedCommandCodeModelId == null
            ? ''
            : _commandCodeModelProtocolFor(_selectedCommandCodeModelId!);
        _draftChanged = true;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = _connectorType == 'auggie'
            ? AppLocalizations.of(context)?.llmAccountUiAuggieCLI ??
                'Auggie CLI model list 未返回目录；已保留固定模型目录。'
            : _connectorType == 'vertex-partner'
                ? AppLocalizations.of(context)?.llmAccountUiVertexAI ??
                    'Vertex AI Partners 需要有效的 Google Cloud 项目和有权限的服务账号；Express API Key 仅支持 Gemini。'
                : AppLocalizations.of(context)?.llmAccountUiFailedTo ??
                    '模型目录读取失败，请检查账号认证和连接设置。',
      );
    }
  }

  Future<void> _testAuggieCli() async {
    final account = widget.account;
    if (account == null || _draftChanged) return;
    try {
      await widget.modelDiscovery.testConnection(account);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)?.llmAccountUiAuggieCLIIs ??
                'Auggie CLI 已安装并可运行。',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  bool _codexSigningIn = false;

  Future<void> _codexDeviceLogin() async {
    if (_codexSigningIn) return;
    setState(() => _codexSigningIn = true);
    try {
      final ok = await CodexAppServerService().deviceLogin((url, code) async {
        if (!mounted) return false;
        return await showDialog<bool>(
                context: context,
                builder: (ctx) {
                  final labels = MaterialLocalizations.of(ctx);
                  return AlertDialog(
                    scrollable: true,
                    title: const Text('Codex CLI'),
                    content: SelectableText(code),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(labels.cancelButtonLabel)),
                      TextButton(
                          onPressed: () async {
                            await launchUrl(url,
                                mode: LaunchMode.externalApplication);
                          },
                          child: Text(url.host)),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(labels.okButtonLabel)),
                    ],
                  );
                }) ??
            false;
      });
      if (mounted && ok) await _testCodexAppServer();
    } catch (_) {
      if (mounted) await _testCodexAppServer();
    } finally {
      if (mounted) setState(() => _codexSigningIn = false);
    }
  }

  Future<void> _testCodexAppServer() async {
    final account = widget.account;
    if (account == null || _draftChanged) return;
    try {
      await widget.modelDiscovery.testConnection(account);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)?.llmAccountUiCodexCLI ??
                'Codex CLI 已登录并可运行。',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _saveSafely(
      {bool reconnectOAuth = false,
      bool openRouter = false,
      bool poe = false,
      bool testConnection = false}) async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _testingConnection = false;
      _error = null;
      _testFeedback = null;
    });
    try {
      await _save(
        reconnectOAuth: reconnectOAuth,
        openRouter: openRouter,
        poe: poe,
        testConnection: testConnection,
      );
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() => _error = _connectorType == 'vertex-partner'
          ? l10n?.llmAccountUiVertexAIPartners ??
              'Vertex AI Partners 需要有效项目 ID；服务账号可从 JSON 读取，API Key 必须绑定项目。'
          : l10n?.llmAccountUiAccountSaving ?? '账号保存失败。请检查账号信息和安全存储状态。');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _testingConnection = false;
        });
        if (_error != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final target = _saveErrorKey.currentContext;
            if (target != null) Scrollable.ensureVisible(target);
          });
        }
      }
    }
  }

  Future<void> _connectTraeSolo() async {
    if (kIsWeb) return;
    final generation = _credentialInputGeneration;
    bool current() =>
        mounted &&
        _connectorType == 'trae' &&
        generation == _credentialInputGeneration;
    final browser = await _loginBrowser(context, 'trae', embedded: true);
    if (browser == null || !current()) return;
    LlmOAuthLoopback? loopback;
    try {
      loopback = await LlmOAuthLoopback.bind('/authorize');
      final state = List<int>.generate(
        32,
        (_) => Random.secure().nextInt(256),
      ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      if (!current()) return;
      final callback = loopback.nextCallback().timeout(
            const Duration(minutes: 5),
          );
      callback.ignore();
      final authorizationUri = TraeSoloConnector.authorizationUri(
        loopback.redirectUri,
        state,
      );
      if (!mounted) return;
      final callbackUri = browser == AccountBrowser.embedded
          ? await Navigator.of(context).push<Uri>(
              MaterialPageRoute<Uri>(
                builder: (_) => TraeSoloAuthorizationPage(
                  authorizationUri: authorizationUri,
                  callback: callback,
                ),
              ),
            )
          : await showDialog<Uri>(
              context: context,
              barrierDismissible: false,
              builder: (_) => _ExternalOAuthGuideDialog<Uri>(
                connectorType: 'Trae SOLO',
                authorizationUri: authorizationUri,
                callback: callback,
                browser: browser,
              ),
            );
      if (callbackUri == null || !current()) return;
      final credential = TraeSoloCredential.fromCallbackUri(
        callbackUri,
        expectedState: state,
      );
      await loopback.respond(accepted: true);
      if (!current()) return;
      final storedCredential = credential.toStoredValue();
      _credentialInputGeneration++;
      setState(() {
        _authType = 'session_token';
        _validatedTraeCallbackCredential = storedCredential;
        _credential.text = storedCredential;
        _credentialInputError = null;
        _draftChanged = true;
        _error = null;
      });
    } catch (_) {
      await loopback?.respond(accepted: false);
      if (!current()) return;
      setState(
        () => _error = AppLocalizations.of(context)?.llmAccountUiTraeThe ??
            'Trae 登录未完成，请重试或使用 Cloud-IDE-JWT 手动导入。',
      );
    } finally {
      await loopback?.close();
    }
  }

  void _focusInvalidField(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || node.context == null) return;
      node.requestFocus();
      Scrollable.ensureVisible(node.context!);
    });
  }

  static const _poeEndpoint = 'https://api.poe.com/v1/chat/completions';

  bool get _canSignInToPoe =>
      !kIsWeb &&
      _connectorType == 'openai-compatibility' &&
      _providerPresetId == 'poe' &&
      _authType == 'api_key' &&
      _endpoint.text.trim() == _poeEndpoint;

  Future<PoeGrant?> _signInToPoe() async {
    final generation = _credentialInputGeneration;
    bool current() =>
        mounted && _canSignInToPoe && generation == _credentialInputGeneration;
    var clientId = const String.fromEnvironment('POE_CLIENT_ID').trim();
    if (clientId.isEmpty) {
      var input = '';
      clientId = await showDialog<String>(
            context: context,
            builder: (dialog) => StatefulBuilder(
              builder: (dialog, update) {
                final l10n = AppLocalizations.of(dialog);
                return AlertDialog(
                  scrollable: true,
                  title: Text(l10n?.llmSignInProvider('Poe') ?? '登录 Poe'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n?.llmPoeClientHelp ?? '创建 Poe 客户端后，粘贴客户端 ID。无需密钥。',
                      ),
                      TextButton(
                        onPressed: () async {
                          try {
                            final opened = await launchUrl(
                              Uri.https('poe.com', '/api/clients'),
                              mode: LaunchMode.externalApplication,
                            );
                            if (opened) return;
                          } catch (_) {
                            // Keep the selectable address available on launch failure.
                          }
                          if (!dialog.mounted) return;
                          await showDialog<void>(
                            context: dialog,
                            builder: (context) => AlertDialog(
                              content: const SelectableText(
                                'https://poe.com/api/clients',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: Text(
                                    MaterialLocalizations.of(context)
                                        .closeButtonLabel,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                        child: const Text('poe.com/api/clients'),
                      ),
                      TextField(
                        key: const ValueKey('poe_client_id'),
                        autofocus: true,
                        autocorrect: false,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (value) {
                          if (value.trim().isNotEmpty &&
                              ModalRoute.of(dialog)?.isCurrent == true) {
                            Navigator.pop(dialog, value.trim());
                          }
                        },
                        onChanged: (value) =>
                            update(() => input = value.trim()),
                        decoration: InputDecoration(
                          label: ConstrainedText(
                            l10n?.llmPoeClientId ?? 'Poe 客户端 ID',
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: Text(l10n?.cancel ?? '取消'),
                    ),
                    FilledButton(
                      onPressed: input.isEmpty
                          ? null
                          : () => Navigator.pop(dialog, input),
                      child: Text(l10n?.browserContinue ?? '继续'),
                    ),
                  ],
                );
              },
            ),
          ) ??
          '';
    }
    if (!mounted || !current() || clientId.isEmpty) return null;
    final browser = await _loginBrowser(context, 'poe');
    if (!current() || browser == null) return null;
    final key = await PoeAuth.authorize(clientId, (url, callback) async {
      if (!mounted || !current()) return null;
      return showDialog<Uri>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ExternalOAuthGuideDialog<Uri>(
          connectorType: 'Poe',
          authorizationUri: url,
          callback: callback,
          browser: browser,
        ),
      );
    });
    return current() ? key : null;
  }

  Future<void> _save(
      {bool reconnectOAuth = false,
      bool openRouter = false,
      bool poe = false,
      bool testConnection = false}) async {
    _checkDraftOrigin();
    // Existing custom accounts can clear legacy host and API base aliases.
    final legacyCustom =
        widget.account?.connectorType == 'openai-compatibility' &&
            widget.account?.endpointConfig['providerPresetId'] == null;
    final endpoint = _endpoint.text.trim();
    if (_authType == 'cookie' &&
        !LlmConnectorRegistry.acceptsCookieEndpoint(endpoint)) {
      setState(() => _endpointInvalid = true);
      _focusInvalidField(_endpointFocus);
      return;
    }
    if (_connectorType == 'openai-compatibility' &&
        _fixedPreset == null &&
        !(legacyCustom && _providerPresetId == null && endpoint.isEmpty)) {
      final uri = Uri.tryParse(endpoint);
      if (uri == null ||
          (isGatewayPreset(_providerPresetId) &&
              !isOmniRouteEndpoint(endpoint)) ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment) {
        setState(() => _endpointInvalid = true);
        _focusInvalidField(_endpointFocus);
        return;
      }
    }
    final accountName = _name.text.trim();
    if (accountName.isEmpty) {
      setState(() {
        _details = true;
        _nameInvalid = true;
      });
      _focusInvalidField(_nameFocus);
      return;
    }
    final connector = widget.providerCatalog.findProvider(_connectorType)!;
    if (_connectorType == 'cursor' && _authType == 'api_key') {
      final candidate = _credential.text.trim();
      final retainingExistingKey = candidate.isEmpty &&
          widget.hasCredential &&
          widget.account?.connectorType == 'cursor' &&
          widget.account?.authType == 'api_key';
      if (!retainingExistingKey &&
          !(candidate.startsWith('crsr_') || candidate.startsWith('grok_'))) {
        setState(
          () => _error =
              AppLocalizations.of(context)?.llmAccountUiPleaseEnterThe ??
                  '请输入以 crsr_ 开头的 Cursor User API Key。',
        );
        return;
      }
    }
    final previousGoogleClientId = widget.account?.endpointConfig['clientId'];
    final isGoogleGenerativeLanguageAccount =
        _connectorType == 'gemini' || _connectorType == 'aistudio';
    final wasGoogleGenerativeLanguageAccount =
        widget.account?.connectorType == 'gemini' ||
            widget.account?.connectorType == 'aistudio';
    final geminiOAuthClientChanged = wasGoogleGenerativeLanguageAccount &&
        widget.account?.authType == 'oauth' &&
        isGoogleGenerativeLanguageAccount &&
        _authType == 'oauth' &&
        previousGoogleClientId != _oauthClientId.text.trim();
    final geminiOAuthClientSecretChanged = wasGoogleGenerativeLanguageAccount &&
        widget.account?.authType == 'oauth' &&
        isGoogleGenerativeLanguageAccount &&
        _authType == 'oauth' &&
        _oauthClientSecret.text.trim().isNotEmpty;
    final qoderOAuthConfigurationChanged =
        widget.account?.connectorType == 'qoder' &&
            widget.account?.authType == 'oauth' &&
            _connectorType == 'qoder' &&
            _authType == 'oauth' &&
            (widget.account!.endpointConfig['qoderLoginUrl'] !=
                    _qoderAuthorizeUrl.text.trim() ||
                widget.account!.endpointConfig['qoderExchangeUrl'] !=
                    _qoderTokenUrl.text.trim() ||
                widget.account!.endpointConfig['qoderUserInfoUrl'] !=
                    _qoderUserInfoUrl.text.trim() ||
                widget.account!.endpointConfig['qoderClientId'] !=
                    _oauthClientId.text.trim() ||
                _oauthClientSecret.text.trim().isNotEmpty);
    final qoderOAuthClientChanged = widget.account?.connectorType == 'qoder' &&
        widget.account?.authType == 'oauth' &&
        widget.account!.endpointConfig['qoderClientId'] !=
            _oauthClientId.text.trim();
    final gitLabOAuthConfigurationChanged = widget.account?.connectorType ==
            'gitlab-duo' &&
        widget.account?.authType == 'oauth' &&
        _connectorType == 'gitlab-duo' &&
        _authType == 'oauth' &&
        (widget.account!.endpointConfig['baseUrl'] != _endpoint.text.trim() ||
            widget.account!.endpointConfig['clientId'] !=
                _oauthClientId.text.trim() ||
            _oauthClientSecret.text.trim().isNotEmpty);
    final gheOAuthConfigurationChanged = widget.account?.connectorType ==
            'ghe-copilot' &&
        widget.account?.authType == 'oauth' &&
        _connectorType == 'ghe-copilot' &&
        _authType == 'oauth' &&
        (widget.account!.endpointConfig['gheUrl'] != _endpoint.text.trim() ||
            widget.account!.endpointConfig['copilotClientId'] !=
                _oauthClientId.text.trim());
    final providerPresetIdentityChanged = widget.account != null &&
        _connectorType == 'openai-compatibility' &&
        widget.account!.endpointConfig['providerPresetId'] != _providerPresetId;
    final savedRegion = widget.account?.endpointConfig['region'];
    final savedUri = _credentialEndpoint(
      _savedEndpoint,
      savedRegion is String ? savedRegion.trim() : '',
    );
    final draftUri = _credentialEndpoint(endpoint, _region.text.trim());
    final compatibleHostChanged = _guardEndpoint &&
        (savedUri?.scheme != draftUri?.scheme ||
            savedUri?.authority != draftUri?.authority);
    final credentialIdentityChanged = widget.account != null &&
        (widget.account!.connectorType != _connectorType ||
            widget.account!.authType != _authType ||
            providerPresetIdentityChanged ||
            compatibleHostChanged ||
            geminiOAuthClientChanged ||
            geminiOAuthClientSecretChanged ||
            qoderOAuthConfigurationChanged ||
            gitLabOAuthConfigurationChanged ||
            gheOAuthConfigurationChanged);
    if (_connectorType == 'gitlab-duo' &&
        _authType == 'oauth' &&
        _oauthClientId.text.trim().isEmpty) {
      setState(
        () => _error =
            AppLocalizations.of(context)?.llmAccountUiPleaseEnterYour ??
                '请输入 GitLab Duo OAuth client ID。',
      );
      return;
    }
    if (_connectorType == 'qoder' && _authType == 'oauth') {
      try {
        for (final value in [
          _qoderAuthorizeUrl.text,
          _qoderTokenUrl.text,
          _qoderUserInfoUrl.text,
        ]) {
          LlmOAuthAuthorizationAttempt.validateQoderOAuthEndpoint(value);
        }
      } catch (_) {
        setState(
          () => _error =
              AppLocalizations.of(context)?.llmAccountUiPleaseEnterA ??
                  '请输入有效的 HTTPS Qoder OAuth 管理员端点。',
        );
        return;
      }
      final needsSecret = widget.account == null ||
          widget.account?.authType != 'oauth' ||
          !widget.hasCredential ||
          qoderOAuthClientChanged ||
          _oauthClientSecret.text.trim().isNotEmpty;
      if (_oauthClientId.text.trim().isEmpty ||
          (needsSecret && _oauthClientSecret.text.trim().isEmpty)) {
        setState(
          () => _error =
              AppLocalizations.of(context)?.llmAccountUiPleaseEnterQODER ??
                  '请输入 QODER_OAUTH_CLIENT_ID 和 client secret。',
        );
        return;
      }
    }
    final authLimitation = connector.authTypeLimitations[_authType];
    if (authLimitation != null) {
      setState(
        () => _error =
            '$authLimitation\n${AppLocalizations.of(context)?.llmAccountUiPleaseSelect ?? '请选择受支持的认证方式后再保存此账号。'}',
      );
      return;
    }
    final id = widget.account?.id ?? const Uuid().v4();
    final previousModels =
        widget.account?.models ?? const <AiGatewayUpstreamModel>[];
    final azureDeploymentId = _azureDeployment.text.trim();
    final azureApiVersion = _azureApiVersion.text.trim();
    if (_isAzureConnector) {
      try {
        AzureOpenAiEndpoint.chatCompletionsUri(
          resourceUrl: _endpoint.text.trim(),
          deploymentId: azureDeploymentId,
          apiVersion: azureApiVersion,
        );
      } on FormatException {
        setState(
          () => _error = AppLocalizations.of(context)
                  ?.llmAccountUiPleaseEnterAValid ??
              '请输入有效的 Azure HTTPS resource host、deployment ID 和 API version。',
        );
        return;
      }
      // Azure deployments are the source model IDs; there is no public model
      // catalog to infer or substitute here.
      _models.text = azureDeploymentId;
    }
    final selectedModelPreset = _accountPresetForId(_providerPresetId);
    final previousPresetId = widget.account?.endpointConfig['providerPresetId'];
    final previousPreset = _accountPresetForId(
      previousPresetId is String ? previousPresetId : null,
    );
    final existingModelsByUpstream = <String, List<AiGatewayUpstreamModel>>{};
    for (final model in previousModels) {
      existingModelsByUpstream
          .putIfAbsent(model.upstreamModelId, () => <AiGatewayUpstreamModel>[])
          .add(model);
    }
    final modelLines = <List<String>>[];
    final subscription = subscriptionGateways.contains(_providerPresetId);
    if (!subscription) {
      final newWebsite = widget.account == null &&
          (const {'uc', 'venice-web'}.contains(_connectorType) ||
              (_authType == 'cookie' &&
                  const {zenMuxStudioBase, yuanbaoBase, vercelBase, t3Base}
                      .contains(_endpoint.text.trim())));
      final seen = <String>{};
      for (final line in _models.text.split('\n')) {
        final parts = line.split(',').map((part) => part.trim()).toList();
        if (parts.first.isEmpty) continue;
        if (newWebsite && !seen.add(parts.join(','))) continue;
        modelLines.add(parts);
      }
    }
    if ((const {'uc', 'venice-web'}.contains(_connectorType) ||
            _authType == 'cookie' &&
                const {vercelBase, t3Base}.contains(_endpoint.text.trim())) &&
        modelLines.isEmpty) {
      setState(() => _error =
          AppLocalizations.of(context)?.llmAccountUiUpstreamModels ??
              '上游模型与能力');
      return;
    }
    if (_connectorType == 'copilot-m365-web' && modelLines.isEmpty) {
      modelLines.add(['m365-web-chat']);
    }
    if (_authType == 'cookie' &&
        _endpoint.text.trim() == yuanbaoBase &&
        (modelLines.isEmpty ||
            modelLines.any((line) => !supportsYuanbao(line.first)))) {
      setState(() => _error = 'Yuanbao · ${yuanbaoModelIds.join(', ')}');
      return;
    }
    if (_connectorType == 'cloudflare-ai') {
      try {
        CloudflareWorkersAiConnector.buildChatCompletionsUri(
          _cloudflareAccountId.text,
        );
      } on ArgumentError {
        setState(
          () => _error = AppLocalizations.of(context)
                  ?.llmAccountUiPleaseEnterAValidCloudflare ??
              '请输入有效的 Cloudflare Account ID。',
        );
        return;
      }
      if (modelLines.any(
        (parts) => !kCloudflareWorkersAiModelIds.contains(parts.first),
      )) {
        setState(
          () => _error =
              AppLocalizations.of(context)?.llmAccountUiCloudflareWorkers ??
                  'Cloudflare Workers AI 仅提供已验证的固定模型目录。',
        );
        return;
      }
    }
    if (_connectorType == 'kimi-coding' &&
        modelLines.any(
          (parts) => !kPinnedKimiCodeModels.contains(parts.first),
        )) {
      setState(
        () => _error =
            AppLocalizations.of(context)?.llmAccountUiKimiCodeAccounts ??
                'Kimi Code 账号只能使用已验证的 Coding Plan 模型。',
      );
      return;
    }
    if (_authType == 'cookie' && endpoint == notionBase) {
      final session = notionSession(_credential.text.trim());
      if (session != null) {
        modelLines.clear();
        modelLines.add([session.route]);
      }
    }
    final existingByLine = <int, AiGatewayUpstreamModel>{};
    final usedModelIds = <String>{};
    for (var index = 0; index < modelLines.length; index++) {
      final exact = existingModelsByUpstream[modelLines[index].first]
          ?.where((model) => !usedModelIds.contains(model.id))
          .firstOrNull;
      if (exact == null) continue;
      existingByLine[index] = exact;
      usedModelIds.add(exact.id);
    }
    final parsedModels = <AiGatewayUpstreamModel>[];
    for (var index = 0; index < modelLines.length; index++) {
      final parts = modelLines[index];
      final upstreamId = parts.first;
      if (endpoint == notionBase && _authType == 'cookie') {
        parsedModels.add(AiGatewayUpstreamModel(
          id: existingByLine[index]?.id ?? const Uuid().v4(),
          upstreamModelId: upstreamId,
          displayName: 'Notion AI',
          capabilities: const {
            'chat': true,
            'streaming': true,
            'textOnly': true
          },
        ));
        continue;
      }
      if (_connectorType == 'claude-cli' ||
          googleCliModels.containsKey(_connectorType)) {
        parsedModels.add(AiGatewayUpstreamModel(
          id: existingByLine[index]?.id ?? const Uuid().v4(),
          upstreamModelId: upstreamId,
          displayName: upstreamId,
          capabilities: const {
            'chat': true,
            'streaming': true,
            'textOnly': true,
            'supportedApiProtocols': ['openai.chat_completions'],
          },
        ));
        continue;
      }
      var existing = existingByLine[index];
      final generatedPresetFallbackLine =
          _generatedPresetFallbackLines.contains(parts.join(','));
      final generatedPresetFallback = generatedPresetFallbackLine ||
          _generatedPresetFallbackModelIds.contains(upstreamId);
      final refreshPresetModel = selectedModelPreset != null &&
          (generatedPresetFallbackLine ||
              (_connectorType == 'openai-compatibility' &&
                  providerPresetIdentityChanged &&
                  selectedModelPreset.fallbackModels.any(
                    (model) =>
                        '${selectedModelPreset.modelIdPrefix}${model.id}' ==
                        upstreamId,
                  ))) &&
          selectedModelPreset.fallbackModels.any(
            (model) =>
                '${selectedModelPreset.modelIdPrefix}${model.id}' == upstreamId,
          );
      if (existing == null &&
          !providerPresetIdentityChanged &&
          index < previousModels.length &&
          !usedModelIds.contains(previousModels[index].id)) {
        existing = previousModels[index];
        usedModelIds.add(existing.id);
      }
      if (existing == null) {
        existing = _discoveredModels
            .where((model) => model.upstreamModelId == upstreamId)
            .firstOrNull;
        if (existing != null) usedModelIds.add(existing.id);
      }
      final refreshedPresetModel = refreshPresetModel
          ? _discoveredModels
              .where((model) => model.upstreamModelId == upstreamId)
              .firstOrNull
          : null;
      final capabilities = <String, dynamic>{
        if (refreshedPresetModel != null)
          ...refreshedPresetModel.capabilities
        else if (existing != null)
          for (final entry in existing.capabilities.entries)
            if (entry.value is! bool) entry.key: entry.value,
      };
      if (refreshedPresetModel != null && !generatedPresetFallbackLine) {
        for (final entry in refreshedPresetModel.capabilities.entries) {
          if (entry.value is bool &&
              !parts.skip(1).contains(entry.key) &&
              !parts.skip(1).contains('${entry.key}=false')) {
            capabilities.remove(entry.key);
          }
        }
      }
      if (_connectorType == 'openai-compatibility' &&
          selectedModelPreset?.protocolRoutes.isNotEmpty == true) {
        capabilities['supportedApiProtocols'] = _accountApiProtocolOptions;
      }
      if (_connectorType == 'vertex-partner') {
        final isClaude = upstreamId.toLowerCase().startsWith('claude-');
        capabilities
          ..['chat'] = true
          ..['streaming'] = true
          ..['supportedApiProtocols'] = [
            isClaude ? 'anthropic.messages' : 'openai.chat_completions',
          ];
      }
      if (_isAzureConnector) {
        capabilities
          ..['chat'] = true
          ..['streaming'] = true
          ..['supportedApiProtocols'] = _cloudProtocols(upstreamId);
      } else if (_hasCloudChoices(_connectorType)) {
        capabilities['supportedApiProtocols'] = _cloudProtocols(upstreamId);
      }
      String? apiProtocolOverride;
      for (final declaration
          in parts.skip(1).where((part) => part.isNotEmpty)) {
        final separator = declaration.indexOf('=');
        final capability = separator < 0
            ? declaration
            : declaration.substring(0, separator).trim();
        if (capability.isEmpty) continue;
        final value = separator < 0
            ? 'true'
            : declaration.substring(separator + 1).trim().toLowerCase();
        if (capability == 'apiProtocolOverride') {
          if (!{
            'command-code',
            'openai-compatibility',
            'vertex-partner',
          }.contains(_connectorType)) {
            continue;
          }
          final declaredProtocols = capabilities['supportedApiProtocols'];
          final supportedProtocols = _connectorType == 'openai-compatibility' &&
                  selectedModelPreset?.protocolRoutes.isNotEmpty == true
              ? _accountApiProtocolOptions
              : declaredProtocols;
          if (!kCustomHttpApiProtocols.contains(value) ||
              (supportedProtocols is Iterable &&
                  !supportedProtocols.whereType<String>().contains(value))) {
            setState(
              () => _error =
                  AppLocalizations.of(context)?.llmAccountUiPleaseRefresh ??
                      '请先刷新该模型目录，并选择其 supportedApiProtocols 中的协议。',
            );
            return;
          }
          apiProtocolOverride = value;
          continue;
        }
        if (value != 'true' && value != 'false') {
          setState(
            () => _error =
                AppLocalizations.of(context)?.llmAccountUiAbilityValues ??
                    '能力值只能是 true 或 false。',
          );
          return;
        }
        if (_connectorType == 'command-code') {
          final declared = existing?.capabilities[capability];
          if (declared is! bool || declared != (value == 'true')) {
            setState(
              () => _error =
                  AppLocalizations.of(context)?.llmAccountUiCommandCode ??
                      'Command Code 模型能力只能由上游目录声明。',
            );
            return;
          }
          capabilities[capability] = declared;
          continue;
        }
        capabilities[capability] = value == 'true';
      }
      var newModelId = '$id:model:$index';
      var suffix = index;
      while (existing == null &&
          (usedModelIds.contains(newModelId) ||
              previousModels.any((model) => model.id == newModelId))) {
        newModelId = '$id:model:${++suffix}';
      }
      if (existing == null) usedModelIds.add(newModelId);
      final modelConfig = Map<String, dynamic>.from(
        existing?.config ?? const {},
      );
      if (!generatedPresetFallback &&
          modelConfig['catalogSource'] == 'pinned-provider-preset') {
        modelConfig.remove('catalogSource');
      }
      if (refreshedPresetModel != null) {
        final retainedApiProtocolOverride = modelConfig['apiProtocolOverride'];
        final retainedOverrideSource = modelConfig['apiProtocolOverrideSource'];
        modelConfig.remove('catalogSource');
        modelConfig
          ..remove('apiProtocolOverride')
          ..remove('apiProtocolOverrideSource');
        modelConfig.addAll(refreshedPresetModel.config);
        if (!generatedPresetFallback) modelConfig.remove('catalogSource');
        if (apiProtocolOverride != null &&
            retainedApiProtocolOverride != null &&
            retainedOverrideSource != 'provider-preset-default') {
          modelConfig
            ..['apiProtocolOverride'] = retainedApiProtocolOverride
            ..remove('apiProtocolOverrideSource');
        }
      } else if (providerPresetIdentityChanged &&
          modelConfig['apiProtocolOverrideSource'] ==
              'provider-preset-default') {
        modelConfig
          ..remove('apiProtocolOverride')
          ..remove('apiProtocolOverrideSource');
      }
      if (_hasCloudChoices(_connectorType) &&
          modelConfig.containsKey('apiProtocolOverride') &&
          !_cloudProtocols(upstreamId)
              .contains(modelConfig['apiProtocolOverride'])) {
        modelConfig
          ..remove('apiProtocolOverride')
          ..remove('apiProtocolOverrideSource');
      }
      if (_isAzureConnector) {
        modelConfig['catalogSource'] = 'configured-azure-deployment';
      }
      if (_connectorType == 'vertex-partner' &&
          upstreamId.toLowerCase().startsWith('claude-')) {
        modelConfig
          ..['apiProtocolOverride'] = 'anthropic.messages'
          ..['apiProtocolOverrideSource'] = 'provider-preset-default';
      }
      if ({'command-code', 'openai-compatibility'}.contains(_connectorType)) {
        modelConfig.remove('apiProtocolOverride');
        final inheritedOverrideWasRemoved =
            _removedInheritedPresetProtocolOverrides.contains(upstreamId);
        final selectedPresetDefaultOverride = inheritedOverrideWasRemoved
            ? null
            : refreshedPresetModel?.config['apiProtocolOverride'] ??
                (generatedPresetFallback
                    ? selectedModelPreset?.fallbackModels
                        .where(
                          (model) =>
                              '${selectedModelPreset.modelIdPrefix}${model.id}' ==
                              upstreamId,
                        )
                        .firstOrNull
                        ?.apiProtocolOverride
                    : null) ??
                _inheritedPresetProtocolOverrides[upstreamId];
        final existingOverride = existing?.config['apiProtocolOverride'];
        final existingOverrideSource =
            existing?.config['apiProtocolOverrideSource'];
        final retainedExplicitOverride = existingOverride is String &&
            apiProtocolOverride == existingOverride &&
            existingOverrideSource != 'provider-preset-default';
        final retainedGeneratedDefaultOverride =
            _inheritedPresetProtocolOverrides[upstreamId] ==
                    apiProtocolOverride &&
                apiProtocolOverride != null &&
                !inheritedOverrideWasRemoved;
        final effectiveOverride = apiProtocolOverride ??
            (retainedExplicitOverride
                ? existingOverride
                : selectedPresetDefaultOverride is String
                    ? selectedPresetDefaultOverride
                    : null);
        if (effectiveOverride != null) {
          modelConfig['apiProtocolOverride'] = effectiveOverride;
          if (apiProtocolOverride == null &&
              !retainedExplicitOverride &&
              selectedPresetDefaultOverride is String) {
            modelConfig['apiProtocolOverrideSource'] =
                'provider-preset-default';
          } else if (retainedGeneratedDefaultOverride) {
            modelConfig['apiProtocolOverrideSource'] =
                'provider-preset-default';
          } else {
            modelConfig.remove('apiProtocolOverrideSource');
          }
        }
        if (inheritedOverrideWasRemoved) {
          modelConfig..remove('catalogSource');
          if (apiProtocolOverride == null) {
            if (selectedModelPreset != null) {
              modelConfig['apiProtocolOverrideSource'] =
                  'provider-preset-inherit';
            } else {
              modelConfig.remove('apiProtocolOverrideSource');
            }
          } else {
            modelConfig.remove('apiProtocolOverrideSource');
          }
        }
      } else if ({
        'command-code',
        'openai-compatibility',
      }.contains(widget.account?.connectorType)) {
        modelConfig.remove('apiProtocolOverride');
      }
      if (const {'uc', 'venice-web', 'copilot-m365-web'}
              .contains(_connectorType) ||
          _authType == 'cookie' &&
              const {
                zenMuxStudioBase,
                yuanbaoBase,
                museBase,
                geminiWebBase,
                claudeWebBase,
                arenaBase,
                notrackBase,
                blackboxBase,
                hyperAgentBase,
                poeWebBase,
                dolaBase,
                grokBase,
                perplexityBase,
                vercelBase,
                t3Base
              }.contains(endpoint)) {
        capabilities['chat'] ??= true;
        capabilities['streaming'] ??= true;
      }
      parsedModels.add(
        AiGatewayUpstreamModel(
          id: existing?.id ?? newModelId,
          upstreamModelId: upstreamId,
          displayName: existing?.displayName ?? upstreamId,
          capabilities: capabilities,
          config: modelConfig,
        ),
      );
    }
    final endpointConfig = Map<String, dynamic>.from(
      widget.account?.connectorType == _connectorType
          ? widget.account!.endpointConfig
          : const <String, dynamic>{},
    );
    if (_connectorType == 'cloudflare-ai') {
      endpointConfig
        ..['cloudflareAccountId'] = _cloudflareAccountId.text.trim()
        ..remove('baseUrl')
        ..remove('host')
        ..remove('apiBase');
    } else {
      endpointConfig.remove('cloudflareAccountId');
    }
    if (_isAzureConnector) {
      endpointConfig
        ..['azureDeploymentId'] = azureDeploymentId
        ..['apiVersion'] = azureApiVersion;
    } else if (_connectorType == 'auggie') {
      endpointConfig
        ..remove('baseUrl')
        ..remove('host')
        ..remove('apiBase')
        ..remove('apiProtocol');
    } else if (googleCliModels.containsKey(_connectorType) ||
        _connectorType == 'zcode-cli' ||
        _connectorType == 'claude-cli') {
      endpointConfig.clear();
    } else if (widget.account?.connectorType == 'azure-ai' ||
        widget.account?.connectorType == 'azure-openai') {
      endpointConfig
        ..remove('azureDeploymentId')
        ..remove('apiVersion')
        ..remove('apiProtocol');
    }
    if (_connectorType == 'ghe-copilot') {
      final gheUri = Uri.tryParse(endpoint);
      if (_authType == 'oauth' &&
          (gheUri == null ||
              gheUri.scheme != 'https' ||
              gheUri.host.isEmpty ||
              gheUri.userInfo.isNotEmpty ||
              gheUri.hasQuery ||
              gheUri.hasFragment)) {
        setState(
          () => _error = AppLocalizations.of(context)
                  ?.llmAccountUiPleaseEnterAValidGitHub ??
              '请输入有效的 GitHub Enterprise HTTPS 实例地址。',
        );
        return;
      }
      endpointConfig['gheUrl'] = endpoint;
      endpointConfig.remove('baseUrl');
      if (_oauthClientId.text.trim().isEmpty) {
        endpointConfig.remove('copilotClientId');
      } else {
        endpointConfig['copilotClientId'] = _oauthClientId.text.trim();
      }
    } else if (widget.account?.connectorType == 'ghe-copilot') {
      endpointConfig.remove('gheUrl');
      endpointConfig.remove('copilotClientId');
    }
    if (_connectorType == 'devin-cli-agentic') {
      final executablePath = _devinCliExecutable.text.trim();
      final previousExecutablePath =
          widget.account?.endpointConfig[DevinCliAcpLaunch.executablePathKey];
      final previousExecutableSha256 =
          widget.account?.endpointConfig[DevinCliAcpLaunch.executableSha256Key];
      if (executablePath.isEmpty) {
        setState(
          () => _error = AppLocalizations.of(context)?.llmAccountUiPleaseFill ??
              '请填写官方 Devin CLI 可执行文件的完整路径。',
        );
        return;
      }
      if (widget.account == null ||
          executablePath != previousExecutablePath ||
          previousExecutableSha256 is! String ||
          previousExecutableSha256.isEmpty ||
          _trustDevinCliExecutable) {
        if (!_trustDevinCliExecutable) {
          setState(
            () => _error =
                AppLocalizations.of(context)?.llmAccountUiPleaseConfirm ??
                    '请确认此可执行文件来自 Devin 官方安装渠道。',
          );
          return;
        }
        try {
          final approval = await DevinCliAcpLaunch.approveExecutablePath(
            executablePath,
          );
          endpointConfig[DevinCliAcpLaunch.executablePathKey] = approval.path;
          endpointConfig[DevinCliAcpLaunch.executableSha256Key] =
              approval.sha256;
        } on FileSystemException {
          setState(
            () => _error =
                AppLocalizations.of(context)?.llmAccountUiTheSelected ??
                    '所选 CLI 路径无效或不可执行。',
          );
          return;
        }
      } else {
        endpointConfig[DevinCliAcpLaunch.executablePathKey] =
            previousExecutablePath;
        endpointConfig[DevinCliAcpLaunch.executableSha256Key] =
            previousExecutableSha256;
      }
    } else {
      endpointConfig.remove(DevinCliAcpLaunch.executablePathKey);
      endpointConfig.remove(DevinCliAcpLaunch.executableSha256Key);
    }
    if (isGoogleGenerativeLanguageAccount &&
        _authType == 'oauth' &&
        _oauthClientId.text.trim().isNotEmpty) {
      endpointConfig['clientId'] = _oauthClientId.text.trim();
    }
    if (_connectorType == 'gitlab-duo' &&
        _authType == 'oauth' &&
        _oauthClientId.text.trim().isNotEmpty) {
      endpointConfig['clientId'] = _oauthClientId.text.trim();
    }
    if (isGoogleGenerativeLanguageAccount &&
        _authType == 'oauth' &&
        _googleCloudProjectId.text.trim().isNotEmpty) {
      endpointConfig['googleCloudProjectId'] =
          _googleCloudProjectId.text.trim();
    }
    if (_connectorType == 'qoder' && _authType == 'oauth') {
      endpointConfig['qoderLoginUrl'] = _qoderAuthorizeUrl.text.trim();
      endpointConfig['qoderExchangeUrl'] = _qoderTokenUrl.text.trim();
      endpointConfig['qoderUserInfoUrl'] = _qoderUserInfoUrl.text.trim();
      endpointConfig['qoderClientId'] = _oauthClientId.text.trim();
      endpointConfig.remove('baseUrl');
      endpointConfig.remove('host');
      endpointConfig.remove('apiBase');
    } else if (widget.account?.connectorType == 'qoder') {
      endpointConfig.remove('qoderLoginUrl');
      endpointConfig.remove('qoderExchangeUrl');
      endpointConfig.remove('qoderUserInfoUrl');
      endpointConfig.remove('qoderClientId');
    }
    final previousEndpoint = widget.account?.endpointConfig[
            _connectorType == 'ghe-copilot' ? 'gheUrl' : 'baseUrl'] ??
        widget.account?.endpointConfig['host'] ??
        widget.account?.endpointConfig['apiBase'];
    if (endpointConfig['legacyOcrFullEndpoint'] == true &&
        endpoint !=
            (previousEndpoint is String ? previousEndpoint.trim() : '')) {
      endpointConfig.remove('legacyOcrFullEndpoint');
    }
    if (_connectorType == 'ghe-copilot') {
      endpointConfig['gheUrl'] = endpoint;
      endpointConfig.remove('baseUrl');
      endpointConfig.remove('host');
      endpointConfig.remove('apiBase');
    } else if (_connectorType == 'trae' ||
        _connectorType == 'uncloseai' ||
        _connectorType == 'cloudflare-ai' ||
        _connectorType == 'codex-app-server') {
      endpointConfig.remove('baseUrl');
      endpointConfig.remove('host');
      endpointConfig.remove('apiBase');
      if (_connectorType == 'codex-app-server') {
        endpointConfig.remove('websocketUrl');
      }
    } else if (endpoint.isEmpty) {
      endpointConfig.remove('baseUrl');
      endpointConfig.remove('host');
      endpointConfig.remove('apiBase');
    } else {
      endpointConfig['baseUrl'] = endpoint;
      if (openRouter && _isOpenRouterEndpoint(endpoint)) {
        endpointConfig
          ..['baseUrl'] = _openRouterBase
          ..remove('host')
          ..remove('apiBase')
          ..remove('modelsUrl')
          ..remove('legacyOcrFullEndpoint');
      }
    }
    if (_connectorType == 'command-code' ||
        _connectorType == 'cline' ||
        _connectorType == 'clinepass') {
      endpointConfig.remove('baseUrl');
      endpointConfig.remove('host');
      endpointConfig.remove('apiBase');
      if (_connectorType == 'command-code') {
        endpointConfig['apiProtocol'] = _effectiveAccountProtocol;
      }
    } else if (_connectorType == 'openai-compatibility' ||
        _hasApiProtocolSelection) {
      endpointConfig['apiProtocol'] = _effectiveAccountProtocol;
    } else if (_hasCloudChoices(_connectorType) &&
        _accountApiProtocolOptions.length == 1 &&
        endpointConfig.containsKey('apiProtocol')) {
      endpointConfig['apiProtocol'] = _accountApiProtocolOptions.single;
    } else if (_connectorType == 'codex-app-server') {
      endpointConfig['apiProtocol'] = 'openai.responses';
    } else if (widget.account?.connectorType == 'command-code') {
      endpointConfig.remove('apiProtocol');
    }
    if (compatibleHostChanged && widget.account != null) {
      endpointConfig.remove('headers');
      endpointConfig.remove('modelsUrl');
    }
    if (_authType == 'cookie') {
      endpointConfig.removeWhere((key, _) =>
          !const {'baseUrl', 'apiProtocol', 'modelsUrl'}.contains(key));
    }
    final selectedPreset = _connectorType == 'openai-compatibility'
        ? _accountPresetForId(_providerPresetId)
        : null;
    if (selectedPreset != null) {
      final appliedPresetConfig = selectedPreset.applyToEndpointConfig(
        endpointConfig,
      );
      endpointConfig
        ..clear()
        ..addAll(appliedPresetConfig);
      if (featuredAccountPreset(endpointConfig) != null &&
          endpoint.isNotEmpty) {
        endpointConfig['baseUrl'] = openRouter ? _openRouterBase : endpoint;
        if (!selectedPreset.matchesProtocolEndpoint(endpoint) &&
            endpointConfig['modelsUrl'] == selectedPreset.modelsUrl) {
          endpointConfig.remove('modelsUrl');
        }
      }
    } else {
      final customEndpointConfig = LlmProviderPreset.clearFromEndpointConfig(
        endpointConfig,
      );
      endpointConfig
        ..clear()
        ..addAll(customEndpointConfig);
      if (endpointConfig['modelsUrl'] == previousPreset?.modelsUrl &&
          previousPreset?.modelsUrl != null) {
        endpointConfig.remove('modelsUrl');
      }
    }
    if (_connectorType == 'bedrock') {
      endpointConfig['region'] = _region.text.trim();
      endpointConfig.remove('location');
    } else if ({'vertex', 'vertex-partner'}.contains(_connectorType)) {
      endpointConfig['location'] = _region.text.trim();
      endpointConfig.remove('region');
    } else if (_connectorType == 'qwen-cloud') {
      endpointConfig['region'] = _region.text.trim();
      endpointConfig.remove('location');
    } else {
      endpointConfig.remove('region');
      endpointConfig.remove('location');
    }
    if ({'vertex', 'vertex-partner'}.contains(_connectorType) &&
        _projectId.text.trim().isNotEmpty) {
      endpointConfig['projectId'] = _projectId.text.trim();
      if (_autoImportedProjectId == _projectId.text.trim()) {
        endpointConfig['projectIdAutoImported'] = true;
      } else {
        endpointConfig.remove('projectIdAutoImported');
      }
    } else {
      endpointConfig.remove('projectId');
      endpointConfig.remove('projectIdAutoImported');
    }
    final draftConnector = _connectorType;
    final draftAuth = _authType;
    final draftStatus = _status;
    final expiry = _siteExpiry;
    final cookieDeadlines = draftAuth == 'cookie' &&
            expiry != null &&
            expiry.generation == _credentialInputGeneration &&
            expiry.base == endpointConfig['baseUrl']
        ? expiry.deadlines
        : const <String, int>{};
    final draftModels = subscription ? _discoveredModels : parsedModels;
    final draftAccount = widget.account;
    final hadCredential = widget.hasCredential;
    final reusedCredential = _reusedCredential;
    var allowDifferentOrigin = false;
    var secret = _authType == 'none' ||
            _authType == 'relay' ||
            _authType == 'aws_credential_chain'
        ? ''
        : _credential.text.trim();
    final useBuilderLogin = !kIsWeb &&
        _connectorType == 'amazon-q' &&
        _authType == 'oauth' &&
        (reconnectOAuth ||
            (widget.account == null && (!_details || secret.isEmpty)));
    if (useBuilderLogin) {
      secret = '';
      if (widget.account == null && !_details && _kiroMethod != 'builder') {
        endpointConfig['kiroSocialProvider'] = _kiroMethod;
        endpointConfig.remove('idcStartUrl');
        endpointConfig.remove('idcRegion');
      } else if (_details && _idcStart.text.trim().isNotEmpty) {
        endpointConfig.remove('kiroSocialProvider');
        endpointConfig['idcStartUrl'] = _idcStart.text.trim();
        endpointConfig['idcRegion'] = _idcRegion.text.trim();
      } else if (_details || widget.account == null) {
        endpointConfig.remove('idcStartUrl');
        endpointConfig.remove('idcRegion');
      }
    }
    if (_connectorType == 'amazon-q' && _authType == 'oauth') {
      final region = _region.text.trim().toLowerCase();
      final retainingExistingCredential = secret.isEmpty &&
          widget.hasCredential &&
          !credentialIdentityChanged &&
          widget.account?.connectorType == 'amazon-q' &&
          widget.account?.authType == 'oauth';
      if (!useBuilderLogin && !retainingExistingCredential) {
        try {
          secret = jsonEncode(AmazonQConnector.parseCredentialImport(secret));
        } catch (_) {
          setState(
            () => _credentialInputError = AppLocalizations.of(context)
                    ?.llmAccountUiPleaseEnterTheAmazon ??
                '请输入包含 AWS Builder ID refresh token 的 Amazon Q 凭据 JSON。',
          );
          return;
        }
      }
      if (!const {'us-east-1', 'eu-central-1'}.contains(region)) {
        setState(
          () => _amazonQRegionError = _amazonQRegionErrorMessage(),
        );
        return;
      }
      setState(() => _amazonQRegionError = null);
      if (!useBuilderLogin && !retainingExistingCredential && secret.isEmpty) {
        setState(
          () => _credentialInputError = AppLocalizations.of(context)
                  ?.llmAccountUiPleaseEnterAValidAmazon ??
              '请输入有效的 Amazon Q OAuth 凭据 JSON 和受支持区域。',
        );
        return;
      }
      endpointConfig['region'] = region;
    }
    final requiresOAuthAuthorization = useBuilderLogin ||
        _authType == 'oauth' &&
            _connectorType != 'amazon-q' &&
            (widget.account == null ||
                reconnectOAuth ||
                credentialIdentityChanged);
    final oauthConfiguration = <String, String>{
      if (_oauthClientId.text.trim().isNotEmpty)
        'clientId': _oauthClientId.text.trim(),
      if (_oauthClientSecret.text.trim().isNotEmpty)
        'clientSecret': _oauthClientSecret.text.trim(),
      if (_connectorType == 'qoder') ...{
        'authorizeUrl': _qoderAuthorizeUrl.text.trim(),
        'tokenUrl': _qoderTokenUrl.text.trim(),
        'userInfoUrl': _qoderUserInfoUrl.text.trim(),
      },
      if (_connectorType == 'gitlab-duo' && _authType == 'oauth') ...{
        'clientId': _oauthClientId.text.trim(),
        if (_oauthClientSecret.text.trim().isNotEmpty)
          'clientSecret': _oauthClientSecret.text.trim(),
      },
    };
    if (_connectorType == 'aistudio' && _authType == 'relay') {
      setState(
        () => _error =
            AppLocalizations.of(context)?.llmAccountUiLegacyAIStudio ??
                '旧版 AI Studio 网页会话连接已停用，请改用 API Key 或受支持的 OAuth。',
      );
      return;
    }
    if (requiresOAuthAuthorization &&
        isGoogleGenerativeLanguageAccount &&
        (!RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$')
                .hasMatch(_googleCloudProjectId.text.trim()) ||
            oauthConfiguration['clientId'] == null ||
            ((widget.account == null ||
                    !wasGoogleGenerativeLanguageAccount ||
                    widget.account!.authType != 'oauth' ||
                    !widget.hasCredential ||
                    geminiOAuthClientChanged) &&
                oauthConfiguration['clientSecret'] == null))) {
      setState(
        () => _error =
            AppLocalizations.of(context)?.llmAccountUiPleaseProvide ??
                '请提供 Google OAuth Desktop client ID 和对应的 client secret。',
      );
      return;
    }
    if (poe) {
      if (!_canSignInToPoe ||
          endpointConfig['baseUrl'] != _poeEndpoint ||
          endpointConfig['modelsUrl'] != null) {
        throw StateError('Invalid Poe endpoint');
      }
      final grant = await _signInToPoe();
      if (grant == null || !mounted) return;
      secret = grant.key;
      if (grant.expiresAt == null) {
        endpointConfig.remove('poeExpiresAt');
      } else {
        endpointConfig['poeExpiresAt'] = grant.expiresAt!.toIso8601String();
      }
    } else if (secret.isNotEmpty || _providerPresetId != 'poe') {
      endpointConfig.remove('poeExpiresAt');
    }
    if (openRouter) {
      if (_connectorType != 'openai-compatibility' ||
          _authType != 'api_key' ||
          endpointConfig['baseUrl'] != _openRouterBase ||
          endpointConfig['modelsUrl'] != null) {
        throw StateError('Invalid OpenRouter endpoint');
      }
      if (!mounted) return;
      final browser = await _loginBrowser(context, 'openrouter');
      if (!mounted || browser == null) return;
      final key = await OpenRouterAuth.authorize((url, callback) async {
        if (!mounted) return null;
        return showDialog<Uri>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _ExternalOAuthGuideDialog(
            connectorType: 'OpenRouter',
            authorizationUri: url,
            callback: callback,
            browser: browser,
          ),
        );
      });
      if (key == null || !mounted) return;
      secret = key;
    }
    if (_authType == 'cookie' &&
        (secret.isNotEmpty ||
            !widget.hasCredential ||
            credentialIdentityChanged) &&
        (!LlmConnectorRegistry.acceptsCookieValue(secret) ||
            (_endpoint.text.trim() == t3Base && !hasT3SessionCookie(secret)) ||
            (_endpoint.text.trim() == innerAiBase &&
                innerAiToken(secret) == null) ||
            (_endpoint.text.trim() == zenMuxStudioBase &&
                !secret
                    .split(';')
                    .any((s) => s.trim().startsWith('ctoken='))))) {
      setState(() => _credentialInputError =
          AppLocalizations.of(context)?.llmAccountGuideCookieInvalid ??
              '请输入有效的 Cookie 值。');
      _focusInvalidField(_credentialFocus);
      return;
    }
    if (_authType != 'none' &&
        _authType != 'relay' &&
        _authType != 'cli_session' &&
        _authType != 'aws_credential_chain' &&
        _authType != 'oauth' &&
        secret.isEmpty &&
        reusedCredential == null &&
        (!widget.hasCredential || credentialIdentityChanged)) {
      if (widget.account == null && _authType == 'api_key') {
        setState(() => _credentialInputError =
            AppLocalizations.of(context)?.providerApiKeyInputHint ??
                '输入 API 密钥');
        _focusInvalidField(_credentialFocus);
        return;
      }
      setState(
        () => _error = AppLocalizations.of(context)
                ?.llmAccountUiPleaseEnterYourCredentials ??
            '请输入凭据。',
      );
      return;
    }
    if (testConnection || reusedCredential != null) {
      final destination = _apiKeyDestinationOrigin;
      if (destination == null) {
        setState(() => _endpointInvalid = true);
        _focusInvalidField(_endpointFocus);
        return;
      }
      final needsExplicitConfirmation = testConnection
          ? !_isTrustedApiKeyDestination(destination) ||
              (reusedCredential != null &&
                  reusedCredential.origin != destination)
          : reusedCredential != null && reusedCredential.origin != destination;
      if (needsExplicitConfirmation) {
        if (!mounted) return;
        final l10n = AppLocalizations.of(context);
        allowDifferentOrigin = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(
                  testConnection
                      ? l10n?.providerConnectivityTest ?? 'Connectivity test'
                      : l10n?.providerSurfacesReuseAccount ??
                          'Reuse an existing account',
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (testConnection)
                      Text(l10n?.providerTestSafetyNote ??
                          'This test sends a real request to the selected service.'),
                    Text(l10n?.providerSurfacesServiceUrl ?? 'Service URL'),
                    SelectableText(destination),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(l10n?.cancel ?? 'Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(
                      l10n?.browserContinue ?? 'Continue',
                    ),
                  ),
                ],
              ),
            ) ??
            false;
        if (!allowDifferentOrigin || !mounted) return;
      }
    }
    if (_usesJsonCredential && secret.isNotEmpty) {
      try {
        _validateJsonCredential(secret);
      } on FormatException {
        setState(
          () => _credentialInputError =
              AppLocalizations.of(context)?.llmAccountGuideInvalidJson ??
                  'Enter valid credential JSON for this authentication method.',
        );
        return;
      }
    }
    if (!mounted) return;
    final account = AiGatewayAccount(
      id: id,
      connectorType: draftConnector,
      authType: draftAuth,
      displayName: accountName,
      status: endpointConfig['providerPresetId'] == 'poe' &&
              secret.isNotEmpty &&
              draftStatus == AiGatewayAccountStatus.needsAttention
          ? AiGatewayAccountStatus.ready
          : draftStatus,
      hasCredential: hadCredential,
      endpointConfig: endpointConfig,
      models: draftModels,
      policy: draftAccount?.policy,
      usageByWindow: draftAccount?.usageByWindow,
      remainingQuota: draftAccount?.remainingQuota ??
          const AiGatewayMetricObservation.unknown(),
      quotaSignals: draftAccount?.quotaSignals ?? const {},
    );
    if (testConnection) {
      final l10n = AppLocalizations.of(context);
      final tester = _apiKeyConnectionTester;
      if (tester == null || !tester.supportsApiKeyDraftConnection(account)) {
        if (!mounted) return;
        setState(() {
          _testPassed = false;
          _testFeedback = l10n?.connectivityTestUnsupportedMethod ??
              'Unsupported test method';
        });
        return;
      }
      final testAccount = AiGatewayAccount(
        id: account.id,
        connectorType: account.connectorType,
        authType: account.authType,
        displayName: account.displayName,
        status: account.status,
        hasCredential: true,
        credentialRef: reusedCredential?.reference ??
            (credentialIdentityChanged ? null : draftAccount?.credentialRef),
        endpointConfig: account.endpointConfig,
        models: account.models,
        policy: account.policy,
      );
      if (mounted) setState(() => _testingConnection = true);
      try {
        await tester.testApiKeyDraftConnection(
          testAccount,
          apiKey: secret.isEmpty ? null : secret,
        );
        if (!mounted) return;
        setState(() {
          _testPassed = true;
          _testFeedback = l10n?.connectivityTestHttpSuccess ??
              'HTTP tool request succeeded';
          _error = null;
        });
      } on AiGatewayExecutionException catch (error) {
        if (!mounted) return;
        final unsupported = error.code == 'unsupported_capability';
        setState(() {
          _testPassed = false;
          _testFeedback = unsupported
              ? l10n?.connectivityTestUnsupportedMethod ??
                  'Unsupported test method'
              : l10n?.connectivityTestFailedSummary ??
                  'Test could not be completed';
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _testPassed = false;
          _testFeedback = l10n?.connectivityTestFailedSummary ??
              'Test could not be completed';
        });
      }
      return;
    }
    final result = _AccountEditResult(
      account,
      secret,
      reusedCredential: reusedCredential,
      allowDifferentOrigin: allowDifferentOrigin,
      cookieDeadlines: cookieDeadlines,
      oauthConfiguration: oauthConfiguration,
      requiresOAuthAuthorization: requiresOAuthAuthorization,
      requiresCliLogin: account.connectorType == 'devin-cli-agentic' &&
          (widget.account?.connectorType != 'devin-cli-agentic' ||
              _reconnectCli),
      traeCallbackIssued: _connectorType == 'trae' &&
          _authType == 'session_token' &&
          _validatedTraeCallbackCredential != null &&
          secret == _validatedTraeCallbackCredential,
    );
    final AiGatewayAccount? saved;
    try {
      saved = await widget.onSave(result);
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() => _error =
          requiresOAuthAuthorization && _connectorType == 'cursor'
              ? l10n?.llmProviderAuthorizationFailed('Cursor') ??
                  'Cursor authorization failed. Please start sign-in again.'
              : l10n?.llmAccountUiAccountSaving ?? '账号保存失败。请检查账号信息和安全存储状态。');
      return;
    }
    if (!mounted || saved == null) return;
    final route = ModalRoute.of(context)!;
    if (route.isCurrent) {
      Navigator.pop(context, saved);
    } else if (route.isActive) {
      Navigator.of(context).removeRoute(route, saved);
    }
  }
}

class _ModelGroupEditorDialog extends StatefulWidget {
  final AiGatewayModelGroup group;
  final List<AiGatewayAccount> accounts;
  final AiGatewayProviderCatalog providerCatalog;

  const _ModelGroupEditorDialog({
    required this.group,
    required this.accounts,
    required this.providerCatalog,
  });

  @override
  State<_ModelGroupEditorDialog> createState() =>
      _ModelGroupEditorDialogState();
}

class _ModelGroupEditorDialogState extends State<_ModelGroupEditorDialog> {
  late final TextEditingController _name;
  late List<AiGatewayModelGroupMember> _members;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.group.displayName);
    _members = List.of(widget.group.members);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMixedProtocols = _hasMixedProtocols;
    final hasDuplicateMappings = _hasDuplicateMappings;
    return AlertDialog(
      title: Text(
        AppLocalizations.of(context)?.llmModelGroupSettings ?? '模型组设置',
      ),
      content: SizedBox(
        width: _boundedDialogWidth(context, 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context)
                          ?.llmAccountUiModelGroupName ??
                      '模型组名称',
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                widget.group.id,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context)?.llmAccountUiAccountAnd ??
                          '账号与上游模型',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _addMember,
                    icon: const Icon(Icons.add),
                    label: Text(
                      AppLocalizations.of(context)?.llmAddMember ?? '添加成员',
                    ),
                  ),
                ],
              ),
              if (_members.isEmpty)
                Text(
                  AppLocalizations.of(context)?.llmAccountUiTheModelGroup ??
                      '模型组当前没有成员。',
                ),
              for (var index = 0; index < _members.length; index++)
                _memberEditor(index),
              const SizedBox(height: 8),
              Text(
                AppLocalizations.of(context)?.llmAccountUiLocalReferences ??
                    '本地引用用于兼容已有会话模型 ID；账号成员只会在这个稳定组内参与选择。',
              ),
              if (hasMixedProtocols) ...[
                const SizedBox(height: 8),
                Text(
                  AppLocalizations.of(context)?.llmAccountUiGroupMembers ??
                      '同一模型引用下的组成员必须使用相同聊天协议。',
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(AppLocalizations.of(context)?.llmCancel ?? '取消'),
        ),
        FilledButton(
          onPressed: hasMixedProtocols || hasDuplicateMappings
              ? null
              : () {
                  final name = _name.text.trim();
                  if (name.isEmpty) return;
                  Navigator.pop(
                    context,
                    AiGatewayModelGroup(
                      id: widget.group.id,
                      displayName: name,
                      members: _members,
                      policy: widget.group.policy,
                      legacyModelId: widget.group.legacyModelId,
                      legacyProviderName: widget.group.legacyProviderName,
                    ),
                  );
                },
          child: Text(AppLocalizations.of(context)?.llmSave ?? '保存'),
        ),
      ],
    );
  }

  bool get _hasDuplicateMappings {
    final seen = <String>{};
    for (final member in _members) {
      final key =
          '${member.accountId}\u0000${member.localModelId ?? widget.group.id}';
      if (!seen.add(key)) return true;
    }
    return false;
  }

  bool get _hasMixedProtocols {
    final endpointByLocalModel = <String, String>{};
    for (final member in _members) {
      final account = widget.accounts
          .where((item) => item.id == member.accountId)
          .firstOrNull;
      if (account == null) continue;
      final endpoint = widget.providerCatalog
          .findProvider(account.connectorType)
          ?.chatProtocolId;
      if (endpoint == null) continue;
      final localModelId = member.localModelId ?? widget.group.id;
      final existing = endpointByLocalModel[localModelId];
      if (existing != null && existing != endpoint) return true;
      endpointByLocalModel[localModelId] = endpoint;
    }
    return false;
  }

  Widget _memberEditor(int index) {
    final member = _members[index];
    final preservesLegacyIdentity = _preservesStableGroupIdentity(
      widget.group,
      members: _members,
      index: index,
    );
    final account = widget.accounts
        .where((item) => item.id == member.accountId)
        .firstOrNull;
    final localId = member.localModelId ?? widget.group.id;
    final duplicateAlias = _members
            .where(
              (item) =>
                  item.accountId == member.accountId &&
                  (item.localModelId ?? widget.group.id) == localId,
            )
            .length >
        1;
    final accountName = account?.displayName ??
        AppLocalizations.of(context)?.llmRouteDecisionAccountMissing ??
        '账号已删除';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('$accountName · ${member.upstreamModelId}'),
                ),
                IconButton(
                  tooltip: preservesLegacyIdentity
                      ? AppLocalizations.of(context)?.llmAccountUiOldSession ??
                          '旧会话引用所需成员'
                      : AppLocalizations.of(context)
                              ?.llmAccountUiRemoveMember ??
                          '移除成员',
                  onPressed: preservesLegacyIdentity
                      ? null
                      : () => setState(() => _members.removeAt(index)),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
              ],
            ),
            TextFormField(
              key: ValueKey('local_alias_${member.accountId}_$index'),
              initialValue: member.localModelId ?? widget.group.id,
              decoration: InputDecoration(
                labelText:
                    AppLocalizations.of(context)?.llmAccountUiLocalModel ??
                        '本地模型引用 ID',
                errorText: duplicateAlias
                    ? AppLocalizations.of(context)
                            ?.llmAccountUiDuplicateAlias ??
                        'This account already uses that local model reference in this group.'
                    : null,
              ),
              enabled: !preservesLegacyIdentity,
              onChanged: (value) {
                setState(() {
                  final current = _members[index];
                  _members[index] = AiGatewayModelGroupMember(
                    accountId: current.accountId,
                    upstreamModelId: current.upstreamModelId,
                    localModelId: value.trim(),
                    priorityTier: current.priorityTier,
                  );
                });
              },
            ),
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: member.priorityTier,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context)?.llmPriorityTierLabel ??
                    '优先级层级',
              ),
              items: [
                for (var tier = 0; tier < 5; tier++)
                  DropdownMenuItem(
                    value: tier,
                    child: Text(
                      AppLocalizations.of(context)
                              ?.llmPriorityTierValue(tier) ??
                          '层级 $tier',
                    ),
                  ),
              ],
              onChanged: (tier) {
                if (tier == null) return;
                setState(() {
                  final current = _members[index];
                  _members[index] = AiGatewayModelGroupMember(
                    accountId: current.accountId,
                    upstreamModelId: current.upstreamModelId,
                    localModelId: current.localModelId,
                    priorityTier: tier,
                  );
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addMember() async {
    final member = await showDialog<AiGatewayModelGroupMember>(
      context: context,
      builder: (_) => _AddModelGroupMemberDialog(
        accounts: widget.accounts,
        defaultLocalModelId: _members.firstOrNull?.localModelId ??
            widget.group.members.firstOrNull?.localModelId ??
            stableLlmModelGroupLocalModelId(widget.group.id) ??
            widget.group.id,
      ),
    );
    if (member == null || !mounted) return;
    setState(() => _members.add(member));
  }
}

bool _preservesStableGroupIdentity(
  AiGatewayModelGroup group, {
  required List<AiGatewayModelGroupMember> members,
  required int index,
}) {
  final exactAnchor = members.indexWhere((member) {
    final localModelId = member.localModelId;
    return localModelId != null &&
        group.id == stableLlmModelGroupId(member.accountId, localModelId);
  });
  if (exactAnchor >= 0) return index == exactAnchor;

  final legacyLocalModelId = stableLlmModelGroupLocalModelId(group.id);
  if (group.legacyModelId == null || legacyLocalModelId == null) return false;
  final legacyAnchor = members.indexWhere(
    (member) => member.localModelId == legacyLocalModelId,
  );
  return index == legacyAnchor;
}

bool _preservesGroupLegacyIdentity(AiGatewayModelGroup group) =>
    group.members.asMap().entries.any(
          (entry) => _preservesStableGroupIdentity(
            group,
            members: group.members,
            index: entry.key,
          ),
        );

class _AddModelGroupMemberDialog extends StatefulWidget {
  final List<AiGatewayAccount> accounts;
  final String defaultLocalModelId;

  const _AddModelGroupMemberDialog({
    required this.accounts,
    required this.defaultLocalModelId,
  });

  @override
  State<_AddModelGroupMemberDialog> createState() =>
      _AddModelGroupMemberDialogState();
}

class _AddModelGroupMemberDialogState
    extends State<_AddModelGroupMemberDialog> {
  late String? _accountId;
  String? _modelRecordId;
  late final TextEditingController _localModelId;
  int _priorityTier = 0;

  List<AiGatewayAccount> get _accountsWithModels =>
      widget.accounts.where((account) => account.models.isNotEmpty).toList();

  AiGatewayAccount? get _selectedAccount => _accountsWithModels
      .where((account) => account.id == _accountId)
      .firstOrNull;
  List<AiGatewayUpstreamModel> get _selectableModels {
    final seenUpstreamModelIds = <String>{};
    return [
      for (final model in _selectedAccount?.models ?? const [])
        if (seenUpstreamModelIds.add(model.upstreamModelId)) model,
    ];
  }

  AiGatewayUpstreamModel? get _selectedModel => _selectedAccount?.models
      .where((model) => model.id == _modelRecordId)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    _accountId = _accountsWithModels.firstOrNull?.id;
    _modelRecordId = _selectedAccount?.models.firstOrNull?.id;
    _localModelId = TextEditingController(text: widget.defaultLocalModelId);
  }

  @override
  void dispose() {
    _localModelId.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
          AppLocalizations.of(context)?.llmAddModelGroupMemberTitle ??
              '添加模型组成员',
        ),
        content: SizedBox(
          width: _boundedDialogWidth(context, 460),
          child: ConstrainedBox(
            constraints:
                BoxConstraints(maxHeight: _boundedDialogHeight(context)),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _accountId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAccountUiLLMAccount ??
                          '账号',
                    ),
                    items: [
                      for (final account in _accountsWithModels)
                        DropdownMenuItem(
                          value: account.id,
                          child:
                              ConstrainedText(account.displayName, maxLines: 1),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _accountId = value;
                        _modelRecordId = widget.accounts
                            .firstWhere((account) => account.id == value)
                            .models
                            .firstOrNull
                            ?.id;
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    key: ValueKey('upstream_model_$_accountId'),
                    initialValue: _modelRecordId,
                    decoration: InputDecoration(
                      labelText:
                          AppLocalizations.of(context)?.llmUpstreamModelLabel ??
                              '上游模型',
                    ),
                    items: [
                      for (final model in _selectableModels)
                        DropdownMenuItem(
                          value: model.id,
                          child:
                              ConstrainedText(model.displayName, maxLines: 1),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _modelRecordId = value),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _localModelId,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAccountUiLocalModel ??
                          '本地模型引用 ID',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _priorityTier,
                    decoration: InputDecoration(
                      labelText:
                          AppLocalizations.of(context)?.llmPriorityTierLabel ??
                              '优先级层级',
                    ),
                    items: [
                      for (var tier = 0; tier < 5; tier++)
                        DropdownMenuItem(
                          value: tier,
                          child: Text(
                            AppLocalizations.of(context)
                                    ?.llmPriorityTierValue(tier) ??
                                '层级 $tier',
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _priorityTier = value);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context)?.llmCancel ?? '取消'),
          ),
          FilledButton(
            onPressed: _save,
            child: Text(AppLocalizations.of(context)?.llmAddMember ?? '添加'),
          ),
        ],
      );

  void _save() {
    final accountId = _accountId;
    final upstreamModelId = _selectedModel?.upstreamModelId;
    final localModelId = _localModelId.text.trim();
    if (accountId == null || upstreamModelId == null || localModelId.isEmpty) {
      return;
    }
    Navigator.pop(
      context,
      AiGatewayModelGroupMember(
        accountId: accountId,
        upstreamModelId: upstreamModelId,
        localModelId: localModelId,
        priorityTier: _priorityTier,
      ),
    );
  }
}

class _RoutingPolicyEditorDialog extends StatefulWidget {
  final String title;
  final AiGatewayRoutingPolicy policy;
  final bool showGroupOnlyControls;

  const _RoutingPolicyEditorDialog({
    required this.title,
    required this.policy,
    required this.showGroupOnlyControls,
  });

  @override
  State<_RoutingPolicyEditorDialog> createState() =>
      _RoutingPolicyEditorDialogState();
}

class _RoutingPolicyEditorDialogState
    extends State<_RoutingPolicyEditorDialog> {
  late final TextEditingController _concurrency;
  late AiGatewaySelectionStrategy _strategy;
  late AiGatewayFallbackScope _fallbackScope;
  final Map<AiGatewayUsageWindow, _WindowDraft> _windows = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _concurrency = TextEditingController(
      text: widget.policy.concurrencyLimit?.toString() ?? '',
    );
    _strategy = widget.policy.strategy;
    _fallbackScope = widget.policy.fallbackScope;
    for (final window in AiGatewayUsageWindow.values) {
      _windows[window] = _WindowDraft(widget.policy.windows[window]!);
    }
  }

  @override
  void dispose() {
    _concurrency.dispose();
    for (final draft in _windows.values) {
      draft.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: _boundedDialogWidth(context, 640),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.showGroupOnlyControls) ...[
                  DropdownButtonFormField<AiGatewaySelectionStrategy>(
                    isExpanded: true,
                    initialValue: _strategy,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                              ?.llmAccountUiSamePriority ??
                          '同优先级选择',
                    ),
                    items: [
                      for (final strategy in AiGatewaySelectionStrategy.values)
                        DropdownMenuItem(
                          value: strategy,
                          child: Text(
                            _strategyLabel(
                                strategy, AppLocalizations.of(context)),
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _strategy = value);
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<AiGatewayFallbackScope>(
                    isExpanded: true,
                    initialValue: _fallbackScope,
                    decoration: InputDecoration(
                      labelText:
                          AppLocalizations.of(context)?.llmFallbackScopeLabel ??
                              '跨账号回退范围',
                    ),
                    items: [
                      for (final scope in AiGatewayFallbackScope.values)
                        DropdownMenuItem(
                          value: scope,
                          child: Text(
                            _fallbackLabel(scope, AppLocalizations.of(context)),
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _fallbackScope = value);
                    },
                  ),
                  const SizedBox(height: 8),
                ] else
                  const SizedBox(height: 8),
                TextField(
                  controller: _concurrency,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context)
                            ?.llmAccountUiConcurrencyLimit ??
                        '并发上限',
                    helperText: AppLocalizations.of(context)
                            ?.llmAccountUiLeaveBlankToIndicate ??
                        '留空表示不限制；账号和模型组分别配置。',
                  ),
                ),
                const SizedBox(height: 12),
                for (final window in AiGatewayUsageWindow.values)
                  _windowEditor(window, _windows[window]!),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context)?.llmCancel ?? '取消'),
          ),
          FilledButton(
            onPressed: _save,
            child: Text(AppLocalizations.of(context)?.llmSavePolicy ?? '保存策略'),
          ),
        ],
      );

  Widget _windowEditor(AiGatewayUsageWindow window, _WindowDraft draft) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _windowLabel(window, AppLocalizations.of(context)),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            DropdownButtonFormField<AiGatewayWindowMode>(
              isExpanded: true,
              initialValue: draft.mode,
              decoration: InputDecoration(
                labelText:
                    AppLocalizations.of(context)?.llmWindowModeLabel ?? '窗口模式',
              ),
              items: [
                DropdownMenuItem(
                  value: AiGatewayWindowMode.rolling,
                  child: Text(
                    AppLocalizations.of(context)?.llmAccountUiRollingWindow ??
                        '滚动窗口',
                  ),
                ),
                DropdownMenuItem(
                  value: AiGatewayWindowMode.calendar,
                  child: Text(
                    AppLocalizations.of(context)?.llmAccountUiCalendarWindow ??
                        '日历窗口',
                  ),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => draft.mode = value);
              },
            ),
            if (draft.mode == AiGatewayWindowMode.calendar)
              TextField(
                controller: draft.timeZone,
                decoration: InputDecoration(
                  labelText:
                      AppLocalizations.of(context)?.llmAccountUiCalendarTime ??
                          '日历时区',
                  hintText:
                      AppLocalizations.of(context)?.llmAccountUiForExample ??
                          '例如 Asia/Taipei 或 UTC',
                ),
              ),
            _thresholdEditor(
              AppLocalizations.of(context)?.llmRemainingQuotaFloorLabel ??
                  '剩余额度保留线',
              draft.reserve,
            ),
            _thresholdEditor(
              AppLocalizations.of(context)?.llmWindowUsageCeilingLabel ??
                  '窗口使用量上限',
              draft.ceiling,
            ),
          ],
        ),
      ),
    );
  }

  Widget _thresholdEditor(String label, _ThresholdDraft draft) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: draft.value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText:
                        AppLocalizations.of(context)?.llmValueLabel ?? '数值',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<AiGatewayLimitKind>(
                  initialValue: draft.kind,
                  decoration: InputDecoration(
                    labelText:
                        AppLocalizations.of(context)?.llmTypeLabel ?? '类型',
                  ),
                  items: [
                    DropdownMenuItem(
                      value: AiGatewayLimitKind.fixed,
                      child: Text(
                        AppLocalizations.of(context)?.llmAccountUiFixedValue ??
                            '固定值',
                      ),
                    ),
                    DropdownMenuItem(
                      value: AiGatewayLimitKind.percentage,
                      child: Text(
                        AppLocalizations.of(context)
                                ?.llmAccountUiPercentageText ??
                            '百分比',
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => draft.kind = value);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: draft.unit,
                  enabled: draft.kind == AiGatewayLimitKind.fixed,
                  decoration: InputDecoration(
                    labelText: draft.kind == AiGatewayLimitKind.fixed
                        ? AppLocalizations.of(context)?.llmAccountUiUnitText ??
                            '单位'
                        : '%',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _save() {
    final concurrencyText = _concurrency.text.trim();
    final concurrency =
        concurrencyText.isEmpty ? null : int.tryParse(concurrencyText);
    if (concurrencyText.isNotEmpty &&
        (concurrency == null || concurrency <= 0)) {
      setState(
        () => _error =
            AppLocalizations.of(context)?.llmAccountUiTheConcurrency ??
                '并发上限必须是正整数，或留空表示不限。',
      );
      return;
    }
    final windows = <AiGatewayUsageWindow, AiGatewayWindowPolicy>{};
    for (final entry in _windows.entries) {
      final draft = entry.value;
      final zone = draft.timeZone.text.trim();
      if (draft.mode == AiGatewayWindowMode.calendar && zone.isEmpty) {
        setState(
          () => _error =
              AppLocalizations.of(context)?.llmAccountUiTheCalendar ??
                  '日历窗口需要填写时区。',
        );
        return;
      }
      final reserve = _buildThreshold(draft.reserve);
      final ceiling = _buildThreshold(draft.ceiling);
      if (reserve == _invalidThreshold || ceiling == _invalidThreshold) {
        setState(
          () => _error =
              AppLocalizations.of(context)?.llmAccountUiQuotaAndUsage ??
                  '额度和使用上限必须是非负数；百分比不能超过 100。',
        );
        return;
      }
      windows[entry.key] = AiGatewayWindowPolicy(
        mode: draft.mode,
        timeZone: zone.isEmpty ? null : zone,
        reserveFloor: reserve as AiGatewayLimitThreshold?,
        usageCeiling: ceiling as AiGatewayLimitThreshold?,
      );
    }
    Navigator.pop(
      context,
      AiGatewayRoutingPolicy(
        fallbackScope: _fallbackScope,
        strategy: _strategy,
        windows: windows,
        concurrencyLimit: concurrency,
      ),
    );
  }

  static const Object _invalidThreshold = Object();

  Object? _buildThreshold(_ThresholdDraft draft) {
    final text = draft.value.text.trim();
    if (text.isEmpty) return null;
    final value = num.tryParse(text);
    if (value == null || !value.isFinite || value < 0) {
      return _invalidThreshold;
    }
    if (draft.kind == AiGatewayLimitKind.percentage) {
      if (value > 100) return _invalidThreshold;
      return AiGatewayLimitThreshold.percentage(value);
    }
    final unit = draft.unit.text.trim();
    if (unit.isEmpty) return _invalidThreshold;
    return AiGatewayLimitThreshold.fixed(value, unit: unit);
  }
}

class _WindowDraft {
  AiGatewayWindowMode mode;
  final TextEditingController timeZone;
  final _ThresholdDraft reserve;
  final _ThresholdDraft ceiling;

  _WindowDraft(AiGatewayWindowPolicy policy)
      : mode = policy.mode,
        timeZone = TextEditingController(text: policy.timeZone ?? ''),
        reserve = _ThresholdDraft(policy.reserveFloor),
        ceiling = _ThresholdDraft(policy.usageCeiling);

  void dispose() {
    timeZone.dispose();
    reserve.dispose();
    ceiling.dispose();
  }
}

class _ThresholdDraft {
  AiGatewayLimitKind kind;
  final TextEditingController value;
  final TextEditingController unit;

  _ThresholdDraft(AiGatewayLimitThreshold? threshold)
      : kind = threshold?.kind ?? AiGatewayLimitKind.fixed,
        value = TextEditingController(text: threshold?.value.toString() ?? ''),
        unit = TextEditingController(text: threshold?.unit ?? '');

  void dispose() {
    value.dispose();
    unit.dispose();
  }
}

String _windowLabel(AiGatewayUsageWindow window, AppLocalizations? l10n) =>
    switch (window) {
      AiGatewayUsageWindow.fiveHour => l10n?.llmAccountUiHourWindow ?? '5 小时窗口',
      AiGatewayUsageWindow.day => l10n?.llmAccountUiDayWindow ?? '日窗口',
      AiGatewayUsageWindow.week => l10n?.llmAccountUiWeeklyWindow ?? '周窗口',
      AiGatewayUsageWindow.month => l10n?.llmAccountUiMonthWindow ?? '月窗口',
    };

String _limitThresholdLabel(
  AiGatewayLimitThreshold threshold,
  AppLocalizations? l10n,
) =>
    threshold.kind == AiGatewayLimitKind.percentage
        ? '${_formatUsageValue(threshold.value)}%'
        : '${_formatUsageValue(threshold.value)} ${threshold.unit ?? l10n?.llmAccountMetricUnitUnknown ?? '单位未知'}';

List<String> _policyWindowLimitRows(
  AiGatewayRoutingPolicy policy,
  AppLocalizations? l10n,
) {
  final rows = <String>[];
  for (final window in AiGatewayUsageWindow.values) {
    final windowPolicy = policy.windows[window];
    if (windowPolicy == null) continue;
    final label = _windowLabel(window, l10n);
    final reserveFloor = windowPolicy.reserveFloor;
    if (reserveFloor != null) {
      rows.add(
        '$label ${l10n?.llmRemainingQuotaFloorLabel ?? '剩余额度保留线'}: ${_limitThresholdLabel(reserveFloor, l10n)}',
      );
    }
    final usageCeiling = windowPolicy.usageCeiling;
    if (usageCeiling != null) {
      rows.add(
        '$label ${l10n?.llmWindowUsageCeilingLabel ?? '使用上限'}: ${_limitThresholdLabel(usageCeiling, l10n)}',
      );
    }
  }
  return rows;
}

LlmProviderPreset? _accountPresetForId(String? id) =>
    llmAccountShortcutPresets[id] ?? findLlmOpenAiProviderPreset(id);

bool _hasCloudChoices(String id) =>
    regionalApiRoutes.containsKey(id) ||
    const {
      'azure-ai',
      'azure-openai',
      'bedrock',
      'openai-api',
      'claude',
      'gemini',
      'aistudio',
      'ollama',
      'xai',
      'github',
      'ghe-copilot',
      'qwen-cloud',
      'qwen-cloud-token-plan',
      'opencode-go',
      'opencode-zen',
      'openference',
      'openference-api',
    }.contains(id);

const _openRouterBase = 'https://openrouter.ai/api/v1';

bool _isOpenRouterEndpoint(String endpoint) =>
    endpoint == _openRouterBase ||
    endpoint == '$_openRouterBase/chat/completions';

bool _isWebOrPhone(BuildContext context) =>
    kIsWeb ||
    const {TargetPlatform.android, TargetPlatform.iOS}
        .contains(Theme.of(context).platform);

bool _needsGatewayUrl(BuildContext context, String id) =>
    subscriptionGateways.contains(id) ||
    id == 'omniroute' && _isWebOrPhone(context);

final _compatibleDefaults = {
  'claude-gateway': (name: 'Claude', url: '', auth: 'api_key'),
  'gemini-gateway': (name: 'Gemini', url: '', auth: 'api_key'),
  'omniroute': (
    name: 'OmniRoute Web Cookie',
    url: 'http://127.0.0.1:20128/v1/chat/completions',
    auth: 'api_key',
  ),
  'openrouter': (
    name: 'OpenRouter',
    url: _openRouterBase,
    auth: 'api_key',
  ),
  'lmstudio': (
    name: 'LM Studio',
    url: 'http://localhost:1234/v1/chat/completions',
    auth: 'none',
  ),
  for (final route in pairedGatewayRoutes.entries)
    route.key: (name: route.value.name, url: '', auth: 'api_key'),
};

String _shortcutTitle(String id, AppLocalizations? l10n) {
  final name = _compatibleDefaults[id]!.name;
  return subscriptionGateways.contains(id)
      ? l10n?.llmSubscriptionGateway(name) ?? '$name subscription gateway'
      : name;
}

String? _featuredBrand(String id) =>
    switch (pairedGatewayRoutes[id]?.provider ?? id) {
      'claude-gateway' ||
      'claude' ||
      'claude-web' ||
      'claude-cli' =>
        'Anthropic',
      'bedrock' => 'AWS Bedrock',
      'azure-ai' || 'azure-openai' => 'Azure',
      'deepseek' || 'deepseek-web' => 'DeepSeek',
      'doubao' ||
      'volcengine' ||
      'volcengine-agent-plan' ||
      'volcengine-coding-plan' ||
      'byteplus' =>
        'Doubao/Volcengine',
      'fireworks' => 'Fireworks AI',
      'github' || 'ghe-copilot' => 'GitHub Copilot',
      'google-ultra' ||
      'gemini-gateway' ||
      'agy-cli' ||
      'gemini-cli' ||
      'antigravity' ||
      'gemini' ||
      'gemini-web' ||
      'gemini-interactions' ||
      'aistudio' ||
      'vertex' ||
      'vertex-partner' =>
        'Google',
      'groq' => 'Groq',
      'huggingface' || 'huggingchat' => 'Hugging Face',
      'kimi' ||
      'kimi-web' ||
      'kimi-coding' ||
      'kimi-ai' ||
      'kimi.ai' ||
      'moonshot' =>
        'Kimi',
      'minimax' ||
      'minimax-code' ||
      'minimax-code-cn' ||
      'minimax-cn' =>
        'MiniMax',
      'codestral' || 'mistral' || 'mistral-vibe' => 'Mistral',
      'ollama' || 'ollama-cloud' => 'Ollama',
      'codex' ||
      'codex-device' ||
      'codex-app-server' ||
      'openai-api' =>
        'OpenAI',
      'qwen' ||
      'qwenwork' ||
      'qwenwork-enterprise' ||
      'qwen-cloud' ||
      'qwen-cloud-token-plan' ||
      'alibaba' ||
      'alibaba-cn' =>
        'Qwen',
      'siliconflow' => 'SiliconFlow',
      'together' => 'Together AI',
      'xai' || 'grok-web' || 'grok-cli' || 'xai-oauth' => 'xAI',
      'glm' || 'glm-cn' || 'bigmodel' => 'Z.ai',
      'copilot-web' || 'copilot-m365-web' || 'm365-graph' => 'Microsoft',
      'codebuddy-cn' || 'codebuddy-intl' || 'workbuddy' => 'Tencent',
      'meta' || 'muse-code' || 'muse-spark-web' => 'Meta',
      'opencode-go' || 'opencode-zen' => 'OpenCode',
      'openference' || 'openference-api' => 'Openference',
      'cline' || 'clinepass' => 'Cline',
      'devin' || 'devin-cli-agentic' => 'Devin',
      'poe' || 'poe-web' => 'Poe',
      'v0-web' || 'v0-vercel' || 'vercel-ai-gateway' => 'Vercel',
      'iflytek' || 'sparkdesk' => 'iFlytek',
      'kilocode' || 'kilo-gateway' => 'Kilo Code',
      final route when route.startsWith('g4f-') => 'g4f.space',
      'stepfun-cn' || 'stepfun-international' => 'StepFun',
      'venice' || 'venice-web' => 'Venice',
      'freebuff' ||
      'inf-code' ||
      'megabrain' =>
        pairedGatewayRoutes[id]?.name ??
            pairedGatewayRoutes['$id-gateway']?.name,
      _ => _compatibleDefaults[id]?.name,
    };

String _pickerAuthLabel(String id, String type, AppLocalizations? l10n) {
  final label = _connectorAuthLabel(type, l10n: l10n);
  final importLabel = l10n?.llmRouteImport ?? '导入';
  final signIn = l10n?.llmRouteSignIn ?? '登录';
  if (_localCliConnectorIds.contains(id)) return 'CLI';
  return switch (type) {
    'graph_delegated' => '$signIn · Microsoft 365',
    'oauth' when id == 'gemini' || id == 'aistudio' => '$signIn · API OAuth',
    'oauth' when id == 'amazon-q' => kIsWeb
        ? '$importLabel · OAuth JSON'
        : '$signIn · AWS Builder ID / Kiro · $importLabel JSON',
    'oauth' when id == 'codex' =>
      '$signIn · ${l10n?.llmPersonalSubscription ?? '个人订阅'}',
    'oauth' => '$signIn · OAuth',
    'session_token' when id == 'uc' && !kIsWeb =>
      '$signIn · Email · $importLabel · $label',
    'session_token' when id == 'trae' => '$signIn · $importLabel · $label',
    'session_token' ||
    'cookie' ||
    'service_account' ||
    'aws_credentials' =>
      '$importLabel · $label',
    'pat' when id == 'qoder' => 'CLI · $label',
    _ => label,
  };
}

@visibleForTesting
Widget webCookiePickerForTest() => _ConnectorPicker(
      providers: const [],
      selectedId: '',
      selectedAuth: '',
      onChanged: (_) {},
      onCancel: () {},
      webCookiesUnavailable: true,
    );

class _ConnectorPicker extends StatefulWidget {
  final bool webCookiesUnavailable;
  final Map<String, String> personalProviders;
  final List<AiGatewayProviderDefinition> providers;
  final String selectedId;
  final String selectedAuth;
  final bool allowUnavailableAuth;
  final ValueChanged<String> onChanged;
  final VoidCallback onCancel;

  const _ConnectorPicker({
    this.webCookiesUnavailable = kIsWeb,
    this.personalProviders = const {},
    required this.providers,
    required this.selectedId,
    required this.selectedAuth,
    this.allowUnavailableAuth = false,
    required this.onCancel,
    required this.onChanged,
  });

  @override
  State<_ConnectorPicker> createState() => _ConnectorPickerState();
}

class _ConnectorPickerState extends State<_ConnectorPicker> {
  final TextEditingController _search = TextEditingController();
  String? _selectedVendor;

  static const _searchAliases = <String, String>{
    'codex': 'chatgpt subscription plan gpt sub',
    'amazon-q':
        'aws builder id device code kiro google github iam identity center idc',
    'codex-device': 'chatgpt device code',
    'minimax-code': 'minimax code global international',
    'codex-app-server': 'chatgpt subscription plan local app server',
    'openai-api': 'gpt api platform developer api key',
    'openai-compatibility': 'custom endpoint openai compatible api',
    'claude': 'claude code',
    'kimi-coding': 'kimi code subscription cli',
    'moonshot': 'kimi api',
    'deepseek': 'deep seek ds',
    'qwen-cloud-token-plan': 'qwen subscription token plan',
    'grok-cli': 'grok subscription',
    'gemini': 'google ai studio api',
    'ollama': 'local model self hosted',
  };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final query = _search.text.trim().toLowerCase();
    final importLabel = l10n?.llmRouteImport ?? '导入';
    final signIn = l10n?.llmRouteSignIn ?? '登录';
    final gatewayLabel = l10n?.llmRouteGateway ?? '网关';
    final matchesApiKey =
        'api_key api key ${_connectorAuthLabel('api_key', l10n: l10n)}'
            .toLowerCase()
            .contains(query);
    final servicePresets = llmOpenAiProviderPresets.where((preset) {
      if (matchesApiKey) return true;
      final searchText =
          '${preset.displayName} ${preset.id} ${preset.baseUrl} ${preset.modelsUrl ?? ''}'
              .toLowerCase();
      return searchText.contains(query) ||
          _presetVendor(preset).toLowerCase().contains(query) ||
          (_featuredBrand(preset.id)?.toLowerCase().contains(query) ?? false);
    }).toList();
    final matches = widget.providers.where((provider) {
      // New Graph accounts need the dedicated delegated sign-in above configuration.
      if (provider.id == 'm365-graph' && !widget.allowUnavailableAuth) {
        return false;
      }
      final vendor = _connectorVendor(provider.id, provider.displayName);
      final isDesktopLocalCli = localCliRouteAvailable(
        isWeb: kIsWeb,
        platform: Theme.of(context).platform,
      );
      final unavailableRouteWarningVisible = (!isDesktopLocalCli &&
          ((_localCliConnectorIds.contains(provider.id) &&
                  !(widget.allowUnavailableAuth &&
                      widget.selectedId == provider.id)) ||
              (provider.id == 'qoder' &&
                  provider.supportedAuthTypes.contains('pat'))));
      final visibleAuthTypes = provider.supportedAuthTypes
          .where((type) =>
              widget.allowUnavailableAuth || offersNewAuth(provider.id, type))
          .where(
            (type) =>
                widget.allowUnavailableAuth ||
                (!provider.authTypeLimitations.containsKey(type) &&
                    !(provider.id == 'claude' && type == 'setup_token') &&
                    !(provider.id == 'codex' && type == 'api_key')),
          )
          .toList();
      final authLabels = visibleAuthTypes
          .map(
            (type) => [
              _pickerAuthLabel(provider.id, type, l10n),
              _authLabel(type, connectorType: provider.id, l10n: l10n),
              if (provider.id == 'gitlab-duo' && type == 'oauth')
                l10n?.llmSignInProvider('GitLab') ?? 'GitLab OAuth',
              if (provider.id == 'gitlab-duo' && type == 'pat')
                '${l10n?.llmAccountUiPersonalAccessToken ?? 'Personal access token'} (PAT)',
            ].join(' '),
          )
          .join(' ');
      final haystack =
          '${provider.displayName} ${provider.id} $vendor ${_featuredBrand(provider.id) ?? ''} ${_connectorTitle(provider.id, l10n) ?? ''} ${_searchAliases[provider.id] ?? ''} ${visibleAuthTypes.join(' ')} $authLabels'
              .toLowerCase();
      return visibleAuthTypes.isNotEmpty &&
          (query.isEmpty ||
              haystack.contains(query) ||
              (switch (provider.id) {
                'uc' => ucModelSuggestions.contains(query),
                'venice-web' => veniceModelSuggestions.contains(query),
                _ => false,
              }) ||
              (unavailableRouteWarningVisible &&
                  _localCliUnavailableMessage(l10n)
                      .toLowerCase()
                      .contains(query)));
    }).toList();
    final groups = <String, List<({String name, String id, Widget row})>>{};
    const manual = 'manual-website-import';
    final manualLabel = '$importLabel · Cookie / Token';
    const more = 'more-providers';
    final moreLabel = MaterialLocalizations.of(context).moreButtonTooltip;
    const custom = 'openai-compatibility';
    void add(String name, String id, Widget row) {
      final vendor = manualWebsiteImports.contains(id)
          ? manual
          : id == custom
              ? ''
              : _featuredBrand(id) ?? more;
      (groups[vendor] ??= []).add((name: name, id: id, row: row));
    }

    var explainedCookie = false;
    bool matchesCookie(String id, String terms,
        [Iterable<String> models = const []]) {
      if (!widget.allowUnavailableAuth) return false;
      if (!terms.contains(query) &&
          !(_featuredBrand(id)?.toLowerCase().contains(query) ?? false) &&
          !importLabel.toLowerCase().contains(query) &&
          !models.contains(query)) {
        return false;
      }
      if (!widget.webCookiesUnavailable) return true;
      if (!explainedCookie && query.isNotEmpty) {
        explainedCookie = true;
        add(
            'Cookie',
            'cookie-unavailable',
            ListTile(
              key: const ValueKey('llm_web_cookie_hint'),
              leading: const Icon(Icons.cookie_outlined),
              title: const Text('Cookie'),
              subtitle: Text(l10n?.llmWebCookieHint ??
                  'Browsers prevent web apps from setting the Cookie header. Add this account in the mobile or desktop app.'),
            ));
      }
      return false;
    }

    final select = widget.onChanged;
    if (matchesCookie('inner-ai', 'inner.ai innerai inner-ai cookie')) {
      add(
          'Inner.ai',
          'inner-ai',
          ListTile(
            key: const ValueKey('llm_innerai_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Inner.ai', maxLines: 1),
            subtitle: Text(
                '$importLabel · Cookie · token=… · platformapi.innerai.com · chatapi.innerai.com'),
            onTap: () => select('inner-ai|cookie'),
          ));
    }
    if (matchesCookie('notion-web', 'notion ai notion-web cookie')) {
      add(
          'Notion AI',
          'notion-web',
          ListTile(
            key: const ValueKey('llm_notion_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Notion AI', maxLines: 1),
            subtitle: Text('$importLabel · Cookie'),
            onTap: () => select('notion-web|cookie'),
          ));
    }
    if (matchesCookie('dola-web', 'dola dola-web cookie', dolaModels)) {
      add(
          'Dola',
          'dola-web',
          ListTile(
            key: const ValueKey('llm_dola_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Dola', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · Speed / Deep Think'),
            onTap: () => select('dola-web|cookie'),
          ));
    }
    if (matchesCookie(
        'v0-web', 'v0 v0-web vercel cookie', vercelModelSuggestions)) {
      add(
          'v0',
          'v0-web',
          ListTile(
            key: const ValueKey('llm_v0_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('v0', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · v0.dev'),
            onTap: () => select('v0-web|cookie'),
          ));
    }
    if (matchesCookie('t3-web', 't3 t3-web cookie', t3ModelSuggestions)) {
      add(
          'T3',
          't3-web',
          ListTile(
            key: const ValueKey('llm_t3_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('T3', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · t3.chat'),
            onTap: () => select('t3-web|cookie'),
          ));
    }
    if (matchesCookie('grok-web', 'grok grok-web cookie', grokModes)) {
      add(
          'Grok',
          'grok-web',
          ListTile(
            key: const ValueKey('llm_grok_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Grok', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · Fast / Expert / Heavy'),
            onTap: () => select('grok-web|cookie'),
          ));
    }
    if (matchesCookie('perplexity-web',
        'perplexity perplexity-web cookie sonar', perplexityModels.keys)) {
      add(
          'Perplexity',
          'perplexity-web',
          ListTile(
            key: const ValueKey('llm_perplexity_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Perplexity', maxLines: 1),
            subtitle: Text(
                '$importLabel · Cookie · ${l10n?.assistantWebSearch ?? '联网搜索'} · Auto / Sonar'),
            onTap: () => select('perplexity-web|cookie'),
          ));
    }
    if (matchesCookie('hyperagent', 'hyperagent cookie',
        const ['sonnet-latest', 'opus-latest', 'fable-latest'])) {
      add(
          'HyperAgent',
          'hyperagent',
          ListTile(
            key: const ValueKey('llm_hyperagent_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('HyperAgent', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · Sonnet / Opus / Fable'),
            onTap: () => select('hyperagent|cookie'),
          ));
    }
    if (matchesCookie('muse-spark-web',
        'meta ai web muse-spark-web gateway.meta.ai cookie', const [])) {
      add(
          'Meta AI Web',
          'muse-spark-web',
          ListTile(
            key: const ValueKey('llm_muse_web_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Meta AI Web', maxLines: 1),
            subtitle:
                Text('$importLabel · Cookie + Authorization · gateway.meta.ai'),
            onTap: () => select('muse-spark-web|cookie'),
          ));
    }
    if (matchesCookie('gemini-web',
        'gemini web gemini-web gemini.google.com cookie', const [])) {
      add(
          'Gemini Web',
          'gemini-web',
          ListTile(
            key: const ValueKey('llm_gemini_web_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Gemini Web', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · gemini.google.com'),
            onTap: () => select('gemini-web|cookie'),
          ));
    }
    if (matchesCookie(
        'claude-web', 'claude web claude-web claude.ai cookie', const [])) {
      add(
          'Claude Web',
          'claude-web',
          ListTile(
            key: const ValueKey('llm_claude_web_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Claude Web', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · claude.ai'),
            onTap: () => select('claude-web|cookie'),
          ));
    }
    if (matchesCookie('lmarena', 'arena lmarena arena.ai cookie', const [])) {
      add(
          'Arena',
          'lmarena',
          ListTile(
            key: const ValueKey('llm_arena_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Arena', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · Model UUID'),
            onTap: () => select('lmarena|cookie'),
          ));
    }
    if (matchesCookie('blackbox-web', 'blackbox blackbox-web cookie',
        const [blackboxModel])) {
      add(
          'Blackbox',
          'blackbox-web',
          ListTile(
            key: const ValueKey('llm_blackbox_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Blackbox', maxLines: 1),
            subtitle: Text('$importLabel · Cookie'),
            onTap: () => select('blackbox-web|cookie'),
          ));
    }
    if (matchesCookie(
        'poe-web', 'poe web poe-web cookie assistant', const [poeWebModel])) {
      add(
          'Poe Web',
          'poe-web',
          ListTile(
            key: const ValueKey('llm_poe_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Poe Web', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · p-b · Assistant'),
            onTap: () => select('poe-web|cookie'),
          ));
    }
    if (matchesCookie(
        'notrack-web', 'notrack notrack-web cookie', const [notrackModel])) {
      add(
          'Notrack',
          'notrack-web',
          ListTile(
            key: const ValueKey('llm_notrack_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Notrack', maxLines: 1),
            subtitle: Text('$importLabel · Cookie · Notrack C'),
            onTap: () => select('notrack-web|cookie'),
          ));
    }
    if (matchesCookie(
        'yuanbao-web', 'yuanbao yuanbao-web 腾讯元宝 cookie', yuanbaoModelIds)) {
      add(
          'Yuanbao',
          'yuanbao-web',
          ListTile(
            key: const ValueKey('llm_yuanbao_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Yuanbao', maxLines: 1),
            subtitle: Text('$importLabel · Cookie'),
            onTap: () => select('yuanbao-web|cookie'),
          ));
    }
    if (matchesCookie('huggingchat', 'huggingchat hugging face cookie')) {
      add(
          'HuggingChat',
          'huggingchat',
          ListTile(
            key: const ValueKey('llm_huggingchat_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('HuggingChat', maxLines: 1),
            subtitle: Text('$importLabel · Cookie'),
            onTap: () => select('huggingchat|cookie'),
          ));
    }
    if (matchesCookie('conol-web', 'conol conol-web cookie')) {
      add(
          'Conol',
          'conol-web',
          ListTile(
            key: const ValueKey('llm_conol_cookie'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('Conol', maxLines: 1),
            subtitle: Text('$importLabel · Cookie'),
            onTap: () => select('conol-web|cookie'),
          ));
    }
    if (matchesCookie('zenmux-free', 'zenmux studio zenmux-free cookie',
        studioModelSuggestions)) {
      add(
          'ZenMux Studio',
          'zenmux-free',
          ListTile(
            key: const ValueKey('llm_zenmux_studio'),
            leading: const Icon(Icons.cookie_outlined, size: 30),
            title: const ConstrainedText('ZenMux Studio', maxLines: 1),
            subtitle: Text('$importLabel · Cookie (ctoken)'),
            onTap: () => select('zenmux-free|cookie'),
          ));
    }
    final personalLabel = l10n?.llmPersonalSubscription ?? '个人订阅';
    final browserLogin = l10n?.llmCliLogin ?? '使用浏览器登录';
    for (final entry in widget.personalProviders.entries) {
      if (!offersNewAuth(entry.key, 'personal')) continue;
      if (entry.key == 'copilot-m365-web') {
        if ('microsoft 365 copilot m365 web oauth $browserLogin'
            .toLowerCase()
            .contains(query)) {
          add(
              entry.value,
              'm365-web-oauth',
              ListTile(
                key: const ValueKey('llm_m365_web_oauth'),
                leading: const Icon(Icons.business_outlined),
                title: Text('${entry.value} OAuth'),
                subtitle: Text(
                    '$browserLogin · M365Chat.Read · sydney.readwrite · offline_access'),
                onTap: () => select('copilot-m365-web|delegated'),
              ));
        }
        continue;
      }
      if (entry.key == 'm365-graph') {
        final workLabel = l10n?.llmRouteWorkAccount ??
            'Work or school account with a Copilot license. Grants offline access to mail, chats, channels, people, sites, transcripts and external items. Each message creates a retained conversation.';
        if ('microsoft 365 copilot m365-graph graph_delegated work school 组织 $signIn $workLabel'
            .toLowerCase()
            .contains(query)) {
          add(
              entry.value,
              entry.key,
              ListTile(
                key: const ValueKey('llm_graph_work'),
                leading: const Icon(Icons.business_outlined),
                title: Text(entry.value),
                subtitle: Text('$signIn · $workLabel'),
                onTap: () => select('m365-graph|graph_delegated'),
              ));
        }
        continue;
      }
      final name = '${entry.value} OAuth';
      if (!'$name ${_featuredBrand(entry.key) ?? ''} $personalLabel $browserLogin $signIn personal subscription'
          .toLowerCase()
          .contains(query)) continue;
      add(
          name,
          entry.key,
          ListTile(
            key: ValueKey('llm_personal_${entry.key}'),
            leading: _ConnectorBrandIcon(providerId: entry.key, size: 30),
            title: ConstrainedText(name, maxLines: 1),
            subtitle: Text('$personalLabel · $browserLogin'),
            trailing: entry.key == 'gemini'
                ? IconButton(
                    key: const ValueKey('llm_gemini_personal_project'),
                    tooltip:
                        AppLocalizations.of(context)?.llmAccountUiGoogleCloud ??
                            'Google Cloud project ID',
                    icon: const Icon(Icons.tune),
                    onPressed: () => select('gemini|personal-project'),
                  )
                : null,
            onTap: () => select('${entry.key}|personal'),
          ));
    }

    for (final entry in _compatibleDefaults.entries) {
      if (!widget.allowUnavailableAuth && isGatewayPreset(entry.key)) continue;
      final defaults = entry.value;
      final auth = defaults.auth;
      final name = _shortcutTitle(entry.key, l10n);
      final aliases = switch (entry.key) {
        'deepseek-gateway' => 'DeepSeek OmniRoute gateway ds-web deepseek-web',
        'claude-gateway' =>
          'Anthropic Claude subscription gateway OmniRoute CLIProxyAPI cc cw claude-web Cookie',
        'gemini-gateway' =>
          'Google Gemini subscription gateway OmniRoute CLIProxyAPI Antigravity agy gweb gemini-web Cookie',
        'omniroute' => [
            'Google',
            for (final route in omniRouteWebAliases.entries)
              if (route.key != 'tencent-aistudio-web') ...[
                route.key,
                route.value
              ],
          ].join(' '),
        _ => '',
      };
      final route = isGatewayPreset(entry.key)
          ? gatewayLabel
          : _connectorAuthLabel(auth, l10n: l10n);
      final text =
          '$route ${_featuredBrand(entry.key) ?? ''} $aliases $name ${entry.key} ${defaults.url} $auth '
          '${_connectorAuthLabel(auth, l10n: l10n)}';
      if (!text.toLowerCase().contains(query)) continue;
      add(
        name,
        entry.key,
        ListTile(
          key: ValueKey('llm_service_preset_${entry.key}'),
          leading: Icon(auth == 'none' ? Icons.computer : Icons.cloud_outlined),
          selected: widget.selectedId == entry.key,
          trailing:
              widget.selectedId == entry.key ? const Icon(Icons.check) : null,
          title: ConstrainedText(name, maxLines: 1),
          subtitle: ConstrainedText(
            _needsGatewayUrl(context, entry.key)
                ? route
                : '$route · ${Uri.parse(defaults.url).authority}',
            maxLines: 1,
          ),
          onTap: () => select(entry.key),
        ),
      );
    }
    for (final provider in matches) {
      final id = provider.id;
      final value = id == custom ? 'custom-openai-endpoint' : id;
      add(
        _connectorTitle(id, l10n, subscription: !widget.allowUnavailableAuth) ??
            provider.displayName,
        id,
        _ConnectorChoiceCard(
          provider: provider,
          selectedAuth: widget.selectedId == id ? widget.selectedAuth : null,
          allowUnavailableAuth: widget.allowUnavailableAuth,
          onTap: () => select(value),
          onAuthSelected: (auth) => select('$value|$auth'),
          onAlternative: select,
        ),
      );
    }
    for (final preset in servicePresets) {
      final value = 'provider-preset:${preset.id}';
      add(
        preset.displayName,
        preset.id,
        ListTile(
          key: ValueKey('llm_service_preset_${preset.id}'),
          selected: widget.selectedId == value,
          leading: const Icon(Icons.cloud_outlined),
          title: ConstrainedText(preset.displayName, maxLines: 1),
          subtitle: ConstrainedText(
            "${_connectorAuthLabel('api_key', l10n: l10n)} · ${Uri.tryParse(preset.baseUrl)?.host ?? preset.id}",
            maxLines: 1,
          ),
          trailing: widget.selectedId == value ? const Icon(Icons.check) : null,
          onTap: () => select(value),
        ),
      );
    }
    final rows = <Widget>[];
    if (query.isNotEmpty || _selectedVendor != null) {
      final options = query.isNotEmpty
          ? groups.values.expand((items) => items).toList()
          : groups[_selectedVendor]!;
      options.sort((a, b) {
        if ((a.id == query) != (b.id == query)) {
          return a.id == query ? -1 : 1;
        }
        final order = _comparePickerText(a.name, b.name);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
      rows.addAll(options.map((item) => item.row));
    } else {
      final brands = groups.keys
          .where((name) => name != more && name != manual)
          .toList()
        ..sort(_comparePickerText);
      if (groups.containsKey(manual)) brands.add(manual);
      if (groups.containsKey(more)) brands.add(more);
      for (final vendor in brands) {
        final items = groups[vendor]!;
        if (items.length == 1) {
          rows.add(items.single.row);
          continue;
        }
        rows.add(
          ListTile(
            key: vendor == manual
                ? const ValueKey('llm_manual_website_import')
                : vendor == more
                    ? const ValueKey('llm_connector_more')
                    : ValueKey(
                        'llm_connector_company_${_connectorGroupKey(vendor)}',
                      ),
            leading: vendor == manual
                ? const Icon(Icons.file_download_outlined)
                : vendor == more
                    ? const Icon(Icons.more_horiz)
                    : _ConnectorBrandIcon(providerId: items.first.id, size: 30),
            title: ConstrainedText(
                vendor == manual
                    ? manualLabel
                    : vendor == more
                        ? moreLabel
                        : vendor,
                maxLines: 1),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              FocusScope.of(context).unfocus();
              setState(() => _selectedVendor = vendor);
            },
          ),
        );
      }
    }
    return PopScope(
      canPop: _selectedVendor == null && widget.selectedId.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selectedVendor != null) {
          setState(() => _selectedVendor = null);
        } else {
          widget.onCancel();
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                if (_selectedVendor != null)
                  BackButton(
                    key: const ValueKey('llm_connector_picker_back'),
                    onPressed: () => setState(() => _selectedVendor = null),
                  ),
                Expanded(
                  child: ConstrainedText(
                    _selectedVendor == manual
                        ? manualLabel
                        : _selectedVendor == more
                            ? moreLabel
                            : _selectedVendor ??
                                l10n?.providerSetupChooseProvider ??
                                'Choose provider',
                    maxLines: 1,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: widget.onCancel,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              key: const ValueKey('llm_connector_picker_search'),
              controller: _search,
              autofocus: MediaQuery.sizeOf(context).width >= 600,
              onChanged: (_) => setState(() => _selectedVendor = null),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hint: ConstrainedText(
                  l10n?.llmSearchProvidersAndPresets ??
                      'Search providers and presets',
                  maxLines: 1,
                ),
                border: const OutlineInputBorder(),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .clearButtonTooltip,
                        onPressed: () {
                          _search.clear();
                          setState(() => _selectedVendor = null);
                        },
                        icon: const Icon(Icons.clear),
                      ),
              ),
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Text(
                      l10n?.providerSetupNoProviders ??
                          'No providers match your search.',
                    ),
                  )
                : ListView(
                    key: query.isEmpty
                        ? PageStorageKey(_selectedVendor ?? '')
                        : ValueKey(query),
                    padding: const EdgeInsets.only(bottom: 16),
                    children: rows,
                  ),
          ),
        ],
      ),
    );
  }
}

String _connectorGroupKey(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

String _presetVendor(LlmProviderPreset preset) => switch (preset.id) {
      'alibaba' || 'alibaba-cn' => 'Alibaba Cloud',
      'bigmodel' => 'Zhipu AI',
      'byteplus' ||
      'coze' ||
      'doubao' ||
      'volcengine' ||
      'volcengine-agent-plan' ||
      'volcengine-coding-plan' =>
        'ByteDance',
      'codestral' || 'mistral' => 'Mistral',
      'iflytek' || 'sparkdesk' => 'iFlytek',
      'kilo-gateway' => 'Kilo Code',
      'ollama-cloud' => 'Ollama',
      'stepfun-cn' || 'stepfun-international' => 'StepFun',
      'v0-vercel' || 'vercel-ai-gateway' => 'Vercel',
      final id when id.startsWith('g4f-') => 'g4f.space',
      _ => preset.displayName,
    };

String? _connectorTitle(
  String id,
  AppLocalizations? l10n, {
  bool subscription = true,
}) =>
    switch (id) {
      'openai-compatibility' =>
        l10n?.llmAccountUiCustomOpenAI ?? 'Custom OpenAI compatible endpoint',
      'glm-cn' => 'GLM ${l10n?.llmCodingPlan ?? 'Coding Plan'}',
      'codex' when subscription =>
        l10n?.llmChatGptSubscription ?? 'ChatGPT subscription',
      'codex-app-server' => l10n?.llmLocalCodexCli ?? 'Local Codex CLI',
      _ => null,
    };

class _ConnectorChoiceCard extends StatelessWidget {
  final AiGatewayProviderDefinition provider;
  final String? selectedAuth;

  bool get selected => selectedAuth != null;
  final bool allowUnavailableAuth;
  final VoidCallback onTap;
  final ValueChanged<String>? onAuthSelected;
  final ValueChanged<String>? onAlternative;

  const _ConnectorChoiceCard({
    required this.provider,
    required this.selectedAuth,
    required this.allowUnavailableAuth,
    required this.onTap,
    this.onAuthSelected,
    this.onAlternative,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final visibleAuthTypes = provider.supportedAuthTypes
        .where(
            (type) => allowUnavailableAuth || offersNewAuth(provider.id, type))
        .where(
          (type) =>
              allowUnavailableAuth ||
              (!provider.authTypeLimitations.containsKey(type) &&
                  !(provider.id == 'claude' && type == 'setup_token') &&
                  !(provider.id == 'codex' && type == 'api_key')),
        )
        .toList()
      ..sort();
    final authLabel = visibleAuthTypes.map((type) {
      if (provider.authTypeLimitations.containsKey(type)) {
        final label = _connectorAuthLabel(type, l10n: l10n);
        return '$label · ${l10n?.llmAccountUiAuthUnavailable ?? 'Unavailable'}';
      }
      return _pickerAuthLabel(provider.id, type, l10n);
    }).join(' · ');
    final isDesktopLocalCli = localCliRouteAvailable(
      isWeb: kIsWeb,
      platform: Theme.of(context).platform,
    );
    final unavailableLocalProvider =
        _localCliConnectorIds.contains(provider.id) &&
            !isDesktopLocalCli &&
            !(allowUnavailableAuth && selected);
    final unavailableReason =
        unavailableLocalProvider ? _localCliUnavailableMessage(l10n) : null;
    final alternative =
        allowUnavailableAuth ? _localCliAlternative(provider.id) : null;
    final alternativeLabel = switch (provider.id) {
      'codex-app-server' => l10n?.llmSignInProvider('ChatGPT') ?? '登录 ChatGPT',
      'agy-cli' || 'gemini-cli' => 'Gemini API Key',
      'claude-cli' => 'Anthropic API Key',
      'zcode-cli' => 'Qwen Cloud Token Plan',
      'devin-cli-agentic' => 'Devin',
      'auggie' =>
        '${l10n?.llmAccountUiCustomOpenAI ?? 'OpenAI-compatible API'} · ${_connectorAuthLabel('api_key', l10n: l10n)}',
      'qoder' =>
        '${provider.displayName} ${_connectorAuthLabel('oauth', l10n: l10n)}',
      _ => '',
    };
    final disabledRouteLabels = visibleAuthTypes
        .where((type) {
          final unavailable = _localCliRouteUnavailable(
            provider.id,
            type,
            isWeb: kIsWeb,
            platform: Theme.of(context).platform,
          );
          final retainedCurrentLocalProvider = allowUnavailableAuth &&
              selected &&
              _localCliConnectorIds.contains(provider.id);
          return unavailable && !retainedCurrentLocalProvider;
        })
        .map((type) => _authLabel(type, connectorType: provider.id, l10n: l10n))
        .toList();
    final showAuth = visibleAuthTypes.isNotEmpty;
    final multiple = visibleAuthTypes.length > 1 && onAuthSelected != null;
    final tile = ListTile(
      key: ValueKey('llm_connector_choice_${provider.id}'),
      onTap: unavailableReason == null && !multiple ? onTap : null,
      selected: selected,
      selectedTileColor: colors.secondaryContainer,
      selectedColor: colors.onSecondaryContainer,
      leading: _ConnectorBrandIcon(providerId: provider.id, size: 30),
      title: ConstrainedText(
        _connectorTitle(
              provider.id,
              l10n,
              subscription: !allowUnavailableAuth,
            ) ??
            provider.displayName,
        maxLines: 1,
      ),
      isThreeLine: unavailableReason != null || disabledRouteLabels.isNotEmpty,
      subtitle: showAuth ||
              unavailableReason != null ||
              disabledRouteLabels.isNotEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showAuth) Text(authLabel),
                if (unavailableReason != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      unavailableReason,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                if (disabledRouteLabels.isNotEmpty && unavailableReason == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${disabledRouteLabels.join(', ')} · ${_localCliUnavailableMessage(l10n)}',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                if (alternative != null &&
                    alternativeLabel.isNotEmpty &&
                    (unavailableReason != null ||
                        disabledRouteLabels.isNotEmpty))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: ValueKey('llm_connector_alternative_${provider.id}'),
                      onPressed: () => onAlternative?.call(alternative),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      child: Text(
                        alternativeLabel,
                        softWrap: true,
                      ),
                    ),
                  ),
              ],
            )
          : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) const Icon(Icons.check, size: 18),
          if (multiple) const Icon(Icons.chevron_right),
        ],
      ),
    );
    if (!multiple || unavailableReason != null) return tile;
    return PopupMenuButton<String>(
      key: ValueKey('llm_connector_routes_${provider.id}'),
      position: PopupMenuPosition.under,
      tooltip:
          l10n?.llmAccountUiAuthenticationMethod ?? 'Authentication method',
      onSelected: onAuthSelected,
      itemBuilder: (context) => [
        for (final type in visibleAuthTypes)
          CheckedPopupMenuItem<String>(
            checked: selectedAuth == type,
            key: ValueKey('llm_route_$type'),
            value: type,
            enabled: !_localCliRouteUnavailable(
                  provider.id,
                  type,
                  isWeb: kIsWeb,
                  platform: Theme.of(context).platform,
                ) &&
                type != 'relay' &&
                provider.authTypeLimitations[type] == null,
            child: _localCliRouteUnavailable(
              provider.id,
              type,
              isWeb: kIsWeb,
              platform: Theme.of(context).platform,
            )
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _authLabel(
                          type,
                          connectorType: provider.id,
                          l10n: l10n,
                        ),
                      ),
                      Text(
                        _localCliUnavailableMessage(l10n),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  )
                : Text(switch ((provider.id, type)) {
                    ('openai-compatibility', 'api_key') =>
                      l10n?.mcpApiKey ?? 'API Key',
                    ('gitlab-duo', 'oauth') =>
                      l10n?.llmSignInProvider('GitLab') ?? 'GitLab OAuth',
                    ('gitlab-duo', 'pat') =>
                      '${l10n?.llmAccountUiPersonalAccessToken ?? 'Personal access token'} (PAT)',
                    _ =>
                      _authLabel(type, connectorType: provider.id, l10n: l10n),
                  }),
          ),
      ],
      child: tile,
    );
  }
}

class _AccountGuideStep extends StatelessWidget {
  final String title;
  final String body;
  final Widget? action;

  const _AccountGuideStep({
    required this.title,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 2),
              if (body.isNotEmpty) Text(body),
              if (action != null) ...[
                const SizedBox(height: 4),
                action!,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _LocalCliHelp extends StatelessWidget {
  final int number;
  final String title;
  final String currentAction;
  final String expectedResult;
  final String recovery;
  final Widget? action;

  const _LocalCliHelp({
    required this.number,
    required this.title,
    required this.currentAction,
    required this.expectedResult,
    required this.recovery,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      key: ValueKey('local_cli_guide_step_$number'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                l10n?.llmAccountUiLocalCliCurrentAction(currentAction) ??
                    'Current action: $currentAction',
              ),
              const SizedBox(height: 4),
              Text(
                l10n?.llmAccountUiLocalCliExpected(expectedResult) ??
                    'Expected: $expectedResult',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                l10n?.llmAccountUiLocalCliRecovery(recovery) ??
                    'If it fails: $recovery',
                style: theme.textTheme.bodySmall,
              ),
              if (action != null) ...[const SizedBox(height: 4), action!],
            ],
          ),
        ),
      ],
    );
  }
}

class _ConnectorBrandIcon extends StatelessWidget {
  final String providerId;
  final double size;

  const _ConnectorBrandIcon({required this.providerId, required this.size});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mark =
        switch (pairedGatewayRoutes[providerId]?.provider ?? providerId) {
      'codex' ||
      'codex-device' ||
      'codex-app-server' ||
      'openai-api' ||
      'openai-compatibility' =>
        'assets/images/providers/openai.svg',
      'claude-gateway' ||
      'claude-web' ||
      'claude' ||
      'claude-cli' =>
        'assets/images/providers/anthropic.svg',
      'deepseek' || 'deepseek-web' => 'assets/images/providers/deepseek.svg',
      'kimi' ||
      'kimi-web' ||
      'kimi-coding' ||
      'kimi-ai' ||
      'kimi.ai' ||
      'moonshot' =>
        'assets/images/providers/moonshot.svg',
      'minimax' ||
      'minimax-cn' ||
      'minimax-code' ||
      'minimax-code-cn' =>
        'assets/images/providers/minimax.svg',
      'qwen' ||
      'qwenwork' ||
      'qwenwork-enterprise' ||
      'qwen-cloud' ||
      'qwen-cloud-token-plan' =>
        'assets/images/providers/alibaba_cloud.svg',
      'ollama' => 'assets/images/providers/ollama.svg',
      'gemini-gateway' ||
      'gemini-web' ||
      'agy-cli' ||
      'gemini-cli' ||
      'antigravity' ||
      'gemini' ||
      'gemini-interactions' ||
      'aistudio' ||
      'vertex' ||
      'vertex-partner' =>
        'assets/images/providers/google.svg',
      'bedrock' || 'amazon-q' => 'assets/images/providers/amazonaws.svg',
      'xai' ||
      'grok-web' ||
      'grok-cli' ||
      'xai-oauth' =>
        'assets/images/providers/xai.svg',
      'azure-ai' ||
      'azure-openai' =>
        'assets/images/providers/microsoftazure.svg',
      _ => null,
    };
    final initials = switch (_connectorVendor(providerId, providerId)) {
      'OpenAI' => 'O',
      'Anthropic' => 'A',
      'Google' => 'G',
      'Moonshot AI' => 'K',
      'xAI' => 'X',
      final name => name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
    };
    final brandColor = switch (_connectorVendor(providerId, providerId)) {
      'OpenAI' => const Color(0xFF111827),
      'Anthropic' => const Color(0xFFD97757),
      'Google' => const Color(0xFF4285F4),
      'Amazon Web Services' => const Color(0xFFFF9900),
      'Microsoft' => const Color(0xFF0078D4),
      'DeepSeek' => const Color(0xFF4D6BFE),
      'Moonshot AI' => const Color(0xFF111827),
      'MiniMax' => const Color(0xFF8B5CF6),
      'Alibaba Cloud' => const Color(0xFFFF6A00),
      'xAI' => const Color(0xFF111827),
      final _ => theme.colorScheme.primary,
    };
    final usesDarkMarkSurface =
        mark == 'assets/images/providers/amazonaws.svg' ||
            mark == 'assets/images/providers/microsoftazure.svg' ||
            mark == 'assets/images/providers/xai.svg' ||
            mark == 'assets/images/providers/google.svg';
    final background = (providerId == 'ollama' || usesDarkMarkSurface) &&
            theme.brightness == Brightness.dark
        ? const Color(0xFFFFFFFF)
        : brandColor == const Color(0xFF111827) &&
                theme.brightness == Brightness.dark
            ? const Color(0xFFFFFFFF)
            : brandColor.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.2 : 0.1,
              );
    if (mark == null) {
      return Container(
        key: ValueKey('llm_connector_brand_icon_$providerId'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          initials,
          style: TextStyle(
            color: brandColor,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      );
    }
    final darkVariant =
        theme.brightness == Brightness.dark && mark.endsWith('/anthropic.svg');
    final asset = darkVariant ? mark.replaceFirst('.svg', '_white.svg') : mark;
    final markWidth = size * 0.72;
    final markHeight = providerId == 'claude' || providerId == 'claude-cli'
        ? markWidth * 64 / 92
        : markWidth;
    return Container(
      key: ValueKey('llm_connector_brand_icon_$providerId'),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SvgPicture.asset(
        key: ValueKey(
          'llm_connector_brand_mark_${providerId}_${darkVariant ? 'white' : 'brand'}',
        ),
        asset,
        width: markWidth,
        height: markHeight,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      ),
    );
  }
}

String _connectorVendor(String id, String displayName) {
  const vendorById = <String, String>{
    'codex': 'OpenAI',
    'codex-device': 'OpenAI',
    'codex-app-server': 'OpenAI',
    'openai-api': 'OpenAI',
    'openai-compatibility': 'OpenAI',
    'claude-cli': 'Anthropic',
    'claude': 'Anthropic',
    'antigravity': 'Google',
    'agy-cli': 'Google',
    'gemini-cli': 'Google',
    'gemini': 'Google',
    'gemini-interactions': 'Google',
    'aistudio': 'Google',
    'vertex': 'Google',
    'vertex-partner': 'Google',
    'kimi': 'Moonshot AI',
    'kimi-coding': 'Moonshot AI',
    'kimi-ai': 'Moonshot AI',
    'kimi.ai': 'Moonshot AI',
    'moonshot': 'Moonshot AI',
    'xai': 'xAI',
    'grok-cli': 'xAI',
    'xai-oauth': 'xAI',
    'minimax': 'MiniMax',
    'minimax-cn': 'MiniMax',
    'minimax-code': 'MiniMax',
    'minimax-code-cn': 'MiniMax',
    'qwen': 'Alibaba Cloud',
    'qwen-cloud': 'Alibaba Cloud',
    'qwen-cloud-token-plan': 'Alibaba Cloud',
    'opencode-go': 'OpenCode',
    'opencode-zen': 'OpenCode',
    'cline': 'Cline',
    'clinepass': 'Cline',
    'codebuddy-cn': 'Tencent',
    'codebuddy-intl': 'Tencent',
    'workbuddy': 'Tencent',
    'trae': 'ByteDance',
    'doubao': 'ByteDance',
    'meta': 'Meta',
    'muse-code': 'Meta',
    'command-code': 'Command Code',
    'kilocode': 'Kilo Code',
    'qoder': 'Qoder',
    'aihorde': 'AI Horde',
    'uncloseai': 'UncloseAI',
    'deepseek': 'DeepSeek',
    'glm': 'Zhipu AI',
    'glm-cn': 'Zhipu AI',
    'bedrock': 'Amazon Web Services',
    'amazon-q': 'Amazon Web Services',
    'azure-ai': 'Microsoft',
    'azure-openai': 'Microsoft',
    'github': 'GitHub',
    'ghe-copilot': 'GitHub',
    'gitlab-duo': 'GitLab',
    'ollama': 'Ollama',
    'cloudflare-ai': 'Cloudflare',
    'cursor': 'Cursor',
    'devin': 'Devin',
    'devin-cli-agentic': 'Devin',
    'zcode-cli': 'ZCode',
    'auggie': 'Auggie',
    'zed-hosted': 'Zed',
    'openference': 'Openference',
    'openference-api': 'Openference',
    'clova-studio': 'Naver',
    'oneminai': '1min.AI',
  };
  if (vendorById[id] case final vendor?) return vendor;
  final normalized = displayName.trim();
  final words = normalized.split(RegExp(r'\s+'));
  return words.isEmpty ? normalized : words.first;
}

int _comparePickerText(String a, String b) {
  final caseInsensitiveOrder = a.toLowerCase().compareTo(b.toLowerCase());
  return caseInsensitiveOrder != 0 ? caseInsensitiveOrder : a.compareTo(b);
}

String _oauthProviderName(String connectorType) => switch (connectorType) {
      'codex' => 'ChatGPT',
      'gemini' || 'aistudio' => 'Google',
      'gitlab-duo' => 'GitLab Duo',
      'openference' => 'Openference',
      'cline' => 'Cline',
      'clinepass' => 'Cline Pass',
      'qoder' => 'Qoder',
      'devin' => 'Devin',
      'zed-hosted' => 'Zed',
      final other => other,
    };

String _deviceAuthorizationProviderName(String connectorType) =>
    switch (connectorType) {
      'github' => 'GitHub Copilot',
      'kimi-coding' => 'Kimi Code CLI',
      'ghe-copilot' => 'GitHub Enterprise Copilot',
      'grok-cli' => 'Grok Build',
      'xai-oauth' => 'xAI API',
      'codebuddy-cn' => 'CodeBuddy',
      'codebuddy-intl' => 'CodeBuddy International',
      'workbuddy' => 'WorkBuddy',
      'qwenwork' => 'QwenWork',
      'qwenwork-enterprise' => 'QwenWork Enterprise',
      'minimax-code' => 'MiniMax Code',
      'minimax-code-cn' => 'MiniMax Code CN',
      'amazon-q' => 'AWS Builder ID',
      'codex-device' => 'Codex',
      'inf-code' => 'Inf Code',
      'freebuff' => 'Freebuff',
      'mistral-vibe' => 'Mistral Vibe',
      'megabrain' => 'MegaBrain API · mb-auto/free',
      'kilocode' => 'Kilo Code',
      'muse-code' => 'Meta Muse Code',
      final other => other,
    };

String _connectorAuthLabel(String type, {AppLocalizations? l10n}) =>
    switch (type) {
      'api_key' => l10n?.mcpApiKey ?? 'API key',
      'cookie' => 'Cookie',
      'oauth' => 'OAuth',
      'setup_token' => l10n?.llmAccountUiSetupToken ?? 'Setup token',
      'session_token' => l10n?.llmAccountUiSessionToken ?? 'Session token',
      'cli_session' => l10n?.llmAccountUiOfficialDevin ?? 'CLI session',
      'aws_credentials' => l10n?.llmAccountUiAWSAccess ?? 'AWS credentials',
      'aws_credential_chain' =>
        l10n?.llmAccountUiAWSDefault ?? 'AWS credential chain',
      'service_account' => l10n?.llmAccountUiGoogleService ?? 'Service account',
      'pat' => l10n?.llmAccountUiPersonalAccessToken ?? 'Personal access token',
      'none' => l10n?.llmAccountUiNoCertification ?? 'No authentication',
      'relay' => l10n?.llmAccountUiLegacyAI ?? 'Relay',
      final other => other,
    };

class _CliSignIn extends StatefulWidget {
  const _CliSignIn({
    required super.key,
    required this.route,
    required this.guide,
    required this.check,
  });

  final String route;
  final String guide;
  final Future<void> Function()? check;

  @override
  State<_CliSignIn> createState() => _CliSignInState();
}

class _CliSignInState extends State<_CliSignIn> {
  CancelToken? _pending;
  bool _login = false;
  bool? _ready;
  bool _help = false;
  String? _manualCommand;

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _run(bool login) async {
    if (_pending != null) return;
    final token = CancelToken();
    setState(() {
      _pending = token;
      _login = login;
      _ready = null;
    });
    var ready = false;
    try {
      const claude = ClaudeCliService();
      const google = GoogleCliService();
      if (!login && widget.check != null) {
        await widget.check!();
        ready = true;
      } else if (widget.route == 'claude-cli') {
        ready = await (login ? claude.login(token) : claude.signedIn(token));
      } else if (widget.route == 'agy-cli') {
        ready = await (login ? google.login(token) : google.signedIn(token));
      } else {
        await google.checkInstallation();
        ready = true;
      }
    } catch (_) {
      // Do not surface raw process errors.
    }
    if (!mounted) return;
    setState(() {
      _pending = null;
      _ready = token.isCancelled ? null : ready;
    });
  }

  Future<void> _copy() async {
    final command = Platform.isWindows
        ? r'$root = $env:USERPROFILE; $env:USERPROFILE = "$root\.stroom-gemini"; $env:HOME = $env:USERPROFILE; $env:NO_BROWSER = "true"; & "$root\.local\bin\node.exe" "$root\.stroom-gemini\node_modules\@google\gemini-cli\bundle\gemini.js"'
        : r'HOME="$HOME/.stroom-gemini" NO_BROWSER=true "$HOME/.local/bin/node" "$HOME/.stroom-gemini/node_modules/@google/gemini-cli/bundle/gemini.js"';
    try {
      await Clipboard.setData(ClipboardData(text: command));
    } catch (_) {
      if (mounted) setState(() => _manualCommand = command);
      return;
    }
    if (!mounted) return;
    if (_manualCommand != null) setState(() => _manualCommand = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)?.llmCliCopied ?? '命令已复制'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (kIsWeb ||
        !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return Text(l?.llmCliDesktop ?? '本地 CLI 登录仅支持桌面端。');
    }
    final claude = widget.route == 'claude-cli';
    final gemini = widget.route == 'gemini-cli';
    final name = gemini ? 'Gemini' : 'Antigravity';
    final busy = _pending != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.guide),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (gemini)
              FilledButton(
                onPressed: busy ? null : _copy,
                child: Text(l?.llmCliCopy ?? '复制登录命令'),
              )
            else if (busy && _login)
              OutlinedButton(
                onPressed: () => _pending?.cancel(),
                child: Text(l?.llmCliCancel ?? '取消登录'),
              )
            else
              FilledButton(
                onPressed: busy ? null : () => _run(true),
                child: Text(l?.llmCliLogin ?? '通过浏览器登录'),
              ),
            OutlinedButton(
              onPressed: busy ? null : () => _run(false),
              child: Text(
                claude
                    ? l?.llmClaudeCliCheck ?? '检查 Claude Code 登录状态'
                    : l?.llmTestLocalCli(name) ?? '检查本地 $name CLI',
              ),
            ),
            if (gemini)
              TextButton(
                onPressed: () => setState(() => _help = !_help),
                child: Text(l?.llmCliHelp ?? '查看设置步骤'),
              ),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (_ready != null || busy)
          Semantics(
            liveRegion: true,
            child: Text(
              busy
                  ? _login
                      ? l?.llmCliWaiting ?? '请在浏览器中完成登录…'
                      : !claude
                          ? l?.notificationSettingsChecking ?? '正在检查…'
                          : l?.llmClaudeCliChecking ?? '正在检查 Claude Code 登录状态…'
                  : !_ready!
                      ? l?.llmCliFailed ?? '请检查官方程序安装位置和登录状态后重试。'
                      : claude
                          ? l?.llmClaudeCliReady ?? 'Claude Code 已登录。'
                          : gemini
                              ? l?.llmCliReady(name) ?? '$name CLI 已安装并可运行。'
                              : l?.llmCliSuccess ?? '已登录。保存账号即可使用。',
              style: _ready == false
                  ? TextStyle(color: Theme.of(context).colorScheme.error)
                  : null,
            ),
          ),
        if (_manualCommand != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              l?.batchRunCopyFailed ?? '复制失败，请重试。',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          SelectableText(_manualCommand!),
        ],
        if (_help)
          Text(
            l?.llmCliSteps ??
                '安装 Node 24 和 Gemini CLI 0.74.0。打开新终端，粘贴命令，选择 Login with Google。',
          ),
      ],
    );
  }
}
