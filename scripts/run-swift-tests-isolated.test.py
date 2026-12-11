#!/usr/bin/env python3
"""Checks how run-swift-tests-isolated.py reads a test's log, from lines swift test prints."""
import importlib.util
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
SCRIPT = Path(__file__).resolve().with_name("run-swift-tests-isolated.py")
spec = importlib.util.spec_from_file_location("run_swift_tests_isolated", SCRIPT)
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)

SUCCESS = 0
SKIP_REASON = '"probe"'
DISPLAY_NAME = '"A display named probe"'
RAN_ONE = "✔ Test run with 1 test in 1 suite passed after 0.001 seconds.\n"


class ClassifyTests(unittest.TestCase):
    def classify(self, log, code=SUCCESS, timed_out=False):
        return runner.classify(code, timed_out, log)

    def test_a_skipped_test_named_by_its_function_is_skipped(self):
        log = f"➜ Test plain() skipped: {SKIP_REASON}\n" + RAN_ONE

        self.assertEqual(self.classify(log), runner.SKIPPED)

    def test_a_skipped_test_without_a_reason_is_skipped(self):
        log = "➜ Test plain() skipped.\n" + RAN_ONE

        self.assertEqual(self.classify(log), runner.SKIPPED)

    def test_a_skipped_test_with_a_display_name_is_skipped(self):
        log = f"➜ Test {DISPLAY_NAME} skipped: {SKIP_REASON}\n" + RAN_ONE

        self.assertEqual(self.classify(log), runner.SKIPPED)

    def test_a_passing_test_with_a_display_name_passes(self):
        log = f"✔ Test {DISPLAY_NAME} passed after 0.001 seconds.\n" + RAN_ONE

        self.assertEqual(self.classify(log), runner.PASS)

    def test_an_exact_filter_that_matched_nothing_is_empty(self):
        log = "✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.\n"

        self.assertEqual(self.classify(log), runner.EMPTY)


if __name__ == "__main__":
    unittest.main()
