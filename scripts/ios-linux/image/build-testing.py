#!/usr/bin/env python3
"""Builds Swift Testing for iOS into the kit's `testing`; prepare.sh runs it.

  build-testing.py SWIFT_TESTING LAB     its sources, and ios-lab's experimental/ios-linux-macho, for libc++'s headers
"""
import importlib.util
import pathlib
import shutil
import sys

from kit import SDK, TARGET, TESTING, clang, run, swift, swift_files


def main(sources, ios_lab):
    """Swift Testing as its CMake files build it for iOS, less what the SDK or the runner has nothing for."""
    shutil.rmtree(TESTING, ignore_errors=True)
    TESTING.mkdir()
    internals = sources / "Sources/_TestingInternals"
    shutil.copytree(internals / "include", TESTING / "internals")
    spec = importlib.util.spec_from_file_location("ios_lab", ios_lab / "build.py")
    lab = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(lab)
    version = ['-DSWT_TESTING_LIBRARY_VERSION="6.2.4"', f'-DSWT_TARGET_TRIPLE="{TARGET}"']
    for p in sorted(internals.glob("*.cpp")):
        run(clang(TARGET, *lab.cxx_flags("c++20"), "-fno-exceptions", "-fno-rtti", "-fblocks", "-isystem", SDK / "include",
                  "-I", internals / "include", *version, "-c", p, "-o", TESTING / f"{p.stem}.o"), p.name)
    flags = ["-swift-version", "6", "-O", "-package-name", "swift-testing", *[x for d in version for x in ("-Xcc", d)]]
    for name in ("SWT_TARGET_OS_APPLE", "SWT_NO_EXIT_TESTS", "SWT_NO_PROCESS_SPAWNING", "SWT_NO_LIBRARY_MACRO_PLUGINS", "SWT_NO_FOUNDATION_FILE_COORDINATION",
                 "SWT_NO_MACH_PORTS", "SWT_NO_FILE_CLONING"):
        flags += ["-D", name]
    for name, first in {"_mangledTypeNameAPI": "14.0", "_uttypesAPI": "14.0", "_backtraceAsyncAPI": "15.0", "_clockAPI": "16.0", "_regexAPI": "16.0",
                        "_swiftVersionAPI": "16.0", "_typedThrowsAPI": "18.0", "_distantFuture": "99.0"}.items():
        flags += ["-define-availability", f"{name}:iOS {first}"]
    for name in ("ExistentialAny", "InternalImportsByDefault", "MemberImportVisibility", "InferIsolatedConformances"):
        flags += ["-enable-upcoming-feature", name]
    for name in ("AccessLevelOnImport", "AllowUnsafeAttribute"):
        flags += ["-enable-experimental-feature", name]
    for name, folder in (("_TestDiscovery", "_TestDiscovery"), ("Testing", "Testing"), ("_Testing_Foundation", "Overlays/_Testing_Foundation")):
        if name == "_Testing_Foundation":
            shutil.copytree(sources / "Sources/Testing/Testing.swiftcrossimport", TESTING / "Testing.swiftcrossimport")
        swift(TESTING, name, swift_files(sources / "Sources" / folder), flags)
    shutil.rmtree(TESTING / "cache")


main(*(pathlib.Path(p).resolve() for p in sys.argv[1:3]))
