import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/mcp_import_strings.dart';

void main() {
  test('English import guidance identifies transport, compatibility and inputs',
      () {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('en', 'US');
    addTearDown(TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .clearLocaleTestValue);
    final strings = McpImportStrings.current;

    expect(strings.remoteHttpTransport, contains('Detected remote HTTP'));
    expect(strings.stdioUnavailable, contains('not supported'));
    expect(strings.missingField('API_KEY'), contains('API_KEY'));
    expect(strings.toolInputNotice, contains('Required tool fields'));
  });

  test('Chinese import guidance stays localized', () {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .localeTestValue = const Locale('zh', 'CN');
    addTearDown(TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .clearLocaleTestValue);
    final strings = McpImportStrings.current;

    expect(strings.remoteHttpTransport, contains('远程 HTTP'));
    expect(strings.stdioUnavailable, contains('不支持'));
    expect(strings.missingArgument(2), contains('第 2 个参数'));
    expect(strings.purposeMissing, contains('不会猜测'));
  });
}
