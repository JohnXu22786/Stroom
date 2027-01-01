import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/ai_gateway/ai_gateway.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/llm_routing_service.dart';
import 'package:stroom/src/ai_gateway/ai_gateway_facade.dart';

class _Credentials implements LlmCredentialStore {
  final values = <String, String>{};

  @override
  Future<void> delete(String reference) async => values.remove(reference);

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String value) async {
    values[reference] = value;
  }
}

class _Preferences implements LlmAccountPreferences {
  const _Preferences(this.prefs);
  final SharedPreferences prefs;

  @override
  Future<String?> getString(String key) async => prefs.getString(key);

  @override
  Future<bool> remove(String key) => prefs.remove(key);

  @override
  Future<bool> setString(String key, String value) =>
      prefs.setString(key, value);
}

Future<AiGatewayFacade> _gateway(_Credentials credentials) async {
  final prefs = await SharedPreferences.getInstance();
  final accounts = LlmAccountConnectorService(
    preferences: _Preferences(prefs),
    credentialStore: credentials,
  );
  return LlmChatRoutingRuntime(
    accountService: accounts,
    routingService: LlmRoutingService(accountService: accounts),
  );
}

ProviderEntry _entry(String key) => ProviderEntry(
      id: 'llm',
      type: 'llm',
      name: 'LLM',
      configs: [
        ProviderConfigItem(
          id: 'openai-config',
          providerName: 'OpenAI',
          host: 'https://api.openai.com/v1',
          key: key,
          models: [ModelConfig(name: 'GPT-4o', modelId: 'gpt-4o')],
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('provider edits securely persist rotated credentials', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final credentials = _Credentials();
    final notifier = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () => _gateway(credentials),
    );
    await notifier.load();
    await notifier.addFirst(_entry('initial-secret'));

    await notifier.update('llm', _entry('rotated-secret'));

    final stored = prefs.getString('provider_entries')!;
    expect(stored, isNot(contains('rotated-secret')));
    final serialized = (jsonDecode(stored) as List)
        .whereType<Map>()
        .singleWhere((entry) => entry['id'] == 'llm');
    final config = (serialized['configs'] as List).single as Map;
    final reference = config['credentialRef'] as String;
    expect(credentials.values[reference], 'rotated-secret');

    final reloaded = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () => _gateway(credentials),
    );
    await reloaded.load();
    expect(
      reloaded.state.entries
          .singleWhere((entry) => entry.id == 'llm')
          .configs
          .single
          .key,
      'rotated-secret',
    );
  });

  test('stale provider edits do not overwrite a newer credential', () async {
    SharedPreferences.setMockInitialValues({
      'provider_entries': jsonEncode([
        _entry('initial-secret').toCredentialMigrationMap(),
      ]),
    });
    final credentials = _Credentials();
    final first = ProviderEntriesNotifier(
      credentialStore: credentials,
      gatewayFactory: () => _gateway(credentials),
    );
    await first.load();
    final prefs = await SharedPreferences.getInstance();
    final externallyUpdated =
        jsonDecode(prefs.getString('provider_entries')!) as List;
    (externallyUpdated.whereType<Map>().singleWhere(
          (entry) => entry['id'] == 'llm',
        ))['name'] = 'Changed elsewhere';
    await prefs.setString('provider_entries', jsonEncode(externallyUpdated));
    await expectLater(
      first.update('llm', _entry('stale-secret')),
      throwsA(isA<StateError>()),
    );

    final stored = prefs.getString('provider_entries')!;
    expect(stored, isNot(contains('stale-secret')));
    expect(stored, contains('Changed elsewhere'));
  });
}
