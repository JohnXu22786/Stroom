import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart' show FlutterTextMeasurer;
import 'package:yaml/yaml.dart';

import 'package:stroom/l10n/app_localizations.dart';

import 'mermaid_extra.dart';
import 'mermaid_templates.dart';

class ChartFieldException extends FormatException {
  const ChartFieldException(this.field, {this.conflictingId});
  final String field;
  final String? conflictingId;
}

/// Only exact matches are editable. Unmatched text stays in the original file.
class ChartRule {
  const ChartRule(this.label, this.pattern, this.defaults, this.encode,
      {this.add = true});
  final String label;
  final String pattern;
  final Map<String, String> defaults;
  final String Function(List<String>) encode;
  final bool add;
}

extension MermaidWorkspaceLabels on AppLocalizations {
  String mermaidWorkspace(String key) => switch (key) {
        'xychart' => mermaidWorkspaceXychart,
        'architecture' => mermaidWorkspaceArchitecture,
        'c4' => mermaidWorkspaceC4,
        'kanban' => mermaidWorkspaceKanban,
        'radar' => mermaidWorkspaceRadar,
        'sankey' => mermaidWorkspaceSankey,
        'quadrant' => mermaidWorkspaceQuadrant,
        'treemap' => mermaidWorkspaceTreemap,
        'venn' => mermaidWorkspaceVenn,
        'packet' => mermaidWorkspacePacket,
        'ishikawa' => mermaidWorkspaceIshikawa,
        'cynefin' => mermaidWorkspaceCynefin,
        'eventModeling' => mermaidWorkspaceEventModeling,
        'railroad' => mermaidWorkspaceRailroad,
        'wardley' => mermaidWorkspaceWardley,
        'Newchart' => mermaidWorkspaceNewchart,
        'Pastecode' => mermaidWorkspacePastecode,
        'Searchcharts' => mermaidWorkspaceSearchcharts,
        'All' => mermaidWorkspaceAll,
        'Logic' => mermaidWorkspaceLogic,
        'Data' => mermaidWorkspaceData,
        'Software' => mermaidWorkspaceSoftware,
        'Planning' => mermaidWorkspacePlanning,
        'Analysis' => mermaidWorkspaceAnalysis,
        'Recent' => mermaidWorkspaceRecent,
        'Allcharts' => mermaidWorkspaceAllcharts,
        'Nomatches' => mermaidWorkspaceNomatches,
        'View' => mermaidWorkspaceView,
        'Visualeditor' => mermaidWorkspaceVisualeditor,
        'Automatic' => mermaidWorkspaceAutomatic,
        'Stacked' => mermaidWorkspaceStacked,
        'Sidebyside' => mermaidWorkspaceSidebyside,
        'Resizepanels' => mermaidWorkspaceResizepanels,
        'Codeonly' => mermaidWorkspaceCodeonly,
        'Lastvalidpreview' => mermaidWorkspaceLastvalidpreview,
        'Referencedvalue' => mermaidWorkspaceReferencedvalue,
        'RenametaskID' => mermaidWorkspaceRenametaskID,
        'Protecteditem' => mermaidWorkspaceProtecteditem,
        'Checksource' => mermaidWorkspaceChecksource,
        'Checkfields' => mermaidWorkspaceCheckfields,
        'Addstep' => mermaidWorkspaceAddstep,
        'Adddecision' => mermaidWorkspaceAdddecision,
        'Connect' => mermaidWorkspaceConnect,
        'Style' => mermaidWorkspaceStyle,
        'Node' => mermaidWorkspaceNode,
        'Editnode' => mermaidWorkspaceEditnode,
        'Nodename' => mermaidWorkspaceNodename,
        'Nodetype' => mermaidWorkspaceNodetype,
        'Step' => mermaidWorkspaceStep,
        'Decision' => mermaidWorkspaceDecision,
        'Start' => mermaidWorkspaceStart,
        'End' => mermaidWorkspaceEnd,
        'From' => mermaidWorkspaceFrom,
        'To' => mermaidWorkspaceTo,
        'Edge' => mermaidWorkspaceEdge,
        'Label' => mermaidWorkspaceLabel,
        'Direction' => mermaidWorkspaceDirection,
        'Toptobottom' => mermaidWorkspaceToptobottom,
        'Bottomtotop' => mermaidWorkspaceBottomtotop,
        'Lefttoright' => mermaidWorkspaceLefttoright,
        'Righttoleft' => mermaidWorkspaceRighttoleft,
        'Undo' => mermaidWorkspaceUndo,
        'Redo' => mermaidWorkspaceRedo,
        'Edititems' => mermaidWorkspaceEdititems,
        'Sort' => mermaidWorkspaceSort,
        'Hidevalues' => mermaidWorkspaceHidevalues,
        'Showvalues' => mermaidWorkspaceShowvalues,
        'Adddata' => mermaidWorkspaceAdddata,
        'Title' => mermaidWorkspaceTitle,
        'Name' => mermaidWorkspaceName,
        'Section' => mermaidWorkspaceSection,
        'Message' => mermaidWorkspaceMessage,
        'Reply' => mermaidWorkspaceReply,
        'Participant' => mermaidWorkspaceParticipant,
        'Class' => mermaidWorkspaceClass,
        'Inheritance' => mermaidWorkspaceInheritance,
        'Child' => mermaidWorkspaceChild,
        'Parent' => mermaidWorkspaceParent,
        'State' => mermaidWorkspaceState,
        'Onetomany' => mermaidWorkspaceOnetomany,
        'Relation' => mermaidWorkspaceRelation,
        'Entity' => mermaidWorkspaceEntity,
        'Task' => mermaidWorkspaceTask,
        'ID' => mermaidWorkspaceID,
        'Days' => mermaidWorkspaceDays,
        'Milestone' => mermaidWorkspaceMilestone,
        'Date' => mermaidWorkspaceDate,
        'Value' => mermaidWorkspaceValue,
        'Score' => mermaidWorkspaceScore,
        'Actor' => mermaidWorkspaceActor,
        'Commit' => mermaidWorkspaceCommit,
        'Branch' => mermaidWorkspaceBranch,
        'Period' => mermaidWorkspacePeriod,
        'Event' => mermaidWorkspaceEvent,
        'Block' => mermaidWorkspaceBlock,
        'Requirement' => mermaidWorkspaceRequirement,
        'Description' => mermaidWorkspaceDescription,
        'Dataseries' => mermaidWorkspaceDataseries,
        'Kind' => mermaidWorkspaceKind,
        'Seriesname' => mermaidWorkspaceSeriesname,
        'Values' => mermaidWorkspaceValues,
        'Service' => mermaidWorkspaceService,
        'ServiceID' => mermaidWorkspaceServiceID,
        'Icon' => mermaidWorkspaceIcon,
        'Group' => mermaidWorkspaceGroup,
        'Connection' => mermaidWorkspaceConnection,
        'Fromservice' => mermaidWorkspaceFromservice,
        'Fromside' => mermaidWorkspaceFromside,
        'Toside' => mermaidWorkspaceToside,
        'Toservice' => mermaidWorkspaceToservice,
        'Person' => mermaidWorkspacePerson,
        'Relationship' => mermaidWorkspaceRelationship,
        'FromID' => mermaidWorkspaceFromID,
        'ToID' => mermaidWorkspaceToID,
        'Taskcard' => mermaidWorkspaceTaskcard,
        'TaskID' => mermaidWorkspaceTaskID,
        'Capabilitycurve' => mermaidWorkspaceCapabilitycurve,
        'Curvename' => mermaidWorkspaceCurvename,
        'Axis' => mermaidWorkspaceAxis,
        'Flow' => mermaidWorkspaceFlow,
        'Source' => mermaidWorkspaceSource,
        'Target' => mermaidWorkspaceTarget,
        'Amount' => mermaidWorkspaceAmount,
        'Point' => mermaidWorkspacePoint,
        'Xposition' => mermaidWorkspaceXposition,
        'Yposition' => mermaidWorkspaceYposition,
        'Treemapitem' => mermaidWorkspaceTreemapitem,
        'Item' => mermaidWorkspaceItem,
        'Set' => mermaidWorkspaceSet,
        'SetID' => mermaidWorkspaceSetID,
        'Size' => mermaidWorkspaceSize,
        'Packetfield' => mermaidWorkspacePacketfield,
        'Startbit' => mermaidWorkspaceStartbit,
        'Endbit' => mermaidWorkspaceEndbit,
        'Cause' => mermaidWorkspaceCause,
        'Domainitem' => mermaidWorkspaceDomainitem,
        'Eventframe' => mermaidWorkspaceEventframe,
        'Frame' => mermaidWorkspaceFrame,
        'Type' => mermaidWorkspaceType,
        'Grammarrule' => mermaidWorkspaceGrammarrule,
        'Rulename' => mermaidWorkspaceRulename,
        'Expression' => mermaidWorkspaceExpression,
        'Component' => mermaidWorkspaceComponent,
        'Evolution' => mermaidWorkspaceEvolution,
        'Visibility' => mermaidWorkspaceVisibility,
        'Edit' => mermaidWorkspaceEdit,
        'Legend' => mermaidWorkspaceLegend,
        'Color' => mermaidWorkspaceColor,
        'Blue' => mermaidWorkspaceBlue,
        'Green' => mermaidWorkspaceGreen,
        'Orange' => mermaidWorkspaceOrange,
        'Purple' => mermaidWorkspacePurple,
        'Fit' => mermaidWorkspaceFit,
        'Addbranch' => mermaidWorkspaceAddbranch,
        'Optional' => mermaidWorkspaceOptional,
        'Owner' => mermaidWorkspaceOwner,
        'Attribute' => mermaidWorkspaceAttribute,
        'Method' => mermaidWorkspaceMethod,
        'Sibling' => mermaidWorkspaceSibling,
        'left' => mermaidWorkspaceLeft,
        'right' => mermaidWorkspaceRight,
        'top' => mermaidWorkspaceTop,
        'bottom' => mermaidWorkspaceBottom,
        'default' => mermaidWorkspaceDefault,
        'forest' => mermaidWorkspaceForest,
        'neutral' => mermaidWorkspaceNeutral,
        'dark' => mermaidWorkspaceDark,
        'Line' => mermaidWorkspaceLine,
        'Bar' => mermaidWorkspaceBar,
        'Command' => mermaidWorkspaceCommand,
        'Processor' => mermaidWorkspaceProcessor,
        'Readmodel' => mermaidWorkspaceReadmodel,
        _ => '?',
      };
}

String chartLabel(AppLocalizations strings, String name) {
  if (RegExp(r'^Event [0-9]+$').hasMatch(name))
    return '${chartLabel(strings, "Event")} ${name.substring(6)}';
  final label =
      strings.mermaidWorkspace(name.replaceAll(RegExp('[^A-Za-z0-9]'), ''));
  return label == '?' ? name : label;
}

