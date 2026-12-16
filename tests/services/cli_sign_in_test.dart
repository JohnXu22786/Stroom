import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/claude_cli_service.dart';
import 'package:stroom/services/google_cli_service.dart';

void main() {
  if (Platform.isWindows) return;
  late Directory directory;
  late File cli;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp();
    cli = File('${directory.path}/cli');
    await cli.create();
    await Process.run('chmod', ['700', cli.path]);
  });
  tearDown(() => directory.delete(recursive: true));

  test(
    'Claude login verifies subscription with a separate status call',
    () async {
      await cli.writeAsString(r'''#!/bin/sh
case "$*" in
  *"auth login --claudeai") echo private; exit 0;;
  *"auth status --json") echo '{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}';;
  *) exit 1;;
esac
''');
      final service = ClaudeCliService.forTesting(cli.path);
      expect(await service.login(CancelToken()), isTrue);
      await cli.writeAsString('#!/bin/sh\necho \'{"loggedIn":false}\'\n');
      expect(await service.login(CancelToken()), isFalse);
    },
  );

  test(
    'agy login prepares a dedicated profile before checking status',
    () async {
      await cli.writeAsString(r'''#!/bin/sh
test -d "$HOME/.gemini" && test -z "$NO_BROWSER" && test "$*" = login && exit 0
test "$NO_BROWSER" = true && test "$*" = "login --status"
''');
      final service = GoogleCliService.forTesting(
        cli.path,
        '${directory.path}/agy',
      );
      expect(await service.login(CancelToken()), isTrue);
      await File('${directory.path}/agy/.gemini/hooks').create();
      expect(await service.login(CancelToken()), isFalse);
    },
  );

  test('cancelling a pending login stops the CLI', () async {
    await cli.writeAsString('#!/bin/sh\nexec /bin/sleep 60\n');
    final token = CancelToken();
    final pending = ClaudeCliService.forTesting(cli.path).login(token);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    token.cancel();
    expect(await pending.timeout(const Duration(seconds: 3)), isFalse);
  });
}
