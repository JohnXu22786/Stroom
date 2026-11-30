import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';

/// Describes a mermaid diagram type with display info
class MermaidDiagramType {
  final String id;
  final String label;
  final IconData icon;
  final String description;

  /// 用于从代码首行检测图表类型的关键字
  final String keyword;

  const MermaidDiagramType({
    required this.id,
    required this.label,
    required this.icon,
    required this.description,
    required this.keyword,
  });
}

/// Template generators for all mermaid.js diagram types.
///
/// Each method returns a complete, valid mermaid code snippet that the
/// user can immediately preview and customise.
class MermaidTemplates {
  MermaidTemplates._();

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Returns the [MermaidDiagramType] list (all supported types).
  static List<MermaidDiagramType> getAllTypes([AppLocalizations? strings]) {
    if (strings == null) return _types;
    return _types.map((type) {
      final localized = switch (type.id) {
        'flowchart' => (
            strings.mermaidCatalogTypeFlowchart,
            strings.mermaidCatalogDescriptionFlowchart,
          ),
        'sequenceDiagram' => (
            strings.mermaidCatalogTypeSequenceDiagram,
            strings.mermaidCatalogDescriptionSequenceDiagram,
          ),
        'classDiagram' => (
            strings.mermaidCatalogTypeClassDiagram,
            strings.mermaidCatalogDescriptionClassDiagram,
          ),
        'stateDiagram' => (
            strings.mermaidCatalogTypeStateDiagram,
            strings.mermaidCatalogDescriptionStateDiagram,
          ),
        'erDiagram' => (
            strings.mermaidCatalogTypeErDiagram,
            strings.mermaidCatalogDescriptionErDiagram,
          ),
        'gantt' => (
            strings.mermaidCatalogTypeGantt,
            strings.mermaidCatalogDescriptionGantt,
          ),
        'pie' => (
            strings.mermaidCatalogTypePie,
            strings.mermaidCatalogDescriptionPie,
          ),
        'journey' => (
            strings.mermaidCatalogTypeJourney,
            strings.mermaidCatalogDescriptionJourney,
          ),
        'gitGraph' => (
            strings.mermaidCatalogTypeGitGraph,
            strings.mermaidCatalogDescriptionGitGraph,
          ),
        'mindmap' => (
            strings.mermaidCatalogTypeMindmap,
            strings.mermaidCatalogDescriptionMindmap,
          ),
        'timeline' => (
            strings.mermaidCatalogTypeTimeline,
            strings.mermaidCatalogDescriptionTimeline,
          ),
        'block' => (
            strings.mermaidCatalogTypeBlock,
            strings.mermaidCatalogDescriptionBlock,
          ),
        'requirement' => (
            strings.mermaidCatalogTypeRequirement,
            strings.mermaidCatalogDescriptionRequirement,
          ),
        _ => (type.label, type.description),
      };
      return MermaidDiagramType(
        id: type.id,
        label: localized.$1,
        icon: type.icon,
        description: localized.$2,
        keyword: type.keyword,
      );
    }).toList(growable: false);
  }

  /// Returns a template string for the given [typeId].
  /// Returns empty string if the type is unknown.
  static String getTemplate(String typeId, {AppLocalizations? strings}) {
    if (strings != null) {
      final localized = switch (typeId) {
        'flowchart' => strings.mermaidCatalogTemplateFlowchart,
        'sequenceDiagram' => strings.mermaidCatalogTemplateSequenceDiagram,
        'classDiagram' => strings.mermaidCatalogTemplateClassDiagram,
        'stateDiagram' => strings.mermaidCatalogTemplateStateDiagram,
        'erDiagram' => strings.mermaidCatalogTemplateErDiagram,
        'gantt' => strings.mermaidCatalogTemplateGantt,
        'pie' => strings.mermaidCatalogTemplatePie,
        'journey' => strings.mermaidCatalogTemplateJourney,
        'gitGraph' => strings.mermaidCatalogTemplateGitGraph,
        'mindmap' => strings.mermaidCatalogTemplateMindmap,
        'timeline' => strings.mermaidCatalogTemplateTimeline,
        'block' => strings.mermaidCatalogTemplateBlock,
        'requirement' => strings.mermaidCatalogTemplateRequirement,
        _ => null,
      };
      if (localized != null) {
        return localized
            .replaceAll('<MERMAID_OPEN_BRACE>', '{')
            .replaceAll('<MERMAID_CLOSE_BRACE>', '}');
      }
    }
    final generator = _generators[typeId];
    if (generator == null) return '';
    return generator();
  }

  /// Inserts a [snippet] (e.g. a new node/edge) into existing mermaid [code].
  /// Appends the snippet on a new line.
  static String insertSnippet(String code, String snippet) {
    if (code.trim().isEmpty) return snippet;
    final buf = StringBuffer(code.trimRight());
    buf.writeln();
    buf.write(snippet);
    return buf.toString();
  }

  /// Assigns an unused ID to class, ER, or block entity snippets.
  static String assignUniqueDiagramEntityId(
    String code,
    String snippet,
    String diagramTypeId,
  ) {
    final patterns = switch (diagramTypeId) {
      'classDiagram' => (
          r'^([ \t]*class[ \t]+)(\S+)(?=[ \t]*\{)',
          r'^[ \t]*class[ \t]+(?:"[^"]+"[ \t]+as[ \t]+)?(\S+)(?=[ \t]*(?:\{|$))|^[ \t]*(\S+)(?:[ \t]+"[^"]+")?[ \t]+[<|>*o().-]+[ \t]+(?:"[^"]+"[ \t]+)?(\S+)(?:[ \t]*:.*)?$|^[ \t]*(\S+?)(?:[ \t]+"[^"]+")?[ \t]*(?=[<|>*o().-]*[-.])[<|>*o().-]+[ \t]*(?:"[^"]+"[ \t]+)?(\S+?)(?:[ \t]*:.*)?$',
        ),
      'erDiagram' => (
          r'^([ \t]*)(\S+)(?=[ \t]*\{)',
          r'^[ \t]*(?:(\S+?)[ \t]*(?=[|{}oO.-]*[-.])[|{}oO.-]+[ \t]*(\S+?)[ \t]*(?::.*)?$|(\S+)[ \t]*\{|(\S+)[ \t]+[|{}oO.-]+[ \t]+(\S+)[ \t]*:.*$)',
        ),
      'block' => (
          r'^([ \t]*)(\S+)(?=\[)',
          r'(?:^|[ \t;<>.=~|\-]|--[ox])(\S+)(?=\[)|(?:^|[ \t;<>.=~|\-]|--[ox]|block:)(NewBlock\d*)(?=[ \t;]|$|\(|\{|:\d+|[-=<>.~|])',
        ),
      _ => null,
    };
    if (patterns == null) return snippet;

    final snippetIdPattern = diagramTypeId == 'block' &&
            RegExp(r'^[ \t]*block[ \t]*\r?\n').hasMatch(snippet)
        ? RegExp(r'^([ \t]*)(\S+)(?=\[)', multiLine: true)
        : RegExp(patterns.$1);
    final snippetId = snippetIdPattern.firstMatch(snippet);
    if (snippetId == null) return snippet;

    final existingIds = <String>{};
    final existingIdPattern = RegExp(patterns.$2);
    for (final sourceLine in code.split('\n')) {
      final line = sourceLine.trimRight();
      if (line.trimLeft().startsWith('%%')) continue;
      for (final existingId in existingIdPattern.allMatches(line)) {
        for (var group = 1; group <= existingId.groupCount; group++) {
          final entityId = existingId[group];
          if (entityId != null) existingIds.add(entityId);
        }
      }
    }

    final baseId = snippetId[2]!;
    var entityId = baseId;
    var suffix = 1;
    while (existingIds.contains(entityId)) {
      entityId = '$baseId${suffix++}';
    }

    return snippet.replaceRange(
      snippetId.start + snippetId[1]!.length,
      snippetId.end,
      entityId,
    );
  }

