"""Tests of generate_goldens.py's run comparison: python3 -m unittest discover -s <this directory>."""

import unittest

from generate_goldens import ERROR_FIELD, NAME_FIELD, VARIES_FIELD, mark_varying

# The probe's field holding a document's paints (CanvasGoldenProbe.play).
PAINTS_FIELD = "paints"
STEADY_CELL = "canvasInLayout-plainStep-none-drawAfter"
VARYING_CELL = "drawingAtRoot-cycle-none-matrixProductAfter"
STEADY_RIGHT_EDGE = 200.5
# The right edges two AndroidX runs painted for one rootless matrix cell.
FIRST_RUN_RIGHT_EDGE = 1004
SECOND_RUN_RIGHT_EDGE = 61


def played(name, right_edge):
    """One probe result whose single paint draws a rect with `right_edge`."""
    return {NAME_FIELD: name, ERROR_FIELD: None,
            PAINTS_FIELD: [{"frame": 1, "rects": [[0, 0, right_edge, 10, None]]}]}


class MarkVaryingTest(unittest.TestCase):
    def test_a_cell_painted_differently_by_the_second_run_is_marked_varying(self):
        first_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(VARYING_CELL, FIRST_RUN_RIGHT_EDGE)]
        second_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(VARYING_CELL, SECOND_RUN_RIGHT_EDGE)]

        marked = {result[NAME_FIELD]: result[VARIES_FIELD] for result in mark_varying(first_run, second_run)}

        self.assertEqual(marked, {STEADY_CELL: False, VARYING_CELL: True})

    def test_the_golden_keeps_the_first_runs_paints(self):
        first = played(VARYING_CELL, FIRST_RUN_RIGHT_EDGE)

        marked = mark_varying([first], [played(VARYING_CELL, SECOND_RUN_RIGHT_EDGE)])

        self.assertEqual(marked[0][PAINTS_FIELD], first[PAINTS_FIELD])


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
