#!/usr/bin/env bash
# Prove that a packed `rc-tools-<platform>.zip` works on this machine: unpack it, and use the tools
# as its README says to, with nothing else of this repository's builds on the PATH.
#
# Usage: scripts/check-rc-tools.sh <path to the zip>
#
# Needs a Java 17 or later for the JVM programs.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
archive="${1:?usage: scripts/check-rc-tools.sh <path to the zip>}"
name="$(basename "$archive" .zip)"
card="$repo_root/scripts/rc-catalog-corpus/corpus/titlecard__ideal__default__compact.rc"
stage="$(mktemp -d "${TMPDIR:-/tmp}/rc-tools-check.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

unzip -q "$archive" -d "$stage"
bin="$stage/$name/bin"
work="$stage/work"
mkdir "$work"
cd "$work"

fail() { echo "error: $*" >&2; exit 1; }

# Every name is there, and each knows itself.
for tool in $("$bin/rctools" --names) rcrender json2rc rc2json rcq; do
  [ -x "$bin/$tool" ] || fail "no $tool in $name.zip"
  "$bin/$tool" --help > help.txt || fail "$tool --help failed"
  grep -q "$tool" help.txt || fail "$tool --help is of another tool"
done

# A document goes to text and back, to the byte.
"$bin/rccat" -qa "$card" | "$bin/rccat" -r > same.rc
cmp "$card" same.rc || fail "rccat -r did not make the same document"

# From a link elsewhere, as a package manager installs it.
mkdir linked
for tool in rcawk rcq rcrender; do ln -s "$bin/$tool" "linked/$tool"; done
# (Each has an order of its own.)
native="$(linked/rcawk 'op == "TextData" { print text }' "$card" | LC_ALL=C sort)"
jvm="$(linked/rcq -r '.. | objects | select(.type == "TextData").text' "$card" | LC_ALL=C sort)"
[ -n "$native" ] || fail "rcawk found no text"
[ "$native" = "$jvm" ] || fail "rcawk and rcq read different text"

linked/rcrender "$card" > card.png
[ "$(head -c 8 card.png | od -An -tx1 | tr -d ' \n')" = 89504e470d0a1a0a ] || fail "rcrender made no PNG"

echo "$name: ok"
