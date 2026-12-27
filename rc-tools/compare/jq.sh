#!/usr/bin/env bash
# Asks each question in jq.txt of a document with rcq, and of what rc2json prints for it with jq.
# Both must answer the same and end with the same status. A whole number may be 2 or 2.0: jqs differ.
#
# A question is a line, with its options first.
source "$(dirname "$0")/../demos/lib.sh"
needs rcq

ask() { # NUMBER
  local question options=()
  question=$(sed -n "$1p" "$REPO/rc-tools/compare/jq.txt")
  if [[ $question =~ ^(-[a-zA-Z]+)\ (.*)$ ]]; then
    options=("${BASH_REMATCH[1]}")
    question=${BASH_REMATCH[2]}
  fi
  local expected=0 actual=0
  jq "${options[@]}" "$question" card.json > "$1.want" 2> "$1.err" || expected=$?
  rcq "${options[@]}" "$question" titlecard.rc > "$1.got" 2> "$1.err" || actual=$?
  # Texts are lines of their own with -r, and no JSON.
  local same=(cmp -s "$1.want" "$1.got")
  [[ "${options[*]}" == *[rj]* ]] || same=(python3 -I -c '
import json, sys
def values(path):
    text, found, at = open(path).read().strip(), [], 0
    while at < len(text):
        value, at = json.JSONDecoder().raw_decode(text, at)
        found.append(value)
        while at < len(text) and text[at].isspace(): at += 1
    return found
sys.exit(values(sys.argv[1]) != values(sys.argv[2]))' "$1.want" "$1.got")
  if [[ $expected -eq $actual ]] && "${same[@]}"; then return; fi
  touch differ
  printf '\n%s (exit status %s, not %s)\n' "$question" "$actual" "$expected"
  diff "$1.want" "$1.got" | head -6 | cut -c1-200 || true
  grep -v '^Picked up' "$1.err" | head -3 | cut -c1-200 || true
}

rc2json titlecard.rc > card.json
count=$(wc -l < "$REPO/rc-tools/compare/jq.txt")
export REPO
export -f ask
seq "$count" | xargs -P 4 -I{} bash -c 'ask {}'
if [[ -e differ ]]; then echo "of $count, some differ"; exit 1; fi
echo "$count compared, 0 differ"
