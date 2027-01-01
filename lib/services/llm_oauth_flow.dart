import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'google_desktop_clients.dart';

/// Whether this OAuth flow can use the app's embedded browser. OpenAI SIWC and
/// Google Desktop OAuth require a system-managed tab or browser. Device grants and native
/// provider integrations have their own dedicated UX.
bool canUseInAppOAuthBrowser(String connectorType) => const {
      'devin',
      'qoder',
      'gitlab-duo',
      'openference',
      'cline',
      'clinepass',
    }.contains(connectorType);

/// Provider OAuth admission is based on a public third-party inference flow,
/// not on an official CLI's private session format.
class LlmOAuthProviderPolicy {
  final String providerId;
  final bool supported;
  final String? reason;

  const LlmOAuthProviderPolicy._({
    required this.providerId,
    required this.supported,
    this.reason,
  });

  static const _policies = <String, LlmOAuthProviderPolicy>{
    'amazon-q': LlmOAuthProviderPolicy._(
      providerId: 'amazon-q',
      supported: true,
    ),
    'codex': LlmOAuthProviderPolicy._(providerId: 'codex', supported: true),
    'gemini': LlmOAuthProviderPolicy._(providerId: 'gemini', supported: true),
    'aistudio': LlmOAuthProviderPolicy._(
      providerId: 'aistudio',
      supported: true,
    ),
    'claude': LlmOAuthProviderPolicy._(
      providerId: 'claude',
      supported: false,
      reason:
          'Anthropic does not permit third-party applications to use Claude subscription credentials. Use a Claude Console API key instead.',
    ),
    'antigravity': LlmOAuthProviderPolicy._(
      providerId: 'antigravity',
      supported: false,
      reason:
          'No public third-party OAuth client and model-inference API contract is documented for Antigravity.',
    ),
    'xai': LlmOAuthProviderPolicy._(
      providerId: 'xai',
      supported: false,
      reason:
          'The native xAI API-key connector does not accept OAuth accounts.',
    ),
    'grok-cli': LlmOAuthProviderPolicy._(
      providerId: 'grok-cli',
      supported: true,
    ),
    'xai-oauth': LlmOAuthProviderPolicy._(
      providerId: 'xai-oauth',
      supported: true,
    ),
    'muse-code': LlmOAuthProviderPolicy._(
      providerId: 'muse-code',
      supported: true,
    ),
    'cursor': LlmOAuthProviderPolicy._(providerId: 'cursor', supported: true),
    'codebuddy-cn': LlmOAuthProviderPolicy._(
      providerId: 'codebuddy-cn',
      supported: true,
    ),
    'codebuddy-intl': LlmOAuthProviderPolicy._(
      providerId: 'codebuddy-intl',
      supported: true,
    ),
    'workbuddy': LlmOAuthProviderPolicy._(
      providerId: 'workbuddy',
      supported: true,
    ),
    'openference': LlmOAuthProviderPolicy._(
      providerId: 'openference',
      supported: true,
    ),
    'qoder': LlmOAuthProviderPolicy._(providerId: 'qoder', supported: true),
    'qwenwork':
        LlmOAuthProviderPolicy._(providerId: 'qwenwork', supported: true),
    'qwenwork-enterprise': LlmOAuthProviderPolicy._(
        providerId: 'qwenwork-enterprise', supported: true),
    'codex-device':
        LlmOAuthProviderPolicy._(providerId: 'codex-device', supported: true),
    'inf-code':
        LlmOAuthProviderPolicy._(providerId: 'inf-code', supported: true),
    'freebuff':
        LlmOAuthProviderPolicy._(providerId: 'freebuff', supported: true),
    'minimax-code':
        LlmOAuthProviderPolicy._(providerId: 'minimax-code', supported: true),
    'minimax-code-cn': LlmOAuthProviderPolicy._(
        providerId: 'minimax-code-cn', supported: true),
    'mistral-vibe':
        LlmOAuthProviderPolicy._(providerId: 'mistral-vibe', supported: true),
    'megabrain':
        LlmOAuthProviderPolicy._(providerId: 'megabrain', supported: true),
    'kilocode': LlmOAuthProviderPolicy._(
      providerId: 'kilocode',
      supported: true,
    ),
    'devin': LlmOAuthProviderPolicy._(providerId: 'devin', supported: true),
    'cline': LlmOAuthProviderPolicy._(providerId: 'cline', supported: true),
    'clinepass': LlmOAuthProviderPolicy._(
      providerId: 'clinepass',
      supported: true,
    ),
    'github': LlmOAuthProviderPolicy._(providerId: 'github', supported: true),
    'zed-hosted': LlmOAuthProviderPolicy._(
      providerId: 'zed-hosted',
      supported: true,
    ),
    'ghe-copilot': LlmOAuthProviderPolicy._(
      providerId: 'ghe-copilot',
      supported: true,
    ),
    'gitlab-duo': LlmOAuthProviderPolicy._(
      providerId: 'gitlab-duo',
      supported: true,
    ),
    'kimi': LlmOAuthProviderPolicy._(
      providerId: 'kimi',
      supported: false,
      reason:
          'Kimi Code CLI sign-in is not documented as a third-party inference authorization; the public model API uses API keys.',
    ),
    'kimi-ai': LlmOAuthProviderPolicy._(
      providerId: 'kimi-ai',
      supported: false,
      reason:
          'Kimi Code CLI sign-in is not documented as a third-party inference authorization; the public model API uses API keys.',
    ),
    'kimi.ai': LlmOAuthProviderPolicy._(
      providerId: 'kimi.ai',
      supported: false,
      reason:
          'Kimi Code CLI sign-in is not documented as a third-party inference authorization; the public model API uses API keys.',
    ),
    'kimi-coding': LlmOAuthProviderPolicy._(
      providerId: 'kimi-coding',
      supported: true,
    ),
    'google-code-assist': LlmOAuthProviderPolicy._(
      providerId: 'google-code-assist',
      supported: false,
      reason:
          'Code Assist is a separate Google service and no public third-party model-inference OAuth contract is configured here.',
    ),
  };

