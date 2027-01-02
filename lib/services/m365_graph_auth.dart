import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'llm_oauth_flow.dart';
import 'llm_credential_store.dart';
import 'llm_account_migration_service.dart';

const graphChatPermissions = {
  'Sites.Read.All',
  'Mail.Read',
  'People.Read.All',
  'OnlineMeetingTranscript.Read.All',
  'Chat.Read',
  'ChannelMessage.Read.All',
  'ExternalItem.Read.All',
};

final _scope = graphChatPermissions
    .map((name) => 'https://graph.microsoft.com/$name')
    .join(' ');
final _guid = RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$');

/// For a tenant-specific public client registered with a loopback redirect.
LlmOAuthAuthorizationAttempt startGraphChatAuthorization({
  required String tenantId,
  required String clientId,
  required Uri redirectUri,
  bool allowRenewal = false,
}) {
  if (!_guid.hasMatch(tenantId) ||
      !_guid.hasMatch(clientId) ||
      tenantId.toLowerCase() == '9188040d-6c67-4c5b-b112-36a304b66dad') {
    throw const LlmOAuthFlowException();
  }
  return LlmOAuthAuthorizationAttempt.nativePkce(
    redirectUri: redirectUri,
    endpoint: Uri.https(
      'login.microsoftonline.com',
      '/$tenantId/oauth2/v2.0/authorize',
    ),
    clientId: clientId,
    scope: allowRenewal ? '$_scope offline_access' : _scope,
  );
}

/// Stores only the delegated refresh token. A restart requires a fresh
/// permission check before any organizational conversation can be created.
final class GraphAccountSession {
  final LlmCredentialStore store;
  final String accountId;
  final String tenantId;
  final String clientId;
  GraphChatGrant? _grant;
  GraphChatGrant? get current => _grant?.isUsable == true ? _grant : null;
  Future<GraphChatGrant>? _restoring;
  String get reference => _key;
  String get _key =>
      'stroom.llm.graph.${base64Url.encode(utf8.encode(jsonEncode([
            accountId,
            tenantId,
            clientId
          ])))}';

  GraphAccountSession({
    required this.store,
    required this.accountId,
    required this.tenantId,
    required this.clientId,
  }) {
    if (accountId.trim().isEmpty ||
        !_guid.hasMatch(tenantId) ||
        !_guid.hasMatch(clientId) ||
        tenantId.toLowerCase() == '9188040d-6c67-4c5b-b112-36a304b66dad') {
      throw const LlmOAuthFlowException();
    }
  }

  Future<bool> authorize({
    Future<void> Function(String reference, String refresh)? persist,
    required http.Client client,
    required Uri redirectUri,
    required Future<Uri?> Function(Uri) open,
  }) async {
    final attempt = startGraphChatAuthorization(
      tenantId: tenantId,
      clientId: clientId,
      redirectUri: redirectUri,
      allowRenewal: true,
    );
    final callback = await open(attempt.authorizationUri);
    if (callback == null) return false;
    final grant = await exchangeGraphChatCode(client, attempt, callback);
    if (persist == null) {
      await save(grant);
    } else {
      if (!grant.canRenew) throw const LlmOAuthFlowException();
      await persist(reference, grant._refreshToken!);
      _grant = grant;
    }
    return true;
  }

  Future<void> save(GraphChatGrant grant) async {
    if (grant.tenantId != tenantId ||
        grant._clientId != clientId ||
        !grant.isUsable ||
        !grant.canRenew) {
      throw const LlmOAuthFlowException();
    }
    final lease =
        await LlmAccountMigrationService.acquireCredentialTransaction();
    try {
      await store.write(_key, grant._refreshToken!);
      _grant = grant;
    } finally {
      lease.release();
    }
  }

  Future<GraphChatGrant> restore(http.Client client) {
    final active = current;
    if (active != null) return Future.value(active);
    return _restoring ??= _restore(client).whenComplete(() {
      _restoring = null;
    });
  }

  Future<GraphChatGrant> _restore(http.Client client) async {
    final previous = await store.read(_key);
    if (previous == null || !RegExp(r'^[!-~]+$').hasMatch(previous)) {
      throw const LlmOAuthFlowException();
    }
    final renewed = await _requestGrant(
      client,
      tenantId,
      clientId,
      {
        'grant_type': 'refresh_token',
        'refresh_token': previous,
        'scope': _scope,
      },
      allowRenewal: true,
      previous: previous,
    );
    final lease =
        await LlmAccountMigrationService.acquireCredentialTransaction();
    try {
      if (await store.read(_key) != previous) {
        throw const LlmOAuthFlowException();
      }
      await store.write(_key, renewed._refreshToken!);
      _grant = renewed;
      return renewed;
    } finally {
      lease.release();
    }
  }

  void retire() {
    _grant?._retired = true;
    _grant?._refreshToken = null;
    _grant = null;
  }

  Future<void> disconnect() async {
    final lease =
        await LlmAccountMigrationService.acquireCredentialTransaction();
    try {
      retire();
      await store.delete(_key);
    } finally {
      lease.release();
    }
  }
}

