/// Protocol selection is stored with supplier/model configuration. Connector
/// types control credentials and request authentication only.
const kCustomHttpApiProtocols = <String>{
  'openai.chat_completions',
  'openai.responses',
  'anthropic.messages',
};

/// The first host is the legacy default. Account setup can persist any
/// [baseUrls] entry as endpointConfig.baseUrl for discovery and inference.
class RegionalApiRoutes {
  const RegionalApiRoutes(
    this.hosts, {
    this.chatBase = '/v1',
    this.responsesBase = '/v1',
    this.messagesBase = '/anthropic/v1',
  });

  final List<String> hosts;
  final String chatBase;
  final String responsesBase;
  final String messagesBase;

  Iterable<String> get baseUrls =>
      hosts.map((host) => 'https://$host$chatBase');

  Uri protocolBase(Uri base, String protocol) {
    final path = base.path.replaceFirst(RegExp(r'/+$'), '');
    // Only translate known provider paths. Keep explicit custom prefixes.
    if (path.isNotEmpty && path != chatBase) return base;
    return base.replace(
        path: switch (protocol) {
      'openai.responses' => responsesBase,
      'anthropic.messages' => messagesBase,
      _ => chatBase,
    });
  }
}

const regionalApiRoutes = {
  'moonshot': RegionalApiRoutes(['api.moonshot.ai', 'api.moonshot.cn']),
  'glm': RegionalApiRoutes(['open.bigmodel.cn', 'api.z.ai'],
      chatBase: '/api/paas/v4',
      responsesBase: '/api/v1',
      messagesBase: '/api/anthropic/v1'),
  'glm-cn': RegionalApiRoutes(['open.bigmodel.cn', 'api.z.ai'],
      chatBase: '/api/coding/paas/v4',
      responsesBase: '/api/v1',
      messagesBase: '/api/anthropic/v1'),
  'deepseek':
      RegionalApiRoutes(['api.deepseek.com'], chatBase: '', responsesBase: ''),
  'minimax': RegionalApiRoutes(
      ['api.minimax.io', 'api.minimax.cn', 'api.minimaxi.com']),
  'minimax-cn': RegionalApiRoutes(['api.minimaxi.com', 'api.minimax.cn']),
  'qwen': RegionalApiRoutes(['dashscope.aliyuncs.com'],
      chatBase: '/compatible-mode/v1',
      responsesBase: '/compatible-mode/v1',
      messagesBase: '/apps/anthropic/v1'),
};

const kAntigravityProtocolId = 'google.antigravity.generate_content';

/// Converts the v0.5/v0.6 endpoint selector values into stable protocol IDs.
String apiProtocolFromLegacyEndpointType(String? endpointType) =>
    switch (endpointType) {
      'anthropic' => 'anthropic.messages',
      'responses' => 'openai.responses',
      'openai' || null || '' => 'openai.chat_completions',
      // Previously stored dedicated native adapter IDs are already stable.
      final value => value,
    };

/// Selects an explicit protocol override, supplier setting, or native default.
String resolveApiProtocol({
  String? modelOverride,
  String? supplierProtocol,
  String? builtinDefault,
}) =>
    firstNonEmptyProtocol([
      modelOverride,
      supplierProtocol,
      builtinDefault,
      'openai.chat_completions',
    ]);

/// Resolves persisted settings, including direct in-memory configs created by
/// older call sites that still populate only endpointType.
String configuredApiProtocol({
  required String? modelOverride,
  required String? modelLegacyEndpointType,
  required String? supplierProtocol,
  required String? supplierLegacyEndpointType,
}) =>
    resolveApiProtocol(
      modelOverride: modelOverride ??
          (modelLegacyEndpointType == null
              ? null
              : apiProtocolFromLegacyEndpointType(modelLegacyEndpointType)),
      supplierProtocol: supplierProtocol ??
          apiProtocolFromLegacyEndpointType(supplierLegacyEndpointType),
    );

/// Authentication connector identity is deliberately ignored here.
String resolveConnectorProtocol(
  String configuredProtocol,
  String connectorType,
) =>
    configuredProtocol;

String firstNonEmptyProtocol(Iterable<String?> values) {
  for (final value in values) {
    if (value != null && value.isNotEmpty) return value;
  }
  return 'openai.chat_completions';
}

