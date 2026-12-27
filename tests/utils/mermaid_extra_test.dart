import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:stroom/utils/mermaid_extra.dart';
import 'package:stroom/utils/mermaid_rule.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';

void main() {
  const expectedTypes = <String>{
    'xychart',
    'architecture',
    'c4',
    'kanban',
    'radar',
    'sankey',
    'quadrant',
    'treemap',
    'venn',
    'packet',
    'ishikawa',
    'cynefin',
    'eventModeling',
    'railroad',
    'wardley',
  };

  test('all extra starter templates render', () {
    expect(extraTemplates.keys.toSet(), expectedTypes);
    for (final entry in extraTemplates.entries) {
      expect(
        () => core.Mermaid(measurer: const FlutterTextMeasurer())
            .render(entry.value),
        returnsNormally,
        reason: entry.key,
      );
    }
  });

  test('every chart rule supports add and edit with renderable output', () {
    for (final entry in extraTemplates.entries) {
      final rules = extraRules(entry.key, entry.value);
      expect(rules, isNotEmpty, reason: entry.key);
      expect(rules.any((rule) => rule.add), isTrue, reason: entry.key);
      final document = ChartDocument(entry.value);
      expect(
        document.entries,
        isNotEmpty,
        reason: '${entry.key} sample is editable',
      );
      final existing =
          document.entries.firstWhere((e) => e.rule.label != 'Title');
      final changes = [...existing.values];
      final field = switch (entry.key) {
        'architecture' => 2,
        'xychart' || 'c4' || 'kanban' || 'venn' || 'wardley' || 'railroad' => 1,
        'eventModeling' || 'packet' || 'sankey' => changes.length - 1,
        _ => 0
      };
      changes[field] = switch (entry.key) {
        'radar' => 'Plan, Design, Delivery',
        'wardley' => '0.9',
        'railroad' => '"PATCH"',
        'sankey' => '42',
        _ => 'Updated',
      };
      final editedSample = document.apply(
        existing.rule,
        changes,
        entry: existing,
      );
      expect(
        () => core.Mermaid(measurer: const FlutterTextMeasurer())
            .render(editedSample),
        returnsNormally,
        reason: '${entry.key} edit existing sample',
      );

      final reparsed = ChartDocument(editedSample);
      expect(reparsed.supportsVisual, isTrue, reason: entry.key);
      expect(
          reparsed.entries
              .firstWhere((e) => e.index == existing.index)
              .values[field]
              .trim(),
          changes[field],
          reason: entry.key);
      expect(editedSample.split('\n')..removeAt(existing.index),
          entry.value.split('\n')..removeAt(existing.index),
          reason: entry.key);
      final rule = rules.firstWhere((candidate) => candidate.add);
      final addedLine = rule.encode(rule.defaults.values.toList());
      final added = '${entry.value.trimRight()}\n$addedLine';
      expect(
        () => core.Mermaid(measurer: const FlutterTextMeasurer()).render(added),
        returnsNormally,
        reason: '${entry.key} add: $addedLine',
      );

      final match = RegExp(
        '^(?:${rule.pattern})\$',
        multiLine: false,
      ).firstMatch(addedLine.trim());
      expect(
        match,
        isNotNull,
        reason: '${entry.key} encoded rule did not match',
      );
      final values = [for (var i = 1; i <= match!.groupCount; i++) match[i]!];
      expect(rule.encode(values), addedLine, reason: entry.key);
    }
  });
}
