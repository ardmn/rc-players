#!/usr/bin/env bash
# scripts/query-card.sh. Use case: a screen in the kitchen shows the open orders. The database
# knows them, and nothing between it and the screen is a server that anybody wrote.
source "$(dirname "$0")/lib.sh"
needs json2rc
command -v sqlite3 > /dev/null || { echo "this demo needs sqlite3" >&2; exit 1; }
PORT=$((20000 + RANDOM % 10000))

sqlite3 shop.db "create table orders (id integer primary key, dish text, seat int, done int);
  insert into orders (dish, seat, done) values ('Soup', 4, 0), ('Pasta', 2, 0);"
cat > orders.sql <<'SQL'
select dish, seat from orders where not done order by id limit 8;
SQL
cat > orders.jq <<'JQ'
def line($text; $size): { text: { value: $text, fontSize: $size, color: "#FFFFFF" } };
{ header: { width: 480, height: 640 },
  root: { column: {
    modifiers: [ { fillMaxSize: 1 }, { background: "#263238" }, { padding: 32 } ],
    children: ([ line("\(length) open"; 56) ] + map(line("\(.seat)  \(.dish)"; 40))) } } }
JQ

say "A query, and the card its rows make"
run "cat orders.sql; query-card.sh shop.db orders.sql orders.jq live.rc"
run "rccat -q live.rc | grep -o 'TextData.*'"

say "watch asks again every second, and rcsocat streams what changed to every screen"
printf '$ watch -n 1 query-card.sh shop.db orders.sql orders.jq live.rc &\n'
TERM=${TERM:-dumb} watch -n 1 query-card.sh shop.db orders.sql orders.jq live.rc \
  > /dev/null 2>&1 < /dev/null &
serve "rcsocat WATCH:live.rc WS-LISTEN:$PORT"
run "rcsocat ws://127.0.0.1:$PORT/ screen.rcrec &"
sleep 0.5

# Waits until the screen got as many versions of the card.
shown() {
  for _ in $(seq 150); do
    [[ $(rctar tf screen.rcrec 2> /dev/null | wc -l) -ge $1 ]] && return
    sleep 0.1
  done
  echo "the screen got no version $1" >&2
  exit 1
}
shown 1
run "sqlite3 shop.db \"insert into orders (dish, seat, done) values ('Cake', 4, 0)\""
shown 2
run "sqlite3 shop.db \"update orders set done = 1 where dish = 'Soup'\""
shown 3

say "What the screen got: the card once, and then only changes"
run "rccat screen.rcrec | grep 'Document\\|Changeset'"
run "last=\$(rctar tf screen.rcrec | tail -1 | grep -o '[^ ]*$'); rctar -xO -f screen.rcrec \$last | rccat -q | grep -o 'TextData.*'"
last=$(rctar tf screen.rcrec | tail -1 | grep -o '[^ ]*$')
check "rctar -xO -f screen.rcrec $last | rccat -q | grep -q '4  Cake'"
check "! rctar -xO -f screen.rcrec $last | rccat -q | grep -q Soup"

# Nothing may write here once it is gone.
jobs -p | xargs kill
wait 2> /dev/null || true
