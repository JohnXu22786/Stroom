from contextlib import contextmanager
import tempfile
from pathlib import Path


@contextmanager
def temporary_recording_directory(output_dir):
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="run-", dir=output_dir) as directory:
        yield Path(directory)
