#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerUIKitTests/Fixtures/androidx-chain-goldens with AndroidX's
View player.

Steps, each judged by exit code:
1. `swift test` writes every cell of NativeModifierChainGeneratorTests (seeded modifier chains and
   the fixed cells) to a directory: `<name>.rc`, and `<name>.rows`, the first row and the row
   count of the frame its golden keeps, and the document's width.
2. remote-core, remote-player-core and remote-player-view are exported from an AndroidX checkout at
   a pinned revision with `git archive` (the checkout is not modified).
3. view-player/ compiles their main sources as one Android library; its androidTest
   ModifierChainViewCapture plays each document in RemoteComposePlayer at density 1 on the given
   device, draws it into a software Canvas and writes a PNG.
4. Only when every document played and its PNG is whole, decodable, as wide as the document and
   as high as its kept rows are the PNGs swapped into the fixtures, by renaming a complete new
   set into place, which leaves the previous set whole when a step raises (a killed process, or
   a set another process installed meanwhile, leaves it beside the fixtures in
   `.<goldens>-swap-*`); a player that disabled itself (AndroidX paints an error frame then)
   reports an error. The manifest records each document's SHA-256 and kept rows, which the Swift tests
   compare with today's documents, the hash of its PNG, so a PNG of another cell is refused, and,
   for provenance only, the revision and the device's build fingerprint (the frames depend on its
   Skia).

The names this script shares with the Swift tests and the Kotlin capture (file suffixes, the
dump test, Gradle properties, outcome words, manifest fields) come from
Fixtures/androidx-chain-names.json: this script and view-player's Gradle build read it, and the
build passes the capture its names as instrumentation arguments.

Usage: scripts/modifier-chain-androidx-goldens/generate_goldens.py
    --androidx ~/AndroidStudioProjects/androidx --serial emulator-5604
Needs ANDROID_HOME and a booted device (the goldens in git come from the API 35 arm64 emulator).
"""

import argparse
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

ANDROIDX_REVISION = "eea249910d72"
REPOSITORY = Path(__file__).resolve().parents[2]
FIXTURES = REPOSITORY / "Tests/RcNativePlayerUIKitTests/Fixtures"
TEXT_ENCODING = "utf-8"
NAMES_FILE = FIXTURES / "androidx-chain-names.json"
NAMES = json.loads(NAMES_FILE.read_text(encoding=TEXT_ENCODING))
FIELDS = NAMES["manifestFields"]
GOLDENS = FIXTURES / NAMES["goldensDirectory"]
PLAYER_MODULES = [f"{NAMES['playerModuleDirectory']}/{module}"
                  for module in NAMES["playerModules"]]
VIEW_PLAYER = Path(__file__).resolve().parent / "view-player"
# Where AGP leaves the files the androidTest writes to `additionalTestOutputDir`, one directory
# per device.
CAPTURE_OUTPUT = VIEW_PLAYER / "build/outputs/connected_android_test_additional_output"
ANDROID_HOME_VARIABLE = "ANDROID_HOME"  # lint-ok: R13 the Android SDK's own variable
NATIVE_ONLY_VARIABLE = "RC_COMPOSE_PLAYER_NATIVE_ONLY"  # lint-ok: R13 read by Package.swift
DOCUMENT_SUFFIX = NAMES["documentSuffix"]
ROWS_SUFFIX = NAMES["rowsSuffix"]
PNG_SUFFIX = NAMES["pngSuffix"]
OUTCOMES = NAMES["outcomes"]
PLAYED_OUTCOME = NAMES["playedOutcome"]
MANIFEST = NAMES["manifest"]
# The PNG format, https://www.w3.org/TR/png-3/: the file signature (5.2), a chunk's length and
# type fields and CRC (5.3), and the channels of each colour type (Table 8).
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PNG_HEADER_CHUNK, PNG_DATA_CHUNK, PNG_END_CHUNK = b"IHDR", b"IDAT", b"IEND"
# The ancillary chunks the chain PNGs carry (2026-12-16): sRGB and sBIT in the AndroidX goldens,
# sRGB and eXIf in the frames CGImageDestination writes. An allowlist: any other type (APNG's
# animation chunks change what a decoder shows) is refused until added here on purpose.
PNG_COLOUR_SPACE_CHUNK, PNG_SIGNIFICANT_BITS_CHUNK, PNG_EXIF_CHUNK = b"sRGB", b"sBIT", b"eXIf"
PNG_ANCILLARY_CHUNKS = (PNG_COLOUR_SPACE_CHUNK, PNG_SIGNIFICANT_BITS_CHUNK, PNG_EXIF_CHUNK)
PNG_CHUNK_HEAD = struct.Struct(">I4s")
PNG_CRC = struct.Struct(">I")
PNG_HEADER = struct.Struct(">IIBBBBB")
# Channels per colour type, without palette (3); the captures and frames are 8-bit RGBA.
PNG_CHANNELS = {0: 1, 2: 3, 4: 2, 6: 4}
PNG_BIT_DEPTHS = {8, 16}
BITS_PER_BYTE = 8
UNCHANGED = "fixtures left unchanged"
# libpng's default USER_WIDTH_MAX and USER_HEIGHT_MAX (scripts/pnglibconf.dfa): it refuses a
# larger side although the spec allows 2**31 - 1 (11.2.1).
PNG_MAX_SIDE = 1_000_000
# The row filter types a decoder knows (https://www.w3.org/TR/png-3/#9Filter-types).
PNG_ROW_FILTERS = set(range(5))


def run(command, **kwargs):
    print("+", " ".join(str(part) for part in command), flush=True)
    return subprocess.run(command, check=True, **kwargs)


def output_of(command, **kwargs):
    """`command`'s stdout; its stderr reaches the terminal, so a failure shows its reason."""
    return run(command, stdout=subprocess.PIPE, **kwargs).stdout


