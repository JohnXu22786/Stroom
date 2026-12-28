"""Report the source payload installed for either TeX renderer."""
import json
from pathlib import Path
import sys
import zipfile

bundle = Path(sys.argv[1])
bundle.mkdir(parents=True, exist_ok=True)
mode = sys.argv[2]
if mode == 'webview':
    assets = Path('assets/vendor/science')
    files = [assets / name for name in
             ('render.html', 'render.js', 'engine.js', 'glyphs.js')]
else:
    executable = bundle / (mode + ('.exe' if sys.platform == 'win32' else ''))
    if not executable.is_file():
        executable = bundle / mode
    module = bundle / (sys.argv[3] if len(sys.argv) > 3 else ('tex.aot' if mode == 'aot' else 'tex.wasm'))
    files = [executable, module, bundle / 'worker.js', bundle / 'files.bin']
raw = {path.name: path.stat().st_size for path in files}
archive = bundle / f'{mode}-payload.zip'
with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as output:
    for path in files:
        output.write(path, path.name)
report = {
    'engine': 'system_webview' if mode == 'webview' else f'quickjs_wamr_{mode}',
    'files_bytes': raw,
    'raw_total_bytes': sum(raw.values()),
    'zip_bytes': archive.stat().st_size,
    'scope': ('bundled renderer scripts and TeX data only; system WebView engine is supplied by OS'
              if mode == 'webview' else
              'renderer executable plus TeX module, worker, and compressed package data; excludes OS runtime and Flutter app'),
}
result = json.dumps(report, separators=(',', ':'))
(bundle / f'{mode}-package.json').write_text(json.dumps(report, indent=2))
print(f'::notice title=TeX renderer package::{result}')