Map<String, String> chartCatalog(AppLocalizations strings) {
  final names = {
    for (final t in MermaidTemplates.getAllTypes(strings)) t.id: t.label,
    for (final key in extraTemplates.keys) key: chartLabel(strings, key)
  };
  return {
    for (final key in [
      'flowchart',
      'mindmap',
      'pie',
      'gantt',
      'sequenceDiagram',
      'xychart',
      ...names.keys
    ])
      key: names[key]!
  };
}

String chartTemplate(String type, AppLocalizations strings) {
  final template = extraTemplates[type] ??
      MermaidTemplates.getTemplate(type, strings: strings);
  if (extraTemplates.containsKey(type)) {
    final title = chartLabel(strings, type);
    return template.replaceFirstMapped(
        RegExp(r'^([ \t]*title\s+)(.+)$', multiLine: true),
        (m) => '${m[1]}${m[2]!.startsWith('"') ? '"$title"' : title}');
  }
  if (type != 'sequenceDiagram') return template;
  // Legacy localized samples put display names before the message IDs.
  // Correct new diagrams without rewriting any existing file.
  return template.replaceAllMapped(RegExp(r'participant "([^"]+)" as (\S+)'),
      (m) => 'participant ${m[2]} as ${m[1]}');
}

// Skip frontmatter, comments and multiline directives before matching a header.
int _header(List<String> lines) {
  bool metadata = false, directive = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (directive || line.startsWith('%%{')) {
      if (line.contains('}%%') && !line.endsWith('}%%')) return -1;
      directive = !line.endsWith('}%%');
      continue;
    }
    if (line == '---') {
      metadata = !metadata;
      continue;
    }
    if (!metadata && line.isNotEmpty && !line.startsWith('%%')) return i;
  }
  return -1;
}

String? chartType(String code) {
  final stripped = code.contains('%%{')
      ? code.replaceAll(RegExp(r'%%\{[\s\S]*?\}%%'), '')
      : code;
  final lines = stripped.split('\n');
  final start = _header(lines);
  if (start < 0) return null;
  final name = RegExp(r'^[A-Za-z0-9]+\b').stringMatch(lines[start].trim());
  return switch (name) {
    'graph' || 'flowchart' => 'flowchart',
    'requirementDiagram' => 'requirement',
    'quadrantChart' => 'quadrant',
    'eventmodeling' => 'eventModeling',
    'C4Context' ||
    'C4Container' ||
    'C4Component' ||
    'C4Dynamic' ||
    'C4Deployment' =>
      'c4',
    _ => extraTemplates.containsKey(name) ||
            MermaidTemplates.getAllTypes().any((t) => t.id == name)
        ? name
        : null,
  };
}

String _append(String code, String line) {
  final eol = code.contains('\r\n') ? '\r\n' : '\n';
  return code + (code.endsWith('\n') ? '' : eol) + line.replaceAll('\n', eol);
}

String _unique(String s, String base) {
  var n = 1;
  while (s.contains('$base$n')) {
    n++;
  }
  return '$base$n';
}

typedef ChartEntry = ({int index, ChartRule rule, List<String> values});

typedef ScheduleItem = ({ChartEntry entry, DateTime start, DateTime end});

Iterable<String> _sceneIds(String source) =>
    const core.Mermaid(measurer: FlutterTextMeasurer())
        .render(source)
        .nodes
        .whereType<core.SceneGroup>()
        .map((n) => n.id)
        .whereType<String>();

// Some native parsers skip malformed statements or coerce numbers to zero.
// Check those forms before promoting a draft to the last valid preview.
bool previewStatementsComplete(String type, String source) {
  if (!const {
    'radar',
    'wardley',
    'architecture',
    'eventModeling',
    'treemap',
    'railroad',
    'requirement',
    'gantt',
    'gitGraph',
    'venn'
  }.contains(type)) return true;
  final lines = source.replaceAll(RegExp(r'%%\{[\s\S]*?\}%%'), '').split('\n');
  final header = _header(lines);
  if (header < 0) return true;
  final statements =
      lines.skip(header + 1).map((s) => s.split('%%').first.trim());
  if (type == 'gitGraph' || type == 'venn') {
    final commands = type == 'gitGraph'
        ? const {
            'commit',
            'branch',
            'checkout',
            'switch',
            'merge',
            'cherry-pick'
          }
        : const {'set', 'union', 'text', 'style', 'title'};
    var description = false;
    for (final line in statements) {
      if (description || RegExp(r'^accDescr\s*\{').hasMatch(line)) {
        description = !line.endsWith('}');
        continue;
      }
      if (line.isEmpty || RegExp(r'^acc(?:Title|Descr)\b').hasMatch(line))
        continue;
      final word = line.split(RegExp(r'\s')).first;
      if (!commands.contains(word)) return false;
      if (line == 'commit') continue;
      if (word == line ||
          word != 'title' && line.endsWith(':') ||
          '"'.allMatches(line).length.isOdd) return false;
      if (type == 'venn' && (word == 'set' || word == 'union')) {
        if (line.lastIndexOf('[') > line.lastIndexOf(']')) return false;
        final colon = line.lastIndexOf(':');
        if (colon > line.lastIndexOf(']') &&
            double.tryParse(line.substring(colon + 1).trim())?.isFinite != true)
          return false;
      }
    }
    return true;
  }
  if (type == 'railroad') {
    final syntax = statements
        .where((s) => !s.startsWith('title '))
        .map((s) => s.split('//').first)
        .join(' ')
        .replaceAll(RegExp(r'/\*.*?\*/|\(\*.*?\*\)'), ' ');
    return _balancedExpression(syntax);
  }
  if (type == 'requirement') {
    var open = false;
    for (final line in statements) {
      if (!open && RegExp(r'^\w+\s+.+?\s*\{$').hasMatch(line)) open = true;
      if (line == '}') open = false;
    }
    return !open;
  }
  if (type == 'gantt') {
    bool iso = true;
    for (final line in statements) {
      final format = RegExp(r'^dateFormat\s+(.+)$').firstMatch(line);
      if (format != null) iso = format[1] == 'YYYY-MM-DD';
      if (!iso ||
          ChartDocument._ganttDirective.hasMatch(line) ||
          !line.contains(':')) continue;
      final values = line
          .substring(line.indexOf(':') + 1)
          .split(',')
          .map((s) => s.trim())
          .skipWhile(ChartDocument._tags.contains)
          .toList();
      if (values.length > 1 &&
          !ChartDocument._isoDate.hasMatch(values.first) &&
          (values.length >= 3 ||
              !RegExp(r'^\d{4}-[0-9-]*$').hasMatch(values.first)) &&
          !ChartDocument._duration.hasMatch(values.first) &&
          !values.first.startsWith('after ') &&
          !values.first.startsWith('until ')) {
        values.removeAt(0);
      }
      for (final value in values) {
        if (ChartDocument._duration.hasMatch(value) ||
            RegExp(r'^(after|until)\s+\S').hasMatch(value)) continue;
        if (ChartDocument.ganttDate(value) == null) return false;
      }
    }
    return true;
  }
  if (type == 'eventModeling') {
    final body = lines.skip(header + 1).toList();
    final data = eventDataLines(body);
    if (data.contains(body.length - 1) && body.last.trim() != '}') return false;
    final start = RegExp(r'^(?:tf|timeframe|rf|resetframe)\b');
    final frame = RegExp(
        r'^(?:tf|timeframe|rf|resetframe)\s+\d{1,3}\s+(?:rmo|readmodel|ui|cmd|command|evt|event|pcr|processor)\s+[_a-zA-Z]\w*(?:\.[_a-zA-Z]\w*)?');
    for (var i = 0; i < body.length; i++) {
      if (data.contains(i)) continue;
      final text = body[i].split('%%').first.trim();
      if (!start.hasMatch(text)) continue;
      final record = frame.firstMatch(text);
      if (record == null) return false;
      final payload = text.substring(record.end).trimLeft();
      if ((payload.startsWith('"') || payload.startsWith("'")) &&
          payload.indexOf(payload[0], 1) < 0) return false;
    }
    return true;
  }
  if (type == 'treemap') {
    final item = RegExp(
        r'''^(?:"[^"]*"|'[^']*')\s*(?:[:,]\s*([0-9_.,]+))?\s*(?::::[a-zA-Z_][\w]*)?$''');
    for (final line in lines.skip(header + 1)) {
      final text = line.split('%%').first.trim();
      if (text.startsWith('"') || text.startsWith("'")) {
        final match = item.firstMatch(text);
        if (match == null) return false;
        final weight = match[1]?.replaceAll(RegExp('[,_]'), '');
        if (weight != null && double.tryParse(weight)?.isFinite != true)
          return false;
      }
    }
    return true;
  }
  if (type == 'wardley') {
    bool pipeline = false;
    final node =
        RegExp(r'^(anchor|component)\s+.+?\s*\[\s*[\d.]+\s*,\s*[\d.]+\s*\]');
    final member = RegExp(r'^component\s+.+?\s*\[\s*[\d.]+\s*\]');
    for (final raw in lines.skip(header)) {
      final line = raw
          .split('%%')
          .first
          .trim()
          .replaceFirst(RegExp(r'^wardley(?:-beta)?\s*'), '');
      if (line.startsWith('pipeline ') && line.endsWith('{')) pipeline = true;
      if (line == '}') pipeline = false;
      if (RegExp(r'^(?:anchor|component)\s').hasMatch(line) &&
          !node.hasMatch(line) &&
          !(pipeline && member.hasMatch(line))) return false;
    }
    return true;
  }
  if (type == 'radar') {
    final curve = RegExp(r'^curve\s+.+?\{(.*)\}$');
    final axes = radarAxes(lines.skip(header).join('\n')).length;
    if (axes < 3) return false;
    for (var i = header; i < lines.length; i++) {
      var line = lines[i].split('%%').first.trim();
      if (i == header)
        line = line.replaceFirst(RegExp(r'^radar(?:-beta)?\s*'), '');
      if (RegExp(r'^curve\b').hasMatch(line)) {
        final body = curve.firstMatch(line)?[1];
        if (body == null) return false;
        final parts = body.split(',').where((s) => s.trim().isNotEmpty);
        for (final part in parts) {
          if (part.contains(':') != parts.first.contains(':')) return false;
          final number =
              double.tryParse(part.substring(part.indexOf(':') + 1).trim());
          if (number == null || !number.isFinite) return false;
        }
        if (parts.isEmpty || !parts.first.contains(':') && parts.length != axes)
          return false;
      }
    }
    return true;
  }
  final edge = RegExp(
      r'^\w+(?:\{group\})?:[LRTB]\s*<?(?:--|-\[[^\]]*\]-)>?\s*[LRTB]:\w+(?:\{group\})?$');
  final declaration = RegExp(
      r'''^(?:(?:service|group)\s+\w+\s*(?:\([\w:-]+\))?|service\s+\w+\s*\(\(\s*(?:"[^"]*"|'[^']*'|[^)]*)\s*\)\))\s*(?:\[[^\]]*\])?\s*(?:in\s+\w+)?$''');
  final junction = RegExp(r'^junction\s+\w+(?:\s+in\s+\w+)?$');
  final alignment = RegExp(r'^align\s+(?:row|column)\s+\w+(?:\s+\w+)+$');
  for (final raw in lines.skip(header + 1)) {
    final line = raw.split('%%').first.trim();
    if (RegExp(r'^acc(?:Title|Descr)\s*[:{]').hasMatch(line)) continue;
    if (RegExp(r'^\w+(?:\{group\})?:').hasMatch(line)) {
      if (!edge.hasMatch(line)) return false;
      continue;
    }
    if (RegExp(r'^(?:service|group|junction|align)\b').hasMatch(line) &&
        !declaration.hasMatch(line) &&
        !junction.hasMatch(line) &&
        !alignment.hasMatch(line)) return false;
  }
  return true;
}

