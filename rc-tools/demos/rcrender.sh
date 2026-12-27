#!/usr/bin/env bash
# rcrender, like rsvg-convert. Use case: what does an edit do to a card? Look, with no phone, and
# from a script.
source "$(dirname "$0")/lib.sh"
if ! command -v rcrender >/dev/null; then
  echo "build it first: ./gradlew :rc-tools:installJvmDist" >&2
  exit 1
fi

say "A picture of a card, and of the same card with an edit that is never saved"
run "rcrender -l -s 2 titlecard.rc > before.png"
run "rcsed 'TextData s/Title card/Kaffeepause/' titlecard.rc | rcrender -l -s 2 > after.png"
run "file before.png after.png 2> /dev/null || ls before.png after.png"
check "! cmp -s before.png after.png"

say "What was on the screen a second into a recorded session?"
run "rcrender -l cart.rcrec#1@1 > moment.png"
check "[[ -s moment.png ]]"

say "Did making documents smaller change what any of them shows? Draw them before and after."
run "mkdir docs was now; cp $CORPUS/circular*192dp.rc docs"
run "rcrender -l -t 10:09 -C was docs/*.rc"
run "rcedit -i optimize docs/*.rc"
run "rcrender -l -t 10:09 -C now docs/*.rc"
run "ls now | wc -l; diff -rq was now && echo 'the same, every one'"
check "diff -rq was now"

# KEEP=DIRECTORY keeps the pictures.
[[ -z "${KEEP:-}" ]] || cp before.png after.png moment.png "$KEEP"
