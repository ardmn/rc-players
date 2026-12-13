#!/usr/bin/env python3
"""Compare RcCreation fixtures rendered by every player with Apple SwiftUI's rendering.

The fixtures live in Tests/RcCreationSwiftUIParityTests/SwiftUIParityFixtures.swift. Each is authored
once with RcCreation and once with SwiftUI; its bytes are played unchanged on every lane:

  run        author and capture into an empty directory: macOS `swift test` (bytes, macOS
             SwiftUI, AppKit), the iOS simulator tests (iOS SwiftUI reference, UIKit), then the
             AndroidX View and CMP JVM harnesses; then `compare` and `sheet`.
  compare    measure where each palette colour is painted in every lane and compare it with the
             reference capture, within the tolerances below. Exit 1 on any mismatch, a lane
             without a capture, or no fixture at all.
  sheet      a contact sheet PNG: one row per fixture, one column per lane.
  selftest   checks the comparator rejects a missing capture, a translucent copy, stray paint,
             a renderer error, a lane with no captures and an input with no fixtures.

Usage:
  scripts/check-swiftui-render-parity.py run [--output DIR] [--simulator UDID]
  scripts/check-swiftui-render-parity.py compare DIR [--reference LANE] [LANE ...]
  scripts/check-swiftui-render-parity.py sheet DIR OUT.png [LANE ...]
  scripts/check-swiftui-render-parity.py selftest
"""

from __future__ import annotations

import argparse
import json
import os
import struct
import subprocess
import sys
import tempfile
import zlib
from dataclasses import dataclass
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# An 8-bit channel at full intensity.
FULL = 255
# Must match ParityColor in SwiftUIParityFixtures.swift.
PALETTE = {
    "red": (FULL, 0, 0),
    "green": (0, FULL, 0),
    "blue": (0, 0, FULL),
    "yellow": (FULL, FULL, 0),
}
# Must match ParityGeometry.minimumAlpha and channelTolerance.
MINIMUM_ALPHA = 230
CHANNEL_TOLERANCE = 40
# One pixel at the fixtures' 2x, as SwiftUILayoutParityTests.edgeTolerancePoints.
EDGE_TOLERANCE_POINTS = 0.5
# How much less of a colour's bounds a lane may paint than the reference.
COVERAGE_TOLERANCE = 0.05

REFERENCE_LANE = "apple-swiftui-ios"
MACOS_REFERENCE_LANE = "apple-swiftui-macos"
VIEW_LANE, CMP_JVM_LANE = "view", "cmp-jvm"  # lint-ok: this script's lane directory
UIKIT_LANE, APPKIT_LANE = "native-uikit", "native-appkit"
LANES = [MACOS_REFERENCE_LANE, UIKIT_LANE, APPKIT_LANE, VIEW_LANE, CMP_JVM_LANE]
# Where the tests write each fixture's bytes and its manifest entry.
INPUT = "input"
MANIFEST = "manifest.json"  # lint-ok: the Kotlin harnesses read it; a drift fails the run
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
IHDR_LAYOUT = ">IIBBBBB"
HEADER_CHUNK, DATA_CHUNK, END_CHUNK = b"IHDR", b"IDAT", b"IEND"
# The variables the Swift parity tests read: native-only package mode and the capture directory.
NATIVE_ONLY = "RC_COMPOSE_PLAYER_NATIVE_ONLY"  # lint-ok: Package.swift reads it
PARITY_OUTPUT = "RC_SWIFTUI_PARITY_OUTPUT"
# The manifest entry fields the Swift parity tests write per fixture: pixel size and pixels per point.
ID, WIDTH, HEIGHT, DENSITY = "id", "width", "height", "density"
GRADLE_RERUN_TESTS = ["--rerun", "--tests"]
# The action that runs the tests, for both `swift` and `xcodebuild`.
TEST = "test"
# The suite that writes the fixtures and renders them on Apple's platforms.
PARITY_SUITE = "SwiftUILayoutParityTests"
# The subcommands, and the arguments `compare` and `sheet` share.
RUN, COMPARE, SHEET, SELFTEST = "run", "compare", "sheet", "selftest"
DIRECTORY, LANES_ARGUMENT = "directory", "lanes"


# What a lane writes instead of a capture when its renderer fails.
ERROR_SUFFIX = ".error"