bool _balancedExpression(String text) {
  const pairs = {'(': ')', '[': ']', '{': '}'};
  final stack = <String>[];
  String? quote;
  bool assignment = false;
  bool hasToken = false;
  for (final ch in text.split('')) {
    if (quote == null && stack.isEmpty && ch == ';') {
      if (hasToken && !assignment) return false;
      hasToken = false;
      assignment = false;
      continue;
    }
    if (quote == null && stack.isEmpty && ch == '=') assignment = hasToken;
    if (ch.trim().isNotEmpty) hasToken = true;
    if (quote != null) {
      if (ch == quote) quote = null;
    } else if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (pairs.containsKey(ch)) {
      stack.add(pairs[ch]!);
    } else if (pairs.containsValue(ch) &&
        (stack.isEmpty || stack.removeLast() != ch)) {
      return false;
    }
  }
  return quote == null && stack.isEmpty && (!hasToken || assignment);
}

class ChartDocument {
  ChartDocument(this.code) {
    final first = _header(_lines);
    if (first < 0) return;
    final claimed = <int>{};
    final scopes = <int, String>{};
    // Never expose lines inside metadata blocks as editable records.
    String? end;
    for (var i = first + 1; i < _lines.length; i++) {
      final text = _lines[i].trim();
      if (end == 'end note') {
        claimed.add(i);
        if (text.split('%%').first.trim() == 'end note') end = null;
        continue;
      }
      if (type == 'stateDiagram' &&
          RegExp(r'^[Nn]ote\s+(left|right)\s+of\s+[^\s:]+$')
              .hasMatch(text.split('%%').first.trim())) {
        claimed.add(i);
        _noteHeaders.add(i);
        end = 'end note';
        continue;
      }
      // A directive may hide a statement on the same physical source line.
      // Such lines cannot safely map to an inspector row in any diagram.
      if (text.contains('%%{') && !text.startsWith('%%{') ||
          text.contains('}%%') && text.indexOf('}%%') != text.length - 3) {
        _ambiguous = true;
        return;
      }
      if (text.startsWith('%%{')) end = '}%%';
      if (RegExp(r'^accDescr\s*\{').hasMatch(text)) end = '}';
      if (end != null || RegExp(r'^acc(?:Title|Descr)\b').hasMatch(text)) {
        claimed.add(i);
        if (end != null && text.endsWith(end)) end = null;
      }
    }
    if (end != null) {
      _ambiguous = true;
      return;
    }
    if (type == 'eventModeling') {
      final data = eventDataLines(_lines);
      if (data.contains(_lines.length - 1) && _lines.last.trim() != '}') {
        _ambiguous = true;
        return;
      }
      claimed.addAll(data);
    }
    _metadata.addAll(claimed);
    if (type == 'classDiagram' || type == 'erDiagram') {
      final start = type == 'classDiagram'
          ? RegExp(r'^class\s+([^\s{}\[]+)(?:\["[^"]+"\])?\s*\{$')
          : RegExp(r'^("[^"]+"|[\w\u0080-\uffff-]+)\s*(?:\[[^\]]+\])?\s*\{$');
      String? current;
      for (int i = first + 1; i < _lines.length; i++) {
        if (_metadata.contains(i)) continue;
        final text = _lines[i].split('%%').first.trim();
        if (text == '}' && current != null) {
          if (blocks.containsKey(current)) {
            _ambiguous = true;
            return;
          }
          blocks[current] = i;
          current = null;
        }
        if (current != null && (text.contains('{') || text.contains('}'))) {
          _ambiguous = true;
          return;
        }
        if (current != null) scopes[i] = current;
        final owner = start.firstMatch(text)?[1];
        if (owner != null) current = owner.replaceAll('"', '');
      }
      if (current != null) {
        _ambiguous = true;
        return;
      }
    }
    if (type == 'gantt') {
      // Status-prefixed tasks also occupy IDs and participate in schedules,
      // even though the inspector only edits simple task declarations.
      int? previous;
      var autoId = 0;
      for (var i = first + 1; i < _lines.length; i++) {
        final text = _lines[i].split('%%').first.trim();
        final colon = text.indexOf(':');
        if (claimed.contains(i)) continue;
        if (_ganttDirective.hasMatch(text) || colon < 0) {
          final target =
              RegExp(r'^(?:click|link|call)\s+(\S+)').firstMatch(text)?[1];
          if (target != null) _dependencies.add(target);
          continue;
        }
        final fields = text
            .substring(colon + 1)
            .split(',')
            .map((v) => v.trim())
            .skipWhile(_tags.contains)
            .toList();
        final explicit = fields.length > 1 &&
            !_duration.hasMatch(fields.first) &&
            !_isoDate.hasMatch(fields.first) &&
            !fields.first.startsWith('after ') &&
            !fields.first.startsWith('until ');
        if (!explicit) _automaticTasks.add(i);
        final id = explicit ? fields.removeAt(0) : 'task${autoId++}';
        for (final field in fields) {
          if (field.startsWith('after ') || field.startsWith('until ')) {
            _dependencies.addAll(field.split(RegExp(r'\s+')).skip(1));
          }
        }
        var start = fields
            .where((p) => p.startsWith('after ') || _isoDate.hasMatch(p))
            .firstOrNull;
        if (start == null && previous != null) {
          _implicitPredecessors.add(previous);
          start = 'after ${_tasks[previous]!.id}';
        }
        _tasks[i] = (id: id, start: start ?? '');
        previous = i;
      }
    }
    if (type == 'pie') {
      final title = _inlinePieTitle.firstMatch(_lines[first].trim());
      if (title != null) {
        final prefix = title[1]!;
        final rule = ChartRule('Title', RegExp.escape(prefix) + r'(.+)',
            {'Title': title[2]!}, (v) => '$prefix${v[0]}',
            add: false);
        entries.add((index: first, rule: rule, values: [title[2]!]));
      }
      final slice = RegExp(r'^"([^"]*)"\s*:\s*[\d.]+$');
      for (var i = first + 1; i < _lines.length; i++) {
        if (claimed.contains(i)) continue;
        final name = slice.firstMatch(_lines[i].split('%%').first.trim())?[1];
        if (name != null) {
          _slices[i] = name;
          _sliceColors.putIfAbsent(name, () => _sliceColors.length);
        }
      }
    }
    if (type == 'ishikawa') {
      for (var i = first + 1; i < _lines.length; i++) {
        if (_metadata.contains(i) || _treeMetadata(_lines[i])) continue;
        if (_root == null) {
          _root = i;
          claimed.add(i);
        } else {
          _firstCause = i;
          _causeIndent = _lines[i]
              .substring(0, _lines[i].length - _lines[i].trimLeft().length);
          break;
        }
      }
    }
    if (type == 'kanban') {
      String? column;
      for (int i = first + 1; i < _lines.length; i++) {
        final raw = _lines[i], text = raw.trim();
        if (text.isEmpty || text.startsWith('%%') || claimed.contains(i))
          continue;
        final indent = raw.length - raw.trimLeft().length;
        if (column == null || indent <= columnIndent) {
          if (column != null) columns[column] = i;
          if (column == null) columnIndent = indent;
          column = text;
          // Column names are display text. Keep repeated headings distinct.
          var occurrence = 1;
          while (columns.containsKey(column)) {
            column = '$text (${++occurrence})';
          }
          claimed.add(i);
        }
      }
      if (column != null) columns[column] = _lines.length;
    }
    if (type == 'mindmap') {
      int? node;
      for (var i = first + 1; i < _lines.length; i++) {
        final line = _lines[i].trim();
        if (_metadata.contains(i) || line.isEmpty || line.startsWith('%%'))
          continue;
        if (line.startsWith('::')) {
          if (node != null) claimed.add(node);
          claimed.add(i);
        } else if (RegExp(r'^classDef\s').hasMatch(line)) {
          claimed.add(i);
        } else {
          _root ??= i;
          node = i;
        }
      }
    }
    if (type == 'cynefin') {
      for (var i = first + 1; i < _lines.length; i++) {
        if (_metadata.contains(i)) continue;
        if (_domain.hasMatch(_lines[i].split('%%').first.trim())) {
          _hasDomain = true;
          break;
        }
        claimed.add(i);
      }
    }
    if (type == 'mindmap' && _root != null) {
      final root = _lines[_root!].trim();
      final match =
          RegExp(r'^([\w\u0080-\uffff-]+)\(\(([^()]+)\)\)$').firstMatch(root);
      if (match != null) {
        final id = match[1]!;
        final rule = ChartRule('Title', RegExp.escape(id) + r'\(\(([^()]+)\)\)',
            {'Name': match[2]!}, (v) => '$id((${v[0]}))',
            add: false);
        entries.add((index: _root!, rule: rule, values: [match[2]!]));
        claimed.add(_root!);
      }
    }
    final titleInMetadata = (type == 'packet' || type == 'treemap') &&
        _lines
            .take(first)
            .any((line) => RegExp(r'^\s*title\s*:').hasMatch(line));
    if (!titleInMetadata &&
        extraTemplates[type]?.contains('\n  title ') == true) {
      for (int i = first + 1; i < _lines.length; i++) {
        final line = _lines[i].trim();
        if (_metadata.contains(i) || line.contains('%%')) continue;
        final match =
            RegExp(r'^title\s+(?:"([^"]+)"|([^"]+))$').firstMatch(line);
        if (match == null) continue;
        final quote = match[1] == null ? '' : '"';
        final label = match[1] ?? match[2]!;
        final rule = ChartRule('Title', 'title $quote([^"]+)$quote',
            {'Title': label}, (v) => 'title $quote${v[0]}$quote',
            add: false);
        entries.add((index: i, rule: rule, values: [label]));
        claimed.add(i);
      }
    }
    for (final r in rules) {
      final match = RegExp('^(?:${r.pattern})' r'$');
      for (int i = first + 1; i < _lines.length; i++) {
        final text = _lines[i].trim();
        if (text.isEmpty || text.contains('%%')) continue;
        if (r.label == 'Block' && _blockEdge.hasMatch(text)) continue;
        if (r.label == 'Milestone' && !_automaticTasks.contains(i)) continue;
        if (type == 'cynefin' && _reservedDomain.hasMatch(text)) continue;

        if (type == 'gantt' &&
            (r.label == 'Task' || r.label == 'Milestone') &&
            _ganttDirective.hasMatch(text)) continue;
        if ((type == 'timeline' || type == 'journey') &&
            (r.label == 'Task' || r.label == 'Event') &&
            _periodDirective.hasMatch(text)) continue;
        if (r.label == 'Event' && text.contains(':')) {
          final parts = text.split(':').map((s) => s.trim()).toList();
          if (parts.every((v) => v.isNotEmpty) && claimed.add(i)) {
            entries.add((
              index: i,
              rule: _timelineRow(parts.length - 1),
              values: parts
            ));
          }
          continue;
        }
        final m = match.firstMatch(r.defaults.containsKey('Owner')
            ? '${scopes[i] ?? ""}:$text'
            : text);
        if (m != null && m.groupCount == r.defaults.length && claimed.add(i)) {
          entries.add((
            index: i,
            rule: r,
            values: [for (var j = 1; j <= m.groupCount; j++) m[j] ?? '']
          ));
        }
      }
    }
    entries.sort((a, b) => a.index.compareTo(b.index));
    // Treemaps use the first body title. Other renderers use the last.
    final titles = entries.where((e) => e.rule.label == 'Title').toList();
    if (titles.length > 1) {
      final active = type == 'treemap' ? titles.first : titles.last;
      entries.removeWhere(
          (e) => e.rule.label == 'Title' && e.index != active.index);
    }
  }
  // Editing is all-or-nothing. Every source line must be a complete editable
  // record, a protected structural line or metadata. Unknown statements remain
  // viewable and can always be changed in the code editor.
  late final bool supportsVisual = _supportsVisual();

