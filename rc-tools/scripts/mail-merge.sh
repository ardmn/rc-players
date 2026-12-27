#!/usr/bin/env bash
# A card or flyer for each person in a spreadsheet, as PDF pages the size of real paper.
#
#   mail-merge.sh [-p PAPER] [-n SHEET] [-r DPI] [-w WHERE] TEMPLATE.rc PEOPLE.csv DIRECTORY
#
#   -p  the paper: a3 to a7, letter, halfletter, postcard, or millimetres as 148x210 (a6)
#   -n  put as many on each SHEET as fit, to cut apart: one sheets.pdf, and not one PDF each
#   -r  dots per inch (300, which is what a print shop asks for)
#   -w  only the rows for which this SQL is true: "strftime('%m', birthday) = '12'". Every column is
#       text, so a number is compared as "age + 0 > 17".
#
# DIRECTORY may have no PDFs in it yet. {name} in any text of TEMPLATE becomes what the column "name" says. The paper lies the way the
# template does. A template has no size of its own on paper: it is laid out again in the paper's
# shape, as wide as its header says, so the same one makes an A6 card and a Letter poster.
#
# PEOPLE is CSV with a line of column names, or a spreadsheet that LibreOffice reads. It takes
# sqlite3, jq, ImageMagick and img2pdf.
set -euo pipefail

usage() { sed -n '2,/^set/{/^#/p;}' "$0" >&2; exit 2; }
fail() { echo "mail-merge: $*" >&2; exit 2; }

paper=a6 sheet='' dpi=300 where=1
while getopts p:n:r:w: option; do
  case $option in
    p) paper=$OPTARG ;; n) sheet=$OPTARG ;; r) dpi=$OPTARG ;; w) where=$OPTARG ;; *) usage ;;
  esac
done
shift $((OPTIND - 1))
[[ $# = 3 ]] || usage
template=$1 people=$2 out=$3
[[ "$dpi" =~ ^[1-9][0-9]*$ ]] || fail "-r takes dots per inch, not $dpi"

# Millimetres, the short side first unless given as numbers.
millimetres() {
  case $1 in
    a3) echo 297 420 ;; a4) echo 210 297 ;; a5) echo 148 210 ;; a6) echo 105 148 ;; a7) echo 74 105 ;;
    letter) echo 215.9 279.4 ;; halfletter) echo 139.7 215.9 ;; postcard) echo 101.6 152.4 ;;
    *) [[ "$1" =~ ^([0-9.]+)x([0-9.]+)$ ]] || fail "no paper is called $1"
      echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}" ;;
  esac
}

# What an earlier run made for others would be printed with this one's.
for old in "$out"/*.pdf; do [[ ! -e "$old" ]] || fail "$out has PDFs in it already"; done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out" "$work/cards" "$work/pages"

if [[ "$people" != *.csv ]]; then
  soffice --headless --convert-to csv --outdir "$work/sheet" "$people" > "$work/log" 2>&1 \
    || { cat "$work/log" >&2; exit 1; }
  mv "$work"/sheet/*.csv "$work/people.csv"
else
  cp "$people" "$work/people.csv"
fi

# A card for each row: the row becomes a script for rcsed, which a name with / or & in it survives.
# Its command names a file beside it, so that no quote in a path ends the name.
(cd "$work" && sqlite3 -json :memory: ".import --csv people.csv people" \
  "select * from people where $where") | jq -c '.[]' > "$work/rows"
[[ -s "$work/rows" ]] || fail "nobody in $2"
count=0
while read -r row; do
  count=$((count + 1))
  jq -r 'to_entries[] | (.value | tostring | tojson[1:-1] | gsub("(?<c>[&/\\\\])"; "\\\(.c)")) as $value
    | (.key | tojson[1:-1] | gsub("(?<c>[][/.*^$\\\\])"; "\\\(.c)")) as $column
    | "/^ *TextData/s/{\($column)}/\($value)/g"' <<< "$row" > "$work/row.sed"
  name=$(jq -r 'to_entries[0].value | tostring | gsub("[^\\p{L}\\p{N}]+"; "-")' <<< "$row")
  rcsed -f "$work/row.sed" "$template" > "$work/cards/$(printf %03d "$count")-$name.rc"
done < "$work/rows"

# The paper lies as the template does, and the layout is as wide as the template's.
read -r width height < <(rcinfo "$template" \
  | awk '$1 == "header" { of[$2] = $3 } END { print of["width"], of["height"] }')
read -r across down < <(millimetres "$paper" | awk -v w="$width" -v h="$height" \
  '{ if ((w > h) != ($1 > $2)) print $2, $1; else print $1, $2 }')
read -r tall scale < <(awk -v w="$width" -v a="$across" -v d="$down" -v dpi="$dpi" \
  'BEGIN { printf "%d %.6f\n", w * d / a + 0.5, a / 25.4 * dpi / w }')
rcrender -g "${width}x$tall" -s "$scale" -C "$work/pages" "$work"/cards/*.rc
# Paper is white where a card has no background.
mogrify -background white -alpha remove -alpha off "$work"/pages/*.png

if [[ -z "$sheet" ]]; then
  for page in "$work"/pages/*.png; do
    img2pdf --pagesize "${across}mmx${down}mm" --fit fill -o "$out/$(basename "$page" .png).pdf" "$page"
  done
  echo "$count of ${across} x $down mm in $out" >&2
  exit
fi

# The sheet lies the way that more of them fit.
read -r columns rows wide high < <(millimetres "$sheet" | awk -v a="$across" -v d="$down" '
  function fit(space, size) { return int(space / size + 0.001) }
  { up = fit($1, a) * fit($2, d); side = fit($2, a) * fit($1, d)
    if (up >= side) print fit($1, a), fit($2, d), $1, $2; else print fit($2, a), fit($1, d), $2, $1 }')
[[ $((columns * rows)) -gt 0 ]] || fail "$paper does not fit on $sheet"
dots() { awk -v mm="$1" -v dpi="$dpi" 'BEGIN { printf "%d", mm / 25.4 * dpi + 0.5 }'; }
# Not montage, which wants a font for labels even when there are none. The last sheet's cards lie
# where the others' do, so that all the sheets are cut the same way.
magick=$(command -v magick || command -v convert)
w=$(dots "$across") h=$(dots "$down")
pages=("$work"/pages/*.png)
for ((first = 0; first < ${#pages[@]}; first += columns * rows)); do
  lines=()
  for ((at = first; at < first + columns * rows && at < ${#pages[@]}; at += columns)); do
    left=$((first + columns * rows - at))
    lines+=("(" "${pages[@]:at:left < columns ? left : columns}" -resize "${w}x$h!" +append ")")
  done
  "$magick" -background white "${lines[@]}" -append -gravity northwest \
    -extent "$((w * columns))x$((h * rows))" -gravity center \
    -extent "$(dots "$wide")x$(dots "$high")" "$work/sheet-$(printf %04d "$first").png"
done
img2pdf --pagesize "${wide}mmx${high}mm" --fit fill -o "$out/sheets.pdf" "$work"/sheet-*.png
echo "$count of ${across} x $down mm, $((columns * rows)) to a sheet of $wide x $high mm, in $out/sheets.pdf" >&2
