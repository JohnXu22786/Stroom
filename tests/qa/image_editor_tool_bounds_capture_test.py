import sys
import tempfile
import unittest
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tool" / "qa"))

from image_editor_tool_bounds_capture_helpers import (  # noqa: E402
    temporary_recording_directory,
)


class ImageEditorToolBoundsCaptureTest(unittest.TestCase):
    def test_recording_cleanup_preserves_existing_output_files(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "video"
            output.mkdir()
            sentinel = output / "unrelated.webm"
            sentinel.write_bytes(b"keep this existing recording")

            with temporary_recording_directory(output) as recording_dir:
                self.assertEqual(recording_dir.parent, output)
                (recording_dir / "current-run.webm").write_bytes(b"temporary")

            self.assertTrue(sentinel.exists())
            self.assertEqual(sentinel.read_bytes(), b"keep this existing recording")
            self.assertEqual(list(output.iterdir()), [sentinel])


if __name__ == "__main__":
    unittest.main()
