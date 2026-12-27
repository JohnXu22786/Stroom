from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(
    0,
    str(Path(__file__).resolve().parents[2] / "tools" / "mobile-runtime"),
)

from report_android_probe import sanitize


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


if __name__ == "__main__":
    unittest.main()
