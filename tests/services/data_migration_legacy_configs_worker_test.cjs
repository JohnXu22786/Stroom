const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function mergeLegacyConfigs(migratedConfigs, existingEntries) {
  const workerSource = fs.readFileSync(
    path.resolve(__dirname, '../../web/data_integrity_json_worker.js'),
    'utf8',
  );
  let onMessage;
  const messages = [];
  const context = {
    self: {
      addEventListener: (_event, handler) => { onMessage = handler; },
      postMessage: (message) => messages.push(message),
    },
  };
  vm.runInNewContext(workerSource, context);
  onMessage({data: [
    'mergeLegacyChatConfigs',
    JSON.stringify(migratedConfigs),
    JSON.stringify(existingEntries),
  ]});
  const [metadataJson, payloadJson] = messages[0].split('\n');
  return {
    metadata: JSON.parse(metadataJson),
    payload: payloadJson ? JSON.parse(payloadJson) : null,
  };
}

function prepareLegacyConfigs(legacyConfigs) {
  const workerSource = fs.readFileSync(
    path.resolve(__dirname, '../../web/data_integrity_json_worker.js'),
    'utf8',
  );
  let onMessage;
  const messages = [];
  const context = {
    self: {
      addEventListener: (_event, handler) => { onMessage = handler; },
      postMessage: (message) => messages.push(message),
    },
  };
  vm.runInNewContext(workerSource, context);
  onMessage({data: ['prepareLegacyChatConfigs', JSON.stringify(legacyConfigs)]});
  const [metadataJson, payloadJson] = messages[0].split('\n');
  return {
    metadata: JSON.parse(metadataJson),
    payload: payloadJson ? JSON.parse(payloadJson) : null,
  };
}

function legacyConfig(temperature) {
  return {
    providerName: 'Legacy provider',
    host: 'https://legacy.example.com',
    key: 'legacy-key',
    models: [{
      name: 'legacy-model',
      modelId: 'legacy-model',
      supportStream: true,
      typeConfig: {temperature, customSetting: temperature},
    }],
  };
}

test('web migration preserves distinct model settings and removes duplicates', () => {
  const existingConfig = legacyConfig(0.2);
  existingConfig.id = 'existing_config';
  delete existingConfig.models[0].supportStream;
  const existingEntries = [{
    id: 'existing_llm',
    type: 'llm',
    name: 'Custom LLM',
    configs: [existingConfig],
  }];
  const mergeIntoExisting = mergeLegacyConfigs(
    [legacyConfig(0.2), legacyConfig(0.7), legacyConfig(0.7)],
    existingEntries,
  );
  assert.equal(mergeIntoExisting.metadata.status, 'write');
  assert.deepEqual(
    mergeIntoExisting.payload[0].configs.map(
      (config) => config.models[0].typeConfig.temperature,
    ),
    [0.2, 0.2, 0.7],
  );
  assert.deepEqual(
    mergeIntoExisting.payload[0].configs.map(
      (config) => config.models[0].supportStream ?? false,
    ),
    [false, true, true],
  );
  assert.deepEqual(
    mergeIntoExisting.payload[0].configs.map(
      (config) => config.models[0].typeConfig.customSetting,
    ),
    [0.2, 0.2, 0.7],
  );

  const legacyTopLevelEntry = mergeLegacyConfigs(
    [legacyConfig(0.2), legacyConfig(0.7)],
    [{
      id: 'legacy_llm',
      type: 'llm',
      name: 'Legacy LLM',
      providerName: 'Legacy provider',
      host: 'https://legacy.example.com',
      key: 'legacy-key',
      models: [{
        name: 'legacy-model',
        modelId: 'legacy-model',
        temperature: 0.2,
        typeConfig: {context: 4000},
      }],
    }],
  );
  assert.equal(legacyTopLevelEntry.metadata.status, 'write');
  assert.deepEqual(
    legacyTopLevelEntry.payload[0].configs.map(
      (config) => config.models[0].typeConfig.temperature,
    ),
    [0.2, 0.2, 0.7],
  );
  assert.equal(
    legacyTopLevelEntry.payload[0].configs[0].models[0].typeConfig.context,
    4000,
  );

  const createNewEntry = mergeLegacyConfigs(
    [legacyConfig(0.7), legacyConfig(0.7)],
    [],
  );
  assert.equal(createNewEntry.metadata.status, 'write');
  assert.equal(createNewEntry.payload[0].configs.length, 1);
});

