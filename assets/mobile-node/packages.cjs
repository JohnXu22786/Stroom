'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { gunzipSync } = require('node:zlib');
const semver = require('semver');
const tar = require('tar');

const registry = 'https://registry.npmjs.org';
const maxDownload = 32 * 1024 * 1024;
const packageName = /^(?:@[a-z0-9-][a-z0-9._-]*\/)?[a-z0-9-][a-z0-9._-]*$/;

function parseSpec(spec) {
  if (typeof spec !== 'string') throw new Error('Invalid npm spec');
  const split = spec.lastIndexOf('@');
  const name = split > 0 ? spec.slice(0, split) : spec;
  const version = split > 0 ? spec.slice(split + 1) : 'latest';
  if (!packageName.test(name) || name === 'node_modules' ||
      (version !== 'latest' && semver.valid(version) !== version)) {
    throw new Error('Invalid npm spec. Use a registry package with an exact version or latest');
  }
  return { name, version };
}

function remaining(deadline) {
  const ms = Math.ceil(deadline - performance.now());
  if (ms <= 0) throw new DOMException('Package installation timed out', 'TimeoutError');
  return ms;
}

async function download(url, deadline) {
  if (new URL(url).origin !== registry) throw new Error('Unsupported npm registry');
  const response = await fetch(url, {
    headers: { accept: 'application/vnd.npm.install-v1+json, */*' },
    redirect: 'error', signal: AbortSignal.timeout(Math.min(30000, remaining(deadline))),
  });
  if (!response.ok) throw new Error(`npm request failed (${response.status}) for ${url}`);
  const chunks = [];
  let size = 0;
  for await (const chunk of response.body) {
    size += chunk.length;
    if (size > maxDownload) throw new Error('npm download exceeds mobile size limit');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, size);
}

function extract(bytes, dir, dist) {
  const integrity = 'sha512-' + crypto.createHash('sha512').update(bytes).digest('base64');
  if (integrity !== dist.integrity) throw new Error('npm integrity check failed');
  const archive = gunzipSync(bytes, { maxOutputLength: 128 * 1024 * 1024 });
  fs.mkdirSync(dir, { recursive: true });
  const unpack = tar.x({
    sync: true, strict: true, cwd: dir, strip: 1, preserveOwner: false,
    filter(file, entry) {
      const parts = file.split('/');
      if (parts[0] !== 'package' || parts.includes('..') || file.includes('\\') ||
          parts.some(part => part.toLowerCase() === 'node_modules') ||
          !['File', 'Directory', 'OldFile'].includes(entry.type) || /\.node$/i.test(file)) {
        throw new Error('Unsupported mobile npm archive entry');
      }
      return true;
    },
  });
  unpack.end(archive);
}

