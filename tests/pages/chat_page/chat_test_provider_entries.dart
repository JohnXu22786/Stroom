import 'package:stroom/providers/provider_config.dart';

/// A loaded catalog for chat tests whose stream manager is a local fake.
class ChatTestProviderEntries extends ProviderEntriesNotifier {
  ChatTestProviderEntries() {
    state = ProviderEntriesState(entries: [
      ProviderEntry(
        id: 'fixture_llm',
        type: 'llm',
        name: 'Fixture provider',
        configs: [
          ProviderConfigItem(
            providerName: 'Fixture',
            host: 'https://example.invalid/v1',
            key: 'fixture-key',
            models: [
              ModelConfig(name: 'Fixture model', modelId: 'fixture-model'),
            ],
          ),
        ],
      ),
    ]);
  }
}
