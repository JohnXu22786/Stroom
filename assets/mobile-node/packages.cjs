'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { gunzipSync } = require('node:zlib');
const semver = require('semver');
const sucrase = require('sucrase');
const tar = require('tar');
const { pathToFileURL } = require('node:url');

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

function replaceImportMeta(source, replacements) {
  const code = (start, stopAtTemplateBrace = false) => {
    let output = '';
    let index = start;
    let nestedBraces = 0;
    while (index < source.length) {
      const character = source[index];
      if (character === '"' || character === "'") {
        const quote = character;
        const begin = index++;
        while (index < source.length) {
          if (source[index] === '\\') index += 2;
          else if (source[index++] === quote) break;
        }
        output += source.slice(begin, index);
      } else if (character === '`') {
        index++;
        output += '`';
        while (index < source.length) {
          if (source[index] === '\\') {
            output += source.slice(index, index + 2);
            index += 2;
          } else if (source[index] === '`') {
            output += '`';
            index++;
            break;
          } else if (source[index] === '$' && source[index + 1] === '{') {
            output += '${';
            const expression = code(index + 2, true);
            output += expression.output + '}';
            index = expression.index;
          } else {
            output += source[index++];
          }
        }
      } else if (character === '/' && source[index + 1] === '/') {
        const begin = index;
        while (index < source.length && source[index] !== '\n') index++;
        output += source.slice(begin, index);
      } else if (character === '/' && source[index + 1] === '*') {
        const begin = index;
        index += 2;
        while (index < source.length && !(source[index] === '*' && source[index + 1] === '/')) index++;
        index = Math.min(source.length, index + 2);
        output += source.slice(begin, index);
      } else if (character === '/') {
        const previous = source.slice(0, index).trimEnd();
        const previousCharacter = previous.at(-1) || '';
        const previousWord = previous.match(/[A-Za-z_$][\w$]*$/)?.[0];
        const regexStart = '=(:,[!&|?{};>'.includes(previousCharacter) ||
          ['return', 'throw', 'case', 'delete', 'void', 'typeof', 'yield', 'await', 'else', 'do'].includes(previousWord) ||
          (previousCharacter === ')' && /\b(?:if|while|for|with|switch|catch)\s*\(.*\)\s*$/.test(previous));
        if (!regexStart) {
          output += source[index++];
          continue;
        }
        const begin = index++;
        let inCharacterClass = false;
        while (index < source.length) {
          if (source[index] === '\\') index += 2;
          else if (source[index] === '[') {
            inCharacterClass = true;
            index++;
          } else if (source[index] === ']') {
            inCharacterClass = false;
            index++;
          } else if (source[index] === '/' && !inCharacterClass) {
            index++;
            while (/[A-Za-z]/.test(source[index] || '')) index++;
            break;
          } else index++;
        }
        output += source.slice(begin, index);
      } else if (stopAtTemplateBrace && character === '}' && nestedBraces === 0) {
        return { output, index: index + 1 };
      } else if (stopAtTemplateBrace && character === '{') {
        nestedBraces++;
        output += source[index++];
      } else if (stopAtTemplateBrace && character === '}') {
        nestedBraces--;
        output += source[index++];
      } else if (Object.keys(replacements).some(token => source.startsWith(token, index) &&
          !/[\w$]/.test(source[index - 1] || '') &&
          !/[\w$]/.test(source[index + token.length] || ''))) {
        const token = Object.keys(replacements).find(value => source.startsWith(value, index) &&
          !/[\w$]/.test(source[index - 1] || '') &&
          !/[\w$]/.test(source[index + value.length] || ''));
        output += replacements[token];
        index += token.length;
      } else {
        output += source[index++];
      }
    }
    return { output, index };
  };
  return code(0).output;
}

