#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerCoreTests/Fixtures/androidx-goldens from real AndroidX remote-core.

Steps, each judged by exit code:
1. `swift test` writes every cell of CanvasWireOrderMatrix (document + host events) to a
   directory.
2. remote-core's main sources and its test utilities (HeadlessRemoteContext,
   SoftwareRasterPaintContext) are exported from an AndroidX checkout at a pinned revision with
   `git archive` (the checkout is not modified) and compiled with javac, with CanvasGoldenProbe.
3. The probe plays every document twice; the goldens are written, one JSON file per writer kind,
   with the revision, each document's bytes (so a test can tell when a document changed) and
   whether AndroidX paints it by wall time (the suite does not compare those).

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
STAMP_FIELD = "readsMatrixStamp"
INTERMITTENT_FIELD = "intermittent"
ERROR_FIELD = "error"
# The probe plays every document this many times; mark_intermittent compares the two runs.
PROBE_RUNS = 2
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


def mark_intermittent(first_run, second_run):
    """The first run's results, each with INTERMITTENT_FIELD, and the names marked only by the runs.

    A document is intermittent when it reads a matrix stamp: MatrixExpression sets its id to
    System.nanoTime() (MatrixExpression.java:212) and MatrixVectorMath recomputes only when that
    value changes (MatrixVectorMath.java:77), so its paints follow wall time. Two runs that paint a
    document differently mark it too; the caller reports those, since the structure missed them.
    """
    second_by_name = {result[NAME_FIELD]: result for result in second_run}
    marked_only_by_runs = [result[NAME_FIELD] for result in first_run
                 if not result[STAMP_FIELD] and result != second_by_name[result[NAME_FIELD]]]
    differing = set(marked_only_by_runs)
    marked = [{**result, INTERMITTENT_FIELD: result[STAMP_FIELD] or result[NAME_FIELD] in differing}
              for result in first_run]
    return marked, marked_only_by_runs


def write_goldens(documents, played_results, marked_only_by_runs):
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
    for writer, results in sorted(by_writer.items()):  # lint-ok: R15 one file per writer kind, 8
        # Compact, one document per line, so a regeneration diffs by document.
        lines = ",\n".join(json.dumps(result, separators=(",", ":")) for result in results)
        header = json.dumps({"androidxRevision": ANDROIDX_REVISION,
                             "generator": str(Path(__file__).resolve().relative_to(REPOSITORY))})
        (GOLDENS / f"{writer}.json").write_text(f'{header[:-1]}, "{DOCUMENTS_FIELD}": [\n{lines}\n]}}\n')
    refused = [result[NAME_FIELD] for result in played_results if result[ERROR_FIELD]]
    intermittent = [result[NAME_FIELD] for result in played_results if result[INTERMITTENT_FIELD]]
    print(f"{len(played_results)} documents, {len(by_writer)} golden files, "
          f"{len(refused)} refused by remote-core, {len(intermittent)} intermittent")
    if marked_only_by_runs:
        print(f"WARNING: the runs differ for {len(marked_only_by_runs)} documents that read no matrix stamp, "
              f"marked intermittent: {marked_only_by_runs}")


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
        write_goldens(documents, *mark_intermittent(*runs))


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
