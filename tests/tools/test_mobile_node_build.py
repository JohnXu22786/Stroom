from __future__ import annotations

import base64
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2] / "tools" / "mobile-runtime"
sys.path.insert(0, str(TOOLS))

import node_mobile_build_config
import stage_node_mobile
import verify_release_artifacts


class NodeMobileBuildSwitchTest(unittest.TestCase):
    def test_release_defaults_on_debug_defaults_off_and_old_environment_still_works(self) -> None:
        self.assertTrue(node_mobile_build_config.resolve_enabled("Release"))
        self.assertFalse(node_mobile_build_config.resolve_enabled("Debug"))
        self.assertTrue(
            node_mobile_build_config.resolve_enabled("Debug", environment="1")
        )

    def test_runtime_pin_and_installer_lockfile_stay_in_sync(self) -> None:
        workflow = (stage_node_mobile.ROOT / ".github/workflows/mobile-node-runtime-host.yml").read_text()
        docs = (stage_node_mobile.ROOT / "docs/mobile-node-runtime-host.md").read_text()
        package = json.loads((TOOLS / "package.json").read_text())
        lock = json.loads((TOOLS / "package-lock.json").read_text())

        self.assertRegex(
            workflow,
            rf"mobile-node-runtime-\$\{{\{{\s*runner\.os\s*\}}\}}-{re.escape(stage_node_mobile.VERSION)}",
        )
        self.assertIn(f"v{stage_node_mobile.VERSION}", docs)
        self.assertIn(stage_node_mobile.SOURCE_COMMIT, docs)
        self.assertEqual(lock["packages"][""]["dependencies"], package["dependencies"])
        self.assertEqual(lock["packages"][""]["devDependencies"], package["devDependencies"])
        for url, checksum in stage_node_mobile.ARTIFACTS.values():
            self.assertIn(f"v{stage_node_mobile.VERSION}/", url)
            self.assertRegex(checksum, r"^[0-9a-f]{64}$")

    def test_explicit_dart_define_overrides_environment_and_gradle_property(self) -> None:
        false_define = base64.b64encode(b"STROOM_NODE_MOBILE=false").decode()
        true_define = base64.b64encode(b"STROOM_NODE_MOBILE=true").decode()
        self.assertFalse(
            node_mobile_build_config.resolve_enabled(
                "Release", false_define, environment="1", gradle_property="true"
            )
        )
        self.assertTrue(
            node_mobile_build_config.resolve_enabled(
                "Debug", true_define, environment="0", gradle_property="false"
            )
        )


