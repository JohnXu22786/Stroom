#!/usr/bin/env python3
"""Resolve the shared Android/iOS Node Mobile build switch."""

from __future__ import annotations

import argparse
import base64
import binascii
import sys


def flutter_node_define(encoded: str) -> bool | None:
    for item in encoded.split(","):
        try:
            decoded = base64.b64decode(item + "=" * (-len(item) % 4), validate=True)
            text = decoded.decode("utf-8")
        except (binascii.Error, UnicodeDecodeError, ValueError):
            continue
        if text.startswith("STROOM_NODE_MOBILE="):
            return parse_switch(text.partition("=")[2])
    return None


def parse_switch(value: str) -> bool:
    normalized = value.strip().lower()
    if normalized in {"true", "1"}:
        return True
    if normalized in {"false", "0"}:
        return False
    raise ValueError(f"Invalid STROOM_NODE_MOBILE value: {value!r}")


def resolve_enabled(
    configuration: str,
    dart_defines: str = "",
    environment: str = "",
    gradle_property: str = "",
) -> bool:
    define = flutter_node_define(dart_defines)
    if define is not None:
        return define
    if gradle_property:
        return parse_switch(gradle_property)
    if environment:
        return parse_switch(environment)
    return configuration.casefold() == "release"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--configuration", required=True)
    parser.add_argument("--dart-defines", default="")
    parser.add_argument("--environment", default="")
    parser.add_argument("--gradle-property", default="")
    args = parser.parse_args()
    try:
        enabled = resolve_enabled(
            args.configuration,
            args.dart_defines,
            args.environment,
            args.gradle_property,
        )
    except ValueError as error:
        print(str(error), file=sys.stderr)
        return 2
    print("true" if enabled else "false")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
