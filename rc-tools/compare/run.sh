#!/usr/bin/env bash
# Runs each script in sed.txt and awk.txt with rcsed and rcawk on a document, and with GNU sed and
# gawk on the text rccat prints for it. Both must print the same and end with the same status.
#
# A script is a line, with ⏎ for a newline in it. One for sed that starts with "E " takes -E. One
# for awk that starts with #S prints in no particular order, so its lines are sorted first.
source "$(dirname "$0")/../demos/lib.sh"

HERE="$REPO/rc-tools/compare"
differ=0
compared=0

compare() { # NAME SCRIPT TEXT EXPECTED-COMMAND… -- ACTUAL-COMMAND…
  local name=$1 script=$2 text=$3
  shift 3
  local -a want=()
  while [[ $1 != -- ]]; do want+=("$1"); shift; done
  shift
  local expected=0 actual=0
  "${want[@]}" <"$text" >want.txt 2>want.err || expected=$?
  "$@" </dev/null >got.txt 2>got.err || actual=$?
  if [[ $script == '#S'* ]]; then
    sort -o want.txt want.txt
    sort -o got.txt got.txt
  fi
  compared=$((compared + 1))
  if [[ $expected -ne $actual ]] || ! cmp -s want.txt got.txt; then
    differ=$((differ + 1))
    printf '\n%s: %s (exit status %s, not %s)\n' "$name" "$script" "$actual" "$expected"
    diff want.txt got.txt | head -6 | cut -c1-200 || true
    head -3 got.err
  fi
}

for document in titlecard.rc speaker.rc; do
  rccat -qa "$document" | sed 's/^ *//' >all.txt
  rccat -q "$document" | sed 's/^ *//' >short.txt
  while IFS= read -r script; do
    script=${script//⏎/$'\n'}
    options=(-n)
    if [[ $script == 'E '* ]]; then
      options+=(-E)
      script=${script#E }
    fi
    compare rcsed "$script" all.txt sed "${options[@]}" "$script" \
      -- rcsed "${options[@]}" "$script" "$document"
  done <"$HERE/sed.txt"
  if ! command -v gawk >/dev/null; then
    echo "gawk is not installed: rcawk was not compared" >&2
    continue
  fi
  while IFS= read -r script; do
    script=${script//⏎/$'\n'}
    compare rcawk "$script" short.txt gawk "$script" -- rcawk "$script" "$document"
  done <"$HERE/awk.txt"
done

echo "$compared compared, $differ differ"
[[ $differ -eq 0 ]]
