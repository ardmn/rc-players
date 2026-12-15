"""Tests of generate_goldens.py's intermittent marking: python3 -m unittest discover -s <this directory>."""

import unittest

from generate_goldens import ERROR_FIELD, INTERMITTENT_FIELD, NAME_FIELD, STAMP_FIELD, mark_intermittent

# The probe's field holding a document's paints (CanvasGoldenProbe.play).
PAINTS_FIELD = "paints"
STEADY_CELL = "canvasInLayout-plainStep-none-drawAfter"
# Rootless cells whose MatrixVectorMath reads a matrix stamp; two runs of each often agree, while
# six runs painted them 2 to 6 different ways.
ROOTLESS_STAMP_CELLS = [
    "drawingAtRoot-cycle-none-matrixProductBefore",
    "drawingAtRoot-selfCounter-none-matrixProductAfter",
    "drawingAtRoot-selfCounter-none-matrixProductBefore",
    "drawingAtRoot-plainStep-none-matrixProductBefore",
]
STEADY_RIGHT_EDGE = 200.5
# The right edges two AndroidX runs painted for one rootless matrix cell.
FIRST_RUN_RIGHT_EDGE = 1004
SECOND_RUN_RIGHT_EDGE = 61


def played(name, right_edge, reads_matrix_stamp=False):
    """One probe result whose single paint draws a rect with `right_edge`."""
    return {NAME_FIELD: name, ERROR_FIELD: None, STAMP_FIELD: reads_matrix_stamp,
            PAINTS_FIELD: [{"frame": 1, "rects": [[0, 0, right_edge, 10, None]]}]}


def intermittent_by_name(first_run, second_run):
    marked, _ = mark_intermittent(first_run, second_run)
    return {result[NAME_FIELD]: result[INTERMITTENT_FIELD] for result in marked}


class MarkIntermittentTest(unittest.TestCase):
    def test_a_cell_that_reads_a_matrix_stamp_is_intermittent_when_the_runs_agree(self):
        run = [played(name, STEADY_RIGHT_EDGE, reads_matrix_stamp=True) for name in ROOTLESS_STAMP_CELLS]
        run.append(played(STEADY_CELL, STEADY_RIGHT_EDGE))

        marked = intermittent_by_name(run, run)

        self.assertEqual(marked, {**{name: True for name in ROOTLESS_STAMP_CELLS}, STEADY_CELL: False})

    def test_runs_that_differ_without_a_matrix_stamp_mark_and_report_the_cell(self):
        cell = ROOTLESS_STAMP_CELLS[0]

        marked, marked_only_by_runs = mark_intermittent([played(cell, FIRST_RUN_RIGHT_EDGE)],
                                              [played(cell, SECOND_RUN_RIGHT_EDGE)])

        self.assertEqual((marked[0][INTERMITTENT_FIELD], marked_only_by_runs), (True, [cell]))

    def test_the_golden_keeps_the_first_runs_paints(self):
        first = played(ROOTLESS_STAMP_CELLS[0], FIRST_RUN_RIGHT_EDGE, reads_matrix_stamp=True)

        marked, _ = mark_intermittent([first], [played(ROOTLESS_STAMP_CELLS[0], SECOND_RUN_RIGHT_EDGE,
                                                       reads_matrix_stamp=True)])

        self.assertEqual(marked[0][PAINTS_FIELD], first[PAINTS_FIELD])


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
