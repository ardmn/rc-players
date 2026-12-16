"""Tests of generate_goldens.py's run comparison: python3 -m unittest discover -s <this directory>."""

import unittest

import json
import tempfile
from pathlib import Path
from unittest import mock

import generate_goldens as generator
from generate_goldens import ERROR_FIELD, NAME_FIELD, differing_documents, fingerprint

# The probe's field holding a document's paints (CanvasGoldenProbe.play).
PAINTS_FIELD = "paints"
STEADY_CELL = "canvasInLayout-plainStep-none-drawAfter"
DIFFERING_CELL = "drawingAtRoot-cycle-none-matrixProductBefore"
STEADY_RIGHT_EDGE = 200.5
# FNV-1a 64-bit test vectors for "" and "a" (http://www.isthe.com/chongo/src/fnv/test_fnv.c).
EMPTY_FINGERPRINT = "cbf29ce484222325"
LETTER_A_FINGERPRINT = "af63dc4c8601ec8c"
# The right edges two unpatched AndroidX runs painted for one rootless matrix cell.
FIRST_RUN_RIGHT_EDGE = 1004
SECOND_RUN_RIGHT_EDGE = 61
PREVIOUS_GOLDEN_TEXT = "the golden file before the failed write"
DOCUMENT_BYTES = b"a cell's wire bytes"
# A second swept uptime: 30 h, where the stamp steps 8.4 ms.
LATER_UPTIME_NANOS = 30 * generator.HOUR_NANOS
PROBE_CLASSPATH = "probe.jar"
DOCUMENTS_FOLDER = Path("dumped-cells")
WORK_FOLDER = Path("work")


def played(name, right_edge):
    """One probe result whose single paint draws a rect with `right_edge`."""
    return {NAME_FIELD: name, ERROR_FIELD: None,
            PAINTS_FIELD: [{"frame": 1, "rects": [[0, 0, right_edge, 10, None]]}]}


class DifferingDocumentsTest(unittest.TestCase):
    def test_a_document_painted_differently_by_the_second_run_is_named(self):
        first_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE)]
        second_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, SECOND_RUN_RIGHT_EDGE)]

        self.assertEqual(differing_documents([first_run, second_run]), [DIFFERING_CELL])

    def test_identical_runs_name_no_document(self):
        run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE)]

        self.assertEqual(differing_documents([run, run]), [])


class RunErrorsTest(unittest.TestCase):
    def test_an_empty_run_beside_a_full_one_is_refused(self):
        full_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE)]

        self.assertTrue(generator.run_errors([[], full_run], {STEADY_CELL, DIFFERING_CELL}))

    def test_two_equally_incomplete_runs_are_refused(self):
        partial_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE)]

        self.assertTrue(generator.run_errors([partial_run, partial_run], {STEADY_CELL, DIFFERING_CELL}))

    def test_complete_runs_pass(self):
        full_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE)]

        self.assertEqual(generator.run_errors([full_run, full_run], {STEADY_CELL, DIFFERING_CELL}), [])


class StampStepSensitiveTest(unittest.TestCase):
    def sweep(self, run_at_uptime):
        """Sweeps two uptimes; `run_at_uptime` gives the probe's results for the `-DstampUptimeNanos` it is played with."""
        goldens = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE)]

        def play(classpath, documents, output, properties):
            device_clock = dict(prop.removeprefix("-D").split("=") for prop in properties)
            self.assertEqual(int(device_clock["loadGapNanos"]), generator.LOAD_GAP_NANOS)
            return run_at_uptime(int(device_clock["stampUptimeNanos"]))

        with mock.patch.object(generator, "play", side_effect=play), \
                mock.patch.multiple(generator, STAMP_SWEEP_UPTIMES=[generator.HOUR_NANOS, LATER_UPTIME_NANOS],
                                    STAMP_SWEEP_OFFSETS=[0]):
            return generator.stamp_step_sensitive(PROBE_CLASSPATH, DOCUMENTS_FOLDER, WORK_FOLDER, goldens,
                                                  {STEADY_CELL, DIFFERING_CELL})

    def test_a_document_only_a_later_uptime_changes_is_labelled(self):
        def run_at_uptime(uptime):
            right_edge = SECOND_RUN_RIGHT_EDGE if uptime == LATER_UPTIME_NANOS else FIRST_RUN_RIGHT_EDGE
            return [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, right_edge)]

        self.assertEqual(self.sweep(run_at_uptime), {DIFFERING_CELL})

    def test_a_sweep_that_changes_nothing_labels_nothing(self):
        def run_at_uptime(uptime):
            return [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE)]

        self.assertEqual(self.sweep(run_at_uptime), set())

    def test_an_incomplete_sweep_run_stops_the_generator(self):
        def run_at_uptime(uptime):
            return [played(STEADY_CELL, STEADY_RIGHT_EDGE)]

        with self.assertRaisesRegex(SystemExit, "incomplete"):
            self.sweep(run_at_uptime)


class WriteGoldensTest(unittest.TestCase):
    def test_a_failed_write_keeps_the_previous_goldens(self):
        with tempfile.TemporaryDirectory() as temporary:
            goldens = Path(temporary) / "goldens"
            goldens.mkdir()
            previous = goldens / "plainStep.json"
            previous.write_text(PREVIOUS_GOLDEN_TEXT)
            documents = Path(temporary) / generator.DOCUMENTS_FIELD
            documents.mkdir()
            (documents / f"{STEADY_CELL}.rc").write_bytes(DOCUMENT_BYTES)

            with mock.patch.object(generator, "GOLDENS", goldens), \
                    mock.patch.object(generator.json, "dumps", side_effect=OSError("disk full")), \
                    self.assertRaises(OSError):
                generator.write_goldens(documents, [played(STEADY_CELL, STEADY_RIGHT_EDGE)])

            self.assertEqual([path.name for path in goldens.iterdir()], [previous.name])
            self.assertEqual(previous.read_text(), PREVIOUS_GOLDEN_TEXT)


class FingerprintTest(unittest.TestCase):
    def test_the_fingerprint_is_fnv1a_64(self):
        self.assertEqual((fingerprint(b""), fingerprint(b"a")), (EMPTY_FINGERPRINT, LETTER_A_FINGERPRINT))


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
