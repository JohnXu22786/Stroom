"""Adapt only Stroom's pinned worker. Keep the TeX filesystem and DVI converter."""
import base64
import gzip
import json
from pathlib import Path
import re
import sys
import zlib

HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[2] / 'assets/vendor/science'


def prepare(folder):
    js = (ASSETS / 'engine.js').read_text()
    start = js.index('const files =')
    end = js.index('/*! For license information', start)
    pack = bytearray()
    index = {}
    for name, chunks in re.findall(r'"([^"]+)" : \[(.*?)\]\.join', js[start:end], re.S):
        data = gzip.decompress(base64.b64decode(''.join(json.loads('[' + chunks.rstrip().rstrip(',') + ']'))))
        if name == 'tex.wasm.gz':
            (folder / 'tex.wasm').write_bytes(data)
            continue
        compressed = zlib.compress(data, 9)
        index[name] = (len(pack), len(compressed), len(data))
        pack.extend(compressed)
    if 'core.dump.gz' not in index or 'tex.wasm.gz' not in js[start:end]:
        raise ValueError('Check the format of the vendor.py file map')
    (folder / 'files.bin').write_bytes(pack)
    js = js[:start] + 'const files = ' + json.dumps(index) + ';\n' + js[end:]
    # WAMR loads the module itself. Use native inflate for the remaining
    # packed resources, including the sparse snapshot on first load.
    start = js.index('$n=async A=>')
    end = js.index(',AB=async A=>', start)
    js = js[:start] + '$n=async name=>new Uint8Array(inflateFile(...files[name]))' + js[end:]
    needle = '$n("tex.wasm.gz")'
    if js.count(needle) != 1:
        raise ValueError('Check the worker load sequence')
    js = js.replace(needle, 'true')
    (folder / 'worker.js').write_text(js + (ASSETS / 'glyphs.js').read_text() + (HERE / 'bridge.js').read_text())


if __name__ == '__main__':
    prepare(Path(sys.argv[1]))
