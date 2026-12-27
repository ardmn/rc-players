#!/usr/bin/env bash
# rccat, like cat and objdump. Use case: a card shows a gap nobody can explain, and all there is
# to look at is the binary document a server sent.
source "$(dirname "$0")/lib.sh"

say "The structure, indented by container, with what each id holds after the semicolon"
run "rccat titlecard.rc | cut -c1-110 | sed -n '1,24p'"

say "Which operations take the space? Offset and size come first with -x."
run "rccat -x titlecard.rc | sort -k2 -rn | head -5 | cut -c1-100"

say "Edit one with any tool that edits text: -a prints everything, and -r reads it back"
run "rccat -qa titlecard.rc | sed 's/fontSize=14/fontSize=20/' | rccat -r > large.rc"
run "rccat -qa titlecard.rc | rccat -r | cmp - titlecard.rc && echo 'nothing lost'"

say "The same for a recorded session, or a live one: what was sent, when, and what it saved"
run "rccat cart.rcrec | cut -c1-110 | sed -n '1,6p'; rccat cart.rcrec | tail -1"
run "rccat -v cart.rcrec | cut -c1-110 | sed -n '1,14p'"
