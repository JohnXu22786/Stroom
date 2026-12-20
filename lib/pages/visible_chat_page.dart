import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:uuid/uuid.dart';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/account_browser.dart';
import '../services/visible_chat.dart';

VisibleChat browserChat(GlobalKey<NavigatorState> key) {
  bool active = false;
  return (site, accountId, accountName, prompt, token) async {
    final navigator = key.currentState;
    if (active || navigator == null || token.isCancelled) return null;
    active = true;
    try {
      final route = MaterialPageRoute<String>(
        builder: (_) => VisibleChatPage(
          accountId: accountId,
          accountName: accountName,
          turn: VisibleTurn(prompt, const Uuid().v4(), site: site),
        ),
      );
      token.whenCancel.then((_) {
        if (route.isActive) navigator.removeRoute(route);
      });
      return await navigator.push(route);
    } finally {
      active = false;
    }
  };
}

class VisibleChatPage extends StatefulWidget {
  final VisibleTurn turn;
  final String accountId;
  final String accountName;
  @visibleForTesting
  final Future<Object?> Function(String)? evaluate;
  const VisibleChatPage({super.key, required this.turn, required this.accountId, required this.accountName, this.evaluate});
  @override
  State<VisibleChatPage> createState() => _VisibleChatPageState();
}

String foregroundProfileKey(String site, String accountId) =>
    sha256.convert(utf8.encode(jsonEncode([site, accountId]))).toString();