  /// Assigns unused IDs to the nodes declared in a flowchart snippet.
  static String assignUniqueFlowchartNodeIds(String code, String snippet) {
    final snippetNodeIds = _flowchartNodeIds(snippet);
    if (snippetNodeIds.isEmpty) return snippet;

    final existingIds = _flowchartNodeIds(code);
    final replacements = <String, String>{};
    for (final baseId in snippetNodeIds) {
      var nodeId = baseId;
      var suffix = 1;
      while (existingIds.contains(nodeId)) {
        nodeId = '$baseId${suffix++}';
      }
      existingIds.add(nodeId);
      replacements[baseId] = nodeId;
    }

    if (replacements.entries.every((entry) => entry.key == entry.value)) {
      return snippet;
    }

    final nodeIds = replacements.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final nodeIdPattern = RegExp(
      r'\b(?:' + nodeIds.map(RegExp.escape).join('|') + r')\b',
    );
    final replacementOffsets = <(int, int, String)>[];
    var lineOffset = 0;
    for (final line in snippet.split('\n')) {
      final syntaxLine = _stripFlowchartLabelsAndComments(
        line,
        preserveOffsets: true,
      );
      for (final match in nodeIdPattern.allMatches(syntaxLine)) {
        final before = syntaxLine.substring(0, match.start).trimRight();
        final after = syntaxLine.substring(match.end).trimLeft();
        final startsNode = before.isEmpty ||
            before.endsWith('&') ||
            RegExp(r'(?:[ox])?[-=.~<>]{2,}[ox]?$').hasMatch(before);
        final endsNode = after.isEmpty ||
            after.startsWith(RegExp(r'(?:[ox])?[-=.~<>]{2,}[ox]?')) ||
            after.startsWith(RegExp(r'^[\[({>@:]')) ||
            after.startsWith('&');
        final replacement = replacements[match[0]];
        if (startsNode && endsNode && replacement != null) {
          replacementOffsets.add((
            lineOffset + match.start,
            lineOffset + match.end,
            replacement,
          ));
        }
      }
      lineOffset += line.length + 1;
    }

    var result = snippet;
    for (final (start, end, replacement) in replacementOffsets.reversed) {
      result = result.replaceRange(start, end, replacement);
    }
    return result;
  }

  /// Assigns an unused ID to a subgraph declared in a flowchart snippet.
  static String assignUniqueFlowchartSubgraphId(String code, String snippet) {
    final subgraphIdPattern = RegExp(
      r'(?:^|;)[ \t]*subgraph[ \t]+([^\s;\[]+)',
      multiLine: true,
    );
    final snippetSubgraphId = subgraphIdPattern.firstMatch(snippet);
    if (snippetSubgraphId == null) return snippet;

    final existingIds = <String>{};
    for (final line in code.split('\n')) {
      final flowchartSyntax = line.split('%%').first;
      for (final existingSubgraphId in subgraphIdPattern.allMatches(
        flowchartSyntax,
      )) {
        existingIds.add(existingSubgraphId[1]!);
      }
    }

    final baseId = snippetSubgraphId[1]!;
    var subgraphId = baseId;
    var suffix = 1;
    while (existingIds.contains(subgraphId)) {
      subgraphId = '$baseId${suffix++}';
    }

    if (subgraphId == baseId) return snippet;
    final subgraphIdStart = snippetSubgraphId.end - baseId.length;
    return snippet.replaceRange(
      subgraphIdStart,
      snippetSubgraphId.end,
      subgraphId,
    );
  }

  /// Finds existing IDs from flowchart statements and their link endpoints.
  static Set<String> _flowchartNodeIds(String code) {
    return _flowchartNodeIdMatches(code).map((match) => match.id).toSet();
  }

  static List<({int start, int end, String id})> _flowchartNodeIdMatches(
    String code,
  ) {
    final nodeIdPattern = RegExp(r'\b([A-Za-z_][A-Za-z0-9_]*)\b');
    final matches = <({int start, int end, String id})>[];
    var lineStart = 0;

    for (final line in code.split('\n')) {
      final flowchartSyntax = _stripFlowchartLabelsAndComments(line);
      var statementStart = 0;
      while (statementStart <= flowchartSyntax.length) {
        final statementEnd = flowchartSyntax.indexOf(';', statementStart);
        final end = statementEnd < 0 ? flowchartSyntax.length : statementEnd;
        final statement = flowchartSyntax.substring(statementStart, end);
        if (statement.trim() == 'end') {
          statementStart = end + 1;
          continue;
        }

        for (final match in nodeIdPattern.allMatches(statement)) {
          final before = statement.substring(0, match.start).trimRight();
          final after = statement.substring(match.end).trimLeft();
          final startsNode = before.isEmpty ||
              before.endsWith('&') ||
              RegExp(r'(?:[ox])?[-=.~<>]{2,}[ox]?$').hasMatch(before);
          final endsNode = after.isEmpty ||
              after.startsWith(RegExp(r'(?:[ox])?[-=.~<>]{2,}[ox]?')) ||
              after.startsWith(RegExp(r'^[\[({>@:]')) ||
              after.startsWith('&');

          if (startsNode && endsNode) {
            matches.add((
              start: lineStart + statementStart + match.start,
              end: lineStart + statementStart + match.end,
              id: match[1]!,
            ));
          }
        }

        if (statementEnd < 0) break;
        statementStart = end + 1;
      }
      lineStart += line.length + 1;
    }

    return matches;
  }

