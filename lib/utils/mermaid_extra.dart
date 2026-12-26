import 'mermaid_rule.dart';

/// Starter diagrams for the additional diagram families supported by core.
const extraTemplates = <String, String>{
  'xychart': '''xychart-beta
  title "Quarterly sales"
  x-axis [Q1, Q2, Q3]
  y-axis "Revenue" 0 --> 100
  bar "Sales" [35, 58, 72]
  line "Target" [40, 60, 80]''',
  'architecture': '''architecture-beta
  group cloud(cloud)[Cloud]
  service app(server)[Web app] in cloud
  service db(database)[Database] in cloud
  app:R --> L:db''',
  'c4': '''C4Context
  title Online shop context
  Person(customer, "Customer", "Places orders")
  System(shop, "Shop", "Online storefront")
  Rel(customer, shop, "Browses and buys")''',
  'kanban': '''kanban
  Todo
    task1[Plan release]
  Doing
    task2[Build feature]''',
  'radar': '''radar-beta
  title Team capabilities
  axis Strategy, Design, Delivery
  curve Team A { 4, 3, 5 }
  curve Team B { 3, 5, 4 }''',
  'sankey': '''sankey-beta
  Website,Signup,40
  Website,Bounce,60
  Signup,Purchase,25''',
  'quadrant': '''quadrantChart
  title Product priorities
  x-axis Low effort --> High effort
  y-axis Low impact --> High impact
  quadrant-1 Plan
  Improve onboarding: [0.75, 0.8]
  Fix signup: [0.25, 0.7]''',
  'treemap': '''treemap-beta
  title Budget allocation
  "Engineering": 45
  "Research": 25
  "Operations": 15''',
  'venn': '''venn-beta
  title Shared interests
  set Design["Design"]:30
  set Research["Research"]:25
  union Design,Research["Overlap"]:10''',
  'packet': '''packet-beta
  title Request header
  0-3: "Version"
  4-7: "Flags"
  +8: "Length"''',
  'ishikawa': '''ishikawa-beta
  Late delivery
    Planning
    Staffing
    Tooling''',
  'cynefin': '''cynefin-beta
  title Decision context
  clear
    Routine support
  complicated
    Platform migration
  complex
    New market''',
  'eventModeling': '''eventmodeling
  tf 1 ui checkout "Checkout form"
  tf 2 cmd placeOrder "Place order"
  tf 3 evt orderPlaced "Order placed"''',
  'railroad': '''railroad
  title Simple request
  request = "GET" path [ query ] ;
  path = "/" identifier ;''',
  'wardley': '''wardley-beta
  title Online service
  anchor Customer [0.9, 0.8]
  component Web app [0.6, 0.65]
  component Cloud [0.35, 0.4]
  Customer -> Web app
  Web app -> Cloud''',
};

String _next(String source, String base) {
  var i = 1;
  while (source.contains('$base$i')) {
    i++;
  }
  return '$base$i';
}

ChartRule _rule(
  String label,
  String pattern,
  Map<String, String> defaults,
  String Function(List<String>) encode,
) =>
    ChartRule(label, pattern, defaults, encode);

