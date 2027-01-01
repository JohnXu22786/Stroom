'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const { once } = require('node:events');
const { spawn } = require('node:child_process');
const test = require('node:test');
const workerCompat = require('../assets/mobile-node/worker_compat.cjs');
const { pathToFileURL } = require('node:url');

const brokerPath = path.resolve(__dirname, '../assets/mobile-node/broker.cjs');

test('fast-uri fallback is exact-path, exact-expression, and reports safe runtime state', () => {
  const packageRoot = path.join(os.tmpdir(), 'stroom-worker-compat');
  const fastUriPath = path.join(packageRoot, '@demo', 'server', 'node_modules', 'fast-uri', 'index.js');
  const url = pathToFileURL(fastUriPath).href;
  const messages = [];
  let hook;
  const state = workerCompat.installFastUriCompatibility({
    packageRoot,
    parentPort: { postMessage: frame => messages.push(frame) },
    moduleApi: { registerHooks: hooks => { hook = hooks.load; } },
    regexPropertyEscapes: false,
  });
  const source = 'const encodedASCIIHost = !/' + String.fromCharCode(92) +
    'P{ASCII}/u.test(resolvedHost);';
  const loaded = hook(url, {}, () => ({ format: 'module', source }));
  assert.equal(state.fastUriFallback, 'APPLIED');
  assert.equal(
    loaded.source,
    'const encodedASCIIHost = !/[^' + String.fromCharCode(92) +
      'x00-' + String.fromCharCode(92) + 'x7f]/u.test(resolvedHost);',
  );
  assert.match(messages.at(-1).value, /REGEX_PROPERTY_ESCAPES_UNSUPPORTED_FAST_URI_FALLBACK_APPLIED$/);

  const outside = pathToFileURL(path.join(os.tmpdir(), 'untrusted', 'fast-uri', 'index.js')).href;
  const untouched = hook(outside, {}, () => ({ format: 'module', source }));
  assert.equal(untouched.source, source);

  const error = Object.assign(new SyntaxError('private file path /data/user/0'), {
    code: 'ERR_UNKNOWN_FILE_EXTENSION',
  });
  const diagnostic = workerCompat.classifyConsoleError(['Error running script:', error], state);
  assert.match(diagnostic, /^MCP_WORKER_DIAGNOSTIC_MODULE_FORMAT_SYNTAXERROR_ERR_UNKNOWN_FILE_EXTENSION_REGEX_PROPERTY_ESCAPES_UNSUPPORTED_FAST_URI_FALLBACK_APPLIED$/);
  assert.doesNotMatch(diagnostic, /private|data\/user/);
});

test('unknown fast-uri source patterns and unapproved error codes stay untouched', () => {
  const packageRoot = path.join(os.tmpdir(), 'stroom-worker-compat');
  let hook;
  const state = workerCompat.installFastUriCompatibility({
    packageRoot,
    moduleApi: { registerHooks: hooks => { hook = hooks.load; } },
    regexPropertyEscapes: false,
  });
  const url = pathToFileURL(path.join(packageRoot, 'node_modules', 'fast-uri', 'index.js')).href;
  const source = 'export const unchanged = true;';
  assert.equal(hook(url, {}, () => ({ format: 'module', source })).source, source);
  assert.equal(state.fastUriFallback, 'PATTERN_NOT_FOUND');
  const privateCode = Object.assign(new Error('private path'), { code: 'PRIVATE_SECRET' });
  const diagnostic = workerCompat.classifyConsoleError([privateCode], state);
  assert.match(diagnostic, /^MCP_WORKER_DIAGNOSTIC_CONSOLE_ERROR_ERROR_REGEX_PROPERTY_ESCAPES_UNSUPPORTED_FAST_URI_FALLBACK_PATTERN_NOT_FOUND$/);
  assert.doesNotMatch(diagnostic, /private|secret/);
});

function proof(token, challenge) {
  return crypto.createHmac('sha256', token).update(challenge, 'utf8').digest('hex');
}

function serverId() {
  return `mcp-${crypto.randomBytes(32).toString('hex')}`;
}

