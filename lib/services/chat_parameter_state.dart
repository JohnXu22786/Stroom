import 'dart:convert';

import '../models/assistant.dart';
import '../models/tts_models.dart';
import 'llm_parameter_resolution.dart';

export 'llm_parameter_resolution.dart' show standardEffortKeys;

typedef ParameterEdits = Map<String, Map<String, dynamic>>;

/// Only explicit user edits are stored. Reading defaults must not pin them.
class ChatParameterEdits {
  final Map<String, ParameterEdits> _entries = {};
  static String key(String? chat, String model) => jsonEncode([chat, model]);

  void load(String? source) {
    if (source == null) return;
    try {
      final data = jsonDecode(source);
      if (data is! Map) return;
      for (final entry in data.entries) {
        if (entry.value is! Map) continue;
        try {
          final identity = jsonDecode(entry.key);
          if (identity is! List ||
              identity.length != 2 ||
              identity.first is! String ||
              identity.last is! String) continue;
        } on FormatException {
          continue;
        }
        final edits = <String, Map<String, dynamic>>{};
        (entry.value as Map).forEach((name, fields) {
          if (fields is! Map) return;
          edits[name] = {
            if (fields['enabled'] is bool) 'enabled': fields['enabled'],
            if (fields['value'] is String) 'value': fields['value'],
          };
        });
        _entries[entry.key] = edits;
      }
    } on FormatException {
      // Ignore unreadable preferences without blocking chat startup.
    }
  }

  ParameterEdits read(String? chat, String model) =>
      _entries[key(chat, model)] ?? const {};
  void change(
      String? chat, String model, String name, Map<String, dynamic> delta) {
    final edits = _entries.putIfAbsent(key(chat, model), () => {});
    edits[name] = {...?edits[name], ...delta};
  }

  void bindDraft(String chat) {
    for (final old in _entries.keys.toList()) {
      if (!old.startsWith('[null,')) continue;
      _entries[key(chat, jsonDecode(old)[1])] = _entries.remove(old)!;
    }
  }

  String encode(Set<String> persistentIds) => jsonEncode({
        for (final entry in _entries.entries)
          if (persistentIds.contains((jsonDecode(entry.key) as List).first))
            entry.key: entry.value,
      });
}

const chatBuiltinFields = <String, (String, String, num?)>{
  'temperature': ('enableTemperature', 'temperature', 0.7),
  'top_p': ('enableTopP', 'topP', 1.0),
  'max_tokens': ('enableMaxTokens', 'maxTokens', 65536),
  'frequency_penalty': ('enableFrequencyPenalty', 'frequencyPenalty', 0.0),
  'presence_penalty': ('enablePresencePenalty', 'presencePenalty', 0.0),
  'seed': ('enableSeed', 'seed', null),
};

/// One resolved snapshot drives the existing panel, badge and send path.
class ChatParameterState {
  final custom = <CustomParam>[];
  final selected = <String, String>{};
  final reasoning = <ReasoningParam>[];
  final reasoningValues = <String, String>{};
  final effective = <String, Map<String, dynamic>>{};
  bool thinking = false;
  bool effortEnabled = false;
  String effort = '';

