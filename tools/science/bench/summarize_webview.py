"""Persist WebView test measurements and expose them as a CI annotation."""
import json
from pathlib import Path
import re
import sys

log = Path(sys.argv[1])
output = Path(sys.argv[2])
status_file = Path(sys.argv[3])
output.mkdir(parents=True, exist_ok=True)
report_path = output / 'system-webview-results.json'
report = None
if log.is_file():
    for line in log.read_text(errors='replace').splitlines():
        marker = '::notice title=System WebView benchmark::'
        if marker in line:
            payload = line.split(marker, 1)[1]
            match = re.search(r'\{.*\}', payload)
            if match:
                report = json.loads(match.group(0))
                break
if report is not None:
    report_path.write_text(json.dumps(report, indent=2))
elif report_path.is_file():
    report = json.loads(report_path.read_text())
if report is not None:
    samples = report.get('samples', [])
    names = [sample.get('fixture') for sample in samples]
    expected = ['tikz', 'tikz-3d', 'chemfig', 'mhchem', 'latex', 'pgfplots']
    if names != expected:
        raise SystemExit(f'Expected the six ordered TeX fixture timings, got {names}')
    if any(not isinstance(sample.get('elapsed_ms'), (int, float)) or
           sample.get('measurement') != 'drawTex_to_svg' for sample in samples):
        raise SystemExit('WebView timing samples are missing the instrumented SVG duration')
    if any(not isinstance(report.get(key), int) or report[key] <= 0 for key in
           ('current_rss_before_bytes', 'current_rss_after_bytes', 'max_rss_bytes')):
        raise SystemExit('WebView host RSS values are missing or invalid')
    compact = json.dumps(report, separators=(',', ':'))
    print(f'::notice title=System WebView benchmark::{compact}')
elif status_file.is_file() and status_file.read_text().strip() == 'passed':
    raise SystemExit('WebView test passed without reporting its six fixture timings and RSS')
