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
   The load stamps one frame before frame 1, as a device's first draw follows setDocument.
3. The probe plays every document twice; the generator fails if a run misses a document or the
   runs differ. A sweep then plays every document on a device clock (uptimes STAMP_SWEEP_UPTIMES
   plus STAMP_SWEEP_OFFSETS, the load LOAD_GAP_NANOS before frame 1); a document whose output
   changes there gets `stampStepSensitive` (label `t`). The goldens are written beside the
   fixtures and renamed into place, one JSON file per writer kind, with the revision, the patch
   and each document's bytes (so a test can tell when a document changed).

Usage: scripts/canvas-androidx-goldens/generate_goldens.py --androidx ~/AndroidStudioProjects/androidx
Needs JDK 17+ and the two annotation jars remote-core compiles against (found in the Gradle cache
or downloaded from Maven Central).
"""

import argparse
import base64
import json
import os
import shutil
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
GOLDEN_SUFFIX = ".json"
ERROR_FIELD = "error"
# The probe plays every document this many times; differing_documents compares the runs.
PROBE_RUNS = 2
STAMP_STEP_FIELD = "stampStepSensitive"
NANOS_PER_SECOND = 1_000_000_000
NANOS_PER_MILLI = 1_000_000
HOUR_NANOS = 3600 * NANOS_PER_SECOND
# A device's stamp: uptime + (n - 1) / 60 s, the load `LOAD_GAP_NANOS` before frame 1, and each
# stamp call `CALL_SPREAD_NANOS` after the last, as calls within a frame are on a device.
STAMP_SWEEP_UPTIMES = [10 * NANOS_PER_SECOND, HOUR_NANOS, 30 * HOUR_NANOS, 100 * HOUR_NANOS]
# Offsets within a stamp step move the load and frame stamps across float boundaries.
STAMP_SWEEP_OFFSETS = [0, 5 * NANOS_PER_MILLI, 10 * NANOS_PER_MILLI, 15 * NANOS_PER_MILLI]
LOAD_GAP_NANOS = 20 * NANOS_PER_MILLI
CALL_SPREAD_NANOS = 1_000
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
    source_list = work / SOURCE_LIST
    write_javac_argument_file(main_sources + [str(core / path) for path in TEST_UTILITIES] + [str(PROBE)],
                              source_list)
    classes = work / CLASSES_FOLDER
    run([JAVAC, "-nowarn", "-encoding", "UTF-8", "-d", str(classes),
         "-cp", os.pathsep.join(jars), f"@{source_list}"])
    return os.pathsep.join([str(classes)] + jars)


JAVAC = "javac"
SOURCE_LIST = "sources.txt"
CLASSES_FOLDER = "classes"
# Inside a double-quoted javac argument-file token, line breaks end it and `\` and `"` are syntax; spaces,
# tabs and `#` are literal (jdk.compiler com/sun/tools/javac/main/CommandLine.java, Tokenizer.nextToken).
JAVAC_QUOTED_ESCAPES = str.maketrans({"\\": "\\\\", '"': '\\"', "\n": "\\n", "\r": "\\r"})


def write_javac_argument_file(arguments, argument_file):
    """Writes `arguments` one per line into `argument_file`, each double-quoted and escaped, so
    javac's `@argument_file` reads paths with spaces, quotes or backslashes whole."""
    argument_file.write_text("\n".join(f'"{argument.translate(JAVAC_QUOTED_ESCAPES)}"'
                                       for argument in arguments))


def run_errors(runs, expected_names):
    """Why `runs` cannot be compared or written: a run that did not play each of `expected_names`
    once, or a document AndroidX threw on (its frames stop at the throw)."""
    errors = []
    for index, played_run in enumerate(runs):
        names = [result[NAME_FIELD] for result in played_run]
        if len(names) != len(expected_names) or set(names) != set(expected_names):
            errors.append(f"run {index} played {len(names)} documents, {len(expected_names)} expected")
        errors += [f"run {index}: AndroidX threw on {result[NAME_FIELD]}: {result[ERROR_FIELD]}"
                   for result in played_run if result[ERROR_FIELD]]
    return errors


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
    with tempfile.TemporaryDirectory() as staging:
        write_golden_files(documents, by_writer, Path(staging))
        swap_into_fixtures(Path(staging))
    print(f"{len(played_results)} documents, {len(by_writer)} golden files")


