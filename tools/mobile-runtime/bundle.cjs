'use strict';

const fs = require('node:fs');
const path = require('node:path');
const esbuild = require('esbuild-wasm');

// Include notices with the single JS file copied into app-private storage.
const licenses = [];
for (const [dir, metadata] of Object.entries(require('./package-lock.json').packages)) {
  if (!dir || metadata.dev) continue;
  const file = fs.readdirSync(dir).find(name => /^LICENSE(\.md)?$/i.test(name));
  licenses.push(dir + '\n' + fs.readFileSync(path.join(dir, file), 'utf8'));
}
esbuild.buildSync({
  entryPoints: ['../../assets/mobile-node/packages.cjs'],
  outfile: '../../assets/mobile-node/packages.bundle.cjs',
  nodePaths: [path.join(__dirname, 'node_modules')],
  platform: 'node',
  bundle: true,
  footer: { js: '/*\n' + licenses.join('\n').replaceAll('*/', '* /') + '\n*/' },
});
