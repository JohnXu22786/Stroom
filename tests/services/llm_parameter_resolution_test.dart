import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_parameter_resolution.dart';

void main() {
  test('sparse values and enabled state inherit independently by layer', () {
    final resolved = resolveLlmParameter(
      parameter: 'temperature',
      enabledKey: 'enableTemperature',
      valueKey: 'temperature',
      layers: [
        {'enableTemperature': true, 'temperature': 0.4},
        {
          'llmParamOverrides': {
            'temperature': {'enabled': false},
          },
        },
        {
          'llmParamOverrides': {
            'temperature': {'value': 0.8},
          },
        },
      ],
    );

    expect(resolved.enabled, isFalse);
    expect(resolved.value, 0.8);
  });

  test('empty new override map does not reuse copied legacy defaults', () {
    final resolved = resolveLlmParameter(
      parameter: 'temperature',
      enabledKey: 'enableTemperature',
      valueKey: 'temperature',
      layers: [
        {'enableTemperature': true, 'temperature': 0.4},
        {
          'enableTemperature': false,
          'temperature': 1.0,
          'llmParamOverrides': <String, dynamic>{},
        },
      ],
    );

    expect(resolved.enabled, isTrue);
    expect(resolved.value, 0.4);
  });
}
