#!/usr/bin/env bash
# rcpatch, like patch. Use case: a watch has yesterday's card, and today only the text differs.
# Send the difference over a slow link instead of the card.
source "$(dirname "$0")/lib.sh"

rccat -qa titlecard.rc | sed 's/"Content/"Body/' | rccat -r > today.rc
rccat -qa today.rc | sed 's/"Title card title/"Title/' | rccat -r > tonight.rc

say "The sender makes the patch, which is a stream that starts after the card"
run "rcdiff -b titlecard.rc today.rc tonight.rc > card.patch || true"
run "ls -l tonight.rc card.patch | awk '{print \$5, \$9}'"
run "rccat card.patch"

say "The receiver applies it, whichever of the versions it has"
run "rcpatch titlecard.rc card.patch | cmp - tonight.rc && echo identical"
run "rcpatch today.rc card.patch | cmp - tonight.rc && echo identical"

say "A patch for another document is refused, not misapplied"
run_failing "rcpatch speaker.rc card.patch"

say "A recorded session is a patch too: a client that stopped at 1 s catches up"
rcpatch cart.rcrec#1@0 cart.rcrec > last.rc
run "rcpatch cart.rcrec#1@1 cart.rcrec | cmp - last.rc && echo caught up"
