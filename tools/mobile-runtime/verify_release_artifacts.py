#!/usr/bin/env python3
"""Check that mobile release builds include the expected Node runtime slices."""

from __future__ import annotations

import argparse
import io
import struct
import zipfile
from pathlib import Path


ANDROID_LIBRARIES = {
    "lib/arm64-v8a/libnode.so",
    "lib/arm64-v8a/libnode_mobile_bridge.so",
}
ANDROID_PACKAGE_ASSETS = {
    "assets/flutter_assets/assets/mobile-node/packages.bundle.cjs",
    "assets/node-mobile-licenses/LICENSE",
    "assets/node-mobile-licenses/LICENSE-nodejs-mobile",
}
IOS_LICENSES = {
    "NodeMobile-LICENSE.txt",
    "NodeMobile-Host-LICENSE.txt",
}
IOS_BUNDLE = "Frameworks/App.framework/flutter_assets/assets/mobile-node/packages.bundle.cjs"


def zip_equivalent_size(files: list[tuple[str, bytes]]) -> tuple[int, int]:
    if not files:
        return 0, 0
    unpacked = sum(len(contents) for _, contents in files)
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, contents in files:
            archive.writestr(name, contents)
    return output.tell(), unpacked


def ios_package_files(app: Path) -> list[tuple[str, bytes]]:
    files: list[tuple[str, bytes]] = []
    framework = app / "Frameworks/NodeMobile.framework"
    if framework.is_dir():
        files.extend(
            (path.relative_to(app).as_posix(), path.read_bytes())
            for path in framework.rglob("*")
            if path.is_file()
        )
    for license_name in IOS_LICENSES:
        license_path = app / license_name
        if license_path.is_file():
            files.append((license_name, license_path.read_bytes()))
    bundle = app / IOS_BUNDLE
    if bundle.is_file():
        files.append((IOS_BUNDLE, bundle.read_bytes()))
    return files


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("android", "ios"))
    parser.add_argument("enabled", type=Path)
    parser.add_argument("disabled", type=Path)
    args = parser.parse_args()
    if args.platform == "android":
        with zipfile.ZipFile(args.enabled) as enabled, zipfile.ZipFile(args.disabled) as disabled:
            wanted = ANDROID_LIBRARIES | ANDROID_PACKAGE_ASSETS
            enabled_names = set(enabled.namelist())
            disabled_names = set(disabled.namelist())
            missing = wanted - enabled_names
            stale = (ANDROID_LIBRARIES | ANDROID_PACKAGE_ASSETS) & disabled_names
            if missing or stale:
                raise SystemExit(f"Android ARM64 runtime mismatch: missing={sorted(missing)}, stale={sorted(stale)}")
            for name in ANDROID_LIBRARIES:
                binary = enabled.read(name)
                if len(binary) < 20 or binary[:4] != b"\x7fELF":
                    raise SystemExit(f"Android runtime library is not an ELF binary: {name}")
                endian = "<" if binary[5] == 1 else ">" if binary[5] == 2 else None
                if endian is None or struct.unpack_from(f"{endian}H", binary, 18)[0] != 183:
                    raise SystemExit(f"Android runtime library is not AArch64: {name}")
            enabled_bytes = sum(enabled.getinfo(name).file_size for name in wanted)
            disabled_files = sorted(
                ANDROID_PACKAGE_ASSETS & disabled_names
            )
            disabled_bytes = sum(disabled.getinfo(name).file_size for name in disabled_files)
            enabled_zip_bytes = sum(enabled.getinfo(name).compress_size for name in wanted)
            disabled_zip_bytes = sum(
                disabled.getinfo(name).compress_size for name in disabled_files
            )
            print(
                "Android ARM64 Node package: "
                f"compressed={enabled_zip_bytes} unpacked={enabled_bytes} bytes; "
                f"disabled compressed={disabled_zip_bytes} unpacked={disabled_bytes} bytes; "
                f"delta compressed={enabled_zip_bytes - disabled_zip_bytes} "
                f"unpacked={enabled_bytes - disabled_bytes} bytes"
            )
    else:
        enabled_binary = args.enabled / "Frameworks/NodeMobile.framework/NodeMobile"
        disabled_framework = args.disabled / "Frameworks/NodeMobile.framework"
        enabled_files = ios_package_files(args.enabled)
        disabled_files = ios_package_files(args.disabled)
        enabled_names = {name for name, _ in enabled_files}
        disabled_names = {name for name, _ in disabled_files}
        required = IOS_LICENSES | {IOS_BUNDLE}
        if (
            not enabled_binary.is_file()
            or not required <= enabled_names
            or disabled_framework.exists()
            or IOS_LICENSES & disabled_names
            or IOS_BUNDLE in disabled_names
        ):
            raise SystemExit(
                "iOS device runtime mismatch: enabled framework, installer bundle, "
                "and licenses must exist; disabled framework, bundle, and licenses "
                "must be absent"
            )
        enabled_compressed, enabled_unpacked = zip_equivalent_size(enabled_files)
        disabled_compressed, disabled_unpacked = zip_equivalent_size(disabled_files)
        print(
            "iOS ARM64 Node package (zip equivalent, not IPA): "
            f"compressed={enabled_compressed} unpacked={enabled_unpacked} bytes; "
            f"disabled compressed={disabled_compressed} unpacked={disabled_unpacked} bytes; "
            f"delta compressed={enabled_compressed - disabled_compressed} "
            f"unpacked={enabled_unpacked - disabled_unpacked} bytes"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
