"""Compare both standalone renderers with Stroom's Chromium TeX worker."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
from xml.etree import ElementTree as ET


HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))


def fixtures(folder):
    from playwright.sync_api import sync_playwright
    from browser_test import EXAMPLES
    assets = HERE.parents[2] / "assets/vendor/science"

    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=shutil.which('chromium') or shutil.which('google-chrome'))
        page = browser.new_page()
        for script in ['engine.js', 'glyphs.js', 'render.js']:
            page.add_script_tag(path=assets / script)
        page.evaluate("""async () => {
          engine();
          await tex.load("memory");
          compile = async (source, texPackages, tikzLibraries) => {
            const options = {texPackages, tikzLibraries};
            window.job = {source, options};
            return tex.texify(source, options);
          };
        }""")
        rows = []
        for name, source in EXAMPLES.items():
            if name == 'smiles':
                continue
            job, svg = page.evaluate("""async ([kind, source]) => {
              const root = await drawTex(kind, source);
              return [window.job, new XMLSerializer().serializeToString(root)];
            }""", [name.split('-')[0], source])
            rows.append(dict(name=name, job=job, svg=svg, source=source))
        browser.close()
    (folder / 'fixtures.json').write_text(json.dumps(rows, indent=2))


def drawing(node):
    return node.tag, node.attrib, [drawing(child) for child in node]


def verify(folder, command):
    rows = json.loads((folder / 'fixtures.json').read_text())
    fixture_count = len(rows)
    # Repeat after loading every optional library to catch state leaking between jobs.
    rows += rows[:1]
    jobs = ''.join(json.dumps(row['job']) + '\n' for row in rows)
    if command[0] == 'xcrun':
        (folder / 'jobs.txt').write_text(jobs)
        jobs = None
    try:
        result = subprocess.run(command, cwd=folder, timeout=600, check=True, input=jobs,
                                text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except subprocess.CalledProcessError as error:
        # Renderer stdout is normally the SVG stream. On failure, forward any
        # GitHub Actions annotations emitted by the native host.
        if error.stdout:
            print(error.stdout, end='', flush=True)
        if error.stderr:
            print(error.stderr, end='', file=sys.stderr, flush=True)
        raise
    native_times = [float(value) for value in re.findall(
        r'SCIENCE_NATIVE_RENDER_MS=([0-9.]+)', result.stderr)]
    if len(native_times) != len(rows):
        raise RuntimeError(
            f'Expected {len(rows)} native timings for verified inputs, got {len(native_times)}')
    for index, (row, line) in enumerate(zip(rows, result.stdout.splitlines(), strict=True)):
        actual = ET.fromstring(json.loads(line))
        assert actual.findall('.//{http://www.w3.org/2000/svg}path'), row['name']
        assert drawing(actual) == drawing(ET.fromstring(row['svg'])), row['name']
        print(command, row['name'], 'matches Chromium')
        if index < len(native_times):
            metric = 'SCIENCE_NATIVE_COMPARE_MS' if index < fixture_count else 'SCIENCE_NATIVE_REPEAT_MS'
            print(f'{metric}={row["name"]}:{native_times[index]:.3f}')
    other_stderr = re.sub(r'SCIENCE_NATIVE_RENDER_MS=[0-9.]+\r?\n?', '', result.stderr)
    if other_stderr:
        print(other_stderr, end='', file=sys.stderr, flush=True)


if __name__ == '__main__':
    folder = Path(sys.argv[1]).resolve()
    if len(sys.argv) == 2:
        fixtures(folder)
    else:
        verify(folder, sys.argv[2:])