test('web migration marks mixed corrupt provider entries for quarantine', () => {
  const merged = mergeLegacyConfigs(
    [legacyConfig(0.7)],
    [{id: 'existing_ocr', type: 'ocr', name: 'OCR', configs: []}, 'corrupt'],
  );

  assert.equal(merged.metadata.corruptExisting, true);
  assert.deepEqual(
    merged.payload.map((entry) => entry.id),
    ['existing_ocr', 'migrated_llm'],
  );
});

test('web migration preserves model names and credential metadata', () => {
  const prepared = prepareLegacyConfigs([{
    providerName: 'Exact provider',
    host: 'https://api.example.test',
    key: '',
    credentialRef: 'safe-credential-reference',
    publicKey: 'safe-public-key-metadata',
    models: [{modelId: '', name: 'Model B'}],
  }]);
  assert.equal(prepared.payload[0].models[0].modelId, 'Model B');
  assert.equal(prepared.payload[0].models[0].name, 'Model B');

  const merged = mergeLegacyConfigs(prepared.payload, [{
    id: 'existing-llm',
    type: 'llm',
    name: 'Existing providers',
    configs: [{
      id: 'existing-config',
      providerName: 'Exact provider',
      host: 'https://api.example.test',
      key: '',
      models: [{name: 'Model B', modelId: 'Model B', supportStream: true}],
    }],
  }]);
  assert.equal(merged.payload[0].configs.length, 1);
  assert.equal(
    merged.payload[0].configs[0].credentialRef,
    'safe-credential-reference',
  );
  assert.equal(
    merged.payload[0].configs[0].publicKey,
    'safe-public-key-metadata',
  );
});

test('web migration keeps metadata from duplicate legacy configs', () => {
  const prepared = prepareLegacyConfigs([
    {
      providerName: 'Duplicate provider',
      host: 'https://duplicate.example.test',
      key: '',
      models: [{modelId: 'same-model'}],
    },
    {
      providerName: 'Duplicate provider',
      host: 'https://duplicate.example.test',
      key: '',
      credentialRef: 'safe-reference',
      publicKey: 'safe-public-key',
      models: [{modelId: 'same-model'}],
    },
  ]);
  const merged = mergeLegacyConfigs(prepared.payload, []);
  assert.equal(merged.payload[0].configs.length, 1);
  assert.equal(merged.payload[0].configs[0].credentialRef, 'safe-reference');
  assert.equal(merged.payload[0].configs[0].publicKey, 'safe-public-key');
});

test('web migration preserves metadata when an existing config has no models', () => {
  const prepared = prepareLegacyConfigs([{
    providerName: 'Empty models provider',
    host: 'https://empty-models.example.test',
    key: '',
    credentialRef: 'empty-models-reference',
    models: [],
  }]);
  const merged = mergeLegacyConfigs(prepared.payload, [{
    id: 'existing-llm',
    type: 'llm',
    name: 'Existing providers',
    configs: [{
      providerName: 'Empty models provider',
      host: 'https://empty-models.example.test',
      key: '',
      models: [],
    }],
  }]);
  assert.equal(
    merged.payload[0].configs[0].credentialRef,
    'empty-models-reference',
  );
});

