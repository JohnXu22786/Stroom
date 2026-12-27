'use strict';

const net = require('node:net');
const fs = require('node:fs');
const crypto = require('node:crypto');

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
let disconnectedAt = Date.now();
const shutdownFile = `${__filename}.${token}.shutdown`;
const maxFrameBytes = 1024 * 1024;
const maxReconnectMs = 120000;

function proof(challenge) {
  return crypto.createHmac('sha256', token).update(challenge, 'utf8').digest('hex');
}

function hasValidProof(actual, challenge) {
  if (typeof actual !== 'string') return false;
  const expected = Buffer.from(proof(challenge), 'hex');
  const received = Buffer.from(actual, 'hex');
  return received.length === expected.length && crypto.timingSafeEqual(received, expected);
}

function cleanupArtifacts() {
  for (const file of [__filename, shutdownFile]) {
    try { fs.rmSync(file, { force: true }); } catch (_) {}
  }
}

function stopHost(socket = currentSocket) {
  terminal = true;
  clearInterval(shutdownPoll);
  if (retryTimer) clearTimeout(retryTimer);
  socket?.destroy();
  cleanupArtifacts();
}

function write(socket, frame) {
  const text = JSON.stringify(frame);
  if (Buffer.byteLength(text, 'utf8') > maxFrameBytes) {
    throw new Error('Broker response exceeds the 1 MiB limit');
  }
  socket.write(`${text}\n`);
}

function handle(request, socket) {
  if (!request || typeof request !== 'object' || typeof request.id !== 'string' ||
      typeof request.method !== 'string' || !request.params || typeof request.params !== 'object') {
    throw new Error('Invalid request envelope');
  }
  switch (request.method) {
    case 'runtime.health':
      return { version: process.version, platform: process.platform, arch: process.arch };
    case 'runtime.start':
      active = true;
      return { started: true };
    case 'runtime.stop':
      active = false;
      return { stopped: true };
    case 'runtime.echo':
      if (!active) throw new Error('Broker session is stopped');
      if (typeof request.params.value !== 'string') throw new Error('echo.value must be a string');
      return { value: request.params.value };
    case 'runtime.shutdown':
      active = false;
      terminal = true;
      clearInterval(shutdownPoll);
      if (retryTimer) clearTimeout(retryTimer);
      setImmediate(() => {
        socket.end();
        cleanupArtifacts();
      });
      return { shutdown: true };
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
        const result = handle(request, socket);
        write(socket, { id: request.id, result });
      } catch (error) {
        if (request && typeof request.id === 'string') {
          try {
            write(socket, { id: request.id.slice(0, 128), error: 'Broker request failed' });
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
