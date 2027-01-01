import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../ai_gateway/ai_gateway.dart';
import 'llm_connector_service.dart';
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
  if (reference.isEmpty ||
      connectorType.isEmpty ||
      origin == null ||
      origin != approvedOrigin) {
    throw StateError('Credential is not approved for this destination.');
  }
  final store = credentialStore ?? PlatformLlmCredentialStore();
  if (ownerType == 'account') {
    final gateway = await (gatewayFactory ?? AiGateway.createPlatform)();
    final owners = (await gateway.accountManagement.listAccounts())
        .where(
          (account) =>
              account.credentialRef == reference &&
              LlmConnectorRegistry.canonicalId(
                    account.connectorType.trim().toLowerCase(),
                  ) ==
                  LlmConnectorRegistry.canonicalId(
                    connectorType.trim().toLowerCase(),
                  ) &&
              account.authType == 'api_key',
        )
        .toList(growable: false);
    if (owners.isNotEmpty &&
        (owners.length != 1 ||
            owners.single.status != AiGatewayAccountStatus.ready)) {
      throw StateError('Linked account credential is unavailable.');
    }
    if (owners.isEmpty &&
        !await _hasActiveServiceOwner(
          reference: reference,
          connectorType: connectorType,
        )) {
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
              config['typeConfig']['credentialConnector'] is String &&
              LlmConnectorRegistry.canonicalId(
                    (config['typeConfig']['credentialConnector'] as String)
                        .trim()
                        .toLowerCase(),
                  ) ==
                  LlmConnectorRegistry.canonicalId(
                    connectorType.trim().toLowerCase(),
                  ) &&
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

Future<bool> _hasActiveServiceOwner({
  required String reference,
  required String connectorType,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString('provider_entries');
  final decoded = raw == null ? null : jsonDecode(raw);
  if (decoded is! List) return false;
  for (final entry in decoded.whereType<Map>()) {
    if (!const {'ocr', 'asr', 'tts'}.contains(entry['type']) ||
        entry['enabled'] == false) {
      continue;
    }
    final configs = entry['configs'];
    if (configs is! List) continue;
    for (final config in configs.whereType<Map>()) {
      if (config['credentialRef'] != reference ||
          config['enabled'] == false ||
          config['typeConfig'] is! Map) {
        continue;
      }
      final typeConfig = config['typeConfig'] as Map;
      final host = config['host'] as String? ?? '';
      if (typeConfig['credentialConnector'] is String &&
          LlmConnectorRegistry.canonicalId(
                (typeConfig['credentialConnector'] as String)
                    .trim()
                    .toLowerCase(),
              ) ==
              LlmConnectorRegistry.canonicalId(
                connectorType.trim().toLowerCase(),
              ) &&
          const {'account', 'service'}
              .contains(typeConfig['credentialOwnerType']) &&
          _credentialOrigin(host) != null &&
          typeConfig['credentialOrigin'] == _credentialOrigin(host)) {
        return true;
      }
    }
  }
  return false;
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
