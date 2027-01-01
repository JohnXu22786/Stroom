'use strict';

const net = require('node:net');
const fs = require('node:fs');
const crypto = require('node:crypto');
const { Worker } = require('node:worker_threads');
const path = require('node:path');

const [host, portText, token] = process.argv.slice(2);
const port = Number(portText);
if (host !== '127.0.0.1' || !Number.isInteger(port) || port < 1 || port > 65535 || !token) {
  throw new Error('Invalid Stroom mobile broker arguments');
}

let active = true;
let terminal = false;
let retryDelayMs = 100;
let retryTimer = null;
let currentSocket = null;
const servers = new Map();
// Keep the entry registered until actual exit, even after mcp.stop removes
// the server from the message routing table.
const runningEntries = new Map();
const workerTerminations = new Map();
const stoppingServers = new Map();
let changingPackages = false;
const startingServers = new Set();
const cancelledStarts = new Set();
const wiredServerSockets = new WeakSet();
let disconnectedAt = Date.now();
const shutdownFile = `${__filename}.${token}.shutdown`;
const workerShimFile = `${__filename}.${token}.worker.cjs`;
const maxFrameBytes = 1024 * 1024;
const maxReconnectMs = 120000;
const workerShim = `
'use strict';
const { parentPort, workerData } = require('node:worker_threads');
if (workerData && workerData.stroomMobileMcpWorker === true) {
const workerCompat = require('./worker_compat.cjs');
const runtimeCompatibility = workerCompat.installFastUriCompatibility({
  packageRoot: workerData.packageRoot,
  parentPort,
});
console.error = (...values) => parentPort.postMessage({
  type: 'diagnostic',
  value: workerCompat.classifyConsoleError(values, runtimeCompatibility),
});
const output = process.stdout;
output.write = (chunk, encoding, callback) => {
  parentPort.postMessage({ type: 'stdout', value: Buffer.isBuffer(chunk) || chunk instanceof Uint8Array ? chunk : Buffer.from(String(chunk), typeof encoding === 'string' ? encoding : 'utf8') });
  if (typeof encoding === 'function') encoding();
  if (typeof callback === 'function') callback();
  return true;
};
const stdin = process.stdin;
const pendingInput = [];
let pendingInputBytes = 0;
const originalOn = stdin.on.bind(stdin);
stdin.on = (event, listener) => {
  const result = originalOn(event, listener);
  if (event === 'data' && pendingInputBytes > 0) {
    for (const chunk of pendingInput) stdin.emit('data', chunk);
    pendingInput.length = 0;
    pendingInputBytes = 0;
  }
  return result;
};
stdin.addListener = stdin.on;
for (const [key, value] of Object.entries(workerData.env)) process.env[key] = value;
parentPort.on('message', value => {
  if (value.type === 'stdin') {
    const chunk = Buffer.from(value.value, 'utf8');
    if (stdin.listenerCount('data') > 0) stdin.emit('data', chunk);
    else {
      pendingInputBytes += chunk.length;
      if (pendingInputBytes > 1024 * 1024) {
        parentPort.postMessage({ type: 'error', value: 'MCP input buffer exceeds the 1 MiB limit' });
        parentPort.close();
        process.exit(1);
      } else pendingInput.push(chunk);
    }
  } else if (value.type === 'close') stdin.emit('end');
});
setImmediate(() => parentPort.postMessage({ type: 'ready' }));
}
`;

function removeTranspiledEntry(file) {
  if (!file) return;
  try { fs.rmSync(file, { force: true }); } catch (_) {}
}

function proof(challenge) {
  return crypto.createHmac('sha256', token).update(challenge, 'utf8').digest('hex');
}

function hasValidProof(actual, challenge) {
  if (typeof actual !== 'string') return false;
  const expected = Buffer.from(proof(challenge), 'hex');
  const received = Buffer.from(actual, 'hex');
  return received.length === expected.length && crypto.timingSafeEqual(received, expected);
}

