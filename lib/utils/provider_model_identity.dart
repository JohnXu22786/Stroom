import 'dart:convert';

const providerModelIdentityAliasesPreferenceKey =
    'model_order_identity_aliases';

/// Stable persisted identity for a model in a provider configuration.
/// Provider names can be edited, while configuration IDs and model IDs cannot.
String providerModelIdentity(String providerConfigId, String modelId) =>
    jsonEncode({'providerConfigId': providerConfigId, 'modelId': modelId});

/// Whether [savedIdentity] identifies the current model by stable identity or
/// the older provider-name identity carrying a stable config ID.
bool providerModelIdentityMatches(
  String savedIdentity, {
  required String providerConfigId,
  required String modelId,
}) {
  if (savedIdentity == providerModelIdentity(providerConfigId, modelId)) {
    return true;
  }

  try {
    final decoded = jsonDecode(savedIdentity);
    if (decoded is Map) {
      return decoded['providerConfigId'] == providerConfigId &&
          decoded['modelId'] == modelId;
    }
    if (decoded is List && decoded.length == 3) {
      return decoded[0] == providerConfigId && decoded[2] == modelId;
    }
  } catch (_) {
    // Non-JSON display-name keys are handled by callers that have labels.
  }
  return false;
}

/// Matches an identity against [models] without assigning ambiguous
/// provider-name/model-ID keys to whichever config happens to be visited
/// first.
bool providerModelIdentityMatchesInModels<T>({
  required String savedIdentity,
  required T model,
  required List<T> models,
  required String Function(T) configId,
  required String Function(T) providerName,
  required String Function(T) modelId,
  Map<String, Set<String>> legacyNamesByConfig = const {},
}) {
  final currentConfigId = configId(model);
  final currentModelId = modelId(model);
  if (providerModelIdentityMatches(
    savedIdentity,
    providerConfigId: currentConfigId,
    modelId: currentModelId,
  )) {
    return true;
  }

  try {
    final decoded = jsonDecode(savedIdentity);
    if (decoded is! List ||
        decoded.length != 2 ||
        decoded[1] != currentModelId) {
      return false;
    }
    final savedProviderName = decoded[0];
    if (savedProviderName is! String) return false;
    final renamedConfigMatches = models.where((candidate) {
      return modelId(candidate) == currentModelId &&
          legacyNamesByConfig[configId(candidate)]?.contains(
                savedProviderName,
              ) ==
              true;
    });
    if (renamedConfigMatches.isNotEmpty) {
      return renamedConfigMatches.length == 1 &&
          configId(renamedConfigMatches.first) == currentConfigId;
    }

    final aliasConfigIds = legacyNamesByConfig.entries
        .where((entry) => entry.value.contains(savedProviderName))
        .map((entry) => entry.key)
        .toSet();
    // Do not reinterpret an established old name as a different config's
    // current name when the original config's model is unavailable.
    if (aliasConfigIds.isNotEmpty &&
        (aliasConfigIds.length != 1 ||
            !aliasConfigIds.contains(currentConfigId))) {
      return false;
    }

    final currentNameMatches = models.where((candidate) {
      return modelId(candidate) == currentModelId &&
          providerName(candidate) == savedProviderName;
    });
    return currentNameMatches.length == 1 &&
        configId(currentNameMatches.first) == currentConfigId;
  } catch (_) {
    return false;
  }
}

