"""Add a CI-only timer around WebView TeX-to-SVG work."""
from pathlib import Path


render = Path('assets/vendor/science/render.js')
source = render.read_text()
original = 'return await exportImage(await drawTex(language, source), dark);'
instrumented = '''const started = performance.now();
    const svg = await drawTex(language, source);
    const elapsedMs = performance.now() - started;
    return {...await exportImage(svg, dark), elapsedMs};'''
if source.count(original) != 1:
    raise SystemExit('Expected one TeX export site in the bundled WebView worker')
render.write_text(source.replace(original, instrumented))
