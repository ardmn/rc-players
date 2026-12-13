# Weighted Row and Column: AndroidX View reference

`androidx/*.rc` were written by AndroidX's own `RemoteComposeContextAndroid` and rendered by the
real AndroidX View player (`RemoteComposePlayer`, `remote-player-view`) on an API 35 emulator.
`androidx/*.png` are those renders, at 1 px per document unit. The program is
[`WeightedStackCaptureTest.kt`](WeightedStackCaptureTest.kt), run as an androidTest of
`compose/remote/remote-player-view` at androidx-main `1d133428c1c7` (2026-12-07).

Each document is a 300 × 50 Row (or 50 × 300 Column) centred in a white Box: a red 50 mark, the
weighted child (yellow), then blue and green 50 marks. When the stack fills, the marks start at 0,
200 and 250; when it stays packed, at 75, 125 and 175. Two documents put a magenta mark and a
second child (cyan) after the weighted child.

Eight more documents are documents of this set edited by hand (a field changed or a child added), so
the program above does not write them and they have no View render. Their expected marks come from
AndroidX `remote-core` at the same revision, played on the JVM with `SoftwareRasterPaintContext` at
300 × 50, and from the share rule `weight * free / sum of weights` (`RowLayout.java:484-511`):

| Document | Edit | AndroidX remote-core |
| --- | --- | --- |
| `row-weight-fill-height` | the weighted child's height is `fillMaxHeight` | the child spans 50..200 and the full height |
| `row-centered-short-weight` | the Row centres vertically; the weighted child is 20 tall | the child sits at 15..35 |
| `row-half-weight` | the weight is 0.5 | fills: red, blue and green at 0, 200 and 250 |
| `row-two-quarter-weights` | a second weighted child after blue; both weigh 0.25 | 75 each: blue at 125, green at 250 |
| `row-two-weights-first-padded` | two weights 1; the first has padding 10 left and right | 75 each: blue at 125 |
| `row-two-weights-first-padded-invisible` | the same, the first child invisible | 75 each: blue at 125 |
| `row-gone-and-plain-weights` | `row-gone-weight` with a second weight 1 after blue | the gone one takes nothing: blue at 50, green at 250 |
| `row-conditional-and-plain-weights` | a second weight 1 inside `ConditionalOperations` | the plain one takes 150: blue at 200 |

Eight more documents were assembled byte by byte in the same wire format (white 300 × 50 Box,
Row of 50-unit marks) and played the same way on `remote-core`; the marks below are its pixels:

| Document | Case | AndroidX remote-core |
| --- | --- | --- |
| `row-spaced-weight` | `spacedBy(4)`, one weight | blue at 196, green at 250: the share is 138 |
| `row-spaced-gone-and-plain-weights` | `spacedBy(4)`, a gone weight before blue, a plain one after | blue at 54, green at 250 |
| `row-spaced-weight-after-exact-width` | `spacedBy(4)`, width 30 then a weight | packed: red 54, blue 142, green 196 |
| `row-content-wrapper-with-weight` | a Content with a weight modifier, then a plain weight | the Content is not drawn: blue at 50 |
| `row-nested-bare-content-weight` | a weighted child inside two bare Contents | not laid out: packed at 75, 125, 175 |
| `row-nested-bare-content-exact` | a 50 px child inside two bare Contents | not drawn: packed at 75, 125, 175 |
| `row-content-wrapper-exact` | a 50 px child inside a Content with a width | not drawn: packed at 75, 125, 175 |
| `row-weighted-long-word`, `row-weighted-sentence` | a weighted Text | fills: blue at 200, green at 250 |
| `row-dark-theme-weight` | a weight inside a dark-theme section, two weights | laid out in light theme: blue at 125 |