/// Structured line operations for diagram types whose syntax has distinct
/// editable records. Patterns match one trimmed source line and capture each
/// form field in the same order as [ChartRule.defaults].
List<ChartRule> extraRules(String type, String code) => switch (type) {
      'xychart' => [
          _rule(
            'Data series',
            r'(bar|line) "([^"]+)" \[([\d.,eE+ -]+)\]',
            {
              'Kind': 'bar',
              'Series name': 'New series',
              'Values':
                  List.filled(seriesCount(type, code) ?? 3, '10').join(', '),
            },
            (v) => '${_oneOf(v[0], {
                  'bar',
                  'line'
                })} "${_required(v[1])}" [${_numbers(v[2])}]',
          ),
        ],
      'architecture' => [
          _rule(
            'Service',
            r'service (\w+)\(([\w:-]+)\)\[([^\]]+)\](?: in (\w+))?',
            {
              'Service ID': _next(code, 'svc'),
              'Icon': 'database',
              'Label': 'Cache',
              'Group': architectureIds(code, groups: true).firstOrNull ?? '',
            },
            (v) =>
                'service ${_identifier(v[0])}(${_required(v[1])})[${_required(v[2])}]${v[3].isEmpty ? '' : ' in ${_identifier(v[3])}'}',
          ),
          if (architectureIds(code).length >= 2)
            _rule(
              'Connection',
              r'(\w+):([LRTB]) --> ([LRTB]):(\w+)',
              {
                'From service': architectureIds(code).first,
                'From side': 'R',
                'To side': 'L',
                'To service': architectureIds(code).last,
              },
              (v) => '${_identifier(v[0])}:${_oneOf(v[1], {
                    'L',
                    'R',
                    'T',
                    'B'
                  })} --> ${_oneOf(v[2], {
                    'L',
                    'R',
                    'T',
                    'B'
                  })}:${_identifier(v[3])}',
            ),
        ],
      'c4' => [
          _rule(
              'Person',
              r'Person\((\w+), "([^"]+)", "([^"]*)"\)',
              {
                'ID': _next(code, 'user'),
                'Name': 'Operator',
                'Description': 'Manages the service',
              },
              (v) =>
                  'Person(${_identifier(v[0])}, "${_required(v[1])}", "${v[2]}")'),
          _rule(
            'Relationship',
            r'Rel\((\w+), (\w+), "([^"]+)"\)',
            {'From ID': 'customer', 'To ID': 'shop', 'Label': 'Uses'},
            (v) =>
                'Rel(${_identifier(v[0])}, ${_identifier(v[1])}, "${_required(v[2])}")',
          ),
        ],
      'kanban' => [
          _rule('Task card', r'(\w+)\["?([^"\]]+)"?\]', {
            'Task ID': _next(code, 'task'),
            'Task': 'Review proposal',
          }, (v) {
            final label = _required(v[1]);
            final quoted =
                RegExp(r'^[({]|[)}]$').hasMatch(label) ? '"$label"' : label;
            return '    ${_identifier(v[0])}[$quoted]';
          }),
        ],
      'radar' => [
          _rule(
              'Capability curve',
              r'curve ([^{}]+) \{([\d.,eE+ -]+)\}',
              {
                'Curve name': 'Team C',
                'Values':
                    List.filled(seriesCount(type, code) ?? 3, '3').join(', '),
              },
              (v) => 'curve ${_required(v[0])} { ${_numbers(v[1])} }'),
          ChartRule(
              'Axis',
              r'axis (.+)',
              {
                'Axis': 'Reliability',
              },
              (v) => 'axis ${_required(v[0])}',
              add: !RegExp(r'^[ \t]*(?:radar(?:-beta)?[ \t]+)?curve\s',
                      multiLine: true)
                  .hasMatch(code)),
        ],
      'sankey' => [
          _rule(
              'Flow',
              r'([^,"\n]+),([^,"\n]+),(\d+(?:\.\d+)?)',
              {
                'Source': 'Purchase',
                'Target': 'Renewal',
                'Amount': '12',
              },
              (v) =>
                  '${_required(v[0])},${_required(v[1])},${_positive(v[2])}'),
        ],
      'quadrant' => [
          _rule(
              'Point',
              r'(?!(?:title|x-axis|y-axis|quadrant-[1-4]|classDef|accTitle|accDescr)\b)([^:\n]+): \[([\d.]+), ([\d.]+)\]',
              {
                'Point': 'New feature',
                'X position': '0.65',
                'Y position': '0.7',
              },
              (v) =>
                  '${_required(v[0])}: [${_coordinate(v[1])}, ${_coordinate(v[2])}]'),
        ],
      'treemap' => [
          _rule(
              'Treemap item',
              r'"([^"]+)": (\d+(?:\.\d+)?)',
              {
                'Item': 'Support',
                'Value': '18',
              },
              (v) => '"${_required(v[0])}": ${_positive(v[1])}'),
        ],
      'venn' => [
          _rule(
            'Set',
            r'set (\w+)\["([^"]+)"\]\s*:\s*(\d+(?:\.\d+)?)',
            {'Set ID': _next(code, 'Set'), 'Label': 'Delivery', 'Size': '20'},
            (v) =>
                'set ${_identifier(v[0])}["${_required(v[1])}"]: ${_positive(v[2])}',
          ),
        ],
      'packet' => [
          if (_packetFields(code) case final fields?)
            _rule(
              'Packet field',
              r'(\d+)-(\d+): "([^"]+)"',
              fields,
              (v) {
                final start = _integer(v[0]);
                final end = _integer(v[1]);
                if (int.parse(end) < int.parse(start))
                  throw FormatException('End bit must not precede start bit');
                return '$start-$end: "${_required(v[2])}"';
              },
            ),
        ],
      'ishikawa' => [
          _rule(
              'Cause',
              r'([^\n]+)',
              {
                'Cause': 'Communication',
              },
              (v) => '    ${_required(v[0])}'),
        ],
      'cynefin' => [
          _rule(
              'Domain item',
              r'([^\n]+)',
              {
                'Item': 'Escalation process',
              },
              (v) => '    ${_required(v[0])}'),
        ],
      'eventModeling' => [
          _rule(
            'Event frame',
            r'tf (\d{1,3}) (ui|cmd|evt|pcr|rmo) ([_a-zA-Z]\w*(?:\.[_a-zA-Z]\w*)?) "((?:(?!->>|\[\[)[^"{}])+)"',
            {
              'Frame': _nextFrame(code),
              'Type': 'evt',
              'Name': _next(code, 'event'),
              'Label': 'Payment captured',
            },
            (v) => 'tf ${_frame(v[0])} ${_oneOf(v[1], {
                  'ui',
                  'cmd',
                  'evt',
                  'pcr',
                  'rmo'
                })} ${_required(v[2])} "${_required(v[3])}"',
          ),
        ],
      'railroad' => [
          _rule(
              'Grammar rule',
              r'(?!title\s)([a-zA-Z_]\w*) = ([^;]+) ;',
              {
                'Rule name': _next(code, 'rule'),
                'Expression': '"active"',
              },
              (v) => '${_identifier(v[0])} = ${_required(v[1])} ;'),
        ],
      'wardley' => [
          _rule(
              'Component',
              r'''component (?!['"\s])([^\[\]]+) \[([\d.]+), ([\d.]+)\]''',
              {
                'Name': 'API',
                'Visibility': '0.6',
                'Evolution': '0.5',
              },
              (v) =>
                  'component ${_required(v[0])} [${_coordinate(v[1], max: 100)}, ${_coordinate(v[2], max: 100)}]'),
        ],
      _ => const [],
    };

