/// Sparse per-parameter overrides shared by provider and model configuration.
///
/// The presence of [kLlmParamOverridesKey] marks the new settings layer. An
/// absent key means that legacy typeConfig fields remain authoritative; an
/// empty map means that this layer was intentionally left untouched.
const String kLlmParamOverridesKey = 'llmParamOverrides';

typedef LlmParamOverride = Map<String, dynamic>;

bool hasLlmParamOverrideLayer(Map<String, dynamic> typeConfig) =>
    typeConfig.containsKey(kLlmParamOverridesKey);

Map<String, LlmParamOverride> readLlmParamOverrides(
  Map<String, dynamic> typeConfig,
) {
  final raw = typeConfig[kLlmParamOverridesKey];
  if (raw is! Map) return <String, LlmParamOverride>{};
  return raw.map((key, value) => MapEntry(
        key.toString(),
        value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{},
      ));
}

/// Merges per-field edits without dropping the other half of a sparse entry.
Map<String, LlmParamOverride> mergeLlmParamOverrides(
  Map<String, dynamic> existing,
  Map<String, Map<String, dynamic>> changes,
) {
  final result = <String, LlmParamOverride>{
    for (final entry in existing.entries)
      entry.key: Map<String, dynamic>.from(entry.value),
  };
  for (final entry in changes.entries) {
    result.update(
      entry.key,
      (current) => {...current, ...entry.value},
      ifAbsent: () => Map<String, dynamic>.from(entry.value),
    );
  }
  return result;
}

/// Existing custom definitions with these wire names retain the single row
/// for their parameter. New definitions must use a distinct name.
const llmBuiltinNames = {
  'temperature',
  'top_p',
  'max_tokens',
  'frequency_penalty',
  'presence_penalty',
  'seed',
};