  /// Removes label and comment text before checking node-ID syntax.
  static String _stripFlowchartLabelsAndComments(
    String line, {
    bool preserveOffsets = false,
  }) {
    final buffer = StringBuffer();
    final edgeLabelStartPattern = RegExp(r'(---|--|===|==|-\.)([ \t]+)');
    var index = 0;

    while (index < line.length) {
      if (line.startsWith('%%', index)) {
        if (preserveOffsets) buffer.write(' ' * (line.length - index));
        break;
      }

      final char = line[index];
      if (char == '"') {
        final labelStart = index;
        index = _skipDelimitedText(line, index, '"', '"');
        buffer.write(preserveOffsets ? ' ' * (index - labelStart) : ' ');
        continue;
      }

      if (char == '[' || char == '(' || char == '{') {
        final labelStart = index;
        index = _skipDelimitedText(
            line,
            index,
            char,
            switch (char) {
              '[' => ']',
              '(' => ')',
              _ => '}',
            });
        buffer.write(preserveOffsets ? ' ' * (index - labelStart) : ' ');
        continue;
      }

      final previous = index > 0 ? line[index - 1] : '';
      if (char == '>' &&
          previous.isNotEmpty &&
          previous.trim().isNotEmpty &&
          !'<>=-.~'.contains(previous)) {
        final labelStart = index;
        final labelEnd = _asymmetricFlowchartLabelEnd(line, index + 1);
        if (labelEnd != null) {
          buffer.write(''.padRight(labelEnd - index));
          index = labelEnd;
          buffer.write(preserveOffsets ? ' ' * (index - labelStart) : ' ');
          continue;
        }
      }

      if (char == '|') {
        final labelStart = index;
        index = _skipDelimitedText(line, index, '|', '|');
        buffer.write(preserveOffsets ? ' ' * (index - labelStart) : ' ');
        continue;
      }

      final connectorMarkerChar = index > 0 ? line[index - 1] : '';
      final isMarkedConnector =
          (connectorMarkerChar == 'o' || connectorMarkerChar == 'x') &&
              (index < 2 || !RegExp(r'[A-Za-z0-9_]').hasMatch(line[index - 2]));
      final edgeLabelStart = !isMarkedConnector && (char == '-' || char == '=')
          ? edgeLabelStartPattern.matchAsPrefix(line, index)
          : null;
      if (edgeLabelStart != null) {
        final edgeLabelEnd = _flowchartEdgeLabelEnd(
          line,
          index + edgeLabelStart.end,
        );
        if (edgeLabelEnd != null) {
          if (preserveOffsets) {
            final labelContentStart = index + edgeLabelStart.end;
            final edgeConnectorStart = edgeLabelEnd.$1 - edgeLabelEnd.$2.length;
            buffer
              ..write(line.substring(index, labelContentStart))
              ..write(' ' * (edgeConnectorStart - labelContentStart))
              ..write(edgeLabelEnd.$2);
          } else {
            buffer
              ..write(edgeLabelStart[1])
              ..write(' ')
              ..write(edgeLabelEnd.$2)
              ..write(' ');
          }
          index = edgeLabelEnd.$1;
          continue;
        }
      }

      buffer.write(char);
      index++;
    }

    return buffer.toString();
  }

  static int? _asymmetricFlowchartLabelEnd(String line, int start) {
    var index = start;
    var insideQuotes = false;
    while (index < line.length) {
      if (line[index] == r'\' && index + 1 < line.length) {
        index += 2;
        continue;
      }
      if (line[index] == '"') {
        insideQuotes = !insideQuotes;
      } else if (!insideQuotes && line[index] == ']') {
        return index + 1;
      }
      index++;
    }
    return null;
  }

  static (int, String)? _flowchartEdgeLabelEnd(String line, int start) {
    final edgeConnectorPattern = RegExp(r'(-->|---|==>|===|-\.->|\.->)');
    var index = start;

    while (index < line.length) {
      if (line.startsWith('%%', index) || line[index] == ';') {
        return null;
      }
      if (line[index] == '"') {
        index = _skipDelimitedText(line, index, '"', '"');
        continue;
      }

      final connector = edgeConnectorPattern.matchAsPrefix(line, index);
      if (index > start &&
          (line[index - 1] == ' ' || line[index - 1] == '\t') &&
          connector != null) {
        return (index + connector.end, connector[1]!);
      }
      index++;
    }

    return null;
  }

  static int _skipDelimitedText(
    String text,
    int start,
    String opening,
    String closing,
  ) {
    var index = start + opening.length;
    if (opening == closing) {
      var insideQuotes = false;
      while (index < text.length) {
        if (text[index] == r'\' && index + 1 < text.length) {
          index += 2;
          continue;
        }
        if (opening != '"' && text[index] == '"') {
          insideQuotes = !insideQuotes;
          index++;
          continue;
        }
        if (!insideQuotes && text[index] == closing) return index + 1;
        index++;
      }
      return index;
    }

    var depth = 1;
    var insideQuotes = false;

    while (index < text.length) {
      final char = text[index];
      if (char == r'\' && index + 1 < text.length) {
        index += 2;
        continue;
      }
      if (char == '"') {
        insideQuotes = !insideQuotes;
      } else if (!insideQuotes) {
        if (char == opening) depth++;
        if (char == closing && --depth == 0) return index + 1;
      }
      index++;
    }

    return index;
  }

  /// Assigns an unused ID to a requirement snippet for the current diagram.
  static String assignUniqueRequirementId(String code, String snippet) {
    final isRequirementDiagram = RegExp(
      r'^[ \t]*requirementDiagram(?:[ \t]|$)',
      multiLine: true,
    ).hasMatch(code);
    final isRequirementSnippet = RegExp(
      r'^[ \t]*requirement[ \t]+\S+[ \t]*\{',
      multiLine: true,
    ).hasMatch(snippet);
    if (!isRequirementDiagram || !isRequirementSnippet) return snippet;

    final idPattern = RegExp(r'^([ \t]*id[ \t]*:[ \t]*)(\S+)', multiLine: true);
    final snippetId = idPattern.firstMatch(snippet);
    if (snippetId == null) return snippet;

    final existingIds =
        idPattern.allMatches(code).map((match) => match[2]!).toSet();
    var nextId = 1;
    while (existingIds.contains('$nextId')) {
      nextId++;
    }

    return snippet.replaceRange(
      snippetId.start,
      snippetId.end,
      '${snippetId[1]}$nextId',
    );
  }

  /// Adds a Gantt task that depends on the last task ID in [code].
  ///
  /// If the chart has tasks but none has an ID, one is assigned to the last
  /// task that does not itself depend on another task.
  static String insertGanttDependencyTask(
    String code, {
    AppLocalizations? strings,
  }) {
    final lines = code.split('\n');
    final dateFormat = _ganttDateFormat(code);
    final taskIds = <String>[];
    var lastRootTaskIndex = -1;
    var inAccDescrBlock = false;

    for (var index = 0; index < lines.length; index++) {
      final directiveLine = lines[index].split('%%').first;
      if (inAccDescrBlock) {
        if (directiveLine.contains('}')) inAccDescrBlock = false;
        continue;
      }
      if (RegExp(
        r'^\s*accDescr\s*\{',
        caseSensitive: false,
      ).hasMatch(directiveLine)) {
        inAccDescrBlock = !directiveLine.contains('}');
        continue;
      }

      final attributes = _ganttTaskAttributes(lines[index], dateFormat);
      if (attributes == null) continue;

      taskIds.addAll(_ganttTaskIds(attributes));
      if (!attributes.any(_isGanttDependency) &&
          (attributes.any(_isGanttDuration) ||
              _isGanttExplicitDateRange(attributes, dateFormat))) {
        lastRootTaskIndex = index;
      }
    }

    final dependencyId =
        taskIds.isNotEmpty ? taskIds.last : _nextGanttTaskId(code);
    if (taskIds.isEmpty && lastRootTaskIndex >= 0) {
      lines[lastRootTaskIndex] = _addGanttTaskId(
        lines[lastRootTaskIndex],
        dependencyId,
      );
    }

    var updatedCode = lines.join('\n');
    final dependencyTaskName = strings?.localeName.startsWith('en') == true
        ? strings!.mermaidCatalogGanttDependencyBaseTask
        : '依赖基准任务';
    final followUpTaskName = strings?.localeName.startsWith('en') == true
        ? strings!.mermaidCatalogGanttDependentTaskName
        : '后续任务';
    if (taskIds.isEmpty && lastRootTaskIndex < 0) {
      final startDate = _ganttStartDate(code);
      updatedCode = insertSnippet(
        updatedCode,
        '  $dependencyTaskName :$dependencyId, $startDate, 1d',
      );
    }

    return insertSnippet(
      updatedCode,
      '  $followUpTaskName :after $dependencyId, 5d',
    );
  }