function maskBindingSource(source) {
  let output = '';
  let index = 0;
  while (index < source.length) {
    const character = source[index];
    if (character === '"' || character === "'" || character === '`') {
      const quote = character;
      output += ' ';
      index++;
      while (index < source.length) {
        if (source[index] === '\\') {
          output += source[index] === '\n' ? '\n' : ' ';
          index++;
          if (index < source.length) {
            output += source[index] === '\n' ? '\n' : ' ';
            index++;
          }
        } else if (source[index] === quote) {
          output += ' ';
          index++;
          break;
        } else {
          output += source[index] === '\n' ? '\n' : ' ';
          index++;
        }
      }
    } else if (character === '/' && source[index + 1] === '/') {
      while (index < source.length && source[index] !== '\n') {
        output += ' ';
        index++;
      }
    } else if (character === '/' && source[index + 1] === '*') {
      output += '  ';
      index += 2;
      while (index < source.length && !(source[index] === '*' && source[index + 1] === '/')) {
        output += source[index] === '\n' ? '\n' : ' ';
        index++;
      }
      if (index < source.length) {
        output += '  ';
        index += 2;
      }
    } else if (character === '/') {
      const previous = source.slice(0, index).trimEnd();
      const previousCharacter = previous.at(-1) || '';
      const previousWord = previous.match(/[A-Za-z_$][\w$]*$/)?.[0];
      const regexStart = '=(:,[!&|?{};>'.includes(previousCharacter) ||
        ['return', 'throw', 'case', 'delete', 'void', 'typeof', 'yield', 'await', 'else', 'do'].includes(previousWord) ||
        (previousCharacter === ')' && /\b(?:if|while|for|with|switch|catch)\s*\(.*\)\s*$/.test(previous));
      if (regexStart) {
        output += ' ';
        index++;
        let inCharacterClass = false;
        while (index < source.length) {
          if (source[index] === '\\') {
            output += '  ';
            index += 2;
          } else if (source[index] === '[') {
            inCharacterClass = true;
            output += ' ';
            index++;
          } else if (source[index] === ']') {
            inCharacterClass = false;
            output += ' ';
            index++;
          } else if (source[index] === '/' && !inCharacterClass) {
            output += ' ';
            index++;
            while (/[A-Za-z]/.test(source[index] || '')) {
              output += ' ';
              index++;
            }
            break;
          } else {
            output += source[index] === '\n' ? '\n' : ' ';
            index++;
          }
        }
      } else {
        output += character;
        index++;
      }
    } else {
      output += character;
      index++;
    }
  }
  return output;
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

function recoverInterruptedInstalls(parent, target) {
  let entries;
  try {
    entries = fs.readdirSync(parent, { withFileTypes: true });
  } catch (_) {
    return;
  }
  for (const entry of entries) {
    if (!entry.name.startsWith(`.install-${path.basename(target)}~`) ||
        !entry.isDirectory()) continue;
    const stage = path.join(parent, entry.name);
    const previous = path.join(stage, 'previous');
    try {
      if (!fs.existsSync(target) && directoryExists(previous)) {
        fs.renameSync(previous, target);
      }
      fs.rmSync(stage, { recursive: true, force: true });
    } catch (_) {
      // Leave an unrestorable backup in place for a later recovery attempt.
    }
  }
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
  recoverInterruptedInstalls(parent, dir);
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
  const stage = fs.mkdtempSync(
    path.join(parent, `.install-${path.basename(dir)}~`),
  );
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

exports.transpileTypescript = function transpileTypescript(source, filename) {
  const output = sucrase.transform(source, {
    transforms: ['typescript'],
    filePath: filename,
  }).code;
  const originalUrl = pathToFileURL(filename).href;
  const withOriginalUrl = replaceImportMeta(output, {
    'import.meta.url': JSON.stringify(originalUrl),
    'import.meta.filename': JSON.stringify(filename),
    'import.meta.dirname': JSON.stringify(path.dirname(filename)),
  });
  const bindingSource = maskBindingSource(output);
  const isTopLevel = index => {
    let depth = 0;
    for (let position = 0; position < index; position++) {
      if (bindingSource[position] === '{') depth++;
      else if (bindingSource[position] === '}') depth--;
    }
    return depth === 0;
  };
  const hasTopLevelMatch = expression => {
    for (const match of bindingSource.matchAll(expression)) {
      if (isTopLevel(match.index)) return true;
    }
    return false;
  };
  const declares = name => {
    const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    return hasTopLevelMatch(new RegExp(`\\b(?:const|let|var|function|class)\\s+${escaped}\\b`, 'g')) ||
      hasTopLevelMatch(new RegExp(`\\b(?:const|let|var)\\s*[\\[{][^;]*?\\b${escaped}\\b`, 'g')) ||
      new RegExp(`\\bimport\\s+(?:${escaped}\\b|\\*\\s+as\\s+${escaped}\\b|\\{[^}]*\\b(?:as\\s+)?${escaped}\\b)`).test(bindingSource);
  };
  const needsRequire = /\brequire\s*\(/.test(source) && !declares('require');
  const needsFilename = /\b__filename\b/.test(source) && !declares('__filename');
  const needsDirname = /\b__dirname\b/.test(source) && !declares('__dirname');
  if (needsRequire || needsFilename || needsDirname) {
    const prelude = [];
    if (needsRequire) {
      prelude.push("import { createRequire as __stroomCreateRequire } from 'node:module';");
      prelude.push('const require = __stroomCreateRequire(import.meta.url);');
    }
    if (needsFilename || needsDirname) {
      prelude.push(`const __filename = ${JSON.stringify(filename)};`);
    }
    if (needsDirname) {
      prelude.push("import { dirname as __stroomDirname } from 'node:path';");
      prelude.push('const __dirname = __stroomDirname(__filename);');
    }
    const preludeText = prelude.join('\n') + '\n';
    if (withOriginalUrl.startsWith('#!')) {
      const lineEnd = withOriginalUrl.indexOf('\n');
      if (lineEnd < 0) return withOriginalUrl + '\n' + preludeText;
      return withOriginalUrl.slice(0, lineEnd + 1) + preludeText +
        withOriginalUrl.slice(lineEnd + 1);
    }
    return preludeText + withOriginalUrl;
  }
  return withOriginalUrl;
};