  static final _inlinePieTitle =
      RegExp(r'^(pie(?:\s+showData)?\s+title\s+)(.+)$', multiLine: true);

  bool _supportsVisual() {
    if (!previewStatementsComplete(type, code) ||
        rules.isEmpty ||
        _slices.values.toSet().length != _slices.length) return false;
    final header = _header(_lines);
    final declaration = _lines[header].trim();
    if (!RegExp(r'^(?:[a-zA-Z0-9]+(?:-beta|-v2)?|pie\s+showData)$')
            .hasMatch(declaration) &&
        !(type == 'pie' &&
            _inlinePieTitle.hasMatch(declaration) &&
            !declaration.contains('%%'))) return false;
    final records = {for (final e in entries) e.index: e};
    final structural = _structure[type];
    for (var i = header + 1; i < _lines.length; i++) {
      final line = _lines[i].trim();
      if (RegExp(r'^acc(?:Title|Descr)\b').hasMatch(line)) return false;
      if (line.isEmpty || line.startsWith('%%') || _metadata.contains(i))
        continue;
      if (line.contains('%%') ||
          type != 'railroad' && line.contains(';') ||
          '"'.allMatches(line).length.isOdd) return false;
      final entry = records[i];
      if (entry != null) {
        if (type == 'block' &&
            entry.rule.label == 'Connect' &&
            (!blockIds.containsAll(entry.values) ||
                !blockSources.contains(entry.values.first))) return false;
        final index = _identity(entry.rule);
        if (index != null && entry.values[index].contains('"')) return false;
        continue;
      }
      if (i == _root || type == 'cynefin' && _domain.hasMatch(line)) continue;
      if (type == 'kanban' &&
          _lines[i].length - _lines[i].trimLeft().length <= columnIndent)
        continue;
      if (structural?.hasMatch(line) == true) continue;
      return false;
    }
    return true;
  }

  // Noneditable companion statements used by the templates. Keep these
  // verbatim rather than serializing a partial model back to the user's file.
  static final _structure = <String, RegExp>{
    'sequenceDiagram': RegExp(r'^participant\s+(?:\S+|"[^"]+")\s+as\s+.+$'),
    'classDiagram': RegExp(
        r'^(?:class\s+[\w\u0080-\uffff-]+\["[^"]+"\](?:\s*\{)?|\}|\+\w+\([^()]*\) \w+|\S+ o-- \S+)$'),
    'erDiagram': RegExp(
        r'^(?:[\w\u0080-\uffff-]+\s*\{|\}|\w+ \w+ (?:PK|FK|UK)|\S+\s+\|\|--\|\{\s+\S+\s*:\s*.+)$'),
    'gantt': RegExp(r'^(?:dateFormat\s+YYYY-MM-DD|axisFormat\s+.+)$'),
    'pie': RegExp(r'^showData$'),
    'gitGraph':
        RegExp(r'^(?:(?:checkout|switch|merge)\s+[\w\u0080-\uffff-]+|commit)$'),
    'block': RegExp(r'^(?:columns \d+|(?:\w+\["[^"]+"\]\s*)+)$'),
    'requirement': RegExp(
        r'^(?:(?:element|requirement)\s+[^{}]+\{|\}|(?:id|risk|verifyMethod|type)\s*:\s*.+|[^{}]+ - (?:satisfies|verifies) -> [^{}]+)$'),
    'xychart': RegExp(r'^(?:title|[xy]-axis)\s+.+$'),
    'architecture': RegExp(r'^group \w+\([\w:-]+\)\[[^\]]+\]$'),
    'c4': RegExp(r'^(?:title .+|System\(\w+, "[^"]+", "[^"]+"\))$'),
    'radar': RegExp(r'^title\s+.+$'),
    'quadrant': RegExp(r'^(?:title|[xy]-axis|quadrant-[1-4])\s+.+$'),
    'treemap': RegExp(r'^title\s+.+$'),
    'venn': RegExp(r'^(?:title .+|union [\w,]+\["[^"]+"\]:[\d.]+)$'),
    'packet': RegExp(r'^(?:title .+|\+?\d+: "[^"]+")$'),
    'cynefin': RegExp(r'^title\s+.+$'),
    'railroad': RegExp(r'^title\s+.+$'),
    'wardley': RegExp(r'^(?:title .+|anchor .+ \[[\d.]+, [\d.]+\]|.+ -> .+)$'),
  };

  bool _ambiguous = false;
  bool _hasDomain = false;
  // Core dispatches a block line to the edge parser before reading labels.
  static final _blockEdge = RegExp(r'-->|---|<--|==|-\.|\.-|--[ox]|[ox]--');
  static final _domain =
      RegExp(r'^(clear|complicated|complex|chaotic|confusion|disorder)$');
  static final _reservedDomain = RegExp(
      r'^(?:title\b|accTitle\b|accDescr\b|clear$|complicated$|complex$|chaotic$|confusion$|disorder$)|->');
  static final _mindmapSyntax =
      RegExp(r'[\[\](){}]|^::|^classDef\b|^acc(?:Title|Descr)\b');
  final _slices = <int, String>{};
  final _sliceColors = <String, int>{};
  int sliceIndex(String label) => _sliceColors[label] ?? 0;

  static final _ganttDirective = RegExp(
      r'^(?:gantt|title|section|dateFormat|axisFormat|excludes|includes|todayMarker|inclusiveEndDates|topAxis|weekday|tickInterval|displayMode|compact|click|link|call|accTitle|accDescr)\b');
  static final _periodDirective =
      RegExp(r'^(?:title|section|accTitle|accDescr)\b');
  static final _duration = RegExp(r'^\d+(?:\.\d+)?(?:ms|s|m|h|d|w)$');
  static final _isoDate = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');

