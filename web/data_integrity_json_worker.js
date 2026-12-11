self.addEventListener('message', function (event) {
  const [operation, first, second, third, fourth] = event.data;
  let result;
  if (operation === 'migrateLegacyConversations') {
    self.postMessage(migrateLegacyConversations(first));
    return;
  } else if (operation === 'prepareLegacyChatConfigs') {
    const result = prepareLegacyChatConfigs(first);
    self.postMessage(migrationResponse(result.metadata, result.payload));
    return;
  } else if (operation === 'mergeLegacyChatConfigs') {
    const result = mergeLegacyChatConfigs(first, second);
    self.postMessage(migrationResponse(result.metadata, result.payload));
    return;
  } else if (operation === 'fixProviderEntries') {
    const result = fixProviderEntries(first);
    self.postMessage(migrationResponse(result.metadata, result.payload));
    return;
  } else if (operation === 'migrateProviderModelSettings') {
    const result = migrateProviderModelSettings(first);
    self.postMessage(migrationResponse(result.metadata, result.payload));
    return;
  } else if (operation === 'migrateWebManifestData') {
    const result = migrateWebManifestData(first, second, third, fourth);
    const payload = result.payload == null
      ? null
      : new TextEncoder().encode(result.payload);
    const metadata = JSON.stringify({
      ...result.metadata,
      hasPayload: payload != null,
    });
    self.postMessage(metadata);
    if (payload == null) {
      return;
    } else {
      self.postMessage(payload.buffer, [payload.buffer]);
    }
    return;
  } else if (operation === 'validateWebManifestData') {
    result = validateWebManifestData(first);
  } else if (operation === 'parseJsonBatch') {
    result = first.map(function (content) {
      try {
        JSON.parse(content);
        return null;
      } catch (error) {
        return String(error);
      }
    });
  } else if (operation === 'validateDataFormats') {
    result = validateDataFormats(first, second);
  } else if (operation === 'validateJsonBatchAndDataFormats') {
    result = validateJsonBatchAndDataFormats(first, second, third);
  } else if (operation === 'checkDataIntegrity') {
    result = checkDataIntegrity(first);
  } else {
    throw new Error('Unknown JSON worker operation');
  }
  self.postMessage(JSON.stringify(result));
});

function migrationResponse(metadata, payload) {
  return JSON.stringify(metadata) + '\n' + (payload || '');
}

function migrateWebManifestData(
  rawBytes,
  folderTables,
  removeLegacyFolders,
  migrateOldVideos,
) {
  let json;
  try {
    json = new TextDecoder('utf-8', { fatal: true }).decode(rawBytes);
  } catch (error) {
    return { metadata: { status: 'parseError', error: String(error) } };
  }

  let data;
  try {
    data = JSON.parse(json);
  } catch (error) {
    return { metadata: { status: 'parseError', error: String(error) } };
  }
  if (!isRecord(data)) {
    return {
      metadata: { status: 'invalidManifest', error: 'Expected a JSON object.' },
    };
  }

  let changed = false;
  let videoChanged = false;
  let setVideoFlag = false;
  if (migrateOldVideos) {
    const audioValue = data.audio_records;
    const videoValue = data.video_records;
    const audioRecords = audioValue == null ? [] : audioValue;
    const videoRecords = videoValue == null ? [] : videoValue;
    if (!Array.isArray(audioRecords) || !Array.isArray(videoRecords)) {
      return {
        metadata: {
          status: 'videoError',
          error: 'Audio/video records must be arrays.',
        },
      };
    }
    const videoFormats = new Set([
      'mp4',
      'mov',
      'avi',
      'mkv',
      'webm',
      'flv',
      'wmv',
      'm4v',
      '3gp',
      'gif',
    ]);
    const toMigrate = [];
    const remaining = [];
    for (const item of audioRecords) {
      if (!isRecord(item) ||
          (item.format != null && typeof item.format !== 'string')) {
        return {
          metadata: {
            status: 'videoError',
            error: 'Audio record has an invalid shape.',
          },
        };
      }
      if (videoFormats.has(item.format)) {
        toMigrate.push(item);
      } else {
        remaining.push(item);
      }
    }
    if (toMigrate.length > 0) {
      data.audio_records = remaining;
      for (const record of toMigrate) {
        const videoRecord = {
          id: record.id,
          name: record.name,
          hash: record.hash,
          format: record.format,
          createdAt: record.createdAt,
          modifiedAt: record.modifiedAt,
          size: record.size,
          folder: record.folder,
          duration: record.duration,
        };
        const existingIndex = videoRecords.findIndex((existing) =>
          isRecord(existing) && existing.id === videoRecord.id,
        );
        if (existingIndex === -1) {
          videoRecords.push(videoRecord);
        } else {
          videoRecords[existingIndex] = videoRecord;
        }
      }
      data.video_records = videoRecords;
      changed = true;
      videoChanged = true;
    }
    setVideoFlag = true;
  }

  const videoPayload = videoChanged ? JSON.stringify(data) : null;
  const legacyValue = data.folders;
  const legacyFolders = legacyValue == null ? [] : legacyValue;
  if (
    !Array.isArray(legacyFolders) ||
    legacyFolders.some((folder) => typeof folder !== 'string')
  ) {
    return {
      metadata: {
        status: 'folderError',
        error: 'Legacy folders must be a list of strings.',
        videoChanged,
        setVideoFlag,
      },
      payload: videoPayload,
    };
  }

  let foldersMigrated = false;
  if (legacyFolders.length > 0) {
    if (
      !Array.isArray(folderTables) ||
      folderTables.some((table) => typeof table !== 'string')
    ) {
      return {
        metadata: {
          status: 'folderError',
          error: 'Folder table names are invalid.',
          videoChanged,
          setVideoFlag,
        },
        payload: videoPayload,
      };
    }
    for (const folderTable of folderTables) {
      const currentValue = data[folderTable];
      const existing = currentValue == null ? [] : currentValue;
      if (
        !Array.isArray(existing) ||
        existing.some((folder) => typeof folder !== 'string')
      ) {
        return {
          metadata: {
            status: 'folderError',
            error: `Folder table ${folderTable} must be a list of strings.`,
            videoChanged,
            setVideoFlag,
          },
          payload: videoPayload,
        };
      }
      data[folderTable] = Array.from(new Set([...existing, ...legacyFolders]));
    }
    if (removeLegacyFolders) delete data.folders;
    changed = true;
    foldersMigrated = true;
  } else if (removeLegacyFolders && legacyValue != null) {
    delete data.folders;
    changed = true;
  }

  return {
    metadata: {
      status: 'ok',
      changed,
      foldersMigrated,
      videoChanged,
      setVideoFlag,
    },
    payload: changed ? JSON.stringify(data) : null,
  };
}

