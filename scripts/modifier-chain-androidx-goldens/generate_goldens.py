#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerUIKitTests/Fixtures/androidx-chain-goldens with AndroidX's
View player.

Steps, each judged by exit code:
1. `swift test` writes every cell of NativeModifierChainGeneratorTests (seeded modifier chains and
   the fixed cells) to a directory: `<name>.rc`, and `<name>.rows`, the first row and the row
   count of the frame its golden keeps.
2. remote-core, remote-player-core and remote-player-view are exported from an AndroidX checkout at
   a pinned revision with `git archive` (the checkout is not modified).
3. view-player/ compiles their main sources as one Android library; its androidTest
   ModifierChainViewCapture plays each document in RemoteComposePlayer at density 1 on the given
   device, draws it into a software Canvas and writes a PNG.
4. Only when every document played are the PNGs swapped into the fixtures; a player that disabled
   itself (AndroidX paints an error frame then) reports an error. The manifest records each
   document's SHA-256 and kept rows, which the Swift tests compare with today's documents, the
   hash of its PNG, so a PNG of another cell is refused, and, for provenance only, the revision
   and the device's build fingerprint (the frames depend on its Skia).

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
import subprocess
import sys
import tempfile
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
    outcomes = dict(line.split(" ", 1) for line in outcome_lines if line.strip())
    entries = {}
    refused = {}
    for document in documents:
        name = document.stem
        outcome = outcomes.get(name, "error not played")
        if outcome != PLAYED_OUTCOME:
            refused[name] = outcome
            continue
        row_offset, row_count = (int(rows_field) for rows_field in
                                 document.with_suffix(ROWS_SUFFIX).read_text(encoding=TEXT_ENCODING).split())
        golden = f"{name}{PNG_SUFFIX}"
        shutil.copyfile(frames / golden, staging / golden)
        png = (staging / golden).read_bytes()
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


def replace_goldens(documents, frames, fingerprint, staging):
    """Stages every played frame, then swaps them into the fixtures only when no document was
    refused; returns the refused names and their outcomes."""
    refused = stage_goldens(documents, frames, fingerprint, staging)
    if refused:
        print(f"fixtures left unchanged: {GOLDENS}")
    else:
        swap_into_fixtures(staging)
    return refused


def swap_into_fixtures(staging):
    GOLDENS.mkdir(parents=True, exist_ok=True)
    for stale in [*GOLDENS.glob(f"*{PNG_SUFFIX}"), GOLDENS / MANIFEST]:
        stale.unlink(missing_ok=True)
    for staged in staging.iterdir():
        shutil.move(staged, GOLDENS / staged.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--androidx", type=Path, required=True, help="an AndroidX git checkout")
    parser.add_argument("--serial", required=True, help="the adb serial of a booted device")
    arguments = parser.parse_args()
    if ANDROID_HOME_VARIABLE not in os.environ:
        sys.exit(f"set {ANDROID_HOME_VARIABLE} to the Android SDK; fixtures left unchanged")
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
                     "fixtures left unchanged")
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