  static DateTime? ganttDate(String value) {
    final match = _isoDate.firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match[1]!),
        month = int.parse(match[2]!),
        day = int.parse(match[3]!);
    final parsed = DateTime.utc(year, month, day);
    return year == parsed.year && month == parsed.month && day == parsed.day
        ? parsed
        : null;
  }

  static final _taskId = RegExp(r'^[a-zA-Z_][\w-]*$');
  final String code;
  late final _lines = code.split('\n');
  late final String type = chartType(code) ?? '';
  bool get _canEdit => switch (type) {
        'cynefin' => _hasDomain,
        'mindmap' || 'ishikawa' => _root != null,
        'kanban' => columns.isNotEmpty,
        _ => true,
      };
  late final List<ChartRule> rules =
      _ambiguous || _header(_lines) < 0 || !_canEdit
          ? const []
          : _rules(
              type,
              [
                for (var i = _header(_lines); i < _lines.length; i++)
                  if (!_metadata.contains(i)) _lines[i].split('%%').first
              ].join('\n'),
              blocks.keys.firstOrNull,
              blockIds);
  final List<ChartEntry> entries = [];
  // The native participant ID precedes "as". Only IDs supported by
  // the message encoder can be endpoint choices.
  late final Map<String, String> participants = _participants();

  Map<String, String> _participants() {
    if (type != 'sequenceDiagram') return {};
    final result = <String, String>{};
    final pattern =
        RegExp(r'^participant\s+([\w\u0080-\uffff]+)(?:\s+as\s+(.+))?$');
    for (int i = _header(_lines) + 1; i < _lines.length; i++) {
      if (_metadata.contains(i)) continue;
      final match = pattern.firstMatch(_lines[i].trim());
      if (match != null) result[match[1]!] = match[2] ?? match[1]!;
    }
    for (final entry in entries) {
      if (entry.rule.label == 'Participant') continue;
      for (final id in entry.values.take(2)) {
        result.putIfAbsent(id, () => id);
      }
    }
    if (result.values.toSet().length != result.length) {
      result.updateAll((id, name) => '$name ($id)');
    }
    return result;
  }

  final blocks = <String, int>{};
  final columns = <String, int>{};
  static const _tags = {'done', 'active', 'crit', 'vert', 'milestone'};
  final _metadata = <int>{};
  final _noteHeaders = <int>{};
  final _automaticTasks = <int>{};
  final _implicitPredecessors = <int>{};
  final _tasks = <int, ({String id, String start})>{};

  late final Set<String> blockIds = type == 'block' ? _blockIds() : {};
  late final blockSources = blockIds.difference(_blockDirectives);
  Set<String> _blockIds() {
    try {
      return _sceneIds(code)
          .where(RegExp(r'^[\w\u0080-\uffff-]+$').hasMatch)
          .toSet();
    } catch (_) {
      return {};
    }
  }

  // Use a calendar projection only when every date can be represented exactly.
  // Advanced schedules keep the native renderer and its scheduling semantics.
  late final List<ScheduleItem> schedule = _schedule();
  List<ScheduleItem> _schedule() {
    if (type != 'gantt' ||
        RegExp(r'^\s*(?:excludes|includes|inclusiveEndDates)\b',
                multiLine: true)
            .hasMatch(code)) return [];
    final items = <ScheduleItem>[];
    final ends = <String, DateTime>{};
    for (final e in entries) {
      final milestone = e.rule.label == 'Milestone';
      if (!milestone && e.rule.label != 'Task') continue;
      final start = e.values[e.rule.defaults.containsKey('ID') ? 2 : 1];
      final days = milestone ? 0 : int.tryParse(e.values.last);
      if (days == null || days > 365000) return [];
      DateTime? date;
      if (start.startsWith('after ')) {
        for (final id in start.substring(6).split(RegExp(r'\s+'))) {
          final end = ends[id];
          if (end == null) return [];
          if (date == null || end.isAfter(date)) date = end;
        }
      } else {
        date = ganttDate(start);
      }
      if (date == null) return [];
      final end = date.add(Duration(days: days));
      final task = _tasks[e.index];
      if (task == null || ends.containsKey(task.id)) return [];
      ends[task.id] = end;
      items.add((entry: e, start: date, end: end));
    }
    return items.length == _tasks.length ? items : [];
  }

  bool get canSortPie {
    final all = RegExp(r'^[ \t]*"([^"]+)"\s*:', multiLine: true)
        .allMatches(code)
        .map((m) => m[1]!);
    return all.length > 1 &&
        all.toSet().length == all.length &&
        entries.where((e) => e.rule.label == 'Add data').length == all.length;
  }

  int columnIndent = 0;
  int? _root, _firstCause;
  String _causeIndent = '  ';

  static final _pieValues = RegExp(r'^(\s*pie)\s+showData\b');
  Iterable<int> _standaloneValues(int header) sync* {
    for (int i = _lines.length - 1; i > header; i--) {
      if (!_metadata.contains(i) &&
          _lines[i].split('%%').first.trim() == 'showData') yield i;
    }
  }

  bool get pieDataShown {
    final header = _header(_lines);
    return header >= 0 &&
        (_pieValues.hasMatch(_lines[header]) ||
            _standaloneValues(header).isNotEmpty);
  }

  String togglePieData() {
    final lines = [..._lines];
    final header = _header(lines);
    for (final i in _standaloneValues(header)) {
      if (lines[i].contains('%%')) {
        lines[i] = lines[i].replaceFirst(RegExp(r'showData[ \t]*'), '');
      } else {
        lines.removeAt(i);
      }
    }
    lines[header] = pieDataShown
        ? lines[header].replaceFirstMapped(_pieValues, (m) => m[1]!)
        : lines[header].replaceFirst('pie', 'pie showData');
    return lines.join('\n');
  }

  bool _wouldCycle(String id, Set<String> waiting) {
    final visited = <String>{};
    final starts = {for (final t in _tasks.values) t.id: t.start};
    while (waiting.isNotEmpty) {
      final current = waiting.first;
      waiting.remove(current);
      if (current == id) return true;
      if (!visited.add(current)) continue;
      final start = starts[current];
      if (start != null && start.startsWith('after ')) {
        waiting.addAll(start.substring(6).split(RegExp(r'\s+')));
      }
    }
    return false;
  }

  bool _treeMetadata(String line) {
    final text = line.trimLeft();
    return text.isEmpty ||
        text.startsWith('%%') ||
        type == 'mindmap' &&
            RegExp(r'^(?:classDef\s|::|acc(?:Title|Descr)\b)').hasMatch(text);
  }

  String relative(ChartEntry e, String label, {required bool child}) {
    if (label.trim().isEmpty || label.contains(RegExp(r'[\r\n]|%%')))
      throw const FormatException();
    if (type == 'mindmap' && _mindmapSyntax.hasMatch(label.trim()))
      throw const FormatException();
    return _insertRelative(e.index, label, child);
  }

  // The first Ishikawa cause defines level one for all shallower lines.
  String _treeIndent(String line) {
    final raw = line.substring(0, line.length - line.trimLeft().length);
    return type == 'ishikawa' && raw.length < _causeIndent.length
        ? _causeIndent
        : raw;
  }

  String _insertRelative(int index, String label, bool child) {
    if (type == 'mindmap' && index == _root && !child)
      throw const FormatException();
    final parent = _lines[index];
    final base = _treeIndent(parent);
    var end = index + 1;
    String? childIndent;
    while (end < _lines.length) {
      final line = _lines[end];
      if (!_metadata.contains(end) && !_treeMetadata(line)) {
        final indent = _treeIndent(line);
        if (indent.length <= base.length) break;
        // A deeper prefix after a shallower sibling would create a grandchild.
        if (childIndent == null || indent.length < childIndent.length) {
          childIndent = indent;
        }
      }
      end++;
    }
    final prefix = child ? (childIndent ?? '$base  ') : base;
    return ([..._lines]..insert(end, '$prefix$label')).join('\n');
  }

  String currentPieOption(String name, List<String> options) {
    final value = _configValue(name);
    return value != null && options.contains(value) ? value : '';
  }

  String? _configValue(String name) {
    // The native renderer applies init directives after YAML frontmatter.
    final metadata = _lines.take(_header(_lines)).join('\n');
    String? option(Object? config) {
      if (config is! Map) return null;
      final scope = name == 'theme' ? config : config[type];
      if (scope is! Map) return null;
      final val = scope[name];
      return val is String ? val : null;
    }

    final init = RegExp(r'%%\{\s*init(?:ialize)?\s*:([\s\S]*?)\}%%');
    final yaml = RegExp(r'^\s*---\s*\n([\s\S]*?)\n\s*---', multiLine: true)
        .firstMatch(metadata)?[1];
    String? value;
    if (yaml != null && name == 'theme') {
      // Core accepts only unquoted theme names in YAML.
      value = RegExp(r'^\s*theme:\s*(\w+)\s*$', multiLine: true)
          .firstMatch(yaml)?[1];
    } else if (yaml != null) {
      try {
        final front = loadYaml(yaml);
        // Core only reads the indented config and diagram mappings.
        final config = front is Map ? front['config'] : null;
        if (config is YamlMap && config.style == CollectionStyle.BLOCK) {
          final diagram = config[type];
          if (diagram is YamlMap && diagram.style == CollectionStyle.BLOCK) {
            value = option(config);
          }
        }
      } on YamlException {
        // Preserve unfamiliar frontmatter for code editing.
      }
    }
    for (final m in init.allMatches(code)) {
      final json = m[1]!.replaceAll("'", '"').replaceAllMapped(
          RegExp(r'([{,]\s*)([A-Za-z_][\w-]*)\s*:'),
          (k) => '${k[1]}"${k[2]}":');
      try {
        value = option(jsonDecode(json)) ?? value;
      } on FormatException {
        // The renderer ignores malformed directives.
      }
    }
    return value;
  }

  String pieOption(String name, String value) {
    if (value.isEmpty || _configValue(name) == value) return code;
    final lines = [..._lines];
    final prefix = name == 'theme'
        ? '%%{init: {"theme":'
        : '%%{init: {"pie":{"legendPosition":';
    final payload = name == 'theme'
        ? {'theme': value}
        : {
            'pie': {'legendPosition': value}
          };
    final directive = '%%{init: ${jsonEncode(payload)}}%%';
    final previous = lines.lastIndexWhere((line) =>
        line.startsWith(prefix) &&
        RegExp(r'^"[a-z]+"\}{2,3}%%$')
            .hasMatch(line.substring(prefix.length).trim()));
    // Source-order overrides can occur anywhere in a Mermaid file.
    if (previous >= 0) lines.removeAt(previous);
    final last = lines.lastIndexWhere((s) => s.contains('}%%'));
    lines.insert(last < _header(lines) ? _header(lines) : last + 1, directive);
    return lines.join('\n');
  }

  final _dependencies = <String>{};

  // A declaration can be referenced by syntax beyond the editable subset.
  // Keep its identifier stable unless no other statement uses the token.
  int? _identity(ChartRule rule) => switch (rule.label) {
        'State' => 1,
        'Event frame' ||
        'Commit' ||
        'Participant' ||
        'Class' ||
        'Entity' ||
        'Service' ||
        'Person' ||
        'Set' ||
        'Block' ||
        'Component' ||
        'Task card' ||
        'Grammar rule' ||
        'Branch' when type != 'mindmap' =>
          0,
        _ => null
      };

  bool _referenced(ChartEntry e) {
    final index = _identity(e.rule);
    if (index == null) return false;
    if (e.rule.label == 'Grammar rule' && supportsVisual) {
      // An expression may refer to its own rule. Quoted terminals and rule
      // declarations are not references, even when their spelling matches.
      final terminal = RegExp(r'''(?:"[^"]*"|'[^']*')''');
      final separator = RegExp(r'[\s()\[\]{}|,*+?]+');
      return entries.where((item) => item.rule.label == 'Grammar rule').any(
          (item) => item.values.last
              .replaceAll(terminal, ' ')
              .split(separator)
              .contains(e.values.first));
    }
    if (e.rule.label == 'Event frame') {
      final frame = int.parse(e.values.first);
      return RegExp(r'->>\s*(\d{1,3})')
          .allMatches(code)
          .any((m) => int.parse(m[1]!) == frame);
    }
    return _usedToken(e.values[index], except: e.index, rule: e.rule);
  }

  // Index statement fields rather than searching rendered labels, icons and
  // other display text for names. Unrecognized syntax stays conservative.
  late final _recordIds = {
    for (final entry in entries) entry.index: _identifiers(entry)
  };

  Iterable<String>? _identifiers(ChartEntry entry) {
    final fields = entry.values;
    final id = _identity(entry.rule);
    return switch (entry.rule.label) {
      'Message' ||
      'Reply' ||
      'Relationship' ||
      'Connect' ||
      'Inheritance' ||
      'One to many' =>
        fields.take(2).map((name) => name.replaceAll('"', '')),
      'Connection' || 'Service' => [fields.first, fields.last],
      'Attribute' => [fields[1]],
      'Method' => [fields.last],
      'Title' => const [],
      _ => id == null ? null : [fields[id].trim()],
    };
  }

  Iterable<String>? _structuralIds(String line) {
    switch (type) {
      case 'architecture':
        return architectureIds(line, groups: true);
      case 'c4':
        return [
          if (RegExp(r'^System\((\w+),').firstMatch(line) case final m?) m[1]!
        ];
      case 'sequenceDiagram':
        return [
          if (RegExp(r'^participant\s+(.+?)\s+as\s+').firstMatch(line)
              case final m?)
            m[1]!
        ];
      case 'venn':
        return line.startsWith('union ')
            ? line.split('[').first.substring(6).split(',')
            : [];
      case 'wardley':
        // Compound connectors and quoted names require the conservative check.
        if (line.contains(RegExp(r"""['"+<]|\.-\."""))) return null;
        if (line.startsWith('anchor ') &&
            line.contains('[') &&
            !line.contains('>')) {
          return [line.substring(7, line.lastIndexOf('[')).trim()];
        }
        final ends = line.split(' -> ');
        if (ends.length == 2 && !ends.any((name) => name.contains('>'))) {
          return ends.map((name) => name.trim());
        }
        return null;
      case 'block':
        return RegExp(r'(\w+)\["[^"]+"\]').allMatches(line).map((m) => m[1]!);
      default:
        return null;
    }
  }

  bool _usedToken(String value, {int? except, ChartRule? rule}) {
    if (type == 'gitGraph' && supportsVisual) {
      // Commit IDs are opaque strings. Exact and implicit duplicates are
      // checked against the rendered IDs in _checkedSource. Only branch
      // operations can reference another record in the visual subset.
      if (rule?.label == 'Commit') return false;
      final reference = RegExp(r'^(?:checkout|switch|merge)\s+(\S+)$');
      return _lines
          .any((line) => reference.firstMatch(line.trim())?[1] == value);
    }
    final token = RegExp(r'(?:^|[^\w\u0080-\uffff])' +
        RegExp.escape(value) +
        r'(?=$|[^\w\u0080-\uffff])');
    final header = _header(_lines);
    if (header < 0) return true;
    for (var i = header; i < _lines.length; i++) {
      if (i == except || _metadata.contains(i) && !_noteHeaders.contains(i))
        continue;
      final line = _lines[i].trim();
      if (line.isEmpty || line.startsWith('%%')) continue;
      if (supportsVisual) {
        if (i == header) continue;
        final ids = _recordIds[i] ?? _structuralIds(line);
        if (ids != null) {
          if (ids.contains(value)) return true;
          continue;
        }
      }
      if (token.hasMatch(line)) return true;
    }
    return false;
  }

  bool canAddSibling(ChartEntry entry) => entry.index != _root;

  bool _blockHeader(ChartEntry entry) =>
      (entry.rule.label == 'Class' || entry.rule.label == 'Entity') &&
      _lines[entry.index].trimRight().endsWith('{');

  late final String? _highlight =
      type == 'pie' ? _configValue('highlightSlice') : null;

  String? readOnlyField(ChartEntry entry) {
    if (entry.rule.label == 'Add data' && entry.values.first == _highlight)
      return 'Name';
    if (type == 'gantt' &&
        entry.rule.defaults.containsKey('ID') &&
        _dependencies.contains(entry.values[1])) return 'ID';
    final index = _identity(entry.rule);
    return index != null && _referenced(entry)
        ? entry.rule.defaults.keys.elementAt(index)
        : null;
  }

  bool canDelete(ChartEntry entry) {
    if (entry.rule.label == 'Add data' && entry.values.first == _highlight)
      return false;
    if (_blockHeader(entry) &&
        (blocks[entry.values.first] != entry.index + 1 ||
            _lines[entry.index + 1].trim() != '}')) return false;
    if (entry.index == _header(_lines)) return false;
    if (type == 'venn') {
      for (final line in _lines.skip(entry.index + 1)) {
        if (RegExp(r'^\s*(set|union)\s').hasMatch(line)) break;
        if (RegExp(r'^\s+text\s').hasMatch(line)) return false;
      }
    }
    if (type == 'packet') {
      final fields = [
        for (var i = 0; i < _lines.length; i++)
          if (!_metadata.contains(i) && packetFieldPattern.hasMatch(_lines[i]))
            i,
      ];
      return fields.length > 1 && fields.last == entry.index;
    }
    if (type == 'gitGraph' && entry.rule.label == 'Branch') {
      for (final line in _lines.skip(entry.index + 1)) {
        final next = line.trim();
        if (next.isEmpty || next.startsWith('%%')) continue;
        if (RegExp(r'^(?:checkout|switch)\s').hasMatch(next)) break;
        return false;
      }
    }

    if (_automaticTasks.contains(entry.index)) {
      // Deletion renumbers the following implicit IDs, leaving earlier ones intact.
      final explicit = {
        for (final task in _tasks.entries)
          if (!_automaticTasks.contains(task.key)) task.value.id
      };
      var number = 0;
      for (final i in _automaticTasks) {
        if (i >= entry.index && _dependencies.contains(_tasks[i]!.id))
          return false;
        if (i == entry.index) continue;
        if (i > entry.index && explicit.contains('task$number')) return false;
        number++;
      }
    }
    if (entry.index == _root) return false;
    if (type == 'timeline' && entry.rule.label == 'Event' ||
        entry.rule.label == 'Section') {
      for (var i = entry.index + 1; i < _lines.length; i++) {
        if (_metadata.contains(i)) continue;
        final next = _lines[i].trim();
        if (next.isEmpty || next.startsWith('%%')) continue;
        if (RegExp(r'^title\s').hasMatch(next)) continue;
        if (next.startsWith(':') ||
            entry.rule.label == 'Section' && !next.startsWith('section '))
          return false;
        break;
      }
    }
    if (_implicitPredecessors.contains(entry.index) ||
        _referenced(entry) ||
        entry.rule.label == 'Axis' && !entry.rule.add) return false;
    if (type == 'mindmap' || type == 'ishikawa') {
      final line = _lines[entry.index];
      final depth = _treeIndent(line).length;
      for (var i = entry.index + 1; i < _lines.length; i++) {
        final other = _lines[i];
        if (_metadata.contains(i) || _treeMetadata(other)) continue;
        // Removing the first cause changes the renderer's base indentation.
        if (entry.index == _firstCause &&
            other.length - other.trimLeft().length != depth) return false;
        if (_treeIndent(other).length > depth) return false;
        break;
      }
    }
    if (type == 'gantt' &&
        entry.rule.defaults.containsKey('ID') &&
        _dependencies.contains(entry.values[1])) {
      return false;
    }
    return true;
  }

  String delete(ChartEntry entry) {
    if (!canDelete(entry)) throw const FormatException();
    final count = _blockHeader(entry) ? 2 : 1;
    return _checkedSource(([..._lines]
          ..removeRange(entry.index, entry.index + count))
        .join('\n'));
  }

  String _checkedSource(String source) {
    if (type == 'gitGraph') {
      // Branch edits can also change the IDs of later implicit commits.
      final seen = <String>{};
      for (final id in _sceneIds(source)) {
        if (id.startsWith('commit_') && !seen.add(id))
          throw const FormatException();
      }
      if (code.contains('cherry-pick')) {
        for (final id in _sceneIds(code)) {
          if (id.startsWith('commit_') &&
              !seen.contains(id) &&
              _lines.any((line) =>
                  line.contains('cherry-pick') &&
                  line.contains(id.substring('commit_'.length))))
            throw const FormatException();
        }
      }
    }
    return source;
  }

  String apply(ChartRule rule, List<String> values,
      {ChartEntry? entry, String? column}) {
    if (entry != null && listEquals(values, entry.values)) return code;
    if ((rule.label == 'Class' || rule.label == 'Entity') &&
        (_sceneIds(code).contains(values.first.replaceAll('"', '')) ||
            blocks.containsKey(values.first.replaceAll('"', '')) ||
            _usedToken(values.first.replaceAll('"', ''))))
      throw const FormatException();
    if (rule.label == 'Data series' || rule.label == 'Capability curve') {
      final count = seriesCount(type, code);
      if (count != null && values.last.split(',').length != count)
        throw const FormatException();
    }
    if (rule.label == 'Axis' &&
        !rule.add &&
        (entry == null ||
            values.first.split(',').where((s) => s.trim().isNotEmpty).length !=
                entry.values.first
                    .split(',')
                    .where((s) => s.trim().isNotEmpty)
                    .length)) throw const FormatException();
    if (type == 'mindmap' && _mindmapSyntax.hasMatch(values.first.trim()) ||
        rule.label == 'Domain item' &&
            _reservedDomain.hasMatch(values.first.trim()))
      throw const FormatException();
    if (rule.label == 'Event frame' &&
        (entry == null || entry.values.first != values.first)) {
      final frame = int.tryParse(values.first);
      if (frame == null ||
          frame.toString() != values.first ||
          occupiedFrames(code).contains(frame)) throw const FormatException();
    }
    if (rule.label == 'Requirement') {
      final names = RegExp(r'^[ \t]*\w+[ \t]+(.+?)\s*\{\s*$', multiLine: true)
          .allMatches(code.replaceAll(RegExp(r'%%[^\n]*'), ''))
          .map((m) => m[1]!.split(':::').first.trim());
      if (names.contains(values.first) ||
          !RegExp(r'^[\w\u0080-\uffff -]+$').hasMatch(values.first))
        throw const FormatException();
    }
    if (type == 'c4') {
      final ids = RegExp(
              r'^\s*(?:Person|System|Container|Component)(?:Queue|Db)?(?:_Ext)?\s*\(\s*([\w-]+)\s*,',
              multiLine: true)
          .allMatches(code)
          .map((m) => m[1]!)
          .toSet();
      if (rule.label == 'Relationship' && !ids.containsAll(values.take(2)))
        throw const FormatException();
    }
    if ((type == 'timeline' || type == 'journey') &&
        (rule.label == 'Task' || rule.label == 'Event') &&
        _periodDirective.hasMatch(values.first.trim()))
      throw const FormatException();
    if (rule.label == 'Connection' &&
        !architectureIds(code).containsAll([values.first, values.last]))
      throw const FormatException();
    if (rule.label == 'Service' &&
        values.last.isNotEmpty &&
        !architectureIds(code, groups: true).contains(values.last))
      throw const FormatException();
    if (type == 'gitGraph' &&
        rule.label == 'Branch' &&
        entry?.values.first != values.first) {
      final initial = _configValue('mainBranchName');
      final name = values.first.replaceAll('"', '').trim();
      final declaration =
          RegExp(r'^(?:gitGraph\b\s*(?:TB|BT|LR|RL)?\s*:?\s*)?branch\s+(.+)$');
      if (name.isEmpty ||
          name == (initial == null || initial.isEmpty ? 'main' : initial)) {
        throw const FormatException();
      }
      for (final line in _lines.skip(_header(_lines))) {
        final branch =
            declaration.firstMatch(line.split('%%').first.trim())?[1];
        if (branch
                ?.split(RegExp(r'\s+order\s*:'))
                .first
                .replaceAll('"', '')
                .trim() ==
            name) throw const FormatException();
      }
    }
    if (type == 'block' &&
        rule.label == 'Connect' &&
        (!blockIds.containsAll(values) || !blockSources.contains(values.first)))
      throw const FormatException();
    final identity = _identity(rule);
    if (identity != null &&
        (entry == null || values[identity] != entry.values[identity])) {
      if ((entry != null && _referenced(entry)) ||
          rule.label != 'Event frame' &&
              _usedToken(values[identity], except: entry?.index, rule: rule)) {
        throw const FormatException();
      }
    }
    for (final pair in values.indexed) {
      final field = rule.defaults.keys.elementAt(pair.$1);
      final optional = (rule.label == 'Service' && field == 'Group') ||
          (rule.label == 'Person' && field == 'Description');
      if ((!optional && pair.$2.trim().isEmpty) ||
          pair.$2.contains(RegExp(r'[\r\n]|%%'))) {
        throw ChartFieldException(field);
      }
    }
    if (rule.label == 'Add data' &&
        entry != null &&
        entry.values.first == _highlight &&
        values.first != _highlight) {
      throw const FormatException();
    }
    if (type == 'pie' &&
        rule.label == 'Add data' &&
        _slices.entries
            .any((e) => e.key != entry?.index && e.value == values.first))
      throw const FormatException();
    if (type == 'gantt' && ['Task', 'Milestone'].contains(rule.label)) {
      if (_ganttDirective.hasMatch(values.first.trim()))
        throw const ChartFieldException('Name');
      final explicit = rule.defaults.containsKey('ID');
      final date = values[explicit ? 2 : 1];
      final ids = {
        for (final t in _tasks.entries)
          if (t.key != entry?.index) t.value.id
      };
      final currentId = explicit
          ? values[1]
          : _tasks[entry?.index]?.id ?? 'task${_automaticTasks.length}';
      if (ids.contains(currentId))
        throw ChartFieldException('ID', conflictingId: currentId);
      if (explicit &&
          (!_taskId.hasMatch(values[1]) ||
              _tags.contains(values[1]) ||
              (entry != null &&
                  entry.values[1] != values[1] &&
                  _dependencies.contains(entry.values[1])))) {
        throw const ChartFieldException('ID');
      }
      if (date.startsWith('after ')) {
        final dependencies = date.substring(6).split(RegExp(r'\s+')).toSet();
        if (!ids.containsAll(dependencies) ||
            _wouldCycle(currentId, dependencies))
          throw ChartFieldException(rule.label == 'Task' ? 'Start' : 'Date');
      } else if (ganttDate(date) == null) {
        throw ChartFieldException(rule.label == 'Task' ? 'Start' : 'Date');
      }
    }
    final declaration = rule.label == 'Class' || rule.label == 'Entity';
    final result = declaration && entry != null
        ? _lines[entry.index].trim().replaceFirst(
            RegExp(RegExp.escape(entry.values.first) + r'(?=\s*\{?$)'),
            values.first)
        : rule.encode(values);
    if (rule.label == 'Block' && _blockEdge.hasMatch(result))
      throw const FormatException();
    if (rule.label == 'Axis') {
      final without = [..._lines];
      if (entry != null) without.removeAt(entry.index);
      final names = radarAxes(without.join('\n')).toSet();
      for (final name in radarAxes(result)) {
        if (name.isEmpty || !names.add(name)) throw const FormatException();
      }
    }
    // A permissive renderer may ignore trailing tokens or consider an input
    // delimiter a new field. Only commit edits our inspector can read back.
    if (declaration && !RegExp(r'^[\w\u0080-\uffff-]+$').hasMatch(values.first))
      throw const FormatException();
    if (rule.pattern != r'(?!)' && !result.contains('\n')) {
      final record = rule.defaults.containsKey('Owner')
          ? '${values.first}:${result.trim()}'
          : result.trim();
      final match = RegExp('^(?:${rule.pattern})' r'$').firstMatch(record);
      if (match == null || match.groupCount != values.length)
        throw const FormatException();
      for (var i = 0; i < values.length; i++) {
        final original = values[i].trim();
        final read = (match[i + 1] ?? '').trim();
        if (read != original &&
            !(rule.defaults.keys.elementAt(i) == 'Values' &&
                read.replaceAll(' ', '') == original.replaceAll(' ', ''))) {
          throw const FormatException();
        }
      }
    }
    if (type == 'kanban' && RegExp(r'@\s*\{').hasMatch(result))
      throw const FormatException();
    if (type == 'kanban' && entry == null) {
      if (columns.isEmpty) throw const FormatException();
      final end = columns[column ?? columns.keys.last];
      if (end == null) throw const FormatException();
      return ([..._lines]
            ..insert(end, '${' ' * (columnIndent + 2)}${result.trim()}'))
          .join('\n');
    }
    if (rule.defaults.containsKey('Owner')) {
      final end = blocks[values.first];
      if (end == null || entry != null && entry.values.first != values.first)
        throw const FormatException();
      if (entry == null) {
        final closing = _lines[end];
        return ([..._lines]..insert(end,
                '${closing.substring(0, closing.length - closing.trimLeft().length)}  $result'))
            .join('\n');
      }
    }

    if (type == 'mindmap' && entry == null) {
      if (_root == null) throw const FormatException();
      return _insertRelative(_root!, values.first, true);
    }
    if (type == 'ishikawa' && entry == null)
      return _append(code, '$_causeIndent${result.trim()}');
    if (entry == null) return _checkedSource(_append(code, result));
    final lines = [..._lines];
    final old = lines[entry.index];
    lines[entry.index] = old.replaceFirst(old.trim(), result.trim());
    return _checkedSource(lines.join('\n'));
  }
}

