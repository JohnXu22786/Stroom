"""Build the QuickJS worker and extract TeX resources from Stroom's vendor assets."""
import base64
import gzip
import json
from pathlib import Path
import re
import sys
import zlib

HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "assets/vendor/science"


def engine(folder):
    source = (ASSETS / "engine.js").read_text(encoding="utf-8")
    start = source.index("const files =")
    end = source.index("/*! For license information", start)
    pack = bytearray()
    index = {}
    wasm = None
    for name, chunks in re.findall(r'"([^"]+)" : \[(.*?)\]\.join', source[start:end], re.S):
        parts = json.loads("[" + chunks.rstrip().rstrip(",") + "]")
        data = gzip.decompress(base64.b64decode("".join(parts), validate=True))
        if name == "tex.wasm.gz":
            wasm = data
            continue
        compressed = zlib.compress(data, 9)
        index[name] = (len(pack), len(compressed), len(data))
        pack.extend(compressed)
    if "core.dump.gz" not in index or not wasm:
        raise ValueError("Check the format of the vendor.py file map")
    # Avoid recompiling TeX when only a JavaScript adapter has changed.
    module = folder / "tex.wasm"
    if not module.exists() or module.read_bytes() != wasm:
        module.write_bytes(wasm)
    (folder / "files.bin").write_bytes(pack)
    source = source[:start] + "const files = " + json.dumps(index) + ";\n" + source[end:]

    # WAMR loads the AOT module itself. Only TeX's in-memory files and sparse
    # snapshot need to be inflated by the host.
    start = source.index("$n=async A=>")
    end = source.index(",AB=async A=>", start)
    source = source[:start] + "$n=async name=>new Uint8Array(inflateFile(...files[name]))" + source[end:]
    needle = '$n("tex.wasm.gz")'
    if source.count(needle) != 1:
        raise ValueError("Check the worker load sequence")
    return source.replace(needle, "true")


def prepare(folder):
    folder.mkdir(parents=True, exist_ok=True)
    # Use the same command and SVG allowlists as the browser renderer. The
    # native bridge parses the validated markup without the browser DOM.
    render = (ASSETS / "render.js").read_text(encoding="utf-8")
    draw = render[render.index("class UnsupportedDiagram"):render.index("const root = new DOMParser()")]
    sanitize = render[render.index("const tags = new Set"):render.index("async function exportImage")]
    scripts = [
        engine(folder),
        (ASSETS / "glyphs.js").read_text(encoding="utf-8"),
        (HERE / "smiles.js").read_text(encoding="utf-8"),
        (ASSETS / "smiles.min.js").read_text(encoding="utf-8"),
        draw + "return markup; }",
        sanitize,
        (HERE / "bridge.js").read_text(encoding="utf-8"),
    ]
    (folder / "worker.js").write_text("\n;\n".join(scripts), encoding="utf-8")


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
