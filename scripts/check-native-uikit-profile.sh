#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "$#" -gt 0 ]; then
  profile="$1"
  if [ ! -f "$profile" ]; then
    echo "native UIKit profile not found: $profile" >&2
    exit 1
  fi
else
  profile="$repo_root/rc-player/compose/build/distributions/RcNativePlayerUIKit.profile.json"
  if [ ! -f "$profile" ]; then
    profile="$repo_root/distribution/native-uikit/profile.json"
  fi
fi

python3 - "$profile" "$repo_root" <<'PY'
import json
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
repo = pathlib.Path(sys.argv[2])
profile = json.loads(path.read_text())

assert profile["schemaVersion"] == 1
assert profile["profileId"] == "rc-native-uikit-core-v1"
assert profile["maturity"] == "experimental"
assert profile["product"] == "RcNativePlayerUIKit"
assert profile["replacesCmpPlayer"] is False
assert profile["releaseVersion"]
assert profile["sourceRevision"]
if path.name == "RcNativePlayerUIKit.profile.json":
    assert "@" not in profile["releaseVersion"]
    assert "@" not in profile["sourceRevision"]

platform = profile["platforms"]
assert platform == [{
    "os": "iOS",
    "minimumVersion": "13.0",
    "deviceArchitectures": ["arm64"],
    "simulatorArchitectures": ["arm64"],
}]

assert profile["runtime"] == {
    "ui": "UIKit/CoreGraphics/CoreText",
    "decoderBridge": "pure Swift",
    "retainedSession": True,
    "frameScheduling": ["static", "continuous"],
}, "runtime must match the reviewed core-v1 implementation contract"
assert profile["compatibility"] == {
    "policy": "No source or binary compatibility guarantee before the profile leaves experimental status.",
    "unsupportedBehavior": "Compatible mode renders the supported subset with diagnostics; strict mode refuses it.",
    "migration": "Use RcComposePlayerSwiftUI for documents outside this profile; the native product is an independent pure-Swift implementation and never replaces or redirects the CMP product.",
}, "compatibility must match the reviewed experimental migration contract"

assert profile["nativeNodeKinds"] == [
    "root", "content", "canvas", "box", "row", "column", "text", "image", "custom",
], "nativeNodeKinds must match the reviewed core-v1 capability set"
assert profile["nativeDrawKinds"] == [
    "text", "save", "restore", "translate", "scale", "skew", "rotate",
    "clip-rect", "clip-path", "rect", "oval", "circle", "line", "round-rect",
    "arc", "sector", "path", "image", "texture",
], "nativeDrawKinds must match the reviewed core-v1 capability set"
assert profile["interaction"] == {
    "hostNamedValues": ["float", "string", "color"],
    "clickActions": ["single", "long", "double"],
    "pointerActions": ["down", "up", "cancel"],
    "semanticRoles": ["button"],
}, "interaction must match the reviewed core-v1 capability set"

fixture_entries = profile["verifiedFixtures"]
assert len(fixture_entries) == 7, "verifiedFixtures must contain exactly seven evidence entries"
assert len({item["id"] for item in fixture_entries}) == len(fixture_entries), (
    "verifiedFixtures identifiers must be unique"
)
fixtures = {item["id"]: item["coverage"] for item in fixture_entries}
assert fixtures == {
    "TitleCardRemote-640x480": [
        "modern-header", "layout", "native-text", "path", "named-action", "button", "swift-decode",
    ],
    "editable-text": [
        "legacy-header", "custom-component", "text-return", "swift-decode",
    ],
    "IndeterminateCircularProgress-400x400": [
        "canvas", "float-expressions", "continuous-time", "arc", "swift-decode",
    ],
    "CircularProgressRemote-384x384": [
        "canvas", "scalar-math", "circle", "arc", "swift-decode",
    ],
    "ArcProgressRemote-454x400": [
        "canvas", "integer-expressions", "color-expressions", "color-attributes", "arc", "swift-decode",
    ],
    "ImageBackgroundRemoteButton-454x200": [
        "bitmap-data", "texture", "image-attributes", "derived-text", "integer-action", "swift-decode",
    ],
    "host-density": [
        "deferred-density", "dynamic-text-size", "float-expressions", "swift-decode",
    ],
}, "verifiedFixtures must match the reviewed core-v1 evidence set"

