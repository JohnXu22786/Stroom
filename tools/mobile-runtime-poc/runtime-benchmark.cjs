'use strict';

// A deterministic, offline fixture for measuring the embedded runtime after
// launch. Host runners measure launch-to-marker time; this captures the
// runtime's own memory and event-loop observations without executing packages.
const fs = require('node:fs');
const os = require('node:os');

const start = process.hrtime.bigint();
const payload = Buffer.alloc(1024 * 1024, 0x5a);
const payloadHash = payload.reduce((sum, byte) => (sum + byte) >>> 0, 0);
Promise.all(Array.from({ length: 8 }, (_, index) => new Promise((resolve) => {
  setTimeout(() => resolve(index), 25);
}))).then((concurrentResults) => {
  const usage = process.memoryUsage();
  const result = {
    marker: 'MOBILE_RUNTIME_BENCHMARK_V1',
    node: process.version,
    platform: `${process.platform}-${process.arch}`,
    cpus: os.cpus().length,
    fixtureElapsedMs: Number(process.hrtime.bigint() - start) / 1e6,
    rssBytes: usage.rss,
    heapUsedBytes: usage.heapUsed,
    externalBytes: usage.external,
    fixtureBytes: payload.length,
    fixtureChecksum: payloadHash,
    concurrentTasks: concurrentResults.length,
  };
  if (payloadHash !== 94371840 || usage.rss <= 0 || usage.heapUsed <= 0 ||
      concurrentResults.length !== 8) {
    throw new Error('Runtime benchmark fixture did not produce valid measurements');
  }
  console.log(JSON.stringify(result));
  console.log('MOBILE_RUNTIME_BENCHMARK_V1 RESULT:PASS');
});
