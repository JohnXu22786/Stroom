import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/hyperagent_turn.dart';

void main() {
  const model = 'opus-latest';
  test('fresh text request disables external capabilities', () {
    const text = '  你好 👋  ';
    final body = hyperAgentTextTurn(
      text: text,
      model: model,
      grantedModels: {model},
    );
    expect(body.remove('content'), text);
    expect(body.containsKey('sessionId'), isTrue);
    expect(body.remove('sessionId'), isNull);
    expect(body.remove('unifiedStream'), isTrue);
    expect(body.remove('enabledIntegrations'), isEmpty);
    expect(
      body.keys,
      containsAll([
        'enableBrowser',
        'enableExecuteScript',
        'globalTablesEnabled',
        'solveCaptchasEnabled',
        'enablePersistentSandbox',
        'enableWebSearch',
      ]),
    );
    expect(body.values, everyElement(isFalse));
  });
  for (final entry in [
    ('blank', '  ', model, {model}),
    ('revoked', 'hello', model, <String>{}),
    ('unknown', 'hello', 'other', {'other'}),
  ]) {
    test('rejects ${entry.$1}', () {
      expect(
        () => hyperAgentTextTurn(
          text: entry.$2,
          model: entry.$3,
          grantedModels: entry.$4,
        ),
        throwsFormatException,
      );
    });
  }
}
