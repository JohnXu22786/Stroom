from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(
    0,
    str(Path(__file__).resolve().parents[2] / "tools" / "mobile-runtime"),
)

from report_android_probe import (
    ERROR_LINE,
    METRIC,
    failure_details,
    is_http_429,
    metric_line,
    sanitize,
)


class AndroidProbeDiagnosticSanitizationTest(unittest.TestCase):
    def test_runtime_metrics_include_latency_and_memory_for_both_simulators(self) -> None:
        for platform in ("TargetPlatform.android", "TargetPlatform.iOS"):
            with self.subTest(platform=platform):
                line = (
                    f"MOBILE_NODE_RUNTIME_METRICS platform={platform} "
                    "first_start_to_probe_ms=1234 warm_echo_p95_ms=12 "
                    "resident_before_bytes=100 resident_after_bytes=200 "
                    "resident_delta_bytes=100 script_cycles=4 "
                    "script_start_p95_ms=23 script_call_p95_ms=5 "
                    "script_resident_after_bytes=200 script_resident_delta_bytes=20"
                )
                match = METRIC.search(line)
                self.assertIsNotNone(match)
                self.assertEqual(match.group(0), line)
                expected = "ios" if platform.endswith("iOS") else "android"
                self.assertEqual(metric_line([line], expected), line)

    def test_runtime_metric_platform_filter_rejects_the_other_simulator(self) -> None:
        line = (
            "MOBILE_NODE_RUNTIME_METRICS platform=TargetPlatform.android "
            "first_start_to_probe_ms=1234 warm_echo_p95_ms=12 "
            "resident_before_bytes=100 resident_after_bytes=200 "
            "resident_delta_bytes=100 script_cycles=4 "
            "script_start_p95_ms=23 script_call_p95_ms=5 "
            "script_resident_after_bytes=200 script_resident_delta_bytes=20"
        )
        self.assertIsNone(metric_line([line], "ios"))

    def test_preserves_probe_details_across_verbose_gradle_noise(self) -> None:
        noise = "D8: exception " + "dex " * 4000
        details = failure_details([
            noise,
            "MOBILE_NODE_STAGE install",
            "PlatformException(NODE_BROKER_ERROR, MCP_PACKAGE_DNS)",
            "The following _TypeError was thrown running a test:",
            "Null check operator used on a null value",
            "Expected: 11",
            "Actual: 0",
            "#0 verify (mobile_node_runtime_test.dart:134:5)",
            *[f"#{n} framework (binding.dart:42:5)" for n in range(1, 15)],
            *[noise] * 30,
            "Error: " + "很" * 6000 + " final cause token=private",
        ])
        self.assertLessEqual(len(details.encode()), 4096)
        for part in ("install", "MCP_PACKAGE_DNS", "Expected: 11",
                     "Actual: 0", "134:5", "final cause", "Null check operator"):
            self.assertIn(part, details)
        self.assertNotIn("private", details)

    def test_redacts_quoted_and_prefixed_credential_fields(self) -> None:
        cases = (
            ('Exception: {"token":"private-value"}', "private-value"),
            ("Error: access_token=another-private-value", "another-private-value"),
            ("Error: secret=third-private-value", "third-private-value"),
            ("Error: KEYSTORE_PASSWORD=fourth-private-value", "fourth-private-value"),
            ("Error: -PstorePassword=fifth-private-value", "fifth-private-value"),
            (
                "Error: -Pandroid.injected.signing.store.password=sixth-private-value",
                "sixth-private-value",
            ),
            (
                "Error: -Pandroid.injected.signing.key.password=seventh-private-value",
                "seventh-private-value",
            ),
        )
        for message, secret in cases:
            with self.subTest(message=message):
                self.assertNotIn(secret, sanitize(message))

    def test_redacts_authorization_and_tokenized_broker_paths(self) -> None:
        result = sanitize(
            "Authorization: Bearer header-secret\n"
            "at mobile-node-broker-abc123.cjs.def456.shutdown"
        )

        self.assertNotIn("header-secret", result)
        self.assertNotIn("abc123", result)
        self.assertNotIn("def456", result)

    def test_redacts_case_insensitive_urls_and_github_fine_grained_tokens(
        self,
    ) -> None:
        result = sanitize(
            "Error: HTTPS://example.invalid/private?signature=signed-secret "
            "github_pat_1234567890123456789012345678901234567890"
        )

        self.assertNotIn("HTTPS://", result)
        self.assertNotIn("signed-secret", result)
        self.assertNotIn("github_pat_", result)

    def test_failure_filter_includes_maven_rate_limit_details(self) -> None:
        self.assertRegex(
            "Could not GET artifact: Received status code 429: Too Many Requests",
            ERROR_LINE,
        )

    def test_failure_details_include_safe_mobile_worker_diagnostics(self) -> None:
        details = failure_details([
            "MCP_START_ROOT_INVALID",
            "MCP_WORKER_RUNTIME_ERROR",
            "MCP_WORKER_DIAGNOSTIC_MODULE_NOT_FOUND_ERROR_ERR_MODULE_NOT_FOUND",
        ])

        self.assertIn("MCP_START_ROOT_INVALID", details)
        self.assertIn("MCP_WORKER_RUNTIME_ERROR", details)
        self.assertIn("MCP_WORKER_DIAGNOSTIC_MODULE_NOT_FOUND_ERROR_ERR_MODULE_NOT_FOUND", details)

    def test_retry_filter_rejects_elapsed_time_429_without_http_status(self) -> None:
        self.assertTrue(is_http_429("Received status code 429 from Maven."))
        self.assertTrue(is_http_429("HTTP/1.1 429 Too Many Requests"))
        self.assertTrue(is_http_429("PlatformException(NODE_BROKER_ERROR, MCP_PACKAGE_RATE_LIMIT)"))
        self.assertFalse(is_http_429("[ +429 ms] Resolving Gradle dependencies"))
        self.assertFalse(is_http_429("HTTP request took 429 ms"))
        self.assertFalse(is_http_429("HTTP\n[ +429 ms] unrelated build failure"))
        self.assertFalse(is_http_429("response 429 ms"))
        self.assertFalse(is_http_429("status 429 ms"))
        self.assertFalse(is_http_429("response 429.5 ms"))


if __name__ == "__main__":
    unittest.main()
