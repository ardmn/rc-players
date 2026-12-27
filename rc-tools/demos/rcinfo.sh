#!/usr/bin/env bash
# rcinfo, like file and readelf. Use cases: a designer hands over a card, and the app has to know
# which values to set, which taps to listen for, and which phones it plays on.
source "$(dirname "$0")/lib.sh"

mkdir cache
cp speaker.rc cache/0f3a; cp titlecard.rc cache/19bc; cp cart.rcrec cache/2d07

say "What are these downloads?"
run "rcinfo -s cache/*"

say "What can the app set, and what is it told?"
run "rcinfo speaker.rc | grep -E '^(variable|action)'"
check "rcinfo speaker.rc | grep -q '^variable USER:name text'"

say "Where does it play, and what does it need?"
run "rcinfo titlecard.rc | grep -E '^(needs|player)'"

say "Which of the catalog's operations does Android 16 not have, and how many use them?"
run "cd $CORPUS && rcinfo *.rc | awk '\$1 == \"operation\" && \$4 != 6 { n[\$2]++ } END { for (o in n) print n[o], o }' | sort -rn | head -5"