function validateWebManifestData(rawBytes) {
  let data;
  try {
    const text = new TextDecoder('utf-8', { fatal: true }).decode(rawBytes);
    data = JSON.parse(text);
  } catch (error) {
    return { status: 'invalidManifest', error: String(error) };
  }
  if (!isRecord(data)) {
    return { status: 'invalidManifest', error: 'Expected a JSON object.' };
  }

  for (const table of [
    'image_records',
    'audio_records',
    'video_records',
    'text_records',
  ]) {
    const value = data[table];
    if (
      value != null &&
      (!Array.isArray(value) || value.some((item) => !isRecord(item)))
    ) {
      return {
        status: 'invalidManifest',
        error: `Manifest table ${table} must contain record objects.`,
      };
    }
  }

  for (const table of [
    'folders',
    'image_folders',
    'audio_folders',
    'video_folders',
    'text_folders',
  ]) {
    const value = data[table];
    if (
      value != null &&
      (!Array.isArray(value) ||
        value.some((folder) => typeof folder !== 'string'))
    ) {
      return {
        status: 'invalidManifest',
        error: `Manifest table ${table} must contain strings.`,
      };
    }
  }

  return { status: 'ok' };
}

function prepareLegacyChatConfigs(json) {
  let decoded;
  try {
    decoded = JSON.parse(json);
  } catch (error) {
    return { metadata: { status: 'parseError', error: String(error) } };
  }
  if (!Array.isArray(decoded)) return { metadata: { status: 'notList' } };

  const oldList = decoded.filter(isRecord);
  const malformedEntryCount = decoded.length - oldList.length;
  if (oldList.length === 0) {
    return {
      metadata: {status: 'empty', malformedEntryCount},
    };
  }

  const migratedConfigs = oldList.map(function (oldItem) {
    const rawModels = oldItem.models;
    const oldModels = Array.isArray(rawModels) ? rawModels.filter(isRecord) : [];
    const models = oldModels.map(function (model) {
      const typeConfig = isRecord(model.typeConfig)
        ? {...model.typeConfig}
        : {};
      if (model.temperature != null) typeConfig.temperature = model.temperature;
      const context = model.maxTokens != null ? model.maxTokens : model.context;
      if (context != null) typeConfig.context = context;
      const rawModelId = typeof model.modelId === 'string'
        ? model.modelId
        : '';
      const rawModelName = typeof model.name === 'string' ? model.name : '';
      const modelId = rawModelId || rawModelName;
      return {
        name: rawModelName || modelId,
        modelId,
        supportStream: typeof model.supportStream === 'boolean'
          ? model.supportStream
          : true,
        typeConfig,
      };
    });
    return {
      providerName: typeof oldItem.providerName === 'string'
        ? oldItem.providerName
        : '',
      host: typeof oldItem.host === 'string' ? oldItem.host : '',
      key: typeof oldItem.key === 'string' ? oldItem.key : '',
      ...(typeof oldItem.credentialRef === 'string' && oldItem.credentialRef
        ? {credentialRef: oldItem.credentialRef}
        : {}),
      ...(typeof oldItem.publicKey === 'string' && oldItem.publicKey
        ? {publicKey: oldItem.publicKey}
        : {}),
      models,
    };
  });

  return {
    metadata: {
      status: 'ready',
      legacyConfigCount: oldList.length,
      malformedEntryCount,
    },
    payload: JSON.stringify(migratedConfigs),
  };
}

