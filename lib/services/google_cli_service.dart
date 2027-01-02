import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../ai_gateway/ai_gateway_contracts.dart';
import 'claude_cli_service.dart' show cliTextMessages, cliTextResponse;

const agyModels = ['gemini-4-hydrogen-medium', 'gemini-4-argon-medium'];
const codeAssistModels = ['auto', 'gemini-2.5-pro', 'gemini-3.5-flash'];
const googleCliModels = {'agy-cli': agyModels, 'gemini-cli': codeAssistModels};

/// Dedicated CLI-owned sign-ins. No credentials or executable paths in accounts.
class GoogleCliService {
  final String? _executable;
  final String? _home;
  const GoogleCliService()
      : _executable = null,
        _home = null;
  @visibleForTesting
  const GoogleCliService.forTesting(this._executable, this._home);

  AiGatewayExecutionException _error([
    AiGatewayFailureKind kind = AiGatewayFailureKind.transportUnavailable,
  ]) =>
      AiGatewayExecutionException(kind: kind, code: 'google_cli_${kind.name}');

  Future<void> checkInstallation() async {
    await _run(false);
  }

  Future<bool> login(CancelToken cancel) async {
    try {
      await _run(true, login: true, cancel: cancel);
      return !cancel.isCancelled && await signedIn(cancel);
    } catch (_) {
      // Never expose login output (including authorization URLs).
      return false;
    }
  }

  Future<bool> signedIn([CancelToken? cancel]) async {
    try {
      await _run(true, cancel: cancel);
      return true;
    } catch (_) {
      if (cancel?.isCancelled == true) {
        throw _error(AiGatewayFailureKind.cancelled);
      }
      return false;
    }
  }

  Future<AiGatewayResponse> request(
    String route,
    String model,
    Object? body,
    bool stream,
    CancelToken? cancel,
    Future<void> Function()? onSent,
  ) async {
    final invalid = _error(AiGatewayFailureKind.request);
    if (googleCliModels[route]?.contains(model) != true) throw invalid;
    final messages = cliTextMessages(body, invalid);
    final agy = route == 'agy-cli';
    if (agy && !await signedIn(cancel)) {
      throw _error(AiGatewayFailureKind.authenticationRequired);
    }
    // Keep @ mentions inert even when embedded in a JSON string.
    final input = jsonEncode(messages).replaceAll('@', r'\u0040');
    final reply = await _run(
      agy,
      model: model,
      input: input,
      cancel: cancel,
      onSent: onSent,
    );
    return cliTextResponse(Stream.value(reply), stream);
  }

