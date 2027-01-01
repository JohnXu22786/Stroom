import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/mcp.dart';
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

  test('preview metadata preserves description and identifies missing inputs',
      () {
    final configs = McpImportService.parse(
      '{"mcpServers":{"local":{"command":"npx","description":"Reads a project folder","args":["-y","@team/server","--root=<project-path>"],"env":{"API_KEY":"YOUR_API_KEY","READY":"actual-value","EMPTY_KEY":"EMPTY_KEY"}},"remote":{"url":"https://example.test/mcp","headers":{"Authorization":"Bearer "}}}}',
    );
    final local = configs.first;
    final remote = configs.last;

    expect(local.description, 'Reads a project folder');
    expect(McpServerConfig.fromMap(local.toMap())?.description,
        'Reads a project folder');
    expect(McpImportService.sanitizedReviewInput([local]),
        isNot(contains('Reads a project folder')));
    expect(McpImportService.placeholderFields(local), ['API_KEY', 'EMPTY_KEY']);
    expect(McpImportService.placeholderFields(remote), ['Authorization']);
    expect(McpImportService.placeholderArgumentPositions(local), [3]);
    expect(McpImportService.missingNpxPackage(local), isFalse);
    expect(
        McpImportService.missingNpxPackage(McpImportService.parse(
                '{"mcpServers":{"empty":{"command":"npx","args":["-y"]}}}')
            .single),
        isTrue);
    final npxPackageOption = McpImportService.parse(
      '{"mcpServers":{"option":{"command":"npx","args":["--package=@team/server","server"]}}}',
    ).single;
    expect(McpImportService.missingNpxPackage(npxPackageOption), isFalse);
    final separateNpxPackageOption = McpImportService.parse(
      '{"mcpServers":{"option":{"command":"npx","args":["-p","@team/server","server"]}}}',
    ).single;
    expect(
        McpImportService.missingNpxPackage(separateNpxPackageOption), isFalse);
    final registryOption = McpImportService.parse(
      '{"mcpServers":{"option":{"command":"npx","args":["--registry=https://registry.npmjs.org","@team/server"]}}}',
    ).single;
    expect(McpImportService.missingNpxPackage(registryOption), isFalse);
    final emptyNpxPackageOption = McpImportService.parse(
      '{"mcpServers":{"option":{"command":"npx","args":["--package="]}}}',
    ).single;
    expect(McpImportService.missingNpxPackage(emptyNpxPackageOption), isTrue);
    expect(McpImportService.placeholderFields(local),
        isNot(contains('actual-value')));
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

  test('sanitizes and bounds review reports before persistence', () {
    final configs = McpImportService.parse(
      '{"mcpServers":{"local":{"command":"npx","args":["@sample/server","--token","private-argument"],"env":{"TOKEN":"private-env","SHORT":"q7","END":"endSecret9"}},"remote":{"url":"https://user:private-pass@example.test/private/path?token=private-url","headers":{"Authorization":"private-header"}}}}',
    );
    final report = McpImportService.sanitizeReviewReport(
      'Avoid private-env and private-header. Found https://user:private-pass@example.test/private/path?token=private-url. Echo private-url and private-pass separately. Also private-argument and Bearer abcdefghijklmnop. api_key=abcdef1234567890 token:fedcba0987654321 short value q7. endSecret9',
      configs,
    );
    expect(report, isNot(contains('private-env')));
    expect(report, isNot(contains('private-header')));
    expect(report, isNot(contains('private-url')));
    expect(report, isNot(contains('private-pass')));
    expect(report, isNot(contains('private/path')));
    expect(report, isNot(contains('private-argument')));
    expect(report, isNot(contains('abcdefghijklmnop')));
    expect(report, isNot(contains('abcdef1234567890')));
    expect(report, isNot(contains('fedcba0987654321')));
    expect(report, isNot(contains('q7')));
    expect(report, isNot(contains('endSecret9')));
    expect(report, contains('example.test'));
    expect(McpImportService.sanitizeReviewReport('x' * 5000, configs).length,
        4000);
  });

  test('invalidates prior review records when a config is edited', () {
    final invalidated = McpImportService.invalidateReviewRecord(
      {
        'status': 'reviewed',
        'provider': 'Example',
        'model': 'model-1',
        'report': 'Previous report',
        'reviewedAt': '2026-01-01T00:00:00Z',
      },
      at: DateTime.utc(2026, 2, 3),
    );
    expect(invalidated['status'], 'invalidated');
    expect(invalidated['invalidatedAt'], '2026-02-03T00:00:00.000Z');
    expect(invalidated['report'], 'Previous report');
    expect(invalidated['provider'], 'Example');
  });
}