function mergeLegacyChatConfigs(migratedConfigsJson, existingJson) {
  const decodedMigratedConfigs = JSON.parse(migratedConfigsJson);
  const migratedConfigs = [];
  const migratedIdentities = new Set();
  if (Array.isArray(decodedMigratedConfigs)) {
    for (const config of decodedMigratedConfigs) {
      if (!isRecord(config)) continue;
      for (const previous of migratedConfigs) {
        if (!sameLegacyConfigSlot(previous, config)) continue;
        validateLegacyCredentialCompatibility(previous, config);
        mergeLegacyCredentialMetadata(previous, config);
      }
      const identity = legacyChatConfigIdentity(config);
      if (!migratedIdentities.has(identity)) {
        migratedIdentities.add(identity);
        migratedConfigs.push(config);
      }
    }
  }

  let existingEntries = [];
  let corruptExisting = false;
  if (typeof existingJson === 'string' && existingJson.length > 0) {
    try {
      const decoded = JSON.parse(existingJson);
      if (Array.isArray(decoded)) {
        existingEntries = decoded.filter(isRecord);
        corruptExisting = existingEntries.length !== decoded.length;
      } else {
        corruptExisting = true;
      }
    } catch (_) {
      corruptExisting = true;
    }
  }

  const usableLlmEntryIndexes = [];
  for (let index = 0; index < existingEntries.length; index++) {
    const entry = existingEntries[index];
    if (!isRecord(entry) || entry.type !== 'llm' ||
        entry.id === 'builtin_llm' || typeof entry.id !== 'string' ||
        !isOptionalType(entry.type, 'string') ||
        !isOptionalType(entry.name, 'string')) continue;
    let usable;
    if (!Object.prototype.hasOwnProperty.call(entry, 'configs')) {
      usable = isOptionalType(entry.providerName, 'string') &&
        isOptionalType(entry.host, 'string') &&
        isOptionalType(entry.key, 'string') &&
        isList(entry.models, isUsableModel) &&
        [entry.providerName, entry.host, entry.key]
          .some((value) => typeof value === 'string' && value.length > 0);
    } else {
      usable = isOptionalType(entry.enabled, 'boolean') &&
        Array.isArray(entry.configs) && entry.configs.length > 0 &&
        entry.configs.every(isUsableProviderConfig);
    }
    if (usable) usableLlmEntryIndexes.push(index);
  }

  if (usableLlmEntryIndexes.length === 0) {
    existingEntries.push({
      id: 'migrated_llm',
      type: 'llm',
      name: 'LLM供应商',
      configs: migratedConfigs,
    });
    return {
      metadata: { status: 'write', corruptExisting },
      payload: JSON.stringify(existingEntries),
    };
  }

  const representedIdentities = new Set();
  const mergedCredentialMetadata = new Set();
  let changed = false;
  const topLevelIndexes = new Set();
  const topLevelMatchIndexes = new Set();
  for (const entryIndex of usableLlmEntryIndexes) {
    const existingEntry = existingEntries[entryIndex];
    if (Array.isArray(existingEntry.configs)) {
      for (const config of existingEntry.configs.filter(isRecord)) {
        representedIdentities.add(legacyChatConfigIdentity(config));
        for (const migrated of migratedConfigs) {
          if (!sameLegacyConfigSlot(config, migrated)) continue;
          validateLegacyCredentialCompatibility(config, migrated);
          if (hasCredentialMetadata(migrated)) {
            changed =
              mergeLegacyCredentialMetadata(config, migrated) ||
              changed;
            if (legacyChatConfigIdentity(config) ===
                legacyChatConfigIdentity(migrated)) {
              mergedCredentialMetadata.add(legacyChatConfigIdentity(migrated));
            }
          }
        }
      }
    } else {
      topLevelIndexes.add(entryIndex);
      const normalized = JSON.parse(
        prepareLegacyChatConfigs(JSON.stringify([existingEntry])).payload,
      )[0];
      for (const migrated of migratedConfigs) {
        if (!sameLegacyConfigSlot(normalized, migrated)) continue;
        validateLegacyCredentialCompatibility(normalized, migrated);
        if (normalized.key === migrated.key) {
          topLevelMatchIndexes.add(entryIndex);
          representedIdentities.add(
            legacyChatConfigIdentity(normalized, true),
          );
          if (hasCredentialMetadata(migrated)) {
            changed =
              mergeLegacyCredentialMetadata(normalized, migrated) ||
              changed;
            if (legacyChatConfigIdentity(normalized, true) ===
                legacyChatConfigIdentity(migrated)) {
              mergedCredentialMetadata.add(legacyChatConfigIdentity(migrated));
            }
          }
        }
      }
      existingEntry._migrationNormalizedConfig = normalized;
    }
  }

  for (const entryIndex of topLevelIndexes) {
    if (!topLevelMatchIndexes.has(entryIndex)) {
      throw new Error('Cannot safely merge legacy LLM configurations.');
    }
  }

  const matchedMigratedIdentities = new Set();
  for (const entryIndex of topLevelIndexes) {
    const entry = existingEntries[entryIndex];
    const normalized = entry._migrationNormalizedConfig;
    delete entry._migrationNormalizedConfig;
    const configs = isRecord(normalized) ? [normalized] : [];
    const represented = new Set(
      configs.map((config) => legacyChatConfigIdentity(config, true)),
    );
    for (const migrated of migratedConfigs) {
      const identity = legacyChatConfigIdentity(migrated);
      const belongsToTopLevel = sameLegacyConfigSlot(normalized, migrated) &&
        normalized.key === migrated.key;
      if (belongsToTopLevel) matchedMigratedIdentities.add(identity);
      if (mergedCredentialMetadata.has(identity) || !belongsToTopLevel) continue;
      if (represented.has(identity)) continue;
      represented.add(identity);
      configs.push(migrated);
      representedIdentities.add(identity);
      changed = true;
    }
    entry.configs = configs;
    delete entry.providerName;
    delete entry.host;
    delete entry.key;
    delete entry.models;
    changed = true;
  }

  if (topLevelIndexes.size > 0) {
    const topLevelDestination = existingEntries[[...topLevelIndexes][0]];
    const destinationIdentities = new Set(
      topLevelDestination.configs.filter(isRecord)
        .map((config) => legacyChatConfigIdentity(config)),
    );
    for (const migrated of migratedConfigs) {
      const identity = legacyChatConfigIdentity(migrated);
      if (matchedMigratedIdentities.has(identity) ||
          mergedCredentialMetadata.has(identity) ||
          representedIdentities.has(identity)) continue;
      if (destinationIdentities.has(identity)) continue;
      destinationIdentities.add(identity);
      topLevelDestination.configs.push(migrated);
      representedIdentities.add(identity);
      changed = true;
    }
  }

  const destinationIndex = usableLlmEntryIndexes[0];
  const destination = existingEntries[destinationIndex];
  if (!topLevelIndexes.has(destinationIndex) &&
      Array.isArray(destination.configs)) {
    for (const migrated of migratedConfigs) {
      const identity = legacyChatConfigIdentity(migrated);
      if (mergedCredentialMetadata.has(identity)) continue;
      if (!representedIdentities.has(identity)) {
        representedIdentities.add(identity);
        destination.configs.push(migrated);
        changed = true;
      }
    }
  }

  if (!changed) {
    return { metadata: { status: 'alreadyMigrated', corruptExisting } };
  }

  return {
    metadata: { status: 'write', corruptExisting },
    payload: JSON.stringify(existingEntries),
  };
}

