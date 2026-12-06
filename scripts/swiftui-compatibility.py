#!/usr/bin/env python3
"""Generate the authoring API catalog from Swift symbol graphs."""

import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parent.parent
DESIGN = ROOT / "docs/design"
CASES = DESIGN / "swiftui-compatibility-cases.json"
APPLE_API = DESIGN / "swiftui-apple-api.json"
CATALOG = DESIGN / "RC_SWIFTUI_COMPATIBILITY.md"
AUTHORING = "RcCreationSwiftUI"
BASE_AUTHORING = "RcCreation"
AUTHORING_MODULES = (AUTHORING, BASE_AUTHORING, "RcCreationFoundation", "RcCreationAppleUI")
APPLE_MODULES = ("SwiftUI", "SwiftUICore")
MACOS_SDK = ("xcrun", "--sdk", "macosx")
SWIFT = (*MACOS_SDK, "swift")
ENV = dict(os.environ, RC_COMPOSE_PLAYER_NATIVE_ONLY="1")


def output(*command):
    return subprocess.check_output(command, cwd=ROOT, env=ENV, text=True).strip()


def run(*command):
    subprocess.run(command, cwd=ROOT, env=ENV, check=True, stdout=sys.stderr)


def extract(modules, directory, sdk, imports=()):
    for module in modules:
        run(
            *SWIFT, "symbolgraph-extract", "-module-name", module,
            "-target", f"{platform.machine()}-apple-macosx14.0",
            "-sdk", sdk, "-output-dir", str(directory),
            "-minimum-access-level", "public", "-skip-synthesized-members", *imports,
        )


def graphs(directory):
    for file in directory.glob("*.symbols.json"):
        origin, _, extension_of = file.name.removesuffix(".symbols.json").partition("@")
        for symbol in json.loads(file.read_text())["symbols"]:
            if symbol.get("declarationFragments"):
                yield origin, extension_of, symbol


def declaration(symbol):
    return " ".join("".join(
        fragment["spelling"] for fragment in symbol["declarationFragments"]
    ).split())


def aliased_nominal(symbol, nominal_types):
    target = None
    on_right = False
    for fragment in symbol["declarationFragments"]:
        spelling = fragment["spelling"]
        if not on_right:
            on_right = "=" in spelling
        elif fragment["kind"] == "typeIdentifier":
            target = nominal_types.get(fragment.get("preciseIdentifier"))
        elif spelling != ".":
            break
    return target


def remote_inventory(directory):
    direct = []
    nominal_types = {}
    members = defaultdict(list)
    for module, extended_module, symbol in graphs(directory):
        path = tuple(symbol["pathComponents"])
        if module == AUTHORING:
            direct.append(symbol)
            continue
        if not extended_module:
            nominal_types[symbol["identifier"]["precise"]] = (module, path)
        if len(path) > 1:
            members[(extended_module or module, path[0])].append((module, path, symbol))

    inventory = defaultdict(set)
    for symbol in direct:
        inventory[".".join(symbol["pathComponents"])].add((AUTHORING, declaration(symbol)))

    # RemoteView inherits the base authoring protocol. Exported typealiases expose the
    # members of their underlying type, which can be nested or extended by another module.
    view = "RemoteView"
    inherited = {view: (BASE_AUTHORING, (view,))}
    for symbol in direct:
        if symbol["kind"]["identifier"] == "swift.typealias":
            nominal = aliased_nominal(symbol, nominal_types)
            if nominal:
                inherited[".".join(symbol["pathComponents"])] = nominal

    for alias, (owner, nominal) in inherited.items():
        for module, path, symbol in members[(owner, nominal[0])]:
            if path[:len(nominal)] == nominal and len(path) > len(nominal):
                public_path = ".".join((alias, *path[len(nominal):]))
                inventory[public_path].add((module, declaration(symbol)))
    return inventory


def watched_families(cases):
    return {row["apple"] for row in cases if "apple" in row} | {
        family for row in cases for family in row.get("watchAlso", [])
    }


def apple_snapshot(directory, cases):
    watched = watched_families(cases)
    symbols = defaultdict(set)
    for _, _, symbol in graphs(directory):
        path = ".".join(symbol["pathComponents"])
        family = path.split("(")[0]
        if family in watched:
            symbols[family].add(declaration(symbol))
    # Canonical order makes snapshot diffs independent of compiler traversal. O(n log n).
    return {
        "xcode": output("xcodebuild", "-version").splitlines()[0].removeprefix("Xcode "),
        "macosSDK": output(*MACOS_SDK, "--show-sdk-version"),
        "declarations": {family: sorted(symbols[family]) for family in sorted(watched)},
    }


def code(text):
    return chr(96) + text.replace("|", r"\|") + chr(96)


