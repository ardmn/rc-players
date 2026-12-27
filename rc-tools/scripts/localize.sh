#!/usr/bin/env bash
# Finds the images and fonts that a document takes from elsewhere, downloads them, and writes the
# document with them inside it, for a widget or a device with no network.
#
#   localize.sh [-f] CARD.rc DIRECTORY > LOCAL.rc
#
#   -f  point at the downloaded images as files, and do not put them in the document. Fonts are put
#       in all the same: a document has no way to say where a font's file is.
#
# What it downloads stays in DIRECTORY, and is not downloaded again. A font is downloaded when its
# name says where from, as google:Lobster does, from FONTS, Google's address unless it is set.
# What could not be had is said on standard error, left as it was, and makes the status 1.
set -euo pipefail

files=
if [[ "${1:-}" = -f ]]; then files=yes; shift; fi
[[ $# = 2 ]] || { sed -n '2,/^set/{/^#/p;}' "$0" >&2; exit 2; }
card=$1
mkdir -p "$2"
directory=$(cd "$2" && pwd)
FONTS=${FONTS:-https://fonts.googleapis.com/css2?family=}

# The file that holds what is at an address, downloaded unless it is there.
download() {
  local file
  file=$directory/$(printf %s "$1" | cksum | cut -d ' ' -f 1).$2
  if [[ ! -s "$file" ]]; then
    curl -fsSL --max-time 30 -o "$file.part" "$1" || return
    mv "$file.part" "$file" || return
  fi
  printf %s "$file"
}

# A family's stylesheet names the font file. Google answers curl with TrueType, which players read.
font() {
  local family=${1#google:} sheet address
  sheet=$(download "$FONTS${family// /+}" css) || return
  address=$(sed -n 's/.*url(\([^)]*\)).*/\1/p' "$sheet" | head -1)
  [[ -n "$address" ]] && download "$address" ttf
}

# A path as an address has it: a space is %20.
address_of() {
  local LC_ALL=C path=$1 at c
  printf file://
  for ((at = 0; at < ${#path}; at++)); do
    c=${path:at:1}
    case $c in [a-zA-Z0-9/._~-]) printf %s "$c" ;; *) printf %%%02X "$(($(printf %d "'$c") & 255))" ;; esac
  done
}

status=0
missing() {
  echo "$card: $1 was not downloaded, and is left as it is" >&2
  status=1
}

embed=()
moved=$(mktemp)
trap 'rm -f "$moved"' EXIT
while read -r kind name; do
  case $kind:$name in
    image:http*)
      if ! file=$(download "$name" image); then missing "$name"
      elif [[ -n "$files" ]]; then printf '%s\t%s\n' "$name" "$(address_of "$file")" >> "$moved"
      else embed+=(-e "$name=$file"); fi ;;
    font:google:*) if file=$(font "$name"); then embed+=(-e "$name=$file"); else missing "$name"; fi ;;
    font:*) missing "the font $name" ;;
  esac
done < <(rcinfo "$card" | grep -E '^(image|font) ')

# shellcheck disable=SC2016 # The program is rcawk's.
rcawk -w -v moved="$moved" '
  BEGIN { while ((getline pair < moved) > 0) { split(pair, part, "\t"); file[part[1]] = part[2] } }
  op == "BitmapData" && encoding == 1 && data in file { data = file[data]; encoding = 2 }
' "$card" | rcedit ${embed[@]+"${embed[@]}"} embed
exit $status
