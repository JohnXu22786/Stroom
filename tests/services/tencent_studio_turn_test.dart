import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/tencent_studio_turn.dart';

void main() {
  for (final model in ['hy3-g', 'hunyuan-default']) {
    test('Tencent Studio preserves $model text history', () {
      final history = [
        {'role': 'system', 'content': '规则'},
        {'role': 'assistant', 'content': '之前'},
        {'role': 'user', 'content': '提问'},
      ];
      final turn = tencentStudioTurn(model: model, messages: history);
      expect(
        turn.endpoint.toString(),
        'https://aistudio.tencent.ai/api/chat/HunyuanDefault',
      );
      expect(turn.body, {'model': 'HunyuanDefault', 'messages': history});
      history.last['content'] = 'edited';
      expect((turn.body['messages'] as List).last['content'], '提问');
    });
  }
  for (final model in ['hunyuan-3d', 'unknown', '']) {
    test('Tencent Studio rejects unsupported model "$model"', () {
      expect(
        () => tencentStudioTurn(
          model: model,
          messages: [
            {'role': 'user', 'content': 'x'},
          ],
        ),
        throwsFormatException,
      );
    });
  }
  test('Tencent Studio rejects non-text history', () {
    for (final message in [
      {'role': 'tool', 'content': 'x'},
      {'role': 'user', 'content': ' '},
      {'role': 'user', 'content': 'x', 'image': 'url'},
    ]) {
      expect(
        () => tencentStudioTurn(
          model: 'hy3-g',
          messages: [
            message,
            {'role': 'user', 'content': 'x'},
          ],
        ),
        throwsFormatException,
      );
    }
  });
}
