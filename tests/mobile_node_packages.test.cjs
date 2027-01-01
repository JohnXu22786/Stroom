'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const tar = require('../tools/mobile-runtime/node_modules/tar');
const { manage, transpileTypescript } = require('../assets/mobile-node/packages.bundle.cjs');

test('bundled TypeScript transpiler erases types and preserves ESM semantics', () => {
  const filename = '/mcp-packages/.stroom-scripts/test/server.ts';
  const source = "import { platform } from 'node:os'; type Value = string; export const value: Value = await Promise.resolve(platform()); const url = import.meta.url; const filenameUrl = import.meta.filename; const dirnameUrl = import.meta.dirname; const literal = \"import.meta.url\"; const matcher = /import.meta.url/; if (platform()) /import.meta.url/.test(''); const regexFunction = () => /import.meta.url/.test(''); if (platform()) {} else /import.meta.url/.test(''); // import.meta.url in a comment\nconst template = `url=${import.meta.url}`; export const filename = __filename; export const cwd = require('node:path').dirname(__filename);";
  const result = transpileTypescript(source, filename);
  assert.doesNotMatch(result, /type Value|: Value/);
  assert.match(result, /import \{ platform \} from ['"]node:os['"]/);
  assert.match(result, /await Promise\.resolve/);
  assert.match(result, /file:\/\/\/mcp-packages\/\.stroom-scripts\/test\/server\.ts/);
  assert.match(result, /const filenameUrl = "\/mcp-packages\/\.stroom-scripts\/test\/server\.ts"/);
  assert.match(result, /const dirnameUrl = "\/mcp-packages\/\.stroom-scripts\/test"/);
  assert.match(result, /const literal = "import\.meta\.url"/);
  assert.match(result, /const matcher = \/import\.meta\.url\//);
  assert.match(result, /if \(platform\(\)\) \/import\.meta\.url\//);
  assert.match(result, /const regexFunction = \(\) => \/import\.meta\.url\//);
  assert.match(result, /else \/import\.meta\.url\//);
  assert.match(result, /\/\/ import\.meta\.url in a comment/);
  assert.match(result, /const __filename = "\/mcp-packages\/\.stroom-scripts\/test\/server\.ts"/);
});

test('transpiler does not inject conflicting CommonJS compatibility bindings', () => {
  const source = 'const require = 1; const __filename = 2; const __dirname = 3;';
  const result = transpileTypescript(source, '/mcp-packages/.stroom-scripts/test/server.ts');
  assert.doesNotMatch(result, /createRequire|const __filename = "\/mcp-packages/);
  assert.match(result, /const require = 1/);
});

test('transpiler recognizes imported compatibility binding names', () => {
  const source = "import { createRequire as require } from 'node:module'; import { basename as __dirname } from 'node:path'; require(import.meta.url); console.log(__dirname);";
  const result = transpileTypescript(source, '/mcp-packages/.stroom-scripts/test/server.ts');
  assert.doesNotMatch(result, /const require =|const __dirname =/);
  assert.match(result, /createRequire as require/);
  assert.match(result, /basename as __dirname/);
});

test('transpiler ignores comments, strings, and regex bodies when detecting declarations', () => {
  const source = "// const require = 1;\nconst text = 'const __filename = 2'; const pattern = /const require = ignored/; require('node:path');";
  const result = transpileTypescript(source, '/mcp-packages/.stroom-scripts/test/server.ts');
  assert.match(result, /const require = __stroomCreateRequire/);
});

test('transpiler recognizes destructured compatibility bindings', () => {
  const source = "const { require } = bindings; require('node:path');";
  const result = transpileTypescript(source, '/mcp-packages/.stroom-scripts/test/server.ts');
  assert.doesNotMatch(result, /createRequire|import \{ createRequire/);
  assert.match(result, /const \{ require \} = bindings/);
});

test('nested declarations do not suppress module compatibility bindings', () => {
  const source = "function helper() { const require = localRequire; const __filename = 'nested'; } require('node:path'); console.log(__filename);";
  const result = transpileTypescript(source, '/mcp-packages/.stroom-scripts/test/server.ts');
  assert.match(result, /const require = __stroomCreateRequire/);
  assert.match(result, /const __filename = "\/mcp-packages\/\.stroom-scripts\/test\/server\.ts"/);
});

test('type-only declarations do not suppress runtime compatibility bindings', () => {
  const source = "declare const require: (name: string) => unknown; import type { require as typedRequire } from 'node:module'; require('node:path');";
  const result = transpileTypescript(source, '/mcp-packages/.stroom-scripts/test/server.ts');
  assert.match(result, /const require = __stroomCreateRequire/);
  assert.doesNotMatch(result, /typedRequire|declare const require/);
});

test('transpiler keeps a TypeScript shebang before compatibility imports', () => {
  const filename = '/mcp-packages/.stroom-scripts/test/server.ts';
  const output = transpileTypescript('#!/usr/bin/env node\nconst path = require("node:path");', filename);
  assert.ok(output.startsWith('#!/usr/bin/env node\n'));
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'stroom-ts-shebang-'));
  const modulePath = path.join(directory, 'server.mjs');
  try {
    fs.writeFileSync(modulePath, output);
    execFileSync(process.execPath, ['--check', modulePath]);
  } finally {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

function registry(t) {
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'mobile-registry-'));
  t.after(() => fs.rmSync(temp, { recursive: true, force: true }));
  const root = path.join(temp, 'mcp-packages');
  const responses = new Map();
  t.mock.method(global, 'fetch', async url => {
    const key = decodeURIComponent(new URL(url).pathname.slice(1));
    const body = responses.get(key);
    return new Response(Buffer.isBuffer(body) ? body : JSON.stringify(body),
      { status: body ? 200 : 404 });
  });
  function publish(name, version, dependencies = {}, link = false, peerDependencies = {}) {
    const manifest = { name, version, dependencies, peerDependencies, bin: 'index.js',
      scripts: { postinstall: 'exit 1' } };
    const cwd = fs.mkdtempSync(path.join(temp, 'fixture-'));
    const dir = path.join(cwd, 'package');
    fs.mkdirSync(dir);
    fs.writeFileSync(path.join(dir, 'package.json'), JSON.stringify(manifest));
    fs.writeFileSync(path.join(dir, 'index.js'), name === 'dep'
      ? 'module.exports = 42;' : "module.exports = require('dep');");
    if (link) fs.symlinkSync('../outside', path.join(dir, 'link'));
    const file = path.join(cwd, 'fixture.tgz');
    tar.c({ cwd, file, sync: true, gzip: true }, ['package']);
    const bytes = fs.readFileSync(file);
    const key = name + '-' + version + '.tgz';
    responses.set(key, bytes);
    const packument = responses.get(name) || { versions: {} };
    packument['dist-tags'] = { latest: version };
    const dist = {
      tarball: 'https://registry.npmjs.org/' + key,
      integrity: 'sha512-' + crypto.createHash('sha512').update(bytes).digest('base64'),
    };
    packument.versions[version] = { ...manifest, dist };
    responses.set(name, packument);
    return dist;
  }
  return { root, publish, run: (action, spec = '@demo/tool') => manage({ action, root, spec }) };
}

test('scoped package lifecycle uses the installed JS dependency without scripts', async t => {
  const { run, root, publish } = registry(t);
  const missing = { name: '@demo/tool', version: null, bytes: 0 };
  assert.deepEqual(await run('status'), missing);
  publish('dep', '1.2.0');
  publish('dep', '2.0.0');
  publish('@demo/tool', '1.0.0', { dep: '^1' });
  publish('@demo/tool', '2.0.0', { dep: '^2' });
  const installed = await run('install', '@demo/tool@1.0.0');
  assert.equal(installed.version, '1.0.0');
  assert.ok(installed.bytes > 0);
  assert.deepEqual(await run('status'), installed);
  const dir = path.join(root, '@demo/tool');
  assert.equal(require(path.join(dir, 'index.js')), 42);
  assert.equal(require(path.join(dir, 'node_modules/dep/package.json')).version, '1.2.0');
  assert.equal((await run('update', '@demo/tool@latest')).version, '2.0.0');
  assert.deepEqual(await run('remove'), missing);
  assert.deepEqual(await run('status'), missing);
});

test('recovers an interrupted package replacement before reporting status', async t => {
  const { run, root, publish } = registry(t);
  publish('@demo/tool', '1.0.0');
  const installed = await run('install');
  const target = path.join(root, '@demo/tool');
  const interrupted = path.join(root, '@demo', '.install-tool~interrupted');
  fs.mkdirSync(path.dirname(interrupted), { recursive: true });
  fs.mkdirSync(interrupted);
  fs.renameSync(target, path.join(interrupted, 'previous'));
  fs.mkdirSync(path.join(interrupted, 'next'));
  fs.writeFileSync(path.join(interrupted, 'next', 'partial.txt'), 'partial');

  assert.deepEqual(await run('status'), installed);
  assert.equal(fs.existsSync(interrupted), false);
  assert.equal(fs.existsSync(path.join(target, 'partial.txt')), false);

  const sibling = path.join(root, '@demo', 'tool-other');
  const siblingStage = path.join(root, '@demo', '.install-tool-other~interrupted');
  fs.mkdirSync(path.join(siblingStage, 'previous'), { recursive: true });
  fs.writeFileSync(path.join(siblingStage, 'previous', 'package.json'), JSON.stringify({
    name: '@demo/tool-other', version: '2.0.0',
  }));
  assert.deepEqual(await run('status'), installed);
  assert.equal(fs.existsSync(siblingStage), true);
  assert.deepEqual(await run('status', '@demo/tool-other'), {
    name: '@demo/tool-other', version: '2.0.0',
    bytes: Buffer.byteLength(JSON.stringify({ name: '@demo/tool-other', version: '2.0.0' })),
  });
  assert.equal(fs.existsSync(siblingStage), false);
  assert.equal(fs.existsSync(sibling), true);
});

test('failed update preserves previous install and rejects links and nonregistry dependencies', async t => {
  const { run, publish } = registry(t);
  publish('@demo/tool', '1.0.0');
  const installed = await run('install');
  publish('@demo/tool', '2.0.0').integrity = 'sha512-bad';
  await assert.rejects(run('update'), /integrity/i);
  publish('@demo/tool', '3.0.0', {}, true);
  await assert.rejects(run('update'), /archive/i);
  publish('@demo/tool', '4.0.0', { dep: 'file:../local' });
  await assert.rejects(run('update'), /dependency/i);
  assert.deepEqual(await run('status'), installed);
});

test('network failures preserve the installed package and a later retry recovers', async t => {
  const { run, publish } = registry(t);
  publish('@demo/tool', '1.0.0');
  const installed = await run('install');
  publish('@demo/tool', '2.0.0');
  const registryFetch = global.fetch;
  let failNext = true;
  t.mock.method(global, 'fetch', async (url, options) => {
    if (failNext) {
      failNext = false;
      throw Object.assign(new Error('fetch failed'), {
        cause: Object.assign(new Error('network unavailable'), { code: 'ENETUNREACH' }),
      });
    }
    return registryFetch(url, options);
  });

  await assert.rejects(run('update'), error => error.cause?.code === 'ENETUNREACH');
  assert.deepEqual(await run('status'), installed);
  assert.equal((await run('update')).version, '2.0.0');
});

test('a corrupt installed manifest can be replaced and read successfully', async t => {
  const { run, root, publish } = registry(t);
  publish('@demo/tool', '1.0.0');
  await run('install');
  fs.writeFileSync(path.join(root, '@demo', 'tool', 'package.json'), '{broken');
  await assert.rejects(run('status'), SyntaxError);

  publish('@demo/tool', '2.0.0');
  assert.equal((await run('install')).version, '2.0.0');
  assert.equal((await run('status')).version, '2.0.0');
});

test('rejects paths, unsupported versions, and symlinked scopes', async t => {
  const { run, root } = registry(t);
  for (const spec of ['.', '..', '@demo/..', 'a/b', 'tool@', 'tool@^1', 'tool@1.0.0\n']) {
    await assert.rejects(run('status', spec), /spec/i);
  }
  fs.mkdirSync(root, { recursive: true });
  fs.symlinkSync('..', path.join(root, '@demo'));
  await assert.rejects(run('remove'), /directory/i);
});

test('a conflicting required peer cannot be hidden under the plugin', async t => {
  const { run, publish } = registry(t);
  publish('host', '1.0.0');
  publish('host', '2.0.0');
  publish('plugin', '1.0.0', {}, false, { host: '^2' });
  publish('@demo/tool', '1.0.0', { host: '^2', plugin: '^1' });
  const installed = await run('install');
  publish('@demo/tool', '2.0.0', { host: '^1', plugin: '^1' });
  await assert.rejects(run('update'), /peer/i);
  assert.deepEqual(await run('status'), installed);
});

test('chooses a shared release satisfying the plugin and the wider host range', async t => {
  const { run, root, publish } = registry(t);
  publish('host', '1.0.0');
  publish('host', '2.0.0');
  publish('plugin', '1.0.0', {}, false, { host: '^1' });
  publish('@demo/tool', '1.0.0', { host: '^1 || ^2', plugin: '^1' });
  await run('install');
  assert.equal(require(path.join(root, '@demo/tool/node_modules/host/package.json')).version, '1.0.0');
});

test('replacing a plugin discards its former peer requirements', async t => {
  const { run, root, publish } = registry(t);
  for (const major of [1, 2]) {
    publish('host', major + '.0.0');
    publish('plugin', major + '.0.0', {}, false, { host: '^' + major });
  }
  publish('adapter', '1.0.0', {}, false, { plugin: '^1' });
  publish('@demo/tool', '1.0.0', { host: '*', plugin: '*', adapter: '^1' });
  await run('install');
  const modules = path.join(root, '@demo/tool/node_modules');
  assert.equal(require(path.join(modules, 'plugin/package.json')).version, '1.0.0');
  assert.equal(require(path.join(modules, 'host/package.json')).version, '1.0.0');
});

test('keeps a plugin with the nested host required by its adapter', async t => {
  const { run, root, publish } = registry(t);
  publish('host', '1.0.0');
  publish('host', '2.0.0');
  publish('plugin', '1.0.0', {}, false, { host: '^2' });
  publish('adapter', '1.0.0', { plugin: '^1', host: '^2' });
  publish('@demo/tool', '1.0.0', { host: '^1', adapter: '^1' });
  await run('install');
  const modules = path.join(root, '@demo/tool/node_modules');
  const plugin = path.join(modules, 'adapter/node_modules/plugin');
  assert.equal(require(path.join(modules, 'host/package.json')).version, '1.0.0');
  assert.equal(require(require.resolve('host/package.json', { paths: [plugin] })).version, '2.0.0');
  assert.ok(fs.existsSync(plugin));
});

test('resolves npm dependency aliases used by older MCP servers', async t => {
  const { run, root, publish } = registry(t);
  publish('dep', '1.0.0');
  publish('@demo/tool', '1.0.0', { 'dep-cjs': 'npm:dep@^1' });
  await run('install');
  assert.equal(require(path.join(root, '@demo/tool/node_modules/dep-cjs/index.js')), 42);
});

test('installs a conflicting transitive peer beside its plugin', async t => {
  const { run, root, publish } = registry(t);
  publish('host', '1.0.0');
  publish('host', '2.0.0');
  publish('plugin', '1.0.0', {}, false, { host: '^2' });
  publish('adapter', '1.0.0', { plugin: '^1' });
  publish('@demo/tool', '1.0.0', { host: '^1', adapter: '^1' });
  await run('install');
  const modules = path.join(root, '@demo/tool/node_modules');
  assert.equal(require(path.join(modules, 'host/package.json')).version, '1.0.0');
  assert.equal(require(path.join(modules, 'adapter/node_modules/host/package.json')).version, '2.0.0');
});

test('an unrelated aliased package cannot satisfy a peer by version alone', async t => {
  const { run, publish } = registry(t);
  publish('other', '1.0.0');
  publish('plugin', '1.0.0', {}, false, { host: '^1' });
  publish('@demo/tool', '1.0.0', { host: 'npm:other@^1', plugin: '^1' });
  await assert.rejects(run('install'), /peer/i);
});

test('a nested peer cannot shadow its parent’s required dependency', async t => {
  const { run, publish } = registry(t);
  publish('@demo/tool', '1.0.0');
  const installed = await run('install');
  publish('host', '1.0.0');
  publish('host', '2.0.0');
  publish('plugin', '1.0.0', {}, false, { host: '^2' });
  publish('adapter', '1.0.0', { host: '^1', plugin: '^1' });
  publish('@demo/tool', '2.0.0', { host: '^1', adapter: '^1' });
  await assert.rejects(run('update'), /dependency/i);
  assert.deepEqual(await run('status'), installed);
});

test('a slow dependency cannot replace an installed version after the overall deadline', async t => {
  const { run, publish } = registry(t);
  publish('@demo/tool', '1.0.0');
  const installed = await run('install');
  publish('dep', '1.0.0');
  publish('@demo/tool', '2.0.0', { dep: '1.0.0' });
  const fetchFixture = global.fetch;
  t.mock.method(global, 'fetch', async (url, options) => {
    const response = await fetchFixture(url, options);
    if (url.endsWith('dep-1.0.0.tgz')) {
      const later = performance.now() + 300000;
      t.mock.method(performance, 'now', () => later);
    }
    return response;
  });
  await assert.rejects(run('update'), { name: 'TimeoutError' });
  assert.deepEqual(await run('status'), installed);
});
