#!/usr/bin/env bash
# rclint, like lint. Use cases: a card works in the app's own player and is blank on an Android 16
# home screen, which CI should say before a release; and one file of a cache makes a player fail.
source "$(dirname "$0")/lib.sh"

say "Fine for the AndroidX player"
run "rclint titlecard.rc && echo fine"

say "For the player built into Android 16"
run_failing "rclint -p appwidget36 titlecard.rc | cut -c1-140"

say "A mistake made by hand: an id that nothing defines any more"
run_failing "rccat -qa speaker.rc | sed '/TextData id=57/d' | rccat -r | rclint"

mkdir cache
cp speaker.rc cache/0f3a; cp titlecard.rc cache/19bc; cp cart.rcrec cache/2d07
head -c 900 titlecard.rc > cache/77e1
echo '<html><body>502 Bad Gateway</body></html>' > cache/a410

say "Which of these downloads is the bad one?"
run_failing "rclint cache/*"
