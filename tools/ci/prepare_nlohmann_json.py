#!/usr/bin/env python3
"""Prepare the pinned nlohmann/json source used by the Linux Flutter plugin."""

import argparse
import hashlib
import http.client
import lzma
import re
import shutil
import tarfile
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path


VERSION = "3.11.3"
ARCHIVE_URL = f"https://github.com/nlohmann/json/releases/download/v{VERSION}/json.tar.xz"
ARCHIVE_SHA256 = "d6c65aca6b1ed68e7a182f4757257b107ae403032760ed6ef121c9d55e81757d"
MAX_ATTEMPTS = 3
RETRY_DELAYS_SECONDS = (1, 2)
ARCHIVE_NAME = "json.tar.xz"


def sha256_bytes(content):
    return hashlib.sha256(content).hexdigest()


def sha256_file(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as archive:
        for chunk in iter(lambda: archive.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify_plugin_version(cmake_file):
    cmake_text = Path(cmake_file).read_text(encoding="utf-8")
    match = re.search(r'(?m)^\s*set\(NLOHMANN_JSON_VERSION\s+"([^"]+)"\s*\)', cmake_text)
    if not match:
        raise RuntimeError(f"Could not find NLOHMANN_JSON_VERSION in {cmake_file}")
    if match.group(1) != VERSION:
        raise RuntimeError(
            f"Linux plugin requests nlohmann/json {match.group(1)}, "
            f"but the verified CI source is pinned to {VERSION}"
        )


def _download_archive(cache_dir):
    cache_dir.mkdir(parents=True, exist_ok=True)
    archive_path = cache_dir / ARCHIVE_NAME
    if archive_path.exists() and sha256_file(archive_path) == ARCHIVE_SHA256:
        return archive_path
    archive_path.unlink(missing_ok=True)

    errors = []
    for attempt in range(MAX_ATTEMPTS):
        temporary_path = None
        try:
            with urllib.request.urlopen(ARCHIVE_URL, timeout=30) as response:
                content = response.read()
            if sha256_bytes(content) != ARCHIVE_SHA256:
                raise ValueError("downloaded archive SHA-256 did not match the pinned digest")
            with tempfile.NamedTemporaryFile(dir=cache_dir, delete=False) as temporary:
                temporary_path = Path(temporary.name)
                temporary.write(content)
            temporary_path.replace(archive_path)
            return archive_path
        except (http.client.IncompleteRead, OSError, ValueError, urllib.error.URLError) as error:
            errors.append(str(error))
            if temporary_path:
                temporary_path.unlink(missing_ok=True)
            if attempt < MAX_ATTEMPTS - 1:
                time.sleep(RETRY_DELAYS_SECONDS[attempt])

    raise RuntimeError(
        f"Could not prepare nlohmann/json {VERSION} after {MAX_ATTEMPTS} attempts: "
        + "; ".join(errors)
    )


def ensure_source(cache_dir, source_dir):
    cache_dir = Path(cache_dir)
    source_dir = Path(source_dir)
    archive_path = _download_archive(cache_dir)

    source_dir.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="nlohmann-json-", dir=source_dir.parent) as temp_dir:
        temp_root = Path(temp_dir)
        try:
            with tarfile.open(archive_path, mode="r:xz") as archive:
                members = archive.getmembers()
                if any(
                    Path(member.name).is_absolute()
                    or ".." in Path(member.name).parts
                    or member.issym()
                    or member.islnk()
                    for member in members
                ):
                    raise RuntimeError("Pinned archive contains an unsafe path or link")
                archive.extractall(temp_root, filter="data")
            extracted_source = temp_root / "json"
            if not (extracted_source / "CMakeLists.txt").is_file():
                raise RuntimeError("Pinned archive does not contain json/CMakeLists.txt")
            shutil.rmtree(source_dir, ignore_errors=True)
            extracted_source.replace(source_dir)
        except (OSError, lzma.LZMAError, tarfile.TarError) as error:
            raise RuntimeError(f"Could not extract verified nlohmann/json {VERSION}: {error}") from error
    return source_dir


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache-dir", required=True, type=Path)
    parser.add_argument("--source-dir", required=True, type=Path)
    parser.add_argument("--plugin-cmake", required=True, type=Path)
    args = parser.parse_args()

    verify_plugin_version(args.plugin_cmake)
    source_dir = ensure_source(args.cache_dir, args.source_dir)
    print(source_dir.resolve())


if __name__ == "__main__":
    main()