  static List<String>? _ganttTaskAttributes(String line, String dateFormat) {
    final commentIndex = line.indexOf('%%');
    final taskLine =
        commentIndex < 0 ? line : line.substring(0, commentIndex).trimRight();
    final trimmedLine = taskLine.trim();
    if (trimmedLine.isEmpty ||
        trimmedLine.startsWith('%%') ||
        trimmedLine.startsWith('section ') ||
        _isGanttDirective(trimmedLine)) {
      return null;
    }

    final separatorIndex = taskLine.indexOf(':');
    if (separatorIndex <= 0) return null;

    final attributes = taskLine
        .substring(separatorIndex + 1)
        .split(',')
        .map((attribute) => attribute.trim())
        .toList();
    return _mergeGanttDateFields(attributes, dateFormat);
  }

  static List<String> _mergeGanttDateFields(
    List<String> attributes,
    String dateFormat,
  ) {
    final merged = <String>[];
    var index = 0;
    while (index < attributes.length) {
      var dateEnd = -1;
      for (var end = index; end < attributes.length; end++) {
        final candidate = attributes.sublist(index, end + 1).join(', ');
        if (_isGanttDate(candidate, dateFormat)) {
          dateEnd = end;
          break;
        }
      }

      if (dateEnd < index) {
        merged.add(attributes[index]);
        index++;
      } else {
        merged.add(attributes.sublist(index, dateEnd + 1).join(', '));
        index = dateEnd + 1;
      }
    }
    return merged;
  }

  static bool _isGanttTaskTag(String attribute) => const {
        'active',
        'done',
        'crit',
        'milestone',
      }.contains(attribute.toLowerCase());

  static List<String> _ganttTaskIds(List<String> attributes) {
    final values =
        attributes.where((attribute) => !_isGanttTaskTag(attribute)).toList();
    if (values.length < 3 || !_isGanttTaskId(values.first)) {
      return const [];
    }
    return [values.first];
  }

