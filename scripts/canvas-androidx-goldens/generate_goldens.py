#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerCoreTests/Fixtures/androidx-goldens from real AndroidX remote-core.

Steps, each judged by exit code:
1. `swift test` writes every cell of CanvasWireOrderMatrix (document + host events) to a
   directory.
2. remote-core's main sources and its test utilities (HeadlessRemoteContext,
   SoftwareRasterPaintContext) are exported from an AndroidX checkout at a pinned revision with
   `git archive` (the checkout is not modified) and compiled with javac, with CanvasGoldenProbe.
   One patch is applied first, matrix-expression-frame-clock.patch: MatrixExpression stamps its
   matrix id with System.nanoTime(), which makes a matrix product follow wall time; the patch reads
   the probe's 60 fps frame clock instead, so the goldens are "AndroidX at an ideal 60 fps".
   The load stamps one frame before frame 1, as a device's first draw follows setDocument. A
   60 fps device model (load 20 ms before frame 1) draws every golden at each uptime measured:
   10 s, 1 min, 10 min, 1 h, 10 h, 30 h (the float stamp's step is at most 8.4 ms there). At
   100 h two frames share a stamp and 4 cells, known-issue cause `t`, differ.
3. The probe plays every document twice; the generator fails if the two runs differ. The goldens
   are written, one JSON file per writer kind, with the revision, the patch and each document's
   bytes (so a test can tell when a document changed).

Usage: scripts/canvas-androidx-goldens/generate_goldens.py --androidx ~/AndroidStudioProjects/androidx
Needs JDK 17+ and the two annotation jars remote-core compiles against (found in the Gradle cache
or downloaded from Maven Central).
"""

import argparse
import base64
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
GOLDENS = REPOSITORY / "Tests/RcNativePlayerCoreTests/Fixtures/androidx-goldens"
PROBE = Path(__file__).resolve().parent / "CanvasGoldenProbe.java"
DOCUMENTS_VARIABLE = "RC_CANVAS_ANDROIDX_DOCUMENTS"
DUMP_TEST = "NativeSwiftCanvasAndroidXDifferentialTests/writeDocumentsForTheGoldenGenerator"
# Cell names are `<shape>-<writer kind>-<other writer>-<reader>`.
WRITER_KIND_FIELD = 1
ANDROIDX_GROUP = "androidx"
NAME_FIELD = "name"
DOCUMENTS_FIELD = "documents"
ERROR_FIELD = "error"
# The probe plays every document this many times; differing_documents compares the runs.
PROBE_RUNS = 2
STAMP_PATCH = Path(__file__).resolve().parent / "matrix-expression-frame-clock.patch"
NATIVE_ONLY_VARIABLE = "RC_COMPOSE_PLAYER_NATIVE_ONLY"  # lint-ok: R13 the variable Package.swift reads


def run(command, **kwargs):
    print("+", " ".join(str(part) for part in command), flush=True)
    subprocess.run(command, check=True, **kwargs)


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
    run(["patch", "-p1", "-d", str(core), "-i", str(STAMP_PATCH)])
    jars = [str(compile_jar(work, *coordinates)) for coordinates in COMPILE_JARS]
    java_files = (core / "src/main/java").rglob("*.java")
    main_sources = sorted(str(path) for path in java_files)  # lint-ok: R15 stable order, ~600 files
    source_list = work / "sources.txt"
    source_list.write_text("\n".join(main_sources
                                     + [str(core / path) for path in TEST_UTILITIES]
                                     + [str(PROBE)]))
    classes = work / "classes"
    run(["javac", "-nowarn", "-encoding", "UTF-8", "-d", str(classes),
         "-cp", os.pathsep.join(jars), f"@{source_list}"])
    return os.pathsep.join([str(classes)] + jars)


def differing_documents(runs):
    """The names of the documents whose results differ between any of `runs`."""
    first_run, *other_runs = runs
    other_by_name = [{result[NAME_FIELD]: result for result in run} for run in other_runs]
    return [result[NAME_FIELD] for result in first_run
            if any(result != by_name[result[NAME_FIELD]] for by_name in other_by_name)]


# FNV-1a 64-bit parameters (http://www.isthe.com/chongo/tech/comp/fnv/#FNV-param).
FNV_OFFSET_BASIS = 0xCBF29CE484222325
FNV_PRIME = 0x100000001B3
UINT64_MASK = (1 << 64) - 1
EVENTS_SUFFIX = ".events"


def fingerprint(data):
    """The FNV-1a 64-bit hash of `data` as 16 hex digits, as the Swift suite's `fingerprint(of:)`."""
    hash_value = FNV_OFFSET_BASIS
    for byte in data:
        hash_value = ((hash_value ^ byte) * FNV_PRIME) & UINT64_MASK
    return f"{hash_value:016x}"


def host_events_script(documents):
    """Every document's name and `.events` text, by name, as the Swift suite's `hostEventsScript`."""
    event_files = sorted(documents.glob(f"*{EVENTS_SUFFIX}"))  # lint-ok: R15 a stable order, 632 files
    return b"".join(f"{path.name[:-len(EVENTS_SUFFIX)]}\n".encode() + path.read_bytes()
                    for path in event_files)


def write_goldens(documents, played_results):
    by_writer = {}
    for result in played_results:
        cell_name = result[NAME_FIELD]
        rc_bytes = (documents / f"{cell_name}.rc").read_bytes()
        result["document"] = base64.b64encode(rc_bytes).decode("ascii")
        writer = cell_name.split("-")[WRITER_KIND_FIELD]
        by_writer.setdefault(writer, []).append(result)
    GOLDENS.mkdir(parents=True, exist_ok=True)
    for stale in GOLDENS.glob("*.json"):
        stale.unlink()
    header = json.dumps({"androidxRevision": ANDROIDX_REVISION,
                         "androidxPatch": str(STAMP_PATCH.relative_to(REPOSITORY)),
                         "probeFingerprint": fingerprint(PROBE.read_bytes()),
                         "patchFingerprint": fingerprint(STAMP_PATCH.read_bytes()),
                         "hostEventsFingerprint": fingerprint(host_events_script(documents)),
                         "generator": str(Path(__file__).resolve().relative_to(REPOSITORY))})
    for writer, results in sorted(by_writer.items()):  # lint-ok: R15 one file per writer kind, 8
        # Compact, one document per line, so a regeneration diffs by document.
        lines = ",\n".join(json.dumps(result, separators=(",", ":")) for result in results)
        (GOLDENS / f"{writer}.json").write_text(f'{header[:-1]}, "{DOCUMENTS_FIELD}": [\n{lines}\n]}}\n')
    refused = [result[NAME_FIELD] for result in played_results if result[ERROR_FIELD]]
    print(f"{len(played_results)} documents, {len(by_writer)} golden files, "
          f"{len(refused)} refused by remote-core")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--androidx", type=Path, required=True, help="an AndroidX git checkout")
    arguments = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        documents = work / DOCUMENTS_FIELD
        run(["swift", "test", "--filter", DUMP_TEST], cwd=REPOSITORY,  # lint-ok: R13 a swift CLI flag
            env={**os.environ, DOCUMENTS_VARIABLE: str(documents), NATIVE_ONLY_VARIABLE: "1"})
        classpath = build_probe(arguments.androidx.expanduser(), work)
        runs = []
        for run_index in range(PROBE_RUNS):
            played = work / f"played-{run_index}.jsonl"
            run(["java", "-Djava.awt.headless=true", "-cp", classpath,
                 "androidx.compose.remote.core.testing.CanvasGoldenProbe", str(documents), str(played)])
            runs.append([json.loads(line) for line in played.read_text().splitlines()])
        differing = differing_documents(runs)
        if differing:
            sys.exit(f"the probe runs painted {len(differing)} documents differently: {differing}")
        write_goldens(documents, runs[0])


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
