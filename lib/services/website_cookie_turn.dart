import 'dart:io';

import 'package:dio/dio.dart';

/// Private to one native conversation turn. Provider adapters may clone Dio
/// and reuse the original header across multiple requests in the same turn.
class WebsiteCookieTurn extends Interceptor {
  WebsiteCookieTurn(this.origin, this.initial);

  final String origin;
  final String initial;
  late final _fields = initial.split(RegExp(r'; ?'));
  final temporary = <String>{};
  final _expires = <String, DateTime>{};
  bool revoked = false;
  Map<String, int> get deadlines => {
    for (final entry in _expires.entries)
      entry.key: entry.value.millisecondsSinceEpoch,
  };
  bool get touched => revoked || _expires.isNotEmpty || temporary.isNotEmpty || current != initial;

  static const allowed = {
    'claude.ai': {'sessionKey'},
    'gemini.google.com': {'__Secure-1PSID', '__Secure-1PSIDTS'},
    'grok.com': {'sso', 'sso-rw'},
    'www.perplexity.ai': {'__Secure-next-auth.session-token'},
    'www.poe.com': {'p-b'},
    'arena.ai': {'arena-auth-prod-v1'},
    'zenmux.ai': {'ctoken'},
    'app.blackbox.ai': {'__Secure-next-auth.session-token', 'next-auth.session-token'},
    'app.notion.com': {'token_v2'},
  };

  String get current => _fields.join(initial.contains('; ') ? '; ' : ';');

  // Some account records also contain routing or validation fields. Only
  // compare and replace the portion the provider sends as a Cookie header.
  String _header(String value) {
    if (origin == 'https://claude.ai') return value.split(RegExp(r'; ?')).join('; ');
    if (origin != 'https://app.blackbox.ai' && origin != 'https://app.notion.com') {
      return value;
    }
    final names = allowed[Uri.parse(origin).host]!;
    return value.split(RegExp(r'; ?')).where((pair) =>
        names.contains(pair.split('=').first)).join('; ');
  }

  String get requestCookie => _header(current);
  bool _matches(RequestOptions options) => options.uri.origin == origin &&
      options.uri.userInfo.isEmpty && !options.followRedirects &&
      options.headers['Cookie'] == _header(initial);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_matches(options)) {
      if (_expires.values.any((date) => !date.isAfter(DateTime.now()))) {
        revoked = true;
      }
      if (revoked) {
        handler.reject(DioException(requestOptions: options));
        return;
      }
      options.headers['Cookie'] = requestCookie;
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final request = response.requestOptions;
    final status = response.statusCode ?? 0;
    if (status >= 200 && status < 300 && !request.followRedirects &&
        response.redirects.isEmpty && request.uri.origin == origin &&
        request.uri.userInfo.isEmpty && request.headers['Cookie'] == requestCookie) {
      absorbResponse(request.uri, response.headers['set-cookie'] ?? const <String>[]);
    }
    handler.next(response);
  }

  void absorbResponse(Uri uri, List<String> lines) {
    if (origin == 'https://www.perplexity.ai' && _fields.length > 1) {
      // Never combine chunks from two generations. Retain the old session
      // if a response supplies only part of the replacement.
      final candidate = WebsiteCookieTurn(origin, current);
      final expected = _fields.map((pair) => pair.split('=').first).toSet();
      var ambiguous = false;
      for (final line in lines) {
        final name = line.split('=').first.trim();
        if (name.startsWith('__Secure-next-auth.session-token') &&
            !expected.remove(name)) {
          // Continue checking for valid deletions of existing chunks.
          ambiguous = true;
        }
        candidate.absorb(uri, line);
      }
      if (candidate.revoked) {
        revoked = true;
        return;
      }
      if (ambiguous || expected.isNotEmpty) return;
      if (candidate.temporary.length != _fields.length &&
          candidate._expires.length != _fields.length) return;
      _fields.setAll(0, candidate._fields);
      temporary..clear()..addAll(candidate.temporary);
      _expires..clear()..addAll(candidate._expires);
      return;
    }
    for (final line in lines) {
      absorb(uri, line);
    }
  }

  void absorb(Uri uri, String line) {
    if (uri.origin != origin || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
        line.length > 8192 || RegExp(r'[\r\n]').hasMatch(line)) return;
    try {
      final cookie = Cookie.fromSetCookieValue(line);
      final domain = cookie.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
      if (cookie.path != '/' || domain != null && domain != uri.host &&
          !(uri.host == 'gemini.google.com' && domain == 'google.com') &&
          !(uri.host == 'www.perplexity.ai' && domain == 'perplexity.ai') &&
          !(uri.host == 'app.notion.com' && domain == 'notion.com') &&
          !(uri.host == 'app.blackbox.ai' && domain == 'blackbox.ai') &&
          !(uri.host == 'www.poe.com' && domain == 'poe.com')) return;
      final name = cookie.name;
      final chunk = uri.host == 'www.perplexity.ai' &&
          RegExp(r'^__Secure-next-auth\.session-token\.[0-9]+$').hasMatch(name);
      // These adapters forward the supplied header unchanged. With one
      // field, its name is unambiguous even when the site changes naming.
      final single = _fields.length == 1 && const {
        'conol.ai', 'yuanbao.tencent.com', 'huggingface.co', 't3.chat',
        'v0.dev', 'hyperagent.com', 'notrack.ai',
      }.contains(uri.host);
      if (!single && !chunk && allowed[uri.host]?.contains(name) != true) return;
      if ((name.startsWith('__Secure-') || name.startsWith('__Host-')) &&
          !cookie.secure || name.startsWith('__Host-') && domain != null ||
          RegExp(r';\s*Partitioned(?:;|$)', caseSensitive: false).hasMatch(line)) return;
      final index = _fields.indexWhere((pair) => pair.startsWith('$name='));
      if (index < 0) return;
      final now = DateTime.now().toUtc();
      final age = cookie.maxAge;
      final until = age == null ? cookie.expires :
          now.add(Duration(seconds: age.clamp(0, 34560000).toInt()));
      if (until != null && !until.isAfter(now) || cookie.value.isEmpty) {
        revoked = true;
        return;
      }
      if (!RegExp(r'^[!#-+\--:<-\[\]-~]+$').hasMatch(cookie.value)) return;
      final pair = '$name=${cookie.value}';
      if (current.length - _fields[index].length + pair.length > 8192) return;
      _fields[index] = pair;
      if (until == null) {
        temporary.add(name);
        _expires.remove(name);
      } else {
        temporary.remove(name);
        _expires[name] = until;
      }
    } catch (_) {
      // Ignore malformed response cookies without logging their values.
    }
  }
}
