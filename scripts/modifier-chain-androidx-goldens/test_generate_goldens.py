"""Tests of generate_goldens.py's staging: what reaches the fixtures and what the manifest records.

Run: python3 -m unittest discover -s scripts/modifier-chain-androidx-goldens
"""

import errno
import hashlib
import json
import struct
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest import mock

import generate_goldens as generator

NAME = "seed-000"
DOCUMENT_BYTES = b"a chain document"
ROWS = (3, 5)
# The document's width, which the rows file names with the kept rows.
PNG_WIDTH = 4
PNG_SIGNATURE = generator.PNG_SIGNATURE
# IHDR for 8-bit RGBA, the format of Android's ARGB_8888 `Bitmap.compress`: bit depth, colour
# type 6, compression, filter and interlace method (https://www.w3.org/TR/png-3/#11IHDR).
RGBA_IHDR_TAIL = bytes([8, 6, 0, 0, 0])
RGBA_BYTES_PER_PIXEL = 4
# Filter types 0-4 are the only ones defined (https://www.w3.org/TR/png-3/#9Filter-types).
NO_FILTER = 0
UNDEFINED_ROW_FILTER = 5
# IHDR tails a decoder refuses or this check does not decode, each with whole pixel rows of one
# byte per pixel: compression and filter method 1 are undefined, colour type 3 (palette) is not decoded here,
# and bit depth 2 is not allowed with colour type 6 (https://www.w3.org/TR/png-3/#11IHDR).
UNDECODED_HEADERS = {
    "compression method 1": (bytes([8, 6, 1, 0, 0]), RGBA_BYTES_PER_PIXEL),
    "filter method 1": (bytes([8, 6, 0, 1, 0]), RGBA_BYTES_PER_PIXEL),
    "palette (colour type 3)": (bytes([8, 3, 0, 0, 0]), 1),
    "RGBA at bit depth 2": (bytes([2, 6, 0, 0, 0]), 1),
}
OTHER_SET_FILE = "another process's golden.png"
DISK_FULL = OSError(errno.ENOSPC, "No space left on device")
KEPT_FILE = "known-issue-areas-uikit.json"
KEPT_BYTES = b"areas a later part of the stack measured"
STALE_GOLDEN = f"seed-999{generator.PNG_SUFFIX}"


def png_chunk(kind, data):
    return (struct.pack(">I", len(data)) + kind + data
            + struct.pack(">I", zlib.crc32(kind + data)))


def patch_rename(replacement):
    """Routes the generator's `os.rename` calls through `replacement`."""
    return mock.patch.object(generator.os, "rename", side_effect=replacement)


def rgba_header_chunk(width, height, header_tail=RGBA_IHDR_TAIL):
    return png_chunk(generator.PNG_HEADER_CHUNK, struct.pack(">II", width, height) + header_tail)


def rgba_png(width, height, brightness=0, pixel_rows=None, row_filter=NO_FILTER,
             header_tail=RGBA_IHDR_TAIL, bytes_per_pixel=RGBA_BYTES_PER_PIXEL):
    """A PNG of `width`×`height` pixels of one grey, by default 8-bit RGBA; its pixel data holds
    `pixel_rows` rows, by default `height`, each with filter type `row_filter` (a valid PNG)."""
    scanline = bytes([row_filter]) + bytes([brightness]) * (width * bytes_per_pixel)
    rows = height if pixel_rows is None else pixel_rows
    return (PNG_SIGNATURE
            + rgba_header_chunk(width, height, header_tail)
            + png_chunk(generator.PNG_DATA_CHUNK, zlib.compress(scanline * rows))
            + png_chunk(generator.PNG_END_CHUNK, b""))


