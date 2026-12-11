const https = require('node:https');
const fs = require('node:fs');

const catalog = JSON.stringify({
  schemaVersion: 1,
  catalogId: 'chrome-fixture',
  assistants: [],
});
const requestCounts = new Map();
const active = new Set();
const closed = [];
const receivedHeaders = [];

const server = https.createServer({
  key: fs.readFileSync(process.env.CATALOG_TLS_KEY),
  cert: fs.readFileSync(process.env.CATALOG_TLS_CERT),
}, (request, response) => {
  response.setHeader('Access-Control-Allow-Origin', '*');
  response.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  response.setHeader('Access-Control-Allow-Headers', '*');
  if (request.method === 'OPTIONS') {
    response.writeHead(204).end();
    return;
  }

  const url = new URL(request.url, 'https://catalog.example');
  if (url.pathname === '/stats') {
    if (url.searchParams.has('reset')) {
      requestCounts.clear();
      active.clear();
      closed.length = 0;
      receivedHeaders.length = 0;
    }
    response.writeHead(200, { 'content-type': 'application/json' });
    response.end(JSON.stringify({
      counts: Object.fromEntries(requestCounts),
      active: active.size,
      closed,
      receivedHeaders,
    }));
    return;
  }

  const count = (requestCounts.get(url.pathname) || 0) + 1;
  requestCounts.set(url.pathname, count);
  receivedHeaders.push({
    path: url.pathname,
    authorization: request.headers.authorization || null,
    cookie: request.headers.cookie || null,
  });
  const activeRequest = { path: url.pathname };
  active.add(activeRequest);
  let sent = 0;
  let finished = false;
  response.on('close', () => {
    active.delete(activeRequest);
    if (!finished) closed.push({ path: url.pathname, sent });
  });

  if (url.pathname.startsWith('/redirect/')) {
    response.writeHead(302, { location: '/catalog.json' }).end();
    finished = true;
    return;
  }
  if (url.pathname === '/echo') {
    response.writeHead(200, { 'content-type': 'application/json' });
    response.end(JSON.stringify({
      authorization: request.headers.authorization || null,
      cookie: request.headers.cookie || null,
    }));
    finished = true;
    return;
  }
  if (url.pathname === '/slow-headers/catalog.json' && count === 1) {
    const timer = setTimeout(() => {
      if (response.destroyed) return;
      response.writeHead(200, { 'content-type': 'application/json' });
      response.end(catalog);
      finished = true;
    }, 2000);
    response.on('close', () => clearTimeout(timer));
    return;
  }
  if (url.pathname === '/slow/catalog.json' && count === 1) {
    response.writeHead(200, { 'content-type': 'application/json' });
    response.write('{"schemaVersion":1,');
    sent += 20;
    const interval = setInterval(() => {
      if (response.destroyed) return clearInterval(interval);
      response.write(' ');
      sent++;
    }, 30);
    response.on('close', () => clearInterval(interval));
    return;
  }
  if (url.pathname === '/large/catalog.json') {
    response.writeHead(200, { 'content-type': 'application/json' });
    const chunk = Buffer.alloc(64 * 1024, 0x20);
    const total = 64 * 1024 * 1024;
    const writeChunk = () => {
      if (response.destroyed) return;
      sent += chunk.length;
      if (sent >= total) {
        response.end();
        finished = true;
      } else if (!response.write(chunk)) {
        response.once('drain', writeChunk);
      } else {
        setTimeout(writeChunk, 2);
      }
    };
    writeChunk();
    return;
  }
  if (url.pathname === '/flaky/catalog.json' && count > 1) {
    response.writeHead(200, { 'content-type': 'application/json' });
    response.write('{"schemaVersion":1,');
    const interval = setInterval(() => {
      if (response.destroyed) return clearInterval(interval);
      response.write(' ');
    }, 30);
    response.on('close', () => clearInterval(interval));
    return;
  }

  response.writeHead(200, { 'content-type': 'application/json' });
  response.end(catalog);
  finished = true;
});

server.listen(Number(process.env.CATALOG_TEST_PORT || 8443), '0.0.0.0');
