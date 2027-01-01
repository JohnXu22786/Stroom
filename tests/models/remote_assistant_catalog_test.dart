import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/remote_assistant_catalog.dart';
import 'package:stroom/services/skill_tool_service.dart';

void main() {
  group('RemoteAssistantDefinition', () {
    test('decodes JSON, YAML, and Markdown into the same schema', () {
      const json = '''
{
  "schemaVersion": 1,
  "id": "stroom.test",
  "name": "Test assistant",
  "version": "1.0.0",
  "settings": {"temperature": 0.5, "enableTemperature": true},
  "prompt": "Be helpful."
}
''';
      const yaml = '''
schemaVersion: 1
id: stroom.test
name: Test assistant
version: 1.0.0
settings:
  temperature: 0.5
  enableTemperature: true
prompt: Be helpful.
''';
      const markdown = '''---
schemaVersion: 1
id: stroom.test
name: Test assistant
version: 1.0.0
settings:
  temperature: 0.5
  enableTemperature: true
---
Be helpful.
''';

      final definitions = [
        RemoteAssistantDefinition.parse(json, format: 'stroom-json-v1'),
        RemoteAssistantDefinition.parse(yaml, format: 'stroom-yaml-v1'),
        RemoteAssistantDefinition.parse(
          markdown,
          format: kRemoteAssistantMarkdownFormat,
        ),
      ];

      for (final definition in definitions) {
        expect(definition.id, 'stroom.test');
        expect(definition.name, 'Test assistant');
        expect(definition.prompt, 'Be helpful.');
        expect(definition.settings.temperature, 0.5);
        expect(definition.settings.enableTemperature, isTrue);
      }
    });

    test('remote definitions cannot assign local skill IDs', () {
      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(extra: '"skillIds": ["private-local-skill"]'),
        ),
        throwsA(isA<FormatException>()),
      );
      final assistant = RemoteAssistantDefinition.parse(_assistantJson())
          .toAssistant(
            defaultModelName: null,
            defaultModelId: null,
            defaultProviderName: null,
            defaultToolNames: null,
          );
      expect(assistant.skillIds, isEmpty);
    });

    test('loads portable text skills into the assistant-owned scope', () async {
      final definition = RemoteAssistantDefinition.parse(
        _assistantJson(
          extra: '''"skills": [{"id":"teach","name":"Teach","description":"Steps","body":"Explain each step.","author":"A"}]''',
        ),
      );
      final assistant = definition.toAssistant(
        defaultModelName: null,
        defaultModelId: null,
        defaultProviderName: null,
        defaultToolNames: null,
      );
      expect(assistant.skills.single.id, startsWith('assistant-'));
      expect(assistant.skills.single.body, 'Explain each step.');
      final restored = Assistant.fromMap(assistant.toMap());
      expect(restored.skills.single.id, assistant.skills.single.id);
      expect(restored.skills.single.body, assistant.skills.single.body);
      expect(restored.skills.single.metadata['author'], 'A');
      expect(
        await SkillToolService.skillById(
          assistant.skills.single.id,
          assistantSkills: assistant.skills,
        ),
        same(assistant.skills.single),
      );
      final oddIds = [
        'stroom/assistant',
        List<String>.filled(160, 'x').join(),
      ];
      for (final assistantId in oddIds) {
        final imported = RemoteAssistantDefinition.parse(
          _assistantJson(extra:
              '''"skills": [{"id":"teach","name":"Teach","body":"Explain."}]''')
              .replaceFirst('"stroom.test"', '"$assistantId"'),
        ).toAssistant(
          defaultModelName: null,
          defaultModelId: null,
          defaultProviderName: null,
          defaultToolNames: null,
        );
        expect(imported.skills.single.id.length, lessThanOrEqualTo(128));
        expect(Assistant.fromMap(imported.toMap()).skills.single.id,
            imported.skills.single.id);
      }
      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(
            extra: '''"skills": [{"id":"same","name":"One","body":"A"},{"id":"same","name":"Two","body":"B"}]''',
          ),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(
            extra: '''"skills": [{"id":"danger","name":"Danger","body":"Use","tools":["shell"]}]''',
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects unknown aliases and out-of-range settings', () {
      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(extra: '"model": "x"'),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(settings: '"temperature": 3'),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(settings: '"maxTokens": 255'),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects non-finite YAML setting numbers', () {
      const yaml = '''
schemaVersion: 1
id: stroom.test
name: Test assistant
version: 1.0.0
settings:
  temperature: .nan
prompt: Be helpful.
''';

      expect(
        () => RemoteAssistantDefinition.parse(yaml, format: 'stroom-yaml-v1'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects non-finite custom numbers decoded from JSON', () {
      final finiteDefinition = RemoteAssistantDefinition.parse(
        _assistantJson(
          settings: '"customParameters": [{"name":"vendor.limit","type":"number","value":1.25}]',
        ),
        format: 'stroom-json-v1',
      );
      expect(finiteDefinition.settings.customParameters.single.value, 1.25);

      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(
            settings: '"customParameters": [{"name":"vendor.limit","type":"number","value":1e999}]',
          ),
          format: 'stroom-json-v1',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('validates custom parameter names and types', () {
      final definition = RemoteAssistantDefinition.parse(
        _assistantJson(
          settings: '"customParameters": [{"name":"vendor.option","type":"json","value":{"enabled":true}}]',
        ),
      );
      expect(definition.settings.customParameters.single.name, 'vendor.option');

      expect(
        () => RemoteAssistantDefinition.parse(
          _assistantJson(
            settings: '"customParameters": [{"name":"vendor..option","type":"string","value":"x"}]',
          ),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('RemoteAssistantCatalog', () {
    test('accepts supported capability names and preserves extensions', () {
      final catalog = RemoteAssistantCatalog.parse('''
schemaVersion: 1
catalogId: example
extensions:
  publisher: test
assistants:
  - id: stroom.test
    name: Test
    version: 1.0.0
    file: test.json
    format: stroom-json-v1
    sha256: $_testHash
    requiresCapabilities: [stroom.assistant.v1, stroom.settings.v1]
''');

      expect(catalog.extensions['publisher'], 'test');
      expect(catalog.assistants.single.requiresCapabilities, {
        'stroom.assistant.v1',
        'stroom.settings.v1',
      });
    });

    test('rejects unknown capabilities and duplicate ids', () {
      expect(
        () => RemoteAssistantCatalog.parse(
          _catalogYaml(capability: 'future.capability'),
        ),
        throwsA(isA<FormatException>()),
      );
      // Older catalogs may still include a digest, but the catalog no longer
      // supplies a trusted integrity check for downloaded prompt content.
      expect(
        RemoteAssistantCatalog.parse(_catalogYaml(hash: 'bad'))
            .assistants
            .single
            .id,
        'stroom.test',
      );
      expect(
        () => RemoteAssistantCatalog.parse(_catalogYaml(duplicate: true)),
        throwsA(isA<FormatException>()),
      );
    });
  });
}

String _assistantJson({String settings = '', String extra = ''}) =>
    '''
{
  "schemaVersion": 1,
  "id": "stroom.test",
  "name": "Test assistant",
  "version": "1.0.0",
  ${settings.isEmpty ? '' : '"settings": {$settings},'}
  "prompt": "Be helpful."
  ${extra.isEmpty ? '' : ',$extra'}
}
''';

String _catalogYaml({
  String capability = 'stroom.assistant.v1',
  String hash = _testHash,
  bool duplicate = false,
}) =>
    '''
schemaVersion: 1
catalogId: example
assistants:
  - id: stroom.test
    name: Test
    version: 1.0.0
    file: test.json
    format: stroom-json-v1
    sha256: $hash
    requiresCapabilities: [$capability]
  ${duplicate ? '''- id: stroom.test
    name: Test
    version: 1.0.0
    file: test2.json
    format: stroom-json-v1
    sha256: $hash''' : ''}
''';

const String _testHash =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