In the compositional Flow fixtures, the red child has width weight 1 and a height-fill
modifier. The blue sibling is fixed at 30 × 20 and starts at x=70 in the 100-unit row.
`flow-weight-zero-height-fill` and `flow-wrap-weight-zero-height-fill` have zero red pixels.
`flow-weight-half-height-fill` paints red to y=30 in an exact 60-unit Flow.
`flow-weight-default-height-fill` uses the plain NaN default and paints red to y=60.
The expected pixels were measured with AndroidX remote-core at the same revision.
The unweighted pair `flow-zero-height-fill-{legacy,default}-measure` differs only in its measure
version header property. AndroidX legacy measurement fills the red box to the 60-unit height.
Default compositional measurement leaves the red box empty while the blue sibling stays at x=47.
`flow-weight-half-viewport-height-fill` applies half the viewport height, capped by the
60-unit Flow. AndroidX paints the red mark to y=60 in a 200-unit viewport and y=50 in a
100-unit viewport.
The wrapping cases `flow-wrap-legacy-fractional-viewport-height` and
`flow-wrap-fractional-constrained-height` run in a 100-unit viewport with a 200-unit
parent. The height fraction is 0.2. AndroidX draws the red box to y=20 with the
viewport-relative height modifier under measurement version 4 and with the regular
height-fill modifier under version 5.

The line-admission fixtures use a 100 × 60 Flow and a blue 30 × 20 Box. A red weighted
Box with a 100-unit minimum width breaks the line. AndroidX measures its intrinsic
height before assigning its final fill height. With empty red content and full fill,
blue starts at y=60. With a 50-unit intrinsic child, leading 50-unit padding, or
unweighted full-height red content, AndroidX leaves blue out. Trailing padding
retains blue at y=60.

A weighted Column counts the sum of its children's intrinsic heights without
the gap. Text contributes its measured text height, including when its layout
has an exact height modifier. A weighted nested Flow counts its tallest child
across all rows. Both containers use their allocated fill height when placing
the blue box on the next line.

The following pairs of Row and Column documents use the same wire format and AndroidX
`remote-core` pin. Coordinates run along the stack's main axis.

| Document suffix | Case | AndroidX remote-core |
| --- | --- | --- |
| `zero-padded-only-{0,4}` | a weight 0 with 10 units of padding on each side | the packed blue mark starts at 135 or 137 |
| `zero-padded-mixed-{0,4}` | the padded zero weight followed by a positive weight | blue starts at 70 or 78, green at 250 |
| `exact-after-weight-{0,4}` | a size of 30 after a weight on the same axis | yellow spans 50..200 or 54..192 |
| `spaced-weight-space-{between,evenly,around}` | positive weight, a Space arrangement and `spacedBy(4)` | yellow spans 50..200 and blue starts at 200 for all three |
| `collapsible-space-{between,evenly,around}` | a GONE weight and two marks in an exact 220 units | blue starts at 210, 170 or 180 respectively |
| `collapsible-gone-4`, `collapsible-gone-wrap-4` | a GONE weight and two marks with one gap | red and blue start at 98 and 152 in either sizing mode |

The conditional fixtures wrap the cyan box of each `{row,column}-dark-visible[-collapsible]`
document in `ConditionalOperations`. The condition compares the literals `1 == 1` or `1 == 0`
(`-false`). The `conditional-visible` cases use the same true condition without the two theme
markers. AndroidX paints no cyan in any of these cases. The yellow share spans 54..192, the same
as when the cyan box is GONE. `flow-dark-conditional` uses the experimental AndroidX profile, a
Flow with up to five items in one line and a fixed 50 px yellow mark. AndroidX paints red at 44
and yellow at 98, with no cyan.

The `row-*-action` cases set the yellow mark's visibility from an integer initially set to VISIBLE.
A RunAction changes it to GONE when it runs. AndroidX keeps the mark visible when the action is
inside the conditional box, whether the Row's children are direct or wrapped in Content.
AndroidX removes the yellow mark when the action is inside a direct box or in the structural
Content itself. The `row-guarded-content-action-*` cases move the action into a Content within
`ConditionalOperations`, either directly under the Row or inside the Row's structural Content.
For `1 == 1` and `1 == 0`, the yellow mark stays visible at [54,192).

The following hand-assembled fixtures use the same pinned AndroidX `remote-core` renderer.
The Row and Column use start alignment. Flow uses the experimental profile.

