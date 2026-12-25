import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/mcp_import_service.dart';

void main() {
  test('imports structured stdio and HTTP configurations without execution',
      () {
    final configs = McpImportService.parse(
        '''{"mcpServers":{"local":{"command":"npx","args":["-y","@sample/server"],"env":{"TOKEN":"private"}},"remote":{"url":"https://example.test/sse?token=private","headers":{"Authorization":"private"}}}}''');
    expect(configs, hasLength(2));
    expect(configs.first.args, ['-y', '@sample/server']);
    expect(configs.last.url, contains('token=private'));
    final review = McpImportService.sanitizedReviewInput(configs);
    expect(review, contains('@sample/server'));
    expect(review, contains('example.test'));
    expect(review, isNot(contains('private')));
    expect(review, isNot(contains('/sse')));
    final withSecretArgument = McpImportService.parse(
      '{"mcpServers":{"x":{"command":"npx","args":["-y","@safe/server","--token","privateKey123"]}}}',
    );
    final secretSafe =
        McpImportService.sanitizedReviewInput(withSecretArgument);
    expect(secretSafe, contains('@safe/server'));
    expect(secretSafe, isNot(contains('privateKey123')));
    final flagAfterPackage = McpImportService.parse(
      '{"mcpServers":{"x":{"command":"npx","args":["@safe/server","-y","privateKey456"]}}}',
    );
    expect(McpImportService.sanitizedReviewInput(flagAfterPackage),
        isNot(contains('privateKey456')));
    final inlineCommand = McpImportService.parse(
      '{"mcpServers":{"x":{"command":"npx server --token privateCommand"}}}',
    );
    final windowsCommand = McpImportService.parse(
      '{"mcpServers":{"x":{"command":"C:\\\\Users\\\\privateUser\\\\node.exe"}}}',
    );
    final commandReview =
        '${McpImportService.sanitizedReviewInput(inlineCommand)} ${McpImportService.sanitizedReviewInput(windowsCommand)}';
    expect(commandReview, isNot(contains('privateCommand')));
    expect(commandReview, isNot(contains('privateUser')));
    expect(
        () => McpImportService.parse(
            '{"mcpServers":{"local":{"command":"npx"}," local ":{"command":"npx"}}}'),
        throwsFormatException);
  });

  test('rejects invalid args and non-standard JSON shapes', () {
    expect(
        () => McpImportService.parse('{"servers":{}}'), throwsFormatException);
    expect(
        () => McpImportService.parse(
            '{"mcpServers":{"x":{"command":"npx","args":[3]}}}'),
        throwsFormatException);
    expect(
        () => McpImportService.parse(
            '{"mcpServers":{"remote":{"url":"ftp://example.test/server"}}}'),
        throwsFormatException);
  });

  test('puts immutable review instructions in the endpoint-supported field',
      () {
    final openAiMessages = McpImportService.reviewMessages(
      'summary',
      endpointType: 'openai',
    );
    expect(openAiMessages.first['role'], 'system');
    expect(
        openAiMessages.first['content'], McpImportService.reviewSystemPrompt);
    expect(McpImportService.reviewSystemArgument('openai'), isNull);

    final anthropicMessages = McpImportService.reviewMessages(
      'summary',
      endpointType: 'anthropic',
    );
    expect(anthropicMessages, hasLength(1));
    expect(McpImportService.reviewSystemArgument('anthropic'),
        McpImportService.reviewSystemPrompt);
  });

  test('review deadline cancels a stalled request', () async {
    final token = CancelToken();
    final stalled = Completer<String>();
    await expectLater(
      McpImportService.withReviewDeadline(
        () => stalled.future,
        token,
        timeout: const Duration(milliseconds: 1),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(token.isCancelled, isTrue);
  });

  test('endpoint labels distinguish routes without showing path or query', () {
    final first = McpImportService.safeEndpointLabel(
        'https://gateway.example/chat?tenant=alpha-secret');
    final second = McpImportService.safeEndpointLabel(
        'https://gateway.example/chat?tenant=beta-secret');
    expect(first, isNot(second));
    expect(first, contains('gateway.example'));
    expect(first, contains('route #'));
    expect(first, isNot(contains('alpha-secret')));
    expect(second, isNot(contains('beta-secret')));
  });
}
