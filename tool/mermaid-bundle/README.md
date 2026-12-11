# Mermaid bundle

The bundle is generated from `mermaid@11.16.1`'s npm `dist/mermaid.min.js`
with esbuild targeting Chrome 83, and selected core-js polyfills for APIs
missing from that engine. To reproduce it:

```sh
npm ci --prefix tool/mermaid-bundle
npm pack mermaid@11.16.1 --pack-destination /tmp
tar -xOf /tmp/mermaid-11.16.1.tgz package/dist/mermaid.min.js > /tmp/mermaid-upstream.min.js
tool/mermaid-bundle/build.sh /tmp/mermaid-upstream.min.js
```

The build verifies the upstream bundle's SHA-256 before transforming it and
creates both the uncompressed and deterministic gzip assets.