| Document | Case | AndroidX remote-core |
| --- | --- | --- |
| `{row,column}-guarded-wrapper-{0,1}` | A weighted yellow Box inside Content, itself the direct child of a false or true ConditionalOperations | yellow is absent, the fixed marks start at 0, 50 and 100, and the stack wraps to 150 units |
| `flow-weight` | A single weighted yellow Box and three fixed marks inside a 300-unit line | yellow spans [50,200), blue starts at 200 |
| `flow-weight-two-lines` | A 300-unit Flow with up to three children per line and 5-unit gaps | the first line's 1:2 weights take 80 and 160 units, the second line's only weight takes 190 |
| `flow-weight-gone` | A GONE weighted child before the two shown weights | the same 80 and 160-unit shares as above, with no additional gap or line |
| `flow-weight-space-{start,between,evenly,around}` | One weighted child and an authored gap of 8 | yellow spans [58,184) with Start and [50,200) with the distributed arrangements |
| `flow-weight-min-within-line`, `flow-weight-max` | The first line's yellow child has minimum 100 or maximum 60 | yellow takes the 80-unit weighted share after the line is chosen |
| `flow-weight-min-wrap`, `flow-weight-constraint-wrap` | The yellow child has minimum 250 in a 299-unit Flow, encoded as WidthIn or DimensionConstraints | red stays alone on the first line; on the second line yellow occupies [0,98) and cyan occupies [103,299) |
| `flow-weight-min-unlimited-wrap-height` | The same weighted minimum with wrapping height and both count limits unbounded | the weighted minimum still forces the line break |
| `flow-weight-intrinsic-child` | A weighted Box with a 20-unit inner child sits between 50- and 20-unit marks | its natural width fits the row, and its final share is 30 |
| `flow-weight-unlimited-lines`, `flow-weight-fill-width` | A 10-unit box and two quarter-weight boxes, unlimited line and item counts, exact or fill width of 100 units | yellow occupies [10,55) and blue [55,100) on the first line |
| `flow-weight-fill-width-two-lines` | Fill width of 100 units and 5-unit horizontal gaps; line one has two weights (1:2), line two has one | weights occupy [65,75) and [80,100) at y=0, then [65,100) at y=18 |
| `flow-child-leading-padding` | First 50-unit box has 13 units of padding before its width | red occupies [13,63) on line one, yellow [0,50) on line two |
| `flow-leading-padding`, `flow-trailing-padding` | The 100-unit Flow puts 13 units of padding before or after its width | yellow starts at (63,0) with outer padding and at (13,18) with inner padding |
| `flow-height-cap` | Two 18-unit lines, 25 units of height and an authored limit of five lines | only red and yellow on line one are visible |
| `flow-fixed-child-taller-than-height` | The first box requests 35 units in a 25-unit Flow | red measures 25 units, yellow measures 18, and line two is hidden |
| `flow-child-fill-{exact,capped,parent,remaining,remaining-intrinsic}-height` | The red box fills the available height of a Flow with an exact height of 45, a cap of 50, a parent height of 80, or 40 remaining below a fixed or wrapping Column sibling | red fills that height and the second line is hidden |
| `flow-row-weight-one-line`, `flow-row-weight-two-lines` | A Row has a 60-unit sibling and a Flow with width weight 1 | at Row width 100 the Flow gets 40, so it shows red alone or red and blue on separate lines. Changing the one-line Row's width to 160 puts red, blue and green on one line |
| `flow-width-wrap-auto-height-bottom` | A 100-unit Flow wraps its height, aligns children at the bottom, and wraps by width before reaching its item limit | the Flow is 36 units tall, with red and yellow at y=0 and blue and green at y=18 |
| `flow-nested-root-fill-width-auto-height-bottom`, `flow-nested-root-fill-height-bottom` | A root Flow fills width and aligns 54 units of rows to the bottom | the auto-height version starts at y=0, and the fill-height version starts at y=66 |
| `flow-nested-width-wrap-auto-height-bottom[-padded]` | A bottom-aligned Flow wraps its height around a nested Flow with 100 units of usable width, either directly or inside 20 units of padding on each side | red starts at y=0, yellow at y=18 and green at y=36 |
| `flow-nested-{fill-width,root-fill-width,intermediate-fill-width}-auto-height-bottom` | A nested Flow wraps in 100 available units inherited from an exact Box, the document root, or an enclosing Flow | the same three visible rows |
| `flow-nested-fraction-after-leading-padding[-and-background]` | A Flow takes 75% of the width left after 10 units of padding on each side in a 160-unit parent, with an optional background between modifiers | the inner width is 105 so red and yellow share the first row, blue starts the second, and green the third |
| `flow-top-padding-before-height`, `flow-top-padding-after-height` | A 36-unit Flow with two 18-unit lines and 7 units of padding before or after its height | with outer padding blue starts at y=25, with inner padding the second line is gone |
| `flow-intrinsic-line-cap` | Three wrapping boxes, at most two items per row and a one-line limit | red and yellow occupy the first line, blue is hidden |
| `flow-intrinsic-overflow-width` | A 100-unit fill-width Flow with wrapping 60- and 50-unit boxes and a one-line limit | only the first box fits |
| `flow-intrinsic-overflow-height` | Wrapping 18-unit boxes in a Flow of height 25 with at most two items per row | only the first two boxes are visible |
| `flow-intrinsic-nested` | A wrapping Flow with two retained 25-unit boxes followed by a 50-unit green box in the outer Flow | the green box fits at x=50, and the inner Flow's third box is hidden |
| `flow-intrinsic-text` | A short, wrapping label followed by a 60-unit blue box in a single 100-unit line | the box fits. Replacing the label with a wider one moves the box beyond the line limit |
| `flow-intrinsic-host-font` | The label has six units left beside a 94-unit mark | Rune shows the mark with the default font and hides it with the wider Noto Sans Mono label |
| `flow-intrinsic-parent-padding` | A 100-unit parent pads each side by 10 units before offering space | the first box fits at x=10 and the second box is hidden |
| `flow-fractional-fill-padding-{single,split}-tight` | A 160-unit parent and 20 units of leading padding leave 140 units, and the Flow takes 75% | two 44-unit boxes fit on line one and the third starts line two |
| `flow-intrinsic-deep-fit`, `flow-intrinsic-deep-overflow` | Six nested limited Flows leave 40 units for a green box | the 40-unit box fits at x=60 and the 41-unit box is hidden |
| `flow-zero-items`, `flow-zero-lines`, `flow-negative-line-limit` | An author sets a nonpositive line or item limit | only the Flow's own green background remains |
| `flow-zero-lines-with-gone` | A zero-line Flow contains an authored GONE child alongside visible children | the player draws an empty Flow |