def swap_into_fixtures(staging):
    """Replaces the fixtures' goldens with `staging`'s, keeping every other file in the fixtures
    directory. The new set is built beside the fixtures and renamed into place, so a failure leaves
    the previous set whole.

    Ported from the modifier-chain generator (branch ardmn/pr67-2a-chain-goldens at 94619bbc0,
    scripts/modifier-chain-androidx-goldens/generate_goldens.py:220-255); there the goldens are PNGs
    and a manifest, here JSON files.
    """
    GOLDENS.parent.mkdir(parents=True, exist_ok=True)
    # On the fixtures' volume, so both renames below stay within one file system.
    swap = Path(tempfile.mkdtemp(prefix=f".{GOLDENS.name}-swap-", dir=GOLDENS.parent))
    replacement, previous = swap / "new", swap / "previous"
    # The previous set is deleted only once the new set is in place or the previous set is back.
    installed = False
    try:
        replacement.mkdir()
        had_goldens = GOLDENS.exists()
        if had_goldens:
            shutil.copymode(GOLDENS, replacement)
            for kept in GOLDENS.iterdir():
                if kept.suffix != GOLDEN_SUFFIX:
                    shutil.copy2(kept, replacement / kept.name)
        for staged in staging.iterdir():
            shutil.copy2(staged, replacement / staged.name)
        if had_goldens:
            os.rename(GOLDENS, previous)
        try:
            os.rename(replacement, GOLDENS)
        except OSError:
            if had_goldens:
                os.rename(previous, GOLDENS)
            raise
        installed = True
    finally:
        if installed or not previous.exists():
            shutil.rmtree(swap)
        else:
            print(f"the previous goldens could not be put back; they are in {previous}",
                  file=sys.stderr)


def write_golden_files(documents, by_writer, folder):
    """Writes one golden file per writer kind into `folder`."""
    header = json.dumps({"androidxRevision": ANDROIDX_REVISION,
                         "androidxPatch": str(STAMP_PATCH.relative_to(REPOSITORY)),
                         "probeFingerprint": fingerprint(PROBE.read_bytes()),
                         "patchFingerprint": fingerprint(STAMP_PATCH.read_bytes()),
                         "hostEventsFingerprint": fingerprint(host_events_script(documents)),
                         "generator": str(Path(__file__).resolve().relative_to(REPOSITORY))})
    for writer, results in sorted(by_writer.items()):  # lint-ok: R15 one file per writer kind, 8
        # Compact, one document per line, so a regeneration diffs by document.
        lines = ",\n".join(json.dumps(result, separators=(",", ":")) for result in results)
        (folder / f"{writer}{GOLDEN_SUFFIX}").write_text(f'{header[:-1]}, "{DOCUMENTS_FIELD}": [\n{lines}\n]}}\n')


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
        expected_names = {path.stem for path in documents.glob("*.rc")}
        runs = [play(classpath, documents, work / f"played-{index}.jsonl") for index in range(PROBE_RUNS)]
        errors = run_errors(runs, expected_names)
        if errors:
            sys.exit(f"the probe runs are incomplete or threw: {errors}")
        differing = differing_documents(runs)
        if differing:
            sys.exit(f"the probe runs painted {len(differing)} documents differently: {differing}")
        sensitive = stamp_step_sensitive(classpath, documents, work, runs[0], expected_names)
        for result in runs[0]:
            result[STAMP_STEP_FIELD] = result[NAME_FIELD] in sensitive
        write_goldens(documents, runs[0])


def play(classpath, documents, output, properties=()):
    """Plays every document once, with Java system `properties`; returns the results."""
    run(["java", "-Djava.awt.headless=true", *properties, "-cp", classpath,
         "androidx.compose.remote.core.testing.CanvasGoldenProbe", str(documents), str(output)])
    return [json.loads(line) for line in output.read_text().splitlines()]


def stamp_step_sensitive(classpath, documents, work, goldens, expected_names):
    """The documents whose output changes on a device clock at any swept uptime and offset."""
    sensitive = set()
    for uptime in STAMP_SWEEP_UPTIMES:
        for offset in STAMP_SWEEP_OFFSETS:
            properties = [f"-DstampUptimeNanos={uptime + offset}", f"-DloadGapNanos={LOAD_GAP_NANOS}",
                          f"-DcallSpreadNanos={CALL_SPREAD_NANOS}"]
            swept = play(classpath, documents, work / f"swept-{uptime + offset}.jsonl", properties)
            errors = run_errors([swept], expected_names)
            if errors:
                sys.exit(f"the stamp sweep at {uptime + offset} ns is incomplete or threw: {errors}")
            sensitive.update(differing_documents([goldens, swept]))
    print(f"{len(sensitive)} documents depend on the stamp step: {sorted(sensitive)}")  # lint-ok: R15 a stable log order, at most 632 names
    return sensitive


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
