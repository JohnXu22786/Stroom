import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/services/skill_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
  });

  test('assistant skill IDs round-trip and older data defaults to empty', () {
    final assistant = Assistant(
      name: 'Researcher',
      prompt: 'Review papers',
      skillIds: const ['paper-review', 'citation-check'],
    );
    expect(Assistant.fromMap(assistant.toMap()).skillIds, [
      'paper-review',
      'citation-check',
    ]);
    expect(
      Assistant.fromMap({'name': 'Legacy', 'prompt': ''}).skillIds,
      isEmpty,
    );
  });

  test('library persists CRUD and assigns a new revision on edit', () async {
    final library = SkillLibrary.instance;
    final created = await library.create(
      name: 'Paper review',
      description: 'Check evidence',
      body: 'Read carefully.',
    );
    final updated = await library.update(
      created.id,
      name: 'Paper review',
      description: 'Check claims and evidence',
      body: 'Verify each claim.',
    );
    expect(updated.revision, 2);
    expect(updated.defaultAllAssistants, isTrue);
    final copy = await library.duplicate(updated.id);
    expect(copy.id, isNot(updated.id));
    expect(copy.body, updated.body);
    expect((await library.list()).map((skill) => skill.name), [
      'Paper review',
      'Paper review copy',
    ]);
    await expectLater(
      library.create(
        name: 'paper review',
        description: 'paper review skill fixture.',
        body: 'Duplicate names are rejected.',
      ),
      throwsStateError,
    );
    await library.delete(updated.id);
    expect((await library.list()).single.id, copy.id);
  });

  test(
    'skill descriptions are required for create, update, and import',
    () async {
      final library = SkillLibrary.instance;
      await expectLater(
        library.create(
          name: 'No description',
          description: '  ',
          body: 'Instructions.',
        ),
        throwsArgumentError,
      );
      final skill = await library.create(
        name: 'Documented',
        description: 'A required summary.',
        body: 'Instructions.',
      );
      await expectLater(
        library.update(
          skill.id,
          name: skill.name,
          description: '  ',
          body: skill.body,
        ),
        throwsArgumentError,
      );
      expect(
        () => SkillLibrary.parseSkillMarkdown(
          '---\nname: Missing description\n---\n\nInstructions.',
        ),
        throwsFormatException,
      );
    },
  );

  test('legacy skill records keep their explicit assistant bindings', () {
    final restored = LocalSkill.fromMap({
      'id': 'legacy-skill',
      'name': 'Legacy',
      'description': '',
      'body': 'Existing instructions',
      'revision': 1,
    });

    expect(restored.defaultAllAssistants, isFalse);
    expect(restored.toMap().containsKey('defaultAllAssistants'), isFalse);
  });

  test('legacy skills with blank descriptions remain readable and restorable',
      () async {
    const raw =
        '{"version":1,"skills":[{"id":"legacy-skill","name":"Legacy skill","description":"","body":"Existing instructions","revision":1}]}';
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'local_skill_library_v1': raw,
      'local_skill_library_backup_legacy': raw,
    });

    expect((await SkillLibrary.instance.list()).single.description, isEmpty);
    await SkillLibrary.instance.restoreBackup(
      'local_skill_library_backup_legacy',
    );
    expect((await SkillLibrary.instance.list()).single.name, 'Legacy skill');
  });

  test(
    'SKILL.md subset parses, warns, exports, and rejects malformed input',
    () {
      const markdown = '''---
name: Claim review
description: Check evidence
license: example
---
Review every source.

See references/source.md.

```bash
echo unsafe
```''';
      final preview = SkillLibrary.parseSkillMarkdown(markdown);
      expect(preview.name, 'Claim review');
      expect(preview.description, 'Check evidence');
      expect(preview.warnings, hasLength(3));
      final exported = SkillLibrary.toSkillMarkdown(
        const LocalSkill(
          id: 'test-id',
          name: 'Claim review',
          description: 'Check evidence',
          body: 'Review every source.',
        ),
      );
      final roundTrip = SkillLibrary.parseSkillMarkdown(exported);
      expect(roundTrip.name, preview.name);
      expect(roundTrip.body, 'Review every source.');
      expect(
        () => SkillLibrary.parseSkillMarkdown('\uFEFF$markdown'),
        throwsFormatException,
      );
      expect(
        () => SkillLibrary.parseSkillMarkdown('---\nname: [broken\n---\nbody'),
        throwsFormatException,
      );
    },
  );

  test(
    'library updates create recoverable backups that can be restored',
    () async {
      final library = SkillLibrary.instance;
      final original = await library.create(
        name: 'First',
        description: 'First skill fixture.',
        body: 'Original body.',
      );
      await library.update(
        original.id,
        name: 'Changed',
        description: 'Changed skill fixture.',
        body: 'Updated body.',
      );
      final backups = await library.backupKeys();
      expect(backups, hasLength(1));
      expect((await library.readBackup(backups.single)).single.name, 'First');
      await library.restoreBackup(backups.single);
      expect((await library.list()).single.body, 'Original body.');
    },
  );
  test('normal library decoding rejects illegal IDs and revisions', () async {
    for (final row in [
      {
        'id': '../outside',
        'name': 'Unsafe ID',
        'description': '',
        'body': 'Body',
        'revision': 1,
      },
      {
        'id': 'valid-id',
        'name': 'Bad revision',
        'description': '',
        'body': 'Body',
        'revision': 0,
      },
    ]) {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'local_skill_library_v1': jsonEncode({
          'version': 1,
          'skills': [row],
        }),
      });
      await expectLater(SkillLibrary.instance.list(), throwsFormatException);
    }
  });

  test('backup decoding rejects illegal IDs and revisions', () async {
    for (final row in [
      {
        'id': 'space id',
        'name': 'Unsafe ID',
        'description': '',
        'body': 'Body',
        'revision': 1,
      },
      {
        'id': 'valid-id',
        'name': 'Bad revision',
        'description': '',
        'body': 'Body',
        'revision': -1,
      },
    ]) {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'local_skill_library_backup_test': jsonEncode({
          'version': 1,
          'skills': [row],
        }),
      });
      await expectLater(
        SkillLibrary.instance.readBackup('local_skill_library_backup_test'),
        throwsFormatException,
      );
    }
  });

  testWidgets('skill writes complete in a widget test zone', (tester) async {
    await SkillLibrary.instance.create(
      name: 'Zone one',
      description: 'Zone one skill fixture.',
      body: 'First.',
    );
    expect((await SkillLibrary.instance.list()).single.name, 'Zone one');
  }, timeout: const Timeout(Duration(seconds: 10)));

  testWidgets('skill writes continue in the next widget test zone', (
    tester,
  ) async {
    await SkillLibrary.instance.create(
      name: 'Zone two',
      description: 'Zone two skill fixture.',
      body: 'Second.',
    );
    expect((await SkillLibrary.instance.list()).single.name, 'Zone two');
  }, timeout: const Timeout(Duration(seconds: 10)));
}
