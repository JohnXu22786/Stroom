const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

test('bundled Mermaid parses diagrams without newer JavaScript APIs', async () => {
  class LegacyURL extends URL {}
  LegacyURL.canParse = undefined;
  const context = vm.createContext({console, setTimeout, clearTimeout, TextEncoder, TextDecoder, URL: LegacyURL, performance});
  vm.runInContext(`Array.prototype.at = undefined; String.prototype.at = undefined;
    String.prototype.replaceAll = undefined; Object.hasOwn = undefined;
    globalThis.structuredClone = undefined; globalThis.AggregateError = undefined;`, context);
  const bundle = fs.readFileSync(path.join(__dirname, '../../assets/vendor/mermaid.min.js'), 'utf8');
  vm.runInContext(bundle, context);
  assert.equal(vm.runInContext("URL.canParse('http:example.com')", context), true);
  const result = await context.mermaid.parse('graph TD\nA --> B');
  assert.equal(result.diagramType, 'flowchart-v2');
});
