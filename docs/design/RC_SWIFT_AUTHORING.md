# Remote Compose SwiftUI authoring

Select the `RcCreationSwiftUI` SwiftPM product to author Remote Compose documents with SwiftUI-style
view declarations. It builds on Linux as well as Apple platforms. It writes through
`RcCreation` and the [generated operations](RC_CODEGEN.md). The resulting `.rc` works with the
existing players.

## A status card

```swift
import RcCreationSwiftUI

struct RemoteStatusCard: RemoteView {
  var body: some RemoteView {
    RemoteVStack(alignment: .leading, spacing: 8) {
      RemoteText("Delivery").font(.headline)
      RemoteHStack(alignment: .center, spacing: 6) {
        RemoteCircle().fill(.green).frame(width: 8, height: 8)
        RemoteText("Ready")
      }
      RemoteButton("Refresh") {
        RemoteAction.host("refresh")
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(.white)
  }
}

let bytes = try RemoteDocument(width: 240, height: 150) {
  RemoteStatusCard()
}.encode()
```

The button closure builds an action description during authoring. The player emits the named
`refresh` event when the button is pressed. The [Swift player API](RC_PLAYER_SWIFT.md) receives
that event in the app.

## Placement and modifier order

```swift
RemoteColor.red
  .frame(width: 30, height: 12)
  .frame(width: 100, height: 40, alignment: .bottomTrailing)
```

The red content keeps its 30 × 12 size. In a 100 × 40 left-to-right frame, its top-left corner is
at (70, 28). The two frames are separate components in the document. A fixed child that would
overflow a smaller parent still follows the player's size constraints.

```swift
// The background also covers the 8-point inset.
RemoteColor.clear.frame(width: 30, height: 12)
  .padding(8)
  .background(.red)

// The 8-point inset sits outside the background.
RemoteColor.clear.frame(width: 30, height: 12)
  .background(.red)
  .padding(8)
```

The authoring product also compounds repeated padding, offsets, and opacity. `RemoteCircle` centers the
circle in its frame and uses half of the shorter side as its radius.

## Color, taps and clipping

```swift
let accent = RemoteColor.adaptive(light: .hex(0x004784), dark: .hex(0xA5D2FF))

RemoteText("Details")
  .foregroundStyle(accent)
  .padding(8)
  .background(.white)
  .clipShape(RemoteRectangle())
  .onTapGesture { RemoteAction.host("openDetails") }
```

Use the standard colors, RGB or hex literals, adaptive light and dark values, or a named color
variable supplied by the host. `.clipped()` and `.clipShape(RemoteRectangle())` use the same
rectangular clip. `onTapGesture` records one or more actions for one tap. Use `RemoteButton` for
controls with button accessibility semantics.

## Shared state

```swift
let wifi = RemoteVariable("wifi", default: false)
let bytes = try RemoteDocument(width: 240, height: 100) {
  RemoteVStack(alignment: .leading, spacing: 8) {
    RemoteToggle("Wi-Fi", isOn: wifi)
    RemoteText("Connected").visible(if: RemoteBool(wifi))
  }
}.encode()
```

The variable declares a named `Bool` and its initial value. The toggle writes that variable in the
player session, and the text reads it through an encoded visibility condition. The authoring `let`
remains a declaration. The player updates its encoded dependencies without reevaluating the Swift
`body`. The host can also write the named value via its player controller.

[SwiftUI State](https://developer.apple.com/documentation/swiftui/state) owns view-local state
managed by SwiftUI. Its `$` projection supplies a [Binding](https://developer.apple.com/documentation/swiftui/binding)
that reads and writes that same storage. A binding can also point to other sources of truth. This authoring product currently has no corresponding
property wrappers, SwiftUI view identity, or arbitrary Swift `get`/`set` binding closures in `.rc`.

## Compatibility with SwiftUI

The [generated compatibility catalog](RC_SWIFTUI_COMPATIBILITY.md) lists the reviewed API
families, how supported calls behave, the tests behind those claims and the public authoring
declarations. The [Apple SDK snapshot](swiftui-apple-api.json) records the watched overloads
from Apple's public SwiftUI and SwiftUICore modules. The
[compatibility cases](swiftui-compatibility-cases.json) hold the behavior notes and test references.

### Maintaining compatibility

Run on macOS with Xcode selected.

```sh
# Rebuild the catalog after changing the authoring API or its compatibility cases.
scripts/swiftui-compatibility.py

# Verify the committed catalog against the current authoring API.
scripts/swiftui-compatibility.py --check

# Refresh the Apple reference when selecting a new Xcode or watching a new API family.
scripts/swiftui-compatibility.py --refresh-apple
git diff -- docs/design/swiftui-apple-api.json
```

The extractor uses public Swift symbol graphs. The Xcode selection determines the reference SDK
for `--refresh-apple`. Review signature changes in the snapshot and update the compatibility case
and tests when the behavior or supported call changes. The normal CI check uses the recorded
Apple snapshot so upgrading the CI worker's Xcode does not silently change the reference.

The native-only authoring tests compile representative public calls, decode their wire operations,
and exercise actions and shared variables. On macOS, the layout suite also compares observed
pixel bounds with Apple SwiftUI's `ImageRenderer` for fixed frame alignment, modifier order and
rectangular clipping. Run those tests when changing a mapped scenario.

```sh
RC_COMPOSE_PLAYER_NATIVE_ONLY=1 swift test --filter RcCreationSwiftUITests
```

## Migration

1. Select `RcCreationSwiftUI` alongside your player product and import it in new authoring files.
2. Keep existing authoring files on `RcCreation` until you can review the layout changes.
3. Migrate a component at a time. Give stacks explicit spacing and translate app callbacks into
   named events. Check the new document on the player targets you ship.

The contract tests import the authoring product directly, decode its generated operations and
exercise host actions and shared document state. The AppKit tests compare painted geometry for
stacked frames, padding, background order, clipping and opacity.
