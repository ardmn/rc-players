#!/usr/bin/env python3
"""Generate the authoring API catalog from Swift symbol graphs."""

import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import io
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
TARGET_SCOPE = DESIGN / "swiftui-target-scope.json"
TARGET_CATALOG = DESIGN / "RC_SWIFTUI_TARGET_API.md"
WIRE_SCHEMA = ROOT / "third_party/remote-generator/src/main/resources/schema/operations.json"
APPLE_API = DESIGN / "swiftui-apple-api.json"
CATALOG = DESIGN / "RC_SWIFTUI_COMPATIBILITY.md"
APPLE_CSV = DESIGN / "RC_SWIFTUI_APPLE_API.csv"
AUTHORING = "RcCreationSwiftUI"
BASE_AUTHORING = "RcCreation"
AUTHORING_MODULES = (AUTHORING, BASE_AUTHORING, "RcCreationFoundation", "RcCreationAppleUI")
APPLE_MODULES = ("SwiftUI", "SwiftUICore")
AUTHORING_TARGET = f"{platform.machine()}-apple-macosx14.0"
APPLE_TARGETS = (
    ("macOS", "macosx", "arm64-apple-macosx14.0"),
    ("iOS", "iphoneos", "arm64-apple-ios17.0"),
    ("Mac Catalyst", "macosx", "arm64-apple-ios17.0-macabi"),
    ("tvOS", "appletvos", "arm64-apple-tvos17.0"),
    ("watchOS", "watchos", "arm64_32-apple-watchos10.0"),
    ("visionOS", "xros", "arm64-apple-xros1.0"),
)
APPLE_SOURCE_COLUMNS = ("Module", "Apple API", "Kind", "Declaration", "SDK platforms")
APPLE_DECLARATIONS = "declarations"
SDK_VERSIONS = "sdks"
MISSING_WATCHED_FAMILIES = "missingWatchedFamilies"
BEFORE = "before"
AFTER = "after"
MACOS_SDK = ("xcrun", "--sdk", "macosx")
SWIFT = (*MACOS_SDK, "swift")
ENV = dict(os.environ, RC_COMPOSE_PLAYER_NATIVE_ONLY="1")


def output(*command):
    return subprocess.check_output(command, cwd=ROOT, env=ENV, text=True).strip()


def run(*command):
    subprocess.run(command, cwd=ROOT, env=ENV, check=True, stdout=sys.stderr)


def extract(modules, directory, sdk, imports=(), target=AUTHORING_TARGET):
    for module in modules:
        run(
            *SWIFT, "symbolgraph-extract", "-module-name", module,
            "-target", target,
            "-sdk", sdk, "-output-dir", str(directory),
            "-minimum-access-level", "public", "-skip-synthesized-members", *imports,
        )


def symbol_graphs(directory):
    for file in directory.glob("*.symbols.json"):
        origin, _, extension_of = file.name.removesuffix(".symbols.json").partition("@")
        yield origin, extension_of, json.loads(file.read_text())


def graphs(directory):
    for origin, extension_of, graph in symbol_graphs(directory):
        for symbol in graph["symbols"]:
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


def apple_inventory(directory, sdk_platform):
    symbols = {}
    conformances = defaultdict(set)
    for origin, _, graph in symbol_graphs(directory):
        for symbol in graph["symbols"]:
            path = symbol["pathComponents"]
            available = all(
                item.get("domain") not in (None, sdk_platform)
                or not (item.get("isUnconditionallyUnavailable") or item.get("obsoleted"))
                for item in symbol.get("availability", [])
            )
            if available and symbol["accessLevel"] in ("public", "open"):
                symbols[symbol["identifier"]["precise"]] = (origin, symbol)
        for relationship in graph["relationships"]:
            if relationship["kind"] == "conformsTo":
                conformances[relationship["target"]].add(relationship["source"])
    view_id = next(key for key, (_, symbol) in symbols.items() if symbol["pathComponents"] == ["View"])
    return symbols, conformances[view_id]