function terminateWorker(worker) {
  let termination = workerTerminations.get(worker);
  if (termination) return termination;
  termination = Promise.resolve().then(() => worker.terminate());
  workerTerminations.set(worker, termination);
  termination.then(
    () => {
      workerTerminations.delete(worker);
      runningEntries.delete(worker);
    },
    () => workerTerminations.delete(worker),
  );
  return termination;
}

function terminateRunningWorkers() {
  return Promise.all([...runningEntries.keys()].map(terminateWorker));
}

function cleanupArtifacts() {
  for (const file of [__filename, shutdownFile, workerShimFile]) {
    try { fs.rmSync(file, { force: true }); } catch (_) {}
  }
}

function stopHost(socket = currentSocket) {
  terminal = true;
  clearInterval(shutdownPoll);
  if (retryTimer) clearTimeout(retryTimer);
  socket?.destroy();
  for (const worker of runningEntries.keys()) terminateWorker(worker).catch(() => {});
  servers.clear();
  startingServers.clear();
  cancelledStarts.clear();
  cleanupArtifacts();
}

function write(socket, frame) {
  const text = JSON.stringify(frame);
  if (Buffer.byteLength(text, 'utf8') > maxFrameBytes) {
    throw new Error('Broker response exceeds the 1 MiB limit');
  }
  socket.write(`${text}\n`);
}

function packageDirectory(root) {
  // Android and iOS can expose different textual paths for the same app
  // directory (for example /data/data vs /data/user/0 and /var vs /private).
  // Resolve the parent alias, but reject a symlink at the package-root itself.
  const supportDirectory = fs.realpathSync(path.dirname(process.argv[1]));
  const requested = path.resolve(root);
  let requestedParent;
  try {
    requestedParent = fs.realpathSync(path.dirname(requested));
  } catch (_) {
    throw new Error('MCP_START_ROOT_INVALID');
  }
  if (root !== path.normalize(root) || path.basename(requested) !== 'mcp-packages' ||
      requestedParent !== supportDirectory) {
    throw new Error('MCP_START_ROOT_INVALID');
  }
  const directory = path.join(supportDirectory, 'mcp-packages');
  const stat = fs.lstatSync(directory, { throwIfNoEntry: false });
  if (!stat) fs.mkdirSync(directory, { mode: 0o700 });
  else if (!stat.isDirectory() || stat.isSymbolicLink()) {
    throw new Error('MCP_START_ROOT_INVALID');
  }
  return fs.realpathSync(directory);
}

function mcpStartFailure(error) {
  const message = error?.message;
  if (message === 'MCP_START_ROOT_INVALID' ||
      message === 'MCP_START_ENTRY_INVALID' ||
      message === 'MCP_WORKER_STARTUP_TIMEOUT' ||
      message === 'MCP_WORKER_STARTUP_EXIT' ||
      message === 'MCP_WORKER_STARTUP_ERROR') return message;
  if (typeof message === 'string' &&
      /^MCP_WORKER_(?:STARTUP_(?:EXIT|ERROR|TIMEOUT)|TYPESCRIPT_TRANSPILE_ERROR|DIAGNOSTIC_[A-Z0-9_]{1,128})(?:_REGEX_PROPERTY_ESCAPES_(?:SUPPORTED|UNSUPPORTED)_FAST_URI_FALLBACK_(?:NOT_NEEDED|PENDING|APPLIED|HOOK_UNAVAILABLE|SOURCE_UNAVAILABLE|PATTERN_NOT_FOUND|PATTERN_AMBIGUOUS))?$/.test(message)) return message;
  return 'MCP_START_CONFIGURATION_INVALID';
}

