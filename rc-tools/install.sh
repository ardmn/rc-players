#!/usr/bin/env bash
# Builds the tools for this machine and links each by its name into a directory (~/.local/bin).
#
#   rc-tools/install.sh [DIRECTORY]
#   rc-tools/install.sh --links-only BINARY DIRECTORY    link a binary that is already built
#
# rcrender, json2rc, rc2json and rcq are programs for a JVM: they go beside the others where there is one
# to run them.
set -euo pipefail

if [[ "${1:-}" == --links-only ]]; then
  binary=$2
  into=$3
else
  into=${1:-$HOME/.local/bin}
  root=$(cd "$(dirname "$0")/.." && pwd)
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) target=LinuxX64 dir=linuxX64 ;;
    Linux-aarch64)
      # Kotlin/Native has no compiler that runs here, only one that builds for here.
      echo "the tools can't be built on this machine: take rc-tools-linux-arm64.zip from" >&2
      echo "https://github.com/yschimke/rc-players/releases" >&2
      exit 1
      ;;
    Darwin-arm64) target=MacosArm64 dir=macosArm64 ;;
    *) echo "no build of the tools for this machine" >&2; exit 1 ;;
  esac
  "$root/gradlew" -p "$root" ":rc-tools:linkReleaseExecutable$target"
  mkdir -p "$into"
  # The binary is copied, so that a later build does not change what is installed.
  cp "$root/rc-tools/build/bin/$dir/releaseExecutable/rctools.kexe" "$into/rctools"
  binary=rctools
  if command -v java >/dev/null; then
    "$root/gradlew" -p "$root" :rc-tools:installJvmDist
    rm -rf "$into/rcrender.d"
    cp -R "$root/rc-tools/build/install/rcrender-jvm" "$into/rcrender.d"
    for tool in rcrender json2rc rc2json rcq; do ln -sf "rcrender.d/bin/$tool" "$into/$tool"; done
  else
    echo "no java here: rcrender, json2rc, rc2json and rcq are left out" >&2
  fi
fi

mkdir -p "$into"
[[ "$binary" == rctools ]] || ln -sf "$binary" "$into/rctools"
"$into/rctools" --names | while read -r name; do ln -sf rctools "$into/$name"; done
[[ "${1:-}" == --links-only ]] || echo "installed in $into"
