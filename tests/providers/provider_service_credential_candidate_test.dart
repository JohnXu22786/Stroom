import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/ai_gateway/ai_gateway.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/llm_credential_store.dart';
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

class _Accounts implements AiGatewayAccountManagement {
  _Accounts(this.accounts);

  List<AiGatewayAccount> accounts;

  @override
  Future<List<AiGatewayAccount>> listAccounts() async => accounts;

  @override
  Future<List<AiGatewayModelGroup>> listModelGroups() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Gateway implements AiGatewayFacade {
  _Gateway(this.accountManagement);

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

  test('candidate reads revalidate live owner and exact destination', () async {
    SharedPreferences.setMockInitialValues({});
    const reference = 'candidate-api-key';
    const secret = 'candidate-secret-do-not-persist';
    final credentials = _MemoryCredentials()..values[reference] = secret;
    final account = AiGatewayAccount(
      id: 'openai-account',
      connectorType: 'openai-api',
      authType: 'api_key',
      displayName: 'OpenAI account',
      status: AiGatewayAccountStatus.ready,
      credentialRef: reference,
      endpointConfig: const {'baseUrl': 'https://api.openai.com/v1'},
    );
    final accounts = _Accounts([account]);
    final gateway = _Gateway(accounts);
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () async => gateway,
    );
    notifier.state = ProviderEntriesState(
      isLoaded: true,
      entries: [
        ProviderEntry(id: 'llm', type: 'llm', name: 'LLM'),
        ProviderEntry(id: 'tts', type: 'tts', name: 'TTS'),
      ],
    );

    final target = ProviderConfigItem(
      id: 'new-tts',
      providerName: 'Speech',
      host: 'https://api.openai.com/v1/audio/speech',
    );
    final candidates = await notifier.eligibleServiceCredentialCandidates(
      entryId: 'tts',
      target: target,
      targetConnectorType: 'openai-api',
    );
    final candidate = candidates.single;

    expect(
      await notifier.resolveServiceCredentialCandidate(
        entryId: 'tts',
        target: target,
        candidate: candidate,
        targetConnectorType: 'openai-api',
      ),
      secret,
    );

    final changedOrigin = target.copy()
      ..host = 'https://proxy.example.test/v1/audio/speech';
    await expectLater(
      notifier.resolveServiceCredentialCandidate(
        entryId: 'tts',
        target: changedOrigin,
        candidate: candidate,
        targetConnectorType: 'openai-api',
      ),
      throwsStateError,
    );
    expect(
      await notifier.resolveServiceCredentialCandidate(
        entryId: 'tts',
        target: changedOrigin,
        candidate: candidate,
        targetConnectorType: 'openai-api',
        allowDifferentOrigin: true,
      ),
      secret,
    );

    accounts.accounts = [];
    await expectLater(
      notifier.resolveServiceCredentialCandidate(
        entryId: 'tts',
        target: target,
        candidate: candidate,
        targetConnectorType: 'openai-api',
      ),
      throwsStateError,
    );
    notifier.dispose();
  });
}