function createHost(server, token) {
  let brokerSocket;
  let brokerAuthenticatedResolve;
  let brokerAuthenticatedReject;
  const brokerAuthenticated = new Promise((resolve, reject) => {
    brokerAuthenticatedResolve = resolve;
    brokerAuthenticatedReject = reject;
  });
  let handshakeStage = 0;
  let buffer = '';
  let brokerChallenge;
  let hostChallenge;
  let nextId = 0;
  const pending = new Map();
  const events = [];
  const eventWaiters = [];
  const sockets = new Set();

  server.on('connection', socket => {
    sockets.add(socket);
    socket.on('close', () => sockets.delete(socket));
    brokerSocket = socket;
    socket.setEncoding('utf8');
    const challenge = crypto.randomBytes(32).toString('hex');
    socket.write(`${JSON.stringify({ type: 'challenge', challenge })}\n`);
    socket.on('data', chunk => {
      buffer += chunk;
      let newline;
      while ((newline = buffer.indexOf('\n')) >= 0) {
        const frame = JSON.parse(buffer.slice(0, newline));
        buffer = buffer.slice(newline + 1);
        if (frame.event) {
          const waiter = eventWaiters.shift();
          if (waiter) waiter(frame);
          else events.push(frame);
          continue;
        }
        if (handshakeStage === 0) {
          assert.equal(frame.type, 'hello');
          assert.equal(frame.token, undefined, 'broker must not disclose its shared secret');
          assert.equal(frame.proof, proof(token, challenge));
          brokerChallenge = crypto.randomBytes(32).toString('hex');
          socket.write(`${JSON.stringify({ type: 'ready', version: 'v26.15.1', challenge: brokerChallenge })}\n`);
          handshakeStage = 1;
          continue;
        }
        if (handshakeStage === 1) {
          assert.equal(frame.type, 'ready-proof');
          assert.equal(frame.proof, proof(token, brokerChallenge));
          handshakeStage = 2;
          continue;
        }
        if (handshakeStage === 2) {
          assert.equal(frame.type, 'verify-host');
          hostChallenge = frame.challenge;
          assert.equal(typeof hostChallenge, 'string');
          socket.write(`${JSON.stringify({ type: 'host-proof', proof: proof(token, hostChallenge) })}\n`);
          handshakeStage = 3;
          continue;
        }
        if (handshakeStage === 3) {
          assert.equal(frame.type, 'accepted');
          handshakeStage = 4;
          brokerAuthenticatedResolve();
          continue;
        }
        const waiter = pending.get(frame.id);
        if (waiter && ('result' in frame || 'error' in frame)) {
          pending.delete(frame.id);
          clearTimeout(waiter.timeout);
          waiter.resolve(frame);
          continue;
        }
        if (frame.method === 'runtime.health') {
          socket.write(`${JSON.stringify({ id: frame.id, result: { version: 'v26.15.1' } })}\n`);
        } else if (frame.method === 'runtime.echo') {
          socket.write(`${JSON.stringify({ id: frame.id, result: { value: frame.params.value } })}\n`);
        } else if (frame.method === 'runtime.stop') {
          socket.write(`${JSON.stringify({ id: frame.id, result: { stopped: true } })}\n`);
        } else if (frame.method === 'runtime.start') {
          socket.write(`${JSON.stringify({ id: frame.id, result: { started: true } })}\n`);
        } else if (frame.method === 'runtime.shutdown') {
          socket.write(`${JSON.stringify({ id: frame.id, result: { shutdown: true } })}\n`);
        } else {
          socket.write(`${JSON.stringify({ id: frame.id, error: 'unknown' })}\n`);
        }
      }
    });
    const failPending = error => {
      if (handshakeStage < 4) brokerAuthenticatedReject(error);
      for (const waiter of pending.values()) {
        clearTimeout(waiter.timeout);
        waiter.reject(error);
      }
      pending.clear();
    };
    socket.on('error', failPending);
    socket.on('close', () => failPending(new Error('Broker socket closed unexpectedly')));
  });

  return {
    brokerAuthenticated,
    close() {
      for (const socket of sockets) socket.destroy();
    },
    request(method, params = {}) {
      const id = String(++nextId);
      return new Promise((resolve, reject) => {
        const timeout = setTimeout(() => {
          pending.delete(id);
          reject(new Error(`Broker request timed out: ${method}`));
        }, 5000);
        pending.set(id, { resolve, reject, timeout });
        if (!brokerSocket || brokerSocket.destroyed) {
          clearTimeout(timeout);
          pending.delete(id);
          reject(new Error('Broker socket is unavailable'));
          return;
        }
        brokerSocket.write(`${JSON.stringify({ id, method, params })}\n`);
      });
    },
    nextEvent(label = 'event') {
      if (events.length) return Promise.resolve(events.shift());
      return new Promise((resolve, reject) => {
        const timeout = setTimeout(() => reject(new Error(`Timed out waiting for broker ${label}`)), 3000);
        eventWaiters.push(frame => { clearTimeout(timeout); resolve(frame); });
      });
    },
  };
}

