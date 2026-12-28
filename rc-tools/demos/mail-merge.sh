#!/usr/bin/env bash
# scripts/mail-merge.sh. Use case: a birthday card for everyone in a spreadsheet whose birthday is
# this month, printed at home or at a print shop.
source "$(dirname "$0")/lib.sh"
needs rcrender
for tool in sqlite3 img2pdf mogrify; do
  command -v "$tool" > /dev/null || { echo "this demo needs $tool" >&2; exit 1; }
done

cat > people.csv <<'CSV'
name,birthday,age,from/by
Maria,1996-12-03,30,Yours at the bakery
"O'Brien & Söhne, all of you",1976-12-24,50,"Anna, Ben and Zoë"
Kenji,2019-07-15,7,Grandma
Ana/Ania,1986-12-30,40,The night shift
CSV
cat > card.json <<'JSON'
{ "header": { "width": 420, "height": 592 },
  "root": { "column": {
    "horizontalAlignment": "center", "verticalAlignment": "center",
    "modifiers": [ { "fillMaxSize": 1 }, { "background": "#FFF3E0" }, { "padding": 32 } ],
    "children": [
      { "text": { "value": "{age}", "fontSize": 170, "fontWeight": 700, "color": "#E65100" } },
      { "text": { "value": "Happy birthday,", "fontSize": 40, "color": "#4E342E" } },
      { "text": { "value": "{name}!", "fontSize": 40, "fontWeight": 700, "textAlign": "center",
                  "color": "#4E342E" } },
      { "spacer": { "modifiers": [ { "height": 40 } ] } },
      { "text": { "value": "{from/by}", "fontSize": 24, "color": "#8D6E63" } } ] } } }
JSON
json2rc card.json > card.rc
pages() { python3 -I -c '
import re, sys
for path in sys.argv[1:]:
    boxes = re.findall(rb"/MediaBox\s*\[\s*\S+\s+\S+\s+(\S+)\s+(\S+)\s*\]", open(path, "rb").read())
    print(path, len(boxes), "x".join("%.0f" % (float(n) / 72 * 25.4) for n in boxes[0]), "mm")
' "$@"; }

say "The template has a place for each column it wants"
run "rccat -q card.rc | grep -o 'text=.*{.*'"

say "An A6 card for each December birthday, at 300 dots per inch"
run "mail-merge.sh -p a6 -w \"strftime('%m', birthday) = '12'\" card.rc people.csv cards"
run "pages cards/*.pdf"
check "[ \$(pages cards/*.pdf | grep -c ' 1 105x148 mm') = 3 ]"

say "The same template for everyone, on American paper, two to a sheet"
run "mail-merge.sh -r 150 -p halfletter -n letter card.rc people.csv sheets"
run "pages sheets/sheets.pdf"
check "pages sheets/sheets.pdf | grep -q ' 2 279x216 mm'"

say "Nobody, a directory with others in it, or paper that nobody makes, is a mistake"
run_failing "mail-merge.sh -w 'age + 0 > 100' card.rc people.csv none"
run_failing "mail-merge.sh card.rc people.csv sheets"
run_failing "mail-merge.sh -p a99 card.rc people.csv none"

[[ -z "${KEEP:-}" ]] || cp cards/*.pdf sheets/sheets.pdf "$KEEP"
