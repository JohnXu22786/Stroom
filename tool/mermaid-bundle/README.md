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

The generated files are kept in the repository as a reproducible CDN source,
but are excluded from Flutter's application assets. The app loads the pinned
GitHub commit through jsDelivr, with SHA-384 subresource integrity and anonymous
cross-origin requests. To update the library, first publish the regenerated
bundle in a commit, then update the immutable commit URL and SHA-384 value in
both `lib/widgets/mermaid_render_widget.dart` and `assets/vendor/mermaid_render.html`.
Bump the web template version in both files, refresh the dependency notices, and
verify old and current Android WebViews with a cold cache and network disabled
as well as enabled. A CDN cache may permit later offline rendering, but is not
an offline availability guarantee.
