# Single-pass value resolution in the native Swift player

Before/after evidence for the native Swift player's single-pass value resolution, on the final tree
of the upstream branch `ardmn/swift-single-pass-resolution-upstream`. Base is upstream `main` at
`0594fc46`, head is `78ec097c`.

## Method

Every `.rc` document in the repository (784 at this tree; the same list at base and head) went
through two passes, each at base and at head:

1. **Native-core snapshots.** `NativeSwiftDocumentSession.snapshot` at 0, 0.5, 1 and 2 s, printed
   to text and compared. 352 dumps differ, but 328 of those differ only in the print order of two
   `Set`s (`boundComponents`, `conformancePathIDs`). The other 24 have a real change.
2. **Pixels.** `rc-swift-render` (the AppKit renderer, `Sources/RcSwiftRender`), built in release
   at base and at head, drew every document at t = 0, 0.5 and 2 s at its corpus manifest size and
   density (640 × 480 px at density 2 for documents without one). The PNGs were compared byte for
   byte.

Each of the 24 documents with a snapshot change also has an AndroidX reference image
(`RcEmbeddedRenderHarness` in `third_party/rc-embedded-player`) and a pixelmatch score against it
(`scripts/design-artifacts/rc-lane-ab-score.mjs`, the scorer `scripts/rc-lane-ab/render-ab.sh`
uses). `widget-circular` is drawn at 152 × 152 px, density 2, the size of its committed image.

## Result

- **Pixels: no document changes.** Every document that renders gives byte-identical PNGs at base
  and head at all three times: 779 at t = 0 and 0.5 s, 777 at t = 2 s.
- The documents that do not render fail the same way at base and head: three use operations the
  native core does not support yet (`MaterialToggleButton`, `PressureGaugeCanvasContent`,
  `rc3d-depth-scene`), `AspectRatioPicture-frame1/2` stop with the same AppKit exception
  (`-[NSView _setIgnoreFocusEngine:]`), and at t = 2 s `RadioRowSplit` and `SwitchRowSplit` report
  the same `coordinateTooLarge`.
- **No document moved farther from the reference.** None moved closer either: base and head score
  the same for all 24.
- The 24 snapshot changes are one kind: a draw value built from a measured component (23 catalog
  buttons' paths, the `widget-circular` gauge arc). The native core's snapshot has no text
  measurer, so it shows the estimate, and the estimate now follows the measurement probe. The
  AppKit renderer measures before it draws, so its frame does not change.
- `float-integer-state/ordinary.rc` and the five level indicators, which differed in the earlier
  run against `1bebc248`, are identical here: upstream `main` (with #992) already draws them as
  head does.

The remaining mismatch against the reference is in base and head alike and is not part of this
change: the buttons (up to 46% for `button-customshape`) differ in AppKit layout, text and fonts
(the reference lane ran without the compose-ai Google Fonts cache), and the AppKit renderer draws
the `widget-circular` gauge as a filled shape rather than a ring (44.54%).

## Images

Each image shows, left to right: base (`rc-swift-render` at `0594fc46`), head (the same tool at
`78ec097c`), and the AndroidX embedded reference. Transparent areas are shown as a checkerboard,
and the percentage is pixelmatch mismatch against the reference.

| document | base vs reference | head vs reference | head pixels | closer to reference? |
| --- | --- | --- | --- | --- |
| [`button-compact__ideal__child-disabled__compact`](button-compact__ideal__child-disabled__compact.png) | 3.41% | 3.41% | identical to base | unchanged |
| [`button-compact__ideal__child-text-only-disabled__compact`](button-compact__ideal__child-text-only-disabled__compact.png) | 2.76% | 2.76% | identical to base | unchanged |
| [`button-compact__ideal__child-text-only__compact`](button-compact__ideal__child-text-only__compact.png) | 1.71% | 1.71% | identical to base | unchanged |
| [`button-compact__ideal__child__compact`](button-compact__ideal__child__compact.png) | 2.29% | 2.29% | identical to base | unchanged |
| [`button-compact__ideal__default__compact`](button-compact__ideal__default__compact.png) | 13.84% | 13.84% | identical to base | unchanged |
| [`button-compact__ideal__disabled__compact`](button-compact__ideal__disabled__compact.png) | 3.41% | 3.41% | identical to base | unchanged |
| [`button-compact__ideal__filled-variant-disabled__compact`](button-compact__ideal__filled-variant-disabled__compact.png) | 3.41% | 3.41% | identical to base | unchanged |
| [`button-compact__ideal__filled-variant-text-only-disabled__compact`](button-compact__ideal__filled-variant-text-only-disabled__compact.png) | 2.76% | 2.76% | identical to base | unchanged |
| [`button-compact__ideal__filled-variant-text-only__compact`](button-compact__ideal__filled-variant-text-only__compact.png) | 11.75% | 11.75% | identical to base | unchanged |
| [`button-compact__ideal__filled-variant__compact`](button-compact__ideal__filled-variant__compact.png) | 13.76% | 13.76% | identical to base | unchanged |
| [`button-compact__ideal__outlined-disabled__compact`](button-compact__ideal__outlined-disabled__compact.png) | 4.74% | 4.74% | identical to base | unchanged |
| [`button-compact__ideal__outlined-text-only-disabled__compact`](button-compact__ideal__outlined-text-only-disabled__compact.png) | 3.78% | 3.78% | identical to base | unchanged |
| [`button-compact__ideal__outlined-text-only__compact`](button-compact__ideal__outlined-text-only__compact.png) | 3.83% | 3.83% | identical to base | unchanged |
| [`button-compact__ideal__outlined__compact`](button-compact__ideal__outlined__compact.png) | 4.89% | 4.89% | identical to base | unchanged |
| [`button-compact__ideal__text-only-disabled__compact`](button-compact__ideal__text-only-disabled__compact.png) | 2.76% | 2.76% | identical to base | unchanged |
| [`button-compact__ideal__text-only__compact`](button-compact__ideal__text-only__compact.png) | 11.81% | 11.81% | identical to base | unchanged |
| [`button-compact__ideal__tonal-disabled__compact`](button-compact__ideal__tonal-disabled__compact.png) | 3.41% | 3.41% | identical to base | unchanged |
| [`button-compact__ideal__tonal-text-only-disabled__compact`](button-compact__ideal__tonal-text-only-disabled__compact.png) | 2.76% | 2.76% | identical to base | unchanged |
| [`button-compact__ideal__tonal-text-only__compact`](button-compact__ideal__tonal-text-only__compact.png) | 10.48% | 10.48% | identical to base | unchanged |
| [`button-compact__ideal__tonal__compact`](button-compact__ideal__tonal__compact.png) | 12.30% | 12.30% | identical to base | unchanged |
| [`button-customshape__ideal__default__compact`](button-customshape__ideal__default__compact.png) | 46.24% | 46.24% | identical to base | unchanged |
| [`button-namedlabel__ideal__default__compact`](button-namedlabel__ideal__default__compact.png) | 37.99% | 37.99% | identical to base | unchanged |
| [`buttongroup__ideal__default__compact`](buttongroup__ideal__default__compact.png) | 6.45% | 6.45% | identical to base | unchanged |
| [`swift-creation__apple__widget-circular`](swift-creation__apple__widget-circular.png) | 44.54% | 44.54% | identical to base | unchanged |
