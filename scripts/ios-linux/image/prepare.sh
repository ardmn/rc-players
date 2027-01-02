#!/usr/bin/env bash
# Builds what the image has in /opt/ios-lab: ios-lab's SDK and Swift modules, Swift's compiler, and Swift Testing. The Dockerfile runs it.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
destination=${IOS_LAB_KIT:-/opt/ios-lab}
. "$here/versions.env"
if ! grep -q "^FROM ghcr.io/aglose/apksim-ios-linux:$IOS_LAB_COMMIT@" "$here/Dockerfile"; then
  echo "The Dockerfile takes the runner of another commit than IOS_LAB_COMMIT" >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git init -q "$work/lab"
git -C "$work/lab" fetch -q --depth 1 "$IOS_LAB_REPOSITORY" "$IOS_LAB_COMMIT"
git -C "$work/lab" checkout -q FETCH_HEAD
git -C "$work/lab" apply "$here/patches/ios-lab.patch"
lab="$work/lab/experimental/ios-linux-macho"
# The frameworks need nothing of Swift's, which keeps little more than one core busy.
python3 "$lab/build.py" cxx
python3 "$lab/build.py" frameworks javascriptcore &
frameworks=$!
python3 "$lab/swift/build.py"
wait "$frameworks"

curl -fsSL --retry 3 -o "$work/testing.tar.gz" \
  "https://codeload.github.com/swiftlang/swift-testing/tar.gz/refs/tags/$SWIFT_TESTING_TAG"
echo "$SWIFT_TESTING_SHA256  $work/testing.tar.gz" | sha256sum --check --quiet
mkdir "$work/testing"
tar -xzf "$work/testing.tar.gz" -C "$work/testing" --strip-components 1
patch -s -d "$work/testing" -p1 < "$here/patches/swift-testing.patch"

rm -rf "$destination"
mkdir -p "$destination"/{link,swift/resource,toolchain/bin,toolchain/lib/swift/linux}
build="$lab/build"
from="$build/swift/from"
cp "$build"/*.tbd "$destination/link/"
cp -r "$build/javascriptcore" "$destination/link/"
# The one library that patches/ios-lab.patch changes, for the Dockerfile to put in the runner.
install -D -t "$destination-patched" "$build/ApksimKit.dylib"
cp -r "$lab/sdk" "$destination/sdk"
cp -r "$build"/swift/{modules,client,frameworks} "$destination/swift/"
cp -r "$from/swift-src/stdlib/public/SwiftShims" "$destination/swift/shims"
cp -r "$build/swift/resource/apinotes" "$destination/swift/resource/"
ln -s ../shims/swift/shims "$destination/swift/resource/shims"
ln -s ../../toolchain/lib/swift/clang "$destination/swift/resource/clang"
usr="$from/toolchain/usr"
cp "$usr/bin/swift-frontend" "$destination/toolchain/bin/"
cp -L "$usr/bin/clang" "$destination/toolchain/bin/"
cp -r "$usr/lib/clang" "$destination/toolchain/lib/"
cp -r "$usr"/lib/swift/{clang,host} "$destination/toolchain/lib/swift/"
cp "$usr"/lib/swift/linux/*.so "$destination/toolchain/lib/swift/linux/"
IOS_LAB_KIT=$destination python3 "$here/build-testing.py" "$work/testing" "$lab"

# The notices of all that is kept. ios-lab and Swift Testing are changed: by the patches that are beside their licences.
notices="$destination/licenses"
mkdir "$notices"
cp "$work/lab/LICENSE" "$notices/ios-lab.LICENSE"
cp "$work/lab/NOTICE" "$notices/ios-lab.NOTICE"
cp "$work/lab/THIRD-PARTY-NOTICES.md" "$notices/ios-lab.THIRD-PARTY-NOTICES.md"
cp "$lab/frameworks/Foundation/format/UNICODE-LICENSE.txt" "$notices/unicode.LICENSE"
cp "$build/quickjs-src/LICENSE" "$notices/quickjs-ng.LICENSE"
cp "$build/cxx-src/libcxx/LICENSE.TXT" "$notices/libc++.LICENSE"
cp "$from/swift-src/LICENSE.txt" "$notices/swift.LICENSE"
cp "$from/swift-foundation/LICENSE.md" "$notices/swift-foundation.LICENSE"
cp "$from/swift-foundation/NOTICE.txt" "$notices/swift-foundation.NOTICE"
cp "$from/foundation-icu/LICENSE.md" "$notices/icu.LICENSE"
cp "$from/swift-collections/LICENSE.txt" "$notices/swift-collections.LICENSE"
cp "$work/testing/LICENSE.txt" "$notices/swift-testing.LICENSE"
cp "$here"/patches/*.patch "$here/versions.env" "$notices/"
du -sh "$destination"