String builtinDefaultApiProtocolForConnector(String? connectorType) =>
    switch (connectorType) {
      'codex' || 'codex-app-server' => 'openai.responses',
      'xai' ||
      'grok-cli' ||
      'xai-oauth' ||
      'meta' ||
      'muse-code' =>
        'openai.responses',
      'claude' => 'anthropic.messages',
      'clova-studio' => 'clova.studio.chat',
      'gemini' || 'aistudio' || 'vertex' => 'google.gemini.generate_content',
      'antigravity' => kAntigravityProtocolId,
      'vertex-partner' => 'openai.chat_completions',
      'gemini-interactions' => 'google.gemini.interactions',
      'amazon-q' => 'amazon-q.chat',
      'oneminai' => 'oneminai.chat',
      'ollama' => 'ollama.chat',
      'devin' => 'devin.connect_rpc',
      'devin-cli-agentic' => 'devin.acp',
      'auggie' => 'auggie.cli',
      'zcode-cli' => 'openai.chat_completions',
      'opencode-go' ||
      'opencode-zen' ||
      'command-code' =>
        'openai.chat_completions',
      'openference' || 'openference-api' => 'openai.chat_completions',
      'azure-ai' || 'azure-openai' => 'openai.chat_completions',
      'kimi-coding' => 'openai.chat_completions',
      _ => 'openai.chat_completions',
    };

void validateApiProtocolOverride(
  String? override,
  Set<String> supportedProtocols,
) {
  if (override == null || override.isEmpty) return;
  if (!supportedProtocols.contains(override)) {
    throw ArgumentError.value(override, 'override', 'Unsupported API protocol');
  }
}

/// Legacy ChatService supports the original two protocol implementations.
/// Routed Gateway providers consume the full stable protocol ID directly.
String legacyEndpointTypeForApiProtocol(String protocolId) =>
    switch (protocolId) {
      'anthropic.messages' => 'anthropic',
      'openai.chat_completions' || 'openai.responses' => 'openai',
      _ => protocolId,
    };

Set<String> supportedApiProtocolsForSupplier(
  String? supplierProtocol, {
  String? connectorType,
}) {
  if (regionalApiRoutes.containsKey(connectorType)) {
    return kCustomHttpApiProtocols;
  }
  final builtinProtocols = switch (connectorType) {
    'openai-api' => const {'openai.chat_completions', 'openai.responses'},
    'azure-ai' || 'azure-openai' => const {'openai.chat_completions'},
    'opencode-go' ||
    'opencode-zen' ||
    'command-code' =>
      kCustomHttpApiProtocols,
    'qwen-cloud' || 'qwen-cloud-token-plan' => const {
        'openai.chat_completions',
        'openai.responses',
        'anthropic.messages',
      },
    'amazon-q' => const {'amazon-q.chat'},
    'auggie' => const {'auggie.cli'},
    'zcode-cli' => const {'openai.chat_completions'},
    'oneminai' => const {'oneminai.chat'},
    'codebuddy-cn' ||
    'codebuddy-intl' ||
    'workbuddy' ||
    'qoder' ||
    'kilocode' ||
    'trae' ||
    'cloudflare-ai' ||
    'aihorde' =>
      const {'openai.chat_completions'},
    'gitlab-duo' => const {'openai.chat_completions'},
    'uncloseai' => const {'openai.chat_completions'},
    'cline' || 'clinepass' => const {'openai.chat_completions'},
    'github' || 'ghe-copilot' => kCustomHttpApiProtocols,
    // Keep legacy protocol IDs readable without advertising a usable route.
    'antigravity' => const <String>{},
    'kimi' ||
    'kimi-ai' ||
    'kimi.ai' ||
    'kimi-coding' =>
      kCustomHttpApiProtocols,
    'openference' || 'openference-api' => const {
        'openai.chat_completions',
        'openai.responses'
      },
    _ => null,
  };
  if (builtinProtocols != null) return builtinProtocols;

  final nativeProtocol = switch (connectorType) {
    'claude' => 'anthropic.messages',
    'clova-studio' => 'clova.studio.chat',
    'oneminai' => 'oneminai.chat',
    'gemini' || 'aistudio' => 'google.gemini.generate_content',
    'gemini-interactions' => 'google.gemini.interactions',
    'vertex-partner' => 'openai.chat_completions',
    'ollama' => 'ollama.chat',
    'xai' ||
    'grok-cli' ||
    'xai-oauth' ||
    'meta' ||
    'muse-code' =>
      'openai.responses',
    'bedrock' ||
    'vertex' ||
    'codex' ||
    'antigravity' ||
    'devin' =>
      supplierProtocol,
    'devin-cli-agentic' => 'devin.acp',
    'auggie' => 'auggie.cli',
    _ => null,
  };
  if (nativeProtocol != null) return {nativeProtocol};
  if (supplierProtocol == null ||
      supplierProtocol.isEmpty ||
      kCustomHttpApiProtocols.contains(supplierProtocol)) {
    return kCustomHttpApiProtocols;
  }
  return {supplierProtocol};
}

const apiProtocolLabels = <String, String>{
  'clova.studio.chat': 'Naver CLOVA Studio v3',
  'oneminai.chat': '1min.AI Chat',
  'openai.chat_completions': 'OpenAI Chat Completions',
  'openai.responses': 'OpenAI Responses',
  'anthropic.messages': 'Anthropic Messages',
  kAntigravityProtocolId: 'Google Antigravity Native',
  'devin.connect_rpc': 'Devin Connect-RPC',
  'devin.acp': 'Devin CLI ACP',
  'auggie.cli': 'Auggie CLI',
};
