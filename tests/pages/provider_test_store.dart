import 'package:stroom/services/llm_credential_store.dart';

/// Keeps the platform keychain out of widget tests that migrate provider data.
class ProviderTestStore implements LlmCredentialStore {
  final _values = <String, String>{};

  @override
  Future<String?> read(String reference) async => _values[reference];

  @override
  Future<void> write(String reference, String secret) async {
    _values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    _values.remove(reference);
  }
}
