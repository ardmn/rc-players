#!/usr/bin/env bash
# scripts/localize.sh. Use case: a flyer takes its photo from a server and its font from Google. A
# home screen widget can load neither, so put both in the document.
source "$(dirname "$0")/lib.sh"
needs rcrender

# A server of its own, in place of the web's and Google's, so that the demo needs no network.
mkdir web
cp "$REPO/rc-player/wasm/dist-assets/fonts/LobsterTwo-Regular.ttf" web/lobster.ttf
PHOTO="$REPO/renders/rcrec-tools/$(ls "$REPO/renders/rcrec-tools" | grep 'png$' | head -1)"
cp "$PHOTO" web/photo.png
PORT=$((20000 + RANDOM % 10000))
SITE=http://127.0.0.1:$PORT
echo "@font-face { font-family: 'Lobster Two'; src: url($SITE/lobster.ttf) format('truetype'); }" \
  > "web/css"
python3 -m http.server -b 127.0.0.1 -d web "$PORT" > /dev/null 2>&1 &
for _ in $(seq 50); do curl -fs "$SITE/css" > /dev/null && break; sleep 0.1; done

cat > flyer.json <<JSON
{ "header": { "width": 400, "height": 560 },
  "resources": { "bitmaps": { "photo": { "file": "web/photo.png" } } },
  "root": { "column": {
    "modifiers": [ { "fillMaxSize": 1 }, { "background": "#FFF8E1" }, { "padding": 24 } ],
    "children": [
      { "canvas": { "modifiers": [ { "fillMaxWidth": 1 }, { "height": 300 } ], "commands": [
        { "type": "drawScaledBitmap", "image": 42, "srcLeft": 0, "srcTop": 0, "srcRight": 600,
          "srcBottom": 500, "dstLeft": 0, "dstTop": 0, "dstRight": 352, "dstBottom": 293 } ] } },
      { "text": { "value": "Summer fair", "fontSize": 60, "fontFamily": "google:Lobster Two",
                  "color": "#AD1457" } },
      { "text": { "value": "Saturday, from ten", "fontSize": 28, "color": "#424242" } } ] } } }
JSON
json2rc flyer.json | rcawk -w -v site="$SITE" \
  'op == "BitmapData" { encoding = 1; data = site "/photo.png" }' > flyer.rc

say "What does this flyer take from elsewhere?"
run "rcinfo flyer.rc | grep '^image\\|^font'"

say "Download it all, and put it in"
export FONTS="$SITE/css?family="
run "localize.sh flyer.rc downloads > local.rc"
run "ls downloads; wc -c flyer.rc local.rc | head -2"
run "rcinfo local.rc | grep '^image\\|^font' || echo 'nothing from elsewhere'"
check "! rcinfo local.rc | grep -q '^image\\|^font'"

say "Or keep the photo in a file, and point at that"
run "localize.sh -f flyer.rc 'my pictures, für später' > files.rc"
run "rcinfo files.rc | grep '^image' | sed 's|//.*/|//…/|'"
check "rcinfo files.rc | grep -q '^image file://'"

say "With no network now, both draw the same, and the flyer itself has no photo"
for card in flyer local files; do rcrender -l "$card.rc" > "$card.png" 2>/dev/null; done
run "cmp local.png files.png && ! cmp -s flyer.png local.png && echo the same"
check "cmp local.png files.png && ! cmp -s flyer.png local.png"

say "What cannot be had is said, and stays as it was"
rm web/photo.png
run_failing "localize.sh flyer.rc elsewhere | rcinfo | grep '^image\\|^font'"

[[ -z "${KEEP:-}" ]] || cp local.png "$KEEP/flyer.png"
