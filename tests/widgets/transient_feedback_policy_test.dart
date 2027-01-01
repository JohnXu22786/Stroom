import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _codeOnly(String source) {
  final output = StringBuffer();
  var index = 0;
  var inLineComment = false;
  var inBlockComment = false;
  String? quote;
  var tripleQuoted = false;
  var rawString = false;

  while (index < source.length) {
    final current = source[index];
    final next = index + 1 < source.length ? source[index + 1] : '';
    if (inLineComment) {
      if (current == '\n') {
        inLineComment = false;
        output.write('\n');
      } else {
        output.write(' ');
      }
      index++;
      continue;
    }
    if (inBlockComment) {
      if (current == '*' && next == '/') {
        output.write('  ');
        index += 2;
        inBlockComment = false;
      } else {
        output.write(current == '\n' ? '\n' : ' ');
        index++;
      }
      continue;
    }
    if (quote != null) {
      if (tripleQuoted &&
          current == quote &&
          index + 2 < source.length &&
          source[index + 1] == quote &&
          source[index + 2] == quote) {
        output.write('   ');
        index += 3;
        quote = null;
        tripleQuoted = false;
        rawString = false;
      } else if (!rawString && current == '\\') {
        output.write('  ');
        index += index + 1 < source.length ? 2 : 1;
      } else if (!rawString && current == '\$' && next == '{') {
        final end = _interpolationEnd(source, index + 2);
        if (end == null) {
          output.write(' ');
          index++;
        } else {
          output.write('\${');
          output.write(_codeOnly(source.substring(index + 2, end)));
          output.write('}');
          index = end + 1;
        }
      } else if (!tripleQuoted && current == quote) {
        output.write(' ');
        index++;
        quote = null;
        rawString = false;
      } else {
        output.write(current == '\n' ? '\n' : ' ');
        index++;
      }
      continue;
    }
    if (current == '/' && next == '/') {
      output.write('  ');
      index += 2;
      inLineComment = true;
    } else if (current == '/' && next == '*') {
      output.write('  ');
      index += 2;
      inBlockComment = true;
    } else if ((current == "'" || current == '"') &&
        index + 2 < source.length &&
        source[index + 1] == current &&
        source[index + 2] == current) {
      output.write('   ');
      index += 3;
      quote = current;
      tripleQuoted = true;
      rawString = _hasRawPrefix(source, index - 3);
    } else if (current == "'" || current == '"') {
      output.write(' ');
      rawString = _hasRawPrefix(source, index);
      index++;
      quote = current;
    } else {
      output.write(current);
      index++;
    }
  }
  return output.toString();
}

bool _hasRawPrefix(String source, int quoteIndex) {
  if (quoteIndex == 0 ||
      (source[quoteIndex - 1] != 'r' && source[quoteIndex - 1] != 'R')) {
    return false;
  }
  if (quoteIndex == 1) return true;
  return !RegExp(r'[A-Za-z0-9_$]').hasMatch(source[quoteIndex - 2]);
}

int? _interpolationEnd(String source, int openingBrace) {
  var depth = 0;
  String? quote;
  var tripleQuoted = false;
  var rawString = false;
  var inLineComment = false;
  var inBlockComment = false;
  var index = openingBrace;
  while (index < source.length) {
    final current = source[index];
    final next = index + 1 < source.length ? source[index + 1] : '';
    if (inLineComment) {
      if (current == '\n') inLineComment = false;
      index++;
      continue;
    }
    if (inBlockComment) {
      if (current == '*' && next == '/') {
        inBlockComment = false;
        index += 2;
      } else {
        index++;
      }
      continue;
    }
    if (quote != null) {
      if (!rawString && current == '\\') {
        index += index + 1 < source.length ? 2 : 1;
      } else if (tripleQuoted &&
          current == quote &&
          index + 2 < source.length &&
          source[index + 1] == quote &&
          source[index + 2] == quote) {
        quote = null;
        tripleQuoted = false;
        rawString = false;
        index += 3;
      } else if (!tripleQuoted && current == quote) {
        quote = null;
        rawString = false;
        index++;
      } else {
        index++;
      }
      continue;
    }
    if (current == '/' && next == '/') {
      inLineComment = true;
      index += 2;
    } else if (current == '/' && next == '*') {
      inBlockComment = true;
      index += 2;
    } else if ((current == "'" || current == '"') &&
        index + 2 < source.length &&
        source[index + 1] == current &&
        source[index + 2] == current) {
      quote = current;
      tripleQuoted = true;
      rawString = _hasRawPrefix(source, index);
      index += 3;
    } else if (current == "'" || current == '"') {
      quote = current;
      rawString = _hasRawPrefix(source, index);
      index++;
    } else if (current == '{') {
      depth++;
      index++;
    } else if (current == '}') {
      if (depth == 0) return index;
      depth--;
      index++;
    } else {
      index++;
    }
  }
  return null;
}

