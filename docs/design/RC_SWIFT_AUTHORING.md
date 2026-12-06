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

### Transparent groups

Use a group when a builder needs to collect several views and their parent should keep laying them
out as separate children. The frame in this example applies to both letters, and the stack
still inserts one gap between them.

```swift
RemoteHStack(spacing: 4) {
  RemoteGroup {
    RemoteText("A")
    RemoteText("B")
  }
  .frame(width: 24, height: 24)
}
```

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

## Application theme

Set the inherited control palette with `appleTheme(_:)` and the inherited accent with
`tint(_:)`. A subtree can override its palette. The player resolves adaptive light and dark
colors as it renders. For palette changes while the document is open, bind color roles
to named variables and update them through the player controller.

```swift
let track = RemoteVariable("app.toggle.track", default: RemoteColorValue.hex(0x24806A))
let wifi = RemoteVariable("wifi", default: false)

RemoteToggle("Wi-Fi", isOn: wifi)
  .appleTheme(RemoteAppleTheme(toggleOn: .variable(track)))
```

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

### Conditional content during playback

Use a Swift condition in a builder for content chosen during authoring. Use
`RemoteIf` or `RemoteSwitch` for branches selected by a document value during playback.
The writer emits `StateLayout` and includes each branch in the document. The player
reads the current selection when it resolves the tree.

A single-branch `RemoteIf` still occupies a stack entry when false. With explicit
stack spacing, the gaps around that entry may remain even when it draws nothing.

```swift
let expanded = RemoteVariable("expanded", default: false)

RemoteIf(RemoteBool(expanded)) {
  RemoteText("Details")
} else: {
  RemoteText("Summary")
}
```

## Compatibility with SwiftUI

The [generated compatibility catalog](RC_SWIFTUI_COMPATIBILITY.md) lists the reviewed API
families, their tested behavior and the public authoring declarations. The
[full Apple API table](RC_SWIFTUI_APPLE_API.csv) includes the public declarations emitted by the
SwiftUI and SwiftUICore SDK symbol graphs for macOS, iOS, Mac Catalyst, tvOS, watchOS and visionOS.
Use the CSV to find any declaration, where the SDK emits it, and the review status of its family.
The macOS overview counts the concrete top-level View types and the instance method families.

The [Apple SDK snapshot](swiftui-apple-api.json) records the watched overloads, distinct argument
label forms and the index from Apple's public SwiftUI and SwiftUICore modules. The
[compatibility cases](swiftui-compatibility-cases.json) hold the behavior notes and test references.
Matching-label percentages count declaration forms. The scenario fractions count only the named
behaviors in their row. Both measurements have independent denominators.

### Compare rendered documents

On a Mac with Xcode, an iOS simulator runtime and the repository's Gradle toolchain:

```sh
scripts/check-swiftui-render-parity.sh --references
```

The Swift tests build each reference with Apple SwiftUI's `ImageRenderer` and generate the
equivalent document through the public authoring API. The command passes those exact document
bytes to native AppKit and UIKit, and to CMP Android, Desktop JVM, iOS Simulator, macOS and
Chromium Wasm. The reference option also runs the AndroidX View and Embedded lanes and the
vendored TypeScript browser player.

Add `--rust` and set `RC_GPUI_RENDER` and `RC_RUNE_RENDER` to the existing
`rc-gpui-render` and `rc-player-rune` executables to include both Rust renderers.

The current corpus covers Canvas transforms, shared and nested clips, filled curves, rectangular
strokes, live size with fixed RGB and adaptive color, and aspect-fit images with an explicit width and height proposal.
The comparison checks the geometry of the red and
blue marks and their opaque colors. It reports antialiasing alpha differences separately.
Unknown ops, incomplete captures and visual mismatches fail the command. The output directory
contains the generated inputs, Apple and Remote PNGs, and `swiftui-parity-results.json`. Adaptive
system colors still differ from macOS SwiftUI and some AndroidX players reject `ColorTheme`.

### Canvas paths

```swift
RemoteCanvas { context, _ in
  let path = RemotePath { path in
    path.move(to: CGPoint(x: 8, y: 28))
    path.addQuadCurve(to: CGPoint(x: 32, y: 28), control: CGPoint(x: 20, y: 4))
    path.closeSubpath()
  }
  context.fill(path, with: .color(.blue))
  context.stroke(path, with: .color(.white), lineWidth: 2)
}
.frame(width: 40, height: 36)
```

Begin a subpath with `move(to:)` or a shape initializer. Point-based paths record the same
wire operations as the scalar RcCreation APIs. Copies of `RemoteGraphicsContext` share
the drawing output and own their own transforms and clips. The facade's context can be passed
by value to helpers that only draw. The low-level RcCreation canvas keeps its own context type.

### Target API

