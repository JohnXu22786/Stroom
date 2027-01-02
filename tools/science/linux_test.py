"""Exercise an installed stroom_science directly, without Flutter or a display."""
from base64 import b64decode
import io
import json
import os
from pathlib import Path
import subprocess
import sys
from xml.etree import ElementTree as ET

from PIL import Image


def render(worker, **request):
    worker.stdin.write(json.dumps(request).encode() + b"\n")
    worker.stdin.flush()
    return json.loads(worker.stdout.readline())


def image(worker, language, source, dark=False):
    response = render(worker, language=language, source=source, dark=dark)
    root = ET.fromstring(response["svg"])
    assert root.tag == "{http://www.w3.org/2000/svg}svg" and "viewBox" in root.attrib
    png = b64decode(response["png"], validate=True)
    with Image.open(io.BytesIO(png)) as bitmap:
        assert bitmap.format == "PNG" and max(bitmap.size) <= 1600
        assert bitmap.size == (int(root.attrib["width"]), int(root.attrib["height"]))
        assert bitmap.convert("RGBA").getchannel("A").getextrema()[0] == 0
        assert bitmap.getbbox(), language
    return png


def main(binary):
    env = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_DISPLAY")}
    with subprocess.Popen([binary], cwd="/", env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        try:
            for kind in ["smiles", "tex"]:
                assert render(worker, warm=kind) is True
            for language, source in [
                ("tikz", r"\input{/etc/passwd}"),
                ("pgfplots", r"\addplot[samples=9999]{x};"),
                ("smiles", 'C"); throw Error(); //'),
            ]:
                assert render(worker, language=language, source=source, dark=False) == {"unsupported": True}
            line = r"\draw (-2,-1)--(1,3);"
            first = image(worker, "tikz", line)
            for language, source in [
                ("smiles", "CC(=O)Oc1ccccc1C(=O)O"),
                ("chemfig", r"\chemfig{H_3C-CH_2-OH}"),
                ("mhchem", r"\ce{2H2 + O2 -> 2H2O}"),
                ("latex", r"$$\frac{a+b}{c}=\sqrt{x}$$"),
                ("pgfplots", r"\begin{axis}[width=5cm]\addplot[domain=-2:2,samples=20]{x^2};\end{axis}"),
            ]:
                image(worker, language, source, dark=True)
            assert image(worker, "tikz", line, dark=True) != first
            assert image(worker, "tikz", line) == first
            worker.stdin.close()
            assert worker.wait(timeout=5) == 0
        finally:
            if worker.poll() is None:
                worker.kill()

    # A partial line must never be executed as a standalone job.
    invalid = subprocess.run([binary], input=b'{"warm":"tex"}' + b' ' * 65536 + b'\n',
                             env=env, capture_output=True, timeout=20)
    assert invalid.returncode != 0 and invalid.stdout == b""


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
