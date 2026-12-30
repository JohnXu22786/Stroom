import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/core_account_channels.dart';
import 'package:stroom/services/llm_connector_service.dart';

void main() {
  test('every new subscription route has registered chat support', () {
    final covered = <String>{};
    for (final entry in coreAccountFamilies.entries) {
      final id = entry.key;
      for (final auth in ['oauth', 'personal', 'session_token']) {
        if (!offersNewAuth(id, auth)) continue;
        expect(LlmConnectorRegistry.chatAdapterEndpointType(id), isNotNull, reason: id);
        expect(LlmConnectorRegistry.isChatAdapterAuthTypeSupported(id, auth),
            isTrue, reason: '$id / $auth');
        covered.add(entry.value);
      }
    }
    expect(covered, coreAccountFamilies.values.toSet());
    expect(offersNewAuth('claude', 'oauth'), isFalse);
    expect(offersNewAuth('claude', 'api_key'), isTrue);
    for (final id in ['deepseek', 'moonshot', 'kimi']) {
      expect(offersNewAuth(id, 'personal'), isFalse);
      expect(offersNewAuth(id, 'oauth'), isFalse);
    }
  });

  test('the native subscription picker has ten product families', () {
    expect(coreAccountFamilies.values.toSet(), {
      'claude', 'codex', 'gemini', 'antigravity', 'grok', 'google-ultra',
      'github', 'kimi-coding', 'devin', 'muse-code',
    });
    for (final id in ['cursor', 'amazon-q', 'trae', 'cline', 'gitlab-duo', 'uc', 'kiro']) {
      expect(offersNewAuth(id, 'oauth'), isFalse);
    }
    expect(offersNewAuth('cursor', 'api_key'), isTrue);
    expect(offersNewAuth('openai-compatibility', 'cookie'), isFalse);
    expect(offersNewAuth('claude-cli', 'none'), isFalse);
    for (final id in ['aihorde', 'kilocode', 'ollama', 'uncloseai', 'openai-compatibility']) {
      expect(offersNewAuth(id, 'none'), isTrue);
    }
    expect(offersNewAuth('kilocode', 'oauth'), isFalse);
    expect(offersNewAuth('codex-device', 'oauth'), isTrue);
    expect(offersNewAuth('github', 'oauth'), isTrue);
    expect(offersNewAuth('antigravity', 'oauth'), isFalse);
    expect(offersNewAuth('antigravity-personal', 'oauth'), isFalse);
    expect(offersNewAuth('google-ultra', 'oauth'), isFalse);
    expect(offersNewAuth('github', 'personal'), isFalse);
    for (final id in ['claude', 'gemini', 'antigravity-personal', 'google-ultra']) {
      expect(offersNewAuth(id, 'personal'), isTrue);
    }
  });
}
