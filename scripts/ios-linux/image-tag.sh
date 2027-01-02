#!/usr/bin/env bash
# The tag that the files of image/ are published under: ios-lab's commit and a digest of those files.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/image"
. ./versions.env
files=$(git ls-files | LC_ALL=C sort | xargs git hash-object | git hash-object --stdin)
echo "${IOS_LAB_COMMIT:0:7}-${files:0:12}"
