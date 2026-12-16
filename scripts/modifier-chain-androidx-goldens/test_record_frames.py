"""Tests of record_frames.py: a recording reaches the fixtures only whole.

Run: python3 -m unittest discover -s scripts/modifier-chain-androidx-goldens
"""

import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import record_frames as recorder
from test_generate_goldens import (NAME as CELL, UNDECODABLE_LAYOUTS, UNDEFINED_ROW_FILTER,
                                   rgba_png)

NEW_CELL = "seed-001"
KEPT_BYTES = b"a file the recorder does not write"
STAGED = "/staged"
PNG = recorder.goldens.PNG_SUFFIX
RECORDED_FRAME = rgba_png(2, 3, brightness=255)
FRAME_TODAY = rgba_png(2, 3)
KEPT_FILE = "README"
FAILED_RUN = 1


class RecordTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        # Each platform's frames sit alone in their parent, so a leftover of the swap shows there.
        self.frames = Path(temporary.name) / "chain-frames"
        self.platform_frames = self.frames / recorder.APPKIT
        self.platform_frames.mkdir(parents=True)
        (self.platform_frames / f"{CELL}{PNG}").write_bytes(RECORDED_FRAME)
        (self.platform_frames / KEPT_FILE).write_bytes(KEPT_BYTES)
        frames = mock.patch.object(recorder, "FRAMES", self.frames)
        frames.start()
        self.addCleanup(frames.stop)

    def fixture_files(self):
        return {path.name: path.read_bytes() for path in self.frames.rglob("*") if path.is_file()}

    @staticmethod
    def suite_writing(frames, status=0):
        """A stand-in for the Swift run: writes `frames` (name → bytes) where the recorder asked."""
        def run(command, cwd, env):
            staging = Path(env[recorder.RECORD_VARIABLE])
            staging.mkdir(parents=True)
            for name, png in frames.items():
                (staging / f"{name}{PNG}").write_bytes(png)
            return subprocess.CompletedProcess(command, status)
        return run

    def test_a_whole_recording_replaces_the_frames_and_drops_stale_ones(self):
        status = recorder.record(recorder.APPKIT, None,
                                 run=self.suite_writing({NEW_CELL: FRAME_TODAY}))

        self.assertEqual(status, 0)
        self.assertEqual(self.fixture_files(),
                         {f"{NEW_CELL}{PNG}": FRAME_TODAY, KEPT_FILE: KEPT_BYTES})

    def test_a_failed_run_leaves_the_frames_unchanged(self):
        before = self.fixture_files()

        status = recorder.record(recorder.APPKIT, None,
                                 run=self.suite_writing({CELL: FRAME_TODAY}, status=FAILED_RUN))

        self.assertEqual(status, FAILED_RUN)
        self.assertEqual(self.fixture_files(), before)

    def test_a_run_that_wrote_no_frame_leaves_the_frames_unchanged(self):
        before = self.fixture_files()

        status = recorder.record(recorder.APPKIT, None, run=self.suite_writing({}))

        self.assertNotEqual(status, 0)
        self.assertEqual(self.fixture_files(), before)

    def test_a_cut_frame_leaves_every_frame_unchanged(self):
        before = self.fixture_files()

        status = recorder.record(recorder.APPKIT, None, run=self.suite_writing(
            {NEW_CELL: FRAME_TODAY, CELL: FRAME_TODAY[:-1]}))

        self.assertNotEqual(status, 0)
        self.assertEqual(self.fixture_files(), before)

    def test_a_frame_with_an_undefined_row_filter_leaves_every_frame_unchanged(self):
        before = self.fixture_files()

        status = recorder.record(recorder.APPKIT, None, run=self.suite_writing(
            {NEW_CELL: FRAME_TODAY, CELL: rgba_png(2, 3, row_filter=UNDEFINED_ROW_FILTER)}))

        self.assertNotEqual(status, 0)
        self.assertEqual(self.fixture_files(), before)

    def test_a_frame_a_decoder_refuses_leaves_every_frame_unchanged(self):
        for case, png in UNDECODABLE_LAYOUTS.items():
            with self.subTest(case):
                before = self.fixture_files()

                status = recorder.record(recorder.APPKIT, None, run=self.suite_writing(
                    {NEW_CELL: FRAME_TODAY, CELL: png}))

                self.assertNotEqual(status, 0)
                self.assertEqual(self.fixture_files(), before)

    def test_a_frame_without_pixels_leaves_every_frame_unchanged(self):
        for case, (width, height) in {"zero wide": (0, 3), "zero high": (2, 0)}.items():
            with self.subTest(case):
                before = self.fixture_files()

                status = recorder.record(recorder.APPKIT, None, run=self.suite_writing(
                    {NEW_CELL: FRAME_TODAY, CELL: rgba_png(width, height)}))

                self.assertNotEqual(status, 0)
                self.assertEqual(self.fixture_files(), before)

    def test_uikit_records_on_the_given_simulator_through_the_test_runner(self):
        command, environment = recorder.record_command(recorder.UIKIT, "a-udid", Path(STAGED))

        self.assertIn("platform=iOS Simulator,id=a-udid", command)
        self.assertEqual(environment[recorder.TEST_RUNNER_PREFIX + recorder.RECORD_VARIABLE],
                         STAGED)
        self.assertNotIn(recorder.RECORD_VARIABLE, environment)


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
