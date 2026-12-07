#!/usr/bin/env python3
"""Run the AppKit keyboard journey, which takes the Mac's focus, and judge each run by its result.

A passing run is one that exits 0 *and* prints swift-testing's summary that every journey test
passed. An AppKit test process can stop its own main run loop and exit 0 before the summary, so the
exit code alone does not prove the journey ran to the end.

    scripts/run-appkit-keyboard-journey.py              # one run
    scripts/run-appkit-keyboard-journey.py --runs 5     # five runs in a row

Exits non-zero if any run failed, exited early, or ran no tests.
"""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SUITE = "NativeAppKitKeyboardJourneyTests"
# Passed through to `swift test` unchanged.
SCRATCH_PATH_OPTION = "--scratch-path"
# swift-testing's last line for a run whose tests all passed.
PASSED_SUMMARY = re.compile(r"Test run with (\d+) tests? in \d+ suites? passed")


def run_once(scratch_path):
    command = ["swift", "test", "--filter", SUITE]
    if scratch_path:
        command += [SCRATCH_PATH_OPTION, scratch_path]
    env = dict(os.environ, RC_APPKIT_KEYBOARD_JOURNEY="1", RC_COMPOSE_PLAYER_NATIVE_ONLY="1")
    result = subprocess.run(command, cwd=REPO, env=env, capture_output=True, text=True)
    output = result.stdout + result.stderr
    summary = PASSED_SUMMARY.search(output)
    passed_tests = int(summary.group(1)) if summary else 0
    return result.returncode, passed_tests, output


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--runs", type=int, default=1, help="runs in a row (default 1)")
    parser.add_argument(SCRATCH_PATH_OPTION, default="", help="passed to swift test")
    args = parser.parse_args()
    failures = 0
    for run in range(1, args.runs + 1):
        exit_code, passed_tests, output = run_once(args.scratch_path)
        passed = exit_code == 0 and passed_tests > 0
        if not passed:
            failures += 1
            sys.stdout.write(output)
        verdict = "PASS" if passed else "FAIL"
        print(f"run {run}: {verdict} (exit {exit_code}, {passed_tests} tests passed)", flush=True)
    print(f"{args.runs - failures}/{args.runs} runs passed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
