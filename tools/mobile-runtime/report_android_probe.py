#!/usr/bin/env python3
"""Emit safe Android integration-test failure details or a validated metric."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ERROR_LINE = re.compile(
    r"error:|exception|failed|failure|timed out|timeout|\[E\]|stack trace", re.I
)
METRIC = re.compile(
    r"MOBILE_NODE_RUNTIME_METRICS platform=TargetPlatform\.android "
    r"first_start_to_probe_ms=(\d+)"
)
CREDENTIAL_FIELD = re.compile(
    r"""(?i)(?:^|[\s,{])["']?(?:-P)?[A-Za-z0-9_.-]*?(?:proxy-authorization|authorization|token|password|passwd|secret|key|credentials?)["']?\s*[:=]"""
)


def sanitize(text: str) -> str:
    safe_lines = []
    for line in text.splitlines():
        credential = CREDENTIAL_FIELD.search(line)
        if credential:
            line = line[: credential.start()] + "[REDACTED]"
        line = re.sub(
            r"(?i)\b(?:bearer|basic)\s+[A-Za-z0-9_./+=-]+",
            "[REDACTED]",
            line,
        )
        line = re.sub(r"(?i)https?://\S+", "[URL]", line)
        line = re.sub(
            r"mobile-node-broker-[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*",
            "mobile-node-broker-[REDACTED]",
            line,
        )
        safe_lines.append(line)
    text = "\n".join(safe_lines)
    text = re.sub(
        r"\b(?:gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,})\b",
        "[REDACTED]",
        text,
    )
    text = re.sub(
        r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b",
        "[REDACTED]",
        text,
    )
    return text


def main() -> int:
    if len(sys.argv) != 3 or sys.argv[1] not in {"failure", "metrics"}:
        print("usage: report_android_probe.py failure|metrics LOG", file=sys.stderr)
        return 2

    lines = Path(sys.argv[2]).read_text(errors="replace").splitlines()
    if sys.argv[1] == "metrics":
        for line in lines:
            match = METRIC.search(line)
            if match:
                print(
                    "MOBILE_NODE_RUNTIME_METRICS platform=TargetPlatform.android "
                    f"first_start_to_probe_ms={match.group(1)}"
                )
                return 0
        print(
            "::error title=Android runtime metrics missing::"
            "The integration test passed without its expected startup metric."
        )
        return 1

    selected = [line for line in lines if ERROR_LINE.search(line)]
    if not selected:
        selected = lines[-20:]
    details = sanitize("\n".join(selected[-20:]))[:12000]
    details = details.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    print(
        "::error title=Android Node Mobile integration test failed::"
        + (details or "The command failed without producing diagnostic output.")
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
