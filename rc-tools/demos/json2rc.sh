#!/usr/bin/env bash
# json2rc, like protoc --encode. Use case: a server with data, a template and no Compose. The JSON
# is the one that AndroidX's RemoteComposeJsonParser takes.
source "$(dirname "$0")/lib.sh"
needs json2rc

cat > weather.json <<'JSON'
{
  "header": { "width": 400, "height": 200 },
  "resources": { "colors": { "sky": "#4FC3F7", "ink": "#102027" } },
  "root": {
    "column": {
      "modifiers": [ { "fillMaxSize": 1 }, { "background": "@colors.sky" }, { "padding": 24 } ],
      "children": [
        { "text": { "value": "City", "fontSize": 32, "color": "@colors.ink" } },
        { "text": { "value": "0°", "fontSize": 80, "color": "@colors.ink" } }
      ]
    }
  }
}
JSON

say "A card written by hand"
run "json2rc weather.json > weather.rc"
run "rccat -q weather.rc | grep Text"

say "One for each city, from data: jq fills in the template"
echo '[{"city":"Tallinn","now":"-4°"},{"city":"Lisbon","now":"17°"}]' > now.json
run "cat now.json"
cat > fill.jq <<'JQ'
.root.column.children[0].text.value = $row.city | .root.column.children[1].text.value = $row.now
JQ
run "jq -c '.[]' now.json | while read -r row; do
    jq --argjson row \"\$row\" -f fill.jq weather.json | json2rc > \$(jq -r .city <<< \"\$row\").rc
  done"
run "rccat -q Tallinn.rc | grep TextData; rclint Tallinn.rc Lisbon.rc && echo 'both play'"
check "rccat -q Lisbon.rc | grep -q 17°"

say "And what a tap changes is JSON too"
run "jq '.root.column.modifiers += [{ onClick: { type: \"hostAction\", name: \"refresh\" } }]' \\
    weather.json | json2rc | rcinfo | grep refresh"

say "A mistake says where it is"
run_failing "sed 's/\"column\"/\"colum\"/' weather.json | json2rc > broken.rc"
