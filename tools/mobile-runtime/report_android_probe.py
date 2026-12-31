#!/usr/bin/env python3
"""Emit safe Android integration-test failure details or a validated metric."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ERROR_LINE = re.compile(
    r"error:|exception|failed|failure|timed out|timeout|\[E\]|stack trace|"
    r"could not resolve|could not get|status code|too many requests|\b429\b|"
    r"gradle threw an error|cannot create service",
    re.I,
)
METRIC = re.compile(
    r"MOBILE_NODE_RUNTIME_METRICS platform=(TargetPlatform\.(?:android|iOS)) "
    r"first_start_to_probe_ms=(\d+) warm_echo_p95_ms=(\d+) "
    r"resident_before_bytes=(\d+) resident_after_bytes=(\d+) "
    r"resident_delta_bytes=(-?\d+) script_cycles=(\d+) "
    r"script_start_p95_ms=(\d+) script_call_p95_ms=(\d+) "
    r"script_resident_after_bytes=(\d+) script_resident_delta_bytes=(-?\d+)"
)
HTTP_429 = re.compile(
    r"(?i)(?:\bMCP_PACKAGE_RATE_LIMIT\b|\bHTTP(?:/[0-9]+(?:\.[0-9]+)?)?[ \t]+429\b|"
    r"\bHTTP[ \t]+(?:response[ \t]+)?(?:status(?:[ \t]+code)?|code)"
    r"[ \t]*[:=][ \t]*429\b|"
    r"\bstatus(?:[ \t]+code)?[ \t]*[:=]?[ \t]+429\b|"
    r"\bresponse(?:[ \t]+status)?[ \t]*[:=]?[ \t]+429\b|"
    r"\b429[ \t]+Too Many Requests\b|\bToo Many Requests\b)"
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


def is_http_429(text: str) -> bool:
    for match in HTTP_429.finditer(text):
        following = text[match.end():]
        if re.match(
            r"(?:\.[0-9]+)?[ \t]*(?:ms|milliseconds?|s|seconds?|sec)\b",
            following,
            re.I,
        ):
            continue
        return True
    return False


PROBE_LINE = re.compile(
    r"MOBILE_NODE_STAGE|MCP_PACKAGE_|MCP_(?:START|WORKER)_|PlatformException|TimeoutException|"
    r"SocketException|TestFailure|Bad state:|Null check operator|Expected:|Actual:|(?:^|\s)Why:|"
    r"EXCEPTION CAUGHT|Unhandled Exception|Fatal signal|FATAL EXCEPTION",
    re.I,
)
STACK_LINE = re.compile(r"(?:^|\s)#[0-3]\s")


def failure_details(lines: list[str]) -> str:
    # Check-run annotations can truncate at 4096 bytes. Reserve room for
    # test failures, stack context and the last errors even after verbose D8.
    probe, locations, stack, errors, messages = [], [], [], [], []
    for index, line in enumerate(lines):
        if index and "was thrown running a test:" in lines[index - 1]:
            messages.append(index)
        elif "mobile_node_runtime_test.dart:" in line:
            locations.append(index)
        elif PROBE_LINE.search(line):
            probe.append(index)
        elif STACK_LINE.search(line):
            stack.append(index)
        elif ERROR_LINE.search(line):
            errors.append(index)
    selected = probe[-7:] + messages[-2:] + locations[-2:] + stack[-3:] + errors[-3:]
    if not selected:
        selected = list(range(max(0, len(lines) - 17), len(lines)))
    details = []
    for index in sorted(selected):
        safe = sanitize(lines[index]).encode()
        if len(safe) > 220:
            safe = safe[:100] + b" ... " + safe[-115:]
        details.append(safe.decode(errors="ignore"))
    return "\n".join(details)


def metric_line(lines: list[str], expected_platform: str | None = None) -> str | None:
    platform_names = {
        "android": "TargetPlatform.android",
        "ios": "TargetPlatform.iOS",
    }
    if expected_platform is not None and expected_platform not in platform_names:
        raise ValueError(f"unsupported metric platform: {expected_platform}")
    expected = platform_names.get(expected_platform)
    for line in lines:
        match = METRIC.search(line)
        if match and (expected is None or match.group(1) == expected):
            return match.group(0)
    return None


def main() -> int:
    if len(sys.argv) not in {3, 5} or sys.argv[1] not in {
        "failure",
        "metrics",
        "retryable-429",
    } or (len(sys.argv) == 5 and (sys.argv[1] != "metrics" or sys.argv[3] != "--platform")):
        print(
            "usage: report_android_probe.py failure|metrics|retryable-429 LOG "
            "[--platform android|ios]",
            file=sys.stderr,
        )
        return 2

    lines = Path(sys.argv[2]).read_text(errors="replace").splitlines()
    expected_platform = sys.argv[4] if len(sys.argv) == 5 else None
    if sys.argv[1] == "retryable-429":
        return 0 if is_http_429("\n".join(lines)) else 1
    if sys.argv[1] == "metrics":
        match = metric_line(lines, expected_platform)
        if match:
            print(match)
            return 0
        print(
            "::error title=Mobile runtime metrics missing::"
            "The integration test passed without its expected startup metric."
        )
        return 1

    details = failure_details(lines)
    details = details.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    print(
        "::error title=Android Node Mobile integration test failed::"
        + (details or "The command failed without producing diagnostic output.")
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