PLAYED_PNG = rgba_png(PNG_WIDTH, ROWS[1])
# The file starts with the signature, then the IHDR chunk, which ends with its CRC.
# A zlib stream ends with its 4-byte Adler-32 checksum (RFC 1950, 2.2).
ZLIB_CHECKSUM_BYTES = 4
HEADER_END = len(PNG_SIGNATURE) + len(rgba_header_chunk(PNG_WIDTH, ROWS[1]))
HEADER_CRC_LAST_BYTE = HEADER_END - 1
END_CHUNK = png_chunk(generator.PNG_END_CHUNK, b"")
HEADER_DATA = PLAYED_PNG[len(PNG_SIGNATURE) + generator.PNG_CHUNK_HEAD.size:
                         HEADER_END - generator.PNG_CRC.size]
# A critical chunk type no decoder knows: an uppercase first letter (PNG spec 5.4).
UNKNOWN_CRITICAL_CHUNK = png_chunk(b"ABCD", b"x")
# sRGB with rendering intent 0, an ancillary chunk the chain PNGs carry.
ANCILLARY_TYPE = generator.PNG_COLOUR_SPACE_CHUNK
ANCILLARY_CHUNK = png_chunk(ANCILLARY_TYPE, bytes([0]))
# sBIT for 8-bit RGBA: 8 significant bits in each of the 4 channels (PNG sBIT).
RGBA_SIGNIFICANT_BITS = bytes([8] * RGBA_BYTES_PER_PIXEL)
# eXIf holding a big-endian TIFF header whose first IFD has no entries (PNG eXIf, TIFF 6.0 header).
EMPTY_BIG_ENDIAN_EXIF = b"MM\x00\x2a\x00\x00\x00\x08\x00\x00\x00\x00\x00\x00"


def played_pixel_data():
    """PLAYED_PNG's compressed pixel data: unfiltered rows of black transparent pixels."""
    return zlib.compress((bytes([NO_FILTER]) + bytes(PNG_WIDTH * RGBA_BYTES_PER_PIXEL)) * ROWS[1])


def split_data_chunks(between):
    """PLAYED_PNG with its one IDAT split in two, `between` placed between the halves."""
    data = played_pixel_data()
    half = len(data) // 2
    return (PLAYED_PNG[:HEADER_END] + png_chunk(generator.PNG_DATA_CHUNK, data[:half]) + between
            + png_chunk(generator.PNG_DATA_CHUNK, data[half:]) + END_CHUNK)


def played_png_without_zlib_end():
    """PLAYED_PNG whose pixel data stops before its zlib stream's checksum."""
    data = played_pixel_data()
    return (PLAYED_PNG[:HEADER_END]
            + png_chunk(generator.PNG_DATA_CHUNK, data[:-ZLIB_CHECKSUM_BYTES])
            + END_CHUNK)


WIDER_THAN_LIBPNG_ALLOWS = rgba_png(generator.PNG_MAX_SIDE + 1, 1)


def with_chunk_after_header(chunk):
    """PLAYED_PNG with `chunk` right after its IHDR."""
    return PLAYED_PNG[:HEADER_END] + chunk + PLAYED_PNG[HEADER_END:]


def with_chunk_before_end(chunk):
    """PLAYED_PNG with `chunk` between its IDAT and IEND."""
    return PLAYED_PNG[:-len(END_CHUNK)] + chunk + END_CHUNK


# APNG's animation chunks (PNG 3, the APNG chunks), which the decoder here does not read, at
# their sizes: animation control 8 bytes, frame control 26, frame data a sequence number and data.
ANIMATION_CONTROL = png_chunk(b"acTL", bytes(8))
FRAME_CONTROL = png_chunk(b"fcTL", bytes(26))
FRAME_DATA = png_chunk(b"fdAT", bytes(4) + zlib.compress(b""))

