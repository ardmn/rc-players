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

`compare/<case>.png` shows, left to right: AndroidX View, Rune and GPUI at the earlier PR head
(`9b100006`), Rune and GPUI on `main`, and Rune and GPUI with this change.

| Case | AndroidX View |
| --- | --- |
| `row-weight`, `column-weight`, `collapsible-row-weight` | fills |
| `row-state-layout-weight` (a weighted StateLayout) | fills; the StateLayout takes the space |
| `row-padding-before-weight`, `row-weight-before-padding`, `row-padding-clip-before-weight`, `row-scroll-before-weight` | fills; the item takes the space |
| `row-background-weight`, `row-padded-weight`, `column-padded-weight`, `row-double-padding-weight` (a background or padding on the stack) | fills, padding inside |
| `row-exact-width-weight` (a 250 wide Row) | keeps its width; the weighted child takes the rest |
| `row-min-width-before-weight`, `row-weight-before-min-width` (`widthIn(min = 200)`) | fills; the weighted child gets its 150 share, not its minimum |
| `column-both-weights` (width weight 1, height weight 3, then a height weight 1) | the height weights share 3:1; the width weight is ignored |
| `row-cross-axis-weight` (a child with only a height weight) | that child wraps and is not drawn |
| `row-invisible-weight`, `column-invisible-weight` | fills; the space stays empty |
| `row-gone-weight`, `row-zero-weight` (weight 0) | packed |
| `row-conditional-weight-on`, `row-conditional-weight-off` (weighted child inside `ConditionalOperations`) | packed |
| `row-in-wrapped-column-weight` (the Row inside a wrap-content Column) | fills; both Rust players still pack it (tracked separately) |
