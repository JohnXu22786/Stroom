import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/services/llm_connector_service.dart';

void main() {
  LlmPreparedNativeRequest request(
    String connector,
    String format,
    String model, {
    String region = 'us-east-1',
    String resource = 'https://demo.services.ai.azure.com',
  }) {
    return LlmNativeRequestBuilder().build(
      account: LlmAccount(
        id: 'cloud',
        displayName: connector,
        connectorType: connector,
        authType: 'api_key',
        endpointConfig: {
          if (connector.startsWith('azure')) ...{
            'baseUrl': resource,
            'azureDeploymentId': model,
            'apiVersion': 'v1',
          },
          if (connector == 'ollama') 'baseUrl': 'http://localhost:11434',
          if (connector == 'bedrock') 'region': region,
        },
      ),
      credential: 'fixture-key',
      modelId: model,
      body: {
        'model': model,
        if (format == 'responses') 'input': 'hello' else 'messages': [],
        'tools': [
          {'name': 'lookup'},
        ],
      },
      nativeFormat: format,
      stream: true,
    );
  }

  test('cloud compatibility paths preserve tools, streams and credentials', () {
    for (final (connector, format, model, path) in [
      (
        'azure-openai',
        'openai.chat_completions',
        'deployment',
        '/openai/v1/chat/completions',
      ),
      ('azure-ai', 'responses', 'deployment', '/openai/v1/responses'),
      ('azure-ai', 'anthropic', 'deployment', '/anthropic/v1/messages'),
      (
        'bedrock',
        'openai.chat_completions',
        'openai.gpt-oss-120b-1:0',
        '/openai/v1/chat/completions',
      ),
      (
        'bedrock',
        'responses',
        'global.openai.gpt-5.6-sol',
        '/openai/v1/responses',
      ),
      (
        'bedrock',
        'anthropic',
        'us.anthropic.claude-sonnet-4-20250514-v1:0',
        '/anthropic/v1/messages',
      ),
      (
        'claude',
        'openai.chat_completions',
        'claude-sonnet-4',
        '/v1/chat/completions',
      ),
      (
        'gemini',
        'openai.chat_completions',
        'gemini-2.5-flash',
        '/v1beta/openai/chat/completions',
      ),
      ('xai', 'openai.chat_completions', 'grok-4', '/v1/chat/completions'),
      ('ollama', 'openai.chat_completions', 'llama', '/v1/chat/completions'),
      ('ollama', 'responses', 'llama', '/v1/responses'),
      ('ollama', 'anthropic', 'llama', '/v1/messages'),
    ]) {
      final result = request(connector, format, model);
      expect(result.uri.path, path, reason: connector);
      expect(result.uri.hasQuery, isFalse);
      expect(result.headers['Accept'], 'text/event-stream');
      expect((result.body as Map)['stream'], isTrue);
      expect((result.body as Map)['tools'], isNotEmpty);
      expect(result.uri.toString(), isNot(contains('fixture-key')));
      expect(
        result.headers.values.where((v) => v.contains('fixture-key')),
        hasLength(1),
      );
    }
  });

  test('rejects unsupported cloud deployments and regions', () {
    for (final build in [
      () => request(
        'azure-ai',
        'anthropic',
        'demo',
        resource: 'https://demo.openai.azure.com',
      ),
      () => request(
        'bedrock',
        'responses',
        'global.openai.gpt-5.6-sol',
        region: 'cn-north-1',
      ),
      () => request('bedrock', 'responses', 'openai.gpt-oss-120b-1:0'),
      () => request('bedrock', 'responses', 'openai.gpt-5.6-sol'),
      () => request('bedrock', 'anthropic', 'amazon.nova-pro-v1:0'),
      () => request('claude', 'responses', 'claude-sonnet-4'),
    ]) {
      expect(build, throwsA(isA<LlmAccountConnectorException>()));
    }
  });
}