test('broker authenticates both loopback peers and serves lifecycle plus UTF-8 requests', { timeout: 10000 }, async t => {
  const token = crypto.randomBytes(32).toString('hex');
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'stroom-mobile-broker-'));
  const stagedBroker = path.join(directory, 'broker.cjs');
  fs.copyFileSync(brokerPath, stagedBroker);
  const server = net.createServer();
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const port = server.address().port;
  const host = createHost(server, token);
  const child = spawn(process.execPath, [stagedBroker, '127.0.0.1', String(port), token], {
    stdio: 'ignore',
  });
  let expectedShutdown = false;
  const childExited = new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('exit', (code, signal) => {
      if (expectedShutdown) resolve(code);
      else reject(new Error(`Broker exited before shutdown (code=${code}, signal=${signal})`));
    });
  });
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) {
      child.kill();
      await Promise.race([once(child, 'exit'), new Promise(resolve => setTimeout(resolve, 1000))]);
    }
    host.close();
    server.close();
    if (server.listening) await once(server, 'close');
    fs.rmSync(directory, { recursive: true, force: true });
  });

  await Promise.race([host.brokerAuthenticated, childExited]);
  const health = (await host.request('runtime.health')).result;
  assert.deepEqual({ version: health.version, platform: health.platform, arch: health.arch }, {
    version: process.version,
    platform: process.platform,
    arch: process.arch,
  });
  assert.ok(health.rssBytes > 0);
  assert.ok(health.heapUsedBytes > 0);
  assert.equal(health.activeWorkerCount, 0);
  const value = '交易 🙂 café';
  assert.deepEqual((await host.request('runtime.echo', { value })).result, { value });
  assert.deepEqual((await host.request('runtime.stop')).result, { stopped: true });
  assert.deepEqual((await host.request('runtime.start')).result, { started: true });
  expectedShutdown = true;
  assert.deepEqual((await host.request('runtime.shutdown')).result, { shutdown: true });
  const code = await childExited;
  assert.equal(code, 0);
});

