"""Tests of generate_goldens.py's run comparison: python3 -m unittest discover -s <this directory>."""

import unittest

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


class FingerprintTest(unittest.TestCase):
    def test_the_fingerprint_is_fnv1a_64(self):
        self.assertEqual((fingerprint(b""), fingerprint(b"a")), (EMPTY_FINGERPRINT, LETTER_A_FINGERPRINT))


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
