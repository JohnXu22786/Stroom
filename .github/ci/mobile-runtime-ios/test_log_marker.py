import unittest

from check_log_marker import contains_marker


class MarkerMatchingTests(unittest.TestCase):
    def test_marker_echoed_in_source_or_stack_does_not_count(self):
        marker = "IOS_RAW_UTF8_ROUNDTRIP:5374726f6f6d20e5ada6e4b9a020f09f9982"
        echoed = f"throw new Error('{marker}')\n    at eval ({marker})\n"

        self.assertFalse(contains_marker(echoed, marker))

    def test_complete_marker_line_matches_with_terminal_styling(self):
        marker = "MCP_IN_MEMORY_INITIALIZE_LIST_CALL_PASS"

        self.assertTrue(contains_marker(f"\x1b[32m{marker}\x1b[0m value=42\n", marker))
        self.assertTrue(contains_marker(f"\x1b[1G\x1b[0K\n{marker} value=42\n", marker))
        self.assertFalse(contains_marker(f"{marker}suffix\n", marker))

    def test_raw_utf8_range_error_does_not_pass(self):
        marker = "IOS_RAW_UTF8_ROUNDTRIP:5374726f6f6d20e5ada6e4b9a020f09f9982"
        self.assertFalse(contains_marker(
            "IOS_RAW_UTF8_RANGEERROR:RangeError:Index out of range\n", marker
        ))

    def test_runtime_version_marker_does_not_stand_in_for_utf8_result(self):
        marker = "IOS_RAW_UTF8_ROUNDTRIP:5374726f6f6d20e5ada6e4b9a020f09f9982"
        self.assertFalse(contains_marker("IOS_NODE_RUNTIME_v26.15.1\n", marker))


if __name__ == "__main__":
    unittest.main()