The [target API scope](RC_SWIFTUI_TARGET_API.md) selects portable SwiftUI families and defines
the supported contracts to complete. It groups existing authoring, new compositions, and
player integration. The target covers SwiftUI-style components and drawing APIs through the
existing writer and generated wire operations.

### Where compatibility work belongs

Start with the existing Remote Compose operations and trace how each player handles them.
An authoring gap may need only a facade API and a verified translation to the document.
For example, `RemoteList` builds pre-authored rows using scrolling and stacks. SwiftUI-style
collection updates, lazy rows, identity, selection and editing are deferred.
For text input, the existing `TextInputLayout` wire operation establishes a starting point
for adding authoring and editing support in the native Swift player.

### Changes to the generator

The Swift target in [rc-codegen](RC_CODEGEN.md) is part of the implementation. Improve it when
schema-derived Swift types, named fields or encoders are awkward for the writer. Use the
`RemoteCodegenTarget` extension point for a reusable generated adapter when that is the
appropriate output. Regenerate committed sources and run `:rc-codegen:check` and byte-level
round-trip tests for codec changes.

SwiftUI behavior stays in the authoring and player implementations, with Apple reference tests.
For example, automatic stack spacing depends on the adjacent views, so a different constant in
a generated row initializer cannot implement the SwiftUI contract.

### Maintaining compatibility

Run on macOS with Xcode selected.

```sh
# Rebuild the catalog after changing the authoring API or its compatibility cases.
scripts/swiftui-compatibility.py

# Verify the committed catalog against the current authoring API.
scripts/swiftui-compatibility.py --check

# Reproduce the Apple catalog with the recorded Xcode build and installed SDKs.
scripts/swiftui-compatibility.py --check-apple

# Refresh after selecting a new Xcode or changing the watched API families.
scripts/swiftui-compatibility.py --refresh-apple
git diff -- docs/design/swiftui-apple-api.json docs/design/RC_SWIFTUI_APPLE_API.csv

# Generate the same update in a scratch directory and report the SDK changes.
scripts/swiftui-compatibility.py --refresh-apple --output-dir /tmp/rc-swiftui-sdk-refresh
```

The extractor uses public Swift symbol graphs. The Xcode selection determines the reference SDK
for `--refresh-apple`. Review signature changes in the snapshot and update the compatibility case
and tests when the behavior or supported call changes. CI checks the recorded snapshot and
regenerates the Apple inputs in memory whenever the recorded Xcode build is installed on the
runner. A separate `xcode-27` job does this on the existing nightly schedule or a manual CI
dispatch. If the runner has a newer Xcode with all required SDKs, the job uploads a
`swiftui-sdk-refresh` artifact with the four refreshed files. Its `swiftui-sdk-changes.json`
lists additions, removals, changes in platform membership, and watched families that disappeared.
The job keeps the checked-in snapshot pinned until the candidate is reviewed. Advance the runner
label when adopting a new major Xcode version.
To reproduce locally with a specific Xcode, set `DEVELOPER_DIR` to that application's
`Contents/Developer` directory before invoking the script.

CI verifies three parts of the contract.

- **API.** Compiler declarations and label matches come from the symbol graphs. SwiftPM tests
  compile representative authoring calls with only the facade imported.
- **Behavior.** The authoring tests decode the wire and assert actions and shared state. On macOS,
  the layout suite compares observed pixel bounds with SwiftUI's `ImageRenderer` for fixed frame
  alignment, modifier order, clipping and explicit horizontal and vertical stack spacing.
- **Coverage.** The generator checks that mapped declarations and named tests exist. The report
  counts reviewed families, families with an API mapping, cases with tests and cases with a direct
  Apple comparison. A runtime comparison covers its named scenario on the tested player.

Once both frames have rendered, the layout tests attach them if the red bounds or the SwiftUI
reference dimensions differ. The evidence uses the same OS and scale as the failed comparison.
CI uploads the attachments from a failed macOS Swift test run. The test organization follows
the separation of behavior, snapshots and input evidence in the
[OpenSwiftUI test guide](https://github.com/OpenSwiftUIProject/OpenSwiftUI/blob/381e239902729de1a7fdd2e5887fbcd642271335/Example/Tests/README.md).

SwiftPM attachment export requires Swift 6.2 or later.

```sh
attachments="$(mktemp -d)"
RC_COMPOSE_PLAYER_NATIVE_ONLY=1 swift test \
  --filter RcCreationSwiftUITests --attachments-path "$attachments"
```

## Migration

1. Select `RcCreationSwiftUI` alongside your player product and import it in new authoring files.
2. Keep existing authoring files on `RcCreation` until you can review the layout changes.
3. Migrate a component at a time. Give stacks explicit spacing and translate app callbacks into
   named events. Check the new document on the player targets you ship.

The contract tests import the authoring product directly, decode its generated operations and
exercise host actions and shared document state. The AppKit tests compare painted geometry for
stacked frames, padding, background order, clipping and opacity.
