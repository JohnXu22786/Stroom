"""Exercise installed local files directly. Requires Playwright, Pillow and Chromium."""
from base64 import b64decode
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import threading
import io
import json
import pathlib
import shutil
import sys
import time
from xml.etree import ElementTree as ET

from PIL import Image, ImageChops
from playwright.sync_api import sync_playwright

ASSET = pathlib.Path(__file__).resolve().parents[2] / "assets/vendor/science/render.html"
EXAMPLES = {
    "smiles": "CC(=O)Oc1ccccc1C(=O)O",
    "tikz": r"\begin{tikzpicture}\draw[->] (0,0)--(3,0)--(3,2)--cycle;\node {50\%};\end{tikzpicture} % ignored",
    "tikz-3d": (r"\tdplotsetmaincoords{60}{120}\begin{tikzpicture}[tdplot_main_coords]"
                r"\draw[->] (0,0,0) -- (1,2,3);\end{tikzpicture}"),
    "chemfig": r"\chemfig{H_3C-CH_2-OH}",
    "mhchem": r"\ce{2H2 + O2 -> 2H2O}",
    "latex": r"$$\frac{a+b}{c}=\sqrt{x}$$",
    "pgfplots": r"\begin{axis}[width=5cm]\addplot[domain=-2:2,samples=20]{x^2};\end{axis}",
}


def main(folder):
    folder.mkdir(parents=True, exist_ok=True)
    requests = []
    times = {}
    handler = partial(SimpleHTTPRequestHandler, directory=str(ASSET.parent.parent))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as p:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        local = f"http://127.0.0.1:{server.server_port}/"
        browser = p.chromium.launch(executable_path=shutil.which("chromium") or shutil.which("google-chrome"))
        page = browser.new_page()
        page.on("request", lambda r: requests.append(r.url))
        page.on("pageerror", lambda e: print("page error", e))
        assert page.goto(local + "science/render.html").ok
        # A network or bundle failure must not poison the shared loader.
        page.route("**/smiles.min.js", lambda route: route.abort(), times=1)
        assert page.evaluate("""async () => {
          try { await load("smiles.min.js"); return false; }
          catch (e) { return true; }
        }""")
        assert page.evaluate("""async () => {
          await load("smiles.min.js");
          return !!window.SmilesDrawer;
        }""")
        assert page.evaluate("""() => window.renderScience({
          language: "smiles", source: "C C", dark: false
        })""") == {"unsupported": True}
        for bad in [
            None, {}, {"language": "latex", "source": 1, "dark": False},
            *({"language": kind, "source": source, "dark": False} for kind, source in [
                ("unknown", "a"), ("smiles", "C" * 10000),
            ]),
        ]:
            assert page.evaluate("""async arg => {
              try { await window.renderScience(arg); return false; }
              catch (e) { return true; }
            }""", bad), bad
        for kind, source in [
                ("smiles", "C("),
                ("tikz", r"\input{bad}"), ("latex", r"\special{html:test}"),
                ("pgfplots", r"\addplot[samples=1000000]{x};"),
        ]:
            bad = dict(language=kind, source=source, dark=False)
            assert page.evaluate("arg => window.renderScience(arg)", bad) == {"unsupported": True}, bad
        # A fresh page session preloads the diagram frame without compiling
        # TeX. Disconnect before the first diagram request.
        page = browser.new_page()
        page.on("request", lambda r: requests.append(r.url))
        page.set_content(f'<iframe id="stroom-science" name="stroom-science" src="{local}science/render.html"></iframe>')
        frame = page.frames[1]
        frame.wait_for_function("typeof window.renderScience === 'function'")
        frame.evaluate("() => window.scienceReady")
        page.context.set_offline(True)
        assert frame.evaluate("() => !worker && !window.SmilesDrawer && !window.engine")
        assert frame.evaluate("""async () => {
          await window.renderScience({warm: "smiles"});
          return !worker && !!window.SmilesDrawer && !window.engine;
        }""")
        assert frame.evaluate("""async () => {
          await window.renderScience({warm: "tex"});
          const prepared = worker;
          const image = await window.renderScience({language: "latex", source: "x", dark: false});
          const reused = !!image.svg && !!prepared && worker === prepared;
          window.resetScience();
          return reused && !worker;
        }""")
        assert frame.evaluate("""async source => {
          const rendering = window.renderScience({language: "tikz", source, dark: false});
          window.resetScience();
          return rendering.then(() => false, () => true);
        }""", EXAMPLES["tikz"])
        # Exercise cold startup under a slow, local bundle load. Time spent
        # initializing trusted assets must not consume the TeX input budget.
        assert frame.evaluate("""async source => {
          const original = engine.toString();
          engine.toString = () => `function engine() {
            (${original})();
            const load = self.tex.load;
            self.tex.load = async (...args) => {
              const delay = new Promise(resolve => setTimeout(resolve, 8100));
              await load(...args);
              await delay;
            };
          }`;
          try {
            const result = await window.renderScience({language: "tikz", source, dark: false});
            return !!result.svg;
          } finally { window.resetScience(); delete engine.toString; }
        }""", EXAMPLES["tikz"])
        for dark in [False, True]:
            for kind, source in EXAMPLES.items():
                name = kind + ("-dark" if dark else "")
                start = time.monotonic()
                data = frame.evaluate("input => window.renderScience(input)",
                                     dict(language=kind.split("-")[0], source=source, dark=dark))
                times[name] = round((time.monotonic() - start) * 1000)
                svg = data["svg"]
                (folder / f"{name}.svg").write_text(svg)
                root = ET.fromstring(svg)
                assert root.tag == "{http://www.w3.org/2000/svg}svg"
                assert "viewBox" in root.attrib
                for node in root.iter():
                    assert node.tag.rsplit("}", 1)[-1] not in ("script", "foreignObject", "style", "a")
                    assert not any(k.startswith("on") for k in node.attrib)
                raw = b64decode(data["png"], validate=True)
                (folder / f"{name}.png").write_bytes(raw)
                image = Image.open(io.BytesIO(raw)).convert("RGBA")
                assert image.width * image.height <= 4194304
                blank = Image.new("RGBA", image.size, image.getpixel((0, 0)))
                assert ImageChops.difference(image, blank).convert("RGB").getbbox() or \
                    ImageChops.difference(image, blank).getchannel("A").getbbox()
                print(name, times[name], "ms", image.size, flush=True)
        assert frame.evaluate("""async () => {
          try {
            await window.renderScience({language: "tikz", source: String.raw`\\draw (0,0) -- ;`, dark: false});
            return false;
          } catch (e) { return true; }
        }""")
        assert all(url.startswith((local, "blob:", "data:")) for url in requests), requests
        (folder / "measurements.json").write_text(json.dumps(dict(
            chromium=browser.version, milliseconds=times, requests=requests), indent=2))
        browser.close()
        server.shutdown()


if __name__ == "__main__":
    main(pathlib.Path(sys.argv[1]))