  Future<String> _run(
    bool agy, {
    String? model,
    bool login = false,
    String? input,
    CancelToken? cancel,
    Future<void> Function()? onSent,
  }) async {
    if (kIsWeb ||
        !(Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
      throw _error();
    }
    final windows = Platform.isWindows;
    final user = Platform.environment[windows ? 'USERPROFILE' : 'HOME'];
    if (user == null || !Directory(user).isAbsolute) throw _error();
    final name = agy ? 'agy' : 'gemini';
    final home = _home ?? '$user/.stroom-$name';
    final dir = await Directory.systemTemp.createTemp('stroom-$name-');
    Process? child;
    Timer? timer;
    try {
      // Stop Gemini's upward .env discovery at this empty workspace.
      await File('${dir.path}/.env').create();
      if (await File('$home/.env').exists()) throw _error();
      final profile = Directory('$home/.gemini');
      if (login) await profile.create(recursive: true);
      if (!await profile.exists()) {
        throw _error(AiGatewayFailureKind.authenticationRequired);
      }
      for (final entry in [
        '.env',
        'GEMINI.md',
        'policies',
        'commands',
        'agents',
        'extensions',
        'hooks',
        'skills',
        'config/hooks.json',
        'config/AGENTS.md',
        'config/GEMINI.md',
        'config/commands',
        'config/sidecars',
        'config/workflows',
        'config/skills',
        'config/plugins',
        'config/rules',
        'config/agents.json',
        'antigravity-cli/settings.json',
        'antigravity-cli/hooks.json',
        'antigravity-cli/plugins',
        if (agy) 'settings.json',
        if (!agy) 'config/agents',
      ]) {
        if (await FileSystemEntity.type(
              '${profile.path}/$entry',
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
          throw _error();
        }
      }
      if (!agy) {
        // An explicit OAuth profile is required even if the CLI ignores
        // workspace settings in an untrusted temporary directory.
        final settings = File('${profile.path}/settings.json');
        final data = jsonDecode(await settings.readAsString());
        if (data is! Map ||
            data['security']?['auth']?['selectedType'] != 'oauth-personal' ||
            data.keys.any(
              (key) => !const {
                'security',
                'ui',
                'general',
                'privacy',
                'ide',
                r'$version',
              }.contains(key),
            )) {
          throw _error(AiGatewayFailureKind.authenticationRequired);
        }
      }
      final config = File('${profile.path}/config/config.json');
      if (await config.exists()) {
        final raw = jsonEncode(jsonDecode(await config.readAsString()));
        // agy 1.5.31 bootstraps this entry even on a fresh profile.
        if (raw != '{}' && raw != '{"plugins":{"swarm":{"enabled":true}}}') {
          throw _error();
        }
      }
      final mcp = File('${profile.path}/config/mcp_config.json');
      if (await mcp.exists()) {
        final raw = (await mcp.readAsString()).trim();
        if (raw.isNotEmpty && raw != '{}') throw _error();
      }
      final args = <String>[];
      final bin = '$user/.local/bin';
      final executable = _executable ??
          (agy
              ? '$bin/agy${windows ? ".exe" : ""}'
              : '$bin/node${windows ? ".exe" : ""}');
      if (input == null && agy) {
        args.addAll(['login', if (!login) '--status']);
      } else if (agy) {
        final agent = File('${profile.path}/config/agents/stroom.md');
        await agent.parent.create(recursive: true);
        const definition = '''---
name: stroom
description: Answer a text conversation
tools: []
excludeDefaultComponents: true
---
Answer the final turn of the supplied JSON conversation. Follow its system and developer instructions.
''';
        if (!await agent.exists()) await agent.writeAsString(definition);
        if (await agent.readAsString() != definition) throw _error();
        args.addAll([
          '--agent',
          'stroom',
          '--mode',
          'plan',
          '--sandbox',
          '--disable-slash-commands',
          '--settings',
          jsonEncode({
            'permissions': {
              'deny': [
                'read_file(*)',
                'write_file(*)',
                'command(*)',
                'unsandboxed(*)',
                'mcp(*)',
                'read_url(*)',
                'execute_url(*)',
              ],
            },
          }),
          '--model',
          model!,
          '--input-format',
          'stream-json',
          '--output-format',
          'stream-json',
        ]);
      } else {
        final settings = File('${dir.path}/.gemini/settings.json');
        await settings.parent.create();
        await settings.writeAsString(
          jsonEncode({
            'security': {
              'auth': {
                'selectedType': 'oauth-personal',
                'enforcedType': 'oauth-personal',
              },
            },
            'tools': {'core': []},
            'hooksConfig': {'enabled': false},
            'admin': {
              'extensions': {'enabled': false},
              'mcp': {'enabled': false},
            },
          }),
        );
        final policy = File('${dir.path}/deny.toml');
        await policy.writeAsString(
          '[[rule]]\ntoolName = "*"\ndecision = "deny"\npriority = 999\n',
        );
        args.addAll([
          '$home/node_modules/@google/gemini-cli/bundle/gemini.js',
          '--admin-policy',
          policy.path,
          '--extensions',
          'none',
          '--allowed-mcp-server-names',
          'none',
          if (model == null)
            '--list-models'
          else ...[
            '--model',
            model,
            '--output-format',
            'json',
            '--prompt',
            'Answer the final turn of the JSON conversation. Follow its system and developer instructions.',
          ],
        ]);
      }
      if (cancel?.isCancelled == true) {
        throw _error(AiGatewayFailureKind.cancelled);
      }
      final process = child = await Process.start(
        executable,
        args,
        workingDirectory: dir.path,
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
          'HOME': home,
          'USERPROFILE': home,
          if (!login) 'NO_BROWSER': 'true',
          for (final key in [
            'SystemRoot',
            'TEMP',
            'TMP',
            'LANG',
            if (!agy) 'GOOGLE_CLOUD_PROJECT',
          ])
            if (Platform.environment[key] != null)
              key: Platform.environment[key]!,
        },
      );
      void stop() =>
          child?.kill(windows ? ProcessSignal.sigterm : ProcessSignal.sigkill);
      timer = Timer(
        input == null && !login
            ? const Duration(seconds: 15)
            : const Duration(minutes: 5),
        stop,
      );
      unawaited(cancel?.whenCancel.then((_) => stop()));
      unawaited(process.stderr.drain<void>());
      if (input != null) {
        if (cancel?.isCancelled == true) {
          throw _error(AiGatewayFailureKind.cancelled);
        }
        process.stdin.add(
          utf8.encode(
            agy
                ? '${jsonEncode({
                        'event': 'user',
                        'message': {'content': input},
                      })}\n'
                : input,
          ),
        );
        await onSent?.call();
      }
      await process.stdin.close();
      if (login) {
        await process.stdout.drain<void>();
        if (await process.exitCode != 0) throw _error();
        return '';
      }
      final raw = await utf8.decoder.bind(process.stdout).join();
      if (await process.exitCode != 0) throw _error();
      if (input == null) return '';
      if (agy) {
        for (final line in const LineSplitter().convert(raw)) {
          final event = jsonDecode(line);
          if (event['step_update']?['tool_info'] != null) throw _error();
          if (event
              case {
                'event': 'result',
                'result': {'status': 'SUCCESS', 'response': final String text},
              }) {
            if (text.isNotEmpty) return text;
          }
        }
      } else {
        final result = jsonDecode(raw);
        if (result['error'] == null &&
            result['response'] is String &&
            (result['response'] as String).isNotEmpty) {
          return result['response'];
        }
      }
      throw _error();
    } catch (e) {
      if (cancel?.isCancelled == true) {
        throw _error(AiGatewayFailureKind.cancelled);
      }
      if (e is AiGatewayExecutionException) rethrow;
      throw _error();
    } finally {
      timer?.cancel();
      child?.kill();
      child = null;
      await dir.delete(recursive: true);
    }
  }
}
