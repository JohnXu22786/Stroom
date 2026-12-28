"""Turn native renderer metrics into GitHub check-run annotations."""
import re
import statistics
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(errors='replace')
latencies = [(fixture, float(value)) for fixture, value in re.findall(
    r'SCIENCE_NATIVE_COMPARE_MS=([^:\s]+):([0-9.]+)', text)]
repeats = [(fixture, float(value)) for fixture, value in re.findall(
    r'SCIENCE_NATIVE_REPEAT_MS=([^:\s]+):([0-9.]+)', text)]
memories = [int(value) for value in re.findall(r'SCIENCE_NATIVE_MAX_RSS_BYTES=(\d+)', text)]
if latencies:
    median_ms = statistics.median(value for _, value in latencies)
    print(f'::notice title=Native renderer SVG timing::fixtures={len(latencies)} median_ms={median_ms:.3f} samples_ms={latencies}')
if repeats:
    print(f'::notice title=Native renderer state repeat::samples_ms={repeats}')
if memories:
    print(f'::notice title=Native renderer memory::peak_rss_bytes={max(memories)}')
if len(latencies) != 6:
    raise SystemExit(f'Expected six comparable native fixture timings, got {len(latencies)}')
if len(repeats) != 1:
    raise SystemExit(f'Expected one separate repeat timing, got {len(repeats)}')
if not memories:
    raise SystemExit('Native renderer did not report peak RSS')