ChartRule _timelineRow(int count) => ChartRule(
    'Event',
    List.filled(count + 1, r'([^:]+)').join(':'),
    {
      'Period': '2026',
      'Event': 'Event',
      for (var i = 2; i <= count; i++) 'Event $i': 'Event'
    },
    (v) => v.join(' : '));

// Native block styling statements take precedence over connections.
const _blockDirectives = {'class', 'classDef', 'style'};

List<ChartRule> _rules(
    String type, String s, String? owner, Set<String> blockIds) {
  if (type == 'railroad') {
    // Appending to an unterminated rule extends the previous expression.
    if (s.contains('/*') || s.contains('(*') || s.contains('//'))
      return const [];
    final lines = s.split('\n');
    for (final line in lines.skip(_header(lines) + 1)) {
      final statement = line.split('//').first.trim();
      if (statement.isEmpty ||
          statement.startsWith('%%') ||
          statement.startsWith('title ')) continue;
      if (!statement.endsWith(';')) return const [];
    }
  }
  if (type == 'kanban' &&
      RegExp(r'@\s*\{|^\s*(?:classDef|class|style|click|linkStyle)\b',
              multiLine: true)
          .hasMatch(s)) {
    // Card metadata may have no ID and implicitly refers to the last card.
    return const [];
  }
  final blockSource =
      blockIds.where((id) => !_blockDirectives.contains(id)).firstOrNull;
  final id = _unique(s, 'Item');
  final title = ChartRule(
      'Title', r'title\s+(.+)', {'Title': 'Title'}, (v) => 'title ${v[0]}',
      add: !RegExp(r'^\s*title\s', multiLine: true).hasMatch(s) &&
          !ChartDocument._inlinePieTitle.hasMatch(s));
  final section = ChartRule('Section', r'section\s+(.+)', {'Name': 'Section'},
      (v) => 'section ${v[0]}');
  // Native directives take priority over relationships and transitions.
  final sourceGuard = switch (type) {
    'stateDiagram' => r'(?!(?:click|scale|classDef)\s|acc(?:Title|Descr)|-)',
    'classDiagram' =>
      r'(?!(?:title|class|classDef|style|link|click|callback)\s)',
    'erDiagram' => r'(?!title\s)',
    _ => '',
  };
  final link = ChartRule(
      'Connect',
      sourceGuard +
          r'([\w\u0080-\uffff-]+|\[\*\])\s+-->\s+([\w\u0080-\uffff-]+|\[\*\])',
      {'From': 'A', 'To': 'B'},
      (v) => '${v[0]} --> ${v[1]}');
  final date = RegExp(r'\d{4}-\d\d-\d\d').firstMatch(s)?[0] ??
      DateTime.now().toIso8601String().substring(0, 10);
  final dateFormat = RegExp(r'^\s*dateFormat[ \t]+(.+)$', multiLine: true)
          .allMatches(s)
          .lastOrNull?[1]
          ?.trim() ??
      'YYYY-MM-DD';
  return switch (type) {
    'sequenceDiagram' => [
        for (final arrow in ['->>', '-->>'])
          ChartRule(
              arrow == '->>' ? 'Message' : 'Reply',
              r'(?!(?:autonumber|loop|opt|alt|par|critical|break|rect|else|and|option|box)\b)([\w\u0080-\uffff]+)' +
                  arrow +
                  r'([\w\u0080-\uffff]+):\s*([^;]+)',
              {'From': 'A', 'To': 'B', 'Message': 'Hello'},
              (v) => '${v[0]}$arrow${v[1]}: ${v[2]}'),
        ChartRule('Participant', r'participant\s+([\w\u0080-\uffff]+)',
            {'Name': id}, (v) => 'participant ${v[0]}')
      ],
    'classDiagram' => [
        if (owner != null) ...[
          ChartRule(
              'Attribute',
              r'([^:]+):\+(\w+) ([^\s()]+)',
              {'Owner': owner, 'Type': 'String', 'Name': 'value'},
              (v) => '+${v[1]} ${v[2]}'),
          ChartRule(
              'Method',
              r'([^:]+):\+([^\s()]+)\(\) (\w+)',
              {'Owner': owner, 'Name': 'run', 'Type': 'void'},
              (v) => '+${v[1]}() ${v[2]}'),
        ],
        ChartRule('Class', r'class\s+([\w\u0080-\uffff-]+)(?:\s*\{)?',
            {'Name': id}, (v) => 'class ${v[0]} {\n}'),
        ChartRule(
            'Inheritance',
            sourceGuard +
                r'([\w\u0080-\uffff-]+)\s+--\|>\s+([\w\u0080-\uffff-]+)',
            {'Child': id, 'Parent': 'Person'},
            (v) => '${v[0]} --|> ${v[1]}'),
        link
      ],
    'stateDiagram' => [
        ChartRule('State', r'state "([^"]+)" as ([\w\u0080-\uffff-]+)',
            {'Name': 'State', 'ID': id}, (v) => 'state "${v[0]}" as ${v[1]}'),
        link
      ],
    'erDiagram' => [
        if (owner != null)
          ChartRule(
              'Attribute',
              r'([^:]+):([\w-]+) ([^\s{}]+)',
              {'Owner': owner, 'Type': 'string', 'Name': 'value'},
              (v) => '${v[1]} ${v[2]}'),
        if (owner != null)
          ChartRule(
              'Attribute',
              r'([^:]+):([\w-]+) ([^\s{}]+) PK',
              {'Owner': owner, 'Type': 'int', 'Name': 'id'},
              (v) => '${v[1]} ${v[2]} PK',
              add: false),
        ChartRule(
            'One to many',
            sourceGuard +
                r'("[^"]+"|[\w\u00c0-\uffff-]+)\s+\|\|--o\{\s+("[^"]+"|[\w\u00c0-\uffff-]+)\s*:\s*(.+)',
            {'From': 'USER', 'To': 'ORDER', 'Relation': 'places'},
            (v) => '${v[0]} ||--o{ ${v[1]} : ${v[2]}'),
        ChartRule('Entity', r'(?!title\s)([\w\u0080-\uffff-]+)\s*\{',
            {'Name': id}, (v) => '${v[0]} {\n  int id PK\n}')
      ],
    'gantt' => [
        if (dateFormat == 'YYYY-MM-DD')
          ChartRule(
              'Task',
              r'([^:]+?)\s*:\s*(?!(?:done|active|crit|vert|milestone),)([a-zA-Z_][\w-]*),\s*([^,]+),\s*(\d+)d',
              {'Name': 'Task', 'ID': id, 'Start': date, 'Days': '7'}, (v) {
            if (int.tryParse(v[3]) == null || int.parse(v[3]) <= 0)
              throw const ChartFieldException('Days');
            return '${v[0]} :${v[1]}, ${v[2]}, ${v[3]}d';
          }),
        if (dateFormat == 'YYYY-MM-DD')
          ChartRule(
              'Task',
              r'([^:]+?)\s*:\s*(\d{4}-\d{1,2}-\d{1,2}|after\s+[^,]+),\s*(\d+)d',
              {'Name': 'Task', 'Start': date, 'Days': '7'}, (v) {
            if ((int.tryParse(v[2]) ?? 0) <= 0)
              throw const ChartFieldException('Days');
            return '${v[0]} :${v[1]}, ${v[2]}d';
          }, add: false),
        section,
        if (dateFormat == 'YYYY-MM-DD')
          ChartRule(
              'Milestone',
              r'([^:]+?)\s*:\s*milestone,\s*([^,]+),\s*0d',
              {'Name': 'Milestone', 'Date': date},
              (v) => '${v[0]} :milestone, ${v[1]}, 0d'),
        title
      ],
    'pie' => [
        ChartRule('Add data', r'"([^"]+)"\s*:\s*(\d+(?:\.\d+)?)',
            {'Name': id, 'Value': '10'}, (v) {
          if (v[0].contains('"') ||
              !RegExp(r'^\d+(\.\d+)?$').hasMatch(v[1]) ||
              !double.parse(v[1]).isFinite) throw const FormatException();
          return '"${v[0]}" : ${v[1]}';
        }),
        title
      ],
    'journey' => [
        ChartRule('Task', r'([^:]+):\s*(\d):\s*(.+)',
            {'Name': 'Task', 'Score': '3', 'Actor': 'User'}, (v) {
          if (!RegExp(r'^[1-5]$').hasMatch(v[1])) throw const FormatException();
          return '${v[0]}: ${v[1]}: ${v[2]}';
        }),
        section,
        title
      ],
    'gitGraph' => [
        ChartRule('Commit', r'commit id:\s*"([^"]+)"', {'Name': id},
            (v) => 'commit id: "${v[0]}"'),
        ChartRule(
            'Branch', r'branch\s+(\S+)', {'Name': id}, (v) => 'branch ${v[0]}')
      ],
    'mindmap' => [
        ChartRule('Branch', r'([^\[\](){}]+)', {'Name': 'Topic'}, (v) => v[0])
      ],
    'timeline' => [_timelineRow(1), title],
    'block' => [
        ChartRule('Block', r'(\w+)\["([^"]+)"\]', {'ID': id, 'Name': 'Block'},
            (v) => '${v[0]}["${v[1]}"]'),
        if (blockIds.length >= 2 && blockSource != null)
          ChartRule(
              link.label,
              link.pattern,
              {
                'From': blockSource,
                'To': blockIds.lastWhere((id) => id != blockSource)
              },
              link.encode)
      ],
    'requirement' => [
        ChartRule(
            'Requirement',
            r'(?!)',
            {'Name': id, 'Description': 'Description'},
            (v) => MermaidTemplates.assignUniqueRequirementId(
                    s, 'requirement New {\n  id: 1\n  text: ${v[1]}\n}')
                .replaceFirst('requirement New', 'requirement ${v[0]}')),
        ChartRule('Description', r'text:\s*(.+)',
            {'Description': 'Description'}, (v) => 'text: ${v[0]}',
            add: false)
      ],
    _ => extraRules(type, s)
  };
}

