# Apple component libraries (`RcCreationFoundation`, `RcCreationAppleUI`)

Two libraries on [`RcCreation`](RC_SWIFT_CREATION.md) that do for Apple's design language what
AndroidX's `remote-foundation` and `remote-material3` do for Android's:

| Library | Contents | AndroidX counterpart |
| --- | --- | --- |
| `RcCreationFoundation` | Apple's system colours (`.systemBlue`, `.secondarySystemGroupedBackground`, …) as light/dark pairs; `RemoteSymbol`, a small set of SF-Symbol-shaped icons drawn as paths; `RemoteIcon`, `RemoteLabel`, `RemoteDivider`; `RemoteButton(_:symbol:action:)` | `remote-foundation` |
| `RcCreationAppleUI` | `RemoteAppleTheme` (`.iOS18`, `.iOS27`, `.vibrant`); the HIG button styles; `RemoteToggle`, `RemoteStepper`, `RemoteSegmentedPicker`, `RemoteProgressView`, `RemoteGauge`, `RemoteBadge`; `RemoteList` / `RemoteSection` / `RemoteNavigationRow` in the inset-grouped style, scrolling; `RemoteWidget` with WidgetKit's families; `RemoteText.time(_:)` clocks | `remote-material3` |

Everything is written in `RcCreation`'s own operations. A document needs nothing on the player
beyond what any Remote Compose player reads, so the same document plays on the CMP, AndroidX and
native Swift players.

## Example

```swift
import RcCreation
import RcCreationAppleUI
import RcCreationFoundation

let wifi = RemoteVariable("wifi", default: true)
let guests = RemoteVariable("guests", default: 2.0)

RemoteList {
  RemoteSection("Connectivity", footer: "Airplane Mode turns off every radio.") {
    RemoteToggle("Wi-Fi", isOn: wifi)
    RemoteNavigationRow(
      "Bluetooth", symbol: .boltFill, iconBackground: .systemBlue, value: "On",
      action: .host("bluetooth"))
  }
  RemoteSection("Booking") {
    RemoteStepper("Guests: \(guests)", value: guests, in: 1...8)
  }
  RemoteSection("Buttons") {
    RemoteHStack(spacing: 10) {
      RemoteButton("Prominent", symbol: .playFill, action: .host("play"))
        .buttonStyle(.borderedProminent)
      RemoteButton("Delete", role: .destructive, action: .host("delete"))
        .buttonStyle(.bordered)
    }
  }
}
```

Toggles, steppers and segmented pickers change their variables in the document, with no round
trip to the host. Buttons and rows run actions, which can tell the host.

Rendered by the CMP player from [`renders/swift-creation/apple/`](../../renders/swift-creation/apple/)
(the source is `Demo.swift.txt` there):

![Controls](../../renders/swift-creation/apple/controls-cmp-jvm.png)

| `systemSmall` | `systemMedium` | `accessoryCircular` | `accessoryRectangular` |
| --- | --- | --- | --- |
| ![](../../renders/swift-creation/apple/widget-small-cmp-jvm.png) | ![](../../renders/swift-creation/apple/widget-medium-cmp-jvm.png) | ![](../../renders/swift-creation/apple/widget-circular-cmp-jvm.png) | ![](../../renders/swift-creation/apple/widget-rectangular-cmp-jvm.png) |

## Decisions

- **One `RemoteButton`, styled from the environment, as SwiftUI does it.** `RcCreation` owns the
  button itself:
  - `RemoteButton`, `RemoteButtonRole` and `RemoteControlSize`;
  - the `RemoteButtonStyle` protocol;
  - `.disabled(_:)` and `.controlSize(_:)`, which are environment values, and `.buttonStyle(_:)`.

  `RcCreationAppleUI` adds `.borderless`, `.bordered` and `.borderedProminent`. They read the
  theme, the tint and the control size, so `.buttonStyle(.bordered)` on a section styles every
  button in it. A custom style is a `makeBody(configuration:)`, as in SwiftUI. The core default
  is `.plain`, so a button outside any style looks like its label. Apple UI
  documents pick their style.
- **A style cannot disable the button it draws.** A button's tap is written outside its styles, so
  `RemoteStyledView(configuration).disabled()` throws `buttonDisabledInStyle` instead of drawing a
  button that looks disabled and still runs its actions. Disable the button around it.
- **Theme from the environment.** A `RemoteAppleTheme` holds the colours of one version of iOS, each
  an adaptive light/dark pair, and the lengths of its switch and list lines: `.iOS18`, the one a
  view takes without a theme, and `.iOS27`. `.vibrant` is white on a dark background, for accessory
  widgets. Its `base`, a `RemoteBaseTheme` of `RcCreation`, holds what plain text, dividers and the accent take too, and the lengths of rows,
  spacers, paddings, icons and labels that name none. Change one value with
  `.environment(\.appleTheme.toggleOff, _)`, all with `.appleTheme(_:)`. Where
  a view takes a `tint` or `foregroundStyle`, the author's is stronger than any theme. The titles of
  controls, a switch's track and a destructive button do not take them yet.
- **Widgets are documents at their family's size.** `RemoteWidget(family:)` is a
  `RemoteDocument` at WidgetKit's point size for that family. It carries the family's corner
  radius and background, and an optional URL it opens when tapped. Accessory families use
  `.vibrant`.
- **Symbols are paths.** `RemoteSymbol` holds about twenty icons drawn as vector paths, shaped
  like their SF Symbols. A document can't name SF Symbols, because a player off Apple platforms
  has no way to draw them.

## Not yet

- Symbols beyond the built-in set, and text fields.
