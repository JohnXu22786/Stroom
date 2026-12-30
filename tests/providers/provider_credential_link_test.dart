import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/ai_gateway/ai_gateway.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/provider_credential_resolution.dart';

class _MemoryCredentials implements LlmCredentialStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String secret) async {
    values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }
}

class _Accounts implements AiGatewayAccountManagement {
  _Accounts([this.accounts = const []]);

  final List<AiGatewayAccount> accounts;

  @override
  Future<List<AiGatewayAccount>> listAccounts() async => accounts;

  @override
  Future<List<AiGatewayModelGroup>> listModelGroups() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Gateway implements AiGatewayFacade {
  _Gateway([List<AiGatewayAccount> accounts = const []])
      : accountManagement = _Accounts(accounts);

  @override
  final AiGatewayAccountManagement accountManagement;

  @override
  AiGatewayProviderCatalog get providerCatalog =>
      AiGateway.defaultProviderCatalog;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('linked credentials persist only as refs and resolve after reload', () async {
    SharedPreferences.setMockInitialValues({});
    const entryId = 'ocr-entry';
    const configId = 'ocr-config';
    const reference = 'provider_credential_test';
    final credentials = _MemoryCredentials()
      ..values[reference] = 'fixture-secret-must-not-persist';
    final config = ProviderConfigItem(
      id: configId,
      providerName: 'User label',
      host: 'https://api.example.test/v1',
      credentialRef: reference,
      typeConfig: const {
        'credentialOrigin': 'https://api.example.test',
        'credentialConnector': 'openai',
        'credentialConnectorType': 'openai',
        'credentialOwnerType': 'service',
      },
    );
    final entry = ProviderEntry(
      id: entryId,
      type: 'ocr',
      name: 'OCR',
      configs: [config],
    );
    final serialized = jsonEncode([entry.toMap()]);
    expect(serialized, isNot(contains('fixture-secret-must-not-persist')));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('provider_entries', serialized);

    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => _Gateway(),
    );
    await notifier.load();
    final resolved = await notifier.resolveServiceCredential(entryId, configId);
    expect(resolved.key, 'fixture-secret-must-not-persist');

    notifier.state.entries
        .singleWhere((entry) => entry.id == entryId)
        .configs
        .single
        .host = 'https://other.example.test/v1';
    await expectLater(
      notifier.resolveServiceCredential(entryId, configId),
      throwsStateError,
    );
  });

  test('reuse candidates exclude ready accounts with missing secure secrets', () async {
    SharedPreferences.setMockInitialValues({});
    final entry = ProviderEntry(
      id: 'ocr-entry',
      type: 'ocr',
      name: 'OCR',
      configs: [ProviderConfigItem(id: 'ocr-config', providerName: 'Target')],
    );
    final account = AiGatewayAccount(
      id: 'account',
      connectorType: 'openai',
      authType: 'api_key',
      displayName: 'Ready but missing secret',
      status: AiGatewayAccountStatus.ready,
      credentialRef: 'deleted-secret',
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: _MemoryCredentials(),
      gatewayFactory: () async => _Gateway([account]),
    );
    notifier.state = ProviderEntriesState(entries: [entry]);

    final candidates = await notifier.eligibleServiceCredentialAccounts(
      entryId: entry.id,
      target: entry.configs.single,
      targetConnectorType: 'openai',
    );

    expect(candidates, isEmpty);
  });

  test('approved cross-origin service link resolves through its source owner', () async {
    SharedPreferences.setMockInitialValues({
      'provider_entries': jsonEncode([
        {
          'id': 'source-entry',
          'type': 'ocr',
          'enabled': true,
          'configs': [
            {
              'id': 'source-config',
              'host': 'https://source.example.test/v1',
              'enabled': true,
              'credentialRef': 'shared-service-secret',
              'typeConfig': {
                'credentialConnector': 'openai',
                'credentialOwnerType': 'service',
                'credentialOrigin': 'https://source.example.test',
              },
            },
          ],
        },
        {
          'id': 'target-entry',
          'type': 'tts',
          'enabled': true,
          'configs': [
            {
              'id': 'target-config',
              'host': 'https://target.example.test/v1',
              'enabled': true,
              'credentialRef': 'shared-service-secret',
              'typeConfig': {
                'credentialConnector': 'openai',
                'credentialOwnerType': 'service',
                'credentialOrigin': 'https://target.example.test',
              },
            },
          ],
        },
      ]),
    });
    final credentials = _MemoryCredentials()
      ..values['shared-service-secret'] = 'secure-test-key';

    final resolved = await resolveProviderCredential(
      reference: 'shared-service-secret',
      host: 'https://target.example.test/v1',
      approvedOrigin: 'https://target.example.test',
      connectorType: 'openai',
      ownerType: 'service',
      credentialStore: credentials,
    );

    expect(resolved, 'secure-test-key');
  });

  test('shared service credential changes require explicit rotation', () async {
    SharedPreferences.setMockInitialValues({});
    const reference = 'shared-service-secret';
    final credentials = _MemoryCredentials()
      ..values[reference] = 'old-key';
    final source = ProviderConfigItem(
      id: 'source-config',
      providerName: 'Source',
      host: 'https://api.example.test/v1',
      credentialRef: reference,
      typeConfig: const {
        'credentialConnector': 'openai',
        'credentialConnectorType': 'openai',
        'credentialOwnerType': 'service',
        'credentialOrigin': 'https://api.example.test',
      },
    );
    final linked = ProviderConfigItem(
      id: 'linked-config',
      providerName: 'Linked',
      host: source.host,
      credentialRef: reference,
      typeConfig: source.typeConfig,
    );
    final entry = ProviderEntry(
      id: 'ocr-entry',
      type: 'ocr',
      name: 'OCR',
      configs: [source, linked],
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => _Gateway(),
    );
    notifier.state = ProviderEntriesState(entries: [entry]);

    await expectLater(
      notifier.saveServiceCredential(
        entryId: entry.id,
        config: source,
        secret: 'new-key',
        connectorType: 'openai',
        allowUntrustedDestination: true,
      ),
      throwsStateError,
    );
    expect(credentials.values[reference], 'old-key');
    await expectLater(
      notifier.rotateServiceCredential(
        entryId: entry.id,
        configId: source.id,
        secret: 'new-key',
        confirmSharedRotation: false,
      ),
      throwsStateError,
    );
    expect(credentials.values[reference], 'old-key');

    await notifier.rotateServiceCredential(
      entryId: entry.id,
      configId: source.id,
      secret: 'new-key',
      confirmSharedRotation: true,
    );
    expect(credentials.values[reference], 'new-key');
  });
}
