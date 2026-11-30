import unittest

from release_tag import is_valid_release_tag


class ReleaseTagTest(unittest.TestCase):
    def test_accepts_release_versions_and_rejects_shell_metacharacters(self):
        for tag in ("v0.5.6", "v0.5.0-beta-2", "v0.5.0-rc.1"):
            with self.subTest(tag=tag):
                self.assertTrue(is_valid_release_tag(tag))

        for tag in (
            "v0.5.6; touch /tmp/pwned",
            "v0.5.6$(touch /tmp/pwned)",
            "v0.5.6`touch /tmp/pwned`",
            "v0.5.6\necho pwned",
            "0.5.6",
        ):
            with self.subTest(tag=tag):
                self.assertFalse(is_valid_release_tag(tag))


if __name__ == "__main__":
    unittest.main()