def apple_snapshot(symbols, view_conformers, cases):
    watched = watched_families(cases)
    declarations = defaultdict(set)
    label_forms = defaultdict(set)
    view_methods = defaultdict(set)
    view_types = set()
    concrete_kinds = {"swift.struct", "swift.class", "swift.enum"}
    for identifier, (_, symbol) in symbols.items():
        components = symbol["pathComponents"]
        path = ".".join(components)
        if any(name.startswith("_") for name in components):
            continue
        family = path.split("(")[0]
        kind = symbol["kind"]["identifier"]
        if identifier in view_conformers and len(components) == 1 and kind in concrete_kinds:
            view_types.add(path)
        if kind == "swift.method" and len(components) == 2 and components[0] == "View":
            view_methods[family].add(path)
        if family in watched and symbol.get("declarationFragments"):
            declarations[family].add(declaration(symbol))
            if "(" in path:
                label_forms[family].add(path)

    # Canonical order makes snapshot diffs independent of compiler traversal. O(n log n).
    xcode, build = output("xcodebuild", "-version").splitlines()
    return {
        "xcode": xcode.removeprefix("Xcode "),
        "xcodeBuild": build.removeprefix("Build version "),
        "macosSDK": output(*MACOS_SDK, "--show-sdk-version"),
        APPLE_DECLARATIONS: {family: sorted(declarations[family]) for family in sorted(watched)},  # lint-ok: canonical SDK replays, O(n log n)
        "labelForms": {family: sorted(label_forms[family]) for family in sorted(watched)},
        "viewTypes": sorted(view_types),
        "viewMethods": {family: len(view_methods[family]) for family in sorted(view_methods)},
    }


def capture_apple(directory, cases):
    platform_versions = {}
    declarations = defaultdict(set)
    for sdk_platform, sdk_name, target in APPLE_TARGETS:
        graph_dir = directory / target
        graph_dir.mkdir()
        sdk = output("xcrun", "--sdk", sdk_name, "--show-sdk-path")
        platform_versions[sdk_platform] = output("xcrun", "--sdk", sdk_name, "--show-sdk-version")
        # Catalyst headers and its SwiftUI interface live in the iOSSupport overlay.
        framework_search = ()
        if sdk_platform == "Mac Catalyst":
            framework_search = ("-Fsystem", str(Path(sdk) / "System/iOSSupport/System/Library/Frameworks"))
        extract(APPLE_MODULES, graph_dir, sdk, framework_search, target=target)
        availability_platform = "macCatalyst" if sdk_platform == "Mac Catalyst" else sdk_platform
        symbols, view_conformers = apple_inventory(graph_dir, availability_platform)
        present_modules = {origin for origin, _ in symbols.values()}
        if not set(APPLE_MODULES) <= present_modules:
            raise ValueError(f"Incomplete SwiftUI symbol graph for {sdk_platform}: {present_modules}.")
        if sdk_platform == "macOS":
            snapshot = apple_snapshot(symbols, view_conformers, cases)
        for origin, symbol in symbols.values():
            if not symbol.get("declarationFragments"):
                continue
            path = ".".join(symbol["pathComponents"])
            kind = symbol["kind"]["identifier"].removeprefix("swift.")
            declarations[(origin, path, kind, declaration(symbol))].add(sdk_platform)

    # Preserve one row for each distinct public declaration across the SDKs. O(n log n).
    source = [
        (*entry, ", ".join(sorted(platforms)))
        for entry, platforms in sorted(declarations.items(), key=lambda item: (item[0][1], item[0]))
    ]
    snapshot["fullCatalog"] = {
        SDK_VERSIONS: platform_versions,
        "targets": {name: target for name, _, target in APPLE_TARGETS},
        "rows": len(source),
        "sha256": source_digest(source),
    }
    return snapshot, source


def source_digest(rows):
    return hashlib.sha256(json.dumps(rows, ensure_ascii=False).encode()).hexdigest()