// Never serialize raw package errors: registry URLs and local paths may
// contain private data. Only expose fixed categories to Flutter and CI.
function packageFailure(error) {
  const code = error?.cause?.code || error?.code;
  if (error?.message === 'MCP_PACKAGE_IN_USE') return 'MCP_PACKAGE_IN_USE';
  if (['EAI_AGAIN', 'ENOTFOUND'].includes(code)) return 'MCP_PACKAGE_DNS';
  if (['ECONNRESET', 'ECONNREFUSED', 'ENETUNREACH', 'EHOSTUNREACH'].includes(code)) return 'MCP_PACKAGE_NETWORK';
  if (error?.name === 'TimeoutError' || ['ETIMEDOUT', 'UND_ERR_CONNECT_TIMEOUT'].includes(code)) return 'MCP_PACKAGE_TIMEOUT';
  if (['UNABLE_TO_VERIFY_LEAF_SIGNATURE', 'UNABLE_TO_GET_ISSUER_CERT_LOCALLY', 'CERT_HAS_EXPIRED'].includes(code)) return 'MCP_PACKAGE_TLS';
  if (['ENOSPC', 'EACCES', 'EROFS'].includes(code)) return 'MCP_PACKAGE_STORAGE';
  if (code === 'MODULE_NOT_FOUND') return 'MCP_PACKAGE_BUNDLE';
  if (error?.message === 'npm integrity check failed') return 'MCP_PACKAGE_INTEGRITY';
  if (error?.message === 'fetch failed') return 'MCP_PACKAGE_FETCH';
  if (/^npm request failed \(429\)/.test(error?.message)) return 'MCP_PACKAGE_RATE_LIMIT';
  if (/^npm request failed /.test(error?.message)) return 'MCP_PACKAGE_HTTP';
  if (/^(Missing|Unsatisfied|Unsupported|Could not resolve|No npm release)/.test(error?.message)) return 'MCP_PACKAGE_RESOLUTION';
  return 'MCP_PACKAGE_FAILED';
}

