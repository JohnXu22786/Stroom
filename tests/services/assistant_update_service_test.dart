import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/services/assistant_catalog_service.dart';
import 'package:stroom/services/assistant_update_service.dart';

void main() {
  group('AssistantUpdateService', () {
    test('compares SemVer monotonically and refuses malformed versions', () {
      expect(AssistantUpdateService.compareVersions('1.2.3', '1.2.4'), -1);
      expect(AssistantUpdateService.compareVersions('1.0.0', '3.0.0'), -1);
      expect(AssistantUpdateService.compareVersions('3.0.0', '1.0.0'), 1);
      expect(AssistantUpdateService.compareVersions('2.0.0', '1.9.9'), 1);
      expect(AssistantUpdateService.compareVersions('1.2.3', '1.2.3'), 0);
      expect(
        AssistantUpdateService.compareVersions('2.0.0-rc.2', '2.0.0-rc.10'),
        -1,
      );
      expect(
        AssistantUpdateService.compareVersions('2.0.0-rc.10', '2.0.0'),
        -1,
      );
      expect(AssistantUpdateService.compareVersions('latest', '2.0.0'), isNull);
      expect(AssistantUpdateService.isHigherVersion('1.0.0', '1.0.1'), isTrue);
      expect(AssistantUpdateService.isHigherVersion('1.0.0', '1.0.0'), isFalse);
      expect(AssistantUpdateService.isHigherVersion(null, '1.0.0'), isFalse);
      expect(
        AssistantUpdateService.isOfficialVersionSuppressed('2.0.0', '2.0.0'),
        isTrue,
      );
      expect(
        AssistantUpdateService.isOfficialVersionSuppressed('2.0.0', '3.0.0'),
        isFalse,
      );
      expect(
        AssistantUpdateService.compareVersions('1.2.3-a..b', '1.2.3'),
        isNull,
      );
      expect(
        AssistantUpdateService.compareVersions('1.2.3-01', '1.2.3'),
        isNull,
      );
      expect(
        AssistantUpdateService.compareVersions('1.2.3+build..meta', '1.2.3'),
        isNull,
      );
    });

    test('detects local prompt edits and unknown legacy baselines', () {
      final prompt = 'Original';
      final baseline = AssistantUpdateService.promptFingerprint(prompt);
      expect(
        AssistantUpdateService.promptWasEdited(
          Assistant(
            name: 'Trusted',
            prompt: prompt,
            remotePromptFingerprint: baseline,
          ),
        ),
        isFalse,
      );
      expect(
        AssistantUpdateService.promptWasEdited(
          Assistant(
            name: 'Edited',
            prompt: 'Changed',
            remotePromptFingerprint: baseline,
          ),
        ),
        isTrue,
      );
      expect(
        AssistantUpdateService.promptWasEdited(
          Assistant(name: 'Legacy', prompt: prompt),
        ),
        isTrue,
      );
    });

    test('automatic checks follow the assistant subscription preference', () {
      expect(
        AssistantUpdateService.shouldCheckOnOpen(
          Assistant(name: 'Off', prompt: 'Prompt', remoteUpdatePolicy: 'off'),
        ),
        isFalse,
      );
      expect(
        AssistantUpdateService.shouldCheckOnOpen(
          Assistant(
            name: 'Subscribed',
            prompt: 'Prompt',
            remoteUpdatePolicy: 'notify',
          ),
        ),
        isTrue,
      );
      expect(
        AssistantUpdateService.shouldCheckOnOpen(
          Assistant(
            name: 'Legacy subscription',
            prompt: 'Prompt',
            remoteUpdatePolicy: 'automatic',
          ),
        ),
        isTrue,
      );
      expect(
        AssistantUpdateService.shouldCheckOnOpen(
          Assistant(name: 'Legacy', prompt: 'Prompt'),
        ),
        isFalse,
      );
      expect(
        AssistantUpdateService.shouldCheckOnOpen(
          Assistant(name: 'Legacy official', prompt: 'Prompt', official: true),
        ),
        isTrue,
      );
      expect(
        AssistantUpdateService.shouldCheckOnOpen(
          Assistant(
            name: 'Unsubscribed official',
            prompt: 'Prompt',
            official: true,
            remoteUpdatePolicy: 'off',
          ),
        ),
        isFalse,
      );
      expect(
        AssistantUpdateService.shouldCheckOnOpen(
          Assistant(
              name: 'Manual', prompt: 'Prompt', remoteUpdatePolicy: 'off'),
          manual: true,
        ),
        isTrue,
      );
    });

    test('auto-apply is limited to opted-in unchanged updates', () {
      final legacyAutomatic = Assistant(
        name: 'Legacy remote',
        prompt: 'Prompt',
        remoteUpdatePolicy: 'automatic',
      );
      expect(
        AssistantUpdateService.shouldAutoApply(
          assistant: legacyAutomatic,
          officialVersionIsHigher: false,
          promptEdited: false,
          promptChanged: false,
          skillsChanged: false,
        ),
        isTrue,
      );
      expect(
        AssistantUpdateService.shouldAutoApply(
          assistant: legacyAutomatic,
          officialVersionIsHigher: false,
          promptEdited: false,
          promptChanged: false,
          skillsChanged: true,
        ),
        isFalse,
      );
      expect(
        AssistantUpdateService.shouldAutoApply(
          assistant: Assistant(
              name: 'New preference',
              prompt: 'Prompt',
              remoteUpdatePolicy: 'notify'),
          officialVersionIsHigher: false,
          promptEdited: false,
          promptChanged: false,
          skillsChanged: false,
        ),
        isFalse,
      );
      expect(
        AssistantUpdateService.shouldAutoApply(
          assistant:
              Assistant(name: 'Official', prompt: 'Prompt', official: true),
          officialVersionIsHigher: true,
          promptEdited: false,
          promptChanged: false,
          skillsChanged: false,
        ),
        isTrue,
      );
      expect(
        AssistantUpdateService.shouldAutoApply(
          assistant:
              Assistant(name: 'Official', prompt: 'Prompt', official: true),
          officialVersionIsHigher: true,
          promptEdited: false,
          promptChanged: true,
          skillsChanged: false,
        ),
        isFalse,
      );
    });

    test('safety review content includes changed remote skills', () {
      final content = AssistantUpdateService.safetyReviewContent(
        'Updated prompt',
        const [
          LocalSkill(
            id: 'assistant-safety',
            name: 'Research',
            description: 'Source research rules',
            body: 'Check primary sources.',
          ),
        ],
      );

      expect(content, contains('Updated prompt'));
      expect(content, contains('Research'));
      expect(content, contains('Check primary sources.'));
      expect(
        AssistantUpdateService.safetyReviewContent('Prompt', null),
        'Prompt',
      );
    });

    test('manual official confirmation still requires a monotonic version', () {
      expect(
        AssistantUpdateService.requiresOfficialUpdateConfirmation(
          currentVersion: '1.0.0',
          candidateVersion: '1.0.0',
          promptChanged: true,
          hasTrustedBaseline: false,
          promptEdited: false,
        ),
        isFalse,
      );
      expect(
        AssistantUpdateService.requiresOfficialUpdateConfirmation(
          currentVersion: null,
          candidateVersion: '1.0.0',
          promptChanged: true,
          hasTrustedBaseline: false,
          promptEdited: false,
        ),
        isTrue,
      );
    });
    test('returns null for local assistants without a remote source', () async {
      final assistant = Assistant(id: 'local', name: 'Local', prompt: 'Prompt');

      expect(await AssistantUpdateService.checkForUpdate(assistant), isNull);
    });

    test(
      'returns a changed direct-file version for a remote assistant',
      () async {
        final body = _assistantJson(id: 'stroom.test', version: '2.0.0');
        final service = AssistantCatalogService.testing(
          client: MockClient((request) async {
            expect(request.url.toString(), 'https://example.com/test.json');
            return http.Response(body, 200, request: request);
          }),
          addressLookup: _publicAddressLookup,
        );
        final assistant = Assistant(
          id: 'local-id',
          name: 'Test assistant',
          prompt: 'Old prompt',
          remoteFileUrl: 'https://example.com/test.json',
          remoteAssistantId: 'stroom.test',
          remoteVersion: '1.0.0',
          remoteSha256: List.filled(64, '0').join(),
        );

        final update = await AssistantUpdateService.checkForUpdate(
          assistant,
          catalogService: service,
        );
        service.close();

        expect(update, isNotNull);
        expect(update!.definition.version, '2.0.0');
        expect(update.sha256, sha256.convert(utf8.encode(body)).toString());
      },
    );

    test('detects same-version source changes using prompt content', () async {
      final oldBody = _assistantJson(id: 'stroom.test', version: '1.0.0');
      final body = oldBody.replaceFirst('Be helpful.', 'Updated prompt.');
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(body, 200, request: request),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Be helpful.',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
        remoteSha256: sha256.convert(utf8.encode(oldBody)).toString(),
      );

      final update = await AssistantUpdateService.checkForUpdate(
        assistant,
        catalogService: service,
      );
      service.close();

      expect(update, isNotNull);
      expect(update!.definition.prompt, 'Updated prompt.');
    });

    test('detects same-version source skill changes', () async {
      final oldBody = jsonEncode({
        'schemaVersion': 1,
        'id': 'stroom.test',
        'name': 'Test assistant',
        'version': '1.0.0',
        'prompt': 'Be helpful.',
        'skills': [
          {
            'id': 'research',
            'name': 'Research',
            'description': 'Research sources',
            'body': 'Check secondary sources.',
          },
        ],
      });
      final body = jsonEncode({
        'schemaVersion': 1,
        'id': 'stroom.test',
        'name': 'Test assistant',
        'version': '1.0.0',
        'prompt': 'Be helpful.',
        'skills': [
          {
            'id': 'research',
            'name': 'Research',
            'description': 'Research sources',
            'body': 'Check primary sources.',
          },
        ],
      });
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(body, 200, request: request),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Be helpful.',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
        remoteSha256: sha256.convert(utf8.encode(oldBody)).toString(),
        skills: [
          const LocalSkill(
            id: 'legacy-id',
            name: 'Research',
            description: 'Research sources',
            body: 'Check secondary sources.',
          ),
        ],
      );

      final update = await AssistantUpdateService.checkForUpdate(
        assistant,
        catalogService: service,
      );
      service.close();

      expect(update, isNotNull);
      expect(update!.definition.skills.single.body, 'Check primary sources.');
    });

    test('does not repeat skill prompts without a legacy source baseline',
        () async {
      final body = jsonEncode({
        'schemaVersion': 1,
        'id': 'stroom.test',
        'name': 'Test assistant',
        'version': '1.0.0',
        'prompt': 'Be helpful.',
        'skills': [
          {
            'id': 'research',
            'name': 'Research',
            'description': 'Research sources',
            'body': 'Check primary sources.',
          },
        ],
      });
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(body, 200, request: request),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Be helpful.',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
        skills: [
          const LocalSkill(
            id: 'local-edit',
            name: 'Research notes',
            description: 'Local skill',
            body: 'Added locally.',
          ),
        ],
      );

      expect(
        await AssistantUpdateService.checkForUpdate(
          assistant,
          catalogService: service,
        ),
        isNull,
      );
      service.close();
    });

    test('detects legacy remote skill changes without a file digest', () async {
      final body = jsonEncode({
        'schemaVersion': 1,
        'id': 'stroom.test',
        'name': 'Test assistant',
        'version': '1.0.0',
        'prompt': 'Be helpful.',
        'skills': [
          {
            'id': 'research',
            'name': 'Research',
            'description': 'Research sources',
            'body': 'Check primary sources.',
          },
        ],
      });
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(body, 200, request: request),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Be helpful.',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
        skills: [
          const LocalSkill(
            id: 'assistant-legacy-source-id',
            name: 'Research',
            description: 'Research sources',
            body: 'Check secondary sources.',
          ),
        ],
      );

      final update = await AssistantUpdateService.checkForUpdate(
        assistant,
        catalogService: service,
      );
      service.close();

      expect(update, isNotNull);
      expect(update!.definition.skills.single.body, 'Check primary sources.');
    });

    test('detects the first remote skill on a legacy assistant without digest',
        () async {
      final body = jsonEncode({
        'schemaVersion': 1,
        'id': 'stroom.test',
        'name': 'Test assistant',
        'version': '1.0.0',
        'prompt': 'Be helpful.',
        'skills': [
          {
            'id': 'research',
            'name': 'Research',
            'description': 'Research sources',
            'body': 'Check primary sources.',
          },
        ],
      });
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(body, 200, request: request),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Be helpful.',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
      );

      final update = await AssistantUpdateService.checkForUpdate(
        assistant,
        catalogService: service,
      );
      service.close();

      expect(update, isNotNull);
      expect(update!.definition.skills.single.name, 'Research');
    });

    test('detects catalog prompt changes without a catalog digest', () async {
      final oldBody = _assistantJson(id: 'stroom.test', version: '1.0.0');
      final body = oldBody.replaceFirst('Be helpful.', 'Updated prompt.');
      final catalog = jsonEncode({
        'schemaVersion': 1,
        'catalogId': 'test',
        'assistants': [
          {
            'id': 'stroom.test',
            'name': 'Test assistant',
            'emoji': '🤖',
            'version': '1.0.0',
            'file': 'test.json',
            'format': 'stroom-json-v1',
          },
        ],
      });
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response.bytes(
            utf8.encode(request.url.path == '/catalog.json' ? catalog : body),
            200,
            request: request,
          ),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Be helpful.',
        remoteCatalogUrl: 'https://example.com/catalog.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
        remoteSha256: sha256.convert(utf8.encode(oldBody)).toString(),
      );

      final update = await AssistantUpdateService.checkForUpdate(
        assistant,
        catalogService: service,
      );
      service.close();

      expect(update, isNotNull);
      expect(update!.definition.prompt, 'Updated prompt.');
    });

    test('ignores source SHA changes when prompt is unchanged', () async {
      final body = _assistantJson(id: 'stroom.test', version: '1.0.0');
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(body, 200, request: request),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Be helpful.',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
        remoteSha256: 'different-source-sha',
        remotePromptFingerprint: AssistantUpdateService.promptFingerprint(
          'Be helpful.',
        ),
      );

      expect(
        await AssistantUpdateService.checkForUpdate(
          assistant,
          catalogService: service,
        ),
        isNull,
      );
      service.close();
    });

    test('rejects a direct file whose stable assistant ID changed', () async {
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(
            _assistantJson(id: 'stroom.changed', version: '2.0.0'),
            200,
            request: request,
          ),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test assistant',
        prompt: 'Old prompt',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '1.0.0',
      );

      await expectLater(
        AssistantUpdateService.checkForUpdate(
          assistant,
          catalogService: service,
        ),
        throwsA(isA<FormatException>()),
      );
      service.close();
    });

    test('ignores a lower remote version', () async {
      final service = AssistantCatalogService.testing(
        client: MockClient(
          (request) async => http.Response(
            _assistantJson(id: 'stroom.test', version: '1.9.9'),
            200,
            request: request,
          ),
        ),
        addressLookup: _publicAddressLookup,
      );
      final assistant = Assistant(
        id: 'local-id',
        name: 'Test',
        prompt: 'Current',
        remoteFileUrl: 'https://example.com/test.json',
        remoteAssistantId: 'stroom.test',
        remoteVersion: '2.0.0',
      );
      expect(
        await AssistantUpdateService.checkForUpdate(
          assistant,
          catalogService: service,
        ),
        isNull,
      );
      service.close();
    });

    test(
      'rejects malformed version for an assistant with unknown version',
      () async {
        final service = AssistantCatalogService.testing(
          client: MockClient(
            (request) async => http.Response(
              _assistantJson(id: 'stroom.test', version: 'latest'),
              200,
              request: request,
            ),
          ),
          addressLookup: _publicAddressLookup,
        );
        final assistant = Assistant(
          id: 'local-id',
          name: 'Legacy',
          prompt: 'Current',
          remoteFileUrl: 'https://example.com/test.json',
          remoteAssistantId: 'stroom.test',
        );
        expect(
          await AssistantUpdateService.checkForUpdate(
            assistant,
            catalogService: service,
          ),
          isNull,
        );
        service.close();
      },
    );
  });
}

String _assistantJson({required String id, required String version}) => '''
{
  "schemaVersion": 1,
  "id": "$id",
  "name": "Test assistant",
  "version": "$version",
  "prompt": "Be helpful."
}
''';

Future<List<String>> _publicAddressLookup(String _) async => const [
      '93.184.216.34',
    ];
