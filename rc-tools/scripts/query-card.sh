#!/usr/bin/env bash
# The answer to a SQL query, as a document: what `watch` can run to keep a card up to date.
#
#   query-card.sh DATABASE QUERY.sql CARD.jq LIVE.rc
#
# CARD.jq makes the card, as the JSON that json2rc reads, of the array of rows. LIVE.rc is written
# only when the rows or CARD.jq changed, and in one step, so that what follows it never sees half a document:
#
#   watch -n 2 query-card.sh shop.db orders.sql orders.jq live.rc
#   rcsocat WATCH:live.rc WS-LISTEN:8080
set -euo pipefail
[[ $# = 4 ]] || { sed -n '2,/^set/{/^#/p;}' "$0" >&2; exit 2; }

rows=$(sqlite3 -readonly -json "$1" < "$2")
rows=${rows:-[]} # sqlite3 says nothing at all of no rows
if [[ ! -e "$4" || "$3" -nt "$4" || "$rows" != "$(cat "$4.rows" 2>/dev/null)" ]]; then
  jq -f "$3" <<< "$rows" | json2rc > "$4.new"
  mv "$4.new" "$4"
  printf '%s\n' "$rows" > "$4.rows"
fi
jq -r '.[] | [.[]] | @tsv' <<< "$rows"
