/// Only standalone, top-level OpenUI blocks opt in. Quoted fences, examples
/// inside longer Markdown fences and ordinary code remain source text.
typedef UiFence = ({int start, int end, String source, bool closed});

final _marker = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final _line = RegExp(r'[^\n]*(?:\n|$)');

List<UiFence> intelligentUiFences(String text, {required bool streaming}) {
  if (!text.contains('```openui')) return const [];
  final result = <UiFence>[];
  String? marker;
  var start = -1;
  var content = 0;
  for (final line in _line.allMatches(text)) {
    if (line.start == line.end) break;
    final value = line[0]!;
    final match = _marker.firstMatch(value.trimRight());
    if (match == null) continue;
    final token = match[1]!;
    final info = match[2]!;
    if (marker == null) {
      marker = token;
      if (value.startsWith('```openui') && token == '```' && info == 'openui') {
        start = line.start;
        content = line.end;
      }
    } else if (token.startsWith(marker) && info.isEmpty) {
      if (start >= 0) {
        result.add((
          start: start,
          end: line.end,
          source: text.substring(content, line.start),
          closed: true,
        ));
        start = -1;
      }
      marker = null;
    }
  }
  if (streaming && start >= 0 && content < text.length) {
    result.add((
      start: start,
      end: text.length,
      source: text.substring(content),
      closed: false,
    ));
  }
  return result;
}
