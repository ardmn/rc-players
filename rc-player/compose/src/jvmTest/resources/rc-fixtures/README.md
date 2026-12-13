# `rc-fixtures`

Real Remote Compose documents, copied verbatim out of a published catalog bundle so a render test
can exercise the bytes a player actually receives rather than a hand-built approximation.

| File | Source |
| --- | --- |
| `IndeterminateCircularProgress-400x400.rc` | `ir/com.example.designcatalogremotem3.ComponentVariantPreviewsKt.IndeterminateCircularProgressRemote_width_200dp_height_200dp_dpi_320.rc` from `bundle/bundle.png` on `design-artifacts/remote-m3` |
| `AppCardRemote-640x480.rc.b64` | copied from `third_party/rc-embedded-player/src/test/resources/rc-fixtures/`, where it backs the embedded player's SVG export test |
| `ImageBackgroundRemoteButton-454x200.rc` | `ComponentVariantPreviewsKt.ImageBackgroundRemoteButton_width_227dp_height_100dp_dpi_320.rc` from the remote-m3 catalog |
| `TitleCardBackgroundImage-454x400.rc` | `CatalogPreviewsKt.TitleCardRemote_width_227dp_height_200dp_dpi_320_VARIANT_background_image.rc` from the remote-m3 catalog, snapshot lane |
| `SwitchRowSplit-454x200.rc`, `CheckboxRowSplit-454x200.rc`, `RadioRowSplit-454x200.rc` | `SelectionPreviewsKt.{Switch,Checkbox,Radio}RowRemote_width_227dp_height_100dp_dpi_320_VARIANT_split.rc` from the remote-m3 catalog |
| `TextRemoteButton-454x200.rc` | `CatalogPreviewsKt.TextRemoteButton_width_227dp_height_100dp_dpi_320.rc` from the remote-m3 catalog |
| `PressureGaugeCanvasContent-500x500.rc` | `docs/advanced-samples/pressure-gauge/doc.rc` from `yschimke/RemoteCompose-Examples` |
| `MaterialToggleButton-400x450.rc` | `docs/render/material-toggle-button/doc.rc` from `yschimke/RemoteCompose-Examples` (sha256 `f4e7560d…bf3d0`); one of its boxes writes 0 for both positions, which `RcUnsetBoxPositionRenderTest` holds renderable |

The indeterminate indicator is here because it is the shape that broke: it animates by reading the
player-supplied clock (`RcSystemVariables.CONTINUOUS_SEC`) rather than by carrying an animation, so
a player that does not load the system variables draws no arc at all — and, because the whole
indicator's geometry hangs off that one reference, no track either (#4264). Regenerate it from the
delivery branch if the catalog's indicator changes shape; nothing here is edited by hand.

`AppCardRemote-640x480.rc.b64` is here for two measurements, not for a render: its header declares
`DENSITY_BEHAVIOR_DP` at a generation density of 2.0, and the four corners of its
`RoundedClipRectModifierOperation` are literal `52f` — a 26dp card corner with the density already
folded in at capture. That is the fact `RcRoundedClipDensityTest` pins, and the reason the player
must not scale a clip radius by density a second time (#4712, and #4710 for the embedded player).

The same document's four padding edges are literal `24f` — a 12dp card inset with the density folded
in the same way, by the same `RemoteDp.toPx()` at capture. `RcCapturedPixelsDensityTest` pins that
one, for the same reason and against the same doubling (#4749, and #4727 for the embedded player).

Both copies are the same bytes; the embedded player's is the original.

`TitleCardBackgroundImage-454x400.rc` is the card whose container painter is an image. Its paint
bundle is the image-background button's plus `FILTER_BITMAP` (17) between `BLEND_MODE` and the
`TEXTURE`, which is the one entry that separates the two documents and the reason `RcFilterBitmapRenderTest`
exists. Both documents' bitmap is the catalog's solid `#ececec` 8x8 placeholder, so neither can be
checked by looking for variation in the fill — the card is checked against the source colour under
its own 50% black scrim instead.

The three split selection rows are checked, and every colour in them interpolates on a spring-animated
selection progress (`remoteSpring` over a constant `checked = 1`). They are what
`RcSpringSelectionRenderTest` draws: a player that starts a spring anywhere but its first target, or
lets it diverge, draws them unchecked or greyed. `TextRemoteButton-454x200.rc` declares a press spring
and nothing else that moves, which is what the same test's idle check needs.

`PressureGaugeCanvasContent-500x500.rc` binds its `ComponentValue` width and height to the
`CanvasContent` inside its canvas layout rather than to the `LayoutContent` around it, and derives
every coordinate of the gauge from them. A player that draws the canvas content without publishing
its geometry draws the ring and needle at zero radius and every label at the origin, which is what
`RcCanvasContentGeometryRenderTest` catches.

## Swift Spacer minimum

`SwiftSpacer-100x20.rc` is encoded by `RemoteDocument(width: 100, height: 20)`
with this content. `SwiftSpacer-20x100.rc` transposes the axes with
`RemoteVStack`, a green frame of width 10, and an outer frame of 20 × 100.

```swift
RemoteHStack(spacing: 0) {
  RemoteSpacer(minLength: 60)
  RemoteColor.fixed(.hex(0x00FF00)).frame(height: 10).flexWeight(1)
  RemoteColor.fixed(.hex(0xFF0000)).frame(width: 10, height: 10)
}.frame(width: 100, height: 20)
```

The 60-point spacer leaves 30 points for the green weighted sibling and
10 for the red fixed sibling. The rendered color spans on each axis match the
corresponding SwiftUI stack.

The corresponding `SwiftSpacer-100x20@2x.rc` and `SwiftSpacer-20x100@2x.rc` use
`displayScale: 2`. Both versions declare pixel density behavior so each minimum
is applied once at its baked pixel size.
