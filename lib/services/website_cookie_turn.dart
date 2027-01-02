import 'dart:io';

import 'package:dio/dio.dart';

import 'perplexity_web_chat.dart' show validPerplexityCookie;

/// Private to one native conversation turn. Provider adapters may clone Dio
/// and reuse the original header across multiple requests in the same turn.
class WebsiteCookieTurn extends Interceptor {
  WebsiteCookieTurn(this.origin, this.initial);

  // Compare request creation with successful rotations in this isolate.
  static int _sequence = 0;
  final int started = ++_sequence;
  static int get latestStarted => _sequence;

  final String origin;
  final String initial;
  late final _fields = initial.split(RegExp(r'; ?')).toList();
  final temporary = <String>{};
  final _expires = <String, DateTime>{};
  bool revoked = false;
  Map<String, int> get deadlines => {
        for (final entry in _expires.entries)
          entry.key: entry.value.millisecondsSinceEpoch,
      };
  bool get touched =>
      revoked ||
      _expires.isNotEmpty ||
      temporary.isNotEmpty ||
      current != initial;

  static const allowed = {
    'claude.ai': {'sessionKey'},
    'gemini.google.com': {'__Secure-1PSID', '__Secure-1PSIDTS'},
    'grok.com': {'sso', 'sso-rw'},
    'www.perplexity.ai': {'__Secure-next-auth.session-token'},
    'www.poe.com': {'p-b'},
    'arena.ai': {'arena-auth-prod-v1'},
    'zenmux.ai': {'ctoken'},
    'v0.dev': {'__vercel_session'},
    'yuanbao.tencent.com': {'hy_token'},
    'notrack.ai': {'si_ses_id'},
    'app.blackbox.ai': {
      '__Secure-next-auth.session-token',
      'next-auth.session-token'
    },
    'app.notion.com': {'token_v2'},
  };

  String get current => _fields.join(initial.contains('; ') ? '; ' : ';');

  // Some account records also contain routing or validation fields. Only
  // compare and replace the portion the provider sends as a Cookie header.
  String _header(String value) {
    if (origin == 'https://claude.ai')
      return value.split(RegExp(r'; ?')).join('; ');
    if (origin != 'https://app.blackbox.ai' &&
        origin != 'https://app.notion.com') {
      return value;
    }
    final names = allowed[Uri.parse(origin).host]!;
    return value
        .split(RegExp(r'; ?'))
        .where((pair) => names.contains(pair.split('=').first))
        .join('; ');
  }

  String get requestCookie => _header(current);

  // A partial login can cause the homepage to issue an anonymous session.
  String homepageCookie(Map<String, int> deadlines) {
    final fields = requestCookie.split(';').map((s) => s.trim()).toList();
    final eligible =
        fields.where((pair) => deadlines.containsKey(pair.split('=').first));
    if (fields.length == 1) {
      final name = fields.single.split('=').first;
      if (origin == 'https://yuanbao.tencent.com' &&
              const {'hy_user', 'hy_token', 'hy_source'}.contains(name) ||
          origin == 'https://notrack.ai' &&
              const {'uid', 'si_usr_id', 'si_ses_id'}.contains(name)) return '';
    } else {
      final requiredNames = switch (origin) {
        'https://yuanbao.tencent.com' => const {'hy_user', 'hy_token'},
        'https://notrack.ai' => const {'uid', 'si_usr_id', 'si_ses_id'},
        'https://www.perplexity.ai' =>
          fields.map((pair) => pair.split('=').first).toSet(),
        _ => const <String>{},
      };
      final sent = eligible.map((pair) => pair.split('=').first).toSet();
      if (!sent.containsAll(requiredNames)) return '';
    }
    return eligible.join('; ');
  }