limits = profile["defaultLimits"]
required_limits = {
    "wireDocumentBytes", "wireBlobBytes", "wireStringBytes", "wireTableEntries",
    "wirePaintWords", "wirePathWords", "wireCollectionEntries", "wireImageDimension",
    "wireOperations", "containerNesting", "expansionDepth", "expandedNodes",
    "nativeDocumentBytes", "nativeNodes", "nativeNesting", "nativeDrawCommands",
    "nativePathElements", "nativeTextBytes", "nativeCanvasDimension",
    "nativeCoordinateMagnitude", "nativeFrameWork", "nativeResourceBytes",
    "nativeTotalResourceBytes", "nativeResourceImageDimension", "nativeDecodedPixels",
    "nativeDecodedImageBytes", "nativeResourceCount",
}
assert required_limits == set(limits)
assert all(isinstance(value, int) and value > 0 for value in limits.values())

def integer_default(relative, pattern, *, declarations=None):
    source = (repo / relative).read_text()
    match = re.search(pattern, source if declarations is None else declarations)
    assert match, f"profile drift: {pattern!r} missing from {relative}"
    # A default may name a `static let` constant of the same file, e.g. `4 * longestDocumentTextBytes`.
    expression = re.sub(
        r"(?<![\w.])(?:RemoteComposeNativeExecutionLimits\.)?([A-Za-z]\w*)(?![\w.])",
        lambda name: f"({constant_expression(source, name.group(1), relative)})",
        match.group(1),
    )
    assert re.fullmatch(r"[\d_ *()]+", expression), f"unsupported limit expression: {expression}"
    return eval(expression.replace("_", ""), {"__builtins__": {}}, {})

def constant_expression(source, name, relative):
    match = re.search(rf"static let {name} = ([\d_ *]+)\n", source)
    assert match, f"profile drift: constant {name} missing from {relative}"
    return match.group(1).strip()

wire = "rc-player/protocol/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/protocol/RcWire.kt"
linker = "rc-player/runtime/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/runtime/RcDocumentLinker.kt"
native = "Sources/RcNativePlayerUIKit/NativeExecutionLimits.swift"
resources = "Sources/RcNativePlayerUIKit/NativeResources.swift"

native_source = (repo / native).read_text()
standard_init = re.search(r"(?ms)^  public init\(\) \{\n(.*?)^  \}", native_source)
override_init = re.search(r"(?ms)^  public init\(\n(.*?)^  \) throws \{", native_source)
native_defaults = re.search(r"(?ms)^  enum Defaults \{\n(.*?)^  \}", native_source)
assert standard_init and override_init and native_defaults, (
    f"profile drift: standard limits or their initializers missing from {native}"
)

def native_default(field, *, standard_argument=None):
    default = rf"Defaults\.{field}"
    argument = standard_argument or field
    assert re.search(rf"(?m)^ +{argument}: {default}[,)][ \t]*(?://[^\n]*)?$", standard_init.group(1)), (
        f"profile drift: standard initializer must use the default for {field}"
    )
    assert re.search(
        rf"(?m)^ +{field}: (?:Int|Double) = {default},?[ \t]*(?://[^\n]*)?$", override_init.group(1)
    ), f"profile drift: override initializer must use the default for {field}"
    return integer_default(
        native,
        rf"(?m)^ *(?:@usableFromInline )?static let {field}(?:: (?:Int|Double))? =\s*"
        r"([\w. *]+?)(?=[ \t]*(?://|$))",
        declarations=native_defaults.group(1),
    )

