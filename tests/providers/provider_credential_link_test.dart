import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/ai_gateway/ai_gateway.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/llm_routing_service.dart';
import 'package:stroom/services/provider_credential_resolution.dart';
import 'package:stroom/src/ai_gateway/ai_gateway_facade.dart';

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

class _SecondReadGateCredentials extends _MemoryCredentials {
  final secondReadReached = Completer<void>();
  final continueSecondRead = Completer<void>();
  var _readCount = 0;

  @override
  Future<String?> read(String reference) async {
    _readCount++;
    if (_readCount == 2) {
      secondReadReached.complete();
      await continueSecondRead.future;
    }
    return super.read(reference);
  }
}

class _FirstReadGateCredentials extends _MemoryCredentials {
  final firstReadReached = Completer<void>();
  final continueFirstRead = Completer<void>();
  final secondReadReached = Completer<void>();
  var _readCount = 0;

  @override
  Future<String?> read(String reference) async {
    _readCount++;
    final secret = values[reference];
    if (_readCount == 1) {
      firstReadReached.complete();
      await continueFirstRead.future;
    } else if (_readCount == 2) {
      secondReadReached.complete();
    }
    return secret;
  }
}

class _ArmedCredentialStore extends _MemoryCredentials {
  var _armed = false;
  Completer<void> readReached = Completer<void>();
  Completer<void> continueRead = Completer<void>();

  void armNextRead() {
    readReached = Completer<void>();
    continueRead = Completer<void>();
    _armed = true;
  }

