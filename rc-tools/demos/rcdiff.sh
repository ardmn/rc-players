#!/usr/bin/env bash
# rcdiff, like diff. Use case: a pull request changes a binary .rc, and the review shows only
# "Binary files differ".
source "$(dirname "$0")/lib.sh"

rccat -qa titlecard.rc | sed 's/"Content/"Body/' | rccat -r > new.rc

say "What changed?"
run_failing "rcdiff titlecard.rc new.rc"

say "What changed in a recorded session between two moments?"
run_failing "rcdiff cart.rcrec#1@0 cart.rcrec#1@2 | head -12"

say "Git can show it too, with rccat as the text of a .rc"
git init -q repo && cd repo
echo '*.rc diff=rc' > .gitattributes
cp ../titlecard.rc card.rc
git add . && git -c user.name=demo -c user.email=demo@example.com commit -qm "A card"
cp ../new.rc card.rc
run "git config diff.rc.textconv 'rccat -q'"
run "git diff -U0 card.rc | cut -c1-100"
check "git diff card.rc | grep -q Body"
