#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerCoreTests/Fixtures/frame-fuzz-call-script-goldens.json from real AndroidX.

The call-script corpus (NativeSwiftFrameFuzzCallScriptAndroidXTests.corpusSeeds) is written by
`swift test` as document + call script pairs, then played by CallScriptProbe.java (next to this
script) on remote-core at its pinned revision, built as scripts/canvas-androidx-goldens builds it.
Each step is judged by exit code.

Usage: scripts/frame-fuzz-androidx-goldens/generate_call_script_goldens.py --androidx ~/AndroidStudioProjects/androidx
"""

import argparse
import base64
import json
import os
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ beside the generators
from generate_goldens import canvas_generator  # noqa: E402

REPOSITORY = Path(__file__).resolve().parents[2]
PROBE = Path(__file__).resolve().parent / "CallScriptProbe.java"
PROBE_CLASS = "androidx.compose.remote.core.testing.CallScriptProbe"
GOLDEN = REPOSITORY / "Tests/RcNativePlayerCoreTests/Fixtures/frame-fuzz-call-script-goldens.json"
DOCUMENTS_VARIABLE = "RC_FRAME_FUZZ_CALL_SCRIPT_DOCUMENTS"
DUMP_TEST = "NativeSwiftFrameFuzzCallScriptAndroidXTests/writeScriptsForTheGoldenGenerator"
CLASSES_DIRECTORY = "classes"  # where canvas_generator().build_probe compiles remote-core


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    canvas = canvas_generator()
    canvas.add_androidx_argument(parser)
    arguments = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        documents = work / "documents"
        canvas.run(["swift", "test", "--filter", DUMP_TEST], cwd=REPOSITORY,  # lint-ok: R13 a swift CLI flag
                   env={**os.environ, DOCUMENTS_VARIABLE: str(documents), canvas.NATIVE_ONLY_VARIABLE: "1"})
        classpath = canvas.build_probe(arguments.androidx.expanduser(), work)
        canvas.run(["javac", "-nowarn", "-encoding", "UTF-8", "-d", str(work / CLASSES_DIRECTORY),
                    "-cp", classpath, str(PROBE)])
        played = work / "played.jsonl"
        canvas.run(["java", "-Djava.awt.headless=true", "-cp", classpath, PROBE_CLASS,
                    str(documents), str(played)])
        results = []
        for line in played.read_text().splitlines():
            result = json.loads(line)
            name = result[canvas.NAME_FIELD]
            result["document"] = base64.b64encode((documents / f"{name}.rc").read_bytes()).decode("ascii")
            result["calls"] = (documents / f"{name}.calls").read_text()
            results.append(result)
    header = canvas.golden_header(__file__)
    lines = ",\n".join(json.dumps(result, separators=(",", ":")) for result in results)
    GOLDEN.write_text(f'{header[:-1]}, "{canvas.DOCUMENTS_FIELD}": [\n{lines}\n]}}\n')
    refused = [result[canvas.NAME_FIELD] for result in results if result["error"]]
    print(f"{len(results)} scripts, {len(refused)} refused by remote-core: {refused}")


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
