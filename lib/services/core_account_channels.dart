/// Creation policy only. Keep the full registry for existing accounts and backups.
const coreAccountFamilies = {
  'claude': 'claude',
  'codex': 'codex',
  'codex-device': 'codex',
  'gemini': 'gemini',
  'antigravity-personal': 'antigravity',
  'grok-cli': 'grok',
  'xai-oauth': 'grok',
  'google-ultra': 'google-ultra',
  'github': 'github',
  'ghe-copilot': 'github',
  'kimi-coding': 'kimi-coding',
  'devin': 'devin',
  'muse-code': 'muse-code',
};

bool offersNewAuth(String id, String auth) => switch (auth) {
      'api_key' ||
      'service_account' ||
      'aws_credentials' ||
      'aws_credential_chain' =>
        true,
      'none' => const {
          'ollama',
          'openai-compatibility',
          'aihorde',
          'uncloseai',
          'kilocode'
        }.contains(id),
      // Only these four adapters implement the personal grant envelope.
      'personal' => const {
          'claude',
          'gemini',
          'antigravity-personal',
          'google-ultra'
        }.contains(id),
      'oauth' => coreAccountFamilies.containsKey(id) &&
          id != 'claude' &&
          id != 'antigravity-personal' &&
          id != 'google-ultra',
      'session_token' => id == 'devin',
      _ => false,
    };