def full_catalog_csv(source, cases):
    audited = {row["apple"]: row for row in cases if "apple" in row}
    stream = io.StringIO()
    writer = csv.writer(stream, lineterminator="\n")
    writer.writerow((*APPLE_SOURCE_COLUMNS, "Family review", "Remote API", "Matching labels", "Apple comparison tests"))
    for module, path, kind, signature, sdk_platforms in source:
        case = audited.get(path.split("(")[0])
        if case is None:
            writer.writerow((module, path, kind, signature, sdk_platforms, "Unreviewed", "", "", ""))
            continue
        remote = case.get("remote", [])
        signature_labels = path.rsplit(".", 1)[-1]
        labels = ""
        if "(" in signature_labels:
            labels = "Yes" if any(signature_labels == api.rsplit(".", 1)[-1] for api in remote) else "No"
        writer.writerow((
            module, path, kind, signature, sdk_platforms, case["status"], "; ".join(remote),
            labels, "; ".join(case.get("referenceTests", [])),
        ))
    return stream.getvalue()


def recorded_catalog_source(apple):
    catalog = apple.get("fullCatalog")
    if catalog is None:
        raise ValueError("Full Apple SDK catalog is missing. Run with --refresh-apple.")
    with APPLE_CSV.open(newline="") as file:
        rows = csv.DictReader(file)
        source = [tuple(row[column] for column in APPLE_SOURCE_COLUMNS) for row in rows]
    if len(source) != catalog["rows"] or source_digest(source) != catalog["sha256"]:
        raise ValueError("Apple SDK catalog source changed. Run with --refresh-apple.")
    return source


def apple_catalog_changes(previous, previous_source, current, current_source):
    def by_declaration(source):
        return {tuple(row[:4]): row[4] for row in source}

    def sdk_info(snapshot):
        return {
            **{key: snapshot[key] for key in ("xcode", "xcodeBuild")},
            SDK_VERSIONS: snapshot["fullCatalog"][SDK_VERSIONS],
        }

    before = by_declaration(previous_source)
    after = by_declaration(current_source)
    added = []
    removed = []
    platform_changes = []
    for entry in sorted(before.keys() | after.keys()):  # lint-ok: reproducible SDK diffs, O(n log n)
        if entry not in before:
            added.append((*entry, after[entry]))
        elif entry not in after:
            removed.append((*entry, before[entry]))
        elif before[entry] != after[entry]:
            platform_changes.append({
                **dict(zip(APPLE_SOURCE_COLUMNS[:4], entry)),
                BEFORE: before[entry],
                AFTER: after[entry],
            })
    return {
        BEFORE: sdk_info(previous),
        AFTER: sdk_info(current),
        "added": added,
        "removed": removed,
        MISSING_WATCHED_FAMILIES: missing_watched_families(current),
        "platformMembershipChanged": platform_changes,
    }


def missing_watched_families(apple):
    # The snapshot already stores watched declarations in canonical order.
    return [name for name, overloads in apple[APPLE_DECLARATIONS].items() if not overloads]


def fraction(count, total):
    if not total:
        return "—"
    percent = f"{100 * count / total:.1f}".removesuffix(".0")
    return f"{count}/{total} ({percent}%)"


def label_coverage(row, apple):
    forms = apple["labelForms"].get(row.get("apple"), [])
    remote_methods = {path.rsplit(".", 1)[-1] for path in row.get("remote", [])}
    matches = sum(path.rsplit(".", 1)[-1] in remote_methods for path in forms)
    return fraction(matches, len(forms))


def render_scenarios(cases):
    lines = [
        "## Supported scenarios for partial APIs", "",
        "Each score counts the scenarios listed in its row. Every scenario has equal weight.",
        "These are scoped comparisons, so different rows can measure different behaviors.", "",
        "| SwiftUI API | Supported | Works | Gap |",
        "| --- | --- | --- | --- |",
    ]
    for row in cases:
        scenarios = row.get("scenarios")
        if scenarios:
            supported = [scenario for scenario, works in scenarios.items() if works]
            gaps = [scenario for scenario, works in scenarios.items() if not works]
            lines.append(
                f"| {code(row['apple'])} | {fraction(len(supported), len(scenarios))} "
                f"| {'<br>'.join(supported)} | {'<br>'.join(gaps)} |"
            )
    return [*lines, ""]