def capture(directory: Path, lane: str, fixture: str, suffix: str = ".png") -> Path:
    """Where `lane` keeps its capture of `fixture`, or with `ERROR_SUFFIX` its renderer error."""
    return directory / lane / f"{fixture}{suffix}"


# PNG ---------------------------------------------------------------------------------------------


@dataclass
class Image:
    width: int
    height: int
    rgba: bytes  # unpremultiplied, row-major

    def pixel(self, x: int, y: int) -> tuple[int, int, int, int]:
        offset = (y * self.width + x) * 4
        return tuple(self.rgba[offset : offset + 4])  # type: ignore[return-value]


def read_png(path: Path) -> Image:
    data = path.read_bytes()
    if data[: len(PNG_SIGNATURE)] != PNG_SIGNATURE:
        raise ValueError(f"{path}: not a PNG")
    position, idat, header = len(PNG_SIGNATURE), b"", None
    while position < len(data):
        (length,) = struct.unpack(">I", data[position : position + 4])
        kind = data[position + 4 : position + 8]
        chunk = data[position + 8 : position + 8 + length]
        position += 12 + length
        if kind == HEADER_CHUNK:
            header = struct.unpack(IHDR_LAYOUT, chunk)
        elif kind == DATA_CHUNK:
            idat += chunk
        elif kind == END_CHUNK:
            break
    if header is None:
        raise ValueError(f"{path}: no IHDR")
    width, height, depth, color_type, _, _, interlace = header
    channels = {6: 4, 2: 3}.get(color_type)
    if depth != 8 or channels is None or interlace:
        raise ValueError(f"{path}: unsupported PNG (depth {depth}, colour type {color_type})")
    raw = zlib.decompress(idat)
    stride = width * channels
    rows, previous = [], bytearray(stride)
    for y in range(height):
        start = y * (stride + 1)
        kind, line = raw[start], bytearray(raw[start + 1 : start + 1 + stride])
        for i in range(stride):
            left = line[i - channels] if i >= channels else 0
            up = previous[i]
            upper_left = previous[i - channels] if i >= channels else 0
            if kind == 1:
                line[i] = (line[i] + left) & 0xFF
            elif kind == 2:
                line[i] = (line[i] + up) & 0xFF
            elif kind == 3:
                line[i] = (line[i] + (left + up) // 2) & 0xFF
            elif kind == 4:
                estimate = left + up - upper_left
                pa, pb, pc = abs(estimate - left), abs(estimate - up), abs(estimate - upper_left)
                predictor = left if pa <= pb and pa <= pc else up if pb <= pc else upper_left
                line[i] = (line[i] + predictor) & 0xFF
        rows.append(bytes(line))
        previous = line
    pixels = b"".join(rows)
    if channels == 3:
        pixels = b"".join(pixels[i : i + 3] + bytes((FULL,)) for i in range(0, len(pixels), 3))
    return Image(width, height, pixels)


def write_png(path: Path, image: Image) -> None:
    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    stride = image.width * 4
    raw = b"".join(b"\x00" + image.rgba[y * stride : (y + 1) * stride] for y in range(image.height))
    path.write_bytes(
        PNG_SIGNATURE
        + chunk(HEADER_CHUNK, struct.pack(IHDR_LAYOUT, image.width, image.height, 8, 6, 0, 0, 0))
        + chunk(DATA_CHUNK, zlib.compress(raw, 9))
        + chunk(END_CHUNK, b"")
    )


# Geometry ----------------------------------------------------------------------------------------


@dataclass
class Region:
    bounds: tuple[float, float, float, float]  # min x, min y, max x, max y, in points
    coverage: float


def palette_color(red: int, green: int, blue: int) -> str | None:
    for name, expected in PALETTE.items():
        if all(abs(channel - want) <= CHANNEL_TOLERANCE for channel, want in zip((red, green, blue), expected)):
            return name
    return None


def geometry(image: Image, point_width: float) -> dict[str, Region]:
    """Where each palette colour is painted, in points."""
    scale = point_width / image.width
    extents: dict[str, list[int]] = {}
    for y in range(image.height):
        for x in range(image.width):
            red, green, blue, alpha = image.pixel(x, y)
            if alpha < MINIMUM_ALPHA:
                continue
            name = palette_color(red, green, blue)
            if name is None:
                continue
            extent = extents.setdefault(name, [x, y, x, y, 0])
            extent[0], extent[1] = min(extent[0], x), min(extent[1], y)
            extent[2], extent[3] = max(extent[2], x), max(extent[3], y)
            extent[4] += 1
    regions = {}
    for name, (min_x, min_y, max_x, max_y, count) in extents.items():
        area = (max_x - min_x + 1) * (max_y - min_y + 1)
        regions[name] = Region(
            (min_x * scale, min_y * scale, (max_x + 1) * scale, (max_y + 1) * scale), count / area
        )
    return regions


def mismatches(reference: dict[str, Region], actual: dict[str, Region]) -> list[str]:
    problems = []
    for name in PALETTE:
        expected, found = reference.get(name), actual.get(name)
        if expected is None and found is None:
            continue
        if found is None:
            problems.append(f"{name} missing, expected {expected.bounds}")
        elif expected is None:
            problems.append(f"{name} unexpected at {found.bounds}")
        else:
            if any(abs(a - b) > EDGE_TOLERANCE_POINTS for a, b in zip(expected.bounds, found.bounds)):
                problems.append(f"{name} at {rounded(found.bounds)}, expected {rounded(expected.bounds)}")
            if expected.coverage - found.coverage > COVERAGE_TOLERANCE:
                problems.append(f"{name} covers {found.coverage:.2f}, expected {expected.coverage:.2f}")
    return problems


def rounded(bounds: tuple[float, ...]) -> tuple[float, ...]:
    return tuple(round(edge, 1) for edge in bounds)


def manifest(directory: Path) -> list[dict]:
    # Rebuilt on every call from this run's sidecars, so a fixture removed or renamed since an
    # earlier run in the same directory is not compared against a stale capture.
    path = directory / INPUT / MANIFEST
    # Sorted so the manifest and every report list the fixtures in one stable order: n log n over
    # a dozen fixtures.
    sidecars = sorted(p for p in (directory / INPUT).glob("*.json") if p.name != MANIFEST)  # lint-ok: see above
    entries = [json.loads(p.read_text()) for p in sidecars]
    path.write_text(json.dumps(entries, indent=1))
    return entries


def compare(directory: Path, reference_lane: str, lanes: list[str]) -> dict:
    """Each lane's result per fixture: "ok", or the reasons it differs from the reference."""
    results: dict[str, dict[str, list[str] | str]] = {}
    for entry in manifest(directory):
        fixture, point_width = entry[ID], entry[WIDTH] / entry[DENSITY]
        reference_png = capture(directory, reference_lane, fixture)
        if not reference_png.exists():
            results[fixture] = {lane: ["no reference capture"] for lane in lanes}
            continue
        reference = geometry(read_png(reference_png), point_width)
        row: dict[str, list[str] | str] = {}
        if not reference:
            row = {lane: ["reference paints no palette colour"] for lane in lanes}
        for lane in lanes if reference else []:
            png, error = capture(directory, lane, fixture), capture(directory, lane, fixture, ERROR_SUFFIX)
            if error.exists():
                row[lane] = [f"renderer error: {error.read_text().strip()[:200]}"]
            elif not png.exists():
                row[lane] = ["no capture"]
            else:
                problems = mismatches(reference, geometry(read_png(png), point_width))
                row[lane] = problems or "ok"
        results[fixture] = row
    return results


def problems(results: dict, lanes: list[str]) -> list[str]:
    """Why `results` do not pass: no fixture compared, a lane missing from a fixture's row, or a
    lane that differs. Empty when every fixture matched on every lane."""
    if not results:
        return ["no fixture was compared"]
    found = []
    for fixture, row in results.items():
        for lane in lanes:
            outcome = row.get(lane, ["not compared"])
            if outcome != "ok":
                found.append(f"{fixture} [{lane}]: {'; '.join(outcome)}")
    return found


def report(results: dict, lanes: list[str]) -> str:
    lines = ["| fixture | " + " | ".join(lanes) + " |", "|---" * (len(lanes) + 1) + "|"]
    for fixture, row in results.items():
        cells = ["ok" if row.get(lane) == "ok" else "**differs**" for lane in lanes]
        lines.append(f"| `{fixture}` | " + " | ".join(cells) + " |")
    return "\n".join(lines)


# Contact sheet -----------------------------------------------------------------------------------


def sheet(directory: Path, output: Path, lanes: list[str]) -> None:
    """Each fixture's captures side by side, resampled to the reference's pixel size."""
    entries = manifest(directory)
    gutter = 4
    cell_width = max(entry[WIDTH] for entry in entries)
    cell_height = max(entry[HEIGHT] for entry in entries)
    width = len(lanes) * (cell_width + gutter) + gutter
    height = len(entries) * (cell_height + gutter) + gutter
    canvas = bytearray(bytes((FULL,)) * 4 * width * height)
    for row, entry in enumerate(entries):
        for column, lane in enumerate(lanes):
            png = capture(directory, lane, entry[ID])
            if not png.exists():
                continue
            image = read_png(png)
            left = gutter + column * (cell_width + gutter)
            top = gutter + row * (cell_height + gutter)
            for y in range(entry[HEIGHT]):
                source_y = y * image.height // entry[HEIGHT]
                for x in range(entry[WIDTH]):
                    source_x = x * image.width // entry[WIDTH]
                    red, green, blue, alpha = image.pixel(source_x, source_y)
                    # Composite over a light grey checker so transparent and white differ.
                    backdrop = 235 if (x // 8 + y // 8) % 2 else 250
                    mix = lambda channel: (channel * alpha + backdrop * (FULL - alpha)) // FULL
                    offset = ((top + y) * width + left + x) * 4
                    canvas[offset : offset + 4] = bytes((mix(red), mix(green), mix(blue), FULL))
    write_png(output, Image(width, height, bytes(canvas)))


# Pipeline ----------------------------------------------------------------------------------------


def run_step(name: str, command: list[str], env: dict | None = None) -> bool:
    print(f"==> {name}", flush=True)
    status = subprocess.run(command, cwd=REPO, env={**os.environ, **(env or {})}).returncode
    if status != 0:
        print(f"step failed ({status}): {name}", file=sys.stderr)
    return status == 0


def run(output: Path, simulator: str | None) -> int:
    # Gradle resolves a relative property against the module, not this directory.
    output = output.resolve()
    if output.exists() and any(output.iterdir()):
        print(f"{output} holds an earlier run's captures; give an empty directory", file=sys.stderr)
        return 1
    output.mkdir(parents=True, exist_ok=True)
    native = {NATIVE_ONLY: "1", PARITY_OUTPUT: str(output)}
    ok = run_step(
        "macOS: author fixtures, SwiftUI and AppKit",
        ["swift", TEST, "--filter", PARITY_SUITE],  # lint-ok: swift's own flag
        native,
    )
    if simulator:
        ok &= run_step(
            "iOS simulator: SwiftUI reference and UIKit",
            [
                "xcodebuild", TEST, "-quiet", "-scheme", "RcComposePlayer-Package",
                "-destination", f"platform=iOS Simulator,id={simulator}",
                "-derivedDataPath", str(REPO / "build" / "swiftui-parity-ios"),
                f"-only-testing:RcCreationSwiftUIParityTests/{PARITY_SUITE}",
                "CODE_SIGNING_ALLOWED=NO",
            ],
            {NATIVE_ONLY: "1", f"TEST_RUNNER_{PARITY_OUTPUT}": str(output)},
        )
    manifest(output)
    gradle = str(REPO / "scripts" / "agent-gradle.sh")
    inputs = str(output / INPUT)
    ok &= run_step(
        "AndroidX View",
        [gradle, ":third-party-rc-embedded-player:testDebugUnitTest", *GRADLE_RERUN_TESTS,
         "*RcViewPlayerRenderHarness*",
         f"-Prc.embedded.input={inputs}", f"-Prc.view.output={output / VIEW_LANE}"],
    )
    ok &= run_step(
        "CMP JVM",
        [gradle, ":rc-player-compose:jvmTest", *GRADLE_RERUN_TESTS, "*RcCmpRenderHarness*",
         f"-Prc.cmp.input={inputs}", f"-Prc.cmp.output={output / CMP_JVM_LANE}"],
    )
    # Every lane a step ran is expected, so a lane that wrote nothing fails rather than drops out.
    reference = REFERENCE_LANE if simulator else MACOS_REFERENCE_LANE
    lanes = [MACOS_REFERENCE_LANE, APPKIT_LANE] if simulator else [APPKIT_LANE]
    lanes += [UIKIT_LANE] if simulator else []
    lanes += [VIEW_LANE, CMP_JVM_LANE]
    results = compare(output, reference, lanes)
    (output / "swiftui-parity-results.json").write_text(json.dumps(results, indent=1))
    print(report(results, lanes))
    sheet(output, output / "swiftui-parity-sheet.png", [reference, *lanes])
    found = problems(results, lanes)
    for problem in found:
        print(problem)
    return 0 if ok and not found else 1


# Self-test ---------------------------------------------------------------------------------------


def selftest() -> int:
    """The comparator must fail each broken capture, not only pass a good one."""
    side, point_width = 20, 10.0
    # The lane under test, the one case it must pass, and the case whose renderer fails.
    tested, matching, renderer_error = "lane", "matching", "error"
    # A lane the comparison expects but that wrote no capture.
    unplayed = "unplayed"

    def square(alpha: int = FULL, stray: bool = False) -> Image:
        pixels = bytearray(side * side * 4)
        for y in range(4, 12):
            for x in range(4, 12):
                pixels[(y * side + x) * 4 : (y * side + x) * 4 + 4] = bytes((FULL, 0, 0, alpha))
        if stray:
            pixels[(18 * side + 18) * 4 : (18 * side + 18) * 4 + 4] = bytes((FULL, 0, 0, FULL))
        return Image(side, side, bytes(pixels))

    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        (root / INPUT).mkdir()
        cases = {matching: square(), "translucent": square(alpha=128), "stray": square(stray=True),
                 "missing": None, renderer_error: None}
        # Each case's sidecar, as the Swift parity tests write it; `compare` builds the manifest.
        for name in cases:
            entry = {ID: name, WIDTH: side, HEIGHT: side, DENSITY: side / point_width}
            (root / INPUT / f"{name}.json").write_text(json.dumps(entry))
        for lane in (REFERENCE_LANE, tested):
            (root / lane).mkdir()
        for name, image in cases.items():
            write_png(capture(root, REFERENCE_LANE, name), square())
            if image is not None:
                write_png(capture(root, tested, name), image)
        capture(root, tested, renderer_error, ERROR_SUFFIX).write_text("unknown operation")
        results = compare(root, REFERENCE_LANE, [tested])
        unplayed_lane = problems(compare(root, REFERENCE_LANE, [tested, unplayed]), [unplayed])
        empty = Path(temporary) / "empty"
        (empty / INPUT).mkdir(parents=True)
        nothing_compared = problems(compare(empty, REFERENCE_LANE, [tested]), [tested])
    failures = [name for name, row in results.items() if (row[tested] == "ok") != (name == matching)]
    if set(results) != set(cases):
        failures.append(f"compared {list(results)}, expected {list(cases)}")
    if len(unplayed_lane) != len(cases):
        failures.append(f"a lane with no captures passed: {unplayed_lane}")
    if not nothing_compared:
        failures.append("a run that compared no fixture passed")
    for name, row in results.items():
        print(f"{name}: {row[tested]}")
    if failures:
        print(f"selftest failed: {failures}", file=sys.stderr)
        return 1
    print(f"selftest: ok ({len(results)} cases)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    run_parser = commands.add_parser(RUN)
    run_parser.add_argument("--output", type=Path)
    run_parser.add_argument("--simulator", help="UDID of a booted iOS simulator for the reference")
    compare_parser = commands.add_parser(COMPARE)
    compare_parser.add_argument(DIRECTORY, type=Path)
    compare_parser.add_argument("--reference", default=REFERENCE_LANE)
    compare_parser.add_argument(LANES_ARGUMENT, nargs="*")
    sheet_parser = commands.add_parser(SHEET)
    sheet_parser.add_argument(DIRECTORY, type=Path)
    sheet_parser.add_argument("output", type=Path)
    sheet_parser.add_argument(LANES_ARGUMENT, nargs="*")
    commands.add_parser(SELFTEST)
    arguments = parser.parse_args()

    if arguments.command == SELFTEST:
        return selftest()
    if arguments.command == RUN:
        output = arguments.output or Path(tempfile.mkdtemp(prefix="rc-swiftui-parity-"))
        print(f"captures: {output}")
        return run(output, arguments.simulator)
    if arguments.command == SHEET:
        sheet(arguments.directory, arguments.output, arguments.lanes or [REFERENCE_LANE, *LANES])
        return 0
    lanes = arguments.lanes or [lane for lane in LANES if (arguments.directory / lane).is_dir()]
    results = compare(arguments.directory, arguments.reference, lanes)
    print(report(results, lanes))
    found = problems(results, lanes)
    for problem in found:
        print(problem)
    return 1 if found else 0


if __name__ == "__main__":  # lint-ok: Python's entry-point idiom
    sys.exit(main())