function hasCredentialMetadata(config) {
  return (typeof config.credentialRef === 'string' && config.credentialRef) ||
    (typeof config.publicKey === 'string' && config.publicKey);
}

function validateLegacyCredentialCompatibility(existing, incoming) {
  if (typeof existing.credentialRef === 'string' && existing.credentialRef &&
      typeof incoming.credentialRef === 'string' && incoming.credentialRef &&
      existing.credentialRef !== incoming.credentialRef) {
    throw new Error('Conflicting legacy credential references.');
  }
  if (typeof existing.publicKey === 'string' && existing.publicKey &&
      typeof incoming.publicKey === 'string' && incoming.publicKey &&
      existing.publicKey !== incoming.publicKey) {
    throw new Error('Conflicting legacy credential metadata.');
  }
  if (typeof existing.credentialRef === 'string' && existing.credentialRef &&
      typeof incoming.key === 'string' && incoming.key) {
    throw new Error('Inline legacy key conflicts with secure credentials.');
  }
  if (typeof incoming.credentialRef === 'string' && incoming.credentialRef &&
      typeof existing.key === 'string' && existing.key) {
    throw new Error('Secure credentials conflict with an existing inline key.');
  }
  if (typeof existing.key === 'string' && existing.key &&
      typeof incoming.key === 'string' && incoming.key &&
      existing.key !== incoming.key) {
    throw new Error('Conflicting legacy provider credentials.');
  }
}

function mergeLegacyCredentialMetadata(existing, incoming) {
  let changed = false;
  for (const field of ['credentialRef', 'publicKey']) {
    if ((typeof existing[field] !== 'string' || existing[field] === '') &&
        typeof incoming[field] === 'string' && incoming[field]) {
      existing[field] = incoming[field];
      changed = true;
    }
  }
  return changed;
}

function sameLegacyConfigSlot(first, second) {
  const firstModelIds = stableLegacyModelIds(first);
  const secondModelIds = stableLegacyModelIds(second);
  return firstModelIds != null && secondModelIds != null &&
    (typeof first.providerName === 'string' ? first.providerName : '') ===
      (typeof second.providerName === 'string' ? second.providerName : '') &&
    (typeof first.host === 'string' ? first.host : '') ===
      (typeof second.host === 'string' ? second.host : '') &&
    JSON.stringify(firstModelIds) === JSON.stringify(secondModelIds);
}

function stableLegacyModelIds(config) {
  if (!Array.isArray(config.models)) return null;
  const ids = [];
  for (const model of config.models) {
    if (!isRecord(model) || typeof model.modelId !== 'string' ||
        model.modelId.length === 0) return null;
    ids.push(model.modelId);
  }
  return ids;
}

function legacyChatConfigIdentity(config, legacyFormat = false) {
  const models = Array.isArray(config.models) ? config.models : [];
  return JSON.stringify([
    typeof config.providerName === 'string' ? config.providerName : '',
    typeof config.host === 'string' ? config.host : '',
    typeof config.key === 'string' ? config.key : '',
    models.filter(isRecord).map((model) => {
      const typeConfig = isRecord(model.typeConfig)
        ? {...model.typeConfig}
        : {};
      if (model.temperature != null) typeConfig.temperature = model.temperature;
      const context = model.maxTokens ?? model.context;
      if (context != null) typeConfig.context = context;
      return [
        typeof model.name === 'string'
          ? model.name
          : typeof model.modelId === 'string'
            ? model.modelId
            : '',
        typeof model.modelId === 'string' ? model.modelId : '',
        typeof model.supportStream === 'boolean'
          ? model.supportStream
          : legacyFormat,
        canonicalLegacyIdentityValue(typeConfig),
      ];
    }),
  ]);
}

function canonicalLegacyIdentityValue(value) {
  if (Array.isArray(value)) return value.map(canonicalLegacyIdentityValue);
  if (isRecord(value)) {
    const canonical = {};
    for (const key of Object.keys(value).sort()) {
      canonical[key] = canonicalLegacyIdentityValue(value[key]);
    }
    return canonical;
  }
  return value;
}

function isUsableProviderConfig(config) {
  if (!isRecord(config) ||
      !isOptionalType(config.id, 'string') ||
      !isOptionalType(config.providerName, 'string') ||
      !isOptionalType(config.host, 'string') ||
      !isOptionalType(config.key, 'string') ||
      !isOptionalType(config.endpointType, 'string') ||
      (config.typeConfig != null && !isRecord(config.typeConfig))) {
    return false;
  }
  if (!isList(config.customParams, isUsableCustomParam) ||
      !isList(config.reasoningParams, isUsableReasoningParam)) return false;
  if (config.models == null) return true;
  return Array.isArray(config.models) && config.models.every(isUsableModel);
}

