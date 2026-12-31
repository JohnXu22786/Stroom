"""Remove Flutter Web engine artifacts unreachable in a dart2js CanvasKit build."""

from __future__ import annotations

import json
import sys
import subprocess
import tempfile
from pathlib import Path
from typing import Any


_BUILD_CONFIG_MARKER = "_flutter.buildConfig ="
_UNUSED_CANVASKIT_FILES = (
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
)
CANVASKIT_COMPRESSED_BUDGET_BYTES = 8 * 1024 * 1024


def is_supported_build(config_json: str) -> bool:
    """Return true only when all concrete build choices are dart2js/CanvasKit."""
    try:
        config: Any = json.loads(config_json)
    except (TypeError, json.JSONDecodeError):
        return False
    if not isinstance(config, dict) or not isinstance(config.get("builds"), list):
        return False

    supported_build_found = False
    for build in config["builds"]:
        if not isinstance(build, dict):
            return False
        # Flutter can include an empty placeholder after its concrete target.
        if not build:
            continue
        if build.get("compileTarget") != "dart2js" or build.get("renderer") != "canvaskit":
            return False
        supported_build_found = True
    return supported_build_found


def _build_config_json(bootstrap: str) -> str | None:
    marker_index = bootstrap.find(_BUILD_CONFIG_MARKER)
    if marker_index < 0:
        return None
    value_start = marker_index + len(_BUILD_CONFIG_MARKER)
    try:
        value = bootstrap[value_start:].lstrip()
        config, consumed = json.JSONDecoder().raw_decode(value)
    except (json.JSONDecodeError, ValueError):
        return None
    if not value[consumed:].lstrip().startswith(";"):
        return None
    return json.dumps(config)


def zip_payload_size(web_root: Path, prefix: str | None = None) -> int:
    """Return bytes from the same `zip -r` packaging command used for release."""
    with tempfile.TemporaryDirectory(prefix="stroom-web-size-") as temporary_directory:
        archive_path = Path(temporary_directory) / "payload.zip"
        if prefix is None:
            subprocess.run(["zip", "-qr", str(archive_path), "."], cwd=web_root, check=True)
        else:
            target = web_root / prefix.rstrip("/")
            if target.exists():
                subprocess.run(
                    ["zip", "-qr", str(archive_path), target.name],
                    cwd=target.parent,
                    check=True,
                )
        return archive_path.stat().st_size if archive_path.exists() else 0


def _has_symlinked_parent(path: Path, root: Path) -> bool:
    parent = path.parent
    while parent != root:
        if parent.is_symlink():
            return True
        parent = parent.parent
    return root.is_symlink()


def filter_payload(web_root: Path) -> list[str]:
    """Remove exact unused files after positive build-config validation."""
    bootstrap_path = web_root / "flutter_bootstrap.js"
    if bootstrap_path.is_symlink() or _has_symlinked_parent(bootstrap_path, web_root):
        return []
    try:
        bootstrap = bootstrap_path.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        return []
    config_json = _build_config_json(bootstrap)
    if config_json is None or not is_supported_build(config_json):
        return []

    service_worker_path = web_root / "flutter_service_worker.js"
    if service_worker_path.is_symlink() or _has_symlinked_parent(service_worker_path, web_root):
        return []
    if service_worker_path.exists():
        try:
            service_worker = service_worker_path.read_text(encoding="utf-8")
        except (OSError, UnicodeError):
            return []
    else:
        service_worker = ""

    removed = []
    for relative_path in _UNUSED_CANVASKIT_FILES:
        path = web_root / relative_path
        if (
            relative_path in service_worker
            or path.is_symlink()
            or _has_symlinked_parent(path, web_root)
        ):
            continue
        if path.is_file():
            path.unlink()
            removed.append(relative_path)
    return removed


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: filter_flutter_web_payload.py <flutter-build-web-output>", file=sys.stderr)
        return 2
    web_root = Path(sys.argv[1]).absolute()
    if not web_root.is_dir():
        print(f"Flutter Web output directory does not exist: {web_root}", file=sys.stderr)
        return 2
    bootstrap_path = web_root / "flutter_bootstrap.js"
    if bootstrap_path.is_symlink() or _has_symlinked_parent(bootstrap_path, web_root):
        print("Kept Flutter Web payload unchanged (build config path is symlinked)")
        return 0
    try:
        bootstrap = bootstrap_path.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        bootstrap = ""
    config_json = _build_config_json(bootstrap)
    if config_json is None or not is_supported_build(config_json):
        print("Kept Flutter Web payload unchanged (build config not positively supported)")
        return 0

    before_bytes = zip_payload_size(web_root)
    subprocess.run(
        ["dart", "run", "bin/prune_web_worker_source_map.dart", str(web_root)],
        check=True,
        cwd=Path(__file__).resolve().parent / "asset_manifest_tool",
    )
    removed = filter_payload(web_root)
    after_bytes = zip_payload_size(web_root)
    canvaskit_bytes = zip_payload_size(web_root, prefix="canvaskit/")
    if removed:
        print("Removed unused Flutter Web payload: " + ", ".join(removed))
    print(f"Flutter Web ZIP bytes: before={before_bytes} after={after_bytes} "
          f"reduced={before_bytes - after_bytes}")
    print(f"Retained CanvasKit ZIP bytes: {canvaskit_bytes} "
          f"(budget {CANVASKIT_COMPRESSED_BUDGET_BYTES})")
    if removed and after_bytes >= before_bytes:
        print("Filtered Flutter Web payload did not reduce compressed size", file=sys.stderr)
        return 1
    if canvaskit_bytes > CANVASKIT_COMPRESSED_BUDGET_BYTES:
        print("Retained CanvasKit payload exceeds the 8 MiB budget", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
