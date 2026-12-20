# CMP: intrinsic size of a row or column with weighted children

Rendered by the CMP player on the JVM (`ImageComposeScene`, density 1) from one measure version 5
document: a 400 × 240 white row holding

- a grey column with `height(INTRINSIC_MIN)`, whose children are weighted 1 (red) and 2 (green),
  each holding a 40-high box; and
- a grey row with `width(INTRINSIC_MAX)` and an 8 gap, whose children are weighted 2 (blue, holding
  a 120-wide box) and 1 (yellow, holding an 80-wide box).

`CompositionalLinearMeasure.computeLinearIntrinsic` (and Compose's `RowColumnMeasurePolicy`) size
weighted children by the largest `intrinsic / weight` times the total weight:

| | column content height | row content width |
| --- | ---: | ---: |
| before | 40 + 40 = 80 (red 27, green 53) | 120 + 80 + 8 = 208 (blue 133, yellow 67) |
| after | max(40 / 1, 40 / 2) × 3 = 120 (red 40, green 80) | max(120 / 2, 80 / 1) × 3 + 8 = 248 (blue 160, yellow 80) |

Before: `intrinsic-weights-before.png`. After: `intrinsic-weights-after.png`. The same rule is what
the `lean_intrinsic_chains` and `lean_intrinsic_queries` conformance golds assert.
