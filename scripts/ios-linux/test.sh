#!/usr/bin/env bash
# Builds and runs the package's Swift test suites for iOS on arm64 Linux, in the image that image.txt names:
#
#   scripts/ios-linux/test.sh [SUITE...]
#
# Needs Docker, on an arm64 machine: a Linux one, or a Mac with Docker or OrbStack. Logs are in build/ios-linux.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
image=${IOS_LAB_IMAGE:-$(cat "$root/scripts/ios-linux/image.txt")}
if [ -z "${IOS_LAB_IMAGE:-}" ] && ! [[ $image == *":$("$root/scripts/ios-linux/image-tag.sh")@"* ]]; then
  echo "::error::image.txt names another image than the files of scripts/ios-linux/image make: see the README beside it" >&2
  exit 1
fi
# At its own path, as some tests read fixtures by the path of their source.
exec docker run --rm --platform linux/arm64 --volume "$root:$root" --workdir "$root" "$image" \
  bash -euo pipefail -c 'scripts/ios-linux/build.py build/ios-linux "$@"; scripts/ios-linux/run.sh build/ios-linux' test "$@"
