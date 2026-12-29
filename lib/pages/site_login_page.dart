import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../services/arena_web.dart';
import '../services/claude_web.dart';
import '../services/gemini_web.dart';
import '../services/grok_web_chat.dart';
import '../services/perplexity_web_chat.dart';

String? blackboxLoginDraft(String session, String validation) {
  if (validation.isEmpty || RegExp(r'[^!-~]|;').hasMatch(validation)) return null;
  final draft = '$session; validated=$validation';
  return draft.length <= 8192 ? draft : null;
}

String? siteLoginCookie(String host, Map<Object?, Object?>? fields) {
  if (fields == null || fields.isEmpty) return null;
  final parts = <String>[];
  for (final entry in fields.entries) {
    final name = entry.key;
    final value = entry.value;
    if (name is! String || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(name) ||
        value is! String || value.isEmpty || RegExp(r'[^!-~]|;').hasMatch(value)) return null;
    parts.add('$name=$value');
  }
  final cookie = parts.join('; ');
  if (cookie.length > 8192) return null;
  final valid = switch (host) {
    'claude.ai' => claudeWebSession(cookie) != null,
    'gemini.google.com' => geminiCookie(cookie),
    'grok.com' => validGrokCookie(cookie),
    'arena.ai' => arenaCookie(cookie),
    'www.poe.com' => fields.length == 1 && fields.containsKey('p-b'),
    'www.perplexity.ai' => validPerplexityCookie(cookie),
    'zenmux.ai' => fields.length == 1 && fields.containsKey('ctoken'),
    'v0.dev' => fields.length == 1 && fields.containsKey('__vercel_session'),
    'conol.ai' => fields.length == 1 && fields.containsKey('__Secure-better-auth.session_token'),
    'yuanbao.tencent.com' => fields.length == 2 &&
        fields.containsKey('hy_user') && fields.containsKey('hy_token'),
    'app.blackbox.ai' => fields.length == 1 &&
        (fields.containsKey('__Secure-next-auth.session-token') || fields.containsKey('next-auth.session-token')),
    'notrack.ai' => fields.length == 3 && fields.containsKey('uid') &&
        fields.containsKey('si_usr_id') && fields.containsKey('si_ses_id'),
    _ => false,
  };
  if (!valid) return null;
  if (host == 'yuanbao.tencent.com') {
    final value = 'hy_source=web; hy_user=${fields['hy_user']}; hy_token=${fields['hy_token']}';
    return value.length <= 8192 ? value : null;
  }
  return cookie;
}

Future<bool> supportsAndroidSiteLogin() async {
  try {
    return await const MethodChannel('stroom/site-login').invokeMethod<bool>('supported') == true;
  } on Exception {
    return false;
  }
}

Future<bool?> confirmGeminiScope(BuildContext context) {
  final strings = AppLocalizations.of(context);
  return showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('Gemini'),
      content: Text(strings?.llmGeminiCookieScope ??
          'These cookies may also grant access to other Google services. Stroom sends them only to gemini.google.com.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel)),
        FilledButton(onPressed: () => Navigator.pop(dialog, true),
            child: Text(strings?.llmRouteImport ?? 'Import')),
      ],
    ),
  );
}

Future<String?> requestBlackboxValidation(BuildContext context) {
  var input = '';
  return showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('Blackbox'),
      content: TextField(
        obscureText: true, enableSuggestions: false, autocorrect: false,
        decoration: const InputDecoration(labelText: 'validated'),
        onChanged: (value) => input = value,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel)),
        FilledButton(onPressed: () => Navigator.pop(dialog, input),
            child: Text(AppLocalizations.of(dialog)?.llmRouteImport ?? 'Import')),
      ],
    ),
  );
}

typedef SiteDraft = ({String cookie, Map<String, int> deadlines});

SiteDraft? parseSiteDraft(String host, Map<Object?, Object?>? reply, {String? validation}) {
  String? cookie;
  final deadlines = <String, int>{};
  final fields = reply?['fields'];
  final expiry = reply?['deadlines'];
  if (fields is Map<Object?, Object?> && expiry is Map) {
    for (final entry in expiry.entries) {
      final name = entry.key;
      final end = entry.value;
      if (name is! String || !fields.containsKey(name) || end is! int ||
          end <= DateTime.now().millisecondsSinceEpoch) return null;
      deadlines[name] = end;
    }
    cookie = siteLoginCookie(host, fields);
    if (validation != null && cookie != null) {
      cookie = blackboxLoginDraft(cookie, validation);
    }
  }
  if (cookie == null || (host == 'app.blackbox.ai' && validation == null)) return null;
  return (cookie: cookie, deadlines: Map<String, int>.unmodifiable(deadlines));
}

