#!/usr/bin/env bash
# rcq, like jq. Use case: a question about a catalog of cards that no tool here was made for. A
# document is JSON to it, AndroidX's own, and the language is jq's.
source "$(dirname "$0")/lib.sh"
needs rcq
mkdir cards
cp "$CORPUS"/*button*ideal__default* cards

say "What does a card say?"
run "rcq -r '.. | objects | select(.type == \"TextData\").text' titlecard.rc | sort -u"

say "How is it laid out? The components, by what holds them"
run "rcq -r 'def show(\$in): if .id? and .list? then
    \$in + .type, (.list[] | show(\$in + \"  \")) else empty end;
    .operations[] | show(\"\")' titlecard.rc"

say "A table of a whole catalog: each card, its size, and how many texts it has"
run "rcq -r '[input_filename, .width, .height, ([.. | .type? | select(. == \"TextData\")] | length)]
    | @tsv' cards/*.rc | head -4"

say "And the whole catalog as one question: what are its cards made of?"
run "rcq -sr '[.. | .type? | strings] | group_by(.) | map([length, .[0]]) | sort | reverse
    | .[:5][] | @tsv' cards/*.rc"

say "A question for CI: does every card have something to tap? Does this one scroll? The status says"
run "rcq -se 'all(any(.. | objects; .type == \"ClickModifierOperation\"))' cards/*.rc"
run_failing "rcq -e 'any(.. | objects; .type == \"ScrollModifierOperation\")' titlecard.rc"

say "A text from the shell is a variable, whatever is in it"
run "rcq --arg word Card -c '[.. | .text? | strings | select(test(\$word; \"i\"))]' titlecard.rc"