final _forbiddenFeedback = <RegExp>[
  RegExp(r'\bSnackBar\s*\(', caseSensitive: true),
  RegExp(r'\bshowSnackBar\s*\(', caseSensitive: true),
  RegExp(r'\b(?:Fluttertoast|FlutterToast|Toast)\s*(?:\.|\()',
      caseSensitive: false),
  RegExp(r'\bshowToast\s*\(', caseSensitive: false),
];

List<String> _violations(String source) {
  final code = _codeOnly(source);
  return [
    for (final pattern in _forbiddenFeedback)
      if (pattern.hasMatch(code)) pattern.pattern,
  ];
}

List<String> _notificationPolicyViolations(String path, String source) {
  final code = _codeOnly(source);
  final violations = <String>[];
  if (RegExp(r'notificationInboxProvider\.notifier\)\.add\s*\(')
          .hasMatch(code) &&
      !path.endsWith('/application.dart')) {
    violations.add('notification inbox writes must use NotificationService');
  }
  if (RegExp(r'notificationAnnouncementProvider\.notifier\)\.state\+\+')
          .hasMatch(code) &&
      !path.endsWith('/application.dart')) {
    violations.add('announcement writes must use NotificationService glue');
  }
  if (RegExp(r'NotificationFlowOverlay\s*\(').hasMatch(code) &&
      !path.endsWith('/application.dart') &&
      !path.endsWith('/notification_flow_overlay.dart')) {
    violations.add('durable notification surfaces belong to app overlay');
  }
  if (RegExp(r'InAppNotificationBanner\s*\(').hasMatch(code) &&
      !path.endsWith('/notification_service.dart')) {
    violations.add('feature code cannot mount legacy durable banners');
  }
  return violations;
}

void main() {
  test('recognizes forbidden constructor, qualified, and helper calls', () {
    expect(
        _violations('final message = SnackBar (content: child);'), isNotEmpty);
    expect(
      _violations('''
        material.ScaffoldMessenger.of(context)
            .showSnackBar (const material.SnackBar(content: child));
      '''),
      isNotEmpty,
    );
    expect(
        _violations('Fluttertoast . showToast(message: value);'), isNotEmpty);
    expect(_violations('showToast ("Saved");'), isNotEmpty);
    expect(
      _violations(
          'final message = "\${ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: child))}";'),
      isNotEmpty,
    );
    expect(
      _violations(r'''final message = "\${SnackBar(content: child)}";'''),
      isEmpty,
    );
    expect(
      _violations(r'''final message = r'SnackBar(content: child)';'''),
      isEmpty,
    );
    expect(
      _violations(r'''final message = "${r'} SnackBar(content: child)'}";'''),
      isEmpty,
    );
  });

  test('notification policy catches direct inbox and surface bypasses', () {
    expect(
      _notificationPolicyViolations(
        '/lib/pages/feature.dart',
        'ref.read(notificationInboxProvider.notifier).add(payload);',
      ),
      isNotEmpty,
    );
    expect(
      _notificationPolicyViolations(
        '/lib/pages/feature.dart',
        'NotificationFlowOverlay(navigatorKey: key);',
      ),
      isNotEmpty,
    );
    expect(
      _notificationPolicyViolations(
        '/lib/pages/feature.dart',
        'InAppNotificationBanner(title: title);',
      ),
      isNotEmpty,
    );
    expect(
      _notificationPolicyViolations(
        '/lib/application.dart',
        'ref.read(notificationInboxProvider.notifier).add(payload);',
      ),
      isEmpty,
    );
  });

  test('ignores comments and string literals while scanning first-party Dart',
      () {
    expect(
      _violations('''
        // SnackBar(content: oldExample);
        /* Toast.show("legacy"); */
        final documentation = "ScaffoldMessenger.of(context).showSnackBar(x)";
        IslandFeedback.showText(context, "Saved");
      '''),
      isEmpty,
    );

    final repository = Directory.current;
    final roots = [
      Directory('${repository.path}/lib'),
      Directory('${repository.path}/packages/streaming_markdown'),
    ];
    final violations = <String>[];
    for (final root in roots) {
      if (!root.existsSync()) continue;
      for (final entity in root.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final found = _violations(entity.readAsStringSync());
        violations.addAll(found.map((rule) => '${entity.path}: $rule'));
        violations.addAll(
          _notificationPolicyViolations(
            entity.path,
            entity.readAsStringSync(),
          ).map((rule) => '${entity.path}: $rule'),
        );
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
