import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/notion_web_turn.dart';

void main() {
  const space = '00000000-0000-4000-8000-000000000001';
  const user = '00000000-0000-4000-8000-000000000002';
  Map<String, dynamic> turn({
    String workspace = space,
    String account = user,
    String model = 'mock',
    String text = 'hello',
  }) => notionWebTurn(
    spaceId: workspace,
    userId: account,
    model: model,
    grantedModels: const {'mock', 'notion-ai'},
    text: text,
  );
  test(
    'fresh transcript binds workspace and user without tool or search flags',
    () {
      final a = turn();
      final b = turn();
      expect(a['threadId'], isNot(b['threadId']));
      expect(a['threadParentPointer']['id'], space);
      final steps = a['transcript'];
      final config = steps[0]['value'];
      expect(config['model'], 'mock');
      expect(config['enableComputer'], false);
      expect(config['enableScriptAgent'], false);
      expect(config['useWebSearch'], false);
      expect(config['searchScopes'], isEmpty);
      expect(steps[1]['value']['spaceId'], space);
      expect(steps[1]['value']['userId'], user);
      expect(steps[2]['userId'], user);
      expect(steps[2]['value'], [
        ['hello'],
      ]);
    },
  );
  test('explicit default omits model', () {
    expect(
      turn(model: 'notion-ai')['transcript'][0]['value'].containsKey('model'),
      false,
    );
  });
  test(
    'reject missing workspace',
    () => expect(() => turn(workspace: ''), throwsFormatException),
  );
  test(
    'reject invalid user',
    () => expect(() => turn(account: 'invalid'), throwsFormatException),
  );
  test(
    'reject unavailable model',
    () => expect(() => turn(model: 'other'), throwsFormatException),
  );
  test(
    'reject empty input',
    () => expect(() => turn(text: '  '), throwsFormatException),
  );
}