def render_apple_index(cases, apple):
    reviews = {row["apple"]: row["status"] for row in cases if "apple" in row}
    reviewed_types = {family.split(".")[0] for family in reviews}
    view_types = apple["viewTypes"]
    view_methods = apple["viewMethods"]
    reviewed_method_count = sum(family in reviews for family in view_methods)
    reviewed_type_count = sum(view in reviewed_types for view in view_types)
    lines = [
        "## Apple SDK inventory", "",
        f"- View types with a reviewed case: {fraction(reviewed_type_count, len(view_types))}.",
        f"- View method families reviewed: {fraction(reviewed_method_count, len(view_methods))}.",
        f"- The method families contain {sum(view_methods.values())} distinct external label forms.",
        "",
        "View types are concrete top-level types whose SDK symbol graphs record a View conformance.",
        "This includes public generic wrappers. View methods are instance methods declared on View.",
        "The index uses the macOS SDK and excludes underscored and unavailable declarations.",
        "A reviewed type has at least one case above. APIs marked Unreviewed still need an audit.",
        "",
        "<details>", "<summary>Apple View types</summary>", "",
        "| Type | Review |", "| --- | --- |",
    ]
    for view in view_types:
        review = "See cases above" if view in reviewed_types else "Unreviewed"
        lines.append(f"| {code(view)} | {review} |")
    lines.extend([
        "", "</details>", "", "<details>", "<summary>Apple View methods</summary>", "",
        "| API family | Label forms | Review |", "| --- | ---: | --- |",
    ])
    for family, forms in view_methods.items():
        lines.append(f"| {code(family)} | {forms} | {reviews.get(family, 'Unreviewed')} |")
    return [*lines, "", "</details>", ""]


def code(text):
    return chr(96) + text.replace("|", r"\|") + chr(96)


