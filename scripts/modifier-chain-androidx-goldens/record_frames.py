#!/usr/bin/env python3
"""Re-record our own frame of every chain check on one platform, in
Tests/RcNativePlayerUIKitTests/Fixtures/chain-frames/<platform>.

The Swift suite ChainFrameRecorder paints every check (each cell, and on UIKit its right-to-left
checks as `<cell>-rtl`) and writes `<check>.png` to a temporary
directory; only when it exits 0 and every PNG is whole is the set swapped into the fixtures with
generate_goldens' atomic replacement, which drops frames of cells that no longer exist. The tests
then require each check to paint its recorded frame byte for byte, so a repaint shows in the diff.

Usage, from anywhere:
    scripts/modifier-chain-androidx-goldens/record_frames.py appkit
    scripts/modifier-chain-androidx-goldens/record_frames.py uikit --device <simulator udid>
"""

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import generate_goldens as goldens

FRAMES = goldens.FIXTURES / goldens.NAMES["framesDirectory"]
RECORD_VARIABLE = goldens.NAMES["recordFramesVariable"]
RECORD_SUITE = goldens.NAMES["recordSuite"]
APPKIT, UIKIT = "appkit", "uikit"
PLATFORMS = (APPKIT, UIKIT)
TEST_TARGET = "RcNativePlayerUIKitTests"
# xcodebuild hands a variable named TEST_RUNNER_<name> to the test process as <name>.
TEST_RUNNER_PREFIX = "TEST_RUNNER_"  # lint-ok: R13 xcodebuild's own prefix
# SwiftPM's generated scheme, the one that carries the test targets.
XCODE_SCHEME = "RcComposePlayer-Package"


def record_command(platform, device, staging):
    """The command that writes every frame of `platform` to `staging`, and its environment."""
    environment = {**os.environ, goldens.NATIVE_ONLY_VARIABLE: "1"}
    if platform == APPKIT:
        environment[RECORD_VARIABLE] = str(staging)
        return ["swift", "test", "--filter", RECORD_SUITE], environment  # lint-ok: R13 swift CLI
    environment[TEST_RUNNER_PREFIX + RECORD_VARIABLE] = str(staging)
    return [
        "xcodebuild", "test", "-quiet", "-scheme", XCODE_SCHEME,  # lint-ok: R13 xcodebuild CLI
        "-destination", f"platform=iOS Simulator,id={device}",
        "-derivedDataPath", str(goldens.REPOSITORY / "build/record-frames"),
        f"-only-testing:{TEST_TARGET}/{RECORD_SUITE}", "CODE_SIGNING_ALLOWED=NO",
    ], environment


def frame_problems(staging):
    """Each recorded frame that is not a whole PNG, with why; a run that wrote none is refused."""
    frames = list(staging.glob(f"*{goldens.PNG_SUFFIX}"))
    if not frames:
        return {str(staging): "no frame was recorded"}
    problems = {frame.name: goldens.png_problem(frame.read_bytes()) for frame in frames}
    return {name: problem for name, problem in problems.items() if problem}


def record(platform, device, run=subprocess.run):
    """Records `platform`'s frames and swaps them into the fixtures; returns the exit code."""
    with tempfile.TemporaryDirectory() as temporary:
        staging = Path(temporary) / "frames"
        command, environment = record_command(platform, device, staging)
        status = run(command, cwd=goldens.REPOSITORY, env=environment).returncode
        if status:
            print(f"{RECORD_SUITE} exited {status}; {goldens.UNCHANGED}", file=sys.stderr)
            return status
        problems = frame_problems(staging)
        for name, problem in problems.items():
            print(f"{name}: {problem}", file=sys.stderr)
        if problems:
            print(goldens.UNCHANGED, file=sys.stderr)
            return 1
        goldens.swap_into_fixtures(staging, FRAMES / platform)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("platform", choices=PLATFORMS)
    parser.add_argument("--device", help="the simulator to record UIKit on")
    arguments = parser.parse_args()
    if arguments.platform == UIKIT and not arguments.device:
        parser.error("uikit needs --device <simulator udid>")
    return record(arguments.platform, arguments.device)


if __name__ == "__main__":  # lint-ok: R13 the Python entry-point idiom
    sys.exit(main())