def export_player(androidx, target):
    """Writes the three player modules' sources at ANDROIDX_REVISION under `target`."""
    target.mkdir()
    archive = output_of(["git", "-C", str(androidx), "archive", ANDROIDX_REVISION, *PLAYER_MODULES])
    run(["tar", "-x", "-C", str(target)], input=archive)


def capture(player_sources, assets, serial):
    """Runs the View-player capture on `serial`; returns the directory holding its PNGs."""
    shutil.rmtree(CAPTURE_OUTPUT, ignore_errors=True)
    run([str(REPOSITORY / "gradlew"), "--quiet",
         f"-P{NAMES['androidxSourcesProperty']}={player_sources}",
         f"-P{NAMES['documentsProperty']}={assets}", "connectedDebugAndroidTest"],
        cwd=VIEW_PLAYER, env={**os.environ, "ANDROID_SERIAL": serial})
    device_outputs = list(CAPTURE_OUTPUT.glob(f"*/connected/*/{OUTCOMES}"))
    if len(device_outputs) != 1:
        sys.exit(f"expected one device's {OUTCOMES} under {CAPTURE_OUTPUT}, found {device_outputs}")
    return device_outputs[0].parent


def device_fingerprint(serial):
    adb = Path(os.environ[ANDROID_HOME_VARIABLE]) / "platform-tools/adb"
    return output_of([str(adb), "-s", serial, "shell", "getprop", "ro.build.fingerprint"],
                     text=True).strip()


def stage_goldens(documents, frames, fingerprint, staging):
    """Copies the played frames and the manifest into `staging`; returns the refused names and
    their outcomes."""
    outcome_lines = (frames / OUTCOMES).read_text(encoding=TEXT_ENCODING).splitlines()
    outcomes = {name: outcome for name, _, outcome in
                (line.partition(" ") for line in outcome_lines) if name}
    entries = {}
    refused = {}
    for document in documents:
        name = document.stem
        outcome = outcomes.get(name) or "error not played"
        if outcome != PLAYED_OUTCOME:
            refused[name] = outcome
            continue
        crop = document.with_suffix(ROWS_SUFFIX).read_text(encoding=TEXT_ENCODING).split()
        row_offset, row_count, width = (int(crop_field) for crop_field in crop)
        golden = f"{name}{PNG_SUFFIX}"
        captured = frames / golden
        png = captured.read_bytes() if captured.is_file() else b""
        problem = png_problem(png, width, row_count)
        if problem:
            refused[name] = f"error {problem}"
            continue
        (staging / golden).write_bytes(png)
        entries[name] = {FIELDS["sha256"]: hashlib.sha256(document.read_bytes()).hexdigest(),
                         FIELDS["pngSha256"]: hashlib.sha256(png).hexdigest(),
                         FIELDS["rowOffset"]: row_offset, FIELDS["rowCount"]: row_count}
    manifest = {FIELDS["androidxRevision"]: ANDROIDX_REVISION,
                "device": fingerprint,
                "generator": str(Path(__file__).resolve().relative_to(REPOSITORY)),
                FIELDS["documents"]: entries}
    (staging / MANIFEST).write_text(json.dumps(manifest, indent=1, sort_keys=True) + "\n",
                                   encoding=TEXT_ENCODING)
    print(f"{len(documents)} documents, {len(refused)} refused by the View player: {refused}")
    return refused