class _VisibleChatPageState extends State<VisibleChatPage> {
  InAppWebViewController? controller;
  bool filled = false, busy = false, failed = false;
  Timer? timer;
  bool external = false;
  String pasted = '';
  WebViewEnvironment? environment;
  bool initializing = false, profileFailed = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows && widget.evaluate == null) {
      initializing = true;
      timer = Timer(const Duration(seconds: 15), () {
        if (mounted && initializing && !external) setState(() {
          initializing = false;
          profileFailed = true;
        });
      });
      unawaited(_prepareProfile());
    }
  }

  Future<void> _prepareProfile() async {
    try {
      final root = await getApplicationSupportDirectory();
      if (!mounted || external || profileFailed) return;
      final folder = path.join(root.path, 'foreground-profiles',
          foregroundProfileKey(widget.turn.site, widget.accountId));
      final created = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(userDataFolder: folder),
      );
      timer?.cancel();
      if (!mounted || external || profileFailed) {
        await created.dispose();
        return;
      }
      setState(() {
        environment = created;
        initializing = false;
      });
    } catch (_) {
      if (mounted && !external) setState(() {
        initializing = false;
        profileFailed = true;
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    unawaited(environment?.dispose());
    super.dispose();
  }

  bool sendAttempted = false;
  bool sent = false;

  Future<void> act({bool automatic = false, bool send = false}) async {
    if (busy || ModalRoute.of(context)?.isCurrent != true) return;
    if (send && (!filled || sendAttempted)) return;
    if (automatic && widget.turn.manual && (failed || pasted.trim().isNotEmpty)) return;
    if (widget.turn.manual && filled && pasted.trim().isNotEmpty) {
      final reply = widget.turn.reply(pasted);
      if (reply != null) Navigator.pop(context, reply);
      return;
    }
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      if (send) sendAttempted = true;
      final source = send ? widget.turn.sendDraft : filled
          ? widget.turn.answerScript(allowSelection: !automatic)
          : widget.turn.fill;
      final value =
          await (widget.evaluate?.call(source) ??
              controller?.evaluateJavascript(source: source));
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (!filled || send) {
        if (send) {
          sent = value == true;
        } else {
          filled = value == true;
        }
        failed = send ? !sent : !filled;
        if (sent || (filled && !widget.turn.manual)) {
          timer = Timer.periodic(const Duration(seconds: 1), (t) {
            if (t.tick >= 300) {
              t.cancel();
              return;
            }
            unawaited(act(automatic: true));
          });
        }
        return;
      }
      final reply = widget.turn.reply(value);
      if (reply != null) {
        timer?.cancel();
        Navigator.pop(context, reply);
      } else if (!automatic) {
        failed = true;
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted)
        setState(() {
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final identity = Text(
      zh ? '请核对网页登录账号。Stroom 账号为 ${widget.accountName}' : 'Check the website login. Stroom account: ${widget.accountName}',
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall,
    );
    if (external ||
        (widget.evaluate == null &&
            !hasAccountWebView(defaultTargetPlatform))) {
      final turn = widget.turn;
      final reply = pasted.trim();
      return Scaffold(
        appBar: AppBar(title: Text(turn.title)),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              identity,
              Text(
                zh ? '手动复制所需的对话内容，到网站发送，再粘贴回答。' : 'Copy the context you want to share, send it on the website, then paste the answer.',
              ),
              const SizedBox(height: 12),
              SelectableText(turn.prompt),
              OutlinedButton(
                onPressed: () async {
                  try {
                    if (await launchUrl(
                      Uri.parse(turn.origin),
                      mode: LaunchMode.externalApplication,
                    ))
                      return;
                  } catch (_) {}
                  if (mounted) setState(() => failed = true);
                },
                child: Text(zh ? '打开网站' : 'Open website'),
              ),
              if (failed) SelectableText(turn.origin),
              TextField(
                minLines: 2,
                maxLines: 5,
                onChanged: (v) => setState(() => pasted = v),
                decoration: InputDecoration(
                  labelText: zh ? '粘贴回答' : 'Paste answer',
                ),
              ),
              FilledButton(
                onPressed: reply.isEmpty || reply == turn.prompt.trim()
                    ? null
                    : () => Navigator.pop(context, reply),
                child: Text(zh ? '取回回答' : 'Import answer'),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.turn.title),
        actions: [
          if (!widget.turn.codex && !filled && !busy)
            IconButton(
              tooltip: zh ? '改用外部浏览器' : 'Use external browser',
              icon: const Icon(Icons.open_in_new),
              onPressed: () => setState(() {
                external = true;
                failed = false;
              }),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: identity),
            Expanded(
              child: widget.evaluate != null
                  ? const SizedBox()
                  : initializing
                  ? const Center(child: CircularProgressIndicator())
                  : profileFailed
                  ? Center(child: Text(zh ? '无法打开独立浏览器，请返回后重试。' : 'Could not open the account browser. Go back and retry.'))
                  : InAppWebView(
                      webViewEnvironment: environment,
                      initialUrlRequest: URLRequest(
                        url: WebUri(widget.turn.origin),
                      ),
                      onWebViewCreated: (c) => controller = c,
                    ),
            ),
            if (!initializing && !profileFailed) Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      if (widget.turn.codex && !filled)
                        Text(
                          zh ? '请打开模型菜单，选择推理强度并保持滑块可见。' : 'Open the model menu, select reasoning effort and keep the slider visible.',
                        ),
                      Text(
                        widget.turn.manual && !sent
                            ? (filled
                                  ? (zh
                                        ? '确认发送或在网页发送。若未自动返回，请选中回答并取回。'
                                        : 'Confirm or send on the site. If needed, select the answer and import it.')
                                  : (zh
                                        ? '在新对话中填入含上下文的草稿。如未识别输入框，请先点选空白聊天框。'
                                        : 'Fill a new chat with the conversation context. If needed, focus the empty chat box first.'))
                            : filled
                            ? (zh
                                  ? '回答完成后将自动返回。若草稿未发送，可在网页中发送原文。'
                                  : 'Completed answers return automatically. If the draft remains, send it unchanged.')
                            : (zh
                                  ? '确认当前账号，打开空白新对话。填入内容包含对话上下文。'
                                  : 'Check the current account and open a new chat. The draft includes conversation context.'),
                      ),
                      if (failed)
                        Text(
                          zh
                              ? '页面尚未就绪或对话不匹配。'
                              : 'Page not ready or conversation mismatch.',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      if (widget.turn.manual && filled && !sendAttempted && !failed)
                        OutlinedButton(
                          onPressed: busy ? null : () => act(send: true),
                          child: Text(zh ? '确认并发送' : 'Confirm and send'),
                        ),
                      if (failed && filled && widget.turn.manual)
                        TextField(
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: zh ? '粘贴回答' : 'Paste answer',
                          ),
                          onChanged: (text) => pasted = text,
                        ),
                      FilledButton(
                        onPressed: busy ? null : act,
                        child: Text(
                          filled
                              ? (zh ? '取回回答' : 'Import answer')
                              : widget.turn.manual
                              ? (zh ? '填入提问' : 'Fill draft')
                              : (zh ? '确认并发送' : 'Confirm and send'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
