import 'package:stroom/l10n/app_localizations_ar.dart';
import 'package:stroom/l10n/app_localizations_de.dart';
import 'package:stroom/l10n/app_localizations_es.dart';
import 'package:stroom/l10n/app_localizations_fr.dart';
import 'package:stroom/l10n/app_localizations_pt.dart';
import 'package:stroom/l10n/app_localizations_ja.dart';
import 'package:stroom/l10n/app_localizations_ko.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:stroom/l10n/app_localizations_en.dart';
import 'package:stroom/l10n/app_localizations_zh.dart';
import 'package:stroom/utils/mermaid_rule.dart';

import 'package:stroom/utils/mermaid_templates.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Wardley percentage coordinates stay intact when renaming', () {
    final doc = ChartDocument('wardley-beta\ncomponent App [60, 80]');
    final entry = doc.entries.single;
    expect(doc.apply(entry.rule, ['Web', '60', '80'], entry: entry),
        endsWith('Web [60, 80]'));
    expect(() => doc.apply(entry.rule, ['Web', '101', '80']),
        throwsFormatException);
  });
  test('Wardley links protect complete component names', () {
    final ward = ChartDocument(chartTemplate('wardley', AppLocalizationsEn()));
    final doc =
        ChartDocument(ward.apply(ward.rules.first, ['Web', '0.3', '0.6']));
    expect(doc.canDelete(doc.entries.last), isTrue);
    expect(
        doc.canDelete(
            doc.entries.firstWhere((e) => e.values.first == 'Web app')),
        isFalse);
    expect(() => doc.apply(doc.rules.first, ['Customer', '0.1', '0.2']),
        throwsFormatException);
  });
  test('Gantt dependency detection uses schedule fields, not display text', () {
    final doc = ChartDocument(
        'gantt\ntitle Support after launch\n%% link launch\nDeploy :launch, 2026-01-01, 1d\nReport after launch :r, 2026-01-10, 1d');
    final task = doc.entries.firstWhere((e) => e.rule.label == 'Task');
    expect(doc.readOnlyField(task), isNull);
    expect(doc.canDelete(task), isTrue);
    final linked =
        ChartDocument('${doc.code}\nclick launch href "https://example.com"');
    expect(linked.canDelete(task), isFalse);
  });
  test('unrelated explicit task IDs do not lock implicit milestones', () {
    final doc = ChartDocument(
        'gantt\nBuild :task1, 2026-01-01, 1d\nRelease :milestone, 2026-01-02, 0d');
    expect(doc.delete(doc.entries.last), 'gantt\nBuild :task1, 2026-01-01, 1d');
  });
  test('colons in ER labels never detach the target entity', () {
    final doc =
        ChartDocument('erDiagram\nA ||--o{ B:owns:records\nB {\n int id PK\n}');
    expect(doc.entries.first.values, ['A', 'B', 'owns:records']);
    final entity = doc.entries.firstWhere((e) => e.rule.label == 'Entity');
    expect(() => doc.apply(entity.rule, ['C'], entry: entity),
        throwsFormatException);
  });
  test('complete commit identities do not conflict with a longer label', () {
    for (final order in [
      ('Build', 'Build release'),
      ('Build release', 'Build')
    ]) {
      final doc = ChartDocument('gitGraph\ncommit id: "${order.$1}"');
      final next = ChartDocument(doc.apply(doc.rules.first, [order.$2]));
      expect(next.supportsVisual, isTrue);
      final build = next.entries.firstWhere((e) => e.values.first == 'Build');
      expect(next.readOnlyField(build), isNull);
      expect(next.delete(build), 'gitGraph\ncommit id: "Build release"');
      expect(
          () => next.apply(next.rules.first, ['Build']), throwsFormatException);
    }
  });
  test('unchanged flow edits leave bare nodes and edge spacing intact', () {
    final flow = FlowDocument('graph TD\n A-->B');
    expect(flow.rename('A', 'A', 'step'), flow.code);
    expect(flow.edgeLabel(0, ''), flow.code);
  });
  test('flow keywords cannot become sources of generated branches', () {
    for (final id in ['style', 'classDef', 'click', 'class', 'linkStyle']) {
      final doc = FlowDocument('graph TD\nA --> $id');
      expect(doc.editable, isFalse, reason: id);
      expect(() => doc.add('Review', 'step', from: id), throwsFormatException);
      expect(() => doc.connect(id, 'A', ''), throwsFormatException);
    }
  });
  test('un-padded Gantt dates work across preview, edit and calendar', () {
    final doc = ChartDocument('gantt\nBuild :a, 2026-1-2, 3d');
    expect(doc.supportsVisual, isTrue);
    final entry = doc.entries.single;
    expect(
        doc.apply(entry.rule, ['Review', ...entry.values.skip(1)],
            entry: entry),
        endsWith('Review :a, 2026-1-2, 3d'));
    expect(doc.schedule.single.start, DateTime.utc(2026, 1, 2));
    expect(doc.schedule.single.end, DateTime.utc(2026, 1, 5));
  });
  test('branches stay under the selected parent with uneven indentation', () {
    for (final header in ['mindmap', 'ishikawa-beta\nEffect']) {
      final doc = ChartDocument('$header\nRoot\n    First\n  Second');
      expect(doc.supportsVisual, isTrue);
      expect(doc.relative(doc.entries.first, 'Third', child: true),
          endsWith('Second\n  Third'));
    }
  });

  test('reject state transitions intercepted by native directives', () {
    for (final id in ['scale', 'click', 'accTitleX', 'accDescr', 'classDef']) {
      final doc =
          ChartDocument('stateDiagram-v2\nstate "Ready" as $id\nA --> B');
      final entry = doc.entries.last;
      expect(() => doc.apply(entry.rule, [id, 'B'], entry: entry),
          throwsFormatException);
      expect(ChartDocument('stateDiagram-v2\n$id --> B').entries, isEmpty);
    }
  });
  test('localized workspace labels resolve for every supported language', () {
    for (final strings in [
      AppLocalizationsEn(),
      AppLocalizationsZh(),
      AppLocalizationsAr(),
      AppLocalizationsDe(),
      AppLocalizationsEs(),
      AppLocalizationsFr(),
      AppLocalizationsPt(),
      AppLocalizationsJa(),
      AppLocalizationsKo()
    ]) {
      expect(chartCatalog(strings).values.toSet(), hasLength(28));
      for (final type in chartCatalog(strings).keys) {
        final code = chartTemplate(type, strings);
        expect(previewStatementsComplete(type, code), isTrue, reason: code);
        expect(
            type == 'flowchart'
                ? FlowDocument(code).editable
                : ChartDocument(code).supportsVisual,
            isTrue,
            reason: code);
      }
      for (final key in [
        'Newchart',
        'Visualeditor',
        'View',
        'Stacked',
        'Sidebyside'
      ]) {
        expect(strings.mermaidWorkspace(key), isNot('?'));
      }
    }
  });
  final engine = core.Mermaid(measurer: FlutterTextMeasurer());
  test('Gantt snippet tasks keep automatic IDs through visual edits', () {
    final strings = AppLocalizationsEn();
    final source = chartTemplate('gantt', strings);
    for (final next in [
      MermaidTemplates.insertSnippet(source,
          MermaidTemplates.getSnippets('gantt', strings: strings)[1].$2),
      MermaidTemplates.insertGanttDependencyTask(source, strings: strings)
    ]) {
      final doc = ChartDocument(next);
      expect(doc.supportsVisual, isTrue, reason: next);
      final task = doc.entries.last;
      expect(task.rule.label, 'Task');
      expect(
          doc.apply(task.rule, ['Extended', ...task.values.skip(1)],
              entry: task),
          next.replaceFirst(task.values.first, 'Extended'));
      expect(doc.schedule.last.entry, task);
    }
  });
  test('English class snippets keep members visually editable', () {
    final strings = AppLocalizationsEn();
    final source = chartTemplate('classDiagram', strings);
    for (final snippet
        in MermaidTemplates.getSnippets('classDiagram', strings: strings)) {
      final next = MermaidTemplates.insertSnippet(source, snippet.$2);
      final doc = ChartDocument(next);
      expect(doc.supportsVisual, isTrue, reason: next);
      if (snippet.$2.contains('attribute')) {
        final member =
            doc.entries.firstWhere((e) => e.values.contains('attribute'));
        expect(member.values.first, '新类');
        final updated =
            doc.apply(member.rule, ['新类', 'int', 'count'], entry: member);
        expect(updated, contains('class 新类["New class"]'));
        expect(engine.render(updated).nodes, isNotEmpty);
      }
    }
  });
  test('Railroad references can acquire a declaration exactly once', () {
    final doc = ChartDocument(chartTemplate('railroad', AppLocalizationsEn()));
    final next = ChartDocument(doc.apply(doc.rules.first, ['query', '"q"']));
    expect(next.code, contains('query = "q" ;'));
    final query = next.entries.last;
    expect(next.readOnlyField(query), 'Rule name');
    expect(next.canDelete(query), isFalse);
    expect(() => next.apply(next.rules.first, ['query', '"q"']),
        throwsFormatException);
  });
  test('Railroad recursive references protect names but quoted text does not',
      () {
    final doc = ChartDocument('railroad\nexpr = "n" | "(" expr ")" ;');
    final expr = doc.entries.single;
    expect(doc.supportsVisual, isTrue);
    expect(doc.readOnlyField(expr), 'Rule name');
    expect(() => doc.apply(expr.rule, ['term', expr.values.last], entry: expr),
        throwsFormatException);
    final text = ChartDocument('railroad\nword = "word" ;\nname = "word" ;');
    expect(text.readOnlyField(text.entries.first), isNull);
  });
  test('Railroad grammar names cannot turn into title directives', () {
    final doc = ChartDocument(chartTemplate('railroad', AppLocalizationsEn()));
    expect(() => doc.apply(doc.rules.first, ['title', 'path']),
        throwsFormatException);
  });
  test('block connections cannot be intercepted by styling statements', () {
    for (final id in ['class', 'classDef', 'style']) {
      final doc = ChartDocument('block-beta\n$id["Class"]\nB["Target"]');
      final rule = doc.rules.firstWhere((r) => r.label == 'Connect');
      expect(() => doc.apply(rule, [id, 'B']), throwsFormatException);
      expect(rule.defaults.values, ['B', id]);
      final next = doc.apply(rule, ['B', id]);
      expect(
          engine.render(next).nodes.whereType<core.SceneShape>(), isNotEmpty);
      expect(ChartDocument('${doc.code}\n$id --> B').supportsVisual, isFalse);
    }
  });
  test('presentation text does not reserve IDs or lock unrelated records', () {
    final board = ChartDocument(chartTemplate('kanban', AppLocalizationsEn()));
    final card = board.entries.first;
    final changed = ChartDocument(
        board.apply(card.rule, ['task1', 'Follow up on task2'], entry: card));
    expect(changed.canDelete(changed.entries.last), isTrue);
    expect(changed.readOnlyField(changed.entries.last), isNull);
    expect(() => changed.apply(card.rule, ['task2', 'Other']),
        throwsFormatException);
    final diagram =
        ChartDocument(chartTemplate('architecture', AppLocalizationsEn()));
    final service = diagram.rules.first;
    final updated = ChartDocument(
        diagram.apply(service, ['server', 'database', 'Worker', 'cloud']));
    expect(updated.canDelete(updated.entries.last), isTrue);
    expect(updated.canDelete(updated.entries.first), isFalse);
    expect(() => updated.apply(service, ['cloud', 'server', 'Web', '']),
        throwsFormatException);
    for (final source in [
      'sequenceDiagram\nparticipant X\nA->>B: check X',
      'stateDiagram-v2\nstate "Check X" as Y\nstate "Other" as X',
      'C4Context\nPerson(X, "First", "Text")\nPerson(Y, "Second", "Talk to X")',
      'venn-beta\nset X["One"]:10\nset Y["Two X"]:20',
      'block-beta\nX["Start"]\nY["Check X"]'
    ]) {
      final doc = ChartDocument(source);
      final x = doc.entries.firstWhere((e) => e.values.contains('X'));
      expect(doc.canDelete(x), isTrue, reason: source);
    }
  });
  test('numeric labels do not reserve event frame IDs', () {
    final doc = ChartDocument('eventmodeling\ntf 1 ui signup "Step 2"');
    final rule = doc.rules.first;
    final next = ChartDocument(doc.apply(rule, rule.defaults.values.toList()));
    expect(next.entries.last.values.first, '2');
    expect(next.delete(next.entries.last), doc.code);
  });
  test('Cynefin title can mention a reserved domain or arrow', () {
    final doc = ChartDocument(chartTemplate('cynefin', AppLocalizationsEn()));
    final title = doc.entries.firstWhere((e) => e.rule.label == 'Title');
    for (final label in ['complex', 'Plan -> Launch']) {
      final next = doc.apply(title.rule, [label], entry: title);
      expect(engine.render(next).nodes, isNotEmpty);
      expect(ChartDocument(next).supportsVisual, isTrue);
    }
  });
  test('Wardley component identity cannot be hidden by single quotes', () {
    final doc = ChartDocument(chartTemplate('wardley', AppLocalizationsEn()));
    final add = doc.rules.firstWhere((r) => r.label == 'Component');
    expect(() => doc.apply(add, ["'Web app'", '0.5', '0.5']),
        throwsFormatException);
    final quoted =
        doc.code.replaceFirst('component Web app', "component 'Web app'");
    expect(ChartDocument(quoted).supportsVisual, isFalse);
  });
  test('ordinary flow labels may end with a parenthetical note', () {
    final doc = FlowDocument('graph TD\nA-->B');
    for (final next in [
      doc.rename('A', 'Review (optional)', 'step'),
      doc.add('Review (optional)', 'step')
    ]) {
      expect(engine.render(next).nodes, isNotEmpty);
      final edited = FlowDocument(next);
      expect(edited.editable, isTrue);
      expect(edited.nodes.values.map((e) => e.label),
          contains('Review (optional)'));
    }
  });
  test('accessibility blocks do not invalidate Git or Venn previews', () {
    for (final pair in [
      ('gitGraph', 'commit'),
      ('venn-beta', 'set A["A"]:10')
    ]) {
      final code = '${pair.$1}\naccDescr {\nRelease history\n}\n${pair.$2}';
      expect(engine.render(code).nodes, isNotEmpty);
      expect(previewStatementsComplete(chartType(code)!, code), isTrue);
      expect(ChartDocument(code).supportsVisual, isFalse);
    }
  });
  test('remove a generated ER key before deleting an unreferenced block', () {
    final base = ChartDocument('erDiagram\nA ||--o{ B : has');
    final rule = base.rules.firstWhere((r) => r.label == 'Entity');
    final created = ChartDocument(base.apply(rule, ['Example']));
    final key = created.entries.singleWhere((e) => e.rule.label == 'Attribute');
    expect(created.apply(key.rule, ['Example', 'int', 'number'], entry: key),
        contains('int number PK'));
    final cleared = ChartDocument(created.delete(key));
    expect(cleared.supportsVisual, isTrue);
    expect(engine.render(cleared.code).nodes, isNotEmpty);
    expect(cleared.delete(cleared.entries.last), base.code);
  });
  test('English participant snippet uses a selectable message ID', () {
    final snippet = MermaidTemplates.getSnippets('sequenceDiagram',
            strings: AppLocalizationsEn())
        .first
        .$2;
    final doc = ChartDocument('sequenceDiagram\n$snippet');
    expect(doc.participants, {'新参与者': 'New participant'});
  });
  test('English class snippets use the IDs of the rendered relationships', () {
    final snippets = MermaidTemplates.getSnippets('classDiagram',
        strings: AppLocalizationsEn());
    for (final snippet in snippets.skip(1)) {
      final source = 'classDiagram\n${snippet.$2}';
      final groups = engine.render(source).nodes.whereType<core.SceneGroup>();
      expect(
          groups.where((g) => g.role == core.SceneGroupRole.node), hasLength(2),
          reason: source);
      expect(
          groups.where((g) => g.role == core.SceneGroupRole.edge), hasLength(1),
          reason: source);
    }
    final create = snippets.first.$2;
    final next = MermaidTemplates.assignUniqueDiagramEntityId(
        'classDiagram\n$create', create, 'classDiagram');
    expect(next, contains('新类1["New class"]'));
  });
  test('railroad inline notes cannot be overwritten in the title form', () {
    final doc = ChartDocument(
        'railroad\ntitle Request // keep this note\nrequest = "GET" ;');
    expect(doc.supportsVisual, isFalse);
  });
  test('Venn titles ending with punctuation do not require a value', () {
    final doc = ChartDocument(chartTemplate('venn', AppLocalizationsEn()));
    final title = doc.entries.firstWhere((e) => e.rule.label == 'Title');
    final next = doc.apply(title.rule, ['Shared interests:'], entry: title);
    expect(engine.render(next).nodes, isNotEmpty);
    expect(ChartDocument(next).supportsVisual, isTrue);
    expect(previewStatementsComplete('venn', 'venn-beta\nset A["First"]:'),
        isFalse);
  });
  test('inline YAML is not an effective pie config in the native engine', () {
    final doc = ChartDocument(
        '---\nconfig:\n  pie: {legendPosition: left}\n---\npie\n "A": 2');
    expect(doc.currentPieOption('legendPosition', ['left']), isEmpty);
    final updated = doc.pieOption('legendPosition', 'left');
    expect(updated, contains('%%{init:'));
    expect(ChartDocument(updated).currentPieOption('legendPosition', ['left']),
        'left');
  });
  test('highlighted slices protect their identity and keep value edits', () {
    final doc = ChartDocument(
        '%%{init: {"pie":{"highlightSlice":"Sales"}}}%%\npie\n "Sales": 10\n "Other": 30');
    final slice = doc.entries.first;
    expect(doc.canDelete(slice), isFalse);
    expect(() => doc.apply(slice.rule, ['Revenue', '10'], entry: slice),
        throwsFormatException);
    expect(doc.apply(slice.rule, ['Sales', '20'], entry: slice),
        contains('"Sales" : 20'));
    expect(doc.canDelete(doc.entries.last), isTrue);
  });
  test('reopen generated class and entity blocks without detaching members',
      () {
    for (final type in ['classDiagram', 'erDiagram']) {
      final classes = type == 'classDiagram';
      final label = classes ? 'Class' : 'Entity';
      final doc = ChartDocument(
          '$type\nBase ${classes ? '-->' : '||--o{'} Other${classes ? '' : ' : owns'}');
      final add = doc.rules.firstWhere((r) => r.label == label && r.add);
      final created = ChartDocument(doc.apply(add, ['Example']));
      final entry = created.entries.firstWhere((e) => e.rule.label == label);
      expect(created.canDelete(entry), classes);
      if (classes) expect(created.delete(entry), doc.code);
      final attribute = created.rules.firstWhere((r) => r.label == 'Attribute');
      final filled =
          ChartDocument(created.apply(attribute, ['Example', 'int', 'amount']));
      final header = filled.entries.firstWhere((e) => e.rule.label == label);
      expect(filled.canDelete(header), isFalse);
      final renamed = filled.apply(header.rule, ['Updated'], entry: header);
      expect(renamed, filled.code.replaceFirst('Example', 'Updated'));
      expect(engine.render(renamed).nodes, isNotEmpty);
      final linked = ChartDocument(renamed.replaceFirst('Base', 'Updated'));
      final declaration =
          linked.entries.firstWhere((e) => e.rule.label == label);
      expect(
          () => linked.apply(declaration.rule, ['Wrong'], entry: declaration),
          throwsFormatException);
    }
  });
  test('Gantt task IDs can resemble abbreviated dates', () {
    const code =
        'gantt\nBuild :2026-1, 2026-02-01, 3d\nShip :s, after 2026-1, 1d';
    expect(engine.render(code).nodes, isNotEmpty);
    expect(previewStatementsComplete('gantt', code), isTrue);
  });
  test('localized state snippets append native states to the starter', () {
    for (final strings in [AppLocalizationsZh(), AppLocalizationsEn()]) {
      final source = chartTemplate('stateDiagram', strings);
      for (final snippet
          in MermaidTemplates.getSnippets('stateDiagram', strings: strings)) {
        final next = MermaidTemplates.insertSnippet(source, snippet.$2);
        expect(engine.render(next).nodes.length,
            greaterThan(engine.render(source).nodes.length));
      }
    }
  });

  test('editing a card keeps the numeric identifier read by the inspector', () {
    final doc = ChartDocument('kanban\n  Todo\n    123[Plan]');
    final entry = doc.entries.single;
    final next = doc.apply(entry.rule, ['123', 'Review'], entry: entry);
    expect(next, endsWith('123[Review]'));
    expect(engine.render(next).nodes, isNotEmpty);
  });

  test('inspector connections cannot silently become native directives', () {
    for (final line in ['A --> B', 'A --|> B', 'A ||--o{ B : owns']) {
      final er = line.contains('owns');
      final header = er ? 'erDiagram' : 'classDiagram';
      final doc = ChartDocument('$header\n$line');
      final entry = doc.entries.single;
      for (final id in [
        'title',
        if (!er) ...['class', 'style', 'link', 'click', 'callback', 'classDef']
      ]) {
        expect(
            () => doc.apply(entry.rule, [id, ...entry.values.skip(1)],
                entry: entry),
            throwsFormatException,
            reason: '$id in $line');
      }
    }
  });

  test(
      'all 28 samples render and structured additions produce renderable charts',
      () {
    for (final l in [AppLocalizationsZh(), AppLocalizationsEn()]) {
      final catalog = chartCatalog(l);
      expect(catalog.keys.toSet(), hasLength(28));
      for (final type in catalog.keys) {
        final source = chartTemplate(type, l);
        expect(chartType(source), type, reason: source);
        expect(engine.render(source).nodes, isNotEmpty, reason: type);
        if (type == 'flowchart') continue;
        final doc = ChartDocument(source);
        expect(doc.entries, isNotEmpty, reason: type);
        expect(doc.rules.where((r) => r.add), isNotEmpty, reason: type);
        for (final rule in doc.rules.where((r) => r.add)) {
          final next = doc.apply(rule, rule.defaults.values.toList());
          expect(next, isNot(source), reason: type);
          expect(ChartDocument(next).supportsVisual, isTrue, reason: next);
          expect(engine.render(next).nodes, isNotEmpty,
              reason: '$type ${rule.label}');
        }
      }
    }
  });
  test(
      'flow edits preserve metadata comments and layout independent of direction',
      () {
    const s =
        '---\ntitle: test\n---\n%% comment\nflowchart LR\n  A([Start]) --> B[Check]\n  B -->|yes| C{Valid}\n';
    final f = FlowDocument(s);
    expect(f.nodes.keys, ['A', 'B', 'C']);
    expect(
        f.rename('B', 'Review', 'step'), s.replaceFirst('[Check]', '[Review]'));
    expect(f.edgeLabel(1, 'ok'), s.replaceFirst('|yes|', '|ok|'));
    expect(f.direction('TD'), s.replaceFirst('LR', 'TD'));
    expect(f.removeNode('B'), contains('A([Start])'));
    expect(f.removeNode('B'), contains('C{Valid}'));
    expect(f.removeNode('B'), isNot(contains('B')));
    expect(engine.render(f.add('Next', 'step', from: 'B')).nodes, isNotEmpty);
  });
  test('ambiguous statements and malformed fields cannot overwrite source', () {
    expect(FlowDocument('graph LR\n A --> B --> C').editable, isFalse);
    expect(FlowDocument('graph LR\n A --> B; C --> D').editable, isFalse);
    final doc = ChartDocument('pie\n "Other" : 1');
    expect(() => doc.apply(doc.rules.first, ['Broken', '-2']),
        throwsFormatException);
    expect(() => doc.apply(doc.rules.first, ['A"\nfoo', '1']),
        throwsFormatException);
  });

  test('edits remain scoped to the selected parent and valid source records',
      () {
    final mind = ChartDocument('mindmap\n  root((Map))\n    Alpha\n    Beta');
    expect(
        mind.relative(
            mind.entries.firstWhere((e) => e.values.first == 'Alpha'), 'Child',
            child: true),
        contains('    Alpha\n      Child\n    Beta'));
    final uml =
        ChartDocument('classDiagram\n  class Book {\n    +String name\n  }');
    final member = uml.rules.firstWhere((r) => r.label == 'Attribute');
    final updated = uml.apply(member, ['Book', 'int', 'pages']);
    expect(updated, contains('    +int pages\n  }'));
    expect(engine.render(updated).nodes, isNotEmpty);
    final chart = ChartDocument('pie\n  "A": 12');
    expect(() => chart.apply(chart.rules.first, ['A', '20']),
        throwsFormatException);
    final styled = chart.pieOption('theme', 'forest');
    expect(engine.themeFor(styled).pie, core.MermaidTheme.named('forest').pie);
    expect(
        ChartDocument(styled)
            .pieOption('theme', 'dark')
            .split('%%{init:')
            .length,
        2);
    final merged = ChartDocument(styled.replaceFirst('pie\n',
            '%%{init: {"theme":"dark","pie":{"donutHole":0.3}}}%%\npie\n'))
        .pieOption('theme', 'neutral');
    final legend = ChartDocument(merged).pieOption('legendPosition', 'top');
    expect(legend, contains('"donutHole":0.3'));
    expect(engine.themeFor(legend).pie, core.MermaidTheme.named('neutral').pie);
    expect(engine.render(legend).size.height,
        greaterThan(engine.render(merged).size.height));
    final tasks = ChartDocument(
        'gantt\n dateFormat YYYY-MM-DD\n Task :a, 2026-01-01, 5d');
    expect(
        () => tasks.apply(tasks.rules.first, ['Work', 'b', '2026-02-30', '2']),
        throwsFormatException);
  });

  test('deleting a disconnected node also removes its bare references', () {
    final f = FlowDocument('graph LR\n A[Start]\n B[End]\n A --> B');
    final isolated = FlowDocument(f.removeEdge(0));
    expect(FlowDocument(isolated.removeNode('A')).nodes.keys, ['B']);
  });
  test('gantt edits preserve existing dependencies and date formats', () {
    final doc =
        ChartDocument('gantt\n A :a, 2024-01-01, 3d\n B :b, after a, 2d');
    final a = doc.entries.first;
    for (final fields in [
      ['A', 'z', '2024-01-02', '3'],
      ['A', 'b', '2024-01-02', '3'],
      ['A', 'a', '2024-02-31', '3']
    ]) {
      expect(() => doc.apply(a.rule, fields, entry: a), throwsFormatException);
    }
    expect(() => doc.delete(a), throwsFormatException);
    final other =
        ChartDocument('gantt\n dateFormat DD/MM/YYYY\n A :a, 01/04/2026, 2d');
    expect(other.rules.map((r) => r.label), isNot(contains('Task')));
    expect(other.rules.map((r) => r.label), isNot(contains('Milestone')));
  });
  test('mindmap metadata stays protected and new classes accept members', () {
    final mind = ChartDocument(
        'mindmap\n  root((A))\n    First\n      :::important\n    Second\n classDef important fill:#ff0000');
    expect(mind.entries.expand((e) => e.values), ['A', 'Second']);
    final classes = ChartDocument('classDiagram\nclass Base');
    final add = classes.rules.firstWhere((r) => r.label == 'Class');
    final extended = ChartDocument(classes.apply(add, ['Extra']));
    expect(extended.blocks, contains('Extra'));
    final attr = extended.rules.firstWhere((r) => r.label == 'Attribute');
    expect(extended.apply(attr, ['Extra', 'int', 'number']),
        contains('+int number'));
  });
  test(
      'extra chart edits preserve metric order, negative values and omitted fields',
      () {
    final ward = ChartDocument('wardley\ncomponent App [0.3, 0.8]');
    expect(ward.entries.first.rule.defaults.keys,
        ['Name', 'Visibility', 'Evolution']);
    for (final source in [
      'architecture-beta\nservice app(server)[Server]',
      'C4Context\nPerson(alex, "Alex", "")'
    ]) {
      final d = ChartDocument(source);
      final e = d.entries.single;
      expect(d.apply(e.rule, e.values, entry: e), source);
    }
    final xy = ChartDocument('xychart-beta\nbar "A" [1, 2]');
    final e = xy.entries.single;
    final updated =
        ChartDocument(xy.apply(e.rule, ['line', 'B', '-5, 20'], entry: e));
    expect(updated.entries.single.values.last, '-5, 20');
  });

  test('hierarchy, metadata and dependencies survive visual changes', () {
    final mind = ChartDocument(
        'mindmap\n  root((Map))\n    First\n      Child\n    Second');
    expect(
        () => mind
            .delete(mind.entries.firstWhere((e) => e.values.first == 'First')),
        throwsFormatException);
    final board =
        ChartDocument('kanban\n  todo[Todo]\n    a[A]\n  done[Done]\n    b[B]');
    expect(board.entries, hasLength(2));
    expect(board.apply(board.rules.first, ['c', 'New'], column: 'todo[Todo]'),
        contains('    c[New]\n  done[Done]'));
    final gantt = ChartDocument(
        'gantt\n A :a, 2025-02-01, 2d\n B :b, after a, 2d\n C :c, after b, 2d');
    expect(
        () => gantt.apply(gantt.entries.first.rule, ['A', 'a', 'after c', '2'],
            entry: gantt.entries.first),
        throwsFormatException);
    const src =
        '---\nconfig:\n  pie:\n    legendPosition: left\n---\npie\n "One": 1';
    expect(ChartDocument(src).togglePieData(),
        src.replaceFirst('pie\n', 'pie showData\n'));
    expect(
        ChartDocument(src.replaceFirst('pie\n', 'pie\n showData\n'))
            .togglePieData(),
        src);
  });

  test('guard diagram metadata, referenced identifiers and tags', () {
    for (final bad in [
      'graph_unknown',
      'stateDiagram_old',
      'pie2',
      'flowchart_extra'
    ]) {
      expect(chartType(bad), isNull);
    }
    final states =
        ChartDocument('stateDiagram-v2\n state "Ready" as A\n A --> B');
    final a = states.entries.first;
    expect(() => states.delete(a), throwsFormatException);
    expect(() => states.apply(a.rule, ['Ready', 'C'], entry: a),
        throwsFormatException);
    expect(states.apply(a.rule, ['Working', 'A'], entry: a),
        contains('"Working" as A'));
    expect(
        ChartDocument('gantt\n Work :done, 2024-01-01, 3d').entries, isEmpty);
    final cy = ChartDocument(
        'cynefin-beta\n accTitle: Chart\n accDescr {\n details\n }\n confusion\n  Item\n disorder');
    expect(cy.entries.single.values, ['Item']);
    final pie = ChartDocument(
        '---\nconfig:\n  pie:\n    legendPosition: left\n---\npie\n "A": 10');
    expect(pie.currentPieOption('legendPosition', ['right', 'left']), 'left');
    expect(pie.pieOption('legendPosition', 'left'), pie.code);
    final multi = ChartDocument(
        '%%{init: {\n "pie": { "legendPosition": "top" }\n}}%%\npie\n "A": 10');
    expect(multi.currentPieOption('legendPosition', ['right', 'top']), 'top');
    final ward = chartTemplate('wardley', AppLocalizationsEn());
    final without =
        ward.split('\n').where((line) => !line.contains('->')).join('\n');
    expect(engine.render(ward).nodes.length,
        greaterThan(engine.render(without).nodes.length));
  });

  test(
      'unsupported shapes, metadata cards and ambiguous slices cannot be rewritten',
      () {
    for (final shape in ['A[(Store)]', 'A[/Input/]', 'A{{Hex}}']) {
      expect(FlowDocument('graph TD\n $shape').editable, isFalse);
    }
    final board = ChartDocument(
        'kanban\n  Todo\n    a[A]\n    b[B]\n    @{ ticket: ABC }');
    expect(board.entries.where((e) => e.values.contains('b')), isEmpty);
    final tasks = ChartDocument('gantt\n Plan :done, a, 2026-01-01, 3d');
    expect(
        () => tasks.apply(tasks.rules.first, ['Test', 'a', '2026-01-02', '2']),
        throwsFormatException);
    final data = ChartDocument('pie\n "A":1\n "B":5\n "A":10');
    expect(data.canSortPie, isFalse);
    expect(data.supportsVisual, isFalse);
    final source =
        'pie\n%%{init: {"pie":{"legendPosition":"left"}}}%%\n "A":10';
    final changed = ChartDocument(source).pieOption('legendPosition', 'bottom');
    expect(
        ChartDocument(changed)
            .currentPieOption('legendPosition', ['right', 'left', 'bottom']),
        'bottom');
  });

  test(
      'nested inserts, identifiers and delimited fields preserve existing structure',
      () {
    final map = ChartDocument('mindmap\nroot\n A\n%% preserve\n  B');
    final a = map.entries.firstWhere((e) => e.values.first == 'A');
    expect(map.relative(a, 'C', child: true), endsWith('  B\n  C'));
    expect(map.relative(a, 'C', child: false), endsWith('  B\n C'));
    final uml = ChartDocument('classDiagram\n class A:::hot\n A --> B');
    expect(uml.entries.where((e) => e.rule.label == 'Class'), isEmpty);
    final git = ChartDocument(
        'gitGraph\n commit id: "first"\n commit id: "second"\n cherry-pick id: "first"');
    expect(() => git.delete(git.entries.first), throwsFormatException);
    expect(() => git.apply(git.rules.first, ['second']), throwsFormatException);
    final flow = ChartDocument('sankey-beta\nA,B,10');
    expect(() => flow.apply(flow.rules.first, ['A', 'Sales,2026', '12']),
        throwsFormatException);
    final tasks = ChartDocument('gantt\n Work :a, 2026-01-01, 2d');
    for (final id in ['2d', '2026-01-01']) {
      expect(
          () => tasks.apply(tasks.rules.first, ['One', id, '2026-01-01', '2']),
          throwsFormatException);
    }
  });

  test(
      'incompatible series edits and duplicate blocks cannot change the diagram',
      () {
    for (final type in ['radar', 'xychart']) {
      final doc = ChartDocument(chartTemplate(type, AppLocalizationsEn()));
      final series = doc.rules.first;
      final fields = series.defaults.values.toList()..last = '1,2,3,4';
      expect(() => doc.apply(series, fields), throwsFormatException);
      if (type == 'radar') {
        final axis = doc.entries.firstWhere((e) => e.rule.label == 'Axis');
        expect(axis.rule.add, isFalse);
        expect(() => doc.delete(axis), throwsFormatException);
        expect(() => doc.apply(axis.rule, ['A, B'], entry: axis),
            throwsFormatException);
      }
    }
    for (final pair in [
      ('classDiagram', 'Class', 'Person'),
      ('erDiagram', 'Entity', 'CUSTOMER')
    ]) {
      final doc = ChartDocument(chartTemplate(pair.$1, AppLocalizationsEn()));
      expect(
          () => doc.apply(
              doc.rules.firstWhere((r) => r.label == pair.$2), [pair.$3]),
          throwsFormatException);
    }
  });

  test('noneditable entities and reserved labels stay protected', () {
    final c4 = ChartDocument(chartTemplate('c4', AppLocalizationsEn()));
    expect(() => c4.apply(c4.rules.first, ['shop', 'Wrong', '']),
        throwsFormatException);
    final events = ChartDocument(
        'eventmodeling\n tf 1 ui a "A"\n tf 2 evt b "B" ->> 1\n tf 4 ui d "D"');
    expect(() => events.delete(events.entries.first), throwsFormatException);
    expect(
        () => events.apply(events.rules.first, ['2', 'cmd', 'order', 'Order']),
        throwsFormatException);
    expect(events.rules.first.defaults['Frame'], isNot('4'));
    final pie = ChartDocument('pie\n "A":10 %% a\n "B":20');
    expect(
        () => pie.apply(pie.rules.first, ['A', '20']), throwsFormatException);
    expect(pie.sliceIndex('B'), 1);
    final map = ChartDocument('mindmap\n root((Root))\n   One');
    expect(() => map.relative(map.entries.first, 'Budget (2026)', child: true),
        throwsFormatException);
    expect(ChartDocument('cynefin-beta\n title Context').rules, isEmpty);
    final cy = ChartDocument('cynefin-beta\n clear\n    Item');
    expect(() => cy.apply(cy.rules.first, ['clear']), throwsFormatException);
  });

  test(
      'visual actions retain period continuations, declaration identities and endpoints',
      () {
    final periods = ChartDocument('timeline\n 2025 : A\n 2026 : B\n : C');
    expect(() => periods.delete(periods.entries.last), throwsFormatException);
    final req = ChartDocument(
        'requirementDiagram\n element Existing { %% definition\n type: test\n }');
    expect(() => req.apply(req.rules.first, ['Existing', 'bad']),
        throwsFormatException);
    final c4 = ChartDocument(chartTemplate('c4', AppLocalizationsEn()));
    expect(() => c4.apply(c4.rules.last, ['shop', 'typo', 'uses']),
        throwsFormatException);
    final seq = ChartDocument(
        'sequenceDiagram\n participant A;\n participant B@{type:database}\n A->>B: Hi');
    expect(seq.entries.map((e) => e.rule.label), ['Message']);
    for (final l in [
      AppLocalizationsEn(),
      AppLocalizationsJa(),
      AppLocalizationsFr(),
      AppLocalizationsZh()
    ]) {
      final template = chartTemplate('sequenceDiagram', l);
      final ids = RegExp(r'participant (\S+)')
          .allMatches(template)
          .map((m) => m[1]!)
          .toSet();
      final endpoints = ChartDocument(template)
          .entries
          .where((e) => ['Message', 'Reply'].contains(e.rule.label))
          .expand((e) => e.values.take(2))
          .toSet();
      expect(ids, hasLength(3));
      expect(endpoints, ids);
    }
  });

  test(
      'hidden block IDs, scheduling directives and commented value flags stay valid',
      () {
    final block = ChartDocument('block-beta\n A["One"] B["Two"]\n A --> B');
    expect(() => block.apply(block.rules.first, ['A', 'Moved']),
        throwsFormatException);
    final times = ChartDocument(
        'gantt\n Build :b, 2026-01-01, until release\n Release :release, 2026-01-10, 1d');
    expect(() => times.delete(times.entries.last), throwsFormatException);
    expect(
        () => times.apply(
            times.rules.first, ['section review', 'rev', '2026-02-03', '1']),
        throwsFormatException);
    expect(
        ChartDocument('pie\n  showData %% display counts\n "One":1')
            .togglePieData(),
        'pie\n  %% display counts\n "One":1');
  });

  test(
      'separate schedule directives and compute packet offsets including relative fields',
      () {
    final timeline = ChartDocument(
        'timeline\n title Release: 2026\n section Phase 1: Launch\n 2026 : A');
    expect(timeline.entries.map((e) => e.rule.label), ['Title', 'Event']);
    expect(() => timeline.apply(timeline.rules.first, ['section Draft', 'Bad']),
        throwsFormatException);
    final journey = ChartDocument(
        'journey\n title Hello:4:Person\n section Move:4:Person\n Login:3:User');
    expect(
        journey.entries.map((e) => e.rule.label), ['Title', 'Section', 'Task']);
    final packet = ChartDocument('packet-beta\n 0-3: "A"\n 4-7: "B"');
    expect(packet.canDelete(packet.entries.first), isFalse);
    expect(packet.canDelete(packet.entries.last), isTrue);
    final one = ChartDocument(packet.delete(packet.entries.last));
    expect(one.canDelete(one.entries.single), isFalse);
    var doc = ChartDocument('packet-beta\n 0: "A"\n +5: "B"');
    for (final offset in [6, 14]) {
      final rule = doc.rules.first;
      expect(rule.defaults['Start bit'], '$offset');
      doc = ChartDocument(doc.apply(rule, rule.defaults.values.toList()));
      expect(engine.render(doc.code).nodes, isNotEmpty);
    }
  });

  test(
      'style declarations cannot hide children and connections use declared services',
      () {
    final map = ChartDocument(
        'mindmap\n  root\n    Parent\nclassDef hot fill:#ff0000\n      Existing');
    final parent = map.entries.firstWhere((e) => e.values.first == 'Parent');
    expect(() => map.delete(parent), throwsFormatException);
    expect(map.relative(parent, 'Sibling', child: false),
        endsWith('Existing\n    Sibling'));
    final arch = ChartDocument(
        'architecture-beta\n service web(server)[Web]\n junction router');
    final link = arch.rules.firstWhere((r) => r.label == 'Connection');
    expect(arch.apply(link, link.defaults.values.toList()),
        contains('web:R --> L:router'));
    expect(() => arch.apply(link, ['a', 'R', 'L', 'b']), throwsFormatException);
  });

  test('toolbar branches, implicit schedule dependencies and namespaced events',
      () {
    final map = ChartDocument('mindmap\nroot\n  A\n  B');
    expect(map.apply(map.rules.first, ['C']), endsWith('  B\n  C'));
    expect(map.rules.map((e) => e.label), isNot(contains('Child')));
    final tasks = ChartDocument('gantt\n A :a, 2026-01-01, 1d\n B :b, 2d');
    final a = tasks.entries.first;
    expect(() => tasks.apply(a.rule, ['A', 'a', 'after b', '1'], entry: a),
        throwsFormatException);
    final events =
        ChartDocument('eventmodeling\n tf 1 ui shop.checkout "First"');
    expect(
        events.apply(events.rules.first, ['1', 'ui', 'shop.checkout', 'New'],
            entry: events.entries.first),
        contains('shop.checkout "New"'));
  });

  test('implicit schedules and labeled transitions cannot lose their context',
      () {
    for (final tail in ['b, 2d', '3d', 'done, b, 1d']) {
      final doc = ChartDocument('gantt\n A :a, 2026-01-01, 1d\n B :$tail');
      expect(() => doc.delete(doc.entries.first), throwsFormatException);
    }
    final transitions =
        ChartDocument('stateDiagram-v2\n A --> B:approved\n B --> C');
    expect(transitions.entries.single.values, ['B', 'C']);
  });

  test(
      'protect generated dependencies, fishbone effect and sequence activation',
      () {
    for (final id in ['task0', 'task1']) {
      final gantt = ChartDocument(
          'gantt\n Release :milestone, 2026-01-10, 0d\n Gate :milestone, 2026-01-11, 0d\n Deploy :d, after $id, 1d');
      expect(() => gantt.delete(gantt.entries.first), throwsFormatException);
    }
    final fish =
        ChartDocument('ishikawa-beta\n%% preserve\nDelay\nPlanning\nStaffing');
    expect(fish.entries.map((e) => e.values.first), ['Planning', 'Staffing']);
    expect(fish.apply(fish.rules.first, ['Delay 2']),
        endsWith('Staffing\nDelay 2'));
    expect(
        ChartDocument('sequenceDiagram\n A->>+B: Start\n B-->>-A: Finish')
            .entries,
        isEmpty);
  });

  test(
      'implicit milestones and nested metadata are respected by edit operations',
      () {
    final gantt = ChartDocument(
        'gantt\n Release :milestone, 2026-01-10, 0d\n Deploy :d, after task0, 1d');
    final first = gantt.entries.first;
    expect(() => gantt.apply(first.rule, ['Release', 'after d'], entry: first),
        throwsFormatException);
    final map = ChartDocument(
        'mindmap\n  Root\n    Parent\n%%{init: {\n"theme":"dark"\n}}%%\n      Child');
    final parent = map.entries.firstWhere((e) => e.values.first == 'Parent');
    expect(() => map.delete(parent), throwsFormatException);
    expect(map.relative(parent, 'Sibling', child: false),
        endsWith('Child\n    Sibling'));
  });

  test(
      'keep multi-rule lines intact and distinguish explicit Unicode Gantt IDs',
      () {
    final grammar = ChartDocument('railroad\na = "A" ; b = "B" ;');
    expect(grammar.entries, isEmpty);
    expect(() => grammar.apply(grammar.rules.first, ['x', '"A" ; y = "B"']),
        throwsFormatException);
    final gantt = ChartDocument(
        'gantt\n Pilot :先行, 2025-01-01, 3d\n Release :milestone, 2025-02-01, 0d\n Deploy :d, after task0, 1d');
    expect(
        () => gantt.delete(
            gantt.entries.firstWhere((e) => e.rule.label == 'Milestone')),
        throwsFormatException);
  });

  test('enforce renderer syntax for frames, metadata and abbreviated dates',
      () {
    final event = ChartDocument('eventmodeling\n tf 1 ui checkout "First"');
    for (final name in ['123', 'foo.bar.baz', '.prefix']) {
      expect(
          () => event.apply(event.rules.first, ['1', 'ui', name, 'New'],
              entry: event.entries.first),
          throwsFormatException);
    }
    final board = ChartDocument('kanban\n Todo\n   a[Task]');
    expect(() => board.apply(board.rules.first, ['b', '@ { ticket: A }']),
        throwsFormatException);
    expect(ChartDocument('${board.code}\n   @ { ticket: A }').rules, isEmpty);
    final gantt = ChartDocument(
        'gantt\n A :2026-1-2, 1d\n Gate :milestone, 2026-01-10, 0d\n Deploy :d, after task1, 1d');
    expect(
        () => gantt.delete(
            gantt.entries.firstWhere((e) => e.rule.label == 'Milestone')),
        throwsFormatException);
  });

  test('resolve explicit milestones, column thresholds and nested pie options',
      () {
    final gantt = ChartDocument(
        'gantt\n Release :milestone, launch, 0d\n Deploy :d, after launch, 1d');
    expect(
        gantt.entries.map((e) => e.rule.label), isNot(contains('Milestone')));
    final board = ChartDocument('kanban\n  Todo\n    a[A]\nDone\n    b[B]');
    expect(board.apply(board.rules.first, ['c', 'New'], column: 'Done'),
        endsWith('    c[New]'));
    final pie = ChartDocument(
        '%%{init: {"pie":{"legendPosition":"left"},"xyChart":{"legendPosition":"top"}}}%%\npie\n "A":10');
    expect(pie.currentPieOption('legendPosition', ['top', 'left']), 'left');
    expect(pie.pieOption('legendPosition', 'top'), isNot(pie.code));
  });

  test('protect state notes and render same-line directives in code mode', () {
    final states = ChartDocument(
        'stateDiagram-v2\n A --> B\n note right of A\n B --> C\n end note');
    final noted = ChartDocument(
        'stateDiagram-v2\n state "Idle" as A\n note right of A\n Details\n end note');
    final state = noted.entries.single;
    expect(noted.canDelete(state), isFalse);
    expect(() => noted.apply(state.rule, ['Idle', 'B'], entry: state),
        throwsFormatException);
    expect(states.entries.single.values, ['A', 'B']);
    expect(states.delete(states.entries.single), contains('B --> C'));
    const flow = '%%{init: {"theme":"dark"}}%% graph TD\n A --> B';
    expect(chartType(flow), 'flowchart');
    expect(engine.render(flow).nodes, isNotEmpty);
    expect(FlowDocument(flow).editable, isFalse);
    const body = 'graph TD\n%%{init: {"theme":"dark"}}%% A --> B\nC --> D';
    expect(FlowDocument(body).editable, isFalse);
    expect(ChartDocument('%%{init:{}}%% pie\n "A":1').rules, isEmpty);
  });

  test('protect attached Venn notes and unsupported grammar boundaries', () {
    final venn = ChartDocument(
        'venn-beta\n set A["First"]:10\n set B["Second"]:20\n   text note["Detail"]');
    expect(venn.canDelete(venn.entries.last), isFalse);
    expect(venn.canDelete(venn.entries.first), isTrue);
    for (final source in [
      'a = "A"',
      '/*\na = "A" ;\n*/\nb = "B" ;',
      '(*\na = "A" ;\n*)\nb = "B" ;'
    ]) {
      final grammar = ChartDocument('railroad\n$source');
      expect(grammar.rules, isEmpty);
      expect(grammar.entries, isEmpty);
    }
  });

  test('preserve inherited palettes and unambiguous groups across operations',
      () {
    for (final prefix in ['', '%%{init: {"theme":"base"}}%%\n']) {
      final pie = ChartDocument('${prefix}pie\n "A": 5');
      expect(pie.currentPieOption('theme', ['default', 'forest']), '');
      expect(pie.pieOption('theme', ''), pie.code);
    }
    final fish = ChartDocument('ishikawa-beta\nEffect\n    A\nB\n  C');
    expect(fish.relative(fish.entries[1], 'Child', child: true),
        endsWith('B\n      Child\n  C'));
    expect(fish.canDelete(fish.entries[1]), isTrue);
    expect(fish.canDelete(fish.entries.first), isFalse);
    for (final header in ['pie', 'gantt', 'kanban', 'classDiagram']) {
      expect(ChartDocument('$header\n%%{init: {}}%% A\n B').rules, isEmpty);
    }
    final classes = ChartDocument('classDiagram\nclass A {\n}\nclass A {\n}');
    expect(classes.rules, isEmpty);
    final board = ChartDocument('kanban\n Todo\n   a[A]\n Todo\n   b[B]');
    expect(board.columns, hasLength(2));
    expect(
        board.apply(board.rules.first, ['c', 'C'],
            column: board.columns.keys.first),
        contains('a[A]\n   c[C]\n Todo'));
    expect(ChartDocument('kanban').rules, isEmpty);
    expect(ChartDocument('mindmap').rules, isEmpty);
    expect(ChartDocument('ishikawa-beta').rules, isEmpty);
  });

  test('reject reserved quadrant labels in both directions', () {
    final doc = ChartDocument(
        'quadrantChart\ntitle Draft: [0.2, 0.3]\nx-axis Left: [0.4, 0.5]');
    expect(doc.entries.where((e) => e.rule.label == 'Point'), isEmpty);
    for (final name in [
      'title Draft',
      'quadrant-1 High',
      'classDef Style',
      'y-axis Low',
      'accDescr'
    ]) {
      expect(() => doc.apply(doc.rules.first, [name, '0.4', '0.5']),
          throwsFormatException);
    }
  });
  test('preserve dependencies across title lines', () {
    final timeline =
        ChartDocument('timeline\n2025 : A\n2026 : B\ntitle Launch\n: C');
    expect(timeline.canDelete(timeline.entries[1]), isFalse);
  });
  test('protect directives inside flow labels and unterminated data', () {
    const directive = '%%{init: {"theme":"dark"}}%%';
    expect(
        FlowDocument('graph TD\nA[Start$directive] --> B').editable, isFalse);
    expect(() => FlowDocument('graph TD\nA --> B').edgeLabel(0, directive),
        throwsFormatException);
    expect(
        ChartDocument('eventmodeling\n data Sample {\n  line').rules, isEmpty);
  });

  test('count visible radar axes instead of comma-separated comments', () {
    final chart = ChartDocument('radar-beta\n axis X, Y, Z %% team, quarter');
    expect(() => chart.apply(chart.rules.first, ['A', '1, 2, 3, 4']),
        throwsFormatException);
    expect(
        chart.apply(chart.rules.first, ['A', '1, 2, 3']), contains('curve A'));
  });
  test('protect numeric frame references and implicit Git identities', () {
    for (final ids in [('01', '1'), ('1', '001')]) {
      final doc = ChartDocument(
          'eventmodeling\ntf ${ids.$1} ui a "A"\ntf 2 evt b "B" ->> ${ids.$2}');
      expect(doc.canDelete(doc.entries.first), isFalse);
    }
    for (final pair in [
      ('gitGraph: commit id: "v1"', 'v1'),
      ('gitGraph\ncommit', 'main_0')
    ]) {
      final git = ChartDocument(pair.$1);
      expect(
          () => git.apply(git.rules.first, [pair.$2]), throwsFormatException);
    }
  });

  test('reject partial scopes and initial branch names, retain service icons',
      () {
    final er =
        ChartDocument('erDiagram\nA {\n int id }\nB { int id\n string name\n}');
    expect(er.rules, isEmpty);
    final service =
        ChartDocument('architecture-beta\n service app(logos:aws-s3)[App]');
    final e = service.entries.first;
    expect(service.apply(e.rule, [...e.values]..[2] = 'Update', entry: e),
        contains('app(logos:aws-s3)[Update]'));
    for (final name in ['main', 'trunk']) {
      final prefix = name == 'main'
          ? ''
          : '%%{init: {"gitGraph":{"mainBranchName":"trunk"}}}%%\n';
      final git = ChartDocument(
          '${prefix}gitGraph\ncommit id: "A"\nbranch feature\ncommit id: "B"');
      final entry = git.entries[1];
      expect(() => git.apply(entry.rule, [name], entry: entry),
          throwsFormatException);
    }
  });

  test('reject quoted flow delimiters and normalized Git branch duplicates',
      () {
    expect(FlowDocument('graph TD\nA["Left] --> B[Right"]').editable, isFalse);
    expect(FlowDocument('graph TD\nA["Left"] --> B["Right"]').editable, isTrue);
    for (final declaration in [
      'gitGraph: branch feature',
      'gitGraph\nbranch "feature"'
    ]) {
      final git = ChartDocument(
          '$declaration\ncommit id: "A"\ncheckout main\ncommit id: "B"');
      for (final name in ['feature', '"feature"']) {
        expect(() => git.apply(git.rules.last, [name]), throwsFormatException);
      }
    }
  });

  test('resolve block endpoints and verify generated commit IDs after edits',
      () {
    final blocks = ChartDocument('block-beta\nX["One"] Y["Two"]');
    final connect = blocks.rules.last;
    expect(connect.defaults.values, ['X', 'Y']);
    expect(() => blocks.apply(connect, ['A', 'B']), throwsFormatException);
    final git =
        ChartDocument('gitGraph\ncommit id: "feature_0"\nbranch old\ncommit');
    expect(
        () => git.apply(git.rules.last, ['feature'], entry: git.entries.last),
        throwsFormatException);
  });

  test('align alias, inline curve, and quoted frontmatter handling with core',
      () {
    final er = ChartDocument('erDiagram\nCUSTOMER[Customer] {\n int id PK\n}');
    expect(() => er.apply(er.rules.last, ['CUSTOMER']), throwsFormatException);
    final radar =
        ChartDocument('radar-beta curve Team { 1, 2, 3 }\naxis A, B, C');
    expect(radar.canDelete(radar.entries.single), isFalse);
    final pie =
        ChartDocument('---\nconfig:\n  theme: "forest"\n---\npie\n "A": 1');
    expect(pie.currentPieOption('theme', ['forest']), isEmpty);
    expect(pie.pieOption('theme', 'forest'), contains('%%{init:'));
  });

  test(
      'conflicting dates keep task changes in source and implicit commit targets survive',
      () {
    final doc =
        ChartDocument('gantt\n dateFormat YYYY-MM-DD\n dateFormat DD/MM/YYYY');
    expect(doc.rules.map((r) => r.label), isNot(contains('Task')));
    final git = ChartDocument(
        'gitGraph\ncommit id: "base"\nbranch feature\ncommit\ncheckout main\ncherry-pick id: "feature_0"');
    expect(() => git.apply(git.rules.last, ['work'], entry: git.entries.last),
        throwsFormatException);
  });

  test('keep flow descriptions, simple declarations and unique radar names',
      () {
    final flow = FlowDocument('graph TD\naccDescr{Approval process}\nA --> B');
    expect(flow.nodes, isNot(contains('accDescr')));
    final doc = ChartDocument('classDiagram\nclass Book');
    final e = doc.entries.single;
    expect(doc.apply(e.rule, e.values, entry: e), doc.code);
    expect(doc.apply(e.rule, ['Story'], entry: e), 'classDiagram\nclass Story');
    final radar = ChartDocument(
        'radar-beta\naxis A, B, C\ncurve Team {A: 1, B: 2, C: 3}');
    final axis = radar.entries.first;
    expect(() => radar.apply(axis.rule, ['A, A[Other], C'], entry: axis),
        throwsFormatException);
    expect(radar.apply(axis.rule, ['A, B[Other], C'], entry: axis),
        contains('B[Other]'));
  });

  test('protect relationship labels and multi-message source lines', () {
    expect(ChartDocument('classDiagram\nChild --|> Parent:inherits').entries,
        isEmpty);
    expect(
        ChartDocument('sequenceDiagram\nA->>B: Request; B-->>A: Reply').entries,
        isEmpty);
  });
  test('use independent requirement IDs and edit separate timeline events', () {
    final requirements =
        ChartDocument('requirementDiagram\nrequirement Login {\n id: 1\n}');
    expect(requirements.apply(requirements.rules.first, ['1', 'Sign up']),
        contains('id: 2'));
    final timeline = ChartDocument('timeline\n 2026 : First : Second');
    final row = timeline.entries.single;
    expect(row.values, ['2026', 'First', 'Second']);
    expect(timeline.apply(row.rule, ['2026', 'Updated', 'Second'], entry: row),
        contains('2026 : Updated : Second'));
    expect(() => timeline.apply(timeline.rules.first, ['2027', 'At 12:30']),
        throwsFormatException);
  });

  test('protect header references, renderer operators and normalized class IDs',
      () {
    final blocks = ChartDocument('block-beta A --> B\nA["One"]\nB["Two"]');
    expect(blocks.canDelete(blocks.entries.first), isFalse);
    expect(() => blocks.apply(blocks.rules.first, ['C', 'x == y']),
        throwsFormatException);
    final classes =
        ChartDocument('classDiagram\nclass My Class {\n +int id\n}');
    final create = classes.rules.firstWhere((r) => r.label == 'Class');
    expect(() => classes.apply(create, ['MyClass']), throwsFormatException);
  });

  test('keep mixed unsupported statements and header commands in code', () {
    for (final code in [
      'gitGraph: commit\nbranch test',
      'sequenceDiagram\nA->>B: X;B->>A: Y\nA->>B: Valid',
      'gantt\nsection Plan\n Task:crit, id, 2026-01-01, 1d',
      'block-beta\nA["One"]\nA --> B',
      'stateDiagram-v2\nstate Inner {\nA --> B\n}',
      'classDiagram\nclass My Class {\n +int number\n}',
      'timeline\n 2025 : release\n : launch',
    ]) {
      expect(ChartDocument(code).supportsVisual, isFalse, reason: code);
    }
  });
  test('reserved statements cannot masquerade as nodes or sequence messages',
      () {
    expect(FlowDocument('graph TD\nsubgraph\nA --> B\nend').editable, isFalse);
    final sequence = ChartDocument('sequenceDiagram\nA->>B: Hello');
    final e = sequence.entries.single;
    for (final sender in ['autonumber', 'box', 'alt', 'loop', 'opt', 'par']) {
      expect(() => sequence.apply(e.rule, [sender, 'B', 'Hello'], entry: e),
          throwsFormatException);
    }
  });
  test('ambiguous metadata cannot orphan children or set packet offsets', () {
    final tree =
        ChartDocument('mindmap\nroot\n  Parent\n    accTitle: Child\n  Other');
    expect(tree.supportsVisual, isFalse);
    final packet = ChartDocument(
        '---\n12345678901234567890: example\n---\npacket-beta\n 0-3: "Version"');
    expect(packet.rules.first.defaults['Start bit'], '4');
    expect(
        ChartDocument('packet-beta\n 12345678901234567890: "Bad"')
            .supportsVisual,
        isFalse);
  });
  test('styles and frame labels cannot create implicit nodes or relationships',
      () {
    expect(
        FlowDocument('graph TD\nA --> B\nstyle X fill:#112233,color:#fafafa')
            .editable,
        isFalse);
    final events =
        ChartDocument(chartTemplate('eventModeling', AppLocalizationsEn()));
    final e = events.entries.last;
    for (final label in ['Amount ->> 1', '{amount}', '[[Data]]']) {
      expect(() => events.apply(e.rule, [...e.values]..last = label, entry: e),
          throwsFormatException);
      expect(
          ChartDocument('eventmodeling\ntf 1 ui item "$label"').supportsVisual,
          isFalse);
    }
  });
  test('edit root labels and localized extra titles without changing structure',
      () {
    final root = ChartDocument('mindmap\n  root((Main))\n    Branch');
    final label = root.entries.first;
    expect(label.values, ['Main']);
    expect(root.canDelete(label), isFalse);
    expect(root.apply(label.rule, ['Changed'], entry: label),
        'mindmap\n  root((Changed))\n    Branch');
    for (final type in [
      'xychart',
      'c4',
      'radar',
      'quadrant',
      'treemap',
      'venn',
      'packet',
      'cynefin',
      'railroad',
      'wardley'
    ]) {
      final source = chartTemplate(type, AppLocalizationsZh());
      expect(source, isNot(chartTemplate(type, AppLocalizationsEn())),
          reason: type);
      final diagram = ChartDocument(source);
      final title =
          diagram.entries.firstWhere((entry) => entry.rule.label == 'Title');
      final edited = diagram.apply(title.rule, ['Demo'], entry: title);
      expect(edited, source.replaceFirst(title.values.first, 'Demo'));
      expect(ChartDocument(edited).supportsVisual, isTrue);
      expect(engine.render(edited).nodes, isNotEmpty);
    }
  });
  test('notice discarded numeric data and preserve metadata precedence', () {
    for (final input in ['1, -, 3', 'A:1,B:Infinity,C:3', '1,NaN,3']) {
      expect(
          previewStatementsComplete(
              'radar', 'radar-beta\naxis A,B,C\ncurve Team {$input}'),
          isFalse);
    }
    expect(
        previewStatementsComplete(
            'wardley', 'wardley-beta\ncomponent Web app [0.6, 0.65'),
        isFalse);
    expect(
        previewStatementsComplete('architecture',
            'architecture-beta\naccTitle: Services\naccDescr: Overview\nservice app(server)[App]'),
        isTrue);
    final packet = ChartDocument(
        '---\ntitle: First\n---\npacket-beta\ntitle Second\n0-7: "Data"');
    expect(packet.entries.map((e) => e.rule.label), isNot(contains('Title')));
  });
  test(
      'completed chart statements preserve the effective title and numeric meaning',
      () {
    expect(previewStatementsComplete('treemap', 'treemap-beta\n"Research":'),
        isFalse);
    expect(
        previewStatementsComplete('eventModeling', 'eventmodeling\ntf 2 evt'),
        isFalse);
    expect(
        previewStatementsComplete('eventModeling',
            'eventmodeling\ndata Sample {\ntf 2 evt\n}\ntf 1 evt paid [[Sample]]'),
        isTrue);
    expect(
        previewStatementsComplete(
            'radar', 'radar-beta\naxis A,B,C\ncurve Team {1, B:2, 3}'),
        isFalse);
    final tree =
        ChartDocument('treemap-beta\ntitle First\ntitle Second\n"A": 10');
    expect(tree.entries.where((e) => e.rule.label == 'Title').single.values,
        ['First']);
    final front = ChartDocument(
        '---\ntitle: First\n---\ntreemap-beta\ntitle Second\n"A": 10');
    expect(front.entries.map((e) => e.rule.label), isNot(contains('Title')));
  });
  test('reject incomplete blocks and ISO dates without breaking quoted grammar',
      () {
    for (final input in [
      'railroad\nrequest = "GET" path [ query ;\npath = "/" identifier ;',
      'requirementDiagram\nrequirement First {\n id: 1\n}\nrequirement Second {\n id: 2',
      'gantt\nBuild :a, 2026-01-, 3d',
      'gantt\nBuild :a, 2026-02-30, 3d',
      'eventmodeling\ntf 1 ui checkout "Checkout form',
    ]) {
      expect(previewStatementsComplete(chartType(input)!, input), isFalse,
          reason: input);
    }
    for (final input in [
      'railroad\nrequest = "GET" path [ "]" ] ;',
      'gantt\ndateFormat YYYY-MM\nBuild :a, 2026-01, 3d',
      'eventmodeling\ntf 1 ui checkout',
      'eventmodeling\ntf 1 ui checkout "It\'s ready"',
    ]) {
      expect(previewStatementsComplete(chartType(input)!, input), isTrue,
          reason: input);
    }
  });

  test('respect renderer syntax for card labels, rules, durations and weights',
      () {
    final board = ChartDocument('kanban\n Todo\n  task1[Plan]');
    final entry = board.entries.single;
    final text = board.apply(entry.rule, ['task1', 'Plan (v2)'], entry: entry);
    expect(
        engine
            .render(text)
            .nodes
            .whereType<core.SceneText>()
            .map((n) => n.text)
            .join(' '),
        contains('Plan (v2)'));
    expect(ChartDocument(text).entries.single.values.last, 'Plan (v2)');
    expect(
        previewStatementsComplete(
            'gantt', 'gantt\nBuild :2026-build, 2026-01-01, 3d'),
        isTrue);
    for (final bad in [
      'gantt\nBuild :a, 2026-01-01, 14',
      'railroad\nrequest "GET" path ;\npath = "/" ;',
      'treemap-beta\n"B": 4..0'
    ]) {
      expect(previewStatementsComplete(chartType(bad)!, bad), isFalse,
          reason: bad);
    }
  });
  test('pie header titles survive edits and value toggles', () {
    const src = 'pie title 项目预算\n "A": 15';
    final pie = ChartDocument(src);
    expect(pie.supportsVisual, isTrue);
    expect(pie.rules.where((r) => r.label == 'Title' && r.add), isEmpty);
    expect(pie.togglePieData(), src.replaceFirst('pie', 'pie showData'));
    final title = pie.entries.first;
    expect(pie.apply(title.rule, ['New'], entry: title),
        src.replaceFirst('项目预算', 'New'));
    expect(pie.canDelete(title), isFalse);
  });
  test('comments on adjacent blocks preserve class and entity ownership', () {
    for (final type in ['classDiagram', 'erDiagram']) {
      final prefix = type == 'classDiagram' ? 'class ' : '';
      final source =
          '$type\n${prefix}A { %% start\n} %% end A\n${prefix}B { %% start B\n}';
      final doc = ChartDocument(source);
      expect(doc.blocks, {'A': 2, 'B': 4});
      final attr = doc.rules.firstWhere((r) => r.label == 'Attribute');
      expect(
          doc.apply(attr, ['A', 'int', 'amount']),
          source.replaceFirst('} %% end A',
              '  ${prefix.isEmpty ? '' : '+'}int amount\n} %% end A'));
    }
  });

  test('metadata and dependent records have no destructive inspector action',
      () {
    final frames = ChartDocument(
        'eventmodeling\n data Sample { %% example\n tf 1 ui demo "Example"\n }\n tf 2 evt actual [[Sample]]');
    expect(frames.entries, isEmpty);
    expect(frames.rules.first.defaults['Frame'], '1');
    final git =
        ChartDocument('gitGraph\ncommit\nbranch feature\ncommit id: "work"');
    expect(git.canDelete(git.entries.first), isFalse);
    expect(() => git.delete(git.entries.first), throwsFormatException);
    final root = ChartDocument('mindmap\nroot\n A');
    expect(root.canAddSibling(root.entries.first), isFalse);
    final radar = ChartDocument(chartTemplate('radar', AppLocalizationsEn()));
    expect(
        radar
            .canDelete(radar.entries.firstWhere((e) => e.rule.label == 'Axis')),
        isFalse);
  });
}