function isUsableModel(model) {
  return isRecord(model) &&
    isOptionalType(model.id, 'string') &&
    isOptionalType(model.name, 'string') &&
    isOptionalType(model.modelId, 'string') &&
    isOptionalType(model.selectedTrimPresetId, 'string') &&
    isOptionalType(model.endpointType, 'string') &&
    ['volumeMin', 'volumeMax', 'speedMin', 'speedMax', 'maxWordsPerRequest']
      .every((key) => model[key] == null || typeof model[key] === 'number') &&
    ['hasVolume', 'hasSpeed', 'supportStream']
      .every((key) => model[key] == null || typeof model[key] === 'boolean') &&
    (model.typeConfig == null || isRecord(model.typeConfig)) &&
    isList(model.voices, isUsableVoice) &&
    isList(model.customParams, isUsableCustomParam) &&
    isList(model.reasoningParams, isUsableReasoningParam);
}

function isUsableVoice(voice) {
  return isRecord(voice) &&
    isOptionalType(voice.name, 'string') &&
    isOptionalType(voice.id, 'string');
}

function isUsableCustomParam(param) {
  return isRecord(param) &&
    isOptionalType(param.paramName, 'string') &&
    isOptionalType(param.defaultValue, 'string') &&
    isOptionalType(param.type, 'string') &&
    isOptionalType(param.typeDefaultOverridden, 'boolean') &&
    isStringList(param.options) &&
    isStringList(param.optionOrder);
}

function isUsableReasoningParam(param) {
  if (!isRecord(param) || !isOptionalType(param.paramName, 'string')) {
    return false;
  }
  if (Object.prototype.hasOwnProperty.call(param, 'defaultValue') &&
      !Object.prototype.hasOwnProperty.call(param, 'options')) {
    return true;
  }
  return isOptionalType(param.enabled, 'boolean') &&
    isOptionalType(param.isReasoningToggle, 'boolean') &&
    isOptionalType(param.isEffortParam, 'boolean') &&
    isOptionalType(param.onValue, 'string') &&
    isOptionalType(param.offValue, 'string') &&
    isOptionalType(param.type, 'string') &&
    (param.options == null || Array.isArray(param.options)) &&
    (param.optionOrder == null || Array.isArray(param.optionOrder));
}

function isList(value, isValidItem) {
  return value == null || (Array.isArray(value) && value.every(isValidItem));
}

function isStringList(value) {
  return value == null ||
    (Array.isArray(value) && value.every((item) => typeof item === 'string'));
}

function isOptionalType(value, type) {
  return value == null || typeof value === type;
}

function fixProviderEntries(json) {
  let decoded;
  try {
    decoded = JSON.parse(json);
  } catch (error) {
    return { metadata: { status: 'parseError', error: String(error) } };
  }
  if (!Array.isArray(decoded)) return { metadata: { status: 'notList' } };

  const list = decoded.filter(isRecord);
  const existingIds = new Set(list
    .map((entry) => entry.id)
    .filter((id) => typeof id === 'string' && id.length > 0));
  let changed = list.length !== decoded.length;
  list.forEach(function (entry, index) {
    if (typeof entry.id !== 'string' || entry.id.length === 0) {
      const typeName = typeof entry.type === 'string' ? entry.type : 'unknown';
      const baseId = `migrated_${typeName}_${index}`;
      let replacementId = baseId;
      let suffix = 1;
      while (existingIds.has(replacementId)) {
        replacementId = `${baseId}_${suffix}`;
        suffix++;
      }
      entry.id = replacementId;
      existingIds.add(replacementId);
      changed = true;
    }

    if (Array.isArray(entry.configs)) {
      entry.configs.forEach(function (config) {
        if (!isRecord(config) || !Array.isArray(config.models)) return;
        config.models.forEach(function (model) {
          if (!isRecord(model) || !Array.isArray(model.customParams)) return;
          model.customParams.forEach(function (param) {
            if (isRecord(param) && param.type == null) {
              param.type = 'string';
              changed = true;
            }
          });
        });
      });
    }

    if (typeof entry.type !== 'string' || entry.type.length === 0) {
      entry.type = 'tts';
      changed = true;
    }
  });

  return {
    metadata: { status: 'ok', changed },
    payload: changed ? JSON.stringify(list) : null,
  };
}

function migrateProviderModelSettings(json) {
  let entries;
  try {
    entries = JSON.parse(json);
  } catch (error) {
    return { metadata: { status: 'parseError', error: String(error) } };
  }
  if (!Array.isArray(entries)) {
    return { metadata: { status: 'parseError', error: 'Expected a list.' } };
  }

  const configs = [];
  const models = [];
  let changed = false;
  entries.forEach(function (entry) {
    if (!isRecord(entry)) return;
    if (!Object.prototype.hasOwnProperty.call(entry, 'configs')) {
      const fields = [
        'providerName',
        'host',
        'key',
        'models',
        'typeConfig',
        'customParams',
        'reasoningParams',
        'endpointType',
      ];
      const config = {};
      fields.forEach((field) => {
        if (Object.prototype.hasOwnProperty.call(entry, field)) {
          config[field] = entry[field];
        }
      });
      entry.configs = ['providerName', 'host', 'key'].some((key) =>
        typeof config[key] === 'string' && config[key].length > 0,
      ) ? [config] : [];
      fields.forEach((field) => delete entry[field]);
      changed = true;
    }
    const entryConfigs = Array.isArray(entry.configs) ? entry.configs : [];
    entryConfigs.filter(isRecord).forEach(function (config) {
      configs.push(config);
      if (Array.isArray(config.models)) {
        models.push(...config.models.filter(isRecord));
      }
    });
  });

  changed = assignUniqueIds(configs, 'config') || changed;
  changed = assignUniqueIds(models, 'model') || changed;
  const normalized = JSON.stringify(entries);
  changed = normalized !== json || changed;
  return {
    metadata: { status: 'ok', changed },
    payload: changed ? normalized : null,
  };
}

