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

const brokerPath = path.resolve(__dirname, '../assets/mobile-node/broker.cjs');

function proof(token, challenge) {
  return crypto.createHmac('sha256', token).update(challenge, 'utf8').digest('hex');
}

function createHost(server, token) {
  let brokerSocket;
  let brokerAuthenticatedResolve;
  const brokerAuthenticated = new Promise(resolve => { brokerAuthenticatedResolve = resolve; });
  let handshakeStage = 0;
  let buffer = '';
  let brokerChallenge;
  let hostChallenge;
  let nextId = 0;
  const pending = new Map();

  server.on('connection', socket => {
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
          waiter(frame);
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
  });

  return {
    brokerAuthenticated,
    request(method, params = {}) {
      const id = String(++nextId);
      return new Promise(resolve => {
        pending.set(id, resolve);
        brokerSocket.write(`${JSON.stringify({ id, method, params })}\n`);
      });
    },
  };
}

test('broker authenticates both loopback peers and serves lifecycle plus UTF-8 requests', async t => {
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
  t.after(() => {
    child.kill();
    server.close();
    fs.rmSync(directory, { recursive: true, force: true });
  });

  await host.brokerAuthenticated;
  assert.deepEqual((await host.request('runtime.health')).result, {
    version: process.version,
    platform: process.platform,
    arch: process.arch,
  });
  const value = '交易 🙂 café';
  assert.deepEqual((await host.request('runtime.echo', { value })).result, { value });
  assert.deepEqual((await host.request('runtime.stop')).result, { stopped: true });
  assert.deepEqual((await host.request('runtime.start')).result, { started: true });
  assert.deepEqual((await host.request('runtime.shutdown')).result, { shutdown: true });
  const [code] = await once(child, 'exit');
  assert.equal(code, 0);
});