class SiteLoginPage extends StatefulWidget {
  final String host;
  final String? reconnectName;
  final void Function(String, Map<String, int>) onImport;
  @visibleForTesting
  final Widget Function(ValueChanged<int>)? testView;
  const SiteLoginPage({super.key, required this.host, required this.onImport, this.testView, this.reconnectName});

  @override
  State<SiteLoginPage> createState() => _SiteLoginPageState();
}

class _SiteLoginPageState extends State<SiteLoginPage> {
  String get _type => 'stroom/site-login/${widget.host}';
  MethodChannel? _channel;
  bool _busy = false;
  bool _failed = false;

  String _host = '';
  bool _ready = false;
  bool _unavailable = false;
  int _navigation = 0;

  Future<void> _created(int id) async {
    if (!mounted) return;
    _channel?.setMethodCallHandler(null);
    final channel = MethodChannel('$_type/$id');
    _channel = channel;
    _ready = false;
    void update(Object? data) {
      if (!mounted || channel != _channel || data is! Map) return;
      setState(() {
        _navigation++;
        _unavailable = data['unavailable'] == true;
        _host = data['host'] is String ? data['host'] as String : '';
        _ready = _host == widget.host && data['ready'] == true;
      });
    }
    channel.setMethodCallHandler((call) async {
      if (call.method == 'location') update(call.arguments);
    });
    try {
      final before = _navigation;
      final initial = await channel.invokeMethod<Object?>('observe');
      if (before == _navigation) update(initial);
    } on Exception {
      update(const {'host': '', 'ready': false});
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _import() async {
    final channel = _channel;
    if (!_ready || _busy || channel == null) return;
    setState(() => _busy = true);
    final navigation = _navigation;
    bool current() => mounted && navigation == _navigation && _ready &&
        channel == _channel && ModalRoute.of(context)?.isCurrent == true;
    if (widget.host == 'gemini.google.com') {
      final confirmed = await confirmGeminiScope(context);
      if (!mounted) return;
      if (!current() || confirmed != true) {
        setState(() => _busy = false);
        return;
      }
    }
    String? validation;
    if (widget.host == 'app.blackbox.ai') {
      validation = await requestBlackboxValidation(context);
      if (!mounted) return;
      if (validation == null || !current()) {
        setState(() => _busy = false);
        return;
      }
    }
    SiteDraft? draft;
    try {
      final reply = await channel.invokeMapMethod<Object?, Object?>('import');
      draft = parseSiteDraft(widget.host, reply, validation: validation);
    } on Exception {
      // Never show platform errors containing session data.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = draft == null;
    });
    if (!current() || draft == null) return;
    widget.onImport(draft.cookie, draft.deadlines);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final name = widget.reconnectName;
    final action = _failed ? strings?.actionRetry ?? 'Retry'
        : name == null ? strings?.llmRouteImport ?? 'Import'
        : strings?.llmReauthorize ?? 'Reauthorize';
    return Scaffold(
      appBar: AppBar(title: Text(_host.isEmpty ? strings?.llmRouteSignIn ?? 'Sign in' : _host,
          textDirection: TextDirection.ltr, overflow: TextOverflow.ellipsis)),
      body: SafeArea(child: _unavailable
          ? Center(child: TextButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back),
              label: Text(MaterialLocalizations.of(context).backButtonTooltip),
            ))
          : widget.testView?.call(_created) ?? (Platform.isAndroid
          ? AndroidView(viewType: _type, onPlatformViewCreated: _created)
          : Platform.isIOS
          ? UiKitView(viewType: _type, onPlatformViewCreated: _created)
          : AppKitView(viewType: _type, onPlatformViewCreated: _created))),
      bottomNavigationBar: SafeArea(child: Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          onPressed: !_ready || _busy ? null : _import,
          icon: Icon(_failed ? Icons.refresh : Icons.login),
          label: Text(name == null ? '$action · ${widget.host} Cookie'
              : '$action · $name\n${widget.host} Cookie', textAlign: TextAlign.center),
        ),
      )),
    );
  }
}