/// Orders models by a saved identity list and returns the models themselves.
/// A renamed provider is matched by config/model ID for the previous format.
/// Older name-only keys are accepted only when saved three-part identities
/// tie that name uniquely to one current config.
List<T> orderProviderModelsByIdentity<T>({
  required List<T> models,
  required List<String>? savedIdentities,
  required String Function(T) configId,
  required String Function(T) providerName,
  required String Function(T) modelId,
  List<String>? legacyAliases,
}) {
  final remaining = List<T>.of(models);
  if (savedIdentities == null || savedIdentities.isEmpty) return remaining;
  final legacyNamesByConfig = legacyProviderNamesByConfig([
    ...?legacyAliases,
    ...savedIdentities,
  ]);

  final ordered = <T>[];
  for (final savedIdentity in savedIdentities) {
    final index = remaining.indexWhere((model) {
      return providerModelIdentityMatchesInModels(
        savedIdentity: savedIdentity,
        model: model,
        models: models,
        configId: configId,
        providerName: providerName,
        modelId: modelId,
        legacyNamesByConfig: legacyNamesByConfig,
      );
    });
    if (index >= 0) ordered.add(remaining.removeAt(index));
  }
  ordered.addAll(remaining);
  return ordered;
}

/// Migrates recognized old keys while retaining saved identities for models
/// that are temporarily unavailable in [models].
List<String> normalizeProviderModelIdentityOrder<T>({
  required List<T> models,
  required List<String> savedIdentities,
  required String Function(T) configId,
  required String Function(T) providerName,
  required String Function(T) modelId,
  List<String>? legacyAliases,
}) {
  final remaining = List<T>.of(models);
  final legacyNamesByConfig = legacyProviderNamesByConfig([
    ...?legacyAliases,
    ...savedIdentities,
  ]);
  final normalized = <String>[];
  for (final savedIdentity in savedIdentities) {
    final index = remaining.indexWhere((model) {
      return providerModelIdentityMatchesInModels(
        savedIdentity: savedIdentity,
        model: model,
        models: models,
        configId: configId,
        providerName: providerName,
        modelId: modelId,
        legacyNamesByConfig: legacyNamesByConfig,
      );
    });
    if (index < 0) {
      normalized.add(savedIdentity);
    } else {
      final model = remaining.removeAt(index);
      normalized.add(providerModelIdentity(configId(model), modelId(model)));
    }
  }
  normalized.addAll(
    remaining.map(
      (model) => providerModelIdentity(configId(model), modelId(model)),
    ),
  );
  return normalized;
}

/// Returns old provider names that can be tied to a config ID by an older
/// three-part identity. Names appearing with multiple config IDs stay
/// ambiguous and are not used as aliases.
Map<String, Set<String>> legacyProviderNamesByConfig(
  List<String>? savedIdentities,
) {
  if (savedIdentities == null || savedIdentities.isEmpty) return const {};
  final configIdsByName = <String, Set<String>>{};
  final namesByConfigId = <String, Set<String>>{};
  for (final identity in savedIdentities) {
    try {
      final decoded = jsonDecode(identity);
      if (decoded is! List || decoded.length != 3) continue;
      final configId = decoded[0];
      final providerName = decoded[1];
      if (configId is! String || providerName is! String) continue;
      configIdsByName.putIfAbsent(providerName, () => <String>{}).add(configId);
      namesByConfigId.putIfAbsent(configId, () => <String>{}).add(providerName);
    } catch (_) {
      // Invalid or older identities cannot establish a config-name alias.
    }
  }
  return {
    for (final entry in namesByConfigId.entries)
      entry.key: entry.value
          .where((name) => configIdsByName[name]?.length == 1)
          .toSet(),
  };
}

/// Returns persisted three-part identities that can establish old
/// provider-name aliases, preserving prior aliases while the visible order is
/// migrated to stable config/model identities.
List<String> providerModelIdentityAliases(List<String>? savedIdentities) {
  if (savedIdentities == null || savedIdentities.isEmpty) return const [];
  final aliases = <String>{};
  for (final identity in savedIdentities) {
    try {
      final decoded = jsonDecode(identity);
      if (decoded is List &&
          decoded.length == 3 &&
          decoded.every((part) => part is String)) {
        aliases.add(identity);
      }
    } catch (_) {
      // Invalid or older identities cannot establish a config-name alias.
    }
  }
  return aliases.toList();
}
