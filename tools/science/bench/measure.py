"""Measure native process startup, outlined-SVG latency, and memory."""
import io
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import threading
import time
from xml.etree import ElementTree as ET
import zipfile

import psutil

from verify import drawing


def watch(pid, stop, samples, stats):
    root = psutil.Process(pid)
    while not stop.is_set():
        try:
            group = [root] + root.children(recursive=True)
            memory = [p.memory_full_info() for p in group]
            stats['pss_supported'] = all(getattr(m, 'pss', None) is not None for m in memory)
            samples.append([
                sum(m.rss for m in memory),
                sum(m.pss for m in memory) if stats['pss_supported'] else None,
            ])
        except (psutil.Error, FileNotFoundError):
            stats["skipped"] += 1
        stop.wait(.05)


def trial(command, rows, webkit):
    samples, timings = [], []
    stats = {"skipped": 0}
    stop = threading.Event()
    start = time.perf_counter()
    process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    monitor = threading.Thread(target=watch, args=(process.pid, stop, samples, stats))
    monitor.start()
    try:
        for row in rows:
            job = row['job']
            if webkit:
                job = dict(language=row['name'].split('-')[0], source=row['source'])
            if timings:
                start = time.perf_counter()
            process.stdin.write((json.dumps(job) + '\n').encode())
            process.stdin.flush()
            line = process.stdout.readline()
            elapsed = round(1000 * (time.perf_counter() - start), 2)
            svg = json.loads(line)
            if not svg or drawing(ET.fromstring(svg)) != drawing(ET.fromstring(row['svg'])):
                raise ValueError((command, row['name'], elapsed, 'failed or mismatched SVG'))
            timings.append(elapsed)
    finally:
        stop.set()
        monitor.join()
        process.stdin.close()
        if process.wait(timeout=10):
            raise RuntimeError(command)
    if not samples:
        raise RuntimeError(f"No readable process-tree samples for {command}")
    peak_rss, peak_pss = [], []
    for rss, pss in samples:
        peak_rss.append(rss)
        if pss is not None:
            peak_pss.append(pss)
    return dict(ms=timings, peak_rss_bytes=max(peak_rss),
                peak_pss_bytes=max(peak_pss) if peak_pss else None,
                samples=len(samples), **stats)


def measure(mode):
    webkit = mode == 'webkit'
    if webkit:
        command = ['lib/stroom_science']
        assets = Path('data/flutter_assets/assets/vendor/science')
        files = [Path(command[0]), *(assets / name for name in ('engine.js', 'glyphs.js', 'render.js', 'render.html'))]
    else:
        executable = Path(mode + ('.exe' if sys.platform == 'win32' else ''))
        if not executable.is_file():
            executable = Path('bundle') / executable.name
        if not executable.is_file():
            executable = Path(mode) / 'renderer'
        module = os.environ.get('MODULE') or ('tex.aot' if mode == 'aot' else 'tex.wasm')
        command = [str(executable.resolve()), module]
        files = list(map(Path, [str(executable), module, 'worker.js', 'files.bin']))
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w', zipfile.ZIP_DEFLATED) as archive:
        for file in files:
            archive.write(file)
    fixtures = json.loads(Path('fixtures.json').read_text())
    rows = fixtures[:1] * 4 + fixtures[1:]
    trials = []
    data = dict(platform=sys.platform, mode=mode, module=module if not webkit else None,
                sequence=[r['name'] for r in rows], files={str(f): f.stat().st_size for f in files},
                zip_bytes=len(buf.getvalue()), trials=trials)
    for index in range(3):
        trials.append(trial(command, rows, webkit))
        print(mode, index, trials[-1], flush=True)
        Path(mode + '.json').write_text(json.dumps(data, indent=2))
    print('median request ms', list(map(statistics.median, zip(*(r['ms'] for r in trials)))))
    print('median peak RSS bytes', statistics.median(r['peak_rss_bytes'] for r in trials))
    print('bytes', sum(data['files'].values()), 'zip', data['zip_bytes'])
    print('peak RSS bytes', [trial['peak_rss_bytes'] for trial in trials])
    print('peak PSS bytes', [trial['peak_pss_bytes'] for trial in trials])


if __name__ == '__main__':
    for mode in sys.argv[1:]:
        measure(mode)
