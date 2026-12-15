"""Tests of generate_goldens.py's run comparison: python3 -m unittest discover -s <this directory>."""

import unittest

from generate_goldens import NAME_FIELD, VARIES_FIELD, mark_varying

STEADY_CELL = "canvasInLayout-plainStep-none-drawAfter"
VARYING_CELL = "drawingAtRoot-cycle-none-matrixProductBefore"


def played(name, right_edge):
    """One probe result whose single paint draws a rect with `right_edge`."""
    return {NAME_FIELD: name, "error": None, "paints": [{"frame": 1, "rects": [[0, 0, right_edge, 10, None]]}]}


class MarkVaryingTest(unittest.TestCase):
    def test_a_cell_painted_differently_by_the_second_run_is_marked_varying(self):
        first_run = [played(STEADY_CELL, 200.5), played(VARYING_CELL, 1004)]
        second_run = [played(STEADY_CELL, 200.5), played(VARYING_CELL, 61)]

        marked = {result[NAME_FIELD]: result[VARIES_FIELD] for result in mark_varying(first_run, second_run)}

        self.assertEqual(marked, {STEADY_CELL: False, VARYING_CELL: True})

    def test_the_golden_keeps_the_first_runs_paints(self):
        marked = mark_varying([played(VARYING_CELL, 1004)], [played(VARYING_CELL, 61)])

        self.assertEqual(marked[0]["paints"], played(VARYING_CELL, 1004)["paints"])


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