  @override
  Future<String?> read(String reference) async {
    final secret = values[reference];
    if (_armed) {
      _armed = false;
      readReached.complete();
      await continueRead.future;
    }
    return secret;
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

class _SharedPreferencesAccountPreferences implements LlmAccountPreferences {
  Future<SharedPreferences> get _preferences => SharedPreferences.getInstance();

  @override
  Future<String?> getString(String key) async =>
      (await _preferences).getString(key);

  @override
  Future<bool> setString(String key, String value) async =>
      (await _preferences).setString(key, value);

  @override
  Future<bool> remove(String key) async => (await _preferences).remove(key);
}

LlmChatRoutingRuntime _realGateway(LlmCredentialStore credentials) {
  final accountService = LlmAccountConnectorService(
    preferences: _SharedPreferencesAccountPreferences(),
    credentialStore: credentials,
    dio: Dio(),
  );
  return LlmChatRoutingRuntime(
    accountService: accountService,
    routingService: LlmRoutingService(accountService: accountService),
  );
}

Future<void> _seedDefaultProviderPreferences({
  required LlmCredentialStore credentials,
  required Future<AiGatewayFacade> Function() gatewayFactory,
  Map<String, Object> initialValues = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialValues);
  final seed = ProviderEntriesNotifier(
    credentialStore: credentials,
    gatewayFactory: gatewayFactory,
  );
  await seed.load();
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(
    'provider_entries',
    jsonEncode(seed.state.entries.map((entry) => entry.toMap()).toList()),
  );
  await prefs.setString(
    'mcp_provider_groups',
    jsonEncode(seed.state.mcpGroups.map((group) => group.toMap()).toList()),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('linked credentials persist only as refs and resolve after reload',
      () async {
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

  test('reuse candidates exclude ready accounts with missing secure secrets',
      () async {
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

  test(
      'LLM reuse candidates filter disabled sources and canonicalize connector aliases',
      () async {
    SharedPreferences.setMockInitialValues({});
    final credentials = _MemoryCredentials()
      ..values['enabled-ref'] = 'fixture-key';
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => _Gateway(),
    );
    notifier.state = ProviderEntriesState(entries: [
      ProviderEntry(id: 'ocr-entry', type: 'ocr', name: 'OCR', configs: [
        ProviderConfigItem(
            id: 'enabled',
            providerName: 'OCR API',
            host: 'https://api.example.test/v1',
            credentialRef: 'enabled-ref',
            typeConfig: const {
              'credentialConnector': 'openai',
              'credentialOwnerType': 'service',
              'credentialOrigin': 'https://api.example.test',
            }),
      ]),
      ProviderEntry(
          id: 'tts-entry',
          type: 'tts',
          name: 'TTS',
          enabled: false,
          configs: [
            ProviderConfigItem(
                id: 'disabled',
                providerName: 'disabled',
                host: 'https://api.example.test/v1',
                credentialRef: 'disabled-ref',
                typeConfig: const {
                  'credentialConnector': 'openai-compatibility',
                  'credentialOwnerType': 'service',
                  'credentialOrigin': 'https://api.example.test',
                }),
          ]),
    ]);
    final candidates = await notifier.eligibleLlmCredentialCandidates(
      targetConnectorType: 'openai-compatibility',
      targetOrigin: 'https://api.example.test',
    );
    expect(candidates.map((item) => item.reference), ['enabled-ref']);
  });

  test('credential reveal rechecks selected source and exact destination',
      () async {
    SharedPreferences.setMockInitialValues({});
    final credentials = _MemoryCredentials()
      ..values['enabled-ref'] = 'fixture-key';
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => _Gateway(),
    );
    final source =
        ProviderEntry(id: 'tts-entry', type: 'tts', name: 'TTS', configs: [
      ProviderConfigItem(
          id: 'source',
          providerName: 'Voice key',
          host: 'https://api.example.test/v1',
          credentialRef: 'enabled-ref',
          typeConfig: const {
            'credentialConnector': 'openai',
            'credentialOwnerType': 'service',
            'credentialOrigin': 'https://api.example.test',
          }),
    ]);
    notifier.state = ProviderEntriesState(entries: [source]);
    final candidate = (await notifier.eligibleLlmCredentialCandidates(
      targetConnectorType: 'openai-compatibility',
      targetOrigin: 'https://api.example.test',
    ))
        .single;

    expect(
      await notifier.revealLlmCredentialCandidate(
        candidate: candidate,
        targetConnectorType: 'openai-compatibility',
        targetOrigin: 'https://api.example.test',
      ),
      'fixture-key',
    );
    expect(
      await notifier.revealLlmCredentialCandidate(
        candidate: candidate,
        targetConnectorType: 'openai-compatibility',
        targetOrigin: 'https://gateway.example.test',
      ),
      isNull,
    );
    expect(
      await notifier.revealLlmCredentialCandidate(
        candidate: candidate,
        targetConnectorType: 'openai-compatibility',
        targetOrigin: 'https://gateway.example.test',
        allowDifferentOrigin: true,
      ),
      'fixture-key',
    );

    notifier.state = ProviderEntriesState(entries: [
      ProviderEntry(
        id: source.id,
        type: source.type,
        name: source.name,
        enabled: false,
        configs: source.configs,
      ),
    ]);
    expect(
      await notifier.revealLlmCredentialCandidate(
        candidate: candidate,
        targetConnectorType: 'openai-compatibility',
        targetOrigin: 'https://api.example.test',
      ),
      isNull,
    );
  });

  test('approved cross-origin service link resolves through its source owner',
      () async {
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
    final credentials = _MemoryCredentials()..values[reference] = 'old-key';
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

  test('picker candidates add a new service config and resolve after reload',
      () async {
    const reference = 'provider-credential-existing-account';
    const attachedReference = 'already-attached-credential';
    const pausedReference = 'paused-account-credential';
    const unavailableReference = 'missing-secure-credential';
    const retainedReference = 'retained-unused-credential';
    const serviceReference = 'service-owned-credential';
    const pausedServiceReference = 'paused-service-credential';
    const targetEntryId = 'target-ocr';
    const sourceEntryId = 'source-asr';
    const secret = 'fixture-key-used-only-by-this-test';
    final targetEntry = ProviderEntry(
      id: targetEntryId,
      type: 'ocr',
      name: 'OCR',
      configs: [
        ProviderConfigItem(
          id: 'already-attached-config',
          providerName: 'Already attached',
          host: 'https://api.example.test/v1',
          credentialRef: attachedReference,
          typeConfig: const {
            'credentialOrigin': 'https://api.example.test',
            'credentialConnector': 'openai',
            'credentialOwnerType': 'service',
          },
        ),
      ],
    );
    final sourceConfig = ProviderConfigItem(
      id: 'source-config',
      providerName: 'Service account label',
      host: 'https://api.example.test/v1',
      credentialRef: reference,
      typeConfig: const {
        'credentialOrigin': 'https://api.example.test',
        'credentialConnector': 'openai',
        'credentialConnectorType': 'openai',
        'credentialOwnerType': 'service',
      },
    );
    final sourceEntry = ProviderEntry(
      id: sourceEntryId,
      type: 'asr',
      name: 'ASR',
      configs: [
        sourceConfig,
        ProviderConfigItem(
          id: 'service-owned-config',
          providerName: 'Service-only label',
          host: 'https://service.example.test/v1',
          credentialRef: serviceReference,
          typeConfig: const {
            'credentialOrigin': 'https://service.example.test',
            'credentialConnector': 'openai',
            'credentialConnectorType': 'openai',
            'credentialOwnerType': 'service',
          },
        ),
        ProviderConfigItem(
          id: 'paused-service-config',
          providerName: 'Paused service label',
          host: 'https://api.example.test/v1',
          enabled: false,
          credentialRef: pausedServiceReference,
          typeConfig: const {
            'credentialOrigin': 'https://api.example.test',
            'credentialConnector': 'openai',
            'credentialConnectorType': 'openai',
            'credentialOwnerType': 'service',
          },
        ),
      ],
    );
    final account = AiGatewayAccount(
      id: 'existing-account',
      connectorType: 'openai',
      authType: 'api_key',
      displayName: 'LLM display name',
      status: AiGatewayAccountStatus.ready,
      credentialRef: reference,
      endpointConfig: const {'baseUrl': 'https://api.example.test/v1'},
    );
    final credentials = _MemoryCredentials()
      ..values[reference] = secret
      ..values[attachedReference] = 'already-attached-key'
      ..values[pausedReference] = 'paused-key'
      ..values[serviceReference] = 'service-key'
      ..values[pausedServiceReference] = 'paused-service-key'
      ..values[retainedReference] = 'retained-key';
    final gateway = _Gateway([
      account,
      AiGatewayAccount(
        id: 'attached-account',
        connectorType: 'openai',
        authType: 'api_key',
        displayName: 'Already attached account',
        status: AiGatewayAccountStatus.ready,
        credentialRef: attachedReference,
        endpointConfig: const {'baseUrl': 'https://api.example.test/v1'},
      ),
      AiGatewayAccount(
        id: 'paused-account',
        connectorType: 'openai',
        authType: 'api_key',
        displayName: 'Paused account',
        status: AiGatewayAccountStatus.paused,
        credentialRef: pausedReference,
        endpointConfig: const {'baseUrl': 'https://api.example.test/v1'},
      ),
      AiGatewayAccount(
        id: 'unavailable-account',
        connectorType: 'openai',
        authType: 'api_key',
        displayName: 'Unavailable account',
        status: AiGatewayAccountStatus.ready,
        credentialRef: unavailableReference,
        endpointConfig: const {'baseUrl': 'https://api.example.test/v1'},
      ),
    ]);
    await _seedDefaultProviderPreferences(
      credentials: credentials,
      gatewayFactory: () async => gateway,
      initialValues: {
        'llm_accounts_v1': jsonEncode({
          'version': 1,
          'items': [
            {
              'id': account.id,
              'connectorType': account.connectorType,
              'authType': account.authType,
              'displayName': account.displayName,
              'status': account.status.name,
              'credentialRef': account.credentialRef,
              'endpointConfig': account.endpointConfig,
            },
          ],
        }),
        'provider_credential_accounts': jsonEncode({
          reference: {
            'connectorType': 'openai',
            'origin': 'https://api.example.test',
          },
          attachedReference: {
            'connectorType': 'openai',
            'origin': 'https://api.example.test',
          },
          retainedReference: {
            'connectorType': 'openai',
            'origin': 'https://api.example.test',
            'displayName': 'Retained credential label',
          },
          serviceReference: {
            'connectorType': 'openai',
            'origin': 'https://service.example.test',
            'displayName': 'Service-only label',
          },
          pausedReference: {
            'connectorType': 'openai',
            'origin': 'https://api.example.test',
            'displayName': 'Paused account label',
          },
          pausedServiceReference: {
            'connectorType': 'openai',
            'origin': 'https://api.example.test',
            'displayName': 'Paused service label',
          },
        }),
      },
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => gateway,
    );
    await notifier.load();
    await notifier.addFirst(sourceEntry);
    await notifier.addFirst(targetEntry);

    final target = ProviderConfigItem(
      id: 'new-ocr-config',
      providerName: 'OCR endpoint',
      host: 'https://api.example.test/v1',
    );
    final candidates = await notifier.eligibleServiceCredentialCandidates(
      entryId: targetEntryId,
      target: target,
      targetConnectorType: 'openai',
    );
    expect(candidates, hasLength(3));
    final accountCandidate = candidates.singleWhere(
      (candidate) => candidate.reference == reference,
    );
    expect(accountCandidate.displayName, 'LLM display name');
    expect(
        accountCandidate.source, ProviderCredentialCandidateSource.llmAccount);
    expect(
      candidates
          .singleWhere(
            (candidate) => candidate.reference == retainedReference,
          )
          .displayName,
      'Retained credential label',
    );
    expect(
      candidates
          .singleWhere(
            (candidate) => candidate.reference == serviceReference,
          )
          .source,
      ProviderCredentialCandidateSource.service,
    );
    expect(candidates.map((candidate) => candidate.reference),
        isNot(contains(attachedReference)));
    expect(candidates.map((candidate) => candidate.reference),
        isNot(contains(pausedReference)));
    expect(candidates.map((candidate) => candidate.reference),
        isNot(contains(pausedServiceReference)));
    expect(candidates.map((candidate) => candidate.reference),
        isNot(contains(unavailableReference)));

    await expectLater(
      notifier.linkServiceCredentialCandidate(
        entryId: targetEntryId,
        config: target,
        credentialReference: reference,
        targetConnectorType: 'openai',
        allowDifferentOrigin: false,
      ),
      throwsStateError,
    );

    await notifier.linkServiceCredentialCandidate(
      entryId: targetEntryId,
      config: target,
      credentialReference: reference,
      targetConnectorType: 'openai',
      allowDifferentOrigin: false,
      createIfMissing: true,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('provider_entries'), isNot(contains(secret)));
    final serialized = jsonDecode(prefs.getString('provider_entries')!) as List;
    final savedConfigs = ((serialized.firstWhere(
      (entry) => (entry as Map)['id'] == targetEntryId,
    ) as Map)['configs'] as List);
    final savedConfig = savedConfigs.singleWhere(
      (config) => (config as Map)['id'] == target.id,
    ) as Map;
    expect(savedConfig['credentialRef'], reference);
    expect(savedConfig.containsKey('key'), isFalse);
    final existingConfig = savedConfigs.singleWhere(
      (config) => (config as Map)['id'] == 'already-attached-config',
    ) as Map;
    expect(existingConfig['credentialRef'], attachedReference);

    final reloaded = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => gateway,
    );
    await reloaded.load();
    final resolved = await reloaded.resolveServiceCredential(
      targetEntryId,
      target.id,
    );
    expect(resolved.key, secret);
  });

  test('real Gateway creates an LLM account from a service credential',
      () async {
    const reference = 'service-credential-for-llm';
    final credentials = _MemoryCredentials()..values[reference] = 'service-key';
    SharedPreferences.setMockInitialValues({
      'provider_credential_accounts': jsonEncode({
        reference: {
          'connectorType': 'openai',
          'origin': 'https://service.example.test',
        },
      }),
    });
    final runtime = _realGateway(credentials);
    final entries = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    );
    entries.state = ProviderEntriesState(entries: [
      ProviderEntry(
        id: 'service-entry',
        type: 'ocr',
        name: 'OCR',
        configs: [
          ProviderConfigItem(
            id: 'service-config',
            providerName: 'OCR endpoint',
            host: 'https://service.example.test/v1',
            credentialRef: reference,
            typeConfig: const {
              'credentialOrigin': 'https://service.example.test',
              'credentialConnector': 'openai',
              'credentialConnectorType': 'openai',
              'credentialOwnerType': 'service',
            },
          ),
        ],
      ),
    ]);
    final account = AiGatewayAccount(
      id: 'new-linked-llm-account',
      connectorType: 'openai',
      authType: 'api_key',
      displayName: 'New linked account',
      status: AiGatewayAccountStatus.ready,
      endpointConfig: const {'baseUrl': 'https://llm.example.test/v1'},
    );

    await expectLater(
      entries.createLlmAccountFromServiceCredential(
        account: account,
        sourceEntryId: 'service-entry',
        sourceConfigId: 'service-config',
        allowDifferentOrigin: false,
      ),
      throwsA(isA<Exception>()),
    );
    expect(await runtime.accountManagement.listAccounts(), isEmpty);

    final linked = await entries.createLlmAccountFromServiceCredential(
      account: account,
      sourceEntryId: 'service-entry',
      sourceConfigId: 'service-config',
      allowDifferentOrigin: true,
    );
    expect(linked.id, account.id);
    expect(linked.credentialRef, reference);
    expect(
        (await runtime.accountManagement.listAccounts()).single.credentialRef,
        reference);
  });

  test(
      'legacy connector aliases remain compatible for account candidates and links',
      () async {
    const reference = 'canonical-connector-alias-account';
    const origin = 'https://api.example.test';
    final credentials = _MemoryCredentials()
      ..values[reference] = 'fixture-alias-key';
    SharedPreferences.setMockInitialValues({
      'provider_credential_accounts': jsonEncode({
        reference: {'connectorType': 'openai', 'origin': origin},
      }),
    });
    final runtime = _realGateway(credentials);
    await runtime.accountManagement.createAccountWithCredentialReference(
      account: AiGatewayAccount(
        id: 'canonical-openai-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Canonical OpenAI account',
        status: AiGatewayAccountStatus.ready,
        endpointConfig: const {'baseUrl': '$origin/v1'},
      ),
      credentialRef: reference,
      allowDifferentOrigin: false,
    );
    await runtime.accountManagement.linkCredentialReference(
      accountId: 'canonical-openai-account',
      credentialRef: reference,
      allowDifferentOrigin: false,
    );
    final targetEntry = ProviderEntry(
      id: 'alias-target-entry',
      type: 'ocr',
      name: 'OCR',
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    )..state = ProviderEntriesState(entries: [targetEntry]);
    final target = ProviderConfigItem(
      id: 'alias-target-config',
      providerName: 'OCR endpoint',
      host: '$origin/v1',
    );

    final candidates = await notifier.eligibleServiceCredentialCandidates(
      entryId: targetEntry.id,
      target: target,
      targetConnectorType: 'openai',
    );
    expect(candidates.map((candidate) => candidate.reference), [reference]);
    final linked = await notifier.linkServiceCredentialCandidate(
      entryId: targetEntry.id,
      config: target,
      credentialReference: reference,
      targetConnectorType: 'openai',
      allowDifferentOrigin: false,
      createIfMissing: true,
    );
    expect(linked.typeConfig['credentialConnector'], 'openai-compatibility');
    expect(
      (await notifier.resolveServiceCredential(
        targetEntry.id,
        target.id,
      ))
          .key,
      'fixture-alias-key',
    );
  });

  test('paused LLM matches fall back to an active service credential source',
      () async {
    const reference = 'paused-account-with-active-service-owner';
    const origin = 'https://api.example.test';
    final credentials = _MemoryCredentials()
      ..values[reference] = 'fixture-active-service-key';
    final sourceEntry = ProviderEntry(
      id: 'active-source-entry',
      type: 'asr',
      name: 'ASR',
      configs: [
        ProviderConfigItem(
          id: 'active-source-config',
          providerName: 'Active source',
          host: '$origin/v1',
          credentialRef: reference,
          typeConfig: const {
            'credentialOrigin': origin,
            'credentialConnector': 'openai',
            'credentialConnectorType': 'openai',
            'credentialOwnerType': 'service',
          },
        ),
      ],
    );
    final targetEntry = ProviderEntry(
      id: 'active-target-entry',
      type: 'ocr',
      name: 'OCR',
    );
    final gateway = _Gateway([
      AiGatewayAccount(
        id: 'paused-owner',
        connectorType: 'openai',
        authType: 'api_key',
        displayName: 'Paused account',
        status: AiGatewayAccountStatus.paused,
        credentialRef: reference,
        endpointConfig: const {'baseUrl': '$origin/v1'},
      ),
    ]);
    await _seedDefaultProviderPreferences(
      credentials: credentials,
      gatewayFactory: () async => gateway,
      initialValues: {
        'provider_entries': jsonEncode([
          sourceEntry.toMap(),
          targetEntry.toMap(),
        ]),
        'provider_credential_accounts': jsonEncode({
          reference: {'connectorType': 'openai', 'origin': origin},
        }),
      },
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => gateway,
    );
    await notifier.load();
    final target = ProviderConfigItem(
      id: 'new-target-config',
      providerName: 'OCR endpoint',
      host: '$origin/v1',
    );

    final candidates = await notifier.eligibleServiceCredentialCandidates(
      entryId: targetEntry.id,
      target: target,
      targetConnectorType: 'openai',
    );
    expect(candidates.single.source, ProviderCredentialCandidateSource.service);
    final linked = await notifier.linkServiceCredentialCandidate(
      entryId: targetEntry.id,
      config: target,
      credentialReference: reference,
      targetConnectorType: 'openai',
      allowDifferentOrigin: false,
      createIfMissing: true,
    );
    expect(linked.typeConfig['credentialOwnerType'], 'service');
    expect(
      (await notifier.resolveServiceCredential(
        targetEntry.id,
        target.id,
      ))
          .key,
      'fixture-active-service-key',
    );
  });

  test('LLM account creation waits out a pending service credential save',
      () async {
    const reference = 'service-credential-save-in-flight';
    const origin = 'https://api.example.test';
    final credentials = _MemoryCredentials()
      ..values[reference] = 'fixture-pending-key';
    SharedPreferences.setMockInitialValues({
      'provider_credential_accounts': jsonEncode({
        reference: {'connectorType': 'openai', 'origin': origin},
      }),
    });
    final runtime = _realGateway(credentials);

    LlmAccountMigrationService.reservePendingServiceCredentialOwner(reference);
    try {
      await expectLater(
        runtime.accountManagement.createAccountWithCredentialReference(
          account: AiGatewayAccount(
            id: 'account-during-service-save',
            connectorType: 'openai-compatibility',
            authType: 'api_key',
            displayName: 'Pending service account',
            status: AiGatewayAccountStatus.ready,
            endpointConfig: const {'baseUrl': '$origin/v1'},
          ),
          credentialRef: reference,
          allowDifferentOrigin: false,
        ),
        throwsA(isA<Exception>()),
      );
    } finally {
      LlmAccountMigrationService.releasePendingServiceCredentialOwner(
          reference);
    }
    expect(await runtime.accountManagement.listAccounts(), isEmpty);
  });

  test('disabled service entries cannot supply linked credentials', () async {
    const reference = 'credential-from-disabled-service';
    const sourceOrigin = 'https://api.example.test';
    final sourceConfig = ProviderConfigItem(
      id: 'disabled-source-config',
      providerName: 'Disabled source',
      host: '$sourceOrigin/v1',
      credentialRef: reference,
      typeConfig: const {
        'credentialOrigin': sourceOrigin,
        'credentialConnector': 'openai',
        'credentialConnectorType': 'openai',
        'credentialOwnerType': 'account',
      },
    );
    final sourceEntry = ProviderEntry(
      id: 'disabled-source-entry',
      type: 'ocr',
      name: 'OCR',
      enabled: false,
      configs: [sourceConfig],
    );
    final targetEntry = ProviderEntry(
      id: 'active-target-entry',
      type: 'tts',
      name: 'TTS',
    );
    final sourceAccount = AiGatewayAccount(
      id: 'source-owner-account',
      connectorType: 'openai',
      authType: 'api_key',
      displayName: 'Source owner',
      status: AiGatewayAccountStatus.ready,
      credentialRef: reference,
      endpointConfig: const {'baseUrl': '$sourceOrigin/v1'},
    );
    final targetAccount = AiGatewayAccount(
      id: 'target-account',
      connectorType: 'openai',
      authType: 'api_key',
      displayName: 'Target account',
      status: AiGatewayAccountStatus.ready,
      endpointConfig: const {'baseUrl': '$sourceOrigin/v1'},
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: _MemoryCredentials()
        ..values[reference] = 'disabled-source-key',
      gatewayFactory: () async => _Gateway([sourceAccount, targetAccount]),
    )..state = ProviderEntriesState(entries: [sourceEntry, targetEntry]);

    await expectLater(
      notifier.linkServiceToService(
        entryId: targetEntry.id,
        config: ProviderConfigItem(
          id: 'new-target-config',
          providerName: 'Target service',
          host: '$sourceOrigin/v1',
          typeConfig: const {'credentialConnectorType': 'openai'},
        ),
        sourceEntryId: sourceEntry.id,
        sourceConfigId: sourceConfig.id,
        allowDifferentOrigin: false,
        createIfMissing: true,
      ),
      throwsStateError,
    );
    await expectLater(
      notifier.linkServiceCredentialToLlmAccount(
        accountId: targetAccount.id,
        sourceEntryId: sourceEntry.id,
        sourceConfigId: sourceConfig.id,
        allowDifferentOrigin: false,
      ),
      throwsStateError,
    );
  });

  test('service link rejects a source disabled during the save', () async {
    SharedPreferences.setMockInitialValues({});
    const reference = 'credential-from-changing-source';
    const origin = 'https://api.example.test';
    final sourceConfig = ProviderConfigItem(
      id: 'source-config',
      providerName: 'Source',
      host: '$origin/v1',
      credentialRef: reference,
      typeConfig: const {
        'credentialOrigin': origin,
        'credentialConnector': 'openai',
        'credentialConnectorType': 'openai',
        'credentialOwnerType': 'account',
      },
    );
    final sourceEntry = ProviderEntry(
      id: 'source-entry',
      type: 'ocr',
      name: 'OCR',
      configs: [sourceConfig],
    );
    final targetEntry = ProviderEntry(
      id: 'target-entry',
      type: 'tts',
      name: 'TTS',
    );
    final sourceAccount = AiGatewayAccount(
      id: 'source-owner',
      connectorType: 'openai',
      authType: 'api_key',
      displayName: 'Source owner',
      status: AiGatewayAccountStatus.ready,
      credentialRef: reference,
      endpointConfig: const {'baseUrl': '$origin/v1'},
    );
    final credentials = _SecondReadGateCredentials()
      ..values[reference] = 'fixture-service-key';
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => _Gateway([sourceAccount]),
    )..state = ProviderEntriesState(entries: [sourceEntry, targetEntry]);
    final linking = notifier.linkServiceToService(
      entryId: targetEntry.id,
      config: ProviderConfigItem(
        id: 'target-config',
        providerName: 'Target',
        host: '$origin/v1',
        typeConfig: const {'credentialConnectorType': 'openai'},
      ),
      sourceEntryId: sourceEntry.id,
      sourceConfigId: sourceConfig.id,
      allowDifferentOrigin: false,
      createIfMissing: true,
    );
    await credentials.secondReadReached.future;
    await notifier.update(
      sourceEntry.id,
      ProviderEntry(
        id: sourceEntry.id,
        type: sourceEntry.type,
        name: sourceEntry.name,
        enabled: false,
        configs: [sourceConfig],
      ),
    );
    credentials.continueSecondRead.complete();

    await expectLater(linking, throwsStateError);
    expect(
      notifier.state.entries
          .singleWhere((entry) => entry.id == targetEntry.id)
          .configs,
      isEmpty,
    );
  });

  test('deleting the LLM owner retains service use and explicit unused removal',
      () async {
    const reference = 'account-to-service-credential';
    const secret = 'fixture-shared-key';
    final credentials = _MemoryCredentials()..values[reference] = secret;
    final serviceConfig = ProviderConfigItem(
      id: 'service-config',
      providerName: 'OCR endpoint',
      host: 'https://api.example.test/v1',
      credentialRef: reference,
      typeConfig: const {
        'credentialOrigin': 'https://api.example.test',
        'credentialConnector': 'openai',
        'credentialConnectorType': 'openai',
        'credentialOwnerType': 'account',
      },
    );
    final runtime = _realGateway(credentials);
    await _seedDefaultProviderPreferences(
      credentials: credentials,
      gatewayFactory: () async => runtime,
      initialValues: {
        'provider_credential_accounts': jsonEncode({
          reference: {
            'connectorType': 'openai',
            'origin': 'https://api.example.test',
          },
        }),
      },
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    );
    await notifier.load();
    await notifier.addFirst(
      ProviderEntry(
        id: 'ocr-entry',
        type: 'ocr',
        name: 'OCR',
        configs: [serviceConfig],
      ),
    );
    await runtime.accountManagement.createAccountWithCredentialReference(
      account: AiGatewayAccount(
        id: 'source-account',
        connectorType: 'openai',
        authType: 'api_key',
        displayName: 'Source account',
        status: AiGatewayAccountStatus.ready,
        endpointConfig: const {'baseUrl': 'https://api.example.test/v1'},
      ),
      credentialRef: reference,
      allowDifferentOrigin: false,
    );

    await runtime.accountManagement.deleteAccount('source-account');
    final reloaded = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    );
    await reloaded.load();
    expect(
      (await reloaded.resolveServiceCredential('ocr-entry', 'service-config'))
          .key,
      secret,
    );

    await reloaded.detachServiceCredential('ocr-entry', 'service-config');
    expect(await reloaded.unusedServiceCredentials(), hasLength(1));
    expect(credentials.values[reference], secret);
    await reloaded.deleteUnusedCredential(reference);
    expect(credentials.values.containsKey(reference), isFalse);
  });

  test('unused deletion cannot race an atomic LLM credential link', () async {
    const reference = 'unused-credential-being-linked';
    const origin = 'https://api.example.test';
    SharedPreferences.setMockInitialValues({
      'provider_credential_accounts': jsonEncode({
        reference: {'connectorType': 'openai', 'origin': origin},
      }),
    });
    final credentials = _FirstReadGateCredentials()
      ..values[reference] = 'fixture-link-race-key';
    final runtime = _realGateway(credentials);
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    );
    final deletion = notifier.deleteUnusedCredential(reference);
    await credentials.firstReadReached.future;

    final creation =
        runtime.accountManagement.createAccountWithCredentialReference(
      account: AiGatewayAccount(
        id: 'racing-linked-account',
        connectorType: 'openai',
        authType: 'api_key',
        displayName: 'Racing linked account',
        status: AiGatewayAccountStatus.ready,
        endpointConfig: const {'baseUrl': '$origin/v1'},
      ),
      credentialRef: reference,
      allowDifferentOrigin: false,
    );
    await Future<void>.delayed(Duration.zero);
    credentials.continueFirstRead.complete();

    await deletion;
    await expectLater(
      creation,
      throwsA(isA<LlmAccountConnectorException>()),
    );
    expect(credentials.values.containsKey(reference), isFalse);
    expect(await runtime.accountManagement.listAccounts(), isEmpty);
  });

  test('unused deletion cannot race a retained service link', () async {
    const reference = 'unused-credential-being-linked-to-service';
    const origin = 'https://api.example.test';
    SharedPreferences.setMockInitialValues({
      'provider_credential_accounts': jsonEncode({
        reference: {
          'connectorType': 'openai',
          'origin': origin,
          'displayName': 'Retained credential',
        },
      }),
    });
    final credentials = _FirstReadGateCredentials()
      ..values[reference] = 'fixture-retained-link-race-key';
    final runtime = _realGateway(credentials);
    final targetEntry = ProviderEntry(
      id: 'target-entry',
      type: 'ocr',
      name: 'OCR',
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    )..state = ProviderEntriesState(entries: [targetEntry]);
    final deletion = notifier.deleteUnusedCredential(reference);
    await credentials.firstReadReached.future;
    final linking = notifier.linkStoredServiceCredential(
      entryId: targetEntry.id,
      config: ProviderConfigItem(
        id: 'retained-target-config',
        providerName: 'OCR endpoint',
        host: '$origin/v1',
      ),
      connectorType: 'openai',
      credentialReference: reference,
      allowDifferentOrigin: false,
      createIfMissing: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(credentials.secondReadReached.isCompleted, isFalse);
    credentials.continueFirstRead.complete();

    await deletion;
    await expectLater(linking, throwsStateError);
    expect(credentials.values.containsKey(reference), isFalse);
    expect(targetEntry.configs, isEmpty);
  });

  test('service link cannot race deletion of its LLM owner', () async {
    SharedPreferences.setMockInitialValues({});
    final credentials = _ArmedCredentialStore();
    final runtime = _realGateway(credentials);
    final account = await runtime.accountManagement.saveAccount(
      AiGatewayAccount(
        id: 'source-llm-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Source account',
        status: AiGatewayAccountStatus.ready,
        endpointConfig: const {'baseUrl': 'https://api.example.test/v1'},
      ),
      secret: 'fixture-llm-source-key',
    );
    final reference = account.credentialRef!;
    final targetEntry = ProviderEntry(
      id: 'target-entry',
      type: 'ocr',
      name: 'OCR',
    );
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    )..state = ProviderEntriesState(entries: [targetEntry]);

    credentials.armNextRead();
    final linking = notifier.linkServiceCredential(
      entryId: targetEntry.id,
      config: ProviderConfigItem(
        id: 'new-service-config',
        providerName: 'OCR endpoint',
        host: 'https://api.example.test/v1',
      ),
      sourceReference: reference,
      sourceConnector: account.connectorType,
      targetConnectorType: account.connectorType,
      allowDifferentOrigin: false,
      createIfMissing: true,
    );
    await credentials.readReached.future;
    await runtime.accountManagement.deleteAccount(account.id);
    credentials.continueRead.complete();

    await expectLater(linking, throwsStateError);
    expect(
      notifier.state.entries
          .singleWhere((entry) => entry.id == targetEntry.id)
          .configs,
      isEmpty,
    );
    expect(await runtime.accountManagement.listAccounts(), isEmpty);
    expect(await credentials.read(reference), isNull);
  });

  test('ordinary account save cannot rotate a shared service key', () async {
    const reference = 'shared-account-service-key';
    final credentials = _MemoryCredentials()..values[reference] = 'old-key';
    final runtime = _realGateway(credentials);
    await _seedDefaultProviderPreferences(
      credentials: credentials,
      gatewayFactory: () async => runtime,
      initialValues: {
        'provider_credential_accounts': jsonEncode({
          reference: {
            'connectorType': 'openai',
            'origin': 'https://api.example.test',
          },
        }),
      },
    );
    final account =
        await runtime.accountManagement.createAccountWithCredentialReference(
      account: AiGatewayAccount(
        id: 'shared-account',
        connectorType: 'openai',
        authType: 'api_key',
        displayName: 'Shared account',
        status: AiGatewayAccountStatus.ready,
        endpointConfig: const {'baseUrl': 'https://api.example.test/v1'},
      ),
      credentialRef: reference,
      allowDifferentOrigin: false,
    );
    final entries = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => runtime,
    );
    await entries.load();
    await entries.addFirst(
      ProviderEntry(
        id: 'ocr-entry',
        type: 'ocr',
        name: 'OCR',
        configs: [
          ProviderConfigItem(
            id: 'ocr-config',
            providerName: 'OCR endpoint',
            host: 'https://api.example.test/v1',
            credentialRef: reference,
            typeConfig: const {
              'credentialOrigin': 'https://api.example.test',
              'credentialConnector': 'openai',
              'credentialConnectorType': 'openai',
              'credentialOwnerType': 'account',
            },
          ),
        ],
      ),
    );

    await expectLater(
      runtime.accountManagement.saveAccount(account, secret: 'silent-rotation'),
      throwsA(isA<Exception>()),
    );
    expect(credentials.values[reference], 'old-key');
    await entries.rotateServiceCredential(
      entryId: 'ocr-entry',
      configId: 'ocr-config',
      secret: 'explicit-rotation',
      confirmSharedRotation: true,
    );
    expect(credentials.values[reference], 'explicit-rotation');

    await entries.detachServiceCredential('ocr-entry', 'ocr-config');
    final retainedIndex = jsonDecode(
      (await SharedPreferences.getInstance()).getString(
        'provider_credential_accounts',
      )!,
    ) as Map;
    expect(retainedIndex.containsKey(reference), isTrue);
    await runtime.accountManagement.saveAccount(
      account,
      secret: 'ordinary-rotation-after-detach',
    );
    expect(credentials.values[reference], 'ordinary-rotation-after-detach');
  });
}