test('web migration keeps configs with their matching top-level LLM entries', () => {
  const incoming = prepareLegacyConfigs([
    {
      providerName: 'First provider',
      host: 'https://first.example.test',
      key: '',
      models: [{modelId: 'first-model'}],
    },
    {
      providerName: 'Second provider',
      host: 'https://second.example.test',
      key: '',
      models: [{modelId: 'second-model'}],
    },
  ]);
  const merged = mergeLegacyConfigs(incoming.payload, [
    {
      id: 'first-llm',
      type: 'llm',
      name: 'First provider',
      providerName: 'First provider',
      host: 'https://first.example.test',
      key: '',
      models: [{modelId: 'first-model'}],
    },
    {
      id: 'second-llm',
      type: 'llm',
      name: 'Second provider',
      providerName: 'Second provider',
      host: 'https://second.example.test',
      key: '',
      models: [{modelId: 'second-model'}],
    },
  ]);
  assert.ok(merged.payload[0].configs.every((config) =>
    config.providerName === 'First provider'));
  assert.ok(merged.payload[1].configs.every((config) =>
    config.providerName === 'Second provider'));
});

test('web migration avoids configs already represented in another LLM entry', () => {
  const incoming = prepareLegacyConfigs([
    {
      providerName: 'Legacy provider',
      host: 'https://legacy.example.test',
      key: '',
      models: [{modelId: 'legacy-model'}],
    },
    {
      providerName: 'Modern provider',
      host: 'https://modern.example.test',
      key: '',
      models: [{modelId: 'modern-model'}],
    },
  ]);
  const merged = mergeLegacyConfigs(incoming.payload, [
    {
      id: 'modern-llm',
      type: 'llm',
      name: 'Modern provider',
      configs: [{
        providerName: 'Modern provider',
        host: 'https://modern.example.test',
        key: '',
        models: [{modelId: 'modern-model', supportStream: true}],
      }],
    },
    {
      id: 'legacy-llm',
      type: 'llm',
      name: 'Legacy provider',
      providerName: 'Legacy provider',
      host: 'https://legacy.example.test',
      key: '',
      models: [{modelId: 'legacy-model'}],
    },
  ]);
  assert.equal(merged.payload[0].configs.length, 1);
  assert.equal(merged.payload[1].configs.length, 1);
  assert.equal(merged.payload[1].configs[0].providerName, 'Legacy provider');
});

test('web migration replaces empty credential metadata', () => {
  const prepared = prepareLegacyConfigs([{
    providerName: 'Empty metadata provider',
    host: 'https://empty-metadata.example.test',
    key: '',
    credentialRef: 'incoming-reference',
    publicKey: 'incoming-public-key',
    models: [{modelId: 'same-model'}],
  }]);
  const merged = mergeLegacyConfigs(prepared.payload, [{
    id: 'existing-llm',
    type: 'llm',
    name: 'Existing providers',
    configs: [{
      providerName: 'Empty metadata provider',
      host: 'https://empty-metadata.example.test',
      key: '',
      credentialRef: '',
      publicKey: '',
      models: [{modelId: 'same-model', supportStream: true}],
    }],
  }]);
  assert.equal(merged.payload[0].configs[0].credentialRef, 'incoming-reference');
  assert.equal(merged.payload[0].configs[0].publicKey, 'incoming-public-key');
});

test('web migration replaces invalid credential metadata', () => {
  const prepared = prepareLegacyConfigs([{
    providerName: 'Invalid metadata provider',
    host: 'https://invalid-metadata.example.test',
    key: '',
    credentialRef: 'valid-reference',
    publicKey: 'valid-public-key',
    models: [{modelId: 'same-model'}],
  }]);
  const merged = mergeLegacyConfigs(prepared.payload, [{
    id: 'existing-llm',
    type: 'llm',
    name: 'Existing providers',
    configs: [{
      providerName: 'Invalid metadata provider',
      host: 'https://invalid-metadata.example.test',
      key: '',
      credentialRef: 7,
      publicKey: false,
      models: [{modelId: 'same-model', supportStream: true}],
    }],
  }]);
  assert.equal(merged.payload[0].configs[0].credentialRef, 'valid-reference');
  assert.equal(merged.payload[0].configs[0].publicKey, 'valid-public-key');
});

