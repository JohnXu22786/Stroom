import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../ai_gateway/ai_gateway.dart';
import 'llm_credential_store.dart';

/// Resolves a linked API-key only when its live owner and exact target origin
/// still authorize the service request. Custom HTTP clients must disable
/// redirects so a resolved Authorization header cannot cross origins.
Future<String> resolveProviderCredential({
  required String reference,
  required String host,
  required String approvedOrigin,
  required String connectorType,
  required String ownerType,
  LlmCredentialStore? credentialStore,
  Future<AiGatewayFacade> Function()? gatewayFactory,
}) async {
  final origin = _credentialOrigin(host);
  if (reference.isEmpty || connectorType.isEmpty || origin == null ||
      origin != approvedOrigin) {
    throw StateError('Credential is not approved for this destination.');
  }
  final store = credentialStore ?? PlatformLlmCredentialStore();
  if (ownerType == 'account') {
    final gateway = await (gatewayFactory ?? AiGateway.createPlatform)();
    final owners = (await gateway.accountManagement.listAccounts()).where(
      (account) =>
          account.credentialRef == reference &&
          account.connectorType.toLowerCase() == connectorType.toLowerCase() &&
          account.authType == 'api_key' &&
          account.status == AiGatewayAccountStatus.ready,
    );
    if (owners.length != 1) {
      throw StateError('Linked account credential is unavailable.');
    }
  } else if (ownerType == 'service') {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('provider_entries');
    final decoded = raw == null ? null : jsonDecode(raw);
    var found = false;
    if (decoded is List) {
      for (final entry in decoded.whereType<Map>()) {
        if (entry['type'] == 'llm' || entry['enabled'] == false) continue;
        final configs = entry['configs'];
        if (configs is! List) continue;
        for (final config in configs.whereType<Map>()) {
          if (config['credentialRef'] == reference &&
              config['enabled'] != false &&
              config['typeConfig'] is Map &&
              config['typeConfig']['credentialConnector'] == connectorType &&
              config['typeConfig']['credentialOwnerType'] == 'service' &&
              _credentialOrigin(config['host'] as String? ?? '') != null &&
              config['typeConfig']['credentialOrigin'] ==
                  _credentialOrigin(config['host'] as String? ?? '')) {
            found = true;
            break;
          }
        }
        if (found) break;
      }
    }
    if (!found) throw StateError('Service credential is unavailable.');
  } else {
    throw StateError('Credential ownership is invalid.');
  }
  final secret = await store.read(reference);
  if (secret == null || secret.isEmpty) {
    throw StateError('Credential is unavailable.');
  }
  return secret;
}

String? _credentialOrigin(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final port = uri.hasPort &&
          !((uri.scheme == 'https' && uri.port == 443) ||
              (uri.scheme == 'http' && uri.port == 80))
      ? ':${uri.port}'
      : '';
  return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}$port';
}
