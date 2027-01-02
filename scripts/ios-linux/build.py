#!/usr/bin/env python3
"""Builds the Swift test suites into iOS apps, OUT/apps/SUITE.app, in the image of image/; test.sh runs it.

  build.py OUT [SUITE...]
"""
import pathlib
import plistlib
import shutil
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/ios-linux/image"))
sys.dont_write_bytecode = True
from kit import LINK, LLVM, RUNNER, SDK, SWIFT, TARGET, TESTING, clang, run, swift, swift_files, symbols  # noqa: E402

OUT = pathlib.Path(sys.argv[1]).resolve()
# It measures speed, and only when asked to.
SKIP = {"NativeSwiftBenchmark.swift"}
# As Package.swift has them, each after those that it imports.
LIBRARIES = {"RcNumerics": (), "RcPlayerAppleFonts": (), "RcWireOperations": (), "RcNativePlayerCore": ("RcNumerics",),
             "RcNativePlayerUIKit": ("RcNativePlayerCore", "RcPlayerAppleFonts"), "RcCreation": ("RcWireOperations", "RcNumerics"),
             "RcComposePlayerSwiftUI": ("RcNativePlayerUIKit",), "RcNativePlayerTestDocuments": ("RcNativePlayerCore",)}
SUITES = {"RcNativePlayerCoreTests": ["RcNumerics", "RcNativePlayerCore"],
          "RcComposePlayerSwiftUITests": ["RcNumerics", "RcPlayerAppleFonts", "RcNativePlayerCore", "RcNativePlayerUIKit", "RcComposePlayerSwiftUI",
                                          "RcNativePlayerTestDocuments"],
          "RcNativePlayerUIKitTests": ["RcNumerics", "RcPlayerAppleFonts", "RcWireOperations", "RcNativePlayerCore", "RcNativePlayerUIKit", "RcCreation",
                                       "RcNativePlayerTestDocuments"]}
# The tests have no app of their own: this one runs them and ends with their result.
LAUNCHER = """import Testing
import UIKit

@main final class Launcher: UIResponder, UIApplicationDelegate {
  func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    Task.detached { await Testing.__swiftPMEntryPoint() as Never }
    return true
  }
}
"""
BUNDLE = """import Foundation

extension Foundation.Bundle { static var module: Bundle { .main } }
"""
# What ios-lab's SDK lacks in Swift, by the module that needs it.
MISSING = {"RcNativePlayerUIKit": """import CoreGraphics
import QuartzCore
import UIKit

extension CGColorSpace: @unchecked @retroactive Sendable {}
extension CGImage: @unchecked @retroactive Sendable {}
extension CGPath {
  func normalized(using rule: CGPathFillRule = .winding) -> CGPath {
    CGPathCreateCopyByNormalizing(self, rule == .evenOdd)
  }
}
extension CAFrameRateRange {
  static var `default`: CAFrameRateRange { CAFrameRateRange(minimum: 0, maximum: 0, preferred: 0) }
}
extension UIAccessibilityTraits {
  static var toggleButton: UIAccessibilityTraits { UIAccessibilityTraits(rawValue: 1 << 53) }
}
"""}


def flags():
    return ["-swift-version", "6", "-Onone", "-enable-testing", "-D", "DEBUG", "-D", "SWIFT_PACKAGE", "-D", "RemoteState", "-package-name", "rc",
            "-Xcc", "-I", "-Xcc", OUT / "c", "-I", OUT / "c"]


def generated(name, text):
    path = OUT / "generated" / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def sources(folder):
    return [p for p in swift_files(folder) if p.name not in SKIP]


def library(name):
    folder = ROOT / ("Tests" if name == "RcNativePlayerTestDocuments" else "Sources") / name
    more = [generated(f"{name}/Missing.swift", MISSING[name])] if name in MISSING else []
    return swift(OUT, name, [*sources(folder), *more], flags())


def app(suite):
    folder = ROOT / "Tests" / suite
    own = [generated(f"{suite}/Launcher.swift", LAUNCHER), generated(f"{suite}/Bundle.swift", BUNDLE)]
    objects = [swift(OUT, suite, [*sources(folder), *own], flags()), *(OUT / f"{n}.o" for n in SUITES[suite]), *sorted(TESTING.glob("*.o"))]
    if "RcCreation" in SUITES[suite]:
        objects.append(OUT / "RcSwiftRuntime.o")
    stage = OUT / "apps" / f"{suite}.app"
    stage.mkdir(parents=True)
    wanted = set().union(*(symbols(o, "--undefined-only") for o in objects))
    parts = [LINK / f"{p.stem}.tbd" for p in sorted(RUNNER.glob("ApksimKit-*.dylib")) if symbols(p, "--defined-only", "--extern-only") & wanted]
    run([LLVM / "ld64.lld", "-arch", "arm64", "-platform_version", "ios", "15.0", "17.0", "-ObjC", "-fixup_chains", "-F", LINK / "javascriptcore",
         "-o", stage / suite, "-e", "_main", "-rpath", "@executable_path/Frameworks", *objects, *parts, RUNNER / "libc++.1.dylib",
         "-L", RUNNER / "swift/lib", "-F", SWIFT / "frameworks", LINK / "sdk.tbd"], f"linking {suite}")
    with (stage / "Info.plist").open("wb") as f:
        plistlib.dump({"CFBundleExecutable": suite, "CFBundleName": suite, "CFBundleIdentifier": f"ee.schimke.{suite}", "CFBundlePackageType": "APPL",
                       "MinimumOSVersion": "15.0", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1", "UILaunchScreen": {}}, f)
    if (folder / "Fixtures").is_dir():
        shutil.copytree(folder / "Fixtures", stage / "Fixtures")
    print("built", stage, flush=True)


def suites(wanted):
    shutil.rmtree(OUT, ignore_errors=True)
    (OUT / "c").mkdir(parents=True)
    runtime = ROOT / "Sources/RcSwiftRuntime"
    shutil.copy(runtime / "include/RcSwiftRuntime.h", OUT / "c")
    (OUT / "c/module.modulemap").write_text('module RcSwiftRuntime { header "RcSwiftRuntime.h" export * }\n')
    run(clang(TARGET, "-isystem", SDK / "include", "-I", OUT / "c", "-c", runtime / "RcSwiftRuntime.c", "-o", OUT / "RcSwiftRuntime.o"), "RcSwiftRuntime")
    needed, pending = {n for s in wanted for n in SUITES[s]}, {}
    with ThreadPoolExecutor(4) as pool:
        for name, imports in LIBRARIES.items():
            if name in needed:
                pending[name] = pool.submit(lambda name=name, after=[pending[x] for x in imports]: ([f.result() for f in after], library(name)))
        for f in pending.values():
            f.result()
        list(pool.map(app, wanted))


suites(sys.argv[2:] or list(SUITES))