  static LlmOAuthProviderPolicy forProvider(String providerId) =>
      _policies[providerId.trim().toLowerCase()] ??
      LlmOAuthProviderPolicy._(
        providerId: providerId.trim().toLowerCase(),
        supported: false,
        reason: 'No public third-party OAuth inference flow is registered.',
      );
}

/// PKCE state for Cursor's short-lived deep-control login. The verifier stays
/// in the authorization object and is never included in the browser URL.
class LlmCursorOAuthSession {
  static const lifetime = Duration(minutes: 15);

  final String uuid;
  final String _verifier;
  final Uri authorizationUri;
  final DateTime expiresAt;

  String get verifier => _verifier;

  LlmCursorOAuthSession._({
    required this.uuid,
    required String verifier,
    required this.authorizationUri,
    required this.expiresAt,
  }) : _verifier = verifier;

  factory LlmCursorOAuthSession.create({
    DateTime? now,
    String? uuid,
    String? verifier,
  }) {
    final resolvedVerifier = verifier ?? _securePkceValue();
    final resolvedUuid = uuid ?? const Uuid().v4();
    if (resolvedVerifier.length < 43 ||
        resolvedVerifier.length > 128 ||
        resolvedUuid.isEmpty) {
      throw const LlmOAuthFlowException();
    }
    final challenge = base64Url
        .encode(sha256.convert(utf8.encode(resolvedVerifier)).bytes)
        .replaceAll('=', '');
    final uri = Uri.https('cursor.com', '/loginDeepControl', {
      'challenge': challenge,
      'uuid': resolvedUuid,
      'mode': 'login',
      'redirectTarget': 'cli',
    });
    return LlmCursorOAuthSession._(
      uuid: resolvedUuid,
      verifier: resolvedVerifier,
      authorizationUri: uri,
      expiresAt: (now ?? DateTime.now()).add(lifetime),
    );
  }

  bool isExpired([DateTime? now]) =>
      !(now ?? DateTime.now()).isBefore(expiresAt);
}

