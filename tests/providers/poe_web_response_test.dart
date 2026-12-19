import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/poe_web_response.dart';

void main() {
  const data = {
    'chatWithBot': {
      'state': 'mock-complete',
      'messageId': 42,
      'text': '  答案\n',
    },
  };
  test('Preserve complete Poe website text', () {
    expect(
      poeWebText({'data': data}, completedState: 'mock-complete'),
      '  答案\n',
    );
  });
  for (final entry in <String, Object?>{
    'null': null,
    'list': [],
    'missing bot': {'data': {}},
    'missing state': {
      'data': {
        'chatWithBot': {'text': 'partial'},
      },
    },
    'unfinished': {
      'data': {
        'chatWithBot': {'state': 'pending', 'text': 'partial'},
      },
    },
    'empty': {
      'data': {
        'chatWithBot': {'state': 'mock-complete', 'text': '  '},
      },
    },
    'wrong type': {
      'data': {
        'chatWithBot': {'state': 'mock-complete', 'text': 42},
      },
    },
    'partial': {
      'data': data,
      'errors': [
        {'message': 'private'},
      ],
    },
    'invalid errors': {'data': data, 'errors': 'private'},
    'error': {'data': data, 'error': 'private'},
  }.entries) {
    test('Reject ${entry.key} without exposing response', () {
      expect(
        () => poeWebText(entry.value, completedState: 'mock-complete'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Invalid Poe website response',
          ),
        ),
      );
    });
  }
}
