"""Tests of generate_goldens.py's run comparison: python3 -m unittest discover -s <this directory>."""

import unittest

import errno
import json
import shutil
import subprocess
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
# The probe's `error`: a Throwable's toString (CanvasGoldenProbe.playFile).
ANDROIDX_THROWABLE = "java.lang.IllegalStateException: a remote-core failure"
DISK_FULL = OSError(errno.ENOSPC, "No space left on device")
DUMPED_FOLDER = "dumped"
# The steady cell's writer kind names the golden file it is written to.
NEW_GOLDEN_FILE = "plainStep.json"
PREVIOUS_GOLDEN_FILE = "cycle.json"
KEPT_FILE = "notes.txt"
KEPT_BYTES = b"a file the generator does not write"
OTHER_SET_FILE = "another process's golden.json"
FIXTURES_MODE = 0o750
PERMISSION_BITS = 0o777
# javac's argument-file tokenizer splits on spaces and treats quotes and backslashes as syntax
# (jdk.compiler com/sun/tools/javac/main/CommandLine.java, Tokenizer.nextToken).
AWKWARD_FOLDER = "an \"AndroidX\" checkout\\copy\t#2\nfinal\rcut"
JAVA_CLASS = "Probe"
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

    def test_a_run_where_androidx_threw_is_refused(self):
        full_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE), played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE)]
        threw_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE),
                     {**played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE), ERROR_FIELD: ANDROIDX_THROWABLE}]

        self.assertTrue(generator.run_errors([full_run, threw_run], {STEADY_CELL, DIFFERING_CELL}))

    def test_a_document_androidx_throws_on_in_every_run_is_refused(self):
        threw_run = [played(STEADY_CELL, STEADY_RIGHT_EDGE),
                     {**played(DIFFERING_CELL, FIRST_RUN_RIGHT_EDGE), ERROR_FIELD: ANDROIDX_THROWABLE}]

        self.assertTrue(generator.run_errors([threw_run, threw_run], {STEADY_CELL, DIFFERING_CELL}))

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

    def test_a_sweep_run_where_androidx_threw_stops_the_generator(self):
        def run_at_uptime(uptime):
            return [played(STEADY_CELL, STEADY_RIGHT_EDGE),
                    {**played(DIFFERING_CELL, SECOND_RUN_RIGHT_EDGE), ERROR_FIELD: ANDROIDX_THROWABLE}]

        with self.assertRaisesRegex(SystemExit, "threw"):
            self.sweep(run_at_uptime)

    def test_an_incomplete_sweep_run_stops_the_generator(self):
        def run_at_uptime(uptime):
            return [played(STEADY_CELL, STEADY_RIGHT_EDGE)]

        with self.assertRaisesRegex(SystemExit, "incomplete"):
            self.sweep(run_at_uptime)


def patch_rename(replacement):
    """Routes the generator's `os.rename` calls through `replacement`."""
    return mock.patch.object(generator.os, "rename", side_effect=replacement)


