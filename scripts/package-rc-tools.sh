#!/usr/bin/env bash
# Build the command line tools (`rc-tools`) and pack them as a release asset:
#
#   build/distributions/rc-tools-<platform>.zip
#   build/distributions/rc-tools-<platform>.zip.sha256
#
# Usage: scripts/package-rc-tools.sh [linux-x64|linux-arm64|macos-arm64]
#
# Without an argument, for this machine. Kotlin/Native has no compiler that runs on Linux arm64, so
# that one is built on Linux x64; a Mac's is built on a Mac.
#
# The archive holds one directory, `rc-tools-<platform>/`: `bin` has the native program with a link
# for each tool it is, and the JVM programs, whose jars are in `lib`. scripts/check-rc-tools.sh
# tries an archive on the machine it is for.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
output_dir="$repo_root/build/distributions"

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) host=linux-x64 ;;
  Darwin-arm64) host=macos-arm64 ;;
  *) echo "error: the tools can't be built on $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac
platform="${1:-$host}"
case "$platform" in
  linux-x64) target=LinuxX64 dir=linuxX64 ;;
  linux-arm64) target=LinuxArm64 dir=linuxArm64 ;;
  macos-arm64) target=MacosArm64 dir=macosArm64 ;;
  *) echo "error: no tools for $platform" >&2; exit 1 ;;
esac
if [ "$platform" = macos-arm64 ] && [ "$host" != macos-arm64 ]; then
  echo "error: the Mac's tools are built on a Mac" >&2
  exit 1
fi

name="rc-tools-$platform"
archive="$output_dir/$name.zip"
stage="$(mktemp -d "${TMPDIR:-/tmp}/rc-tools.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

binary="$repo_root/rc-tools/build/bin/$dir/releaseExecutable/rctools.kexe"
tasks=(":rc-tools:linkReleaseExecutable$target" :rc-tools:installJvmDist)
# The program is asked for its names, and another platform's does not run here: a debug build of this
# one's is soon made.
runs_here="$binary"
if [ "$platform" != "$host" ]; then
  tasks+=(:rc-tools:linkDebugExecutableLinuxX64)
  runs_here="$repo_root/rc-tools/build/bin/linuxX64/debugExecutable/rctools.kexe"
fi
"$repo_root/gradlew" -p "$repo_root" "${tasks[@]}" -Prc.tools.platform="$platform"

mkdir -p "$output_dir"
cp -R "$repo_root/rc-tools/build/install/rcrender-jvm" "$stage/$name"
rm -f "$stage/$name/bin/"*.bat
cp "$binary" "$stage/$name/bin/rctools"
cp "$repo_root/LICENSE" "$repo_root/rc-tools/README.md" "$stage/$name/"

names="$("$runs_here" --names)"
for tool in $names; do ln -s rctools "$stage/$name/bin/$tool"; done

if [ "$platform" = macos-arm64 ]; then
  codesign --force --sign - "$stage/$name/bin/rctools"
  codesign --verify --strict "$stage/$name/bin/rctools"
fi

rm -f "$archive" "$archive.sha256"
(cd "$stage" && zip -qry "$archive" "$name")
if command -v sha256sum >/dev/null 2>&1; then
  (cd "$output_dir" && sha256sum "$name.zip" > "$name.zip.sha256")
else
  (cd "$output_dir" && shasum -a 256 "$name.zip" > "$name.zip.sha256")
fi
unzip -tq "$archive"
echo "$archive"
