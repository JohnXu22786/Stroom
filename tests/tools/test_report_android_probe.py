from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(
    0,
    str(Path(__file__).resolve().parents[2] / "tools" / "mobile-runtime"),
)

from report_android_probe import ERROR_LINE, is_http_429, sanitize


class AndroidProbeDiagnosticSanitizationTest(unittest.TestCase):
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

    def test_retry_filter_rejects_elapsed_time_429_without_http_status(self) -> None:
        self.assertTrue(is_http_429("Received status code 429 from Maven."))
        self.assertTrue(is_http_429("HTTP/1.1 429 Too Many Requests"))
        self.assertFalse(is_http_429("[ +429 ms] Resolving Gradle dependencies"))
        self.assertFalse(is_http_429("HTTP request took 429 ms"))
        self.assertFalse(is_http_429("HTTP\n[ +429 ms] unrelated build failure"))
        self.assertFalse(is_http_429("response 429 ms"))
        self.assertFalse(is_http_429("status 429 ms"))
        self.assertFalse(is_http_429("response 429.5 ms"))


if __name__ == "__main__":
    unittest.main()
