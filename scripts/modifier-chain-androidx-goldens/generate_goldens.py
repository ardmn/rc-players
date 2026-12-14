#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerUIKitTests/Fixtures/androidx-chain-goldens from real AndroidX remote-core.

Steps, each judged by exit code:
1. `swift test` writes every cell of NativeModifierChainGeneratorTests (seeded modifier chains and
   the fixed cells) to a directory.
2. remote-core's main sources and its test utilities (HeadlessRemoteContext,
   SoftwareRasterPaintContext) are exported from an AndroidX checkout at a pinned revision with
   `git archive` (the checkout is not modified) and compiled with javac, with
   ModifierChainGoldenProbe, whose Java2D paint context follows AndroidPaintContext.
3. The probe plays every document at density 1 in a view of its declared size and writes a PNG;
   manifest.json records the revision and each document's SHA-256, so a test notices a stale
   golden.

Usage: scripts/modifier-chain-androidx-goldens/generate_goldens.py --androidx ~/AndroidStudioProjects/androidx
Needs JDK 17+ and the two annotation jars remote-core compiles against (found in the Gradle cache
or downloaded from Maven Central).
"""

import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

ANDROIDX_REVISION = "eea249910d72"
REMOTE_CORE = "compose/remote/remote-core"
TEST_UTILITIES = [
    "src/test/java/androidx/compose/remote/core/testing/HeadlessRemoteContext.java",
    "src/test/java/androidx/compose/remote/core/testing/SoftwareRasterPaintContext.java",
]
# (group path, artifact, version) remote-core's main sources import.
COMPILE_JARS = [
    ("org/jspecify", "jspecify", "1.0.0"),
    ("androidx/annotation", "annotation-jvm", "1.9.1"),
]
MAVEN_CENTRAL = "https://repo1.maven.org/maven2"
GOOGLE_MAVEN = "https://dl.google.com/dl/android/maven2"
REPOSITORY = Path(__file__).resolve().parents[2]
GOLDENS = REPOSITORY / "Tests/RcNativePlayerUIKitTests/Fixtures/androidx-chain-goldens"
PROBE = Path(__file__).resolve().parent / "ModifierChainGoldenProbe.java"
PROBE_CLASS = "androidx.compose.remote.core.testing.ModifierChainGoldenProbe"
DOCUMENTS_VARIABLE = "RC_CHAIN_ANDROIDX_DOCUMENTS"
DUMP_TEST = "NativeModifierChainGeneratorTests/writeDocumentsForTheGoldenGenerator"
NATIVE_ONLY_VARIABLE = "RC_COMPOSE_PLAYER_NATIVE_ONLY"  # lint-ok: R13 the variable Package.swift reads
ANDROIDX_GROUP = "androidx"
ROWS_SUFFIX = ".rows"
PNG_SUFFIX = ".png"  # the probe's frames and the goldens: `<name>.png`
MANIFEST = "manifest.json"  # lint-ok: R13 the file name ChainGoldenManifest reads in Swift
# Manifest keys ChainGoldenManifest decodes.
DOCUMENTS_KEY = "documents"
ERROR_KEY = "error"


def run(command, **kwargs):
    print("+", " ".join(str(part) for part in command), flush=True)
    return subprocess.run(command, check=True, **kwargs)


def compile_jar(work, group, artifact, version):
    name = f"{artifact}-{version}.jar"
    cache = Path.home() / ".gradle/caches/modules-2/files-2.1" / group.replace("/", ".") / artifact / version
    cached = sorted(cache.glob(f"*/{name}"))  # lint-ok: R15 any cached copy; one or two entries
    if cached:
        return cached[0]
    target = work / name
    repository = GOOGLE_MAVEN if group.startswith(ANDROIDX_GROUP) else MAVEN_CENTRAL
    urllib.request.urlretrieve(f"{repository}/{group}/{artifact}/{version}/{name}", target)
    return target


def build_probe(androidx, work):
    """Compiles remote-core at ANDROIDX_REVISION and the probe; returns the classpath."""
    sources = work / ANDROIDX_GROUP
    sources.mkdir()
    archive = subprocess.run(
        ["git", "-C", str(androidx), "archive", ANDROIDX_REVISION, REMOTE_CORE],
        check=True, capture_output=True).stdout
    run(["tar", "-x", "-C", str(sources)], input=archive)
    core = sources / REMOTE_CORE
    jars = [str(compile_jar(work, *coordinates)) for coordinates in COMPILE_JARS]
    java_files = (core / "src/main/java").rglob("*.java")
    main_sources = sorted(str(path) for path in java_files)  # lint-ok: R15 stable order, ~600 files
    source_list = work / "sources.txt"
    source_list.write_text("\n".join(main_sources
                                     + [str(core / path) for path in TEST_UTILITIES]
                                     + [str(PROBE)]))
    classes = work / "classes"
    run(["javac", "-nowarn", "-proc:none", "-encoding", "UTF-8", "-d", str(classes),
         "-cp", os.pathsep.join(jars), f"@{source_list}"])
    return os.pathsep.join([str(classes)] + jars)


def write_goldens(documents, frames, outcome_lines):
    """Moves the frames into GOLDENS and writes the manifest; returns the refused cell names."""
    outcomes = dict(line.split(" ", 1) for line in outcome_lines.splitlines() if line.strip())
    GOLDENS.mkdir(parents=True, exist_ok=True)
    for stale in GOLDENS.glob(f"*{PNG_SUFFIX}"):
        stale.unlink()
    entries = {}
    for document in sorted(documents.glob("*.rc")):  # lint-ok: R15 a stable manifest order
        name = document.stem
        outcome = outcomes.get(name, "error not played")
        rows = documents / f"{name}{ROWS_SUFFIX}"
        row_offset = int(rows.read_text().split()[0]) if rows.exists() else 0
        entry = {"sha256": hashlib.sha256(document.read_bytes()).hexdigest(), "rowOffset": row_offset}
        if outcome == "ok":
            png = f"{name}{PNG_SUFFIX}"
            (frames / png).replace(GOLDENS / png)
        else:
            entry[ERROR_KEY] = outcome
        entries[name] = entry
    manifest = {"androidxRevision": ANDROIDX_REVISION,
                "generator": str(Path(__file__).resolve().relative_to(REPOSITORY)),
                DOCUMENTS_KEY: entries}
    (GOLDENS / MANIFEST).write_text(json.dumps(manifest, indent=1, sort_keys=True) + "\n")
    refused = [name for name, entry in entries.items() if ERROR_KEY in entry]
    print(f"{len(entries)} documents, {len(refused)} refused by remote-core: {refused}")
    return refused


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--androidx", type=Path, required=True, help="an AndroidX git checkout")
    arguments = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        documents = work / "cells"
        run(["swift", "test", "--filter", DUMP_TEST], cwd=REPOSITORY,  # lint-ok: R13 a swift CLI flag
            env={**os.environ, DOCUMENTS_VARIABLE: str(documents), NATIVE_ONLY_VARIABLE: "1"})
        classpath = build_probe(arguments.androidx.expanduser(), work)
        frames = work / "frames"
        outcomes = work / "outcomes.txt"
        run(["java", "-Djava.awt.headless=true", "-cp", classpath, PROBE_CLASS,
             str(documents), str(frames), str(outcomes)])
        refused = write_goldens(documents, frames, outcomes.read_text(encoding="utf-8"))
    return 1 if refused else 0


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