implemented_limits = {
    "wireDocumentBytes": integer_default(wire, r"maxDocumentBytes: Int = ([\d_ *]+)"),
    "wireBlobBytes": integer_default(wire, r"maxBlobBytes: Int = ([\d_ *]+)"),
    "wireStringBytes": integer_default(wire, r"maxStringBytes: Int = ([\d_ *]+)"),
    "wireTableEntries": integer_default(wire, r"maxTableEntries: Int = ([\d_ *]+)"),
    "wirePaintWords": integer_default(wire, r"maxPaintWords: Int = ([\d_ *]+)"),
    "wirePathWords": integer_default(wire, r"maxPathWords: Int = ([\d_ *]+)"),
    "wireCollectionEntries": integer_default(wire, r"maxCollectionEntries: Int = ([\d_ *]+)"),
    "wireImageDimension": integer_default(wire, r"maxImageDimension: Int = ([\d_ *]+)"),
    "wireOperations": integer_default(wire, r"maxOperations: Int = ([\d_ *]+)"),
    "containerNesting": integer_default(linker, r"MAX_NESTING_DEPTH = ([\d_ *]+)"),
    "expansionDepth": integer_default(linker, r"MAX_EXPANSION_DEPTH = ([\d_ *]+)"),
    "expandedNodes": integer_default(linker, r"MAX_EXPANDED_NODES = ([\d_ *]+)"),
    "nativeDocumentBytes": native_default("maximumDocumentBytes", standard_argument="uncheckedDocumentBytes"),
    "nativeNodes": native_default("maximumNodeCount"),
    "nativeNesting": native_default("maximumNestingDepth"),
    "nativeDrawCommands": native_default("maximumDrawCommandCount"),
    "nativePathElements": native_default("maximumPathElementCount"),
    "nativeTextBytes": native_default("maximumTextBytes"),
    "nativeCanvasDimension": native_default("maximumCanvasDimension"),
    "nativeCoordinateMagnitude": native_default("maximumCoordinateMagnitude"),
    "nativeFrameWork": native_default("maximumFrameWork"),
    "nativeResourceBytes": integer_default(resources, r"maximumResourceBytes: Int = ([\d_ *]+)"),
    "nativeTotalResourceBytes": integer_default(resources, r"maximumTotalBytes: Int = ([\d_ *]+)"),
    "nativeResourceImageDimension": integer_default(resources, r"maximumImageDimension: Int = ([\d_ *]+)"),
    "nativeDecodedPixels": integer_default(resources, r"maximumDecodedPixels: Int = ([\d_ *]+)"),
    "nativeDecodedImageBytes": integer_default(resources, r"maximumDecodedImageBytes: Int = ([\d_ *]+)"),
    "nativeResourceCount": integer_default(resources, r"maximumResourceCount: Int = ([\d_ *]+)"),
}
assert limits == implemented_limits, (
    f"profile defaultLimits {limits!r} do not match implementation defaults {implemented_limits!r}"
)

assert profile["densityContract"] == {
    "default": "density-1.0",
    "androidCompatibilityMode": "RemoteComposeNativePlayerAndroidCompatibility.enabled",
    "densityTypedGeometryReporting": "diagnostic",
}, "densityContract must match the reviewed native density policy"

# The profile points at the evidence rather than restating it, so a reader can run the same corpus
# and benchmarks the gate ran. A stale path here is drift.
evidence = profile["evidence"]
assert set(evidence) == {
    "fuzzCorpus", "coreBenchmark", "uikitBenchmark", "appkitBenchmark", "comparison", "ciArtifact",
}
assert evidence["ciArtifact"] == "native-performance-evidence"
for key, relative in evidence.items():
    if key == "ciArtifact":
        continue
    script = repo / relative
    assert script.is_file(), f"profile evidence {key} points at a missing script: {relative}"

distribution = profile["distribution"]
assert distribution == {
    "repositoryProduct": "RcNativePlayerUIKit",
    "standaloneArchive": "RcNativePlayerUIKit.swiftpackage.zip",
    "archiveChecksum": "RcNativePlayerUIKit.swiftpackage.zip.sha256",
    "profileAsset": "RcNativePlayerUIKit.profile.json",
    "profileChecksum": "RcNativePlayerUIKit.profile.json.sha256",
    "buildWorkflow": ".github/workflows/release.yml",
}, "distribution must match the reviewed core-v1 artifact contract"

source_checks = {
    "Package.swift": [
        "platforms: [.iOS(.v13), .macOS(.v12), .visionOS(.v1)]",
        '.library(name: "RcPlayerAppleFonts", targets: ["RcPlayerAppleFonts"])',
        '.library(name: "RcNativePlayerCore", targets: ["RcNativePlayerCore"])',
        '.library(name: "RcNativePlayerUIKit", targets: ["RcNativePlayerUIKit"])',
        'name: "RcNativePlayerUIKit", dependencies: ["RcNativePlayerCore", "RcPlayerAppleFonts"]',
    ],
    "distribution/native-uikit/Package.swift": [
        "platforms: [.iOS(.v13), .macOS(.v12), .visionOS(.v1)]",
        '.library(name: "RcPlayerAppleFonts", targets: ["RcPlayerAppleFonts"])',
        '.library(name: "RcNativePlayerCore", targets: ["RcNativePlayerCore"])',
        'name: "RcNativePlayerUIKit", dependencies: ["RcNativePlayerCore", "RcPlayerAppleFonts"]',
    ],
}
# Compared with whitespace collapsed, so a manifest reflowed across lines is not drift.
for relative, fragments in source_checks.items():
    source = " ".join((repo / relative).read_text().split())
    for fragment in fragments:
        assert fragment in source, f"profile drift: {fragment!r} missing from {relative}"

print(f"native UIKit profile: ok ({profile['releaseVersion']}, {path})")
PY
