/// A parameter's effective state after applying sparse layer overrides.
class ResolvedLlmParameter {
  final bool? enabled;
  final Object? value;

  const ResolvedLlmParameter({this.enabled, this.value});

  ResolvedLlmParameter apply(Map<String, dynamic> override) =>
      ResolvedLlmParameter(
        enabled: override.containsKey('enabled')
            ? override['enabled'] as bool?
            : enabled,
        value: override.containsKey('value') ? override['value'] : value,
      );
}

/// Resolves one named parameter from provider, model, assistant and session.
/// A layer with no [overrideMapKey] retains its legacy fields. Once that key
/// exists, its sparse override map is authoritative, including when empty.
ResolvedLlmParameter resolveLlmParameter({
  required String parameter,
  required List<Map<String, dynamic>?> layers,
  required String enabledKey,
  required String valueKey,
  String overrideMapKey = 'llmParamOverrides',
}) {
  var result = const ResolvedLlmParameter();
  for (final layer in layers) {
    if (layer == null) continue;
    final overrides = layer[overrideMapKey];
    if (overrides is Map) {
      final override = overrides[parameter];
      if (override is Map) {
        result = result.apply(Map<String, dynamic>.from(override));
      }
      continue;
    }
    // Legacy toggles were non-sparse booleans: false meant "not configured"
    // and must not mask a lower layer. New explicit false values live in the
    // sparse override map above.
    if (layer[enabledKey] == true) {
      result = result.apply({
        'enabled': true,
        if (layer.containsKey(valueKey)) 'value': layer[valueKey],
      });
    }
  }
  return result;
}

const standardEffortKeys = {
  'reasoning_effort',
  'reasoning.effort',
  'output_config.effort'
};