function handle(request, socket) {
  if (!request || typeof request !== 'object' || typeof request.id !== 'string' ||
      typeof request.method !== 'string' || !request.params || typeof request.params !== 'object') {
    throw new Error('Invalid request envelope');
  }
  switch (request.method) {
    case 'runtime.health': {
      const memory = process.memoryUsage();
      return {
        version: process.version,
        platform: process.platform,
        arch: process.arch,
        rssBytes: memory.rss,
        heapUsedBytes: memory.heapUsed,
        activeWorkerCount: runningEntries.size,
      };
    }
    case 'runtime.start':
      active = true;
      return { started: true };
    case 'runtime.stop':
      active = false;
      for (const id of startingServers) cancelledStarts.add(id);
      return terminateRunningWorkers()
        .then(() => { servers.clear(); return { stopped: true }; });
    case 'runtime.echo':
      if (!active) throw new Error('Broker session is stopped');
      if (typeof request.params.value !== 'string') throw new Error('echo.value must be a string');
      return { value: request.params.value };
    case 'package.manage': {
      if (!active || changingPackages) throw new Error('Package manager unavailable');
      const { action, spec } = request.params;
      const root = packageDirectory(request.params.root);
      const { manage } = require('./packages.bundle.cjs');
      if (action === 'status') return manage({ action, root, spec });
      const split = spec.lastIndexOf('@');
      const name = split > 0 ? spec.slice(0, split) : spec;
      const prefix = path.join(root, name).toLowerCase() + path.sep;
      for (const entry of runningEntries.values()) {
        if (entry.toLowerCase().startsWith(prefix)) {
          throw new Error('MCP_PACKAGE_IN_USE');
        }
      }
      changingPackages = true;
      return Promise.resolve().then(() => manage({ action, root, spec }))
        .finally(() => { changingPackages = false; });
    }
    case 'mcp.start': {
      if (changingPackages) throw new Error('Package operation pending');
      if (!active) throw new Error('Broker session is stopped');
      const { serverId, command, args = [], env = {}, packageRoot } = request.params;
      if (typeof command !== 'string' || !Array.isArray(args) ||
          !args.every(value => typeof value === 'string') ||
          !env || typeof env !== 'object' || Array.isArray(env) ||
          typeof packageRoot !== 'string') throw new Error('Invalid MCP server configuration');
      if (typeof serverId !== 'string' || !/^mcp-[0-9a-f]{64}$/.test(serverId) ||
          servers.has(serverId) || startingServers.has(serverId) || stoppingServers.has(serverId)) throw new Error('Invalid or duplicate MCP server id');
      const id = serverId;
      startingServers.add(id);
      const root = packageDirectory(packageRoot);
      let entry = command;
      let workerArgs = args;
      if (command.split(/[\\/]/).pop() === 'npx') {
        const packageIndex = args.findIndex(value => !value.startsWith('-'));
        if (packageIndex < 0) throw new Error('npx MCP configuration must include a package name');
        const packageSpecifier = args[packageIndex];
        const lastSlash = packageSpecifier.lastIndexOf('/');
        const versionSeparator = packageSpecifier.lastIndexOf('@');
        const requestedVersion = versionSeparator > (packageSpecifier.startsWith('@') ? lastSlash : -1)
          ? packageSpecifier.slice(versionSeparator + 1) : null;
        const packageName = versionSeparator > (packageSpecifier.startsWith('@') ? lastSlash : -1)
          ? packageSpecifier.slice(0, versionSeparator) : packageSpecifier;
        if (!/^(@[a-z0-9._-]+\/)?[a-z0-9._-]+$/i.test(packageName)) throw new Error('Invalid npx package name');
        if (requestedVersion && requestedVersion !== 'latest' && !/^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/.test(requestedVersion)) {
          throw new Error('Mobile npx supports exact package versions or @latest');
        }
        const packagePath = path.resolve(root, packageName);
        if (!packagePath.startsWith(root + path.sep)) throw new Error('MCP_START_ENTRY_INVALID');
        let realPackagePath;
        try {
          realPackagePath = fs.realpathSync(packagePath);
        } catch (_) {
          throw new Error('MCP_START_ENTRY_INVALID');
        }
        if (!realPackagePath.startsWith(root + path.sep)) throw new Error('MCP_START_ENTRY_INVALID');
        const manifestPath = fs.realpathSync(path.join(realPackagePath, 'package.json'));
        if (!manifestPath.startsWith(realPackagePath + path.sep)) throw new Error('MCP_START_ENTRY_INVALID');
        const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
        if (requestedVersion && requestedVersion !== 'latest' && manifest.version !== requestedVersion) {
          throw new Error('Installed MCP package version does not match npx configuration');
        }
        const bin = typeof manifest.bin === 'string' ? manifest.bin :
          (manifest.bin && (manifest.bin[manifest.name.split('/').pop()] ||
            (Object.keys(manifest.bin).length === 1 ? Object.values(manifest.bin)[0] : null)));
        if (typeof bin !== 'string') throw new Error('Installed MCP package has no default executable');
        try {
          entry = fs.realpathSync(path.resolve(realPackagePath, bin));
        } catch (_) {
          throw new Error('MCP_START_ENTRY_INVALID');
        }
        if (!entry.startsWith(realPackagePath + path.sep)) throw new Error('MCP_START_ENTRY_INVALID');
        workerArgs = args.slice(packageIndex + 1);
      } else if (command === 'node') {
        entry = workerArgs.shift();
        if (!entry) throw new Error('Node MCP configuration must include an entry script');
        try {
          entry = fs.realpathSync(path.resolve(root, entry));
        } catch (_) {
          throw new Error('MCP_START_ENTRY_INVALID');
        }
        if (!entry.startsWith(root + path.sep)) throw new Error('MCP_START_ENTRY_INVALID');
      } else {
        throw new Error('Mobile MCP only supports Node.js entrypoints and installed npx packages');
      }
      if (!fs.statSync(entry).isFile()) throw new Error('MCP_START_ENTRY_INVALID');
      if (!fs.existsSync(workerShimFile)) {
        fs.writeFileSync(workerShimFile, workerShim, { flag: 'wx', mode: 0o600 });
      }
      let worker;
      let transpiledEntry;
      let workerEntry = entry;
      if (entry.endsWith('.ts')) {
        try {
          const compiler = require('./packages.bundle.cjs');
          const source = fs.readFileSync(entry, 'utf8');
          const output = compiler.transpileTypescript(source, entry);
          const candidate = path.join(
            path.dirname(entry),
            `.${path.basename(entry)}.${id}.${crypto.randomUUID()}.mjs`,
          );
          const transpiledFd = fs.openSync(candidate, 'wx', 0o600);
          transpiledEntry = candidate;
          try {
            fs.writeFileSync(transpiledFd, output);
          } finally {
            fs.closeSync(transpiledFd);
          }
          workerEntry = transpiledEntry;
        } catch (_) {
          removeTranspiledEntry(transpiledEntry);
          throw new Error('MCP_WORKER_TYPESCRIPT_TRANSPILE_ERROR');
        }
      }
      try {
        worker = new Worker(workerEntry, {
          argv: workerArgs,
          execArgv: [...process.execArgv, '--require', workerShimFile],
          workerData: { entry: workerEntry, env, packageRoot: root, stroomMobileMcpWorker: true },
        });
      } catch (_) {
        removeTranspiledEntry(transpiledEntry);
        throw new Error('MCP_WORKER_STARTUP_ERROR');
      }
      let resolveReady;
      let rejectReady;
      const ready = new Promise((resolve, reject) => {
        resolveReady = resolve;
        rejectReady = reject;
      });
      runningEntries.set(worker, entry);
      worker.once('exit', () => {
        runningEntries.delete(worker);
        removeTranspiledEntry(transpiledEntry);
      });
      const server = {
        worker,
        socket,
        outputBuffer: Buffer.alloc(0),
        ready: false,
        startupDiagnostic: null,
        compatibilityDiagnostic: null,
      };
      const withCompatibility = diagnostic => {
        if (diagnostic.includes('_REGEX_PROPERTY_ESCAPES_')) return diagnostic;
        const compatibility = server.compatibilityDiagnostic?.replace('MCP_WORKER_COMPAT_', '');
        return compatibility ? `${diagnostic}_${compatibility}` : diagnostic;
      };
      servers.set(id, server);
      if (!wiredServerSockets.has(socket)) {
        wiredServerSockets.add(socket);
        socket.once('close', () => {
          for (const [serverId, item] of servers) {
            if (item.socket === socket) {
              servers.delete(serverId);
              item.worker.terminate().catch(() => {});
            }
          }
        });
      }
      let startupTimeout;
      const abortStart = error => {
        if (server.ready) return;
        servers.delete(id);
        startingServers.delete(id);
        cancelledStarts.delete(id);
        if (startupTimeout) clearTimeout(startupTimeout);
        rejectReady(error);
        worker.terminate().catch(() => {});
      };
      worker.on('message', event => {
        if (event && event.type === 'compatibility' &&
            typeof event.value === 'string' &&
            /^MCP_WORKER_COMPAT_REGEX_PROPERTY_ESCAPES_(?:SUPPORTED|UNSUPPORTED)_FAST_URI_FALLBACK_(?:NOT_NEEDED|PENDING|APPLIED|HOOK_UNAVAILABLE|SOURCE_UNAVAILABLE|PATTERN_NOT_FOUND|PATTERN_AMBIGUOUS)$/.test(event.value)) {
          server.compatibilityDiagnostic = event.value;
          return;
        }
        if (event && event.type === 'diagnostic' &&
            typeof event.value === 'string' &&
            /^MCP_WORKER_DIAGNOSTIC_[A-Z0-9_]{1,128}(?:_REGEX_PROPERTY_ESCAPES_(?:SUPPORTED|UNSUPPORTED)_FAST_URI_FALLBACK_(?:NOT_NEEDED|PENDING|APPLIED|HOOK_UNAVAILABLE|SOURCE_UNAVAILABLE|PATTERN_NOT_FOUND|PATTERN_AMBIGUOUS))?$/.test(event.value)) {
          server.startupDiagnostic = event.value;
          return;
        }
        if (event && event.type === 'ready') {
          server.ready = true;
          resolveReady();
          return;
        }
        if (event && (event.type === 'stdout' || event.type === 'error')) {
          if (!server.ready && event.type === 'stdout') return;
          try {
            if (event.type === 'error') {
              const diagnostic = withCompatibility('MCP_WORKER_STARTUP_ERROR');
              abortStart(new Error(diagnostic));
              write(socket, { event: 'mcp.server', id, type: 'error', value: diagnostic });
            }
            else {
              const chunk = Buffer.from(event.value);
              server.outputBuffer = Buffer.concat([server.outputBuffer, chunk]);
              let newline;
              while ((newline = server.outputBuffer.indexOf(10)) >= 0) {
                const line = server.outputBuffer.subarray(0, newline).toString('utf8');
                server.outputBuffer = server.outputBuffer.subarray(newline + 1);
                if (Buffer.byteLength(line, 'utf8') > maxFrameBytes) throw new Error('MCP response exceeds frame limit');
                write(socket, { event: 'mcp.server', id, type: 'stdout', value: line });
              }
              if (server.outputBuffer.length > maxFrameBytes) throw new Error('MCP response exceeds frame limit');
            }
          } catch (_) { worker.terminate().catch(() => {}); servers.delete(id); }
        }
      });
      worker.on('exit', code => {
        servers.delete(id);
        if (!server.ready) {
          abortStart(new Error(server.startupDiagnostic ||
            withCompatibility('MCP_WORKER_STARTUP_EXIT')));
        }
        startingServers.delete(id);
        cancelledStarts.delete(id);
        try { write(socket, { event: 'mcp.exit', id, code }); } catch (_) {}
      });
      worker.on('error', error => {
        const diagnostic = withCompatibility(server.ready
          ? 'MCP_WORKER_RUNTIME_ERROR'
          : 'MCP_WORKER_STARTUP_ERROR');
        if (!server.ready) abortStart(new Error(diagnostic));
        else servers.delete(id);
        try { write(socket, { event: 'mcp.server', id, type: 'error', value: diagnostic }); } catch (_) {}
      });
      startupTimeout = setTimeout(() => abortStart(new Error(withCompatibility('MCP_WORKER_STARTUP_TIMEOUT'))), 14000);
      return ready.then(async () => {
        clearTimeout(startupTimeout);
        if (cancelledStarts.delete(id)) {
          startingServers.delete(id);
          servers.delete(id);
          await worker.terminate();
          throw new Error('MCP worker startup was cancelled');
        }
        startingServers.delete(id);
        return {
          serverId: id,
          entry,
          compatibility: server.compatibilityDiagnostic || 'MCP_WORKER_COMPAT_PROBE_MISSING',
        };
      }, error => {
        clearTimeout(startupTimeout);
        startingServers.delete(id);
        cancelledStarts.delete(id);
        throw error;
      });
    }
    case 'mcp.write': {
      const server = servers.get(String(request.params.serverId));
      if (!server) throw new Error('MCP server is not running');
      if (typeof request.params.line !== 'string' || Buffer.byteLength(request.params.line, 'utf8') > maxFrameBytes) throw new Error('Invalid MCP input frame');
      server.worker.postMessage({ type: 'stdin', value: `${request.params.line}\n` });
      return { written: true };
    }
    case 'mcp.stop': {
      const id = String(request.params.serverId);
      if (startingServers.has(id)) cancelledStarts.add(id);
      const stopping = stoppingServers.get(id);
      if (stopping) return stopping;
      const server = servers.get(id);
      if (!server) return { stopped: true };
      servers.delete(id);
      const termination = terminateWorker(server.worker).then(() => ({ stopped: true }));
      stoppingServers.set(id, termination);
      termination.then(
        () => stoppingServers.delete(id),
        () => stoppingServers.delete(id),
      );
      return termination;
    }
    case 'runtime.shutdown':
      active = false;
      terminal = true;
      clearInterval(shutdownPoll);
      if (retryTimer) clearTimeout(retryTimer);
      for (const id of startingServers) cancelledStarts.add(id);
      return terminateRunningWorkers()
        .then(() => {
          servers.clear();
          setImmediate(() => {
            socket.end();
            cleanupArtifacts();
          });
          return { shutdown: true };
        });
    default:
      if (!active) throw new Error('Broker session is stopped');
      throw new Error(`Unsupported broker method: ${request.method}`);
  }
}

