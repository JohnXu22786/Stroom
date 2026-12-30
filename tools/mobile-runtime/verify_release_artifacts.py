#!/usr/bin/env python3
"""Check that mobile release builds include the expected Node runtime slices."""

from __future__ import annotations

import argparse
import struct
import zipfile
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("android", "ios"))
    parser.add_argument("enabled", type=Path)
    parser.add_argument("disabled", type=Path)
    args = parser.parse_args()
    if args.platform == "android":
        with zipfile.ZipFile(args.enabled) as enabled, zipfile.ZipFile(args.disabled) as disabled:
            wanted = {
                "lib/arm64-v8a/libnode.so",
                "lib/arm64-v8a/libnode_mobile_bridge.so",
            }
            enabled_names = set(enabled.namelist())
            disabled_names = set(disabled.namelist())
            missing = wanted - enabled_names
            stale = wanted & disabled_names
            if missing or stale:
                raise SystemExit(f"Android ARM64 runtime mismatch: missing={sorted(missing)}, stale={sorted(stale)}")
            for name in wanted:
                binary = enabled.read(name)
                if len(binary) < 20 or binary[:4] != b"\x7fELF":
                    raise SystemExit(f"Android runtime library is not an ELF binary: {name}")
                endian = "<" if binary[5] == 1 else ">" if binary[5] == 2 else None
                if endian is None or struct.unpack_from(f"{endian}H", binary, 18)[0] != 183:
                    raise SystemExit(f"Android runtime library is not AArch64: {name}")
            enabled_bytes = sum(enabled.getinfo(name).file_size for name in wanted)
            disabled_bytes = 0
            enabled_zip_bytes = sum(enabled.getinfo(name).compress_size for name in wanted)
            print(f"Android ARM64 runtime: {enabled_bytes} unpacked bytes, {enabled_zip_bytes} APK bytes; disabled build: {disabled_bytes}")
    else:
        enabled_binary = args.enabled / "Frameworks/NodeMobile.framework/NodeMobile"
        disabled_binary = args.disabled / "Frameworks/NodeMobile.framework/NodeMobile"
        stale_licenses = [
            args.disabled / "NodeMobile-LICENSE.txt",
            args.disabled / "NodeMobile-Host-LICENSE.txt",
        ]
        if not enabled_binary.is_file() or disabled_binary.exists() or any(
            license_file.exists() for license_file in stale_licenses
        ):
            raise SystemExit(
                "iOS device runtime mismatch: enabled framework must exist; "
                "disabled framework and runtime licenses must be absent"
            )
        print(f"iOS device runtime: {enabled_binary.stat().st_size} framework bytes; disabled build: 0")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