def render_target_scope(stages, cases, source):
    apple_families = {path.split("(")[0] for _, path, _, _, _ in source}
    operations = {operation["name"] for operation in json.loads(WIRE_SCHEMA.read_text())["operations"]}
    reviewed = {row["apple"]: row for row in cases if "apple" in row}
    selected = set()
    for stage in stages:
        for target in stage["targets"]:
            families = target["families"]
            if len(set(families)) != len(families) or selected.intersection(families):
                raise ValueError(f"A target SwiftUI family appears more than once: {families}")
            if missing := set(families) - apple_families:
                raise ValueError(f"Target SwiftUI families missing from the Apple SDK catalog: {sorted(missing)}")
            if missing := set(target["wire"]) - operations:
                raise ValueError(f"Target operations missing from the Remote Compose schema: {sorted(missing)}")
            selected.update(families)

    scoped_reviews = [reviewed[family] for family in selected if family in reviewed]
    with_tests = sum(bool(case.get("tests")) for case in scoped_reviews)
    with_reference = sum(bool(case.get("referenceTests")) for case in scoped_reviews)
    lines = [
        "# Target SwiftUI authoring API", "",
        "<!-- Generated by scripts/swiftui-compatibility.py from swiftui-target-scope.json. -->",
        "",
        f"**{len(selected)} selected Apple API families. The goal is 100% compatibility for the contracts below.**",
        "",
        "SwiftUI signatures and behavior define the public contract for RcCreationSwiftUI.",
        "RcCreation writes the document with RcWireOperations, the",
        "[wire operations generated from the JSON schema](RC_CODEGEN.md).",
        "Apple SwiftUI supplies the reference for comparisons.",
        "",
        "| Evidence in the existing audit | Selected families |",
        "| --- | ---: |",
        f"| Reviewed | {len(scoped_reviews)}/{len(selected)} |",
        f"| Linked to an automated test | {with_tests}/{len(selected)} |",
        f"| Linked to a direct Apple comparison | {with_reference}/{len(selected)} |",
        "",
        "The counts describe existing evidence. Each row below defines the promised portion of the",
        "named API families. Acceptance requires all scenarios in that portion to pass.",
        "",
        "## Acceptance", "",
        "1. Compile equivalent Apple and Remote examples for the selected overloads, with matching",
        "   external labels, defaults and type semantics expressed through Remote types.",
        "2. Compare layout and drawing to Apple SwiftUI. Check input, state updates and animation on",
        "   the promised playback targets. An animation test observes the timeline and retargeting.",
        "   Verify decorative styles in light and dark appearance and under a scoped application theme.",
        "3. Keep a case open when a default, overload or behavior in its contract still differs.",
        "   Partial evidence in the [compatibility audit](RC_SWIFTUI_COMPATIBILITY.md) can guide subsequent tests.",
        "",
    ]
    for stage in stages:
        lines.extend([
            f"## {stage['title']}", "", stage["description"], "",
            "| SwiftUI families | Target contract | Remote Compose operations |",
            "| --- | --- | --- |",
        ])
        for target in stage["targets"]:
            families = "<br>".join(code(family) for family in target["families"])
            wire = ", ".join(code(operation) for operation in target["wire"])
            scope = target["scope"].replace("|", r"\|")
            lines.append(f"| {families} | {scope} | {wire} |")
        lines.append("")

    lines.extend([
        "## Application theme", "",
        "Decorative control roles and tint follow the application's selected theme and subtree overrides.",
        "RemoteAppleTheme provides scoped palettes. The player resolves adaptive ColorTheme colors",
        "and can receive updated app palette roles through named color variables.",
        "Verify control appearance, nested theme inheritance and that changing color preserves",
        "the control's enabled state and action contract.", "",
        "## Scope boundaries", "",
        "- Full List, lazy collection containers, live collection identity and row editing are deferred.",
        "- App and scene lifecycle, navigation, presentation, system integrations and Liquid Glass",
        "  are outside this document-authoring target.",
        "- Remote Compose-specific facilities such as StateLayout, RemoteSwitch and RemoteIf are",
        "  portable runtime logic. They can complement the facade independently of Apple API coverage.",
        "- SwiftUI closures used by the supported calls have a portable document or host-side action",
        "  contract. General SwiftUI lifecycle and arbitrary executable Swift in a document are",
        "  outside the selected contracts.",
        "",
        "The [full Apple API CSV](RC_SWIFTUI_APPLE_API.csv) remains the source catalog.",
        "Update [the selected scope](swiftui-target-scope.json) and rerun the generator to change the target.",
        "",
    ])
    return "\n".join(lines)


