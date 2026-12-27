# Chat timeline

Stroom adapts the Flutter layout and interaction of [dsh-Go](https://github.com/JohnXu22786/dsh-Go/tree/c7a17b10a3f66a5f9c7cc3070ba1a08093587fa6/app/lib/ui/chat) (AGPL-3.0) for Stroom's message segments, theme, localization and streaming renderer. Sources include chat_rows.dart and the user bubble, assistant message, message actions, thinking pill, stream row, tool row and turn process widgets. The thinking pill credits portions derived from [PiPilot](https://github.com/CikeSeven/pi_pilot).

Copyright (c) 2026 CikeSeven

```text
MIT License

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

# Linux offline science worker

The Linux x64 bundle includes [QuickJS-ng 0.11.0](https://github.com/quickjs-ng/quickjs/tree/6a9fe9af5ca0bf7c49ae697edef44864272317d1)
(MIT) and [WebAssembly Micro Runtime 2.4.4](https://github.com/bytecodealliance/wasm-micro-runtime/tree/8c18e3f68b16c4bcaf05996b2636f6ed2b4cf629)
(Apache-2.0 WITH LLVM-exception). The bundle contains their licenses under
`lib/science/` as `QuickJS-LICENSE.txt` and `WAMR-LICENSE.txt`.

Stroom's Linux changes to the TikZJax worker (December 2026) are in
`linux/science/prepare.py` and `linux/science/bridge.js`. The build compiles
TeX ahead of time and repacks its in-memory files. See the renderer notices
and licenses under `data/flutter_assets/assets/vendor/science/` in the bundle.