class UndecodablePng(ValueError):
    """Why a PNG is not one this script decodes."""


def png_chunks(png):
    """`png`'s chunks as (type, data), from the first to IEND, each whole and passing its CRC."""
    if not png.startswith(PNG_SIGNATURE):
        raise UndecodablePng("no PNG signature")
    position = len(PNG_SIGNATURE)
    chunks = []
    while not chunks or chunks[-1][0] != PNG_END_CHUNK:
        if position + PNG_CHUNK_HEAD.size > len(png):
            raise UndecodablePng("PNG cut short before its IEND chunk")
        length, kind = PNG_CHUNK_HEAD.unpack_from(png, position)
        data_start = position + PNG_CHUNK_HEAD.size
        data_end = data_start + length
        if data_end + PNG_CRC.size > len(png):
            raise UndecodablePng(f"PNG cut short in its {kind!r} chunk")
        data = png[data_start:data_end]
        if zlib.crc32(kind + data) != PNG_CRC.unpack_from(png, data_end)[0]:
            raise UndecodablePng(f"PNG {kind!r} chunk fails its CRC")
        chunks.append((kind, data))
        position = data_end + PNG_CRC.size
    if chunks[-1][1]:
        raise UndecodablePng("PNG IEND chunk with data")
    if position != len(png):
        raise UndecodablePng(f"PNG with {len(png) - position} bytes after its IEND chunk")
    return chunks