/// An in-memory grant does not establish the user's Copilot license.
final class GraphChatGrant {
  final String accessToken;
  final DateTime expiresAt;
  final String tenantId;
  final String _clientId;
  String? _refreshToken;
  bool _retired = false;
  bool get isUsable => !_retired && expiresAt.isAfter(DateTime.now());
  bool get canRenew => _refreshToken != null;
  GraphChatGrant._(
    this.accessToken,
    this.expiresAt,
    this.tenantId,
    this._clientId,
    this._refreshToken,
  );

  Future<GraphChatGrant> renew(http.Client client) async {
    final refresh = _refreshToken;
    if (refresh == null) throw const LlmOAuthFlowException();
    // Retire before awaiting the exchange, including on permission loss.
    _retired = true;
    _refreshToken = null;
    return _requestGrant(
      client,
      tenantId,
      _clientId,
      {
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
        'scope': _scope,
      },
      allowRenewal: true,
      previous: refresh,
    );
  }
}

Future<GraphChatGrant> exchangeGraphChatCode(
  http.Client client,
  LlmOAuthAuthorizationAttempt attempt,
  Uri callback,
) async {
  try {
    final uri = attempt.authorizationUri;
    final tenant = uri.pathSegments.first;
    if (uri.origin != 'https://login.microsoftonline.com' ||
        uri.path != '/$tenant/oauth2/v2.0/authorize' ||
        !_guid.hasMatch(tenant) ||
        tenant.toLowerCase() == '9188040d-6c67-4c5b-b112-36a304b66dad' ||
        !_guid.hasMatch(attempt.existingClientId ?? '') ||
        !{
          _scope,
          '$_scope offline_access',
        }.contains(uri.queryParameters['scope'])) {
      throw const LlmOAuthFlowException();
    }
    final result = attempt.consumeCallback(callback);
    final scope = uri.queryParameters['scope']!;
    return await _requestGrant(
        client,
        tenant,
        attempt.existingClientId!,
        {
          'grant_type': 'authorization_code',
          'code': result.code,
          'redirect_uri': attempt.redirectUri.toString(),
          'code_verifier': attempt.codeVerifier,
          'scope': scope,
        },
        allowRenewal: scope != _scope);
  } catch (_) {
    throw const LlmOAuthFlowException();
  }
}

Future<GraphChatGrant> _requestGrant(
  http.Client client,
  String tenant,
  String clientId,
  Map<String, String> fields, {
  required bool allowRenewal,
  String? previous,
}) async {
  try {
    final started = DateTime.now().toUtc();
    final request = http.Request(
      'POST',
      Uri.https(
        'login.microsoftonline.com',
        '/$tenant/oauth2/v2.0/token',
      ),
    )
      ..followRedirects = false
      ..bodyFields = {'client_id': clientId, ...fields};
    const timeout = Duration(seconds: 30);
    final response = await client.send(request).timeout(timeout);
    if (response.statusCode != 200 ||
        response.headers['content-type']
                ?.split(';')
                .first
                .trim()
                .toLowerCase() !=
            'application/json') {
      await response.stream.listen(null, onError: (Object _) {}).cancel();
      throw const LlmOAuthFlowException();
    }
    final bytes = BytesBuilder();
    await for (final part in response.stream
        .where((chunk) => chunk.isNotEmpty)
        .timeout(timeout)) {
      if (part.length + bytes.length > 65536) {
        throw const LlmOAuthFlowException();
      }
      bytes.add(part);
    }
    final payload = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (payload
        case {
          'access_token': String token,
          'token_type': String type,
          'expires_in': int seconds,
          'scope': String scope,
        }
        when payload['error'] == null &&
            type.toLowerCase() == 'bearer' &&
            RegExp(r'^[!-~]+$').hasMatch(token) &&
            seconds > 0 &&
            seconds <= 86400) {
      final scopes = scope.split(' ').toSet();
      final expiry = started.add(Duration(seconds: seconds));
      if (expiry.isAfter(DateTime.now()) &&
          graphChatPermissions.every(
            (s) =>
                scopes.contains(s) ||
                scopes.contains('https://graph.microsoft.com/$s'),
          )) {
        final refresh =
            allowRenewal ? payload['refresh_token'] ?? previous : null;
        if (refresh != null &&
            (refresh is! String || !RegExp(r'^[!-~]+$').hasMatch(refresh))) {
          throw const LlmOAuthFlowException();
        }
        return GraphChatGrant._(
          token,
          expiry,
          tenant,
          clientId,
          refresh as String?,
        );
      }
    }
  } catch (_) {
    throw const LlmOAuthFlowException();
  }
  throw const LlmOAuthFlowException();
}