class WriteGoldensTest(unittest.TestCase):
    """The swap cases are ported from the modifier-chain generator's tests (commit 94619bbc0,
    scripts/modifier-chain-androidx-goldens/test_generate_goldens.py:245-330)."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        work = Path(temporary.name)
        # The goldens sit alone in their parent, so a leftover of the replacement shows there.
        self.documents, self.goldens = work / DUMPED_FOLDER, work / "fixtures" / "goldens"
        for folder in (self.documents, self.goldens):
            folder.mkdir(parents=True)
        (self.documents / f"{STEADY_CELL}.rc").write_bytes(DOCUMENT_BYTES)
        (self.goldens / PREVIOUS_GOLDEN_FILE).write_text(PREVIOUS_GOLDEN_TEXT)
        goldens = mock.patch.object(generator, "GOLDENS", self.goldens)
        goldens.start()
        self.addCleanup(goldens.stop)

    def write(self):
        generator.write_goldens(self.documents, [played(STEADY_CELL, STEADY_RIGHT_EDGE)])

    def fixture_files(self):
        return {path.name: path.read_bytes() for path in self.goldens.iterdir()}

    def entries_beside_the_fixtures(self):
        return {path.name for path in self.goldens.parent.iterdir()}

    def sets_beside_the_fixtures(self):
        """Every folder of files beside the fixtures (a set kept or moved aside), as name → bytes."""
        folders = [path for path in self.goldens.parent.rglob("*") if path.is_dir()]
        return [{file.name: file.read_bytes() for file in folder.iterdir()}
                for folder in folders if all(map(Path.is_file, folder.iterdir()))]

    def test_a_failed_write_keeps_the_previous_goldens(self):
        before = self.fixture_files()

        with mock.patch.object(generator.json, "dumps", side_effect=DISK_FULL), self.assertRaises(OSError):
            self.write()

        self.assertEqual(self.fixture_files(), before)
        self.assertEqual(self.entries_beside_the_fixtures(), {self.goldens.name})

    def test_the_replacement_keeps_files_the_generator_does_not_write_and_drops_stale_goldens(self):
        (self.goldens / KEPT_FILE).write_bytes(KEPT_BYTES)

        self.write()

        self.assertEqual(set(self.fixture_files()), {NEW_GOLDEN_FILE, KEPT_FILE})
        self.assertEqual((self.goldens / KEPT_FILE).read_bytes(), KEPT_BYTES)
        self.assertEqual(self.entries_beside_the_fixtures(), {self.goldens.name})

    def test_the_replacement_keeps_the_fixtures_directory_mode(self):
        self.goldens.chmod(FIXTURES_MODE)

        self.write()

        self.assertEqual(self.goldens.stat().st_mode & PERMISSION_BITS, FIXTURES_MODE)

    def test_a_disk_full_while_copying_leaves_every_fixture_unchanged(self):
        before = self.fixture_files()

        with mock.patch.object(generator.shutil, "copy2", side_effect=DISK_FULL), self.assertRaises(OSError):
            self.write()

        self.assertEqual(self.fixture_files(), before)
        self.assertEqual(self.entries_beside_the_fixtures(), {self.goldens.name})

    def test_a_failed_rename_into_place_restores_the_previous_goldens(self):
        before = self.fixture_files()
        rename = generator.os.rename
        renames_onto_the_fixtures = []

        def fail_the_first_rename_onto_the_fixtures(source, target):
            if Path(target) == self.goldens:
                renames_onto_the_fixtures.append(source)
                if len(renames_onto_the_fixtures) == 1:
                    raise DISK_FULL
            rename(source, target)

        with patch_rename(fail_the_first_rename_onto_the_fixtures), self.assertRaises(OSError):
            self.write()

        self.assertEqual(self.fixture_files(), before)
        self.assertEqual(self.entries_beside_the_fixtures(), {self.goldens.name})

    def test_a_failed_restore_leaves_the_previous_goldens_beside_the_fixtures(self):
        before = self.fixture_files()
        rename = generator.os.rename

        def fail_every_rename_onto_the_fixtures(source, target):
            if Path(target) == self.goldens:
                raise DISK_FULL
            rename(source, target)

        with patch_rename(fail_every_rename_onto_the_fixtures), self.assertRaises(OSError):
            self.write()

        self.assertIn(before, self.sets_beside_the_fixtures())

    def test_a_set_another_process_installs_during_the_swap_leaves_the_previous_one_beside_it(self):
        before = self.fixture_files()
        rename = generator.os.rename

        def another_process_installs_after_the_previous_set_moves_aside(source, target):
            rename(source, target)
            if Path(source) == self.goldens:
                self.goldens.mkdir()
                (self.goldens / OTHER_SET_FILE).write_text(PREVIOUS_GOLDEN_TEXT)

        with patch_rename(another_process_installs_after_the_previous_set_moves_aside), \
                self.assertRaises(OSError):
            self.write()

        self.assertIn(before, self.sets_beside_the_fixtures())


@unittest.skipUnless(shutil.which(generator.JAVAC), "javac is not installed")
class JavacArgumentFileTest(unittest.TestCase):
    def test_javac_compiles_a_source_whose_path_has_spaces_quotes_backslashes_tabs_and_line_breaks(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary) / AWKWARD_FOLDER
            folder.mkdir()
            source = folder / f"{JAVA_CLASS}.java"
            source.write_text(f"class {JAVA_CLASS} {{}}\n")
            argument_file = Path(temporary) / generator.SOURCE_LIST
            classes = Path(temporary) / generator.CLASSES_FOLDER

            generator.write_javac_argument_file([str(source)], argument_file)
            compiled = subprocess.run([generator.JAVAC, "-d", str(classes), f"@{argument_file}"], capture_output=True)

            self.assertEqual(compiled.returncode, 0, compiled.stderr.decode())
            self.assertTrue((classes / f"{JAVA_CLASS}.class").exists())


class FingerprintTest(unittest.TestCase):
    def test_the_fingerprint_is_fnv1a_64(self):
        self.assertEqual((fingerprint(b""), fingerprint(b"a")), (EMPTY_FINGERPRINT, LETTER_A_FINGERPRINT))


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
