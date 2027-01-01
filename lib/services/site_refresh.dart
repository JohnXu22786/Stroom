import 'dart:io';

import 'package:flutter/services.dart';

import 'website_cookie_turn.dart';

// Seed only a complete, known login. Browsers get session-only cookies, so a
// persistent deadline in the result must have come from the site itself.
Map<String, String>? refreshFields(String host, String header) {
  final allowed = WebsiteCookieTurn.allowed[host];
  if (allowed == null ||
      const {'app.notion.com', 'yuanbao.tencent.com', 'notrack.ai'}
          .contains(host)) return null;
  final fields = <String, String>{};
  for (final pair in header.split(RegExp(r'; ?'))) {
    final i = pair.indexOf('=');
    if (i <= 0) return null;
    final key = pair.substring(0, i);
    final value = pair.substring(i + 1);
    if (!allowed.contains(key) ||
        fields.containsKey(key) ||
        value.isEmpty ||
        RegExp(r'[^!-~]|[;,"\\]').hasMatch(value)) return null;
    fields[key] = value;
  }
  if (host == 'gemini.google.com' && !fields.containsKey('__Secure-1PSID'))
    return null;
  return fields;
}

bool applyBrowserRefresh(WebsiteCookieTurn turn, Map<String, String> sent,
    Map<Object?, Object?>? reply, Map<String, int> previous) {
  final fields = reply?['fields'];
  final dates = reply?['deadlines'];
  if (fields is! Map || dates is! Map || dates.isEmpty) return false;
  final now = DateTime.now().millisecondsSinceEpoch;
  final updates = <String>[];
  for (final key in sent.keys) {
    final value = fields[key];
    final end = dates[key];
    if (value is! String ||
        value.isEmpty ||
        RegExp(r'[^!-~]|[;,"\\]').hasMatch(value)) return false;
    if (end == null && value == sent[key]) continue;
    if (end is! int ||
        end > 253402300799999 ||
        end ~/ 1000 <= (previous[key] ?? now) ~/ 1000 ||
        end ~/ 1000 <= now ~/ 1000) return false;
    final expires =
        HttpDate.format(DateTime.fromMillisecondsSinceEpoch(end, isUtc: true));
    updates.add('$key=$value; Secure; Path=/; Expires=$expires');
  }
  if (updates.isEmpty) return false;
  turn.absorbResponse(Uri.parse('${turn.origin}/'), updates);
  return !turn.revoked &&
      updates.isNotEmpty &&
      turn.deadlines.length == updates.length;
}

Future<bool> refreshInSiteWindow(
    WebsiteCookieTurn turn, String header, Map<String, int> previous) async {
  final host = Uri.parse(turn.origin).host;
  final fields = refreshFields(host, header);
  if (fields == null) return false;
  Directory? folder;
  try {
    if (Platform.isWindows)
      folder = await Directory.systemTemp.createTemp('stroom-refresh-');
    final reply = await const MethodChannel('stroom/site-window')
        .invokeMapMethod<Object?, Object?>(
      'refresh',
      {
        'host': host,
        'fields': fields,
        if (folder != null) 'folder': folder.path
      },
    ).timeout(const Duration(seconds: 17));
    return applyBrowserRefresh(turn, fields, reply, previous);
  } catch (_) {
    return false;
  } finally {
    if (folder != null) {
      for (final delay in [0, 200, 800, 2000]) {
        if (delay > 0)
          await Future<void>.delayed(Duration(milliseconds: delay));
        try {
          await folder.delete(recursive: true);
          break;
        } on FileSystemException {
          // A closing WebView2 process can still hold this unique folder.
        }
      }
    }
  }
}
