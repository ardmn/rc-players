#!/usr/bin/env bash
# rctar, like tar. Use case: a tester sends a recording of a session in which the total was wrong
# for a moment. Take that moment out as a document, for a bug report or a test.
source "$(dirname "$0")/lib.sh"

say "Every version in it"
run "rctar tf cart.rcrec | head -5; rctar tf cart.rcrec | wc -l"

say "What was on the screen after one second?"
run "rctar -xO -a 1 -f cart.rcrec > moment.rc; rccat moment.rc | grep Cart"

say "All of them, as files"
run "mkdir session && rctar -x -C session -f cart.rcrec && ls session | head -3"

say "And the other way: a few documents as a recording, half a second each, to play as a film"
run "rctar -c -n 0.5 -f film.rcrec session/1-000[1-4]*.rc && rctar tf film.rcrec"

say "Documents on a pipe will do: a card growing"
run "for size in 1 1.5 2 2.5; do rcawk -w -v by=\$size 'op == \"PaddingModifier\" { left *= by; top *= by }' titlecard.rc; done | rctar -c -n 0.25 -f grow.rcrec; rctar tf grow.rcrec"
check "[ \$(rctar tf grow.rcrec | wc -l) = 4 ]"