test('web migration retains model settings when merging credential metadata', () => {
  const prepared = prepareLegacyConfigs([{
    providerName: 'Settings provider',
    host: 'https://settings.example.test',
    key: '',
    credentialRef: 'settings-reference',
    models: [{modelId: 'same-model', temperature: 0.8}],
  }]);
  const merged = mergeLegacyConfigs(prepared.payload, [{
    id: 'existing-llm',
    type: 'llm',
    name: 'Existing providers',
    configs: [{
      providerName: 'Settings provider',
      host: 'https://settings.example.test',
      key: '',
      models: [{modelId: 'same-model', typeConfig: {temperature: 0.2}}],
    }],
  }]);
  const migrated = merged.payload[0].configs.find((config) =>
    config.models[0].typeConfig.temperature === 0.8);
  assert.equal(migrated.credentialRef, 'settings-reference');
});

test('web migration preserves a legacy name when the model ID matches', () => {
  const prepared = prepareLegacyConfigs([{
    providerName: 'Named model provider',
    host: 'https://named-model.example.test',
    key: '',
    models: [{modelId: 'same-model', name: 'Legacy name'}],
  }]);
  const merged = mergeLegacyConfigs(prepared.payload, [{
    id: 'existing-llm',
    type: 'llm',
    name: 'Existing providers',
    configs: [{
      providerName: 'Named model provider',
      host: 'https://named-model.example.test',
      key: '',
      models: [{
        modelId: 'same-model',
        name: 'Existing name',
        supportStream: true,
      }],
    }],
  }]);
  assert.ok(merged.payload[0].configs.some((config) =>
    config.models[0].name === 'Legacy name'));
});

test('web migration keeps duplicate model IDs with distinct legacy names', () => {
  const prepared = prepareLegacyConfigs([
    {
      providerName: 'Duplicate provider',
      host: 'https://duplicate.example.test',
      key: '',
      models: [{modelId: 'same-model', name: 'First name'}],
    },
    {
      providerName: 'Duplicate provider',
      host: 'https://duplicate.example.test',
      key: '',
      models: [{modelId: 'same-model', name: 'Second name'}],
    },
  ]);
  const merged = mergeLegacyConfigs(prepared.payload, []);
  assert.deepEqual(
    merged.payload[0].configs.map((config) => config.models[0].name),
    ['First name', 'Second name'],
  );
});

test('web migration rejects conflicting credential sources across LLM entries', () => {
  const incoming = [{
    providerName: 'Matching provider',
    host: 'https://matching.example.test',
    key: 'incoming-key',
    models: [{name: 'matching-model', modelId: 'matching-model'}],
  }];
  const entries = [
    {
      id: 'first-llm',
      type: 'llm',
      name: 'First LLM entry',
      configs: [{
        providerName: 'Unrelated provider',
        host: 'https://unrelated.example.test',
        key: 'unrelated-key',
        models: [{name: 'unrelated-model', modelId: 'unrelated-model'}],
      }],
    },
    {
      id: 'second-llm',
      type: 'llm',
      name: 'Second LLM entry',
      configs: [{
        providerName: 'Matching provider',
        host: 'https://matching.example.test',
        key: 'existing-key',
        models: [{name: 'matching-model', modelId: 'matching-model'}],
      }],
    },
  ];
  assert.throws(
    () => mergeLegacyConfigs(incoming, entries),
    /Conflicting legacy provider credentials/,
  );

  assert.throws(
    () => mergeLegacyConfigs([{
      ...incoming[0],
      key: 'inline-legacy-key',
    }], [{
      id: 'secure-llm',
      type: 'llm',
      name: 'Secure LLM',
      configs: [{
        providerName: 'Matching provider',
        host: 'https://matching.example.test',
        key: '',
        credentialRef: 'existing-reference',
        models: [{name: 'matching-model', modelId: 'matching-model'}],
      }],
    }]),
    /Inline legacy key conflicts with secure credentials/,
  );

  assert.throws(
    () => mergeLegacyConfigs([{
      ...incoming[0],
      key: '',
      credentialRef: 'incoming-reference',
    }], [{
      id: 'inline-llm',
      type: 'llm',
      name: 'Inline LLM',
      configs: [{
        providerName: 'Matching provider',
        host: 'https://matching.example.test',
        key: 'existing-inline-key',
        models: [{name: 'matching-model', modelId: 'matching-model'}],
      }],
    }]),
    /Secure credentials conflict with an existing inline key/,
  );
});
