#!/usr/bin/env bash
# rcsed, like sed. Use case: translating a card's text, and taking out a part for a screenshot,
# with no source and no build.
source "$(dirname "$0")/lib.sh"

run "rccat titlecard.rc | grep -E 'text=\"(Title|Content)'"

say "Change the words. Ids, layout and everything else stay as they were."
run "rcsed 's/\"Title card title text/\"Überschrift/; s/\"Content/\"Inhalt/' titlecard.rc > de.rc"
run "rccat de.rc | grep -E 'text=\"(Überschrift|Inhalt)'"
check "! rcdiff -q titlecard.rc de.rc"

say "The same from a script, over many files at once, keeping each original"
run "printf '%s\n' '/^TextData/ {' '  s/\"Title/\"Titel/' '}' > de.sed; cp titlecard.rc a.rc; cp titlecard.rc b.rc"
run "rcsed -i.bak -f de.sed a.rc b.rc; ls *.bak; rcdiff a.rc.bak a.rc | grep '^[-+] '"

say "Delete an operation, and with a container everything in it"
run "rcsed '/CoreText/d' titlecard.rc | rccat -q | wc -l; rccat -q titlecard.rc | wc -l"

say "Print a range, as sed -n does"
run "rcsed -n '2,4p' speaker.rc"
