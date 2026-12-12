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
CANVAS_GENERATOR = REPOSITORY / "scripts/canvas-androidx-goldens/generate_goldens.py"
GOLDEN = REPOSITORY / "Tests/RcNativePlayerCoreTests/Fixtures/frame-fuzz-goldens.json"
DOCUMENTS_VARIABLE = "RC_FRAME_FUZZ_ANDROIDX_DOCUMENTS"
DUMP_TEST = "NativeSwiftFrameFuzzAndroidXTests/writeDocumentsForTheGoldenGenerator"


def canvas_generator():
    """The canvas golden generator, whose probe build and constants this script reuses."""
    sys.dont_write_bytecode = True  # no __pycache__ beside the canvas generator
    spec = importlib.util.spec_from_file_location("canvas_goldens", CANVAS_GENERATOR)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--androidx", type=Path, required=True, help="an AndroidX git checkout")
    arguments = parser.parse_args()
    canvas = canvas_generator()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        documents = work / "documents"
        canvas.run(["swift", "test", "--filter", DUMP_TEST], cwd=REPOSITORY,  # lint-ok: R13 a swift CLI flag
                   env={**os.environ, DOCUMENTS_VARIABLE: str(documents), canvas.NATIVE_ONLY_VARIABLE: "1"})
        classpath = canvas.build_probe(arguments.androidx.expanduser(), work)
        played = work / "played.jsonl"
        canvas.run(["java", "-Djava.awt.headless=true", "-cp", classpath,
                    "androidx.compose.remote.core.testing.CanvasGoldenProbe", str(documents), str(played)])
        results = []
        for line in played.read_text().splitlines():
            result = json.loads(line)
            result["document"] = base64.b64encode(
                (documents / f"{result[canvas.NAME_FIELD]}.rc").read_bytes()).decode("ascii")
            results.append(result)
    header = json.dumps({"androidxRevision": canvas.ANDROIDX_REVISION,
                         "generator": str(Path(__file__).resolve().relative_to(REPOSITORY))})
    lines = ",\n".join(json.dumps(result, separators=(",", ":")) for result in results)
    GOLDEN.write_text(f'{header[:-1]}, "{canvas.DOCUMENTS_FIELD}": [\n{lines}\n]}}\n')
    refused = [result[canvas.NAME_FIELD] for result in results if result["error"]]
    print(f"{len(results)} documents, {len(refused)} refused by remote-core: {refused}")


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