# PNGs whose every chunk passes its CRC that staging refuses: chunk types outside the allowlist,
# the spec's chunk rules (5.4, 5.6, 11.2.4) and zlib stream (10), libpng's side limit, and bytes
# after IEND, which libpng ignores.
REFUSED_LAYOUTS = {
    "IHDR twice": PLAYED_PNG[:HEADER_END] + PLAYED_PNG[len(PNG_SIGNATURE):],
    "unknown critical chunk": with_chunk_after_header(UNKNOWN_CRITICAL_CHUNK),
    "unknown ancillary chunk": with_chunk_after_header(png_chunk(b"quUx", b"x")),
    "APNG animation control": with_chunk_after_header(ANIMATION_CONTROL),
    "APNG frame control": with_chunk_after_header(FRAME_CONTROL),
    "APNG frame data": with_chunk_before_end(FRAME_DATA),
    # sRGB with its third letter lowercase: the reserved bit set (5.4).
    "reserved bit set": with_chunk_after_header(png_chunk(b"sRgB", bytes([0]))),
    "sRGB twice": with_chunk_after_header(ANCILLARY_CHUNK + ANCILLARY_CHUNK),
    "sRGB after the pixel data": with_chunk_before_end(ANCILLARY_CHUNK),
    "bytes after IEND": PLAYED_PNG + b"x",
    "IEND with data": PLAYED_PNG[:-len(END_CHUNK)] + png_chunk(generator.PNG_END_CHUNK, b"x"),
    # An allowed ancillary chunk holding IHDR's 13 bytes, so only the order tells them apart.
    "ancillary chunk before IHDR": PNG_SIGNATURE
    + png_chunk(ANCILLARY_TYPE, HEADER_DATA) + PLAYED_PNG[len(PNG_SIGNATURE):],
    "eXIf in IHDR's place": PNG_SIGNATURE + png_chunk(generator.PNG_EXIF_CHUNK, HEADER_DATA)
    + PLAYED_PNG[HEADER_END:],
    "chunk type with a digit": with_chunk_after_header(png_chunk(b"t3XT", b"x")),
    "IDATs split by another chunk": split_data_chunks(ANCILLARY_CHUNK),
    "zlib stream without its checksum": played_png_without_zlib_end(),
    "wider than libpng allows": WIDER_THAN_LIBPNG_ALLOWS,
}
PREVIOUS_PNG = rgba_png(PNG_WIDTH, ROWS[1], brightness=255)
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
        # The goldens sit alone in their parent, so a leftover of the replacement shows there.
        self.documents, self.frames, self.staging, self.goldens = (
            work / folder for folder in ("dumped", "frames", "staged", "fixtures/goldens"))
        for folder in (self.documents, self.frames, self.staging, self.goldens):
            folder.mkdir(parents=True)
        self.document = self.documents / f"{NAME}{generator.DOCUMENT_SUFFIX}"
        self.document.write_bytes(DOCUMENT_BYTES)
        self.document.with_suffix(generator.ROWS_SUFFIX).write_text(
            f"{ROWS[0]} {ROWS[1]} {PNG_WIDTH}\n", encoding=generator.TEXT_ENCODING)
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

    def write_frame(self, png):
        self.write_outcome(generator.PLAYED_OUTCOME)
        (self.frames / GOLDEN_FILE).write_bytes(png)

    def assert_refused_with_fixtures_unchanged(self, png):
        before = self.fixture_files()
        self.write_frame(png)

        refused = self.replace()

        self.assertEqual(list(refused), [NAME])
        self.assertEqual(self.fixture_files(), before)

    def stage_a_new_set(self):
        """Stages a played golden and a manifest, as `stage_goldens` leaves them."""
        (self.staging / GOLDEN_FILE).write_bytes(PLAYED_PNG)
        (self.staging / generator.MANIFEST).write_text("a new manifest",
                                                       encoding=generator.TEXT_ENCODING)

    def sets_beside_the_fixtures(self):
        """Every folder of files beside the fixtures (a set kept or moved aside), as name → bytes."""
        folders = [path for path in self.goldens.parent.rglob("*") if path.is_dir()]
        return [{file.name: file.read_bytes() for file in folder.iterdir()}
                for folder in folders if all(map(Path.is_file, folder.iterdir()))]

    def entries_beside_the_fixtures(self):
        return {path.name for path in self.goldens.parent.iterdir()}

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

    def test_a_played_document_without_its_png_is_refused(self):
        before = self.fixture_files()
        self.write_outcome(generator.PLAYED_OUTCOME)
        (self.frames / GOLDEN_FILE).unlink()

        refused = self.replace()

        self.assertEqual(list(refused), [NAME])
        self.assertEqual(self.fixture_files(), before)

    def test_an_outcome_line_cut_before_its_outcome_is_refused(self):
        before = self.fixture_files()
        (self.frames / generator.OUTCOMES).write_text(f"{NAME}\n", encoding=generator.TEXT_ENCODING)

        refused = self.replace()

        self.assertEqual(list(refused), [NAME])
        self.assertEqual(self.fixture_files(), before)

    def test_an_empty_png_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(b"")

    def test_a_file_without_the_png_signature_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(
            bytes(len(PNG_SIGNATURE)) + PLAYED_PNG[len(PNG_SIGNATURE):])

    def test_a_png_whose_header_fails_its_crc_is_refused(self):
        corrupted = bytearray(PLAYED_PNG)
        corrupted[HEADER_CRC_LAST_BYTE] ^= 1
        self.assert_refused_with_fixtures_unchanged(bytes(corrupted))

    def test_a_png_whose_header_is_too_short_is_refused(self):
        short_header = png_chunk(generator.PNG_HEADER_CHUNK, struct.pack(">II", PNG_WIDTH, ROWS[1]))
        header_end = len(PNG_SIGNATURE) + len(rgba_header_chunk(PNG_WIDTH, ROWS[1]))
        self.assert_refused_with_fixtures_unchanged(
            PNG_SIGNATURE + short_header + PLAYED_PNG[header_end:])

    def test_a_png_zero_pixels_wide_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(rgba_png(0, ROWS[1]))

    def test_a_png_cut_inside_its_last_chunk_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(PLAYED_PNG[:-1])

    def test_a_png_cut_before_its_end_chunk_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(PLAYED_PNG[:-len(png_chunk(generator.PNG_END_CHUNK, b""))])

    def test_a_png_whose_pixels_are_cut_short_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(
            rgba_png(PNG_WIDTH, ROWS[1], pixel_rows=ROWS[1] - 1))

    def test_a_png_of_another_height_than_the_kept_rows_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(rgba_png(PNG_WIDTH, ROWS[1] + 1))

    def test_a_png_of_another_width_than_the_document_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(rgba_png(PNG_WIDTH + 1, ROWS[1]))

    def test_a_png_with_an_undefined_row_filter_is_refused(self):
        self.assert_refused_with_fixtures_unchanged(
            rgba_png(PNG_WIDTH, ROWS[1], row_filter=UNDEFINED_ROW_FILTER))

    def test_a_png_this_check_does_not_decode_is_refused(self):
        for case, (header_tail, bytes_per_pixel) in UNDECODED_HEADERS.items():
            with self.subTest(case):
                self.assert_refused_with_fixtures_unchanged(rgba_png(
                    PNG_WIDTH, ROWS[1], header_tail=header_tail, bytes_per_pixel=bytes_per_pixel))

    def test_a_png_of_a_refused_layout_is_refused(self):
        for case, png in REFUSED_LAYOUTS.items():
            with self.subTest(case):
                self.assert_refused_with_fixtures_unchanged(png)

    def test_a_png_with_split_consecutive_data_and_an_ancillary_chunk_is_accepted(self):
        png = split_data_chunks(between=b"")
        png = png[:HEADER_END] + ANCILLARY_CHUNK + png[HEADER_END:]

        self.assertIsNone(generator.png_problem(png, PNG_WIDTH, ROWS[1]))

    def test_a_png_with_srgb_sbit_and_exif_is_accepted(self):
        chain_png_chunks = (ANCILLARY_CHUNK,
                            png_chunk(generator.PNG_SIGNIFICANT_BITS_CHUNK, RGBA_SIGNIFICANT_BITS),
                            png_chunk(generator.PNG_EXIF_CHUNK, EMPTY_BIG_ENDIAN_EXIF))

        png = with_chunk_after_header(b"".join(chain_png_chunks))

        self.assertIsNone(generator.png_problem(png, PNG_WIDTH, ROWS[1]))

    # The staging case above is refused by the document width as well; this checks the limit.
    def test_a_png_wider_than_libpng_allows_does_not_decode(self):
        with self.assertRaises(generator.UndecodablePng):
            generator.decoded_png_size(WIDER_THAN_LIBPNG_ALLOWS)

    def test_the_replacement_keeps_files_the_generator_does_not_write_and_drops_stale_goldens(self):
        (self.goldens / KEPT_FILE).write_bytes(KEPT_BYTES)
        (self.goldens / STALE_GOLDEN).write_bytes(PREVIOUS_PNG)
        self.stage_a_new_set()

        generator.swap_into_fixtures(self.staging, self.goldens)

        self.assertEqual(set(self.fixture_files()), {GOLDEN_FILE, generator.MANIFEST, KEPT_FILE})
        self.assertEqual((self.goldens / KEPT_FILE).read_bytes(), KEPT_BYTES)
        self.assertEqual(self.entries_beside_the_fixtures(), {self.goldens.name})

    def test_the_replacement_keeps_the_fixtures_directory_mode(self):
        mode = 0o750
        self.goldens.chmod(mode)
        self.stage_a_new_set()

        generator.swap_into_fixtures(self.staging, self.goldens)

        self.assertEqual(self.goldens.stat().st_mode & 0o777, mode)

    def test_a_disk_full_while_copying_leaves_every_fixture_unchanged(self):
        before = self.fixture_files()
        self.stage_a_new_set()

        with mock.patch.object(generator.shutil, "copy2", side_effect=DISK_FULL):
            with self.assertRaises(OSError):
                generator.swap_into_fixtures(self.staging, self.goldens)

        self.assertEqual(self.fixture_files(), before)
        self.assertEqual(self.entries_beside_the_fixtures(), {self.goldens.name})

    def test_a_failed_rename_into_place_restores_the_previous_goldens(self):
        before = self.fixture_files()
        self.stage_a_new_set()
        rename = generator.os.rename
        renames_onto_the_fixtures = []

        def fail_the_first_rename_onto_the_fixtures(source, target):
            if Path(target) == self.goldens:
                renames_onto_the_fixtures.append(source)
                if len(renames_onto_the_fixtures) == 1:
                    raise DISK_FULL
            rename(source, target)

        with patch_rename(fail_the_first_rename_onto_the_fixtures):
            with self.assertRaises(OSError):
                generator.swap_into_fixtures(self.staging, self.goldens)

        self.assertEqual(self.fixture_files(), before)
        self.assertEqual(self.entries_beside_the_fixtures(), {self.goldens.name})

    def test_a_failed_restore_leaves_the_previous_goldens_beside_the_fixtures(self):
        before = self.fixture_files()
        self.stage_a_new_set()
        rename = generator.os.rename

        def fail_every_rename_onto_the_fixtures(source, target):
            if Path(target) == self.goldens:
                raise DISK_FULL
            rename(source, target)

        with patch_rename(fail_every_rename_onto_the_fixtures):
            with self.assertRaises(OSError):
                generator.swap_into_fixtures(self.staging, self.goldens)

        self.assertIn(before, self.sets_beside_the_fixtures())

    def test_a_set_another_process_installs_during_the_swap_leaves_the_previous_one_beside_it(self):
        before = self.fixture_files()
        self.stage_a_new_set()
        rename = generator.os.rename

        def another_process_installs_after_the_previous_set_moves_aside(source, target):
            rename(source, target)
            if Path(source) == self.goldens:
                self.goldens.mkdir()
                (self.goldens / OTHER_SET_FILE).write_bytes(PLAYED_PNG)

        with patch_rename(another_process_installs_after_the_previous_set_moves_aside):
            with self.assertRaises(OSError):
                generator.swap_into_fixtures(self.staging, self.goldens)

        self.assertIn(before, self.sets_beside_the_fixtures())


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    unittest.main()
