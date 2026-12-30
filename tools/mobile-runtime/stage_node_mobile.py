#!/usr/bin/env python3
"""Download and stage the pinned Node Mobile 26.15.1 runtime."""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VERSION = "26.15.1"
SOURCE_COMMIT = "941629326e97614302fbb7094fc4881da338ca26"
ARTIFACTS = {
    "android": (
        "https://github.com/RockinChaos/nodejs-mobile/releases/download/v26.15.1/"
        "nodejs-mobile-v26.15.1-android.zip",
        "e1b3bdfce9171c69efad3fd6785cecd6c4161ed709a7684a41c50a1d123f2b7c",
    ),
    "ios-simulator": (
        "https://github.com/RockinChaos/nodejs-mobile/releases/download/v26.15.1/"
        "nodejs-mobile-v26.15.1-ios.zip",
        "7f455d3ad057fe6d02daf9241590b21568e1910138e5805b73f05f7dfd431a61",
    ),
    "ios-device": (
        "https://github.com/RockinChaos/nodejs-mobile/releases/download/v26.15.1/"
        "nodejs-mobile-v26.15.1-ios.zip",
        "7f455d3ad057fe6d02daf9241590b21568e1910138e5805b73f05f7dfd431a61",
    ),
}


def download(url: str, path: Path) -> None:
    request = urllib.request.Request(url, headers={"User-Agent": "Stroom-mobile-runtime-stage"})
    last_error = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=120) as response, path.open("wb") as output:
                shutil.copyfileobj(response, output)
            return
        except (OSError, urllib.error.URLError) as error:
            last_error = error
            if attempt < 3:
                time.sleep(2**attempt)
    raise OSError(f"download failed after four attempts: {last_error}")


def verify_archive(path: Path, expected_hash: str, platform: str) -> dict:
    with path.open("rb") as archive_file:
        digest = hashlib.file_digest(archive_file, "sha256").hexdigest()
    if digest != expected_hash:
        raise ValueError(f"SHA-256 mismatch: expected {expected_hash}, got {digest}")
    with zipfile.ZipFile(path) as archive:
        info = json.loads(archive.read("build-info.json"))
        source = info.get("source", {})
        if source.get("version") != VERSION or source.get("tag") != f"v{VERSION}":
            raise ValueError("Runtime archive has an unexpected Node version or tag")
        if source.get("commit") != SOURCE_COMMIT:
            raise ValueError("Runtime archive has an unexpected Node source commit")
        targets = {item.get("target") for item in info.get("slices", [])}
        required = (
            {"arm64-v8a", "armeabi-v7a", "x86_64"}
            if platform == "android"
            else {"arm64", "arm64-simulator", "x64-simulator"}
        )
        if targets != required:
            raise ValueError(f"Unexpected runtime slices: {sorted(targets)}")
        return info


def cached_archive(url: str, expected_hash: str, cache_path: Path) -> Path:
    """Return a checksum-verified cached archive, downloading it if needed."""
    if cache_path.is_file():
        with cache_path.open("rb") as archive_file:
            if hashlib.file_digest(archive_file, "sha256").hexdigest() == expected_hash:
                print(f"Using checksum-verified Node Mobile cache: {cache_path.name}")
                return cache_path
        cache_path.unlink()

    cache_path.parent.mkdir(parents=True, exist_ok=True)
    download_path = cache_path.with_name(cache_path.name + ".download")
    try:
        download(url, download_path)
        with download_path.open("rb") as archive_file:
            digest = hashlib.file_digest(archive_file, "sha256").hexdigest()
        if digest != expected_hash:
            raise ValueError(
                f"SHA-256 mismatch: expected {expected_hash}, got {digest}"
            )
        download_path.replace(cache_path)
    finally:
        download_path.unlink(missing_ok=True)
    return cache_path


