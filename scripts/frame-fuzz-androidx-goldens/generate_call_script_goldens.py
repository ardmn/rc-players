#!/usr/bin/env python3
"""Regenerate Tests/RcNativePlayerCoreTests/Fixtures/frame-fuzz-call-script-goldens.json from real AndroidX.

The call-script corpus (NativeSwiftFrameFuzzCallScriptAndroidXTests.corpusSeeds) is written by
`swift test` as document + call script pairs, then played by CallScriptProbe.java (next to this
script) on remote-core at its pinned revision, built as scripts/canvas-androidx-goldens builds it.
Each step is judged by exit code.

Usage: scripts/frame-fuzz-androidx-goldens/generate_call_script_goldens.py --androidx ~/AndroidStudioProjects/androidx
"""

import sys
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ beside the generators
from generate_goldens import generate  # noqa: E402

REPOSITORY = Path(__file__).resolve().parents[2]
PROBE = Path(__file__).resolve().parent / "CallScriptProbe.java"
GOLDEN = REPOSITORY / "Tests/RcNativePlayerCoreTests/Fixtures/frame-fuzz-call-script-goldens.json"
DOCUMENTS_VARIABLE = "RC_FRAME_FUZZ_CALL_SCRIPT_DOCUMENTS"
DUMP_TEST = "NativeSwiftFrameFuzzCallScriptAndroidXTests/writeScriptsForTheGoldenGenerator"
# The result field and file suffix of each document's call script.
CALLS_FIELD = "calls"


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    generate(__file__, __doc__, GOLDEN, DOCUMENTS_VARIABLE, DUMP_TEST, "scripts", probe=PROBE,
             text_attachments=[CALLS_FIELD])
