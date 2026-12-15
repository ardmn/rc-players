"""Tests of generate_goldens.py's staging: what reaches the fixtures and what the manifest records.

Run: python3 -m unittest discover -s scripts/modifier-chain-androidx-goldens
"""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import generate_goldens as generator

NAME = "seed-000"
DOCUMENT_BYTES = b"a chain document"
ROWS = (3, 5)
PLAYED_PNG = b"the PNG the View player painted"
PREVIOUS_PNG = b"the PNG in the fixtures before the run"
PREVIOUS_MANIFEST = "the manifest in the fixtures before the run"
FINGERPRINT = "a device fingerprint"
REFUSAL = "error the View player disabled itself"
GOLDEN_FILE = f"{NAME}{generator.PNG_SUFFIX}"
FIELDS = generator.FIELDS


class StagingTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        work = Path(temporary.name)
        self.documents, self.frames, self.staging, self.goldens = (
            work / folder for folder in ("dumped", "frames", "staged", "fixtures"))
        for folder in (self.documents, self.frames, self.staging, self.goldens):
            folder.mkdir()
        self.document = self.documents / f"{NAME}{generator.DOCUMENT_SUFFIX}"
        self.document.write_bytes(DOCUMENT_BYTES)
        self.document.with_suffix(generator.ROWS_SUFFIX).write_text(
            f"{ROWS[0]} {ROWS[1]}\n", encoding=generator.TEXT_ENCODING)
        (self.frames / GOLDEN_FILE).write_bytes(PLAYED_PNG)
        (self.goldens / GOLDEN_FILE).write_bytes(PREVIOUS_PNG)
        (self.goldens / generator.MANIFEST).write_text(PREVIOUS_MANIFEST,
                                                       encoding=generator.TEXT_ENCODING)
        goldens = mock.patch.object(generator, "GOLDENS", self.goldens)
        goldens.start()
        self.addCleanup(goldens.stop)

    def write_outcome(self, outcome):
        (self.frames / generator.OUTCOMES).write_text(f"{NAME} {outcome}\n",
                                                      encoding=generator.TEXT_ENCODING)

    def replace(self):
        return generator.replace_goldens([self.document], self.frames, FINGERPRINT, self.staging)

    def fixture_files(self):
        return {path.name: path.read_bytes() for path in self.goldens.iterdir()}

    def test_a_played_document_replaces_its_golden_and_records_both_hashes(self):
        self.write_outcome(generator.PLAYED_OUTCOME)

        refused = self.replace()

        self.assertEqual(refused, {})
        self.assertEqual((self.goldens / GOLDEN_FILE).read_bytes(), PLAYED_PNG)
        manifest = json.loads((self.goldens / generator.MANIFEST).read_text(
            encoding=generator.TEXT_ENCODING))
        # The keys come from the shared names file, which the script reads too.
        self.assertEqual(manifest[FIELDS["documents"]][NAME], {  # lint-ok: R13 names-file key
            FIELDS["sha256"]: hashlib.sha256(DOCUMENT_BYTES).hexdigest(),  # lint-ok: R13 same
            FIELDS["pngSha256"]: hashlib.sha256(PLAYED_PNG).hexdigest(),  # lint-ok: R13 same
            FIELDS["rowOffset"]: ROWS[0],  # lint-ok: R13 a key of the shared names file
            FIELDS["rowCount"]: ROWS[1],  # lint-ok: R13 a key of the shared names file
        })

    def test_a_document_the_player_refused_leaves_every_fixture_unchanged(self):
        before = self.fixture_files()
        self.write_outcome(REFUSAL)

        refused = self.replace()

        self.assertEqual(refused, {NAME: REFUSAL})
        self.assertEqual(self.fixture_files(), before)

    def test_a_document_with_no_outcome_leaves_every_fixture_unchanged(self):
        before = self.fixture_files()
        (self.frames / generator.OUTCOMES).write_text("", encoding=generator.TEXT_ENCODING)

        refused = self.replace()

        self.assertEqual(list(refused), [NAME])
        self.assertEqual(self.fixture_files(), before)


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
