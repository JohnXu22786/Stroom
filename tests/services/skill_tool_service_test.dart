import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/skill_tool_service.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('load_skill reads only IDs authorized for this assistant', () async {
    var reads = 0;
    final loaded = <String>{};
    final body = await SkillToolService.loadSkill(
      'allowed-id',
      allowedIds: {'allowed-id'},
      loadedIds: loaded,
      listSkills: () async {
        reads++;
        return const [
          LocalSkill(
            id: 'allowed-id',
            name: 'Review',
            description: '',
            body: 'Private instructions',
          ),
          LocalSkill(
            id: 'other-id',
            name: 'Other',
            description: '',
            body: 'Other assistant instructions',
          ),
        ];
      },
    );
    final denied = await SkillToolService.loadSkill(
      'other-id',
      allowedIds: {'allowed-id'},
      loadedIds: loaded,
      listSkills: () async {
        reads++;
        return const [];
      },
    );

    expect(body, 'Private instructions');
    expect(denied, 'Skill is not available to this assistant.');
    expect(reads, 1);
  });

  test(
    'built-in Intelligent UI resolves to fenced registry instructions',
    () async {
      final loaded = await SkillToolService.loadSkillResult(
        'builtin:intelligent_ui',
        allowedIds: {'builtin:intelligent_ui'},
        loadedIds: {},
        listSkills: () async => const [],
      );

      expect(loaded.loaded, isTrue);
      expect(loaded.content, contains('```openui'));
      expect(loaded.content, contains('root = Col(...)'));
      expect(loaded.content, contains('Card('));
      expect(loaded.content, isNot(contains('HtmlView(')));
      expect(loaded.content, isNot(contains('Link(')));
      expect(loaded.content, isNot(contains("@OpenUrl")));
      expect(loaded.content, isNot(contains("@CopyToClipboard")));
      expect(loaded.content, isNot(contains('SearchImage(')));
      expect(loaded.content, isNot(contains('Query(')));
      expect(loaded.content, contains('ordinary Markdown outside them'));
      expect(loaded.content, isNot(contains('ENTIRE response must be valid')));
    },
  );

  test('manual or repeated skill loads do not return the body again', () async {
    const body = 'Do not duplicate';
    final loaded = <String>{};
    Future<List<LocalSkill>> listSkills() async => const [
          LocalSkill(
              id: 'skill-id', name: 'Review', description: '', body: body),
        ];

    final manual = await SkillToolService.loadSkill(
      'skill-id',
      allowedIds: {'skill-id'},
      manualIds: {'skill-id'},
      loadedIds: loaded,
      listSkills: listSkills,
    );
    final first = await SkillToolService.loadSkill(
      'skill-id',
      allowedIds: {'skill-id'},
      loadedIds: loaded,
      listSkills: listSkills,
    );
    final repeated = await SkillToolService.loadSkill(
      'skill-id',
      allowedIds: {'skill-id'},
      loadedIds: loaded,
      listSkills: listSkills,
    );

    expect(manual, contains('already included'));
    expect(first, body);
    expect(repeated, contains('already loaded'));
  });

  test('request body snapshots redact manual and automatic skill text', () {
    final body = SkillToolService.redactRequestBody(
      {
        'system': 'prompt: secret instructions',
        'messages': [
          {'role': 'tool', 'content': 'secret instructions'},
          {'role': 'user', 'content': 'unrelated question'},
        ],
      },
      ['secret instructions'],
    );

    expect(body['system'], 'prompt: [skill content redacted]');
    expect(
      (body['messages'] as List).first['content'],
      '[skill content redacted]',
    );
    expect((body['messages'] as List).last['content'], 'unrelated question');
  });

  test('history result never includes the loaded skill body', () {
    const body = 'secret prompt contents';

    final history = SkillToolService.historySafeResult(body);

    expect(history, isNot(contains(body)));
    expect(history, contains('omitted from chat history'));
  });

  test('concurrent tool loads share the cap of four per request', () async {
    SharedPreferences.setMockInitialValues({});
    final skills = [
      for (var i = 0; i < 5; i++)
        await SkillLibrary.instance.create(
          name: 'Concurrent $i',
          description: 'Concurrent $i skill fixture.',
          body: 'instructions $i',
        ),
    ];
    final budget = SkillToolRequestBudget(
      allowedIds: skills.map((skill) => skill.id).toSet(),
      manualIds: const {},
      initialChars: 0,
      maxChars: 1000,
    );

    final results = await Future.wait(
      skills.map((skill) => budget.load(skill.id)),
    );

    expect(
      results.where(
        (result) =>
            result.contains('<skill_content') &&
            result.contains('instructions '),
      ),
      hasLength(4),
    );
    expect(
      results.where((result) => result.contains('load limit')),
      hasLength(1),
    );
  });

  test(
    'concurrent loads count initial chars before granting body budget',
    () async {
      SharedPreferences.setMockInitialValues({});
      final skills = [
        await SkillLibrary.instance.create(
          name: 'Budget A',
          description: 'Budget A skill fixture.',
          body: '1234',
        ),
        await SkillLibrary.instance.create(
          name: 'Budget B',
          description: 'Budget B skill fixture.',
          body: '5678',
        ),
      ];
      final budget = SkillToolRequestBudget(
        allowedIds: skills.map((skill) => skill.id).toSet(),
        manualIds: const {},
        initialChars: 6,
        maxChars: 10,
      );

      final results = await Future.wait(
        skills.map((skill) => budget.load(skill.id)),
      );

      expect(
        results.where(
          (result) => result.contains('1234') || result.contains('5678'),
        ),
        hasLength(1),
      );
      expect(
        results.where((result) => result.contains('content budget')),
        hasLength(1),
      );
    },
  );

  test(
    'valid skill bodies beginning with Skill is still count and redact',
    () async {
      SharedPreferences.setMockInitialValues({});
      const body = 'Skill is a private instruction, not a loader error.';
      final skill = await SkillLibrary.instance.create(
        name: 'Prefix body',
        description: 'Prefix body skill fixture.',
        body: body,
      );
      final budget = SkillToolRequestBudget(
        allowedIds: {skill.id},
        manualIds: const {},
        initialChars: 0,
        maxChars: body.length,
      );

      final loaded = await budget.load(skill.id);
      expect(
        loaded,
        contains('<skill_content id="${skill.id}" name="Prefix body">'),
      );
      expect(loaded, contains('Skill is a private instruction'));
      expect(budget.contentFor(skill.id), body);
      expect(budget.nameFor(skill.id), 'Prefix body');
      expect(
        SkillToolService.redactRequestBody(
          {'content': body},
          [budget.contentFor(skill.id)!],
        )['content'],
        '[skill content redacted]',
      );
    },
  );

  test('skill tool follows default and explicit tool enablement', () {
    final allTools = [SkillToolService.definition];

    expect(
      resolveEnabledToolNames(
        allTools: allTools,
        savedEnabledNames: const {},
        hasExplicitSavedPrefs: false,
      ),
      {kLoadSkillToolName},
    );
    expect(
      resolveEnabledToolNames(
        allTools: allTools,
        savedEnabledNames: const {},
        hasExplicitSavedPrefs: true,
      ),
      isEmpty,
    );
  });
}
