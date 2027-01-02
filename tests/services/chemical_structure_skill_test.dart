import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/chat/render/markdown_math.dart';
import 'package:stroom/services/builtin_skills.dart';
import 'package:stroom/services/capability_permissions.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:stroom/services/skill_tool_service.dart';
import 'package:stroom/widgets/science/scientific_diagram.dart';

import '../pages/chat/render/chat_markdown_test.dart' show host;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const id = kChemicalStructureSkillId;
  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'the model sees both trigger and exclusion before loading examples',
    () async {
      final catalog = await SkillToolService.availableSkillCatalog();
      final tool = SkillToolService.definitionForCatalog(catalog);
      expect(tool.description, contains('draw aspirin'));
      expect(tool.description, contains('balance ethanol combustion'));
      expect(tool.description, isNot(contains('```smiles')));
      final listing = (await SkillToolService.skillById(id))!;
      expect(listing.body, isEmpty);
      final loaded = <String>{};
      Future<SkillLoadResult> load({
        Set<String> manual = const {},
        Set<String> allowed = const {id},
      }) =>
          SkillToolService.loadSkillResult(
            id,
            allowedIds: allowed,
            manualIds: manual,
            loadedIds: loaded,
          );
      expect((await load(allowed: {})).loaded, isFalse);
      expect((await load(manual: {id})).loaded, isFalse);
      final result = await load();
      expect(result.loaded, isTrue);
      expect(result.name, 'Chemical Structure Drawing');
      expect(result.content, SkillToolService.bodyFor(listing));
      expect((await load()).loaded, isFalse);
      final budget = SkillToolRequestBudget(
        allowedIds: {id},
        manualIds: {},
        initialChars: 0,
        maxChars: 10000,
      );
      final receipts = <String>[];
      final auto = await budget.load(id, onSuccess: receipts.add);
      final manual = SkillToolService.formatManualPrompt({
        id: (listing.name, result.content),
      });
      expect(auto, manual);
      expect(auto, contains(result.content));
      await budget.load(id, onSuccess: receipts.add);
      expect(receipts, [listing.name]);
    },
  );

  test(
    'assistant exceptions and global gates leave Intelligent UI independent',
    () async {
      final store = CapabilityPermissionStore.instance;
      final assistant = Assistant(name: 'A', prompt: '');
      expect(await store.allowedSkillIdsFor(assistant), contains(id));
      final excluded = assistant.copyWith(deniedSkillIds: {id});
      expect(await store.allowedSkillIdsFor(excluded), isNot(contains(id)));
      await store.write(const CapabilityPermissions(disabledSkillIds: {id}));
      final ids = await store.allowedSkillIdsFor(assistant);
      expect(ids, isNot(contains(id)));
      expect(ids, contains(kIntelligentUiCapabilityId));
    },
  );

  test('local records cannot shadow the built-in', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'local_skill_library_v1',
      jsonEncode({
        'version': 1,
        'skills': [
          {'id': id, 'name': 'Fake', 'description': '', 'body': 'fake'},
        ],
      }),
    );
    await expectLater(SkillLibrary.instance.catalog(), throwsFormatException);
    expect(await SkillLibrary.instance.getById(id), isNull);
    expect(
      (await SkillToolService.skillById(id))!.name,
      'Chemical Structure Drawing',
    );
  });

  testWidgets('all six examples use the intended chat renderer', (
    tester,
  ) async {
    final body = BuiltinSkills.instructions(id)!;
    final diagrams = RegExp(r'```(\w+)\n([\s\S]*?)\n```').allMatches(body);
    expect(diagrams.map((m) => m[1]), ['smiles', 'chemfig', 'tikz']);
    for (final m in diagrams) {
      await tester.pumpWidget(host(m[0]!));
      await tester.pump();
      final diagram = tester.widget<ScientificDiagram>(
        find.byType(ScientificDiagram),
      );
      expect(diagram.language, m[1]);
      expect(diagram.source.trim(), m[2]);
    }
    final equations =
        RegExp(r'\$+[^\n$]+\$+').allMatches(body.split('```').last);
    expect(equations, hasLength(3));
    for (final m in equations) {
      await tester.pumpWidget(host(m[0]!));
      await tester.pumpAndSettle();
      expect(find.byType(MathFormula), findsOneWidget);
      expect(find.byType(MathSource), findsNothing);
      expect(find.byType(ScientificDiagram), findsNothing);
    }
  });
}