function assignUniqueIds(items, prefix) {
  const counts = new Map();
  let changed = false;
  items.forEach(function (item) {
    const id = item.id;
    if (typeof id === 'string' && id.length > 0) {
      counts.set(id, (counts.get(id) || 0) + 1);
    }
  });
  items.forEach(function (item) {
    const id = item.id;
    if (typeof id !== 'string' || id.length === 0 || counts.get(id) !== 1) {
      item.id = `${prefix}_${newUuidV4()}`;
      changed = true;
    }
  });
  return changed;
}

function newUuidV4() {
  const bytes = new Uint8Array(16);
  self.crypto.getRandomValues(bytes);
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0'));
  return `${hex.slice(0, 4).join('')}-${hex.slice(4, 6).join('')}-` +
    `${hex.slice(6, 8).join('')}-${hex.slice(8, 10).join('')}-` +
    hex.slice(10, 16).join('');
}

function migrateLegacyConversations(json) {
  let conversations;
  try {
    conversations = JSON.parse(json);
  } catch (error) {
    return 'parse-error\n' + JSON.stringify(String(error));
  }
  if (!Array.isArray(conversations)) return 'not-list';

  let migrated = 0;
  let skipped = 0;
  conversations.forEach(function (conversation) {
    if (!isRecord(conversation)) {
      skipped++;
      return;
    }
    const messages = Array.isArray(conversation.messages)
      ? conversation.messages
      : [];
    messages.forEach(function (message) {
      if (!isRecord(message)) {
        skipped++;
        return;
      }
      if (message.role !== 'assistant') return;
      if (Array.isArray(message.blocks) && message.blocks.length > 0) return;

      try {
        const reasoningSections = asStringList(message.reasoningSections);
        const textChunks = asStringList(message.textSections);
        const toolCalls = asToolCalls(message.toolCalls);
        const toolCallRoundStarts = asIntList(message.toolCallRoundStarts);
        const blocks = legacyToBlocks(
          reasoningSections,
          textChunks,
          toolCalls,
          toolCallRoundStarts,
        );
        if (blocks.length > 0) {
          message.blocks = blocks;
          migrated++;
        }
      } catch (_) {
        // A malformed message is skipped while valid siblings still migrate.
        skipped++;
      }
    });
  });

  return 'ok:' + migrated + ':' + skipped + '\n' + JSON.stringify(conversations);
}

function asStringList(value) {
  if (value == null) return [];
  if (!Array.isArray(value) || value.some((item) => typeof item !== 'string')) {
    throw new TypeError('Expected a list of strings');
  }
  return value;
}

function asIntList(value) {
  if (value == null) return [];
  if (!Array.isArray(value) || value.some((item) => !Number.isInteger(item))) {
    throw new TypeError('Expected a list of integers');
  }
  return value;
}

function asToolCalls(value) {
  if (value == null) return [];
  if (!Array.isArray(value)) throw new TypeError('Expected a list of tool calls');
  return value.map(function (toolCall) {
    if (!isRecord(toolCall)) throw new TypeError('Expected a tool call object');
    if (toolCall.id != null && typeof toolCall.id !== 'string') {
      throw new TypeError('Tool call id must be a string');
    }
    if (toolCall.name != null && typeof toolCall.name !== 'string') {
      throw new TypeError('Tool call name must be a string');
    }
    if (toolCall.status != null && typeof toolCall.status !== 'string') {
      throw new TypeError('Tool call status must be a string');
    }
    if (toolCall.result != null && typeof toolCall.result !== 'string') {
      throw new TypeError('Tool call result must be a string');
    }

    const status = ['running', 'completed', 'error'].includes(toolCall.status)
      ? toolCall.status
      : 'pending';
    const normalized = {
      id: toolCall.id || '',
      name: toolCall.name || '',
      arguments: isRecord(toolCall.arguments) ? toolCall.arguments : {},
      status,
    };
    if (toolCall.result != null) normalized.result = toolCall.result;
    if (typeof toolCall.compactedAt === 'string') {
      const compactedAt = normalizeDateTime(toolCall.compactedAt);
      if (compactedAt != null) normalized.compactedAt = compactedAt;
    }
    return normalized;
  });
}

function normalizeDateTime(value) {
  // Dart parses a date-only DateTime as local midnight. JavaScript treats
  // ISO date-only strings as UTC, so add a local time before parsing to keep
  // the worker conversion equivalent on non-UTC browsers.
  const dateOnly = value.match(/^(\d{4})(?:-(\d{1,2})(?:-(\d{1,2}))?)?$/);
  const parseValue = dateOnly == null
    ? value
    : `${dateOnly[1]}-${(dateOnly[2] || '1').padStart(2, '0')}-` +
      `${(dateOnly[3] || '1').padStart(2, '0')}T00:00:00`;
  const milliseconds = Date.parse(parseValue);
  if (!Number.isFinite(milliseconds)) return null;
  const date = new Date(milliseconds);
  const hasZone = /(?:Z|[+-]\d{2}:?\d{2})$/i.test(value);
  const year = String(hasZone ? date.getUTCFullYear() : date.getFullYear())
    .padStart(4, '0');
  const month = String((hasZone ? date.getUTCMonth() : date.getMonth()) + 1)
    .padStart(2, '0');
  const day = String(hasZone ? date.getUTCDate() : date.getDate())
    .padStart(2, '0');
  const hours = String(hasZone ? date.getUTCHours() : date.getHours())
    .padStart(2, '0');
  const minutes = String(hasZone ? date.getUTCMinutes() : date.getMinutes())
    .padStart(2, '0');
  const seconds = String(hasZone ? date.getUTCSeconds() : date.getSeconds())
    .padStart(2, '0');
  const millisecond = String(
    hasZone ? date.getUTCMilliseconds() : date.getMilliseconds(),
  ).padStart(3, '0');
  let normalized = `${year}-${month}-${day}T${hours}:${minutes}:${seconds}.` +
    millisecond + (hasZone ? 'Z' : '');
  const fraction = value.match(/[T ]\d{2}:\d{2}:\d{2}\.(\d+)/);
  if (fraction != null) {
    const microseconds = (fraction[1] + '000000').slice(3, 6);
    if (/[1-9]/.test(microseconds)) {
      normalized = normalized.replace(/(\.\d{3})(Z?)$/, '$1' + microseconds + '$2');
    }
  }
  return normalized;
}