def render(inventory, cases, apple, source):
    chapters = defaultdict(list)
    for row in cases:
        chapters[row["section"]].append(row)

    apple_api = json.dumps(apple, sort_keys=True)
    counts = Counter(row["status"] for row in cases)
    case_summary = ", ".join(f"{count} {status.lower()}" for status, count in counts.items())
    full_catalog = apple["fullCatalog"]
    apple_families = {path.split("(")[0] for _, path, _, _, _ in source}
    reviewed = [row for row in cases if row.get("apple") in apple_families]
    with_remote = sum(bool(row.get("remote")) for row in reviewed)
    with_tests = sum(bool(row.get("tests")) for row in reviewed)
    with_reference = sum(bool(row.get("referenceTests")) for row in reviewed)
    reference_tests = {test for row in reviewed for test in row.get("referenceTests", [])}
    sdk_names = ", ".join(f"{name} {version}" for name, version in full_catalog["sdks"].items())
    reference_digest = hashlib.sha256(apple_api.encode()).hexdigest()[:12]
    lines = [
        "# SwiftUI authoring compatibility",
        "",
        "<!-- Generated by scripts/swiftui-compatibility.py. -->",
        "",
        f"Apple signature reference: Xcode {apple['xcode']} ({apple['xcodeBuild']}), macOS SDK {apple['macosSDK']}.",
        f"The [full Apple API table](RC_SWIFTUI_APPLE_API.csv) contains {full_catalog['rows']} public declarations.",
        "The [target API scope](RC_SWIFTUI_TARGET_API.md) lists the selected compatibility contracts.",
        f"The full table uses SDKs for {sdk_names}.",
        "Overloads have separate rows in the CSV. Review describes the family, and Unreviewed",
        "means the family has not been assessed. The table includes public declarations emitted",
        "by the SwiftUI and SwiftUICore symbol graphs, excluding compiler-synthesized members.",
        "The [Apple snapshot](swiftui-apple-api.json) records the watched overload families.",
        f"Reference signatures: {code(reference_digest)}.",
        f"**{len(cases)} reviewed cases** ({case_summary}).",
        "Comparable describes the stated scenario. Full SwiftUI parity requires broader verification.",
        "",
        "## Audit progress and test evidence",
        "",
        f"The six Apple SDKs contain {len(apple_families)} API families after grouping overloads by name.",
        "This total includes app, scene and platform APIs alongside view authoring.",
        "",
        "| Measure | Count |",
        "| --- | ---: |",
        f"| SDK families reviewed | {fraction(len(reviewed), len(apple_families))} |",
        f"| Reviewed families with a documented Remote counterpart | {fraction(with_remote, len(reviewed))} |",
        f"| Reviewed cases linked to an automated test | {fraction(with_tests, len(reviewed))} |",
        f"| Reviewed cases with a direct Apple comparison | {fraction(with_reference, len(reviewed))} |",
        "",
        "These figures measure audit progress and linked evidence. A counterpart may support only",
        "some scenarios. An unreviewed family may already have an equivalent in the Remote API.",
        f"{len(reference_tests)} distinct differential tests cover the direct Apple comparisons.",
        "",
        "**Matching labels** counts distinct declaration forms from the macOS SwiftUI SDK whose",
        "external labels match a mapped Remote declaration. Types and defaults have separate contracts.",
        "A call can still work through defaults or a different signature when this column reports zero.",
        "",
        "See the [Apple SDK inventory](#apple-sdk-inventory) and",
        "[update and test instructions](RC_SWIFT_AUTHORING.md#maintaining-compatibility).",
        "",
    ]
    for chapter, rows in chapters.items():
        lines.extend([
            f"## {chapter}", "",
            "| Apple SwiftUI | Remote Compose | Compatibility | Matching labels | Behavior | Tests |",
            "| --- | --- | --- | --- | --- | --- |",
        ])
        for row in rows:
            reference = code(row["apple"]) if "apple" in row else "—"
            if "documentation" in row:
                reference = f"[{reference}](https://developer.apple.com/documentation/swiftui/{row['documentation']})"
            remote = "<br>".join(code(path) for path in row.get("remote", [])) or "—"
            reference_tests = set(row.get("referenceTests", []))
            tests = "<br>".join(
                f"{code(test)} (Apple comparison)" if test in reference_tests else code(test)
                for test in row.get("tests", [])
            ) or "—"
            lines.append(f"| {reference} | {remote} | {row['status']} | {label_coverage(row, apple)} | {row['behavior']} | {tests} |")
        lines.append("")

    lines.extend(render_scenarios(cases))
    lines.extend(render_apple_index(cases, apple))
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


