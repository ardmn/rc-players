#!/usr/bin/env bash
# A card that reads its data itself, and a file of that data. Use case: the app plays the card over
# live data, with a player that knows the structured data operations; everything else, such as a
# widget, a picture in a notification or an older player, needs a plain card with the data in it.
source "$(dirname "$0")/lib.sh"
needs rcrender

cp "$REPO/rc-structured-data/sample/order-card.rc" .

say "The card holds no order, and an ordinary player skips the operations that would read one"
run_failing "rclint order-card.rc"

say "An order"
cat > order.json <<'JSON'
{
  "id": "1",
  "customer": { "display_name": "Ada Lovelace" },
  "line_items": [
    { "sku": "a", "title": "Apples", "qty": 2, "price": 1.5 },
    { "sku": "b", "title": "Bread", "qty": 1, "price": 2.25 },
    { "sku": "c", "title": "Cheese", "qty": 3, "price": 4.0, "packed": true }
  ]
}
JSON
run "jq -c '.line_items[]' order.json"

say "Both, as a plain card: the loop is written out, and each value is a constant"
run "rcedit -v -s order=order.json data order-card.rc > plain.rc"
run "rclint plain.rc && rcawk 'text { print text }' plain.rc"
check "rcawk 'text { print text }' plain.rc | grep -qx Cheese"

say "What is computed from the data folds away as well"
run "rcedit -v -s order=order.json optimize order-card.rc > small.rc"
check '[[ $(wc -c < small.rc) -lt $(wc -c < plain.rc) ]]'

say "The same order as a widget for Android 16"
run "rcedit -s order=order.json appwidget36 order-card.rc > widget.rc && rclint -p appwidget36 widget.rc && echo safe"

say "A picture for each order of a file of them"
jq -c '., (.id = "2" | .customer.display_name = "Alan Turing" | .line_items |= .[:1])' order.json \
  > orders.jsonl
run 'while read -r order; do
  id=$(jq -r .id <<< "$order")
  rcedit -s order=<(echo "$order") data order-card.rc 2> /dev/null | rcrender > "order-$id.png"
done < orders.jsonl; file order-*.png'
check "! cmp -s order-1.png order-2.png"
