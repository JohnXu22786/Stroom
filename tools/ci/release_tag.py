#!/usr/bin/env python3
"""Validate release tags accepted by the release workflow."""

from __future__ import annotations

import os
import re

RELEASE_TAG_PATTERN = re.compile(
    r"v[0-9]+\.[0-9]+\.[0-9]+"
    r"(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?"
    r"(?:\+[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?"
)


def is_valid_release_tag(tag: str) -> bool:
    return RELEASE_TAG_PATTERN.fullmatch(tag) is not None


if __name__ == "__main__":
    tag = os.environ.get("TAG", "")
    if not is_valid_release_tag(tag):
        raise SystemExit("Invalid release tag; use vMAJOR.MINOR.PATCH with an optional suffix")