function readManifest(dir) {
  const file = path.join(dir, 'package.json');
  if (!fs.lstatSync(file).isFile()) throw new Error('Invalid npm manifest');
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

function dependency(key, spec, peer) {
  let name = key;
  let range = spec;
  if (!peer && typeof spec === 'string' && spec.startsWith('npm:')) {
    const split = spec.lastIndexOf('@');
    name = spec.slice(4, split);
    range = spec.slice(split + 1);
  }
  if (!packageName.test(key) || key === 'node_modules' || !packageName.test(name) ||
      typeof range !== 'string' || !semver.validRange(range)) {
    throw new Error(`Unsupported npm dependency: ${key}`);
  }
  return { key, name, range, peer };
}

function matches(item, dep) {
  return item.name === dep.name && (item.version ? semver.satisfies(item.version, dep.range) :
    semver.subset(item.range, dep.range));
}

async function install(dir, name, range, deadline) {
  const metadata = new Map();
  const constraints = new Map();
  const localPlugins = new Set();
  // A plugin can narrow the host range after its host has been extracted.
  // Rebuild the staged tree because the new release can change dependencies.
  for (let attempt = 0; attempt < 4; attempt++) {
    if (await installTree(dir, name, range, metadata, constraints, localPlugins, deadline)) return;
    fs.rmSync(dir, { recursive: true });
  }
  throw new Error('Could not resolve npm peer dependencies');
}

async function installTree(dir, name, range, metadata, constraints, localPlugins, deadline) {
  const peers = [];
  const requirements = [];
  const queue = [{ dir, name, range, parent: null, modules: new Map() }];
  async function load(item) {
    if (!metadata.has(item.name)) {
      const url = registry + '/' + item.name.replace('/', '%2f');
      metadata.set(item.name, download(url, deadline).then(bytes => {
        const info = JSON.parse(bytes);
        const releases = new Map();
        for (const [version, data] of Object.entries(info.versions)) {
          releases.set(version, data.dist);
        }
        return { latest: info['dist-tags']?.latest, releases };
      }));
    }
    const info = await metadata.get(item.name);
    const ranges = constraints.get(item.dir) || [];
    const candidates = [...info.releases.keys()].filter(version =>
      ranges.every(required => semver.satisfies(version, required)));
    item.version = item.range === 'latest' ? info.latest :
      semver.maxSatisfying(candidates, item.range);
    if (!item.version && ranges.length) {
      throw new Error(`Unsatisfied npm peer dependency: ${item.name}`);
    }
    const dist = info.releases.get(item.version);
    if (!dist) throw new Error(`No npm release for ${item.name}@${item.range}`);
    extract(await download(dist.tarball, deadline), item.dir, dist);
    const manifest = readManifest(item.dir);
    if (manifest.name !== item.name || manifest.version !== item.version ||
        !semver.valid(manifest.version)) throw new Error('Unexpected npm package identity');
    return manifest;
  }

  // Resolve breadth-first. Share compatible dependencies through Node's normal
  // ancestor lookup, nesting conflicts under the requesting package.
  for (let i = 0; i < queue.length;) {
    const batch = queue.slice(i, i + 6);
    const results = await Promise.allSettled(batch.map(load));
    for (const result of results) {
      if (result.status === 'rejected') throw result.reason;
      const owner = queue[i++];
      const manifest = result.value;
      const dependencies = new Map();
      for (const [key, spec] of Object.entries(manifest.dependencies || {})) {
        if (!Object.hasOwn(manifest.optionalDependencies || {}, key)) {
          const dep = dependency(key, spec, false);
          dependencies.set(key, dep);
          requirements.push({ owner, dep });
        }
      }
      for (const [peer, version] of Object.entries(manifest.peerDependencies || {})) {
        if (manifest.peerDependenciesMeta?.[peer]?.optional) continue;
        const required = dependencies.get(peer)?.range;
        peers.push({ owner, peer, version, required });
        dependencies.set(peer, dependency(peer, version, true));
      }
      // Keep siblings together if any of them must shadow a root version.
      // Otherwise hoisting a plugin could silently change its peer host.
      const nested = [...dependencies.values()].some(dep => {
        const shared = queue[0].modules.get(dep.key);
        return shared && !matches(shared, dep);
      });
      for (const dep of dependencies.values()) {
        let ancestor = owner;
        while (ancestor && !ancestor.modules.has(dep.key)) ancestor = ancestor.parent;
        const existing = ancestor?.modules.get(dep.key);
        // A required peer must share its host with the parent. The host
        // version may still be pending in a later download batch.
        const local = nested || localPlugins.has(dep.name);
        if (existing && dep.peer && (ancestor === owner.parent || matches(existing, dep))) continue;
        if (existing && (!local || ancestor !== queue[0]) && matches(existing, dep)) continue;
        const parent = dep.peer ? owner.parent || owner : existing || local ? owner : queue[0];
        if (queue.length >= 512) throw new Error('Too many mobile npm dependencies');
        const child = {
          dir: path.join(parent.dir, 'node_modules', dep.key), name: dep.name,
          range: dep.range, parent, hoisted: !dep.peer && parent !== owner, modules: new Map(),
        };
        parent.modules.set(dep.key, child);
        queue.push(child);
      }
    }
  }
  let compatible = true;
  constraints.clear();
  for (const { owner, peer, version, required } of peers) {
    let ancestor = owner.parent || owner;
    while (ancestor && !ancestor.modules.has(peer)) ancestor = ancestor.parent;
    const host = ancestor?.modules.get(peer);
    if (!host || host.name !== peer) throw new Error(`Missing npm peer dependency: ${peer}`);
    if (owner.hoisted && !semver.satisfies(host.version, version)) {
      localPlugins.add(owner.name);
      compatible = false;
      continue;
    }
    const ranges = constraints.get(host.dir) || [];
    ranges.push(version);
    if (required) ranges.push(required);
    constraints.set(host.dir, ranges);
    if (!ranges.every(range => semver.satisfies(host.version, range))) compatible = false;
  }
  // A later peer can shadow a dependency that was initially inherited.
  // Validate each import using the lookup path Node will actually follow.
  if (compatible) {
    for (const { owner, dep } of requirements) {
      let ancestor = owner;
      while (ancestor && !ancestor.modules.has(dep.key)) ancestor = ancestor.parent;
      const resolved = ancestor?.modules.get(dep.key);
      if (!resolved || !matches(resolved, dep)) {
        throw new Error(`Unsatisfied npm dependency: ${dep.key}@${dep.range}`);
      }
    }
  }
  return compatible;
}

function directoryExists(dir) {
  const stat = fs.lstatSync(dir, { throwIfNoEntry: false });
  if (stat && !stat.isDirectory()) throw new Error('Invalid npm package directory');
  return Boolean(stat);
}

function sizeOf(dir) {
  let bytes = 0;
  for (const file of fs.readdirSync(dir)) {
    const child = path.join(dir, file);
    const stat = fs.lstatSync(child);
    bytes += stat.isDirectory() ? sizeOf(child) : stat.size;
  }
  return bytes;
}

async function perform({ action, root, spec }) {
  const { name, version } = parseSpec(spec);
  const dir = path.join(root, name);
  const parent = path.dirname(dir);
  directoryExists(root);
  directoryExists(parent);
  const exists = directoryExists(dir);
  const missing = { name, version: null, bytes: 0 };
  if (action === 'status') {
    return exists ? { name, version: readManifest(dir).version, bytes: sizeOf(dir) } : missing;
  }
  if (action === 'remove') {
    if (exists) fs.rmSync(dir, { recursive: true });
    return missing;
  }
  if (action !== 'install' && action !== 'update') throw new Error('Unknown npm action');

  fs.mkdirSync(parent, { recursive: true });
  const stage = fs.mkdtempSync(path.join(parent, '.install-'));
  const next = path.join(stage, 'next');
  const backup = path.join(stage, 'previous');
  try {
    // Leave cleanup and reply time inside the Dart client's five-minute limit.
    const deadline = performance.now() + 4 * 60 * 1000;
    await install(next, name, version, deadline);
    const result = { name, version: readManifest(next).version, bytes: sizeOf(next) };
    remaining(deadline);
    if (exists) fs.renameSync(dir, backup);
    try {
      fs.renameSync(next, dir);
    } catch (error) {
      if (exists) fs.renameSync(backup, dir);
      throw error;
    }
    return result;
  } finally {
    // Preserve the backup if even the rollback rename failed.
    if (fs.existsSync(dir) || !fs.existsSync(backup)) {
      try {
        fs.rmSync(stage, { recursive: true, force: true });
      } catch (error) {
        // Cleanup cannot change the outcome of an already committed rename.
        console.warn('Could not clean mobile npm staging directory', error.code);
      }
    }
  }
}

// A broker can receive overlapping requests, including update and remove.
let pending = Promise.resolve();
exports.manage = function manage(request) {
  const result = pending.then(() => perform(request));
  pending = result.catch(() => {});
  return result;
};
