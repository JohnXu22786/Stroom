import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../services/claude_web.dart';

String? claudeLoginCookie(Map<Object?, Object?>? fields) {
  if (fields == null || fields.length != 2) return null;
  final key = fields['sessionKey'];
  final org = fields['lastActiveOrg'];
  if (key is! String || org is! String || key.length > 8100 ||
      RegExp(r'[^!-~]|;').hasMatch(key) || org.length != 36) return null;
  return claudeWebSession('sessionKey=$key; lastActiveOrg=$org')?.cookie;
}

class ClaudeLoginPage extends StatefulWidget {
  final ValueChanged<String> onImport;
  @visibleForTesting
  final Widget Function(ValueChanged<int>)? testView;
  const ClaudeLoginPage({super.key, required this.onImport, this.testView});

  @override
  State<ClaudeLoginPage> createState() => _ClaudeLoginPageState();
}

class _ClaudeLoginPageState extends State<ClaudeLoginPage> {
  static const _type = 'stroom/claude-login';
  MethodChannel? _channel;
  bool _busy = false;
  bool _failed = false;

  String _host = '';
  bool _ready = false;

  Future<void> _created(int id) async {
    if (!mounted) return;
    _channel?.setMethodCallHandler(null);
    final channel = MethodChannel('$_type/$id');
    _channel = channel;
    _ready = false;
    void update(Object? data) {
      if (!mounted || channel != _channel || data is! Map) return;
      setState(() {
        _host = data['host'] is String ? data['host'] as String : '';
        _ready = _host == 'claude.ai' && data['ready'] == true;
      });
    }
    channel.setMethodCallHandler((call) async {
      if (call.method == 'location') update(call.arguments);
    });
    try {
      update(await channel.invokeMethod<Object?>('observe'));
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
    String? cookie;
    try {
      cookie = claudeLoginCookie(await channel.invokeMapMethod<Object?, Object?>('import'));
    } on Exception {
      // Never show platform errors containing session data.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = cookie == null;
    });
    if (!_ready || cookie == null || channel != _channel || ModalRoute.of(context)?.isCurrent != true) return;
    widget.onImport(cookie);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_host.isEmpty ? strings?.llmRouteSignIn ?? 'Sign in' : _host,
          textDirection: TextDirection.ltr, overflow: TextOverflow.ellipsis)),
      body: SafeArea(child: widget.testView?.call(_created) ?? (Platform.isIOS
          ? UiKitView(viewType: _type, onPlatformViewCreated: _created)
          : AppKitView(viewType: _type, onPlatformViewCreated: _created))),
      bottomNavigationBar: SafeArea(child: Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          onPressed: !_ready || _busy ? null : _import,
          icon: Icon(_failed ? Icons.refresh : Icons.login),
          label: Text('${_failed ? strings?.actionRetry ?? 'Retry' : strings?.llmRouteImport ?? 'Import'} · claude.ai Cookie'),
        ),
      )),
    );
  }
}