  static bool _isGanttTaskId(String attribute) =>
      RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_-]*$').hasMatch(attribute) &&
      !_isGanttTaskTag(attribute) &&
      !_isGanttDuration(attribute) &&
      !_isGanttDependency(attribute);

  static bool _isGanttDuration(String attribute) => RegExp(
        r'^\d+(?:\.\d+)?\s*(?:ms|[smhdwy])$',
        caseSensitive: false,
      ).hasMatch(attribute);

  static bool _isGanttDependency(String attribute) => RegExp(
        r'^(?:after|until)\s+\S+',
        caseSensitive: false,
      ).hasMatch(attribute);

  static bool _isGanttDirective(String line) => RegExp(
        r'^(?:title|dateFormat|axisFormat|tickInterval|excludes|includes|'
        r'todayMarker|weekday|weekend|accTitle|accDescr)\b',
        caseSensitive: false,
      ).hasMatch(line);

  static bool _isGanttExplicitDateRange(
    List<String> attributes,
    String dateFormat,
  ) {
    final values =
        attributes.where((attribute) => !_isGanttTaskTag(attribute)).toList();
    return values.length == 2 &&
        values.every((value) => _isGanttDate(value, dateFormat));
  }

  static bool _isGanttDate(String value, String dateFormat) {
    const dateTokens = {
      'dddd': r'[A-Za-z]+',
      'ddd': r'[A-Za-z]{3}',
      'dd': r'[A-Za-z]{2}',
      'd': r'[0-6]',
      'YYYY': r'\d{4}',
      'YY': r'\d{2}',
      'MMMM': r'[A-Za-z]+',
      'MMM': r'[A-Za-z]{3}',
      'MM': r'\d{2}',
      'M': r'\d{1,2}',
      'Do': r'\d{1,2}(?:st|nd|rd|th)',
      'DD': r'\d{2}',
      'D': r'\d{1,2}',
      'HH': r'\d{2}',
      'H': r'\d{1,2}',
      'hh': r'\d{2}',
      'h': r'\d{1,2}',
      'mm': r'\d{2}',
      'm': r'\d{1,2}',
      'ss': r'\d{2}',
      's': r'\d{1,2}',
      'a': r'(?:am|pm)',
      'A': r'(?:AM|PM)',
      'SSS': r'\d{3}',
      'ZZ': r'[+-]\d{4}',
      'Z': r'[+-]\d{2}:\d{2}',
    };
    final tokenPattern = RegExp(
      r'\[[^\]]*\]|dddd|ddd|dd|Do|d|'
      r'YYYY|MMMM|MMM|YY|MM|M|DD|D|'
      r'HH|H|hh|h|mm|m|ss|s|SSS|ZZ|Z|a|A',
    );
    final pattern = StringBuffer('^');
    var formatOffset = 0;
    for (final match in tokenPattern.allMatches(dateFormat)) {
      pattern.write(
        _ganttLiteralPattern(dateFormat.substring(formatOffset, match.start)),
      );
      final token = match.group(0)!;
      pattern.write(
        token.startsWith('[')
            ? _ganttLiteralPattern(token.substring(1, token.length - 1))
            : dateTokens[token]!,
      );
      formatOffset = match.end;
    }
    pattern.write(_ganttLiteralPattern(dateFormat.substring(formatOffset)));
    pattern.write(r'$');
    return RegExp(pattern.toString(), caseSensitive: false).hasMatch(value);
  }

  static String _ganttLiteralPattern(String literal) =>
      RegExp.escape(literal).replaceAll(',', r',\s*');

  static String _nextGanttTaskId(String code) {
    var suffix = 1;
    while (code.contains('dependencyTask$suffix')) {
      suffix++;
    }
    return 'dependencyTask$suffix';
  }

  static String _addGanttTaskId(String line, String taskId) {
    final commentIndex = line.indexOf('%%');
    final taskLine =
        commentIndex < 0 ? line : line.substring(0, commentIndex).trimRight();
    final separatorIndex = taskLine.indexOf(':');
    var fieldStart = separatorIndex + 1;
    var insertionIndex = taskLine.length;
    while (fieldStart <= taskLine.length) {
      final commaIndex = taskLine.indexOf(',', fieldStart);
      final fieldEnd = commaIndex < 0 ? taskLine.length : commaIndex;
      final field = taskLine.substring(fieldStart, fieldEnd);
      if (!_isGanttTaskTag(field.trim())) {
        insertionIndex = fieldStart + RegExp(r'^\s*').firstMatch(field)!.end;
        break;
      }
      if (commaIndex < 0) break;
      fieldStart = commaIndex + 1;
    }

    final updatedTaskLine = '${taskLine.substring(0, insertionIndex)}$taskId, '
        '${taskLine.substring(insertionIndex)}';
    if (commentIndex < 0) return updatedTaskLine;

    final commentSpacing = line.substring(
      taskLine.trimRight().length,
      commentIndex,
    );
    return '$updatedTaskLine$commentSpacing${line.substring(commentIndex)}';
  }

  static String _ganttStartDate(String code) {
    final dateFormat = _ganttDateFormat(code);
    final now = DateTime.now();
    final timezoneOffset = now.timeZoneOffset.inMinutes;
    final timezoneSign = timezoneOffset < 0 ? '-' : '+';
    final timezoneHours = (timezoneOffset.abs() ~/ 60).toString().padLeft(
          2,
          '0',
        );
    final timezoneMinutes = (timezoneOffset.abs() % 60).toString().padLeft(
          2,
          '0',
        );
    const shortMonthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const longMonthNames = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    const shortDayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    const minDayNames = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    const longDayNames = [
      'Sunday',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
    ];
    final dayOfWeek = now.weekday % 7;
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final replacements = {
      'dddd': longDayNames[dayOfWeek],
      'ddd': shortDayNames[dayOfWeek],
      'dd': minDayNames[dayOfWeek],
      'd': dayOfWeek.toString(),
      'YYYY': now.year.toString(),
      'YY': (now.year % 100).toString().padLeft(2, '0'),
      'MMMM': longMonthNames[now.month - 1],
      'MMM': shortMonthNames[now.month - 1],
      'MM': now.month.toString().padLeft(2, '0'),
      'M': now.month.toString(),
      'Do': _ganttOrdinalDay(now.day),
      'DD': now.day.toString().padLeft(2, '0'),
      'D': now.day.toString(),
      'HH': now.hour.toString().padLeft(2, '0'),
      'H': now.hour.toString(),
      'hh': hour12.toString().padLeft(2, '0'),
      'h': hour12.toString(),
      'mm': now.minute.toString().padLeft(2, '0'),
      'm': now.minute.toString(),
      'ss': now.second.toString().padLeft(2, '0'),
      's': now.second.toString(),
      'SSS': now.millisecond.toString().padLeft(3, '0'),
      'ZZ': '$timezoneSign$timezoneHours$timezoneMinutes',
      'Z': '$timezoneSign$timezoneHours:$timezoneMinutes',
      'a': now.hour < 12 ? 'am' : 'pm',
      'A': now.hour < 12 ? 'AM' : 'PM',
    };
    return dateFormat.replaceAllMapped(
      RegExp(
        r'\[[^\]]*\]|dddd|ddd|dd|Do|d|'
        r'YYYY|MMMM|MMM|YY|MM|M|DD|D|'
        r'HH|H|hh|h|mm|m|ss|s|SSS|ZZ|Z|a|A',
      ),
      (match) {
        final token = match.group(0)!;
        return token.startsWith('[')
            ? token.substring(1, token.length - 1)
            : replacements[token]!;
      },
    );
  }

  static String _ganttOrdinalDay(int day) {
    final suffix = day % 100 >= 11 && day % 100 <= 13
        ? 'th'
        : const {1: 'st', 2: 'nd', 3: 'rd'}[day % 10] ?? 'th';
    return '$day$suffix';
  }

  static String _ganttDateFormat(String code) {
    final dateFormatPattern = RegExp(
      r'^\s*dateFormat\s+(.+?)\s*$',
      caseSensitive: false,
    );
    final accDescrBlockPattern = RegExp(
      r'^\s*accDescr\s*\{',
      caseSensitive: false,
    );
    var inAccDescrBlock = false;

    for (final line in code.split('\n')) {
      final directiveLine = line.split('%%').first;
      if (inAccDescrBlock) {
        if (directiveLine.contains('}')) inAccDescrBlock = false;
        continue;
      }
      if (accDescrBlockPattern.hasMatch(directiveLine)) {
        inAccDescrBlock = !directiveLine.contains('}');
        continue;
      }

      final dateFormatMatch = dateFormatPattern.firstMatch(directiveLine);
      if (dateFormatMatch != null) return dateFormatMatch.group(1)!.trim();
    }

    return 'YYYY-MM-DD';
  }

  // ---------------------------------------------------------------------------
  // Diagram type metadata
  // ---------------------------------------------------------------------------

  static const _types = <MermaidDiagramType>[
    MermaidDiagramType(
      id: 'flowchart',
      label: '流程图',
      icon: Icons.account_tree,
      description: '流程图 — 展示步骤、分支与循环',
      keyword: 'graph',
    ),
    MermaidDiagramType(
      id: 'sequenceDiagram',
      label: '时序图',
      icon: Icons.swap_vert,
      description: '时序图 — 展示对象之间的交互顺序',
      keyword: 'sequenceDiagram',
    ),
    MermaidDiagramType(
      id: 'classDiagram',
      label: '类图',
      icon: Icons.category,
      description: '类图 — 展示类的属性与方法关系',
      keyword: 'classDiagram',
    ),
    MermaidDiagramType(
      id: 'stateDiagram',
      label: '状态图',
      icon: Icons.loop,
      description: '状态图 — 展示状态流转',
      keyword: 'stateDiagram',
    ),
    MermaidDiagramType(
      id: 'erDiagram',
      label: 'ER图',
      icon: Icons.hub,
      description: 'ER图 — 展示实体关系',
      keyword: 'erDiagram',
    ),
    MermaidDiagramType(
      id: 'gantt',
      label: '甘特图',
      icon: Icons.bar_chart,
      description: '甘特图 — 展示项目时间线',
      keyword: 'gantt',
    ),
    MermaidDiagramType(
      id: 'pie',
      label: '饼图',
      icon: Icons.pie_chart,
      description: '饼图 — 展示占比数据',
      keyword: 'pie',
    ),
    MermaidDiagramType(
      id: 'journey',
      label: '用户旅程图',
      icon: Icons.route,
      description: '用户旅程图 — 展示用户体验流程',
      keyword: 'journey',
    ),
    MermaidDiagramType(
      id: 'gitGraph',
      label: 'Git分支图',
      icon: Icons.call_split,
      description: 'Git分支图 — 展示Git分支与提交',
      keyword: 'gitGraph',
    ),
    MermaidDiagramType(
      id: 'mindmap',
      label: '思维导图',
      icon: Icons.psychology,
      description: '思维导图 — 展示层级结构',
      keyword: 'mindmap',
    ),
    MermaidDiagramType(
      id: 'timeline',
      label: '时间线',
      icon: Icons.timeline,
      description: '时间线 — 按时间顺序展示事件',
      keyword: 'timeline',
    ),
    MermaidDiagramType(
      id: 'block',
      label: '块图',
      icon: Icons.grid_view,
      description: '块图 — 展示块级布局与关系',
      keyword: 'block-beta',
    ),
    MermaidDiagramType(
      id: 'requirement',
      label: '需求图',
      icon: Icons.checklist,
      description: '需求图 — 展示需求与实现关系',
      keyword: 'requirementDiagram',
    ),
  ];

  // ---------------------------------------------------------------------------
  // Template generators (keyed by typeId)
  // ---------------------------------------------------------------------------

  static final Map<String, String Function()> _generators = {
    'flowchart': _flowchartTemplate,
    'sequenceDiagram': _sequenceDiagramTemplate,
    'classDiagram': _classDiagramTemplate,
    'stateDiagram': _stateDiagramTemplate,
    'erDiagram': _erDiagramTemplate,
    'gantt': _ganttTemplate,
    'pie': _pieTemplate,
    'journey': _journeyTemplate,
    'gitGraph': _gitGraphTemplate,
    'mindmap': _mindmapTemplate,
    'timeline': _timelineTemplate,
    'block': _blockTemplate,
    'requirement': _requirementTemplate,
  };

  static String _flowchartTemplate() {
    return '''graph TD
  A[开始]
  B[处理步骤]
  C{判断条件}
  D[结束]

  A --> B
  B --> C
  C -->|是| D
  C -->|否| B''';
  }

  static String _sequenceDiagramTemplate() {
    return '''sequenceDiagram
  participant 用户
  participant 系统
  participant 数据库

  用户->>系统: 发送请求
  系统->>数据库: 查询数据
  数据库-->>系统: 返回结果
  系统-->>用户: 显示结果''';
  }

  static String _classDiagramTemplate() {
    return '''classDiagram
  class Person {
    +String name
    +int age
    +getName() String
    +setName(String name) void
  }
  class Student {
    +String studentId
    +study() void
  }
  class Teacher {
    +String teacherId
    +teach() void
  }
  Student --|> Person
  Teacher --|> Person''';
  }

  static String _stateDiagramTemplate() {
    return '''stateDiagram-v2
  [*] --> 待处理
  待处理 --> 处理中
  处理中 --> 已完成
  处理中 --> 失败
  失败 --> 待处理
  已完成 --> [*]''';
  }

  static String _erDiagramTemplate() {
    return '''erDiagram
  CUSTOMER ||--o{ ORDER : places
  ORDER ||--|{ ORDER_ITEM : contains
  PRODUCT ||--o{ ORDER_ITEM : includes
  CUSTOMER {
    int id PK
    string name
    string email
  }
  ORDER {
    int id PK
    int customer_id FK
    date order_date
  }
  PRODUCT {
    int id PK
    string name
    float price
  }''';
  }

  static String _ganttTemplate() {
    return '''gantt
  title 项目甘特图
  dateFormat  YYYY-MM-DD
  axisFormat  %m/%d

  section 需求阶段
  需求分析     :a1, 2024-01-01, 14d
  原型设计     :a2, after a1, 10d

  section 开发阶段
  前端开发     :b1, after a2, 20d
  后端开发     :b2, after a2, 20d
  接口联调     :b3, after b1, 7d

  section 测试阶段
  功能测试     :c1, after b3, 10d
  部署上线     :c2, after c1, 3d''';
  }

  static String _pieTemplate() {
    return '''pie showData
  title 数据分布
  "类别A" : 40
  "类别B" : 25
  "类别C" : 20
  "类别D" : 15''';
  }

  static String _journeyTemplate() {
    return '''journey
  title 用户注册流程
  section 注册页面
    打开注册页: 5: 用户
    填写信息: 3: 用户
    提交申请: 4: 用户
  section 验证阶段
    接收验证码: 3: 系统
    输入验证码: 4: 用户
    验证成功: 5: 系统, 用户''';
  }

  static String _gitGraphTemplate() {
    return '''gitGraph
  commit id: "初始提交"
  commit id: "添加功能A"
  branch develop
  checkout develop
  commit id: "开发新功能"
  commit id: "修复bug"
  checkout main
  merge develop
  commit id: "发布v1.0"''';
  }

  static String _mindmapTemplate() {
    return '''mindmap
  root((项目管理))
    需求
      功能需求
      非功能需求
    开发
      前端
      后端
    测试
      单元测试
      集成测试
    部署
      测试环境
      生产环境''';
  }

  static String _timelineTemplate() {
    return '''timeline
  title 项目里程碑
  2024-Q1 : 需求调研 : 方案确定
  2024-Q2 : 开发阶段 : 功能实现
  2024-Q3 : 测试阶段 : Bug修复 : 性能优化
  2024-Q4 : 部署上线 : 运营维护''';
  }

  static String _blockTemplate() {
    return '''block-beta
  columns 3
  A["需求"] B["开发"] C["测试"]
  D["部署"] E["运维"] F["监控"]
  A --> B
  B --> C
  C --> D
  D --> E
  E --> F''';
  }

  static String _requirementTemplate() {
    return '''requirementDiagram
  requirement 用户登录 {
    id: 1
    text: 用户能够使用账号密码登录系统
    risk: medium
    verifyMethod: test
  }
  element 登录页面 {
    type: UI
  }
  element 认证服务 {
    type: Service
  }
  登录页面 - satisfies -> 用户登录
  认证服务 - verifies -> 用户登录''';
  }

  static List<(String label, String snippet)> _requirementRelationshipSnippets(
    String code,
  ) {
    final requirementId = RegExp(
      r'^[ \t]*(?:requirement|functionalRequirement|interfaceRequirement|'
      r'performanceRequirement|physicalRequirement|designConstraint)[ \t]+'
      r'([^\s{]+)[ \t]*\{',
      multiLine: true,
      caseSensitive: false,
    ).firstMatch(code)?[1];
    final elementDeclarations = RegExp(
      r'^[ \t]*element[ \t]+([^\s{]+)[ \t]*\{',
      multiLine: true,
      caseSensitive: false,
    ).allMatches(code).toList();
    if (requirementId == null || elementDeclarations.isEmpty) return const [];

    final satisfiesElement = elementDeclarations.first[1]!;
    var verificationElement = satisfiesElement;
    for (final element in elementDeclarations) {
      final closingBrace = code.indexOf('}', element.end);
      if (closingBrace < 0) continue;

      final elementBody = code.substring(element.end, closingBrace);
      if (RegExp(
        r'^[ \t]*type[ \t]*:[ \t]*Service[ \t]*$',
        multiLine: true,
        caseSensitive: false,
      ).hasMatch(elementBody)) {
        verificationElement = element[1]!;
        break;
      }
    }

    return [
      ('添加关联', '  $satisfiesElement - satisfies -> $requirementId'),
      ('添加验证', '  $verificationElement - verifies -> $requirementId'),
    ];
  }

  // ---------------------------------------------------------------------------
  // Context-specific snippets for each diagram type
  // ---------------------------------------------------------------------------

  static String? _gitGraphConfiguredMainBranch(String code) {
    final mainBranchNamePattern = RegExp(
      r'''["']?mainBranchName["']?\s*:\s*["']?([^\s"',}#]+)''',
    );
    final initDirectives = RegExp(r'%%\{\s*init\s*:\s*(.*?)\}%%', dotAll: true);
    final gitGraphConfigPattern = RegExp(
      r'''["']?gitGraph["']?\s*:\s*\{([^}]*)\}''',
      dotAll: true,
    );

    for (final directive in initDirectives.allMatches(code)) {
      final gitGraphConfig = gitGraphConfigPattern.firstMatch(directive[1]!);
      final mainBranchName = mainBranchNamePattern.firstMatch(
        gitGraphConfig?.group(1) ?? '',
      );
      if (mainBranchName != null) return mainBranchName[1];
    }

    final frontmatter = RegExp(
      r'^---[ \t]*\r?\n([\s\S]*?)\r?\n---[ \t]*(?:\r?\n|$)',
    ).firstMatch(code);
    if (frontmatter == null) return null;

    var gitGraphIndent = -1;
    for (final line in frontmatter[1]!.split(RegExp(r'\r?\n'))) {
      final trimmedLine = line.trimLeft();
      if (trimmedLine.isEmpty || trimmedLine.startsWith('#')) continue;
      final indentation = line.length - trimmedLine.length;
      if (gitGraphIndent >= 0 && indentation <= gitGraphIndent) {
        gitGraphIndent = -1;
      }
      if (gitGraphIndent < 0 &&
          RegExp(r'''^["']?gitGraph["']?\s*:\s*(?:#.*)?$''')
              .hasMatch(trimmedLine)) {
        gitGraphIndent = indentation;
        continue;
      }
      final inlineGitGraphConfig = gitGraphConfigPattern.firstMatch(
        trimmedLine,
      );
      if (inlineGitGraphConfig != null) {
        final mainBranchName = mainBranchNamePattern.firstMatch(
          inlineGitGraphConfig[1]!,
        );
        if (mainBranchName != null) return mainBranchName[1];
      }
      if (gitGraphIndent >= 0 && indentation > gitGraphIndent) {
        final mainBranchName = mainBranchNamePattern.firstMatch(trimmedLine);
        if (mainBranchName != null) return mainBranchName[1];
      }
    }

    return null;
  }

  static String? _gitGraphMergeTarget(String code) {
    final branches = RegExp(
      r'^\s*branch\s+(\S+)',
      multiLine: true,
    ).allMatches(code).map((match) => match[1]!).toSet();
    final configuredMainBranch = _gitGraphConfiguredMainBranch(code);
    final mainBranch = configuredMainBranch ?? 'main';
    var activeBranch = mainBranch;

    for (final checkout in RegExp(
      r'^[ \t]*checkout[ \t]+(\S+)',
      multiLine: true,
    ).allMatches(code)) {
      activeBranch = checkout[1]!;
    }

    final candidates = <String>{
      if (branches.contains('develop') || configuredMainBranch == 'develop')
        'develop',
      ...branches,
      mainBranch,
    };
    for (final branch in candidates) {
      if (branch != activeBranch) return branch;
    }
    return null;
  }

  /// Returns a list of "snippet buttons" for a given diagram [typeId].
  /// Each entry is (label, snippetText).
  static List<(String label, String snippet)> getSnippets(
    String typeId, {
    String? code,
    AppLocalizations? strings,
  }) {
    final snippets = _getSnippets(typeId, code: code);
    if (strings == null || !strings.localeName.startsWith('en')) {
      return snippets;
    }
    final labels = <String, String>{
      '添加节点': strings.mermaidCatalogActionAddNode,
      '添加菱形判断': strings.mermaidCatalogActionAddDecision,
      '添加连接线': strings.mermaidCatalogActionAddEdge,
      '添加子图': strings.mermaidCatalogActionAddSubgraph,
      '添加参与者': strings.mermaidCatalogActionAddParticipant,
      '添加请求': strings.mermaidCatalogActionAddRequest,
      '添加响应': strings.mermaidCatalogActionAddResponse,
      '添加备注': strings.mermaidCatalogActionAddNote,
      '添加类': strings.mermaidCatalogActionAddClass,
      '添加继承': strings.mermaidCatalogActionAddInheritance,
      '添加关联': strings.mermaidCatalogActionAddRelationship,
      '添加聚合': strings.mermaidCatalogActionAddAggregation,
      '添加状态': strings.mermaidCatalogActionAddState,
      '添加转换': strings.mermaidCatalogActionAddTransition,
      '添加开始': strings.mermaidCatalogActionAddStart,
      '添加结束': strings.mermaidCatalogActionAddEnd,
      '添加实体': strings.mermaidCatalogActionAddEntity,
      '添加一对多': strings.mermaidCatalogActionAddOneToMany,
      '添加多对多': strings.mermaidCatalogActionAddManyToMany,
      '添加一对一': strings.mermaidCatalogActionAddOneToOne,
      '添加阶段': strings.mermaidCatalogActionAddPhase,
      '添加任务': strings.mermaidCatalogActionAddTask,
      '添加依赖任务': strings.mermaidCatalogActionAddDependentTask,
      '添加里程碑': strings.mermaidCatalogActionAddMilestone,
      '添加类别': strings.mermaidCatalogActionAddCategory,
      '添加标题': strings.mermaidCatalogActionAddTitle,
      '添加系统任务': strings.mermaidCatalogActionAddSystemTask,
      '添加多人任务': strings.mermaidCatalogActionAddMultiPersonTask,
      '添加提交': strings.mermaidCatalogActionAddCommit,
      '创建分支': strings.mermaidCatalogActionCreateBranch,
      '切换分支': strings.mermaidCatalogActionSwitchBranch,
      '合并分支': strings.mermaidCatalogActionMergeBranch,
      '添加分支': strings.mermaidCatalogActionAddBranch,
      '添加子分支': strings.mermaidCatalogActionAddChildBranch,
      '添加主题': strings.mermaidCatalogActionAddTopic,
      '添加时间段': strings.mermaidCatalogActionAddPeriod,
      '添加块': strings.mermaidCatalogActionAddBlock,
      '添加列': strings.mermaidCatalogActionAddColumns,
      '添加连接': strings.mermaidCatalogActionAddConnection,
      '添加子块': strings.mermaidCatalogActionAddChildBlock,
      '添加需求': strings.mermaidCatalogActionAddRequirement,
      '添加元素': strings.mermaidCatalogActionAddElement,
      '添加验证': strings.mermaidCatalogActionAddVerification,
    };
    const content = <(String, String), String>{
      ('flowchart', '添加节点'): '  NewNode[New node]',
      ('flowchart', '添加菱形判断'): '  Condition{Condition}',
      ('flowchart', '添加子图'): 'subgraph 子图名称 [Subgraph]\n  Node1[Node 1]\nend',
      ('sequenceDiagram', '添加请求'): 'A->>B: Request message',
      ('sequenceDiagram', '添加响应'): 'B-->>A: Response message',
      ('sequenceDiagram', '添加备注'): 'Note over A,B: Note',
      ('sequenceDiagram', '添加参与者'): 'participant "New participant" as 新参与者',
      ('classDiagram', '添加类'):
          'class "New class" as 新类 {\n  +String attribute\n  +method() void\n}',
      ('classDiagram', '添加继承'):
          'class "Child" as 子类\nclass "Parent" as 父类\n子类 --|> 父类',
      ('classDiagram', '添加关联'):
          'class "Class A" as 类A\nclass "Class B" as 类B\n类A --> 类B',
      ('classDiagram', '添加聚合'):
          'class "Whole" as 整体\nclass "Part" as 部分\n整体 o-- 部分',
      ('stateDiagram', '添加状态'): '  state "New state" as 新状态',
      ('stateDiagram', '添加转换'):
          '  state "State 1" as 状态1\n  state "State 2" as 状态2\n  状态1 --> 状态2',
      ('stateDiagram', '添加开始'):
          '  state "Initial state" as 初始状态\n  [*] --> 初始状态',
      ('stateDiagram', '添加结束'): '  state "Final state" as 最终状态\n  最终状态 --> [*]',
      ('erDiagram', '添加一对多'): '  实体A ||--o{ 实体B : owns',
      ('erDiagram', '添加多对多'): '  实体A }o--o{ 实体B : relates',
      ('erDiagram', '添加一对一'): '  实体A ||--|| 实体B : corresponds',
      // Entity names are Mermaid identifiers; keep them stable across locales.
      ('erDiagram', '添加实体'): '  新实体 {\n    int id PK\n    string name\n  }',
      ('gantt', '添加阶段'): '  section New phase',
      ('gantt', '添加任务'): '  New task :{date}, 7d',
      ('gantt', '添加依赖任务'): '  Follow-up task :after a1, 5d',
      ('gantt', '添加里程碑'): '  Milestone :milestone, {date}, 0d',
      ('pie', '添加类别'): '  "New category" : 30',
      ('pie', '添加标题'): 'title Pie chart title',
      ('journey', '添加阶段'): '  section New phase',
      ('journey', '添加任务'): '    New task: 3: User',
      ('journey', '添加系统任务'): '    System process: 5: System',
      ('journey', '添加多人任务'): '    Collaborative task: 4: User, System',
      ('gitGraph', '添加提交'): '  commit id: "New commit"',
      ('gitGraph', '添加分支'): '  branch 新分支',
      ('gitGraph', '切换分支'): '  checkout 新分支',
      ('mindmap', '添加分支'): '    New branch',
      ('mindmap', '添加子分支'): '      Child branch',
      ('mindmap', '添加主题'): '    New topic',
      ('timeline', '添加时间段'): '  2024-Q1 : Event 1 : Event 2',
      ('timeline', '添加标题'): 'title Timeline title',
      ('block', '添加块'): '  NewBlock["New block"]',
      ('block', '添加列'): '  columns 3',
      ('block', '添加连接'): '  A --> B',
      ('block', '添加子块'): '  block\n    A["Block A"]\n  end',
      (
        'requirement',
        '添加需求'
      ): '  requirement 新需求 {\n    id: 1\n    text: Requirement description\n  }',
      ('requirement', '添加元素'): '  element 新元素 {\n    type: UI\n  }',
    };
    final date = _ganttStartDate(code ?? '');
    return snippets
        .map(
          (item) => (
            labels[item.$1] ?? item.$1,
            (content[(typeId, item.$1)] ?? item.$2).replaceAll('{date}', date),
          ),
        )
        .toList(growable: false);
  }

  static List<(String label, String snippet)> _getSnippets(
    String typeId, {
    String? code,
  }) {
    switch (typeId) {
      case 'flowchart':
        return [
          ('添加节点', '  NewNode[新节点]'),
          ('添加菱形判断', '  Condition{判断条件}'),
          ('添加连接线', '  Node1 --> Node2'),
          ('添加子图', 'subgraph 子图名称\n  Node1[节点1]\nend'),
        ];
      case 'sequenceDiagram':
        return [
          ('添加参与者', 'participant 新参与者'),
          ('添加请求', 'A->>B: 请求消息'),
          ('添加响应', 'B-->>A: 响应消息'),
          ('添加备注', 'Note over A,B: 备注内容'),
        ];
      case 'classDiagram':
        return [
          ('添加类', 'class 新类 {\n  +String 属性\n  +方法() void\n}'),
          ('添加继承', '子类 --|> 父类'),
          ('添加关联', '类A --> 类B'),
          ('添加聚合', '整体 o-- 部分'),
        ];
      case 'stateDiagram':
        return [
          ('添加状态', '  新状态'),
          ('添加转换', '  状态1 --> 状态2'),
          ('添加开始', '  [*] --> 初始状态'),
          ('添加结束', '  最终状态 --> [*]'),
        ];
      case 'erDiagram':
        return [
          ('添加实体', '  新实体 {\n    int id PK\n    string name\n  }'),
          ('添加一对多', '  实体A ||--o{ 实体B : 拥有'),
          ('添加多对多', '  实体A }o--o{ 实体B : 关联'),
          ('添加一对一', '  实体A ||--|| 实体B : 对应'),
        ];
      case 'gantt':
        final startDate = _ganttStartDate(code ?? '');
        return [
          ('添加阶段', '  section 新阶段'),
          ('添加任务', '  新任务 :$startDate, 7d'),
          ('添加依赖任务', '  后续任务 :after a1, 5d'),
          ('添加里程碑', '  里程碑 :milestone, $startDate, 0d'),
        ];
      case 'pie':
        return [('添加类别', '  "新类别" : 30'), ('添加标题', 'title 饼图标题')];
      case 'journey':
        return [
          ('添加阶段', '  section 新阶段'),
          ('添加任务', '    新任务: 3: 用户'),
          ('添加系统任务', '    系统处理: 5: 系统'),
          ('添加多人任务', '    协作任务: 4: 用户, 系统'),
        ];
      case 'gitGraph':
        final mergeTarget = _gitGraphMergeTarget(code ?? _gitGraphTemplate());
        return [
          ('添加提交', '  commit id: "新提交"'),
          ('创建分支', '  branch 新分支'),
          ('切换分支', '  checkout 新分支'),
          if (mergeTarget != null) ('合并分支', '  merge $mergeTarget'),
        ];
      case 'mindmap':
        return [
          ('添加分支', '    新分支'),
          ('添加子分支', '      子分支'),
          ('添加主题', '    新主题'),
        ];
      case 'timeline':
        return [('添加时间段', '  2024-Q1 : 事件1 : 事件2'), ('添加标题', 'title 时间线标题')];
      case 'block':
        return [
          ('添加块', '  NewBlock["新块"]'),
          ('添加列', '  columns 3'),
          ('添加连接', '  A --> B'),
          ('添加子块', '  block\n    A["块A"]\n  end'),
        ];
      case 'requirement':
        final relationshipSnippets = _requirementRelationshipSnippets(
          code ?? _requirementTemplate(),
        );
        return [
          ('添加需求', '  requirement 新需求 {\n    id: 1\n    text: 需求描述\n  }'),
          ('添加元素', '  element 新元素 {\n    type: UI\n  }'),
          ...relationshipSnippets,
        ];
      default:
        return [];
    }
  }
}
