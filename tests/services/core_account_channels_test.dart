import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/core_account_channels.dart';

void main() {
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