test('broker starts a Node MCP worker, exchanges UTF-8 JSON lines, and stops it', { timeout: 60000 }, async t => {
  const token = crypto.randomBytes(32).toString('hex');
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'stroom-mobile-mcp-'));
  const stagedBroker = path.join(directory, 'broker.cjs');
  fs.copyFileSync(brokerPath, stagedBroker);
  fs.copyFileSync(
    path.resolve(__dirname, '../assets/mobile-node/worker_compat.cjs'),
    path.join(directory, 'worker_compat.cjs'),
  );
  const packageRoot = path.join(directory, 'mcp-packages');
  const terminateCount = path.join(directory, 'terminate-count.txt');
  const delayedTerminate = path.join(directory, 'delay-terminate.cjs');
  fs.writeFileSync(delayedTerminate, `
    const { Worker } = require('node:worker_threads');
    const originalTerminate = Worker.prototype.terminate;
    Worker.prototype.terminate = function () {
      require('node:fs').appendFileSync(${JSON.stringify(terminateCount)}, 'called\\n');
      return new Promise((resolve, reject) => setTimeout(() => {
        try { Promise.resolve(originalTerminate.call(this)).then(resolve, reject); }
        catch (error) { reject(error); }
      }, 150));
    };
  `);
  fs.writeFileSync(path.join(directory, 'packages.bundle.cjs'), `
    exports.manage = async ({ root, spec, action }) => {
      if (!require('node:fs').statSync(root).isDirectory()) throw Error('missing root');
      if (action === 'dns') throw Object.assign(new Error('private'), { cause: { code: 'ENOTFOUND' } });
      if (action === 'other') throw new Error('private');
      if (action === 'update') {
        while (!require('node:fs').existsSync(root + '/release')) {
          await new Promise(resolve => setTimeout(resolve, 10));
        }
      }
      return { name: spec, version: null, bytes: 0 };
    };
    exports.transpileTypescript = (source, filename) => {
      const output = require(${JSON.stringify(
        require.resolve('../tools/mobile-runtime/node_modules/sucrase'),
      )}).transform(source, { transforms: ['typescript'], filePath: filename }).code;
      const originalUrl = JSON.stringify(require('node:url').pathToFileURL(filename).href);
      return [
        "import { createRequire as __stroomCreateRequire } from 'node:module';",
        "import { dirname as __stroomDirname } from 'node:path';",
        'const require = __stroomCreateRequire(import.meta.url);',
        'const __filename = ' + JSON.stringify(filename) + ';',
        'const __dirname = __stroomDirname(__filename);',
        output.replace(/\\bimport\\.meta\\.url\\b/g, originalUrl),
      ].join('\\n');
    };
  `);
  fs.mkdirSync(packageRoot);
  const fixture = path.join(packageRoot, 'fixture.cjs');
  fs.writeFileSync(fixture, "#!/usr/bin/env node\n'use strict';\nif (require.main !== module) throw new Error('entrypoint was not loaded as main');\nlet input = '';\nprocess.stdin.on('data', chunk => { input += chunk.toString('utf8'); let newline; while ((newline = input.indexOf('\\n')) >= 0) { const output = Buffer.from(input.slice(0, newline) + '\\n'); const emoji = output.indexOf(Buffer.from('🙂')); const split = emoji < 0 ? output.length : emoji + 2; process.stdout.write(output.subarray(0, split)); process.stdout.write(output.subarray(split)); input = input.slice(newline + 1); } });\n");
  const server = net.createServer();
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const host = createHost(server, token);
  const child = spawn(process.execPath, [
    '--require', delayedTerminate,
    stagedBroker, '127.0.0.1', String(server.address().port), token,
  ], { stdio: 'ignore' });
  const childExited = once(child, 'exit').then(([code]) => code);
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    host.close();
    server.close();
    if (server.listening) await once(server, 'close');
    fs.rmSync(directory, { recursive: true, force: true });
  });
  await host.brokerAuthenticated;
  const manage = (action, root = packageRoot) =>
    host.request('package.manage', { action, root, spec: '@scope/fixture' });
  assert.ok((await manage('status', directory)).error);
  assert.ok((await manage('status', packageRoot + '/../mcp-packages')).error);
  fs.renameSync(packageRoot, packageRoot + '-real');
  fs.symlinkSync(packageRoot + '-real', packageRoot);
  assert.ok((await manage('status')).error);
  assert.equal((await host.request('mcp.start', {
    serverId: serverId(), command: 'node', args: ['fixture.cjs'], env: {}, packageRoot,
  })).error, 'MCP_START_ROOT_INVALID');
  fs.unlinkSync(packageRoot);
  assert.deepEqual((await manage('status')).result,
    { name: '@scope/fixture', version: null, bytes: 0 });
  const pathAlias = path.join(directory, 'support-alias');
  fs.symlinkSync(directory, pathAlias, 'dir');
  assert.deepEqual((await manage('status', path.join(pathAlias, 'mcp-packages'))).result,
    { name: '@scope/fixture', version: null, bytes: 0 });
  assert.equal((await manage('dns')).error, 'MCP_PACKAGE_DNS');
  assert.equal((await manage('other')).error, 'MCP_PACKAGE_FAILED');
  fs.renameSync(path.join(packageRoot + '-real', 'fixture.cjs'), fixture);
  const started = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'node', args: [fixture], env: {},
    packageRoot: path.join(pathAlias, 'mcp-packages'),
  });
  assert.ok(started.result, started.error);
  assert.equal(typeof started.result.serverId, 'string');
  assert.match(
    started.result.compatibility,
    /^MCP_WORKER_COMPAT_REGEX_PROPERTY_ESCAPES_(?:SUPPORTED|UNSUPPORTED)_FAST_URI_FALLBACK_(?:NOT_NEEDED|PENDING|APPLIED|HOOK_UNAVAILABLE|SOURCE_UNAVAILABLE|PATTERN_NOT_FOUND|PATTERN_AMBIGUOUS)$/,
  );
  const compatibilitySuffix = started.result.compatibility.replace('MCP_WORKER_COMPAT_', '');
  const id = started.result.serverId;
  const value = 'MCP 工具 🙂';
  await host.request('mcp.write', { serverId: id, line: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'echo', params: { value } }) });
  const response = await host.nextEvent('direct worker response');
  assert.equal(response.event, 'mcp.server');
  assert.equal(response.id, id);
  assert.equal(JSON.parse(response.value).params.value, value);
  assert.deepEqual((await host.request('mcp.stop', { serverId: id })).result,
    { stopped: true });
  assert.equal((await host.nextEvent('direct worker exit')).event, 'mcp.exit');

  const packagePath = path.join(packageRoot, '@scope', 'fixture');
  fs.mkdirSync(path.join(packagePath, 'dist'), { recursive: true });
  fs.writeFileSync(path.join(packagePath, 'package.json'), JSON.stringify({
    name: '@scope/fixture', version: '1.2.3', bin: { 'alternate-cli-name': 'dist/server.cjs' },
  }));
  fs.copyFileSync(fixture, path.join(packagePath, 'dist/server.cjs'));
  const updating = manage('update');
  assert.ok((await host.request('mcp.start', {
    serverId: serverId(), command: 'npx', args: ['@scope/fixture'], packageRoot,
  })).error);
  fs.writeFileSync(path.join(packageRoot, 'release'), '');
  assert.ok((await updating).result);
  const npxStarted = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'npx',
    args: ['-y', '@scope/fixture@1.2.3', '--server-flag'],
    env: {},
    packageRoot,
  });
  const npxId = npxStarted.result.serverId;
  for (const action of ['install', 'update', 'remove']) {
    assert.equal((await manage(action)).error, 'MCP_PACKAGE_IN_USE');
  }
  await host.request('mcp.write', { serverId: npxId, line: JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'echo', params: { value } }) });
  const npxResponse = await host.nextEvent('npx worker response');
  assert.equal(npxResponse.id, npxId);
  assert.equal(JSON.parse(npxResponse.value).params.value, value);
  assert.equal((await manage('remove')).error, 'MCP_PACKAGE_IN_USE');
  fs.writeFileSync(terminateCount, '');
  const clientDisposal = host.request('mcp.stop', { serverId: npxId });
  const duplicateDisposal = host.request('mcp.stop', { serverId: npxId });
  const runtimeStop = host.request('runtime.stop');
  assert.deepEqual((await runtimeStop).result, { stopped: true });
  assert.deepEqual((await clientDisposal).result, { stopped: true });
  assert.deepEqual((await duplicateDisposal).result, { stopped: true });
  assert.equal(fs.readFileSync(terminateCount, 'utf8').trim().split('\n').length, 1);
  assert.deepEqual((await host.request('runtime.start')).result, { started: true });
  assert.equal((await host.nextEvent('npx worker exit')).event, 'mcp.exit');
  const generatedDirectory = path.join(packageRoot, '.stroom-scripts', 'generated-ts-test');
  fs.mkdirSync(generatedDirectory, { recursive: true });
  const generatedTs = path.join(generatedDirectory, 'server.ts');
  const generatedId = serverId();
  const preexistingTranspiledEntry = path.join(
    generatedDirectory,
    `.server.ts.${generatedId}.mjs`,
  );
  const preexistingTranspiledContents = 'keep this unrelated file intact\n';
  fs.writeFileSync(preexistingTranspiledEntry, preexistingTranspiledContents);
  fs.writeFileSync(generatedTs, `
type Request = { id: number; params: { value: string } };
process.stdin.on('data', (chunk: Buffer) => {
  const request: Request = JSON.parse(chunk.toString('utf8'));
  process.stdout.write(JSON.stringify({
    jsonrpc: '2.0', id: request.id,
    result: {
      value: request.params.value,
      hasNodeImport: typeof platform === 'function',
      moduleUrl,
      filename: originalFilename,
      ready,
    },
  }) + '\\n');
});
import { platform } from 'node:os';
const moduleUrl: string = import.meta.url;
const originalFilename: string = __filename;
const ready: string = await Promise.resolve('typescript ready');
`);
  const generatedTsRealPath = fs.realpathSync(generatedTs);
  const generatedStart = await host.request('mcp.start', {
    serverId: generatedId, command: 'node', args: [generatedTs], env: {}, packageRoot,
  });
  assert.ok(generatedStart.result, generatedStart.error);
  await host.request('mcp.write', {
    serverId: generatedId,
    line: JSON.stringify({ jsonrpc: '2.0', id: 3, method: 'echo', params: { value } }),
  });
  const generatedResponse = await host.nextEvent('generated TypeScript response');
  assert.equal(generatedResponse.id, generatedId);
  assert.deepEqual(JSON.parse(generatedResponse.value).result,
    {
      value,
      hasNodeImport: true,
      moduleUrl: pathToFileURL(generatedTsRealPath).href,
      filename: generatedTsRealPath,
      ready: 'typescript ready',
    });
  assert.deepEqual((await host.request('mcp.stop', { serverId: generatedId })).result,
    { stopped: true });
  assert.equal((await host.nextEvent('generated TypeScript worker exit')).event, 'mcp.exit');
  assert.equal(fs.readFileSync(preexistingTranspiledEntry, 'utf8'), preexistingTranspiledContents);
  const invalidTs = path.join(generatedDirectory, 'invalid.ts');
  fs.writeFileSync(invalidTs, 'type Broken = ;\n');
  const invalidStart = await host.request('mcp.start', {
    serverId: serverId(), command: 'node', args: [invalidTs], env: {}, packageRoot,
  });
  assert.equal(invalidStart.error, 'MCP_WORKER_TYPESCRIPT_TRANSPILE_ERROR');
  assert.deepEqual(fs.readdirSync(generatedDirectory).sort(), [
    '.server.ts.' + generatedId + '.mjs', 'invalid.ts', 'server.ts',
  ]);
  assert.deepEqual((await manage('remove')).result,
    { name: '@scope/fixture', version: null, bytes: 0 });
  assert.ok((await manage('remove')).result);
  fs.writeFileSync(path.join(packagePath, 'package.json'), JSON.stringify({
    name: '@scope/fixture', version: '2.0.0', bin: { 'alternate-cli-name': 'dist/server.cjs' },
  }));
  const upgraded = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'npx', args: ['-y', '@scope/fixture@2.0.0'], env: {}, packageRoot,
  });
  assert.ok(upgraded.result, upgraded.error);
  await host.request('mcp.stop', { serverId: upgraded.result.serverId });
  assert.equal((await host.nextEvent('upgraded worker exit')).event, 'mcp.exit');
  const unsupportedVersion = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'npx', args: ['-y', '@scope/fixture@2'], env: {}, packageRoot,
  });
  assert.equal(unsupportedVersion.error, 'MCP_START_CONFIGURATION_INVALID');

  const counter = path.join(packageRoot, 'syntax-effect.txt');
  const throwsSyntaxError = path.join(packageRoot, 'throws-syntax-error.cjs');
  fs.writeFileSync(throwsSyntaxError, `require('node:fs').appendFileSync(${JSON.stringify(counter)}, 'x'); throw new SyntaxError('runtime failure');\n`);
  const failedStartup = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'node', args: [throwsSyntaxError], env: {}, packageRoot,
  });
  assert.equal(failedStartup.error, `MCP_WORKER_STARTUP_ERROR_${compatibilitySuffix}`);
  assert.equal(fs.readFileSync(counter, 'utf8'), 'x');
  const startupEvent = await host.nextEvent('failed startup error');
  assert.equal(startupEvent.type, 'error');
  assert.equal(startupEvent.value, failedStartup.error);
  assert.equal((await host.nextEvent('failed startup exit')).event, 'mcp.exit');

  const consoleFailure = path.join(packageRoot, 'console-error-exit.cjs');
  fs.writeFileSync(consoleFailure, `
    const error = Object.assign(new Error('private path /data/user/0/app/files'), {
      code: 'ERR_MODULE_NOT_FOUND',
    });
    console.error('Error running script:', error);
    process.exit(1);
  `);
  const diagnosedId = serverId();
  const diagnosedStartup = await host.request('mcp.start', {
    serverId: diagnosedId, command: 'node', args: [consoleFailure], env: {}, packageRoot,
  });
  assert.equal(
    diagnosedStartup.error,
    `MCP_WORKER_DIAGNOSTIC_MODULE_NOT_FOUND_ERROR_ERR_MODULE_NOT_FOUND_${compatibilitySuffix}`,
  );
  assert.doesNotMatch(diagnosedStartup.error, /private|data\/user/);
  assert.equal((await host.nextEvent('diagnosed worker exit')).id, diagnosedId);

  const runtimeCrash = path.join(packageRoot, 'runtime-crash.cjs');
  fs.writeFileSync(runtimeCrash, `
    process.stdin.once('data', () => setImmediate(() => { throw new Error('worker crash'); }));
  `);
  const crashingStart = await host.request('mcp.start', {
    serverId: serverId(), command: 'node', args: [runtimeCrash], env: {}, packageRoot,
  });
  assert.ok(crashingStart.result, crashingStart.error);
  const crashingId = crashingStart.result.serverId;
  await host.request('mcp.write', { serverId: crashingId, line: 'crash now' });
  assert.equal((await host.nextEvent('runtime worker crash')).type, 'error');
  assert.equal((await host.nextEvent('runtime worker exit')).id, crashingId);
  const recoveredStart = await host.request('mcp.start', {
    serverId: serverId(), command: 'node', args: [fixture], env: {}, packageRoot,
  });
  assert.ok(recoveredStart.result, recoveredStart.error);
  const recoveredId = recoveredStart.result.serverId;
  await host.request('mcp.write', {
    serverId: recoveredId,
    line: JSON.stringify({ jsonrpc: '2.0', id: 90, method: 'echo', params: { value } }),
  });
  const recoveredResponse = await host.nextEvent('recovered worker response');
  assert.equal(recoveredResponse.id, recoveredId);
  assert.equal(JSON.parse(recoveredResponse.value).params.value, value);
  await host.request('mcp.stop', { serverId: recoveredId });
  assert.equal((await host.nextEvent('recovered worker exit')).id, recoveredId);

  const soakStart = await host.request('mcp.start', {
    serverId: serverId(), command: 'node', args: [fixture], env: {}, packageRoot,
  });
  assert.ok(soakStart.result, soakStart.error);
  const soakId = soakStart.result.serverId;
  const beforeSoak = (await host.request('runtime.health')).result;
  for (let index = 0; index < 512; index++) {
    const payload = `soak-${index}`;
    await host.request('mcp.write', {
      serverId: soakId,
      line: JSON.stringify({ jsonrpc: '2.0', id: index, method: 'echo', params: { value: payload } }),
    });
    const event = await host.nextEvent(`soak response ${index}`);
    assert.equal(event.id, soakId);
    assert.equal(JSON.parse(event.value).params.value, payload);
  }
  const peakSoak = (await host.request('runtime.health')).result;
  assert.equal(peakSoak.activeWorkerCount, 1);
  assert.ok(peakSoak.rssBytes > 0);
  assert.ok(peakSoak.heapUsedBytes > 0);
  await host.request('mcp.stop', { serverId: soakId });
  assert.equal((await host.nextEvent('soak worker exit')).id, soakId);
  const afterSoak = (await host.request('runtime.health')).result;
  assert.equal(afterSoak.activeWorkerCount, 0);
  console.log(JSON.stringify({
    workerSoakMessages: 512,
    rssBytesBefore: beforeSoak.rssBytes,
    rssBytesDuring: peakSoak.rssBytes,
    rssBytesAfter: afterSoak.rssBytes,
    heapUsedBytesBefore: beforeSoak.heapUsedBytes,
    heapUsedBytesDuring: peakSoak.heapUsedBytes,
    heapUsedBytesAfter: afterSoak.heapUsedBytes,
    workersAfterCleanup: afterSoak.activeWorkerCount,
  }));

  const unapprovedCodeFailure = path.join(packageRoot, 'console-error-private-code.cjs');
  fs.writeFileSync(unapprovedCodeFailure, `
    const error = Object.assign(new Error('private message'), {
      code: 'PRIVATE_/data/user/0/app/files',
    });
    console.error('Error running script:', error);
    process.exit(1);
  `);
  const privateCodeStart = await host.request('mcp.start', {
    serverId: serverId(), command: 'node', args: [unapprovedCodeFailure], env: {}, packageRoot,
  });
  assert.equal(
    privateCodeStart.error,
    `MCP_WORKER_DIAGNOSTIC_CONSOLE_ERROR_ERROR_${compatibilitySuffix}`,
  );
  assert.doesNotMatch(privateCodeStart.error, /private|data\/user/);
  assert.equal((await host.nextEvent('unapproved worker exit')).event, 'mcp.exit');

  const outside = path.join(directory, 'outside.cjs');
  fs.writeFileSync(outside, 'module.exports = {};\n');
  fs.symlinkSync(outside, path.join(packageRoot, 'escape.cjs'));
  const escaped = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'node', args: ['escape.cjs'], env: {}, packageRoot,
  });
  assert.equal(escaped.error, 'MCP_START_ENTRY_INVALID');
  const directoryEntry = path.join(packageRoot, 'entry-directory');
  fs.mkdirSync(directoryEntry);
  fs.writeFileSync(path.join(directoryEntry, 'package.json'), JSON.stringify({ main: '../../outside.cjs' }));
  const directoryStart = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'node', args: ['entry-directory'], env: {}, packageRoot,
  });
  assert.equal(directoryStart.error, 'MCP_START_ENTRY_INVALID');

  const esmFixture = path.join(packageRoot, 'fixture.mjs');
  fs.writeFileSync(esmFixture, "import { setTimeout as delay } from 'node:timers/promises';\nawait delay(1);\nif (import.meta.main) setTimeout(() => process.stdin.on('data', chunk => process.stdout.write(chunk)), 50);\n");
  const esmStarted = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'node', args: [esmFixture], env: {}, packageRoot,
  });
  const esmId = esmStarted.result.serverId;
  await host.request('mcp.write', { serverId: esmId, line: '{"jsonrpc":"2.0","id":3}' });
  const esmResponse = await host.nextEvent('esm worker response');
  assert.equal(esmResponse.id, esmId);
  assert.equal(JSON.parse(esmResponse.value).id, 3);
  await host.request('mcp.stop', { serverId: esmId });
  assert.equal((await host.nextEvent('esm worker exit')).event, 'mcp.exit');

  fs.writeFileSync(path.join(packageRoot, 'dynamic-dependency.mjs'), "export const transportReady = true;\n");
  const cjsImportFixture = path.join(packageRoot, 'dynamic-import.cjs');
  fs.writeFileSync(cjsImportFixture, "process.stdin.on('data', async chunk => { const { transportReady } = await import('./dynamic-dependency.mjs'); if (transportReady) process.stdout.write(chunk); });\n");
  const dynamicStarted = await host.request('mcp.start', {
    serverId: serverId(),
    command: 'node', args: [cjsImportFixture], env: {}, packageRoot,
  });
  assert.ok(dynamicStarted.result, dynamicStarted.error);
  const dynamicId = dynamicStarted.result.serverId;
  await host.request('mcp.write', { serverId: dynamicId, line: '{"jsonrpc":"2.0","id":4}' });
  const dynamicResponse = await host.nextEvent('CommonJS dynamic import response');
  assert.equal(dynamicResponse.id, dynamicId);
  assert.equal(JSON.parse(dynamicResponse.value).id, 4);
  await host.request('mcp.stop', { serverId: dynamicId });
  assert.equal((await host.nextEvent('CommonJS dynamic import exit')).event, 'mcp.exit');

  const shutdownStarted = await host.request('mcp.start', {
    serverId: serverId(), command: 'node', args: [fixture], env: {}, packageRoot,
  });
  assert.ok(shutdownStarted.result, shutdownStarted.error);
  const unawaitedDisposal = host.request('mcp.stop', {
    serverId: shutdownStarted.result.serverId,
  });
  assert.deepEqual((await host.request('runtime.shutdown')).result, { shutdown: true });
  assert.deepEqual((await unawaitedDisposal).result, { stopped: true });
  assert.equal(await childExited, 0);
});