class VerifiedRuntimeCacheTest(unittest.TestCase):
    def test_streaming_sha256_matches_large_file_content(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "large.bin"
            contents = b"node mobile runtime" * 120_000
            path.write_bytes(contents)
            self.assertEqual(
                stage_node_mobile.sha256_file(path), hashlib.sha256(contents).hexdigest()
            )

    def test_matching_npm_bundle_cache_skips_reinstall_and_rebundle(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            tools = root / "tools/mobile-runtime"
            tools.mkdir(parents=True)
            assets = root / "assets/mobile-node"
            assets.mkdir(parents=True)
            (tools / "package-lock.json").write_text(
                '{"packages":{"":{"dependencies":{}},"node_modules/esbuild-wasm":{"version":"0.28.2"}}}'
            )
            (tools / "bundle.cjs").write_text("bundle source")
            (assets / "packages.cjs").write_text("package source")
            bundle = assets / "packages.bundle.cjs"
            bundle.write_bytes(b"verified bundle")
            cache = root / ".dart_tool/mobile-node-cache"
            cache.mkdir(parents=True)
            inputs = hashlib.sha256()
            for relative in ("package-lock.json", "bundle.cjs", "../../assets/mobile-node/packages.cjs"):
                inputs.update(relative.encode())
                inputs.update((tools / relative).read_bytes())
            state = {
                "inputs": inputs.hexdigest(),
                "bundle": hashlib.sha256(bundle.read_bytes()).hexdigest(),
            }
            (cache / "npm-bundle.json").write_text(json.dumps(state))

            with patch.object(stage_node_mobile, "ROOT", root), patch.object(
                stage_node_mobile.subprocess, "run"
            ) as run:
                stage_node_mobile.ensure_package_bundle(tools, cache)
                run.assert_not_called()

    def test_cache_reuses_only_matching_checksum_and_replaces_corrupt_content(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            cache = Path(temp) / "runtime.zip"
            valid = b"pinned-runtime"
            expected = hashlib.sha256(valid).hexdigest()
            cache.write_bytes(valid)
            with patch.object(stage_node_mobile, "download") as download:
                self.assertEqual(
                    stage_node_mobile.cached_archive("https://example/runtime.zip", expected, cache),
                    cache,
                )
                download.assert_not_called()

                cache.write_bytes(b"stale-runtime")

                def write_download(url: str, target: Path) -> None:
                    target.write_bytes(valid)

                download.side_effect = write_download
                self.assertEqual(
                    stage_node_mobile.cached_archive("https://example/runtime.zip", expected, cache),
                    cache,
                )
                self.assertEqual(cache.read_bytes(), valid)
                self.assertEqual(download.call_count, 1)

    def test_android_artifact_verifier_checks_on_to_off_package_contents(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            enabled, disabled = root / "enabled.apk", root / "disabled.apk"
            elf = bytearray(64)
            elf[:4] = b"\x7fELF"
            elf[4:6] = b"\x02\x01"
            struct.pack_into("<H", elf, 18, 183)
            package_assets = {
                "assets/flutter_assets/assets/mobile-node/packages.bundle.cjs": b"bundle",
                "assets/node-mobile-licenses/LICENSE": b"license",
                "assets/node-mobile-licenses/LICENSE-nodejs-mobile": b"host license",
            }
            with zipfile.ZipFile(enabled, "w", zipfile.ZIP_DEFLATED) as archive:
                for name in verify_release_artifacts.ANDROID_LIBRARIES:
                    archive.writestr(name, elf)
                for name, contents in package_assets.items():
                    archive.writestr(name, contents)
            with zipfile.ZipFile(disabled, "w", zipfile.ZIP_DEFLATED):
                pass

            with patch("sys.argv", ["verify", "android", str(enabled), str(disabled)]):
                self.assertEqual(verify_release_artifacts.main(), 0)
            with zipfile.ZipFile(disabled, "w", zipfile.ZIP_DEFLATED) as archive:
                archive.writestr(
                    "assets/flutter_assets/assets/mobile-node/packages.bundle.cjs",
                    b"stale bundle",
                )
            with patch("sys.argv", ["verify", "android", str(enabled), str(disabled)]):
                with self.assertRaises(SystemExit):
                    verify_release_artifacts.main()

    def test_ios_artifact_verifier_requires_bundle_and_licenses_and_checks_off(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            enabled, disabled = root / "Runner-enabled.app", root / "Runner-disabled.app"
            framework = enabled / "Frameworks/NodeMobile.framework"
            framework.mkdir(parents=True)
            (framework / "NodeMobile").write_bytes(b"arm64 node")
            assets = enabled / "Frameworks/App.framework/flutter_assets/assets/mobile-node"
            assets.mkdir(parents=True)
            (assets / "packages.bundle.cjs").write_bytes(b"bundle")
            (enabled / "NodeMobile-LICENSE.txt").write_text("license")
            (enabled / "NodeMobile-Host-LICENSE.txt").write_text("host license")
            disabled.mkdir()

            with patch("sys.argv", ["verify", "ios", str(enabled), str(disabled)]):
                self.assertEqual(verify_release_artifacts.main(), 0)
            disabled_assets = disabled / "Frameworks/App.framework/flutter_assets/assets/mobile-node"
            disabled_assets.mkdir(parents=True)
            (disabled_assets / "packages.bundle.cjs").write_bytes(b"stale bundle")
            with patch("sys.argv", ["verify", "ios", str(enabled), str(disabled)]):
                with self.assertRaises(SystemExit):
                    verify_release_artifacts.main()

    def test_empty_ios_runtime_has_zero_size(self) -> None:
        self.assertEqual(verify_release_artifacts.zip_equivalent_size([]), (0, 0))

    def test_ios_workflow_passes_binary_before_lipo_architecture_option(self) -> None:
        workflow = (stage_node_mobile.ROOT / ".github/workflows/mobile-node-runtime-host.yml").read_text()
        self.assertIn('lipo "$binary" -verify_arch arm64', workflow)
        self.assertNotIn('lipo -verify_arch arm64 "$binary"', workflow)

    def test_xcode_staging_uses_forwarded_node_path_and_allows_clean_opt_out(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            repository = Path(temp) / "repository"
            helper = repository / "tools/mobile-runtime/stage_node_mobile_from_xcode.sh"
            helper.parent.mkdir(parents=True)
            helper.write_text((TOOLS / "stage_node_mobile_from_xcode.sh").read_text())
            tool_bin = Path(temp) / "tool bin"
            tool_bin.mkdir()
            python = tool_bin / "python3"
            python.write_text(
                "#!/bin/sh\n"
                "case \"$1\" in\n"
                "  *node_mobile_build_config.py) printf '%s\\n' \"$XCODE_ENABLED\" ;;\n"
                "  *stage_node_mobile.py) echo 'staging called' ;;\n"
                "  *) exit 2 ;;\n"
                "esac\n"
            )
            python.chmod(0o755)
            for name in ("node", "npm"):
                executable = tool_bin / name
                executable.write_text("#!/bin/sh\nexit 0\n")
                executable.chmod(0o755)
            environment = {
                **os.environ,
                "PATH": "/usr/bin:/bin",
                "FLUTTER_XCODE_PATH": str(tool_bin),
                "HOME": temp,
                "XCODE_ENABLED": "true",
            }
            enabled = subprocess.run(
                ["/bin/sh", str(helper), "Release", "", "", "ios-device"],
                env=environment,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(enabled.returncode, 0, enabled.stderr)
            self.assertIn("staging called", enabled.stdout)

            generated_bundle = repository / "assets/mobile-node/packages.bundle.cjs"
            generated_bundle.parent.mkdir(parents=True)
            generated_bundle.write_bytes(b"stale bundle")
            disabled_environment = {**environment, "XCODE_ENABLED": "false"}
            disabled = subprocess.run(
                ["/bin/sh", str(helper), "Release", "", "", "ios-device"],
                env=disabled_environment,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(disabled.returncode, 0, disabled.stderr)
            self.assertIn("disabled", disabled.stdout)
            self.assertFalse(generated_bundle.exists())


if __name__ == "__main__":
    unittest.main()
