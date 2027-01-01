import '../models/ai_stream_event.dart';

/// Stateful response decoder for DeepSeek fragment SSE, independent of auth.
/// Protocol reference: OmniRoute d1ba822 open-sse/executors/deepseek-web.ts.
/// Chat Completions frames must continue through the ordinary parser.
class DeepSeekFragmentStream {
  bool _active = false;
  bool _acceptContent = false;
  bool _thinking = false;
  bool _finished = false;

  Iterable<AIStreamEvent> read(Map<String, dynamic> frame) sync* {
    if (frame.containsKey('choices')) return;
    final path = frame['p'];
    final value = frame['v'];
    if (value is Map && value['response'] is Map) {
      final response = value['response'] as Map;
      _active = true;
      _acceptContent = true;
      _thinking = response['thinking_enabled'] == true;
      yield* _fragments(response['fragments']);
    } else if (path == 'response' && value is List) {
      for (final entry in value) {
        if (entry
            case {
              'p': 'response',
              'v': {'thinking_enabled': bool mode},
            }) {
          _active = true;
          _acceptContent = true;
          _thinking = mode;
        }
      }
    } else if (path == 'response/fragments') {
      _active = true;
      yield* _fragments(value);
    } else if (path == 'response/status') {
      _active = true;
      if (value == 'FINISHED') {
        _finished = true;
      } else if (value == 'FAILED' || value == 'ERROR') {
        throw StateError('DeepSeek response failed');
      }
    } else if (_active &&
        _acceptContent &&
        (path == null || path == 'response/fragments/-1/content')) {
      if (value is String && value.isNotEmpty) {
        yield AIStreamEvent(value, isReasoning: _thinking);
      }
    }
  }

  Iterable<AIStreamEvent> _fragments(Object? input) sync* {
    for (final fragment in input is List ? input : [input]) {
      _acceptContent = false;
      if (fragment is! Map) continue;
      switch (fragment['type']) {
        case 'THINK':
          _thinking = true;
        case 'ANSWER':
        case 'RESPONSE':
          _thinking = false;
        default:
          continue;
      }
      _acceptContent = true;
      final text = fragment['content'];
      if (text is String && text.isNotEmpty) {
        yield AIStreamEvent(text, isReasoning: _thinking);
      }
    }
  }

  void close() {
    if (_active && !_finished) throw StateError('Incomplete DeepSeek response');
  }
}
