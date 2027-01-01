import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/llm_param_settings_widgets.dart';
import 'package:stroom/models/tts_models.dart';

void main() {
  test('generated gates stay local without suppressing real provider toggles',
      () {
    final generated = defaultLlmReasoningParams().first;
    expect(generated.isFilledToggle, isFalse);
    expect(ReasoningParam.fromMap(generated.copy().toMap()).isFilledToggle,
        isFalse);
    final custom = ReasoningParam(
        paramName: generated.paramName,
        type: 'boolean',
        isReasoningToggle: true);
    expect(custom.isFilledToggle, isTrue);
    generated.paramName = 'thinking.enabled';
    expect(generated.isFilledToggle, isTrue);
  });

  test('new LLM provider effort defaults keep the requested order', () {
    final params = defaultLlmProviderReasoningParams();

    expect(params, hasLength(1));
    expect(params.single.paramName, 'reasoning_effort');
    expect(params.single.isEffortParam, isTrue);
    expect(params.single.enabled, isFalse);
    expect(params.single.options, [
      'low',
      'medium',
      'high',
      'xhigh',
      'max',
    ]);
    expect(
      ReasoningParam.fromMap(params.single.toMap()).options,
      params.single.options,
    );
  });
}
