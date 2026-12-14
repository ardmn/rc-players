#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerCoreTests/Fixtures/frame-fuzz-goldens.json from real AndroidX remote-core.

The frame fuzzer's differential corpus (NativeSwiftFrameFuzzAndroidXTests.corpusSeeds) is written
by `swift test`, then played by the canvas golden probe (scripts/canvas-androidx-goldens), which
drives remote-core at its pinned revision as the View player does. Each step is judged by exit code.

Usage: scripts/frame-fuzz-androidx-goldens/generate_goldens.py --androidx ~/AndroidStudioProjects/androidx
"""

import argparse
import base64
import importlib.util
import json
import os
import sys
import tempfile
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parents[2]
CANVAS_GENERATOR = REPOSITORY / "scripts/canvas-androidx-goldens/generate_goldens.py"  # lint-ok: R13 the module it imports
GOLDEN = REPOSITORY / "Tests/RcNativePlayerCoreTests/Fixtures/frame-fuzz-goldens.json"
DOCUMENTS_VARIABLE = "RC_FRAME_FUZZ_ANDROIDX_DOCUMENTS"
DUMP_TEST = "NativeSwiftFrameFuzzAndroidXTests/writeDocumentsForTheGoldenGenerator"
DOCUMENT_FIELD = "document"
# The Java package every probe is declared in.
PROBE_PACKAGE = "androidx.compose.remote.core.testing"


def canvas_generator():
    """The canvas golden generator, whose probe build and constants this script reuses."""
    sys.dont_write_bytecode = True  # no __pycache__ beside the canvas generator
    spec = importlib.util.spec_from_file_location("canvas_goldens", CANVAS_GENERATOR)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def generate(generator, usage, golden, documents_variable, dump_test, noun, probe=None,
             text_attachments=()):
    """Writes `golden` from the corpus `dump_test` writes: each document played by real AndroidX,
    with its bytes and each `text_attachments` file (`<name>.<field>`) beside its result.

    `usage` is the generator's docstring; `probe` is a probe file compiled beside the canvas probe
    and played instead of it."""
    parser = argparse.ArgumentParser(description=usage.splitlines()[0])
    canvas = canvas_generator()
    canvas.add_androidx_argument(parser)
    arguments = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        documents = work / "corpus"
        canvas.run(["swift", "test", "--filter", dump_test], cwd=REPOSITORY,  # lint-ok: R13 a swift CLI flag
                   env={**os.environ, documents_variable: str(documents), canvas.NATIVE_ONLY_VARIABLE: "1"})
        other_probes = [probe] if probe else []
        classpath = canvas.build_probe(arguments.androidx.expanduser(), work, other_probes)
        probe_class = f"{PROBE_PACKAGE}.{probe.stem}" if probe else canvas.PROBE_CLASS
        played = canvas.play(classpath, documents, work, probe_class)
        results = []
        for line in played.read_text().splitlines():
            result = json.loads(line)
            name = result[canvas.NAME_FIELD]
            result[DOCUMENT_FIELD] = base64.b64encode((documents / f"{name}.rc").read_bytes()).decode("ascii")
            for field in text_attachments:
                result[field] = (documents / f"{name}.{field}").read_text()
            results.append(result)
    header = canvas.golden_header(generator)
    lines = ",\n".join(json.dumps(result, separators=(",", ":")) for result in results)
    golden.write_text(f'{header[:-1]}, "{canvas.DOCUMENTS_FIELD}": [\n{lines}\n]}}\n')
    refused = [result[canvas.NAME_FIELD] for result in results if result[canvas.ERROR_FIELD]]
    print(f"{len(results)} {noun}, {len(refused)} refused by remote-core: {refused}")


def main():
    generate(__file__, __doc__, GOLDEN, DOCUMENTS_VARIABLE, DUMP_TEST, "documents")


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
