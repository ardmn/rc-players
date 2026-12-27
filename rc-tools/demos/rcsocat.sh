#!/usr/bin/env bash
# rcsocat, like socat. Use cases: serving the file you are editing to a real phone, looking at what
# a live server sends, and keeping it.
source "$(dirname "$0")/lib.sh"
PORT=$((20000 + RANDOM % 10000))

cp titlecard.rc live.rc
say "Serve a file: a player at this address shows each version as the file is saved"
serve "rcsocat WATCH:live.rc WS-LISTEN:$PORT"

say "Record what a player there would get, while the file changes"
run "rcsocat ws://127.0.0.1:$PORT/ session.rcrec &"
sleep 0.5
run "rcsed -i 'TextData s/Content/Edited/' live.rc"
sleep 0.8
run "rccat session.rcrec | grep 'Document\|Changeset'"
check "[ \$(rctar tf session.rcrec | wc -l) = 2 ]"

say "curl gets the newest version, whole"
run "curl -s http://127.0.0.1:$PORT/ | rccat | grep 'text=\"Edited'"
kill $SERVER

say "Over plain TCP a stream is just bytes, so any program can carry it: here, bash"
serve "rcsocat -1 cart.rcrec,speed=0 TCP-LISTEN:$((PORT + 1))"
run "cat < /dev/tcp/127.0.0.1/$((PORT + 1)) | rccat | tail -1"

say "What a loop makes is a stream too: a card with the time in it, while it changes"
cat > clock.sh <<'SH'
for i in 1 2 3; do
  rcawk -w -v now="$(date +%T.%N)" 'name(id) == "USER:name" && op == "TextData" { text = now }' speaker.rc
  sleep 0.4
done
SH
run "cat clock.sh; bash clock.sh | rcsocat - clock.rcrec"
run "rctar tf clock.rcrec"
check "[ \$(rctar tf clock.rcrec | wc -l) = 3 ]"

say "Or let watch write a file, and serve that:  watch -n 60 'make-card > live.rc'"