def decoded_png_size(png):
    """The width and height of `png` decoded by the PNG spec's rules, or raises UndecodablePng;
    only non-interlaced greyscale and truecolour, with or without alpha, at 8 or 16 bits and
    without PLTE, are decoded here.

    Rows are not unfiltered: every filter type 0-4 is defined for any bytes (9.2), so a row of
    the right length and a known type always unfilters."""
    chunks = png_chunks(png)
    kinds = [kind for kind, _ in chunks]
    middle = kinds[1:-1]
    first_data = middle.index(PNG_DATA_CHUNK) if PNG_DATA_CHUNK in middle else len(middle)
    ancillary_kinds, data_kinds = middle[:first_data], middle[first_data:]
    # IHDR, each allowed ancillary chunk at most once, the IDATs, IEND (5.6); an allowlist, so
    # APNG chunks, PLTE and any unknown or reserved-bit type (5.4) are refused.
    in_order = (kinds[0] == PNG_HEADER_CHUNK and set(data_kinds) == {PNG_DATA_CHUNK}
                and all(kind in PNG_ANCILLARY_CHUNKS for kind in ancillary_kinds)
                and len(set(ancillary_kinds)) == len(ancillary_kinds))
    if not in_order:
        raise UndecodablePng(f"PNG chunks {kinds}, not IHDR, each of {PNG_ANCILLARY_CHUNKS} at "
                             "most once, consecutive IDATs and IEND")
    header = chunks[0][1]
    if len(header) != PNG_HEADER.size:
        raise UndecodablePng(f"PNG IHDR of {len(header)} bytes, {PNG_HEADER.size} expected")
    (png_width, png_height, bit_depth, colour_type, compression, filter_method,
     interlace) = PNG_HEADER.unpack(header)
    if not (0 < png_width <= PNG_MAX_SIDE and 0 < png_height <= PNG_MAX_SIDE):
        raise UndecodablePng(f"PNG of {png_width}×{png_height} pixels")
    # Compression, filter and interlace method 0 are the only ones decoded here.
    decoded_here = (colour_type in PNG_CHANNELS and bit_depth in PNG_BIT_DEPTHS
                    and not (compression or filter_method or interlace))
    if not decoded_here:
        raise UndecodablePng(f"PNG colour type {colour_type} at bit depth {bit_depth}, methods "
                             f"{compression}/{filter_method}/{interlace}: not decoded here")
    bits_per_row = png_width * PNG_CHANNELS[colour_type] * bit_depth
    # Each row is one filter-type byte, then its pixels rounded up to whole bytes.
    row_bytes = 1 + -(-bits_per_row // BITS_PER_BYTE)
    expected_length = png_height * row_bytes
    inflater = zlib.decompressobj()
    try:
        # One byte past the rows is enough to tell too much data, without inflating all of it.
        pixel_data = b"".join(data for kind, data in chunks if kind == PNG_DATA_CHUNK)
        pixels = inflater.decompress(pixel_data, expected_length + 1)
    except zlib.error as error:
        raise UndecodablePng(f"PNG pixel data does not inflate: {error}") from error
    if len(pixels) != expected_length:
        raise UndecodablePng(f"PNG pixel data of {len(pixels)} bytes, {expected_length} expected")
    if not inflater.eof or inflater.unused_data:
        raise UndecodablePng("PNG pixel data is not one whole zlib stream")
    undefined_filters = set(pixels[::row_bytes]) - PNG_ROW_FILTERS
    if undefined_filters:
        raise UndecodablePng(f"PNG rows with undefined filter types {undefined_filters}")
    return png_width, png_height


def png_problem(png, width=None, height=None):
    """Why `png` is not a decodable PNG of `width`×`height` pixels (any size when None), or None:
    the capture's outcome alone does not prove that its file holds the frame (an empty file once
    passed as `ok`)."""
    try:
        png_width, png_height = decoded_png_size(png)
    except UndecodablePng as refusal:
        return str(refusal)
    if width is not None and png_width != width:
        return f"PNG {png_width} pixels wide, the document is {width}"
    if height is not None and png_height != height:
        return f"PNG {png_height} pixels high, the cell keeps {height} rows"
    return None


def replace_goldens(documents, frames, fingerprint, staging):
    """Stages every played frame, then swaps them into the fixtures only when no document was
    refused; returns the refused names and their outcomes."""
    refused = stage_goldens(documents, frames, fingerprint, staging)
    if refused:
        print(f"{UNCHANGED}: {GOLDENS}")
    else:
        swap_into_fixtures(staging, GOLDENS)
    return refused


def swap_into_fixtures(staging, target):
    """Replaces the PNGs and manifest of the fixtures directory `target` with `staging`'s, keeping
    every other file in it. The new set is built beside `target` and renamed into place, so a
    failure leaves the previous set whole."""
    target.parent.mkdir(parents=True, exist_ok=True)
    # On the fixtures' volume, so both renames below stay within one file system.
    swap = Path(tempfile.mkdtemp(prefix=f".{target.name}-swap-", dir=target.parent))
    replacement, previous = swap / "new", swap / "previous"
    # The previous set is deleted only once the new set is in place or the previous set is back.
    installed = False
    try:
        replacement.mkdir()
        had_previous_set = target.exists()
        if had_previous_set:
            shutil.copymode(target, replacement)
            for kept in target.iterdir():
                if kept.suffix != PNG_SUFFIX and kept.name != MANIFEST:
                    shutil.copy2(kept, replacement / kept.name)
        for staged in staging.iterdir():
            shutil.copy2(staged, replacement / staged.name)
        if had_previous_set:
            os.rename(target, previous)
        try:
            os.rename(replacement, target)
        except OSError:
            if had_previous_set:
                os.rename(previous, target)
            raise
        installed = True
    finally:
        if installed or not previous.exists():
            shutil.rmtree(swap)
        else:
            print(f"the previous set could not be put back; it is in {previous}",
                  file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--androidx", type=Path, required=True, help="an AndroidX git checkout")
    parser.add_argument("--serial", required=True, help="the adb serial of a booted device")
    arguments = parser.parse_args()
    if ANDROID_HOME_VARIABLE not in os.environ:
        sys.exit(f"set {ANDROID_HOME_VARIABLE} to the Android SDK; {UNCHANGED}")
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        documents = work / "cells"
        run(["swift", "test", "--filter", NAMES["dumpTest"]],  # lint-ok: R13 swift CLI flag
            cwd=REPOSITORY,
            env={**os.environ, NAMES["documentsVariable"]: str(documents),
                 NATIVE_ONLY_VARIABLE: "1"})
        dumped = sorted(documents.glob(f"*{DOCUMENT_SUFFIX}"))  # lint-ok: R15 manifest order
        if not dumped:
            sys.exit(f"{NAMES['dumpTest']} wrote no document to {documents}; "
                     f"{UNCHANGED}")
        assets = work / "assets"
        assets.mkdir()
        for played in [*dumped, *documents.glob(f"*{ROWS_SUFFIX}")]:
            shutil.copyfile(played, assets / played.name)
        player_sources = work / "androidx"
        export_player(arguments.androidx.expanduser(), player_sources)
        frames = capture(player_sources, assets, arguments.serial)
        staging = work / "goldens"
        staging.mkdir()
        refused = replace_goldens(dumped, frames, device_fingerprint(arguments.serial), staging)
    return 1 if refused else 0


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
