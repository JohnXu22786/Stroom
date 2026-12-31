import tempfile
import unittest
from pathlib import Path

from filter_flutter_web_payload import (
    CANVASKIT_COMPRESSED_BUDGET_BYTES,
    zip_payload_size,
    filter_payload,
    is_supported_build,
)


class FilterFlutterWebPayloadTest(unittest.TestCase):
    def test_filters_only_unneeded_files_for_exclusively_dart2js_canvaskit(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            removable = [
                "canvaskit/skwasm.js",
                "canvaskit/skwasm.wasm",
                "canvaskit/skwasm_heavy.js",
                "canvaskit/skwasm_heavy.wasm",
                "canvaskit/wimp.js",
                "canvaskit/wimp.wasm",
                "canvaskit/canvaskit.js.symbols",
                "canvaskit/chromium/canvaskit.js.symbols",
                "canvaskit/webparagraph/canvaskit.js.symbols",
                "canvaskit/skwasm.js.symbols",
                "canvaskit/skwasm_heavy.js.symbols",
                "canvaskit/wimp.js.symbols",
            ]
            preserved = [
                "canvaskit/canvaskit.js",
                "canvaskit/canvaskit.wasm",
                "canvaskit/chromium/canvaskit.js",
                "canvaskit/chromium/canvaskit.wasm",
                "canvaskit/webparagraph/canvaskit.js",
                "canvaskit/webparagraph/canvaskit.wasm",
                "assets/packages/pro_image_editor/lib/web/web_worker.dart.js",
                "assets/packages/pro_image_editor/lib/web/web_worker.dart.js.map",
                "data_integrity_json_worker.js",
                "assets/web/data_integrity_json_worker.js",
                "user/skwasm.js",
                "assets/AssetManifest.bin",
            ]
            for name in removable + preserved:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b"payload")
            (root / "flutter_bootstrap.js").write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"},{}]};', encoding="utf-8"
            )
            (root / "flutter_service_worker.js").write_text("", encoding="utf-8")

            before_size = zip_payload_size(root)
            removed = filter_payload(root)
            after_size = zip_payload_size(root)

            self.assertGreater(before_size, after_size)
            self.assertEqual(set(removed), set(removable))
            self.assertTrue(all(not (root / name).exists() for name in removable))
            self.assertTrue(all((root / name).is_file() for name in preserved))
            self.assertLessEqual(
                zip_payload_size(root, prefix="canvaskit/"),
                CANVASKIT_COMPRESSED_BUDGET_BYTES,
            )

    def test_preserves_leaf_symlink_at_an_unused_engine_path(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            outside = root.parent / f"{root.name}-engine-target.js"
            outside.write_bytes(b"keep target")
            (root / "flutter_bootstrap.js").write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"}]};', encoding="utf-8"
            )
            (root / "flutter_service_worker.js").write_text("", encoding="utf-8")
            link = root / "canvaskit/skwasm.js"
            link.parent.mkdir(parents=True)
            link.symlink_to(outside)

            self.assertEqual(filter_payload(root), [])
            self.assertTrue(link.is_symlink())
            self.assertEqual(outside.read_bytes(), b"keep target")

    def test_preserves_payload_when_service_worker_cannot_be_read(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            (root / "flutter_bootstrap.js").write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"}]};', encoding="utf-8"
            )
            service_worker = root / "flutter_service_worker.js"
            service_worker.write_bytes(b"\xffinvalid utf-8")
            engine_file = root / "canvaskit/skwasm.js"
            engine_file.parent.mkdir(parents=True)
            engine_file.write_bytes(b"preserve")

            self.assertEqual(filter_payload(root), [])
            self.assertTrue(engine_file.exists())

    def test_preserves_symlinked_canvas_kit_directory_and_its_target_files(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            outside = root / "outside"
            outside.mkdir()
            target = outside / "skwasm.js"
            target.write_bytes(b"preserve")
            web_root = root / "web"
            web_root.mkdir()
            try:
                (web_root / "canvaskit").symlink_to(outside, target_is_directory=True)
            except OSError as error:
                self.skipTest(f"directory symlinks are unavailable: {error}")
            (web_root / "flutter_bootstrap.js").write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"}]};', encoding="utf-8"
            )

            self.assertEqual(filter_payload(web_root), [])
            self.assertTrue(target.exists())

    def test_preserves_payload_when_build_metadata_is_symlinked(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory) / "web"
            outside = Path(temporary_directory) / "outside"
            root.mkdir()
            outside.mkdir()
            bootstrap_target = outside / "flutter_bootstrap.js"
            bootstrap_target.write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"}]};', encoding="utf-8"
            )
            (root / "flutter_bootstrap.js").symlink_to(bootstrap_target)
            engine_file = root / "canvaskit/skwasm.js"
            engine_file.parent.mkdir(parents=True)
            engine_file.write_bytes(b"preserve")
            self.assertEqual(filter_payload(root), [])
            self.assertTrue(engine_file.exists())

            (root / "flutter_bootstrap.js").unlink()
            (root / "flutter_bootstrap.js").write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"}]};', encoding="utf-8"
            )
            (root / "flutter_service_worker.js").symlink_to(outside / "service-worker.js")
            self.assertEqual(filter_payload(root), [])
            self.assertTrue(engine_file.exists())

    def test_keeps_precached_engine_files_and_files_under_symlinked_nested_dirs(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            (root / "canvaskit").mkdir()
            precached = root / "canvaskit/skwasm.js"
            precached.write_bytes(b"keep because precached")
            (root / "flutter_bootstrap.js").write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"}]};', encoding="utf-8"
            )
            (root / "flutter_service_worker.js").write_text(
                'const RESOURCES = {"canvaskit/skwasm.js": "hash"};', encoding="utf-8"
            )
            outside = root / "outside"
            outside.mkdir()
            nested = outside / "canvaskit.js.symbols"
            nested.write_bytes(b"keep because parent is symlinked")
            (root / "canvaskit/chromium").symlink_to(outside, target_is_directory=True)

            self.assertEqual(filter_payload(root), [])
            self.assertTrue(precached.exists())
            self.assertTrue(nested.exists())

    def test_rejects_mixed_unknown_malformed_and_wasm_builds(self):
        cases = [
            '{"builds":[{"compileTarget":"dart2js","renderer":"canvaskit"},'
            '{"compileTarget":"dart2wasm","renderer":"canvaskit"}]}',
            '{"builds":[{"compileTarget":"dart2js","renderer":"html"}]}',
            '{"builds":[{}]}',
            '{"builds":[]}',
            '{"builds":"dart2js canvaskit"}',
            '{"builds":[{"compileTarget":"dart2js"}]}',
            '{not-json}',
        ]
        for config in cases:
            with self.subTest(config=config):
                self.assertFalse(is_supported_build(config))

    def test_does_not_remove_anything_when_bootstrap_is_missing_or_invalid(self):
        for bootstrap in (None, "not a Flutter config"):
            with self.subTest(bootstrap=bootstrap), tempfile.TemporaryDirectory() as temporary_directory:
                root = Path(temporary_directory)
                target = root / "canvaskit/skwasm.js"
                target.parent.mkdir(parents=True)
                target.write_bytes(b"preserve")
                if bootstrap is not None:
                    (root / "flutter_bootstrap.js").write_text(bootstrap, encoding="utf-8")
                before_size = zip_payload_size(root)
                self.assertEqual(filter_payload(root), [])
                self.assertEqual(zip_payload_size(root), before_size)
                self.assertTrue(target.exists())

    def test_does_not_remove_files_when_build_config_is_malformed(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            target = root / "canvaskit/skwasm.js"
            target.parent.mkdir(parents=True)
            target.write_bytes(b"preserve")
            (root / "flutter_bootstrap.js").write_text(
                '_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js",'
                '"renderer":"canvaskit"}]', encoding="utf-8"
            )
            self.assertEqual(filter_payload(root), [])
            self.assertTrue(target.exists())


if __name__ == "__main__":
    unittest.main()
