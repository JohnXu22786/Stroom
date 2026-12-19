import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/llm_credential_store.dart';

class _Storage implements LlmAccountPreferences, LlmCredentialStore {
  final prefs = <String, String>{};
  final secrets = <String, String>{};
  int reads = 0;
  int accountReads = 0;
  @override
  Future<String?> getString(String key) async {
    accountReads++;
    return prefs[key];
  }
  @override
  Future<bool> setString(String key, String value) async {
    prefs[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async => prefs.remove(key) != null;
  @override
  Future<String?> read(String reference) async {
    reads++;
    return secrets[reference];
  }

  @override
  Future<void> write(String reference, String secret) async {
    secrets[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    secrets.remove(reference);
  }
}

void main() {
  for (final site in [
    'promptql',
    'kimi-web',
    'venice-web',
    'uc',
    'adapta-web',
    'chatplayground',
    'copilot-web',
  ]) {
    test('$site registration follows native platform policy', () {
      expect(
        LlmConnectorRegistry.find(site)?.authTypes,
        kIsWeb ? null : {'session_token'},
      );
    });
  }
  test('Kimi session storage follows platform policy', () async {
    final store = _Storage();
    final service = LlmAccountConnectorService(
      preferences: store,
      credentialStore: store,
    );
    final account = LlmAccount(
      id: 'local',
      displayName: 'Kimi',
      connectorType: 'kimi-web',
      authType: 'session_token',
      status: LlmAccountStatus.ready,
      models: [
        LlmUpstreamModel(
          id: 'first',
          upstreamModelId: 'k2d6',
          displayName: 'Kimi',
        ),
      ],
    );
    final binding = sha256.convert(
      utf8.encode(jsonEncode(['local', 'https://www.kimi.ai'])),
    );
    final prefix = 'stroom.llm.kimi-web.$binding.';
    if (kIsWeb) {
      final restored = LlmAccount.fromMap({
        ...account.toMap(),
        'credentialRef': '${prefix}mock',
      });
      await expectLater(
        service.readWebsiteSession(restored),
        throwsA(isA<LlmAccountConnectorException>()),
      );
      expect(store.accountReads, 0);
      expect(restored.credentialRef, startsWith(prefix));
      await expectLater(
        service.saveAccount(account, secret: 'mock'),
        throwsA(isA<LlmAccountConnectorException>()),
      );
      expect(store.reads, 0);
      expect(store.secrets, isEmpty);
      expect(store.prefs, isEmpty);
    } else {
      final saved = await service.saveAccount(account, secret: 'mock');
      expect(saved.credentialRef, startsWith(prefix));
      expect(await service.readWebsiteSession(saved), 'mock');
    }
  });
}
