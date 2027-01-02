import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../ai_gateway/ai_gateway_contracts.dart';

const claudeCliModels = ['sonnet', 'opus', 'haiku'];

/// Only the official native install location is used. Never resolve a command
/// from a restored account, project directory, or the caller's PATH.
class ClaudeCliService {
  final String? _testPath;
  const ClaudeCliService() : _testPath = null;
  @visibleForTesting
  const ClaudeCliService.forTesting(String executable) : _testPath = executable;

  static AiGatewayExecutionException _error([
    AiGatewayFailureKind kind = AiGatewayFailureKind.transportUnavailable,
  ]) =>
      AiGatewayExecutionException(kind: kind, code: 'claude_cli_${kind.name}');

  Stream<String> _run(
    List<String> args, {
    bool login = false,
    String? input,
    CancelToken? cancel,
    Future<void> Function()? onSent,
  }) async* {
    if (kIsWeb ||
        !(Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
      throw _error();
    }
    final home =
        Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
    if (home == null || !File(home).isAbsolute) throw _error();
    final path = _testPath ??
        '$home/.local/bin/claude${Platform.isWindows ? ".exe" : ""}';
    final directory = await Directory.systemTemp.createTemp('stroom-claude-');
    Process? child;
    Timer? timer;
    try {
      if (cancel?.isCancelled == true) {
        throw _error(AiGatewayFailureKind.cancelled);
      }
      final process = child = await Process.start(
        path,
        [
          '--safe-mode',
          '--setting-sources',
          '',
          '--settings',
          '{"disableAllHooks":true}',
          ...args,
        ],
        workingDirectory: directory.path,
        includeParentEnvironment: false,
        environment: {
          if (login && Platform.isLinux) ...{
            'PATH': '/usr/bin:/bin',
            for (final key in [
              'DISPLAY',
              'WAYLAND_DISPLAY',
              'XDG_RUNTIME_DIR',
              'DBUS_SESSION_BUS_ADDRESS',
              'XAUTHORITY',
            ])
              if (Platform.environment[key] != null)
                key: Platform.environment[key]!,
          },
          for (final key in [
            'HOME',
            'USERPROFILE',
            'SystemRoot',
            'APPDATA',
            'LOCALAPPDATA',
            'TEMP',
            'TMP',
            'LANG',
          ])
            if (Platform.environment[key] != null)
              key: Platform.environment[key]!,
          'CLAUDE_CODE_SAFE_MODE': '1',
          'DISABLE_AUTOUPDATER': '1',
        },
      );
      unawaited(process.stderr.drain<void>());
      void stop() => child?.kill(
            Platform.isWindows ? ProcessSignal.sigterm : ProcessSignal.sigkill,
          );
      timer = Timer(
        input == null && !login
            ? const Duration(seconds: 15)
            : const Duration(minutes: 5),
        stop,
      );
      unawaited(cancel?.whenCancel.then((_) => stop()));
      if (input != null) {
        if (cancel?.isCancelled == true) {
          throw _error(AiGatewayFailureKind.cancelled);
        }
        process.stdin.add(utf8.encode(input));
        await onSent?.call();
      }
      await process.stdin.close();
      yield* process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      final code = await process.exitCode;
      if (cancel?.isCancelled == true) {
        throw _error(AiGatewayFailureKind.cancelled);
      }
      if (code != 0) throw _error();
    } on AiGatewayExecutionException {
      rethrow;
    } catch (_) {
      throw _error(
        cancel?.isCancelled == true
            ? AiGatewayFailureKind.cancelled
            : AiGatewayFailureKind.transportUnavailable,
      );
    } finally {
      timer?.cancel();
      child?.kill();
      child = null;
      await directory.delete(recursive: true);
    }
  }

  Future<bool> login(CancelToken cancel) async {
    try {
      await _run(
        ['auth', 'login', '--claudeai'],
        login: true,
        cancel: cancel,
      ).drain<void>();
      return !cancel.isCancelled && await signedIn(cancel);
    } catch (_) {
      // Never expose login output (including authorization URLs).
      return false;
    }
  }

  Future<bool> signedIn([CancelToken? cancel]) async {
    try {
      final status = jsonDecode(
        await _run(['auth', 'status', '--json'], cancel: cancel).join('\n'),
      );
      return status is Map &&
          status['loggedIn'] == true &&
          status['authMethod'] == 'claude.ai' &&
          status['apiProvider'] == 'firstParty';
    } catch (_) {
      if (cancel?.isCancelled == true) {
        throw _error(AiGatewayFailureKind.cancelled);
      }
      return false;
    }
  }

  Future<AiGatewayResponse> request(
    String model,
    Object? body,
    bool stream,
    CancelToken? cancel,
    Future<void> Function()? onSent,
  ) async {
    if (!claudeCliModels.contains(model)) {
      throw _error(AiGatewayFailureKind.request);
    }
    final messages = cliTextMessages(
      body,
      _error(AiGatewayFailureKind.request),
    );
    if (!await signedIn(cancel)) {
      throw _error(AiGatewayFailureKind.authenticationRequired);
    }
    final lines = _run(
      [
        '--restricted',
        '--print',
        '--tools',
        '',
        '--strict-mcp-config',
        '--disable-slash-commands',
        '--permission-mode',
        'dontAsk',
        '--no-session-persistence',
        '--model',
        model,
        '--output-format',
        'stream-json',
        '--verbose',
        '--include-partial-messages',
        '--system-prompt',
        'Respond to the final turn in the JSON conversation supplied on stdin. Follow its system and developer instructions.',
      ],
      input: jsonEncode(messages),
      cancel: cancel,
      onSent: onSent,
    );
    return cliTextResponse(_text(lines), stream);
  }

  Stream<String> _text(Stream<String> lines) async* {
    var emitted = false;
    var success = false;
    await for (final line in lines) {
      Object? data;
      try {
        data = jsonDecode(line);
      } on FormatException {
        throw _error();
      }
      if (data
          case {
            'type': 'stream_event',
            'event': {
              'type': 'content_block_delta',
              'delta': {'type': 'text_delta', 'text': final String text},
            },
          }) {
        if (text.isNotEmpty) {
          emitted = true;
          yield text;
        }
      } else if (data
          case {
            'type': 'result',
            'subtype': 'success',
            'is_error': false,
            'result': final String result,
          }) {
        success = emitted || result.isNotEmpty;
        if (!emitted) yield result;
      }
    }
    if (!success) throw _error();
  }
}

List<Map<String, String>> cliTextMessages(
  Object? body,
  AiGatewayExecutionException invalid,
) {
  if (body is! Map ||
      body['messages'] is! List ||
      (body['tools'] != null &&
          !(body['tools'] is List && (body['tools'] as List).isEmpty))) {
    throw invalid;
  }
  final messages = <Map<String, String>>[];
  for (final message in body['messages'] as List) {
    if (message is! Map ||
        !const [
          'system',
          'developer',
          'assistant',
          'user',
        ].contains(message['role']) ||
        message['tool_calls'] != null) {
      throw invalid;
    }
    final content = message['content'];
    if (content is! String &&
        !(content is List &&
            content.every(
              (part) =>
                  part is Map &&
                  part['type'] == 'text' &&
                  part['text'] is String,
            ))) {
      throw invalid;
    }
    messages.add({
      'role': message['role'],
      'content': content is String
          ? content
          : (content as List).map((part) => part['text']).join('\n'),
    });
  }
  if (messages.isEmpty) throw invalid;
  return messages;
}

Future<AiGatewayResponse> cliTextResponse(
  Stream<String> text,
  bool stream,
) async {
  if (stream) {
    return AiGatewayResponse(
      statusCode: 200,
      headers: const {
        'content-type': ['text/event-stream'],
      },
      body: _events(text),
    );
  }
  return AiGatewayResponse(
    statusCode: 200,
    body: {
      'choices': [
        {
          'message': {'role': 'assistant', 'content': await text.join()},
          'finish_reason': 'stop',
        },
      ],
    },
  );
}

Stream<List<int>> _events(Stream<String> text) async* {
  await for (final part in text) {
    final chunk = jsonEncode({
      'choices': [
        {
          'index': 0,
          'delta': {'content': part},
        },
      ],
    });
    yield utf8.encode('data: $chunk\n\n');
  }
  yield utf8.encode(
    'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
  );
}