  ChatParameterState({
    required Map<String, dynamic> provider,
    required Map<String, dynamic> model,
    required List<CustomParam> definitions,
    required List<ReasoningParam> reasoningDefinitions,
    required AssistantSettings? assistant,
    required ParameterEdits edits,
    required String remembered,
  }) {
    final legacy = assistant?.toMap() ?? const <String, dynamic>{};
    final layers = [
      provider,
      model,
      legacy,
      {'llmParamOverrides': edits}
    ];
    for (final entry in chatBuiltinFields.entries) {
      final name = entry.key;
      final (flag, key, fallback) = entry.value;
      final state = resolveLlmParameter(
          parameter: name, enabledKey: flag, valueKey: key, layers: layers);
      // A sparse model's legacy values are display snapshots, never defaults.
      final raw = state.value ?? provider[key] ?? fallback;
      final value = num.tryParse(raw?.toString() ?? '');
      effective[name] = {
        'enabled': state.enabled == true,
        if (value != null) 'value': value
      };
      final text = value?.toString() ?? '';
      custom.add(
          CustomParam(paramName: name, type: 'number', defaultValue: text));
      if (state.enabled == true && value != null) selected[name] = text;
    }

    ResolvedLlmParameter resolve(String name, Object? value, bool enabled) {
      var state = ResolvedLlmParameter(enabled: enabled, value: value);
      for (final layer in layers) {
        final raw = layer['llmParamOverrides'];
        if (raw is Map && raw[name] is Map) {
          state = state.apply(Map<String, dynamic>.from(raw[name]));
        }
      }
      return state;
    }

    final byName = <String, CustomParam>{
      for (final p in definitions) p.paramName: p,
      for (final p in assistant?.customParameters ?? const <CustomParameter>[])
        p.name: CustomParam(
            paramName: p.name,
            type: p.type,
            defaultValue: p.type == 'json' && p.value is! String
                ? jsonEncode(p.value)
                : p.value.toString()),
    };
    final userRows = <CustomParam>[];
    for (final entry in byName.entries) {
      final name = entry.key;
      if (name.trim().isEmpty) continue;
      final p = entry.value.copy();
      final initial = p.options.firstOrNull ??
          (p.defaultValue.isNotEmpty
              ? p.defaultValue
              : p.type == 'boolean'
                  ? 'true'
                  : '');
      final resolved = resolve(name, initial, initial.isNotEmpty);
      final text = resolved.value is String
          ? resolved.value as String
          : jsonEncode(resolved.value);
      p.defaultValue = text;
      if (p.type != 'json' &&
          text.isNotEmpty &&
          (p.options.isNotEmpty || p.optionOrder.isNotEmpty)) {
        p.options = [text, ...p.options.where((v) => v != text)];
        p.optionOrder = [
          text,
          ...p.optionOrder.where((v) => v != text),
          ...p.options.where((v) => v != text && !p.optionOrder.contains(v))
        ];
      }
      if (chatBuiltinFields.containsKey(name)) {
        custom.removeWhere((row) => row.paramName == name);
        effective.remove(name);
      }
      userRows.add(p);
      if (resolved.enabled == true && text.isNotEmpty) {
        selected[name] = text;
      } else {
        selected.remove(name);
      }
    }
    custom.insertAll(0, userRows);
    final merged = mergeReasoningParams(
        reasoningDefinitions, assistant?.reasoningParams ?? const []);
    if (findEffortParam(merged) == null &&
        assistant?.llmParamOverrides.containsKey('reasoning_effort') == true) {
      merged.add(ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          enabled: false,
          options: const ['low', 'medium', 'high', 'xhigh', 'max']));
    }
    final effortParam = findEffortParam(merged);
    final toggle = merged.where((p) => p.isReasoningToggle).firstOrNull;
    for (final def in merged) {
      if (def.isEffortParam && def != effortParam ||
          def.isReasoningToggle && def != toggle) continue;
      final param = def.copy();
      final name = param.paramName;
      final state = resolve(
          name,
          param.options.firstOrNull ?? (param.type == 'boolean' ? 'true' : ''),
          param.enabled);
      param.enabled = state.enabled == true;
      if (def == toggle && name != 'reasoning.enabled') {
        param.enabled = edits[name]?['enabled'] as bool? ??
            edits['reasoning.enabled']?['enabled'] as bool? ??
            assistant?.llmParamOverrides[name]?['enabled'] as bool? ??
            assistant?.llmParamOverrides['reasoning.enabled']?['enabled']
                as bool? ??
            param.enabled;
      }
      reasoning.add(param);
      if (def == effortParam) {
        final fields = assistant?.llmParamOverrides[name];
        if (fields?['options'] is List && fields?['optionOrder'] is List) {
          param.options =
              (fields!['options'] as List).whereType<String>().toList();
          param.optionOrder =
              (fields['optionOrder'] as List).whereType<String>().toList();
        }
        effortEnabled = param.enabled && param.isUsable;
        if (effortEnabled &&
            remembered.isNotEmpty &&
            param.options.contains(remembered)) effort = remembered;
        if (effort.isNotEmpty) reasoningValues[name] = effort;
      } else if (!param.isReasoningToggle && param.enabled && param.isUsable) {
        final value = state.value;
        if (value != null && value.toString().isNotEmpty)
          reasoningValues[name] = value is String ? value : jsonEncode(value);
      }
      effective[name] = {
        'enabled': param.enabled,
        if (reasoningValues.containsKey(name)) 'value': reasoningValues[name]
      };
    }
    thinking = toggle == null
        ? resolve('reasoning.enabled', null, reasoningValues.isNotEmpty)
                .enabled ==
            true
        : reasoning.firstWhere((p) => p.isReasoningToggle).enabled;
  }
}