  bool _matches(RequestOptions options) =>
      options.uri.origin == origin &&
      options.uri.userInfo.isEmpty &&
      !options.followRedirects &&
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
    if (status >= 200 &&
        status < 300 &&
        !request.followRedirects &&
        response.redirects.isEmpty &&
        request.uri.origin == origin &&
        request.uri.userInfo.isEmpty &&
        request.headers['Cookie'] == requestCookie) {
      absorbResponse(
          request.uri, response.headers['set-cookie'] ?? const <String>[]);
    }
    handler.next(response);
  }

  void absorbResponse(Uri uri, List<String> lines) {
    if (origin == 'https://www.perplexity.ai') {
      const key = '__Secure-next-auth.session-token';
      final existing = _fields.map((pair) => pair.split('=').first).toSet();
      final seen = <String>{};
      final deleted = <String>{};
      final replacements = <String, WebsiteCookieTurn>{};
      var ambiguous = false;
      for (final line in lines) {
        final name = line.split('=').first.trim();
        if (!name.startsWith(key)) continue;
        if (!seen.add(name)) ambiguous = true;
        final part = WebsiteCookieTurn(origin, '$name=placeholder')
          ..absorb(uri, line);
        if (part.revoked) {
          if (existing.contains(name)) deleted.add(name);
        } else if (part.touched) {
          replacements[name] = part;
        } else {
          ambiguous = true;
        }
      }
      // Every prior field must be replaced or explicitly retired.
      final complete = existing.every(
          (name) => replacements.containsKey(name) || deleted.contains(name));
      final ordered = [
        for (var i = 0; i < replacements.length; i++)
          replacements[replacements.length == 1 ? key : '$key.$i']
      ];
      final parts = ordered.whereType<WebsiteCookieTurn>().toList();
      final values = parts.map((part) => part.current).toList();
      if (ambiguous ||
          !complete ||
          parts.length != replacements.length ||
          !validPerplexityCookie(values.join('; ')) ||
          !(parts.every((p) => p.temporary.isNotEmpty) ||
              parts.every((p) => p._expires.isNotEmpty))) {
        if (deleted.isNotEmpty) revoked = true;
        return;
      }
      _fields
        ..clear()
        ..addAll(values);
      temporary.clear();
      _expires.clear();
      for (final part in parts) {
        temporary.addAll(part.temporary);
        _expires.addAll(part._expires);
      }
      return;
    }
    if (_fields.length > 1 &&
        (origin == 'https://yuanbao.tencent.com' ||
            origin == 'https://notrack.ai')) {
      final yuanbao = origin == 'https://yuanbao.tencent.com';
      final identity = yuanbao ? const {'hy_user'} : const {'uid', 'si_usr_id'};
      final session = yuanbao ? 'hy_token' : 'si_ses_id';
      final names = _fields.map((pair) => pair.split('=').first).toSet();
      if (!names.containsAll(identity) || !names.contains(session)) return;
      final seen = <String>{};
      for (final line in lines) {
        final pair = line.split(';').first.trim();
        final key = pair.split('=').first.trim();
        if (identity.contains(key) && !_fields.contains(pair)) return;
        if ((key == session || identity.contains(key)) && !seen.add(key))
          return;
      }
      for (final line in lines) {
        _absorb(uri, line, identity);
      }
      return;
    }
    for (final line in lines) {
      absorb(uri, line);
    }
  }

  void absorb(Uri uri, String line) => _absorb(uri, line, const {});

  void _absorb(Uri uri, String line, Set<String> stableNames) {
    if (uri.origin != origin ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        line.length > 8192 ||
        RegExp(r'[\r\n]').hasMatch(line)) return;
    try {
      final cookie = Cookie.fromSetCookieValue(line);
      final domain =
          cookie.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
      if (cookie.path != '/' ||
          domain != null &&
              domain != uri.host &&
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
      final single = _fields.length == 1 &&
          const {
            'conol.ai',
            'yuanbao.tencent.com',
            'huggingface.co',
            't3.chat',
            'v0.dev',
            'hyperagent.com',
            'notrack.ai',
          }.contains(uri.host);
      // A stable identity can renew its lifetime only after whole-response checks.
      if (stableNames.contains(name)) {
        if (!cookie.secure || !_fields.contains('$name=${cookie.value}'))
          return;
      } else if (!single &&
          !chunk &&
          allowed[uri.host]?.contains(name) != true) {
        return;
      }
      if ((name.startsWith('__Secure-') || name.startsWith('__Host-')) &&
              !cookie.secure ||
          name.startsWith('__Host-') && domain != null ||
          RegExp(r';\s*Partitioned(?:;|$)', caseSensitive: false)
              .hasMatch(line)) return;
      final index = _fields.indexWhere((pair) => pair.startsWith('$name='));
      if (index < 0) return;
      final now = DateTime.now().toUtc();
      final age = cookie.maxAge;
      final until = age == null
          ? cookie.expires
          : now.add(Duration(seconds: age.clamp(0, 34560000).toInt()));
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