Set<String> architectureIds(String code, {bool groups = false}) => RegExp(
        groups ? r'^\s*group\s+(\w+)\b' : r'^\s*(?:service|junction)\s+(\w+)\b',
        multiLine: true)
    .allMatches(code)
    .map((m) => m[1]!)
    .toSet();

final packetFieldPattern =
    RegExp(r'^[ \t]*(\+?\d+)(?:\s*-\s*(\d+))?\s*:', multiLine: true);

Map<String, String>? _packetFields(String source) {
  var next = 0;
  for (final match in packetFieldPattern.allMatches(source)) {
    final start = match[1]!;
    final offset = int.tryParse(match[2] ?? start);
    if (offset == null) return null;
    next = start.startsWith('+') ? next + offset : offset + 1;
  }
  return {'Start bit': '$next', 'End bit': '${next + 7}', 'Label': 'Type'};
}

Iterable<String> radarAxes(String code) =>
    RegExp(r'^[ \t]*(?:radar(?:-beta)?[ \t]+)?axis[ \t]+(.+)$', multiLine: true)
        .allMatches(code.replaceAll(RegExp(r'%%[^\n]*'), ''))
        .expand((m) => m[1]!.split(','))
        .where((a) => a.trim().isNotEmpty)
        .map((a) => a.split('[').first.trim());

int? seriesCount(String type, String code) {
  if (type == 'radar') {
    final axes = radarAxes(code).length;
    return axes == 0 ? null : axes;
  }
  final axis = RegExp(r'^[ \t]*x-axis\s+[^\[\n]*\[([^\]]*)\]', multiLine: true)
      .allMatches(code);
  return axis.isEmpty ? null : axis.last[1]!.split(',').length;
}

String _required(String value) {
  final result = value.trim();
  if (result.isEmpty || result.contains('\n'))
    throw const FormatException('A value is required on one line');
  return result;
}

String _identifier(String value) {
  final result = _required(value);
  if (!RegExp(r'^\w+$').hasMatch(result))
    throw const FormatException('Use a valid identifier');
  return result;
}

String _oneOf(String value, Set<String> choices) {
  if (!choices.contains(value))
    throw const FormatException('Choose a supported value');
  return value;
}

String _numbers(String value) {
  final parts = value.split(',').map((part) => part.trim()).toList();
  if (parts.isEmpty ||
      parts.any((part) => double.tryParse(part)?.isFinite != true))
    throw const FormatException('Enter comma-separated numbers');
  return parts.join(', ');
}

String _positive(String value) {
  final number = double.tryParse(value);
  if (number == null || !number.isFinite || number <= 0)
    throw const FormatException('Enter a positive number');
  return value;
}

String _coordinate(String value, {int max = 1}) {
  final number = double.tryParse(value);
  if (number == null || !number.isFinite || number < 0 || number > max)
    throw FormatException('Enter a value from 0 to $max');
  return value;
}

String _integer(String value) {
  final number = int.tryParse(value);
  if (number == null || number < 0)
    throw const FormatException('Enter a non-negative integer');
  return value;
}

Set<int> eventDataLines(List<String> lines) {
  final result = <int>{};
  final head = RegExp(r'^data\s+[_a-zA-Z]\w*\s*\{?\s*$');
  bool inBlock = false;
  for (var i = 0; i < lines.length; i++) {
    final text = lines[i].trim();
    if (head.hasMatch(text.split('%%').first.trim())) inBlock = true;
    if (!inBlock) continue;
    result.add(i);
    if (text == '}') inBlock = false;
  }
  return result;
}

String _frameSource(String source) {
  final lines = source.split('\n');
  for (final i in eventDataLines(lines)) {
    lines[i] = '';
  }
  return lines.join('\n');
}

Set<int> occupiedFrames(String code) =>
    RegExp(r'^\s*(?:tf|timeframe|rf|resetframe)\s+(\d{1,3})\b', multiLine: true)
        .allMatches(_frameSource(code))
        .map((m) => int.parse(m[1]!))
        .toSet();

String _nextFrame(String code) {
  final used = occupiedFrames(code);
  return List.generate(1000, (i) => i)
      .firstWhere((i) => i > 0 && !used.contains(i), orElse: () => 0)
      .toString();
}

String _frame(String value) {
  final frame = int.tryParse(value);
  if (frame == null || frame < 0 || frame > 999)
    throw const FormatException('Frame must be from 0 to 999');
  return value;
}
