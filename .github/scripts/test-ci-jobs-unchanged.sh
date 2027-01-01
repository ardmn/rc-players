#!/usr/bin/env bash
# Tests `ci-jobs-unchanged.sh` on edits to this repository's own `ci.yml`, in a scratch repository.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
script="$root/.github/scripts/ci-jobs-unchanged.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q
git config user.name test
git config user.email test@example.com
git config commit.gpgsign false
file=.github/workflows/ci.yml
mkdir -p "$(dirname "$file")"
cp "$root/$file" "$file"
git add . && git commit -qm base
base="$(git rev-parse HEAD)"
failures=0

# check NAME same|differs SED_EXPRESSION [IGNORED_JOB...]
check() {
  local name="$1" expected="$2" edit="$3" actual=differs
  shift 3
  [ "$#" -gt 0 ] || set -- jvm-players jvm-web jvm
  git checkout -q "$base" -- "$file"
  sed -i.bak "$edit" "$file" && rm "$file.bak"
  if [ -n "$edit" ] && git diff --quiet "$base" -- "$file"; then
    echo "FAIL $name: the edit changed nothing"
    failures=$((failures + 1))
    return
  fi
  git add . && git commit -q --allow-empty -m "$name"
  if "$script" "$base" HEAD "$@" 2> /dev/null; then actual=same; fi
  if [ "$actual" = "$expected" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: expected $expected, got $actual"
    failures=$((failures + 1))
  fi
}

inside() { echo "/^  $1:/a\\
    # an edit"; }

check "no edit" same ""
check "a line in an ignored job" same "$(inside jvm-players)"
check "a line in another ignored job" same "$(inside jvm-web)"
check "a line in a job that counts" differs "$(inside apple-native-swift)"
check "a line in the filters' job" differs "$(inside apple-changes)"
check "a trigger" differs '/^on:/a\
  # an edit\
  issues:'
check "a comment between jobs" same '/^jobs:/a\
  # an edit'
check "a new job" differs '/^jobs:/a\
  brand-new:\
    runs-on: ubuntu-latest'
check "a renamed ignored job" differs 's/^  jvm-web:/  jvm-browser:/'
check "a job whose name only starts the same" differs "$(inside jvm-web)" jvm
git checkout -q "$base" -- "$file"
if "$script" 0000000000000000000000000000000000000000 HEAD jvm 2> /dev/null; then
  echo "FAIL an unreadable base: expected differs"
  failures=$((failures + 1))
else
  echo "ok   an unreadable base"
fi
[ "$failures" -eq 0 ]
