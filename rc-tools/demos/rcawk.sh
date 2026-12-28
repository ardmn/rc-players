#!/usr/bin/env bash
# rcawk, like awk. Use cases: finding what a whole catalog still has to change, where the bytes go,
# and filling in or restyling a card with no source for it.
source "$(dirname "$0")/lib.sh"

say "Which of the catalog's documents still have the placeholder text?"
run "cd $CORPUS && rcawk 'text ~ /lorem ipsum/ { print FILENAME; nextfile }' *.rc | sed -n '1,3p'"

say "Bytes by operation, for the whole catalog"
run "cd $CORPUS && rcawk '{ n[op] += size } END { for (k in n) print n[k], k | \"sort -rn\" }' *.rc | head -6"

say "The values an app can set, with what each holds now"
run "rcawk 'op == \"NamedVariable\" { printf \"%-26s %s\\n\", name(id), value(id) }' speaker.rc | sed -n '1,6p'"

say "Set one by its name, and write the document"
run "rcawk -w 'op == \"TextData\" && name(id) == \"USER:name\" { text = \"Ada Lovelace\" }' speaker.rc > ada.rc"
run "rcdiff speaker.rc ada.rc | grep '^[-+]Rc'"

say "Make every padding half as large again"
run "rcawk -w 'op == \"PaddingModifier\" { left *= 1.5; right *= 1.5; top *= 1.5; bottom *= 1.5 }' titlecard.rc > roomy.rc"
run "rcdiff titlecard.rc roomy.rc | grep '^[-+] .*Padding' | head -2"
check "! rcdiff -q titlecard.rc roomy.rc"
