'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const tar = require('../tools/mobile-runtime/node_modules/tar');
const { manage } = require('../assets/mobile-node/packages.bundle.cjs');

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