function connect() {
  if (terminal || fs.existsSync(shutdownFile) || Date.now() - disconnectedAt > maxReconnectMs) {
    stopHost();
    return;
  }
  const socket = net.createConnection({ host, port });
  currentSocket = socket;
  let buffer = '';
  let authenticated = false;
  let handshakeStage = 0;
  let hostChallenge = null;
  socket.setEncoding('utf8');
  socket.on('data', chunk => {
    buffer += chunk;
    let newline;
    while ((newline = buffer.indexOf('\n')) >= 0) {
      const line = buffer.slice(0, newline);
      buffer = buffer.slice(newline + 1);
      if (Buffer.byteLength(line, 'utf8') > maxFrameBytes) {
        socket.destroy(new Error('Broker request exceeds the 1 MiB limit'));
        return;
      }
      if (!authenticated) {
        try {
          const frame = JSON.parse(line);
          if (handshakeStage === 0 && frame.type === 'challenge' &&
              typeof frame.challenge === 'string') {
            socket.write(`${JSON.stringify({ type: 'hello', proof: proof(frame.challenge) })}\n`);
            handshakeStage = 1;
            continue;
          }
          if (handshakeStage === 1 && frame.type === 'ready' && frame.version === 'v26.15.1' &&
              typeof frame.challenge === 'string') {
            hostChallenge = crypto.randomBytes(32).toString('hex');
            socket.write(`${JSON.stringify({ type: 'ready-proof', proof: proof(frame.challenge) })}\n`);
            socket.write(`${JSON.stringify({ type: 'verify-host', challenge: hostChallenge })}\n`);
            handshakeStage = 2;
            continue;
          }
          if (handshakeStage === 2 && frame.type === 'host-proof' &&
              hasValidProof(frame.proof, hostChallenge)) {
            authenticated = true;
            disconnectedAt = 0;
            retryDelayMs = 100;
            write(socket, { type: 'accepted' });
            continue;
          }
          throw new Error('Invalid Stroom host authentication frame');
        } catch (_) {
          socket.destroy();
          return;
        }
        continue;
      }
      let request;
      try {
        request = JSON.parse(line);
        Promise.resolve(handle(request, socket)).then(result => {
          if (!socket.destroyed) write(socket, { id: request.id, result });
        }).catch(error => {
          if (request.method === 'mcp.start' && typeof request.params?.serverId === 'string') {
            startingServers.delete(request.params.serverId);
            cancelledStarts.delete(request.params.serverId);
          }
          if (!socket.destroyed && typeof request.id === 'string') {
            const failure = request.method === 'package.manage'
              ? packageFailure(error)
              : request.method === 'mcp.start' ? mcpStartFailure(error) : 'Broker request failed';
            try { write(socket, { id: request.id.slice(0, 128), error: failure }); } catch (_) { socket.destroy(); }
          }
        });
      } catch (error) {
        if (request?.method === 'mcp.start' && typeof request.params?.serverId === 'string') {
          startingServers.delete(request.params.serverId);
          cancelledStarts.delete(request.params.serverId);
        }
        if (request && typeof request.id === 'string') {
          try {
            const failure = request.method === 'package.manage'
              ? packageFailure(error)
              : request.method === 'mcp.start' ? mcpStartFailure(error) : 'Broker request failed';
            write(socket, { id: request.id.slice(0, 128), error: failure });
          } catch (_) {
            socket.destroy();
            return;
          }
        } else {
          socket.destroy();
          return;
        }
      }
    }
    if (Buffer.byteLength(buffer, 'utf8') > maxFrameBytes) {
      socket.destroy(new Error('Broker request exceeds the 1 MiB limit'));
    }
  });
  socket.on('error', () => socket.destroy());
  socket.on('close', () => {
    if (terminal) return;
    if (disconnectedAt === 0) disconnectedAt = Date.now();
    if (Date.now() - disconnectedAt > maxReconnectMs) {
      stopHost();
      return;
    }
    retryTimer = setTimeout(connect, retryDelayMs);
    retryDelayMs = Math.min(retryDelayMs * 2, 5000);
  });
}

const shutdownPoll = setInterval(() => {
  if (fs.existsSync(shutdownFile) ||
      (disconnectedAt !== 0 && Date.now() - disconnectedAt > maxReconnectMs)) {
    stopHost();
  }
}, 250);

connect();