/// A conservative flowchart editor. Each line is either an entire statement
/// or left untouched. Never rebuild a diagram from the rendered scene.
class FlowDocument {
  FlowDocument(this.code) {
    final h = _header(lines);
    if (h < 0) return;
    final header = _headerPattern.firstMatch(lines[h]);
    if (header == null) return;
    layout = header[2]!;
    headerIndex = h;
    for (var i = h + 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.startsWith('%%{') && line.indexOf('}%%') != line.length - 3)
        return;
      if (line.isEmpty || line.startsWith('%%')) continue;
      if (line.contains('%%')) return;
      final style = _style.firstMatch(line);
      if (style != null) {
        if (styles.containsKey(style[1])) return;
        styles[style[1]!] = i;
        continue;
      }
      if (_directive.hasMatch(line)) return;
      final m = _statement.firstMatch(line);
      if (m == null ||
          ![m[1], m[2], m[3]].whereType<String>().every(_balancedQuotes))
        return;
      void collect(String token) {
        final id = _id.stringMatch(token)!;
        // A target can become the first token in a new branch or standalone line.
        if (_directive.hasMatch(id)) ambiguous = true;
        final full = token != id;
        if (full || !nodes.containsKey(id)) {
          final kind = token.startsWith('$id{')
              ? 'decision'
              : token.startsWith('$id([')
                  ? 'start'
                  : token.startsWith('$id((')
                      ? 'end'
                      : 'step';
          final length = kind == 'start' || kind == 'end' ? 2 : 1;
          final label = full
              ? token.substring(id.length + length, token.length - length)
              : id;
          if (full && kind == 'step' && RegExp(r'^[(/\\]').hasMatch(label))
            ambiguous = true;
          if (full && nodes[id]?.token != null && nodes[id]!.token != id)
            ambiguous = true;
          nodes[id] = (line: i, token: token, label: label, kind: kind);
        }
      }

      collect(m[1]!);
      if (m[3] != null) {
        collect(m[3]!);
        edges.add((
          line: i,
          from: _id.stringMatch(m[1]!)!,
          to: _id.stringMatch(m[3]!)!,
          label: m[2] ?? ''
        ));
      }
    }
    editable = !ambiguous && styles.keys.every(nodes.containsKey);
  }
  // A delimiter between quotes is part of a label, not an edge boundary.
  static bool _balancedQuotes(String value) =>
      '"'.allMatches(value).length.isEven;

  static final _headerPattern =
      RegExp(r'^(\s*(?:flowchart|graph)\s+)(TD|TB|LR|RL|BT)\s*$');
  static final _directive = RegExp(
      r'^(?:accTitle|accDescr|subgraph|end|classDef|class|linkStyle|click|direction|style)\b');
  static final _style = RegExp(
      r'^style ([\w\u0080-\uffff]+) fill:#[a-fA-F0-9]{6},color:#[a-fA-F0-9]{6}$');
  static const _identifier = r'[\w\u0080-\uffff]+';
  static final _id = RegExp(_identifier);
  static const _token = _identifier +
      r'(?:\[[^\[\];\n]+\]|\{[^{};\n]+\}|\(\[[^\[\];\n]+\]\)|\(\([^\(\);\n]+\)\))?';
  static final _statement = RegExp('^($_token)' +
      r'(?:\s*-->\s*(?:\|([^|;]*)\|\s*)?' +
      '($_token))?' +
      r'$');
  final String code;
  late final lines = code.split('\n');
  bool editable = false;
  bool ambiguous = false;
  int headerIndex = -1;
  String layout = 'TD';
  final nodes =
      <String, ({int line, String token, String label, String kind})>{};
  final styles = <String, int>{};
  final edges = <({int line, String from, String to, String label})>[];

  String _replace(int index, String text) {
    if (!editable) throw const FormatException();
    final copy = [...lines];
    final old = copy[index];
    copy[index] = old.replaceFirst(old.trim(), text);
    return copy.join('\n');
  }

  String direction(String value) => _replace(
      headerIndex, lines[headerIndex].trim().replaceFirst(layout, value));
  String _node(String id, String label, String kind) {
    if (!_balancedQuotes(label) ||
        label.trim().isEmpty ||
        label.contains(RegExp(r'[\r\n\[\]{};]|%%')))
      throw const FormatException();
    if (kind == 'step' && RegExp(r'^[(/\\]').hasMatch(label) ||
        kind == 'end' && label.contains(RegExp(r'[()]')))
      throw const FormatException();
    return switch (kind) {
      'decision' => '$id{$label}',
      'start' => '$id([$label])',
      'end' => '$id(($label))',
      _ => '$id[$label]'
    };
  }

  String rename(String id, String label, String kind) {
    final n = nodes[id]!;
    if (n.label == label && n.kind == kind) return code;
    final old = lines[n.line].trim();
    final m = _statement.firstMatch(old)!;
    final replacement = _node(id, label, kind);
    final changed = m[1] == n.token
        ? old.replaceFirst(n.token, replacement)
        : old.substring(0, old.length - n.token.length) + replacement;
    return _replace(n.line, changed);
  }

  String add(String label, String kind, {String? from}) {
    if (!editable || from != null && !nodes.containsKey(from))
      throw const FormatException();
    final node = _node(_unique(code, 'N'), label, kind);
    return _append(code, from == null ? '  $node' : '  $from --> $node');
  }

  String connect(String from, String to, String label) {
    if (!editable || !nodes.containsKey(from) || !nodes.containsKey(to))
      throw const FormatException();
    return _append(code, '  $from -->${_tag(label)} $to');
  }

  String _tag(String label) {
    if (!_balancedQuotes(label) || label.contains(RegExp(r'[\r\n|;]|%%')))
      throw const FormatException();
    return label.isEmpty ? '' : '|$label|';
  }

  String edgeLabel(int index, String label) {
    if (edges[index].label == label) return code;
    final i = edges[index].line;
    final m = _statement.firstMatch(lines[i].trim())!;
    return _replace(i, '${m[1]} -->${_tag(label)} ${m[3]}');
  }

  String removeEdge(int index) {
    final i = edges[index].line;
    final m = _statement.firstMatch(lines[i].trim())!;
    return _replace(i, '${m[1]}\n  ${m[3]}');
  }

  String removeNode(String id) {
    if (!editable) throw const FormatException();
    final result = [...lines];
    final remove = <int>{
      nodes[id]!.line,
      for (var i = headerIndex + 1; i < lines.length; i++)
        if (lines[i].trim() == id) i,
      if (styles.containsKey(id)) styles[id]!
    };
    for (final e in edges) {
      if (e.from != id && e.to != id) continue;
      if (e.from == e.to) {
        remove.add(e.line);
        continue;
      }
      final m = _statement.firstMatch(lines[e.line].trim())!;
      remove.remove(e.line);
      result[e.line] = lines[e.line]
          .replaceFirst(lines[e.line].trim(), m[e.from == id ? 3 : 1]!);
    }
    for (final i in remove.toList()..sort((a, b) => b.compareTo(a))) {
      result.removeAt(i);
    }
    return result.join('\n');
  }

  String color(String id, String fill, String text) {
    final line = 'style $id fill:$fill,color:$text';
    return styles.containsKey(id)
        ? _replace(styles[id]!, line)
        : _append(code, '  $line');
  }
}
