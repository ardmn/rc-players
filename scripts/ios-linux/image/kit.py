"""How Swift and C are compiled for iOS with the folder that prepare.sh makes ("the kit"), for build-testing.py and ../build.py."""
import os
import pathlib
import subprocess

KIT = pathlib.Path(os.environ.get("IOS_LAB_KIT", "/opt/ios-lab"))
RUNNER = pathlib.Path("/opt/apksim-ios-linux")  # of ios-lab's own image
LINK, SDK, SWIFT, TOOLS, TESTING = KIT / "link", KIT / "sdk", KIT / "swift", KIT / "toolchain", KIT / "testing"
LLVM = pathlib.Path("/usr/lib/llvm-18/bin")
# A device's, not a simulator's: ios-lab's modules are built for it.
TARGET = "arm64-apple-ios18.0"


def compiler(out):
    return [TOOLS / "bin/swift-frontend", "-frontend", "-c", "-target", TARGET, "-wmo", "-enable-objc-interop", "-enable-cross-import-overlays",
            "-sdk", SDK, "-Isystem", SDK / "include", "-resource-dir", SWIFT / "resource", "-plugin-path", TOOLS / "lib/swift/host/plugins",
            "-module-cache-path", out / "cache", "-I", SWIFT / "modules", "-I", SWIFT / "client", "-I", out, "-I", TESTING, "-I", SWIFT / "shims",
            "-runtime-compatibility-version", "none", "-disable-autolinking-runtime-compatibility-dynamic-replacements",
            "-disable-autolinking-runtime-compatibility-concurrency", "-parse-as-library", "-suppress-warnings", "-g",
            "-Xcc", "-I", "-Xcc", TESTING / "internals", "-I", TESTING / "internals"]


def run(command, what):
    result = subprocess.run([str(x) for x in command], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if result.returncode:
        errors = [line for line in result.stdout.splitlines() if "error:" in line]
        raise SystemExit(f"{what} failed\n" + "\n".join(errors[:40] or result.stdout.splitlines()[-30:]))


def swift(out, module, sources, flags):
    run([*compiler(out), "-module-name", module, *flags, "-emit-module-path", out / f"{module}.swiftmodule", "-o", out / f"{module}.o", *sorted(sources)], module)
    print("compiled", module, flush=True)
    return out / f"{module}.o"


def swift_files(folder):
    return [p for p in folder.rglob("*.swift") if ".docc" not in str(p)]


def symbols(path, *flags):
    text = subprocess.run([LLVM / "llvm-nm", *flags, path], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout
    return {line.split()[-1] for line in text.splitlines() if line.strip()}


def clang(target, *args):
    return [TOOLS / "bin/clang", "-target", target, "-O1", "-isysroot", SDK, *args]
