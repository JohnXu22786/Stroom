import unittest

import run_flutter_test_suite


class RunFlutterTestSuiteTest(unittest.TestCase):
    def test_unified_directory_tests_have_one_functional_owner(self):
        assignments = run_flutter_test_suite.discover_and_validate()

        expected_files = {
            "pages/unified_file_actions_test.dart",
            "pages/unified_files_browser_page_test.dart",
            "utils/directory_store_test.dart",
            "utils/startup_migration_lock_test.dart",
            "utils/startup_migration_lock_stub_test.dart",
            "services/unified_file_operations_test.dart",
            "utils/directory_library_test.dart",
            "widgets/unified_destination_panel_test.dart",
            "widgets/unified_file_exchange_test.dart",
            "widgets/unified_rename_test.dart",
            "widgets/unified_transfer_test.dart",
        }
        assigned_files = [path for files in assignments.values() for path in files]
        self.assertTrue(expected_files.issubset(set(assigned_files)))
        self.assertEqual(len(assigned_files), len(set(assigned_files)))

    def test_web_only_directory_tests_are_routed_to_chrome_owner(self):
        expected = {
            "utils/startup_migration_lock_web_test.dart": "files-data",
            "services/directory_mode_backup_web_test.dart": "files-data",
            "services/unified_directory_cutover_web_test.dart": "files-data",
            "widgets/browser_context_menu_guard_web_test.dart": "files-data",
        }
        self.assertEqual(
            {path: run_flutter_test_suite.BROWSER_ONLY_TESTS[path] for path in expected},
            expected,
        )


if __name__ == "__main__":
    unittest.main()
