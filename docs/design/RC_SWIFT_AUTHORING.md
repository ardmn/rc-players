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

| Feature | Behavior in this product |
| --- | --- |
| [Fixed frame and alignment](https://developer.apple.com/documentation/swiftui/view/frame(width:height:alignment:)) | Independent outer frame and child placement. Overflow follows the player's constraints. |
| [Stack spacing](https://developer.apple.com/documentation/swiftui/hstack/init(alignment:spacing:content:)) | Supply an explicit spacing in points. SwiftUI chooses automatic spacing per adjacent pair. The encoder reserves positive gaps before sharing space among flexible children. Negative gaps with flexible children are refused, and runtime visibility can leave a reserved gap in place. |
| [Padding](https://developer.apple.com/documentation/swiftui/view/padding(_:_:)) | Insets compose in modifier order. Automatic padding is 16 document points. Directional insets still follow each player's padding rules. |
| [Shape drawing](https://developer.apple.com/documentation/swiftui/circle) | Rectangle, ellipse and centered circle support fill and stroke. |
| [Opacity](https://developer.apple.com/documentation/swiftui/view/opacity(_:)) | A fixed opacity compounds across modifiers. AppKit composites descendants as one group, so overlapping children match SwiftUI with a compositing group. |
| [Clipping](https://developer.apple.com/documentation/swiftui/view/clipshape(_:style:)) | Rectangular clipping with the default call. The overload for the authoring shape accepts `RemoteRectangle` only and has no `style:` parameter. AppKit also limits hit testing of overflowing descendants to the clip. |
| [Tap](https://developer.apple.com/documentation/swiftui/view/ontapgesture(count:perform:)) | The default single-tap call accepts a portable action builder. There is no `count:` argument or Swift callback in the document. |
| [Toggle](https://developer.apple.com/documentation/swiftui/toggle) | The `isOn:` label takes a `RemoteVariable<Bool>`. SwiftUI uses `Binding<Bool>`. |
| [Button](https://developer.apple.com/documentation/swiftui/button) | A builder records portable actions. Use a named action when the app supplies the behavior. |
| [ScrollView](https://developer.apple.com/documentation/swiftui/scrollview) | A single scroll axis. The document's explicit paging is available through `RemoteScrollView`. |
| [Spacer](https://developer.apple.com/documentation/swiftui/spacer/init(minlength:)) | The existing flexible spacer and fixed gap are available. A flexible minimum needs compatible space distribution in the players. |
| [ForEach](https://developer.apple.com/documentation/swiftui/foreach) | Content expands when the document is authored. Persistent SwiftUI identity across document replacements needs an identity model in the player. |
| [Animation](https://developer.apple.com/documentation/swiftui/view/animation(_:value:)) | There is no general `.animation(_:value:)`, `withAnimation`, or transition API. The generated wire timing operations are not a SwiftUI animation transaction model. |
| [Group](https://developer.apple.com/documentation/swiftui/group), [overlay](https://developer.apple.com/documentation/swiftui/view/overlay(_:alignment:)) | These need modifier distribution and a base-sized overlay, respectively. |

## Migration

1. Select `RcCreationSwiftUI` alongside your player product and import it in new authoring files.
2. Keep existing authoring files on `RcCreation` until you can review the layout changes.
3. Migrate a component at a time. Give stacks explicit spacing and translate app callbacks into
   named events. Check the new document on the player targets you ship.

The contract tests import the authoring product directly, decode its generated operations and
exercise host actions and shared document state. The AppKit tests compare painted geometry for the stacked frame, padding,
background order, clipping and opacity cases.
