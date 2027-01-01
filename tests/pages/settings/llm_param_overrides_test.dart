import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/llm_param_overrides.dart';

void main() {
  test('LLM parameter overrides preserve sparse typed fields independently',
      () {
    final original = <String, dynamic>{
      'temperature': {'enabled': false},
      'seed': {'value': 0},
      'custom.path': {
        'enabled': true,
        'value': {
          'nested': [1, false]
        }
      },
    };

    final result = mergeLlmParamOverrides(original, {
      'temperature': {'value': 0.0},
      'reasoning_effort': {'enabled': false},
    });

    expect(result['temperature'], {'enabled': false, 'value': 0.0});
    expect(result['seed'], {'value': 0});
    expect(result['custom.path'], {
      'enabled': true,
      'value': {
        'nested': [1, false]
      }
    });
    expect(result['reasoning_effort'], {'enabled': false});
    expect(original['temperature'], {'enabled': false});
  });

  test('empty override layer stays distinguishable from absent legacy layer',
      () {
    expect(hasLlmParamOverrideLayer(const {}), isFalse);
    expect(hasLlmParamOverrideLayer({'llmParamOverrides': <String, dynamic>{}}),
        isTrue);
    expect(
        readLlmParamOverrides({
          'llmParamOverrides': {
            'top_p': {'value': 0.25}
          }
        }),
        {
          'top_p': {'value': 0.25}
        });
  });
}
