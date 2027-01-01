#!/usr/bin/env bash
# rc2json, like protoc --decode. Use case: a question about documents that jq can answer and that no
# tool here was made for. The JSON is what AndroidX's own operations say of themselves.
source "$(dirname "$0")/lib.sh"
needs rc2json

say "What does a document say?"
run "rc2json titlecard.rc | jq -r '.. | objects | select(.type == \"TextData\").text' | sort -u"

say "How is it laid out? The components, by what holds them"
run "rc2json titlecard.rc | jq -r 'def show(\$in): if .id? and .list? then
    \$in + .type, (.list[] | show(\$in + \"  \")) else empty end;
    .operations[] | show(\"\")'"

say "Which of these cards have something to tap, and what does each tap do?"
run "mkdir cards; cp $CORPUS/*button*ideal__default* cards; ls cards | wc -l"
run "rc2json -c cards/*.rc | jq -r '.. | objects | select(.type == \"ClickModifierOperation\")
    | [.list[]?.type] | join(\", \")' | sort | uniq -c"

say "A table for a spreadsheet: each text and its id"
run "rc2json titlecard.rc | jq -r '(.. | objects | select(.type == \"TextData\"))
    | [.textId, .text] | @csv'"
check "rc2json titlecard.rc | jq -e '.operations | length > 1' > /dev/null"
