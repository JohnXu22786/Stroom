import io
import http.client
import lzma
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import prepare_nlohmann_json


def make_archive():
    content = b"cmake_minimum_required(VERSION 3.10)\n"
    archive = io.BytesIO()
    with lzma.open(archive, "wb") as compressed:
        with tarfile.open(fileobj=compressed, mode="w") as tar:
            info = tarfile.TarInfo("json/CMakeLists.txt")
            info.size = len(content)
            tar.addfile(info, io.BytesIO(content))
    return archive.getvalue()


class Response:
    def __init__(self, content):
        self.content = content

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def read(self):
        return self.content


class IncompleteResponse(Response):
    def read(self):
        raise http.client.IncompleteRead(b"partial data", len(self.content))


class PartialWrite:
    def __init__(self, path):
        self.name = str(path)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def write(self, _content):
        Path(self.name).write_bytes(b"partial")
        raise OSError("disk write failed")


class PrepareNlohmannJsonTest(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name)
        self.cache_dir = self.root / "cache"
        self.source_dir = self.root / "source"
        self.archive = make_archive()
        self.hash_patch = mock.patch.object(
            prepare_nlohmann_json, "ARCHIVE_SHA256", prepare_nlohmann_json.sha256_bytes(self.archive)
        )
        self.hash_patch.start()
        self.addCleanup(self.hash_patch.stop)

    def tearDown(self):
        self.temp_dir.cleanup()

    def test_cold_cache_downloads_verifies_and_extracts(self):
        with mock.patch.object(
            prepare_nlohmann_json.urllib.request,
            "urlopen",
            return_value=Response(self.archive),
        ) as urlopen:
            source = prepare_nlohmann_json.ensure_source(self.cache_dir, self.source_dir)

        urlopen.assert_called_once()
        self.assertEqual(source, self.source_dir)
        self.assertTrue((source / "CMakeLists.txt").is_file())
        self.assertEqual(
            prepare_nlohmann_json.sha256_file(self.cache_dir / "json.tar.xz"),
            prepare_nlohmann_json.ARCHIVE_SHA256,
        )

    def test_warm_cache_is_verified_and_reused_offline(self):
        self.cache_dir.mkdir()
        (self.cache_dir / "json.tar.xz").write_bytes(self.archive)
        with mock.patch.object(prepare_nlohmann_json.urllib.request, "urlopen") as urlopen:
            source = prepare_nlohmann_json.ensure_source(self.cache_dir, self.source_dir)

        urlopen.assert_not_called()
        self.assertTrue((source / "CMakeLists.txt").is_file())

    def test_corrupt_cache_is_replaced_before_extraction(self):
        self.cache_dir.mkdir()
        cached_archive = self.cache_dir / "json.tar.xz"
        cached_archive.write_bytes(b"corrupt archive")
        with mock.patch.object(
            prepare_nlohmann_json.urllib.request,
            "urlopen",
            return_value=Response(self.archive),
        ) as urlopen:
            source = prepare_nlohmann_json.ensure_source(self.cache_dir, self.source_dir)

        urlopen.assert_called_once()
        self.assertTrue((source / "CMakeLists.txt").is_file())
        self.assertEqual(prepare_nlohmann_json.sha256_file(cached_archive), prepare_nlohmann_json.ARCHIVE_SHA256)

    def test_truncated_response_retries_and_uses_the_complete_archive(self):
        with mock.patch.object(
            prepare_nlohmann_json.urllib.request,
            "urlopen",
            side_effect=(IncompleteResponse(self.archive), Response(self.archive)),
        ) as urlopen, mock.patch.object(prepare_nlohmann_json.time, "sleep"):
            source = prepare_nlohmann_json.ensure_source(self.cache_dir, self.source_dir)

        self.assertEqual(urlopen.call_count, 2)
        self.assertTrue((source / "CMakeLists.txt").is_file())

    def test_temporary_file_is_removed_when_a_cache_write_fails(self):
        with mock.patch.object(
            prepare_nlohmann_json.urllib.request,
            "urlopen",
            return_value=Response(self.archive),
        ), mock.patch.object(
            prepare_nlohmann_json.tempfile,
            "NamedTemporaryFile",
            side_effect=lambda dir, delete: PartialWrite(Path(dir) / "partial-download"),
        ), mock.patch.object(prepare_nlohmann_json.time, "sleep"):
            with self.assertRaisesRegex(RuntimeError, "after 3 attempts"):
                prepare_nlohmann_json.ensure_source(self.cache_dir, self.source_dir)

        self.assertEqual(list(self.cache_dir.iterdir()), [])

    def test_persistent_download_failure_stops_after_bounded_retries(self):
        with (
            mock.patch.object(
                prepare_nlohmann_json.urllib.request,
                "urlopen",
                side_effect=OSError("upstream unavailable"),
            ) as urlopen,
            mock.patch.object(prepare_nlohmann_json.time, "sleep"),
        ):
            with self.assertRaisesRegex(RuntimeError, "after 3 attempts"):
                prepare_nlohmann_json.ensure_source(self.cache_dir, self.source_dir)

        self.assertEqual(urlopen.call_count, 3)
        self.assertFalse((self.cache_dir / "json.tar.xz").exists())
        self.assertFalse(self.source_dir.exists())

    def test_plugin_version_change_requires_a_pinned_archive_update(self):
        plugin_cmake = self.root / "CMakeLists.txt"
        plugin_cmake.write_text('set(NLOHMANN_JSON_VERSION "3.12.0")\n', encoding="utf-8")

        with self.assertRaisesRegex(RuntimeError, "plugin requests nlohmann/json 3.12.0"):
            prepare_nlohmann_json.verify_plugin_version(plugin_cmake)


if __name__ == "__main__":
    unittest.main()