function legacyToBlocks(reasoningSections, textChunks, toolCalls, roundStarts) {
  const blocks = [];
  const validRoundStarts = hasValidToolCallRoundStarts(
    roundStarts,
    toolCalls.length,
  )
    ? roundStarts
    : [];
  const numRounds = validRoundStarts.length > 0
    ? validRoundStarts.length
    : (toolCalls.length > 0 ? 1 : 0);

  for (let i = 0; i < numRounds; i++) {
    if (i < reasoningSections.length) {
      blocks.push({
        type: 'reasoning',
        text: reasoningSections[i],
        isComplete: true,
      });
    }
    if (i < textChunks.length && textChunks[i].length > 0) {
      blocks.push({ type: 'text', text: textChunks[i] });
    }
    const start = validRoundStarts.length > 0 ? validRoundStarts[i] : i;
    const end = validRoundStarts.length > 0 && i + 1 < validRoundStarts.length
      ? validRoundStarts[i + 1]
      : toolCalls.length;
    for (let j = start; j < end && j < toolCalls.length; j++) {
      if (j < 0) throw new RangeError('Negative tool call index');
      const toolCall = toolCalls[j];
      const block = {
        type: 'tool_call',
        id: toolCall.id,
        name: toolCall.name,
        arguments: toolCall.arguments,
        status: toolCall.status,
      };
      if (toolCall.result != null) block.result = toolCall.result;
      if (toolCall.compactedAt != null) block.compactedAt = toolCall.compactedAt;
      blocks.push(block);
    }
  }

  const maxRemaining = Math.max(reasoningSections.length, textChunks.length);
  for (let i = numRounds; i < maxRemaining; i++) {
    if (i < reasoningSections.length) {
      blocks.push({
        type: 'reasoning',
        text: reasoningSections[i],
        isComplete: true,
      });
    }
    if (i < textChunks.length && textChunks[i].length > 0) {
      blocks.push({ type: 'text', text: textChunks[i] });
    }
  }
  return blocks;
}

function hasValidToolCallRoundStarts(roundStarts, toolCallCount) {
  if (roundStarts.length === 0) return false;
  if (toolCallCount === 0 || roundStarts[0] !== 0) return false;
  for (let i = 0; i < roundStarts.length; i++) {
    const start = roundStarts[i];
    if (start < 0 || start >= toolCallCount) return false;
    if (i > 0 && start <= roundStarts[i - 1]) return false;
  }
  return true;
}

function validateDataFormats(providerEntriesJson, conversationsJson) {
  const issues = [];
  validateProviderEntries(providerEntriesJson, issues);
  validateConversations(conversationsJson, issues);
  return issues;
}

function validateJsonBatchAndDataFormats(contents, providerEntriesIndex, conversationsIndex) {
  const parseErrors = [];
  let providerEntries;
  let providerEntriesParseFailed = false;
  let conversations;
  let conversationsParseFailed = false;
  contents.forEach(function (content, index) {
    try {
      const decoded = JSON.parse(content);
      if (index === providerEntriesIndex) providerEntries = decoded;
      if (index === conversationsIndex) conversations = decoded;
      parseErrors.push(null);
    } catch (error) {
      parseErrors.push(String(error));
      if (index === providerEntriesIndex) providerEntriesParseFailed = true;
      if (index === conversationsIndex) conversationsParseFailed = true;
    }
  });
  const issues = [];
  if (providerEntriesIndex != null) {
    validateProviderEntriesValue(
      providerEntries,
      providerEntriesParseFailed,
      issues,
    );
  }
  if (conversationsIndex != null) {
    validateConversationsValue(
      conversations,
      conversationsParseFailed,
      issues,
    );
  }
  return {
    parseErrors,
    issues,
  };
}

function checkDataIntegrity(providerEntriesJson) {
  if (providerEntriesJson == null || providerEntriesJson.length === 0) return [];

  let list;
  try {
    list = JSON.parse(providerEntriesJson);
    if (!Array.isArray(list)) return [];
  } catch (_) {
    return [];
  }

  const knownProviderTypes = ['llm', 'tts', 'ocr', 'asr', 'mcp', 'builtin'];
  const issues = [];
  for (let i = 0; i < list.length; i++) {
    const entry = list[i];
    if (!isRecord(entry)) continue;

    const type = entry.type;
    if (typeof type !== 'string' || type.length === 0) continue;
    if (!knownProviderTypes.includes(type)) {
      issues.push(issue(
        `provider_entries[${i}]: 未知的供应商类型 "${type}"，` +
          '应用可能无法正常使用该供应商',
        'warning',
        'provider_entries',
      ));
    }
  }
  return issues;
}

function validateProviderEntries(json, issues) {
  if (json == null || json.length === 0) return;
  let list;
  try {
    list = JSON.parse(json);
  } catch (_) {
    validateProviderEntriesValue(null, true, issues);
    return;
  }
  validateProviderEntriesValue(list, false, issues);
}