String _securePkceValue() {
  final random = Random.secure();
  return base64Url
      .encode(List<int>.generate(32, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

class LlmOAuthFlowException implements Exception {
  const LlmOAuthFlowException();

  @override
  String toString() => 'OAuth authorization could not be completed.';
}

class LlmOAuthCallbackResult {
  final String code;
  final String? clientId;
  final String? scope;

  const LlmOAuthCallbackResult({
    required this.code,
    required this.clientId,
    this.scope,
  });
}

/// Verification details returned by Kimi Code's device authorization grant.
/// The device code remains in memory and is never surfaced by this object.
class LlmKimiDeviceCode {
  final String _deviceCode;
  final String userCode;
  final Uri verificationUri;
  final Uri verificationUriComplete;
  final Duration expiresIn;
  final Duration interval;

  /// Opaque value passed only to the Kimi token-poll request.
  String get deviceCode => _deviceCode;

  factory LlmKimiDeviceCode.fromOAuthResponse({
    required String deviceCode,
    required String userCode,
    required Uri verificationUri,
    required Uri verificationUriComplete,
    required Duration expiresIn,
    required Duration interval,
  }) =>
      LlmKimiDeviceCode._(
        deviceCode: deviceCode,
        userCode: userCode,
        verificationUri: verificationUri,
        verificationUriComplete: verificationUriComplete,
        expiresIn: expiresIn,
        interval: interval,
      );

  const LlmKimiDeviceCode._({
    required String deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.expiresIn,
    required this.interval,
  }) : _deviceCode = deviceCode;
}

/// GitHub device authorization details. The device code is intentionally
/// omitted from diagnostics and is retained only while polling in memory.
class LlmGithubDeviceCode {
  final String _deviceCode;
  final String connectorType;
  final Uri verificationUri;
  final Uri verificationUriComplete;
  final bool hasCompleteVerificationUri;
  final String userCode;
  final Duration expiresIn;
  final Duration interval;

  Uri get authorizationUri => verificationUriComplete;

  String get deviceCode => _deviceCode;

  const LlmGithubDeviceCode._({
    required String deviceCode,
    required this.connectorType,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.hasCompleteVerificationUri,
    required this.userCode,
    required this.expiresIn,
    required this.interval,
  }) : _deviceCode = deviceCode;

  factory LlmGithubDeviceCode.fromOAuthResponse({
    required String deviceCode,
    required String connectorType,
    required Uri verificationUri,
    Uri? verificationUriComplete,
    bool? hasCompleteVerificationUri,
    required String userCode,
    required Duration expiresIn,
    required Duration interval,
  }) {
    final complete = verificationUriComplete ?? verificationUri;
    if (deviceCode.trim().isEmpty ||
        userCode.trim().isEmpty ||
        !{'github', 'ghe-copilot'}.contains(connectorType) ||
        verificationUri.scheme != 'https' ||
        verificationUri.userInfo.isNotEmpty ||
        complete.scheme != 'https' ||
        complete.userInfo.isNotEmpty ||
        expiresIn <= Duration.zero ||
        interval.isNegative) {
      throw const LlmOAuthFlowException();
    }
    return LlmGithubDeviceCode._(
      deviceCode: deviceCode,
      connectorType: connectorType,
      verificationUri: verificationUri,
      verificationUriComplete: complete,
      hasCompleteVerificationUri:
          hasCompleteVerificationUri ?? verificationUriComplete != null,
      userCode: userCode,
      expiresIn: expiresIn,
      interval: interval,
    );
  }

  @override
  String toString() => 'LlmGithubDeviceCode(connectorType: $connectorType, '
      'userCode: $userCode, expiresIn: $expiresIn)';
}

/// Verification details from Kilo's custom device-code flow. The device code
/// is kept out of UI-facing account data and is never persisted.
class LlmKiloDeviceCode {
  final String _deviceCode;
  final String userCode;
  final Uri verificationUri;
  final Uri verificationUriComplete;
  final Duration interval;

  String get deviceCode => _deviceCode;

  const LlmKiloDeviceCode._({
    required String deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.interval,
  }) : _deviceCode = deviceCode;

  factory LlmKiloDeviceCode.fromResponse({
    required String deviceCode,
    required String userCode,
    required Uri verificationUri,
    required Uri verificationUriComplete,
    required Duration interval,
  }) =>
      LlmKiloDeviceCode._(
        deviceCode: deviceCode,
        userCode: userCode,
        verificationUri: verificationUri,
        verificationUriComplete: verificationUriComplete,
        interval: interval,
      );
}

/// Secret device state for the Tencent desktop CLI authorization flow.
class LlmTencentDeviceCode {
  final String _deviceCode;
  final String userCode;
  final Uri verificationUri;
  final Uri verificationUriComplete;
  final Duration expiresIn;
  final Duration interval;

  String get deviceCode => _deviceCode;

  const LlmTencentDeviceCode._({
    required String deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.expiresIn,
    required this.interval,
  }) : _deviceCode = deviceCode;

  factory LlmTencentDeviceCode.fromResponse({
    required String deviceCode,
    required String userCode,
    required Uri verificationUri,
    required Uri verificationUriComplete,
    required Duration expiresIn,
    required Duration interval,
  }) =>
      LlmTencentDeviceCode._(
        deviceCode: deviceCode,
        userCode: userCode,
        verificationUri: verificationUri,
        verificationUriComplete: verificationUriComplete,
        expiresIn: expiresIn,
        interval: interval,
      );
}

/// Verification details returned by Meta Muse's device authorization grant.
/// The device code is kept out of UI-facing account data.
class LlmMetaMuseDeviceCode {
  final String _deviceCode;
  final String userCode;
  final Uri verificationUri;
  final Uri verificationUriComplete;
  final Duration expiresIn;
  final Duration interval;

  String get deviceCode => _deviceCode;

  const LlmMetaMuseDeviceCode._({
    required String deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.expiresIn,
    required this.interval,
  }) : _deviceCode = deviceCode;

  factory LlmMetaMuseDeviceCode.fromOAuthResponse({
    required String deviceCode,
    required String userCode,
    required Uri verificationUri,
    required Uri verificationUriComplete,
    required Duration expiresIn,
    required Duration interval,
  }) =>
      LlmMetaMuseDeviceCode._(
        deviceCode: deviceCode,
        userCode: userCode,
        verificationUri: verificationUri,
        verificationUriComplete: verificationUriComplete,
        expiresIn: expiresIn,
        interval: interval,
      );
}

/// Device authorization returned by xAI's public OIDC device grant.
class LlmXaiDeviceCode {
  final String _deviceCode;
  final String tokenEndpoint;
  final String issuer;
  final Uri jwksUri;
  final String scope;
  final String userCode;
  final Uri verificationUri;
  final Uri verificationUriComplete;
  final Duration expiresIn;
  final Duration interval;

  String get deviceCode => _deviceCode;

  const LlmXaiDeviceCode._({
    required String deviceCode,
    required this.tokenEndpoint,
    required this.issuer,
    required this.jwksUri,
    required this.scope,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.expiresIn,
    required this.interval,
  }) : _deviceCode = deviceCode;

  factory LlmXaiDeviceCode.fromOAuthResponse({
    required String deviceCode,
    required String tokenEndpoint,
    required String issuer,
    required Uri jwksUri,
    required String scope,
    required String userCode,
    required Uri verificationUri,
    required Uri verificationUriComplete,
    required Duration expiresIn,
    required Duration interval,
  }) =>
      LlmXaiDeviceCode._(
        deviceCode: deviceCode,
        tokenEndpoint: tokenEndpoint,
        issuer: issuer,
        jwksUri: jwksUri,
        scope: scope,
        userCode: userCode,
        verificationUri: verificationUri,
        verificationUriComplete: verificationUriComplete,
        expiresIn: expiresIn,
        interval: interval,
      );
}

/// One-use OAuth authorization attempt. The state, nonce and verifier live in
/// memory until the matching loopback response is consumed.
class LlmOAuthAuthorizationAttempt {
  static const kimiCodeClientId = '17e5f671-d194-4dfb-9706-5516cb48c098';
  static const openferenceClientId = 'omniroute';
  static const openferenceScope =
      'openid profile email model:invoke offline_access';
  static const openAiIssuer = 'https://auth.openai.com';
  static const openAiResource = 'https://api.openai.com/v1';
  static const openAiDynamicClientId = 'dynamic_agent_client';
  static const openAiTokenEndpoint =
      'https://auth.openai.com/api/accounts/oauth/token';
  static const claudeCodeClientId = '9d1c250a-e61b-44d9-88ed-5944d1962f5e';
  static const claudeCodeTokenEndpoint =
      'https://platform.claude.com/v1/oauth/token';
  static const claudeCodeScope =
      'user:profile user:inference user:sessions:claude_code '
      'user:mcp_servers user:file_upload';
  static const geminiTokenEndpoint = 'https://oauth2.googleapis.com/token';
  static const geminiScope = 'https://www.googleapis.com/auth/cloud-platform '
      'https://www.googleapis.com/auth/generative-language.retriever';

  final Uri redirectUri;
  final Uri authorizationUri;
  final String state;
  final String nonce;
  final String codeVerifier;
  final String? existingClientId;
  final bool isOpenAiRegistration;
  final bool _isClaudeCode;
  final bool _isDevin;
  final bool _isQoder;
  final bool _isCline;
  var _consumed = false;

  LlmOAuthAuthorizationAttempt._({
    required this.redirectUri,
    required this.authorizationUri,
    required this.state,
    required this.nonce,
    required this.codeVerifier,
    required this.existingClientId,
    required this.isOpenAiRegistration,
    bool isClaudeCode = false,
    bool isDevin = false,
    bool isQoder = false,
    bool isCline = false,
  })  : _isClaudeCode = isClaudeCode,
        _isDevin = isDevin,
        _isQoder = isQoder,
        _isCline = isCline;

  /// Only for installed app registrations that permit personal inference.
  /// Web requires a registered web redirect and a separate CORS contract.
  factory LlmOAuthAuthorizationAttempt.personal({
    required Uri redirectUri,
    required Uri endpoint,
    required String clientId,
    required String scope,
  }) {
    if (clientId == claudeCodeClientId &&
        endpoint == Uri.https('claude.ai', '/oauth/authorize')) {
      return LlmOAuthAuthorizationAttempt._claude(redirectUri, scope);
    }
    return LlmOAuthAuthorizationAttempt.nativePkce(
      redirectUri: redirectUri,
      endpoint: endpoint,
      clientId: clientId,
      scope: scope,
    );
  }

  factory LlmOAuthAuthorizationAttempt.nativePkce({
    required Uri redirectUri,
    required Uri endpoint,
    required String clientId,
    required String scope,
  }) {
    if (clientId == GoogleDesktopClients.ultraId &&
        endpoint == Uri.https('accounts.google.com', '/o/oauth2/v2/auth') &&
        scope.split(' ').contains(
            'https://www.googleapis.com/auth/generative-language.peruserquota')) {
      _validateLoopbackRedirect(
          redirectUri, GoogleDesktopClients.ultraCallbackPath,
          port: GoogleDesktopClients.ultraCallbackPort);
    } else if (endpoint ==
            Uri.https('accounts.google.com', '/o/oauth2/v2/auth') &&
        scope
            .split(' ')
            .contains('https://www.googleapis.com/auth/cloud-platform') &&
        redirectUri.path != '/auth/callback') {
      if (scope.split(' ').contains('https://www.googleapis.com/auth/cclog')) {
        _validateLoopbackRedirect(redirectUri, '/oauth-callback',
            host: 'localhost', port: 51121);
      } else {
        _validateLoopbackRedirect(redirectUri, '/oauth2callback');
      }
    } else {
      _validateLoopbackRedirect(redirectUri, '/auth/callback');
    }
    if (endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasQuery ||
        endpoint.hasFragment ||
        clientId.trim().isEmpty ||
        scope.trim().isEmpty) {
      throw const LlmOAuthFlowException();
    }
    final state = _secureValue();
    final verifier = _secureValue();
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: endpoint.replace(queryParameters: {
        if (endpoint.toString() ==
            'https://accounts.google.com/o/oauth2/v2/auth') ...{
          'access_type': 'offline',
          'prompt': 'consent',
        },
        'response_type': 'code',
        'client_id': clientId,
        'scope': scope,
        'redirect_uri': redirectUri.toString(),
        'state': state,
        'code_challenge_method': 'S256',
        'code_challenge': _challenge(verifier),
      }),
      existingClientId: clientId,
      isOpenAiRegistration: false,
      state: state,
      nonce: '',
      codeVerifier: verifier,
    );
  }

  factory LlmOAuthAuthorizationAttempt.openAiChatGpt({
    required Uri redirectUri,
    required String hostId,
    String? existingClientId,
    String? idTokenHint,
    String? loginHint,
  }) {
    _validateLoopbackRedirect(redirectUri, '/auth/callback');
    if (hostId.trim().isEmpty ||
        (existingClientId != null && existingClientId.trim().isEmpty) ||
        (existingClientId == openAiDynamicClientId)) {
      throw const LlmOAuthFlowException();
    }
    final state = _secureValue();
    final nonce = _secureValue();
    final verifier = _secureValue();
    final query = <String, String>{
      'client_id': existingClientId ?? openAiDynamicClientId,
      if (existingClientId == null) 'agent_name_hint': 'Stroom',
      'ext_agent_host_id': hostId,
      'response_type': 'code',
      'redirect_uri': redirectUri.toString(),
      'scope':
          'openid profile email offline_access resource.invoke chatgpt.tokens.use.direct',
      'resource': openAiResource,
      'state': state,
      'nonce': nonce,
      'code_challenge_method': 'S256',
      'code_challenge': _challenge(verifier),
      if (existingClientId != null && idTokenHint != null)
        'id_token_hint': idTokenHint,
      if (existingClientId != null && loginHint != null)
        'login_hint': loginHint,
    };
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: Uri.https(
        'auth.openai.com',
        '/api/accounts/authorize',
        query,
      ),
      state: state,
      nonce: nonce,
      codeVerifier: verifier,
      existingClientId: existingClientId,
      isOpenAiRegistration: true,
    );
  }

  factory LlmOAuthAuthorizationAttempt.geminiDeveloperApi({
    required Uri redirectUri,
    required String clientId,
  }) {
    _validateLoopbackRedirect(redirectUri, '');
    final normalizedClientId = clientId.trim();
    if (normalizedClientId.isEmpty) throw const LlmOAuthFlowException();
    final state = _secureValue();
    final nonce = _secureValue();
    final verifier = _secureValue();
    final query = <String, String>{
      'client_id': normalizedClientId,
      'redirect_uri': redirectUri.toString(),
      'response_type': 'code',
      'scope': geminiScope,
      'access_type': 'offline',
      'prompt': 'consent',
      'state': state,
      'code_challenge_method': 'S256',
      'code_challenge': _challenge(verifier),
    };
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: Uri.https(
        'accounts.google.com',
        '/o/oauth2/v2/auth',
        query,
      ),
      state: state,
      nonce: nonce,
      codeVerifier: verifier,
      existingClientId: normalizedClientId,
      isOpenAiRegistration: false,
    );
  }

  factory LlmOAuthAuthorizationAttempt.claudeCode({required Uri redirectUri}) =>
      LlmOAuthAuthorizationAttempt._claude(redirectUri, claudeCodeScope);

  factory LlmOAuthAuthorizationAttempt._claude(Uri redirectUri, String scope) {
    _validateLoopbackRedirect(
      redirectUri,
      '/callback',
      host: 'localhost',
      port: 54545,
    );
    final state = _secureValue();
    final verifier = _secureValue();
    final query = <String, String>{
      'code': 'true',
      'client_id': claudeCodeClientId,
      'response_type': 'code',
      'redirect_uri': redirectUri.toString(),
      'scope': scope,
      'code_challenge_method': 'S256',
      'code_challenge': _challenge(verifier),
      'state': state,
    };
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: Uri.https('claude.ai', '/oauth/authorize', query),
      state: state,
      nonce: '',
      codeVerifier: verifier,
      existingClientId: claudeCodeClientId,
      isOpenAiRegistration: false,
      isClaudeCode: true,
    );
  }

  /// Devin's CLI OAuth contract is PKCE based and has no public client ID.
  factory LlmOAuthAuthorizationAttempt.devin({required Uri redirectUri}) {
    _validateLoopbackRedirect(redirectUri, '/callback');
    final state = _secureValue();
    final verifier = _secureValue();
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: Uri.https('app.devin.ai', '/auth/cli/continue', {
        'redirect_uri': redirectUri.toString(),
        'state': state,
        'prompt': 'select_account',
        'code_challenge': _challenge(verifier),
        'code_challenge_method': 'S256',
      }),
      state: state,
      nonce: '',
      codeVerifier: verifier,
      existingClientId: null,
      isOpenAiRegistration: false,
      isDevin: true,
    );
  }

  /// Openference's public installed-app flow uses a fixed-port loopback
  /// callback and PKCE S256. The client id is public and is not a secret.
  factory LlmOAuthAuthorizationAttempt.openference({required Uri redirectUri}) {
    _validateLoopbackRedirect(redirectUri, '/callback', port: 56123);
    final state = _secureValue();
    final verifier = _secureValue();
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: Uri.https('openference.com', '/app/oauth/authorize', {
        'response_type': 'code',
        'client_id': openferenceClientId,
        'redirect_uri': redirectUri.toString(),
        'scope': openferenceScope,
        'code_challenge': _challenge(verifier),
        'code_challenge_method': 'S256',
        'state': state,
      }),
      state: state,
      nonce: '',
      codeVerifier: verifier,
      existingClientId: openferenceClientId,
      isOpenAiRegistration: false,
    );
  }

  /// Cline's WorkOS flow returns its token bundle in the authorization code.
  /// The source accepts caller-supplied callback paths, so bind each attempt to
  /// a fresh loopback path nonce without adding an unsupported query field.
  static String newClineCallbackPath() => '/auth/callback/${_secureValue()}';

  factory LlmOAuthAuthorizationAttempt.cline({required Uri redirectUri}) {
    final pathNonce = _clineCallbackPathNonce(redirectUri.path);
    _validateLoopbackRedirect(redirectUri, redirectUri.path);
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: Uri.https('api.cline.bot', '/api/v1/auth/authorize', {
        'client_type': 'extension',
        'callback_url': redirectUri.toString(),
        'redirect_uri': redirectUri.toString(),
      }),
      state: pathNonce,
      nonce: '',
      codeVerifier: '',
      existingClientId: null,
      isOpenAiRegistration: false,
      isCline: true,
    );
  }

  /// Qoder's administrator-configured authorization-code flow has no PKCE
  /// contract. Its source uses these fixed phone-login parameters and the
  /// app's validated loopback redirect plus one-use state.
  factory LlmOAuthAuthorizationAttempt.qoder({
    required Uri redirectUri,
    required String authorizeUrl,
    required String clientId,
  }) {
    _validateLoopbackRedirect(redirectUri, '/auth/callback');
    final normalizedClientId = clientId.trim();
    final authorizationEndpoint = validateQoderOAuthEndpoint(authorizeUrl);
    if (normalizedClientId.isEmpty) throw const LlmOAuthFlowException();
    final state = _secureValue();
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri: authorizationEndpoint.replace(
        queryParameters: {
          'loginMethod': 'phone',
          'type': 'phone',
          'redirect': redirectUri.toString(),
          'state': state,
          'client_id': normalizedClientId,
        },
      ),
      state: state,
      nonce: '',
      codeVerifier: '',
      existingClientId: normalizedClientId,
      isOpenAiRegistration: false,
      isQoder: true,
    );
  }

  /// GitLab Duo requires a separately registered PKCE OAuth application.
  factory LlmOAuthAuthorizationAttempt.gitlabDuo({
    required Uri redirectUri,
    required String baseUrl,
    required String clientId,
  }) {
    _validateLoopbackRedirect(
      redirectUri,
      '/callback',
      host: 'localhost',
      port: 20128,
    );
    if (redirectUri.port != 20128 || redirectUri.host != 'localhost') {
      throw const LlmOAuthFlowException();
    }
    final client = clientId.trim();
    final root = validateGitLabDuoBaseUrl(baseUrl);
    if (client.isEmpty) throw const LlmOAuthFlowException();
    final state = _secureValue();
    final verifier = _secureValue();
    final challenge = base64Url
        .encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    return LlmOAuthAuthorizationAttempt._(
      redirectUri: redirectUri,
      authorizationUri:
          resolveGitLabDuoEndpoint(root, 'oauth/authorize').replace(
        queryParameters: {
          'client_id': client,
          'redirect_uri': redirectUri.toString(),
          'response_type': 'code',
          'state': state,
          'scope': 'ai_features read_user',
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
        },
      ),
      state: state,
      nonce: '',
      codeVerifier: verifier,
      existingClientId: client,
      isOpenAiRegistration: false,
    );
  }

  static Uri validateGitLabDuoBaseUrl(String raw) {
    final value = raw.trim().replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(value.isEmpty ? 'https://gitlab.com' : value);
    final host = uri?.host.toLowerCase() ?? '';
    final isLoopback =
        host == 'localhost' || host == '127.0.0.1' || host == '::1';
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !(uri.scheme == 'https' || (uri.scheme == 'http' && isLoopback))) {
      throw const LlmOAuthFlowException();
    }
    return uri;
  }

  static Uri resolveGitLabDuoEndpoint(Uri root, String endpointPath) {
    final basePath = root.path.endsWith('/') ? root.path : '${root.path}/';
    return root.replace(path: '$basePath$endpointPath');
  }

  /// Qoder OAuth endpoints are operator supplied; reject insecure or
  /// credential-bearing URLs before sending client secrets or authorization
  /// codes to them.
  static Uri validateQoderOAuthEndpoint(String raw) {
    final uri = Uri.tryParse(raw.trim());
    final host = uri?.host.toLowerCase() ?? '';
    final isIpv4 = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$').hasMatch(host);
    final isIpv6 = host.contains(':');
    if (uri == null ||
        uri.scheme != 'https' ||
        host.isEmpty ||
        host == 'localhost' ||
        host.endsWith('.local') ||
        isIpv4 ||
        isIpv6 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const LlmOAuthFlowException();
    }
    return uri;
  }

  LlmOAuthCallbackResult consumeCallback(Uri callbackUri) {
    if (_consumed) throw const LlmOAuthFlowException();
    if (!_sameCallbackTarget(callbackUri, redirectUri) ||
        (_isCline &&
            !_constantTimeEquals(
              _clineCallbackPathNonce(callbackUri.path),
              state,
            ))) {
      throw const LlmOAuthFlowException();
    }
    final query = callbackUri.queryParametersAll;
    final states = query['state'];
    if (!_isCline &&
        (states == null ||
            states.length != 1 ||
            !_constantTimeEquals(states.single, state))) {
      throw const LlmOAuthFlowException();
    }
    _consumed = true;

    final errors = query['error'];
    if (errors != null ||
        query.containsKey('error_description') ||
        query.containsKey('error_uri')) {
      throw const LlmOAuthFlowException();
    }
    final codes = query['code'];
    if (codes == null || codes.length != 1 || codes.single.trim().isEmpty) {
      throw const LlmOAuthFlowException();
    }
    var code = codes.single.trim();
    if (_isClaudeCode) {
      final codeStateSeparator = code.indexOf('#');
      if (codeStateSeparator >= 0) {
        final codeState = code.substring(codeStateSeparator + 1);
        if (codeState.isEmpty || !_constantTimeEquals(codeState, state)) {
          throw const LlmOAuthFlowException();
        }
        code = code.substring(0, codeStateSeparator);
      }
    }
    if (code.isEmpty) throw const LlmOAuthFlowException();
    final clientIds = query['client_id'];
    if (clientIds != null && clientIds.length != 1) {
      throw const LlmOAuthFlowException();
    }
    final returnedClientId = clientIds?.single;
    final clientId = returnedClientId ?? existingClientId;
    if (!_isDevin &&
        !_isCline &&
        (clientId == null ||
            clientId.trim().isEmpty ||
            clientId == openAiDynamicClientId ||
            (existingClientId != null && clientId != existingClientId) ||
            (!_isQoder &&
                isOpenAiRegistration &&
                returnedClientId == null &&
                existingClientId == null))) {
      throw const LlmOAuthFlowException();
    }
    final scopes = query['scope'];
    if (scopes != null && scopes.length != 1) {
      throw const LlmOAuthFlowException();
    }
    return LlmOAuthCallbackResult(
      code: code,
      clientId: clientId,
      scope: scopes?.single,
    );
  }

  static String _secureValue() {
    final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static String _challenge(String verifier) => base64Url
      .encode(sha256.convert(utf8.encode(verifier)).bytes)
      .replaceAll('=', '');

  static void _validateLoopbackRedirect(
    Uri uri,
    String path, {
    String host = '127.0.0.1',
    int? port,
  }) {
    if (uri.scheme != 'http' ||
        uri.host != host ||
        (port == null ? uri.port < 1 : uri.port != port) ||
        uri.userInfo.isNotEmpty ||
        uri.path != path ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const LlmOAuthFlowException();
    }
  }

  static bool _sameCallbackTarget(Uri value, Uri expected) =>
      value.scheme == expected.scheme &&
      value.host == expected.host &&
      value.port == expected.port &&
      (value.path == expected.path ||
          (expected.path.isEmpty && value.path == '/')) &&
      value.userInfo.isEmpty &&
      !value.hasFragment;

  static String _clineCallbackPathNonce(String path) {
    final match = RegExp(
      r'^/auth/callback/([A-Za-z0-9_-]{43})$',
    ).firstMatch(path);
    if (match == null) throw const LlmOAuthFlowException();
    return match.group(1)!;
  }

  static bool _constantTimeEquals(String left, String right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left.codeUnitAt(index) ^ right.codeUnitAt(index);
    }
    return difference == 0;
  }
}