`compare/<case>.png` shows, left to right: AndroidX View, Rune and GPUI at the earlier PR head
(`9b100006`), Rune and GPUI on `main`, and Rune and GPUI with this change.

| Case | AndroidX View |
| --- | --- |
| `row-weight`, `column-weight`, `collapsible-row-weight` | fills |
| `row-state-layout-weight` (a weighted StateLayout) | fills; the StateLayout takes the space |
| `row-padding-before-weight`, `row-weight-before-padding`, `row-padding-clip-before-weight`, `row-scroll-before-weight` | fills; the item takes the space |
| `row-weight-padding-later-exact` (a weight followed by 10 units of horizontal padding on each side, then an exact width) | the yellow box paints [60,190) inside its 150-unit share |
| `row-background-weight`, `row-padded-weight`, `column-padded-weight`, `row-double-padding-weight` (a background or padding on the stack) | fills, padding inside |
| `row-exact-width-weight` (a 250 wide Row) | keeps its width; the weighted child takes the rest |
| `row-min-width-before-weight`, `row-weight-before-min-width` (`widthIn(min = 200)`) | fills; the weighted child gets its 150 share, not its minimum |
| `column-both-weights` (width weight 1, height weight 3, then a height weight 1) | the height weights share 3:1; the width weight is ignored |
| `row-cross-axis-weight` (a child with only a height weight) | that child wraps and is not drawn |
| `row-invisible-weight`, `column-invisible-weight` | fills; the space stays empty |
| `row-gone-weight`, `row-zero-weight` (weight 0) | packed |
| `row-conditional-weight-on`, `row-conditional-weight-off` (weighted child inside `ConditionalOperations`) | packed |
| `row-in-wrapped-column-weight` (the Row inside a wrap-content Column) | fills; both Rust players still pack it (tracked separately) |