function validateProviderEntriesValue(list, parseFailed, issues) {
  if (parseFailed || !Array.isArray(list)) {
    issues.push(issue(
      'provider_entries 数据格式错误：不是合法的 JSON 数组',
      'error',
      'provider_entries',
    ));
    return;
  }

  list.forEach(function (entry, i) {
    if (!isRecord(entry)) {
      issues.push(issue(
        `provider_entries[${i}]: 条目为 null 或类型无效`,
        'error',
        'provider_entries',
      ));
      return;
    }

    if (typeof entry.id !== 'string' || entry.id.length === 0) {
      issues.push(issue(
        `provider_entries[${i}]: id 字段缺失或为空`,
        'error',
        'provider_entries',
      ));
    }
    if (typeof entry.type !== 'string' || entry.type.length === 0) {
      issues.push(issue(
        `provider_entries[${i}]: type 字段缺失或为空`,
        'warning',
        'provider_entries',
      ));
    }
    if (typeof entry.name !== 'string' || entry.name.length === 0) {
      issues.push(issue(
        `provider_entries[${i}]: name 字段缺失或为空`,
        'warning',
        'provider_entries',
      ));
    }

    const rawConfigs = entry.configs;
    validateNestedList(entry, 'configs', i, issues);
    if (Array.isArray(rawConfigs)) {
      rawConfigs.forEach(function (config, ci) {
        if (!isRecord(config)) return;
        const rawModels = config.models;
        if (config.typeConfig != null && !isRecord(config.typeConfig)) {
          issues.push(issue(
            `provider_entries[${i}].configs[${ci}].typeConfig: ` +
              '字段不是合法对象',
            'error',
            'provider_entries',
          ));
        }
        validateNestedList(
          config,
          'customParams',
          i,
          issues,
          `provider_entries[${i}].configs[${ci}].customParams`,
        );
        validateNestedList(
          config,
          'reasoningParams',
          i,
          issues,
          `provider_entries[${i}].configs[${ci}].reasoningParams`,
        );
        validateNestedList(
          config,
          'models',
          i,
          issues,
          `provider_entries[${i}].configs[${ci}].models`,
        );
        if (!Array.isArray(rawModels)) return;

        rawModels.forEach(function (model, mi) {
          if (!isRecord(model)) return;
          const modelPath = `provider_entries[${i}].configs[${ci}].models[${mi}]`;
          validateModelFields(model, modelPath, i, issues);
        });
      });
    }

    if (!Object.prototype.hasOwnProperty.call(entry, 'configs')) {
      const legacyModels = entry.models;
      validateNestedList(
        entry,
        'models',
        i,
        issues,
        `provider_entries[${i}].models`,
      );
      if (Array.isArray(legacyModels)) {
        legacyModels.forEach(function (model, mi) {
          if (!isRecord(model)) return;
          validateModelFields(
            model,
            `provider_entries[${i}].models[${mi}]`,
            i,
            issues,
          );
        });
      }
    }
  });
}

function validateConversations(json, issues) {
  if (json == null || json.length === 0) return;
  let list;
  try {
    list = JSON.parse(json);
  } catch (_) {
    validateConversationsValue(null, true, issues);
    return;
  }
  validateConversationsValue(list, false, issues);
}

function validateConversationsValue(list, parseFailed, issues) {
  if (parseFailed || !Array.isArray(list)) {
    issues.push(issue(
      'conversations 数据格式错误：不是合法的 JSON 数组',
      'error',
      'conversations',
    ));
    return;
  }

  list.forEach(function (conversation, i) {
    if (!isRecord(conversation)) {
      issues.push(issue(
        `conversations[${i}]: 会话为 null 或类型无效`,
        'error',
        'conversations',
      ));
      return;
    }
    if (typeof conversation.id !== 'string' || conversation.id.length === 0) {
      issues.push(issue(
        `conversations[${i}]: id 字段缺失`,
        'error',
        'conversations',
      ));
    }
    if (conversation.messages == null) {
      issues.push(issue(
        `conversations[${i}]: messages 字段缺失`,
        'warning',
        'conversations',
      ));
    } else if (!Array.isArray(conversation.messages)) {
      issues.push(issue(
        `conversations[${i}]: messages 字段不是合法列表`,
        'error',
        'conversations',
      ));
    }
  });
}

function validateNestedList(parent, fieldName, entryIndex, issues, fieldPath) {
  const list = parent[fieldName];
  if (list == null) return;
  if (!Array.isArray(list)) {
    issues.push(issue(
      `${fieldPath || `provider_entries[${entryIndex}].${fieldName}`}: ` +
        '字段不是合法列表',
      'error',
      'provider_entries',
    ));
    return;
  }
  list.forEach(function (item, itemIndex) {
    if (!isRecord(item)) {
      issues.push(issue(
        `${fieldPath || `provider_entries[${entryIndex}].${fieldName}`}[${itemIndex}]: 条目不是合法对象，可能会导致解析闪退`,
        'error',
        'provider_entries',
      ));
    }
  });
}

function validateModelFields(model, modelPath, entryIndex, issues) {
  validateNestedList(
    model,
    'customParams',
    entryIndex,
    issues,
    `${modelPath}.customParams`,
  );
  validateNestedList(
    model,
    'voices',
    entryIndex,
    issues,
    `${modelPath}.voices`,
  );
  validateNestedList(
    model,
    'reasoningParams',
    entryIndex,
    issues,
    `${modelPath}.reasoningParams`,
  );
  if (model.typeConfig != null && !isRecord(model.typeConfig)) {
    issues.push(issue(
      `${modelPath}.typeConfig: 字段不是合法对象`,
      'error',
      'provider_entries',
    ));
  }
}

function isRecord(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function issue(message, severity, dataKey) {
  return { message, severity, dataKey };
}
