import os
import subprocess
import tempfile
import unittest
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
GRADLEW = REPOSITORY_ROOT / "android" / "gradlew"


class AndroidGradleWrapperTest(unittest.TestCase):
    def test_system_gradle_is_skipped_in_favor_of_the_wrapper(self):
        with tempfile.TemporaryDirectory() as directory:
            temp_root = Path(directory)
            bin_dir = temp_root / "bin"
            java_dir = temp_root / "java" / "bin"
            bin_dir.mkdir()
            java_dir.mkdir(parents=True)

            java_args_file = temp_root / "java-args"
            gradle_called_file = temp_root / "gradle-called"
            fake_java = java_dir / "java"
            fake_java.write_text(
                '#!/bin/sh\nprintf \'%s\\n\' "$@" > "$JAVA_ARGS_FILE"\n',
                encoding="utf-8",
            )
            fake_java.chmod(0o755)
            fake_gradle = bin_dir / "gradle"
            fake_gradle.write_text(
                '#!/bin/sh\nprintf called > "$GRADLE_CALLED_FILE"\n',
                encoding="utf-8",
            )
            fake_gradle.chmod(0o755)

            environment = os.environ.copy()
            environment.update(
                {
                    "JAVA_HOME": str(java_dir.parent),
                    "JAVA_ARGS_FILE": str(java_args_file),
                    "GRADLE_CALLED_FILE": str(gradle_called_file),
                    "PATH": f"{bin_dir}{os.pathsep}{environment['PATH']}",
                }
            )
            result = subprocess.run(
                ["bash", str(GRADLEW), "--version"],
                cwd=REPOSITORY_ROOT,
                env=environment,
                check=False,
                capture_output=True,
                text=True,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(gradle_called_file.exists())
            java_args = java_args_file.read_text(encoding="utf-8").splitlines()
            self.assertIn(
                str(REPOSITORY_ROOT / "android" / "gradle" / "wrapper" / "gradle-wrapper.jar"),
                java_args,
            )
            self.assertIn("org.gradle.wrapper.GradleWrapperMain", java_args)
            self.assertEqual(java_args[-1], "--version")


if __name__ == "__main__":
    unittest.main()
