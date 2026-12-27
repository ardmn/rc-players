#!/usr/bin/env bash
# rcedit, edits that have names. Use cases: a card made for the app should be an app widget as well,
# on phones with Android 16, whose player reads less than the app's; and a document has to be
# smaller.
source "$(dirname "$0")/lib.sh"

say "What is wrong with this card as a widget?"
run_failing "rclint -p appwidget36 titlecard.rc | cut -c1-140"

say "Make it safe, saying what each edit did, and what will look different"
run "rcedit -v -d 2.625 appwidget36 titlecard.rc > widget.rc"
check "! cmp -s titlecard.rc widget.rc"

say "Check it"
run "rclint -p appwidget36 widget.rc && echo safe"

say "What cannot be mended is reported, and the status says so"
cp "$REPO/rc-player/aot-sample/fixtures/custom-component.rc" chart.rc
run_failing "rcedit appwidget36 chart.rc 2>&1 > /dev/null | cut -c1-140"

say "Each edit is there on its own too"
run "rcedit -l | sed -n '/^Edits/,\$p'"

say "The whole catalog, made smaller"
run "cp $CORPUS/*.rc . && cat *.rc | wc -c && rcedit -i optimize *.rc && cat *.rc | wc -c"