def render(inventory, cases, apple):
    chapters = defaultdict(list)
    for row in cases:
        chapters[row["section"]].append(row)

    apple_api = json.dumps(apple["declarations"], sort_keys=True)
    reference_digest = hashlib.sha256(apple_api.encode()).hexdigest()[:12]
    lines = [
        "# SwiftUI authoring compatibility",
        "",
        "<!-- Generated by scripts/swiftui-compatibility.py. -->",
        "",
        f"Apple signature reference: Xcode {apple['xcode']}, macOS SDK {apple['macosSDK']}.",
        "The [Apple snapshot](swiftui-apple-api.json) contains the watched overload families.",
        f"Reference signatures: {code(reference_digest)}.",
        "Supported scenarios are scoped by the behavior and evidence columns. Unlisted cases",
        "have no parity claim. See [update and test instructions](RC_SWIFT_AUTHORING.md#maintaining-compatibility).",
        "",
    ]
    for chapter, rows in chapters.items():
        lines.extend([
            f"## {chapter}", "",
            "| Apple SwiftUI | Remote Compose | Compatibility | Behavior | Tests |",
            "| --- | --- | --- | --- | --- |",
        ])
        for row in rows:
            reference = code(row["apple"]) if "apple" in row else "—"
            if "documentation" in row:
                reference = f"[{reference}](https://developer.apple.com/documentation/swiftui/{row['documentation']})"
            remote = "<br>".join(code(path) for path in row.get("remote", [])) or "—"
            tests = "<br>".join(code(test) for test in row.get("tests", [])) or "—"
            lines.append(f"| {reference} | {remote} | {row['status']} | {row['behavior']} | {tests} |")
        lines.append("")

    lines.extend([
        "## Remote authoring declarations", "",
        "Compiler inventory for the authoring module, its exported aliases and the inherited",
        "authoring view protocol for the selected macOS target. Compiler-synthesized members are",
        "excluded. Overloads retain parameter labels, types and default values.",
        "The module column identifies the declaration owner when a name has several overloads.",
        "",
        "<details>", "<summary>Public declarations</summary>", "",
        "| API | Declaration | Module |",
        "| --- | --- | --- |",
    ])
    # Stable order keeps generated diffs local to the changed API. O(n log n), off the player path.
    for path, declarations in sorted(inventory.items()):
        for module, signature in sorted(declarations):
            lines.append(f"| {code(path)} | {code(signature)} | {code(module)} |")
    return "\n".join([*lines, "", "</details>", ""])


def validate(inventory, cases, apple):
    if watched_families(cases) != apple["declarations"].keys():
        raise ValueError("Apple watch list changed. Run with --refresh-apple.")
    for family, overloads in apple["declarations"].items():
        if not overloads:
            raise ValueError(f"Apple SDK declares no {family}. Check the selected SDK and case.")
    case_tests = {
        name for test_file in (ROOT / "Tests").rglob("*.swift")
        for name in re.findall(r"@Test(?:\([^\n]*\))?\s+func\s+(\w+)", test_file.read_text())
    }
    for row in cases:
        for name in row.get("tests", []):
            if name not in case_tests:
                raise ValueError(f"Compatibility test disappeared: {name}")
        for path in row.get("remote", []):
            if path not in inventory:
                raise ValueError(f"Remote declaration disappeared: {path}")
        for path in row.get("missingRemote", []):
            if path in inventory:
                raise ValueError(f"Remote declaration now exists: {path}. Review its compatibility.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="fail if the generated catalog is stale")
    mode.add_argument("--refresh-apple", action="store_true", help="refresh watched API from the selected Xcode SDK")
    args = parser.parse_args()
    cases = json.loads(CASES.read_text())
    sdk = output(*MACOS_SDK, "--show-sdk-path")
    run(*SWIFT, "build", "--target", AUTHORING)
    bin_path = Path(output(*SWIFT, "build", "--show-bin-path"))
    with TemporaryDirectory(prefix="rc-swiftui-api-") as temporary:
        directory = Path(temporary)
        extract(AUTHORING_MODULES, directory, sdk, ("-I", str(bin_path), "-I", str(bin_path / "Modules")))
        inventory = remote_inventory(directory)
        if args.refresh_apple:
            apple_dir = directory / "apple"
            apple_dir.mkdir()
            extract(APPLE_MODULES, apple_dir, sdk)
            apple = apple_snapshot(apple_dir, cases)
        else:
            apple = json.loads(APPLE_API.read_text())

    validate(inventory, cases, apple)
    catalog = render(inventory, cases, apple)
    if args.check and CATALOG.read_text() != catalog:
        raise ValueError("Compatibility catalog is stale. Run scripts/swiftui-compatibility.py.")
    if args.refresh_apple:
        APPLE_API.write_text(json.dumps(apple, indent=2, ensure_ascii=False) + "\n")
    if not args.check:
        CATALOG.write_text(catalog)
    print(f"SwiftUI compatibility: {len(cases)} cases, {sum(map(len, inventory.values()))} declarations")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
