import 'package:stroom/services/chat_parameter_state.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_parameter_resolution.dart';

void main() {
  chatProjectionTests();
  test(
      'a local assistant gate follows a model-specific toggle until a chat edit',
      () {
    ChatParameterState view(ParameterEdits edits) => ChatParameterState(
            provider: {},
            model: {},
            definitions: [],
            reasoningDefinitions: [
              ReasoningParam(
                  paramName: 'thinking.type',
                  isReasoningToggle: true,
                  enabled: true,
                  onValue: 'enabled',
                  offValue: 'disabled')
            ],
            assistant: AssistantSettings(llmParamOverrides: {
              'reasoning.enabled': {'enabled': false}
            }),
            edits: edits,
            remembered: '');
    expect(view({}).thinking, isFalse);
    expect(
        view({
          'thinking.type': {'enabled': true}
        }).thinking,
        isTrue);
  });
  test('assistant effort visibility and local gate do not select a default',
      () {
    ChatParameterState view(String memory) => ChatParameterState(
        provider: {},
        model: {},
        definitions: [],
        reasoningDefinitions: [],
        assistant: AssistantSettings(llmParamOverrides: {
          'reasoning.enabled': {'enabled': false},
          'reasoning_effort': {
            'enabled': true,
            'options': ['max'],
            'optionOrder': ['max', 'low']
          }
        }),
        edits: {},
        remembered: memory);
    expect(view('low').effort, isEmpty);
    expect(view('max').effort, 'max');
    expect(view('max').thinking, isFalse);
  });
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

void chatProjectionTests() {
  test('an untouched model cannot resurrect a stale disabled numeric value',
      () {
    final view = ChatParameterState(
      provider: {'temperature': 0.0, 'llmParamOverrides': {}},
      model: {'temperature': 1.4, 'llmParamOverrides': {}},
      definitions: [],
      reasoningDefinitions: [],
      assistant: null,
      edits: {
        'temperature': {'enabled': true}
      },
      remembered: '',
    );
    expect(view.selected['temperature'], '0.0');
    expect(view.effective['temperature']?['value'], 0.0);
  });

  test(
      'draft and conversation keys isolate edits without retaining temporary chats',
      () {
    final edits = ChatParameterEdits();
    edits.change(null, 'model', 'top_p', {'value': '0.6'});
    edits.bindDraft('a');
    edits.change('a', 'model', 'top_p', {'enabled': false});
    edits.change('temporary', 'model', 'seed', {'enabled': true});
    final restored = ChatParameterEdits()..load(edits.encode({'a'}));
    expect(restored.read('a', 'model'), {
      'top_p': {'enabled': false, 'value': '0.6'}
    });
    expect(restored.read('temporary', 'model'), isEmpty);
    expect(restored.read('a', 'second'), isEmpty);
    expect(restored.read(null, 'model'), isEmpty);
  });

  test(
      'assistant custom and reasoning rows, builtins and independent session switches',
      () {
    ChatParameterState state(double p, {String memory = 'max'}) =>
        ChatParameterState(
            provider: {'enableTopP': true, 'topP': p},
            model: {'llmParamOverrides': {}},
            definitions: [],
            reasoningDefinitions: [
              ReasoningParam(
                  paramName: 'reasoning_effort',
                  isEffortParam: true,
                  options: ['low', 'max'])
            ],
            assistant: AssistantSettings.fromMap(AssistantSettings(
              customParameters: [
                CustomParameter(name: 'verbose', type: 'boolean', value: false)
              ],
              reasoningParams: [
                ReasoningParam(
                    paramName: 'reasoning.summary', options: ['brief'])
              ],
              llmParamOverrides: {
                'temperature': {'enabled': true, 'value': 0}
              },
            ).toMap()),
            edits: {
              'top_p': {'enabled': false}
            },
            remembered: memory);
    final view = state(0.7);
    expect(view.custom.map((p) => p.paramName),
        containsAll(['verbose', ...chatBuiltinFields.keys]));
    expect(view.selected, {'temperature': '0', 'verbose': 'false'});
    expect(view.effective['top_p'], {'enabled': false, 'value': 0.7});
    expect(state(0.4).effective['top_p'], {'enabled': false, 'value': 0.4});
    expect(view.reasoningValues,
        {'reasoning.summary': 'brief', 'reasoning_effort': 'max'});
    expect(state(0.7, memory: 'xhigh').effort, isEmpty);
  });
}