def validate(inventory, cases, apple, *, preview=False):
    if watched_families(cases) != apple[APPLE_DECLARATIONS].keys():
        raise ValueError("Apple watch list changed. Run with --refresh-apple.")
    if not preview:
        missing = missing_watched_families(apple)
        if missing:
            raise ValueError(f"Apple SDK declares no {missing[0]}. Check the selected SDK and case.")
    case_tests = {
        name for test_file in (ROOT / "Tests").rglob("*.swift")
        for name in re.findall(r"@Test(?:\([^\n]*\))?\s+func\s+(\w+)", test_file.read_text())
    }
    for row in cases:
        tests = row.get("tests", [])
        if not set(row.get("referenceTests", ())) <= set(tests):
            raise ValueError(f"Apple comparison must be listed among case tests: {row['apple']}")
        for name in tests:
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
    mode.add_argument("--refresh-apple", action="store_true", help="refresh the public API from the selected Xcode SDKs")
    mode.add_argument("--check-apple", action="store_true", help="re-extract the reference SDKs and verify the checked-in results")
    parser.add_argument("--output-dir", type=Path, help="write a refreshed catalog and SDK changes to this directory")
    args = parser.parse_args()
    if args.output_dir is not None and not args.refresh_apple:
        parser.error("--output-dir requires --refresh-apple")
    preview = args.output_dir is not None
    destination = args.output_dir.resolve() if preview else DESIGN
    changes_name = "swiftui-sdk-changes.json"
    if preview and destination == DESIGN.resolve():
        parser.error("--output-dir must leave docs/design unchanged")
    if preview and any(
        (destination / name).is_symlink()
        for name in (CATALOG.name, TARGET_CATALOG.name, APPLE_CSV.name, APPLE_API.name, changes_name)
    ):
        parser.error("--output-dir contains a generated file symlink")
    recorded = None
    if not args.refresh_apple or preview:
        recorded = json.loads(APPLE_API.read_text())
    if args.check_apple:
        selected = output("xcodebuild", "-version").splitlines()[-1].removeprefix("Build version ")
        if selected != recorded["xcodeBuild"]:
            raise ValueError(f"Select Xcode build {recorded['xcodeBuild']} to reproduce the Apple snapshot.")
    cases = json.loads(CASES.read_text())
    sdk = output(*MACOS_SDK, "--show-sdk-path")
    run(*SWIFT, "build", "--target", AUTHORING)
    bin_path = Path(output(*SWIFT, "build", "--show-bin-path"))
    with TemporaryDirectory(prefix="rc-swiftui-api-") as temporary:
        directory = Path(temporary)
        extract(AUTHORING_MODULES, directory, sdk, ("-I", str(bin_path), "-I", str(bin_path / "Modules")))
        inventory = remote_inventory(directory)
        if args.refresh_apple or args.check_apple:
            apple, source = capture_apple(directory, cases)
        else:
            apple = recorded
            source = recorded_catalog_source(apple)

    validate(inventory, cases, apple, preview=preview)
    catalog = render(inventory, cases, apple, source)
    target_catalog = render_target_scope(json.loads(TARGET_SCOPE.read_text()), cases, source)
    full_csv = full_catalog_csv(source, cases)
    if args.check_apple and apple != recorded:
        raise ValueError("Re-extracted Apple SDK declarations differ from the checked-in snapshot.")
    checking = args.check or args.check_apple
    if preview:
        changes = apple_catalog_changes(recorded, recorded_catalog_source(recorded), apple, source)
        destination.mkdir(parents=True, exist_ok=True)
        (destination / changes_name).write_text(
            json.dumps(changes, indent=2, ensure_ascii=False) + "\n"
        )
        print(
            f"Apple SDK changes ({recorded['xcodeBuild']} → {apple['xcodeBuild']}): "
            f"{len(changes['added'])} added, {len(changes['removed'])} removed, "
            f"{len(changes['platformMembershipChanged'])} with platform membership changes"
        )
        missing = changes[MISSING_WATCHED_FAMILIES]
        if missing:
            print("Watched families requiring review: " + ", ".join(missing))
    if args.refresh_apple:
        (destination / APPLE_API.name).write_text(json.dumps(apple, indent=2, ensure_ascii=False) + "\n")
    for file, content in ((CATALOG, catalog), (TARGET_CATALOG, target_catalog), (APPLE_CSV, full_csv)):
        if checking:
            if file.read_text() != content:
                raise ValueError(f"{file.name} is stale. Run scripts/swiftui-compatibility.py.")
        else:
            (destination / file.name).write_text(content)
    print(
        f"SwiftUI compatibility: {len(source)} Apple declarations, "
        f"{len(cases)} reviewed cases, {sum(map(len, inventory.values()))} Remote declarations"
    )


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