def ensure_package_bundle(tools: Path, cache_dir: Path) -> None:
    bundle = ROOT / "assets/mobile-node/packages.bundle.cjs"
    input_digest = hashlib.sha256()
    for relative in ("package-lock.json", "bundle.cjs", "../../assets/mobile-node/packages.cjs"):
        source = tools / relative
        input_digest.update(relative.encode())
        input_digest.update(source.read_bytes())
    inputs = input_digest.hexdigest()
    state_path = cache_dir / "npm-bundle.json"
    if bundle.is_file() and state_path.is_file():
        try:
            state = json.loads(state_path.read_text(encoding="utf-8"))
            with bundle.open("rb") as bundle_file:
                bundle_digest = hashlib.file_digest(bundle_file, "sha256").hexdigest()
            if state == {"inputs": inputs, "bundle": bundle_digest}:
                print("Using verified generated npm installer bundle")
                return
        except (OSError, ValueError, json.JSONDecodeError):
            pass

    lock = json.loads((tools / "package-lock.json").read_text(encoding="utf-8"))
    installed_lock_path = tools / "node_modules/.package-lock.json"
    installed_matches = False
    if installed_lock_path.is_file():
        try:
            installed_lock = json.loads(installed_lock_path.read_text(encoding="utf-8"))
            expected = {key: value for key, value in lock["packages"].items() if key}
            installed_matches = installed_lock.get("packages") == expected
        except (OSError, ValueError, KeyError):
            pass
    if not installed_matches:
        subprocess.run(
            ["npm", "ci", "--ignore-scripts", "--include=dev", "--no-audit", "--no-fund"],
            cwd=tools,
            check=True,
        )
    subprocess.run(["node", "bundle.cjs"], cwd=tools, check=True)
    with bundle.open("rb") as bundle_file:
        bundle_digest = hashlib.file_digest(bundle_file, "sha256").hexdigest()
    state_path.parent.mkdir(parents=True, exist_ok=True)
    state_path.write_text(
        json.dumps({"inputs": inputs, "bundle": bundle_digest}) + "\n",
        encoding="utf-8",
    )


def main() -> int:
    if sys.version_info < (3, 11):
        raise SystemExit("Node Mobile staging requires Python 3.11 or newer")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=ARTIFACTS)
    parser.add_argument(
        "--android-abis",
        default="arm64-v8a",
        help="Comma-separated ABI slices to stage (default: arm64-v8a)",
    )
    args = parser.parse_args()
    if args.platform == "android":
        abis = [part.strip() for part in args.android_abis.split(",") if part.strip()]
        allowed = {"arm64-v8a", "armeabi-v7a", "x86_64"}
        if not abis or set(abis) - allowed:
            parser.error(f"Android ABI must be selected from: {', '.join(sorted(allowed))}")
    else:
        abis = []

    tools = ROOT / "tools/mobile-runtime"
    cache_dir = ROOT / ".dart_tool/mobile-node-cache"
    ensure_package_bundle(tools, cache_dir)

    url, expected_hash = ARTIFACTS[args.platform]
    archive_path = cache_dir / Path(url).name
    if not archive_path.is_file():
        print(f"Downloading pinned Node Mobile {VERSION} {args.platform} artifact")
    archive_path = cached_archive(url, expected_hash, archive_path)
    info = verify_archive(archive_path, expected_hash, args.platform)
    print(f"Verified archive SHA-256 {expected_hash}")
    with zipfile.ZipFile(archive_path) as archive:
        if args.platform == "android":
            output_root = ROOT / "android/app/build/generated/node-mobile-libs"
            if output_root.exists():
                shutil.rmtree(output_root)
            for abi in abis:
                target = output_root / abi / "libnode.so"
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(archive.read(f"bin/{abi}/libnode.so"))
            build_info = ROOT / "android/app/build/node-mobile-build-info.json"
            build_info.parent.mkdir(parents=True, exist_ok=True)
            build_info.write_text(
                json.dumps(info, indent=2) + "\n", encoding="utf-8"
            )
            license_root = ROOT / "android/app/build/generated/node-mobile-assets/node-mobile-licenses"
            license_root.mkdir(parents=True, exist_ok=True)
            for name in ("LICENSE", "LICENSE-nodejs-mobile"):
                (license_root / name).write_bytes(archive.read(name))
            print(f"Staged Android ABI slices: {', '.join(abis)}")
        else:
            variant = (
                "ios-arm64/NodeMobile.framework/"
                if args.platform == "ios-device"
                else "ios-arm64_x86_64-simulator/NodeMobile.framework/"
            )
            source = f"NodeMobile.xcframework/{variant}"
            output = ROOT / "ios/.node-mobile/NodeMobile.framework"
            if output.exists():
                shutil.rmtree(output)
            output.mkdir(parents=True)
            for name in archive.namelist():
                if name.startswith(source) and not name.endswith("/"):
                    relative = name[len(source):]
                    target = output / relative
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(archive.read(name))
            if not (output / "NodeMobile").is_file():
                raise ValueError("Simulator framework binary was missing from archive")
            (output.parent / "build-info.json").write_text(
                json.dumps(info, indent=2) + "\n", encoding="utf-8"
            )
            for name in ("LICENSE", "LICENSE-nodejs-mobile"):
                (output.parent / name).write_bytes(archive.read(name))
            print(
                "Staged iOS device framework (arm64)"
                if args.platform == "ios-device"
                else "Staged iOS Simulator universal framework (arm64 + x86_64)"
            )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        print(f"Node Mobile staging failed: {error}", file=sys.stderr)
        raise SystemExit(1)
