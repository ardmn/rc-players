# Swift creation API (`RcCreation`)

`RcCreation` writes Remote Compose documents from Swift. It is the authoring side of the Apple
story: the native Swift player and the XCFramework read `.rc`; this writes it, so a Swift server, a
command-line tool or an app can produce documents without Kotlin.

The API is SwiftUI's: `RemoteView` structs with a `body`, modifiers as methods on any view, stacks
with alignment and spacing, points, string interpolation, accessibility modifiers, adaptive colours
and text styles. Every operation it writes is a `WireOperation` from the generated
[`RcWireOperations`](RC_CODEGEN.md) bindings, so no wire value is written by hand.

## Example

```swift
import RcCreation

struct Chip: RemoteView {
  let label: String
  let selected: Bool
  var body: some RemoteView {
    RemoteText(label)
      .font(.footnote)
      .fontWeight(.medium)
      .foregroundStyle(selected ? .white : .hex(0x1A237E))
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background(selected ? .hex(0x3D5AFE) : .hex(0xE8EAF6), in: .roundedRectangle(cornerRadius: 16))
  }
}

let progress = RemoteVariable("progress", default: 0.62)
let subtitle = RemoteVariable("subtitle", default: "Composed in Swift, played anywhere")

let document = RemoteDocument(width: 360, height: 168, displayScale: 2) {
  RemoteVStack(alignment: .leading, spacing: 12) {
    RemoteHStack(alignment: .center, spacing: 12) {
      RemoteCanvas { context, size in
        context.fill(.circle(center: size.center, radius: 20), with: .hex(0x3D5AFE))
        context.stroke(.circle(center: size.center, radius: 12), with: .white, lineWidth: 3)
      }
      .frame(width: 40, height: 40)

      RemoteVStack(alignment: .leading) {
        RemoteText("Swift creation API").font(.system(size: 18, weight: .bold))
        RemoteText("\(subtitle)").font(.system(size: 13)).foregroundStyle(.secondary)
      }
      .flexWeight(1)
    }
    .frame(maxWidth: .infinity)

    RemoteHStack(spacing: 8) {
      RemoteForEach(["VStack", "HStack", "ZStack", "Canvas"].enumerated()) { index, label in
        Chip(label: label, selected: index == 0)
      }
    }

    RemoteText("Upload \(progress * 100, decimals: 0)%").font(.system(size: 13))

    RemoteZStack(alignment: .leading) {
      RemoteColor.adaptive(light: .hex(0xDADCE0), dark: .hex(0x3A3A3C))
      RemoteColor.hex(0x3D5AFE).frame(width: progress * 328)
    }
    .frame(maxWidth: .infinity, height: 8)
    .clipShape(.roundedRectangle(cornerRadius: 4))
    .accessibilityLabel("Upload progress")
    .accessibilityValue("\(progress * 100, decimals: 0) percent")
  }
  .padding(16)
  .frame(maxWidth: .infinity, maxHeight: .infinity)
  .background(.adaptive(light: .hex(0xF5F5F7), dark: .hex(0x1C1C1E)))
}
let bytes = try document.encode()
```

Rendered by the CMP player (`remote-compose-player --render-png`), from
[`renders/swift-creation/card.rc`](../../renders/swift-creation/card.rc):

![Swift-authored card rendered by the CMP player](../../renders/swift-creation/card-cmp-jvm.png)

The host then writes `progress` and `subtitle` by name, and the player updates the bar, the
percentage and the subtitle without a new document. The canvas draws relative to its own size,
which the player supplies as it lays the canvas out.

A Swift host that authored the document writes those variables through the same
`RemoteVariable`s, with the opt-in `RcCreationHost` library, so the name, the type and an enum's
case are checked by the compiler instead of spelled as strings:

```swift
import RcCreationHost

controller.set(progress, to: 0.8)      // RemoteComposePlayerController, the native view or session
controller.set(tab, to: .month)        // a RemoteStateValue enum: written as its position
```

Each value is written as its document declares it: a `Double` as a float, an `Int`, a `Bool` (1 or
0), a visibility or an enum case as an integer, a `String` as text, a `RemoteColorValue` as ARGB. A
host in another language, or one that did not author the document, writes the same variables by
name.

## What it covers

| Area | API | Operations written |
| --- | --- | --- |
| Document | `RemoteDocument(width:height:displayScale:accessibilityLabel:)`, `encode() throws(RemoteEncodingError)` | modern `Header` with `DOC_WIDTH`, `DOC_HEIGHT`, `DOC_DENSITY_AT_GENERATION`, `DOC_CONTENT_DESCRIPTION`; `DOC_DENSITY_BEHAVIOR` pixels when it writes a minimum size |
| Stacks | `RemoteVStack`, `RemoteHStack` (alignment, spacing, distribution), `RemoteZStack` (alignment), `RemoteSpacer` (`minLength:`, `length:`), `RemoteForEach` | `ColumnLayout`, `RowLayout`, `BoxLayout`, `LayoutContent`, `ContainerEnd`; a spacer's minimum as `WidthIn`/`HeightIn` |
| Scrolling | `RemoteScrollView(.vertical / .horizontal, position:, initialOffset:, pageCount:)`; `RemoteScrollPosition` with `offset`, `maximumOffset` and `contentLength` to read | a `ColumnLayout` or `RowLayout` with `ClipRectModifierOperation`, `ScrollModifierOperation` and its position as a `TouchExpression`; paging as its even-notch stop |
| State layouts | `RemoteSwitch` over a `RemoteBool`, a `Bool` variable, a `RemoteStateValue` enum variable or a `RemoteInt` range, written as a Swift `switch` or `if`; `RemoteIf(condition) { } else: { }` | `StateLayout` with one box per state |
| Text | `RemoteText`; `font(_:)` taking a `RemoteFont` (`.body`, `.headline`, …, `.system(size:weight:)`), `fontWeight`, `bold`, `italic`, `foregroundStyle`, `multilineTextAlignment`, `lineLimit`, `truncationMode`, all environment values that reach every text inside | `TextLayout` |
| Environment | `RemoteEnvironmentKey`, `RemoteEnvironmentValues`, `environment(_:_:)`, `RemoteEnvironmentReader`, `tint` | nothing: read while writing |
| Images and paths | `RemoteImage` (a view), `RemotePath` (SVG path data) that a canvas fills or strokes | `BitmapData`, `PathData`, draw ops |
| Drawing | `RemoteCanvas { context, size in … }` with `fill` and `stroke` of rects, rounded rects, ellipses, circles and lines | `CanvasLayout`, `CanvasContent`, `ComponentValue`, `PaintData`, draw ops |
| Colour | `RemoteColorValue` (literal), `RemoteColor.fixed`, `.adaptive(light:dark:)`, `.variable`; the hierarchical `.primary`, `.secondary`, `.tertiary`, `.quaternary`; a colour is also a view | `ColorTheme`, `ColorConstant`, `NamedVariable`; for a variable foreground dimmed, `ColorAttribute` and `ColorExpression` |
| Modifiers | `frame`, `flexWeight`, `padding`, `offset`, `zIndex`, `background`, `clipShape`, `border`, `visibility`, `hidden`, `visible(if:)`, `onTapGesture`; `RemoteButton`; your own with `RemoteViewModifier` and `modifier(_:)` | the matching modifier ops; a rounded `background` as `DrawContentOperation` + `CanvasOperations` |
| Accessibility | `accessibilityLabel`, `accessibilityValue`, `accessibilityRole`, `accessibilityElement(children:)` | one `CoreSemantics` per view |
| State | `RemoteVariable<Double / Int / Bool / String / RemoteColorValue / RemoteVisibility / some RemoteStateValue>` | `FloatConstant`, `IntegerConstant`, `TextData`, `ColorConstant`, `NamedVariable` |
| Local state | `@RemoteState private var isOn = false` (`RemoteBool`, `RemoteInt`, `RemoteFloat`, `RemoteString`) in a view, a `RemoteViewModifier`, a `RemoteButtonStyle` or an enum view's payload; `$isOn` and `@RemoteBinding` | one unnamed `IntegerConstant`, `FloatConstant` or `TextData` per insertion |
| Conditions | `RemoteBool` and `RemoteInt`: `== != < <= > >=`, `&&`, `\|\|`, `!`, `+ - * / %` over variables; `RemoteInt(.hour)` and the other player values; `RemoteInt(truncating:)` a float; `< <= > >=` on `RemoteFloat` | `IntegerExpression`, a float read through its integer view |
| Expressions | `+ - * /`, `min`, `max`, `magnitude`, `clamped(to:)` on `RemoteFloat` and on `Double` variables | one `FloatExpression` per expression, in reverse-Polish order |
| Text from values | interpolation: `"\(x, decimals: 2)"`, `"\(variable)"`, `"\(count + 1)"` for a `RemoteInt`; `RemoteFloat(_:)` of a `RemoteInt`; `isOn.select(ifTrue: "On", ifFalse: "Off")` | `TextFromFloat` (an integer through its float view), `TextMerge`; `IdListData`, `TextLookup` |
| Actions | `.host(id:)`, `.host(_:value:)`, `.set(_:to:)` on a variable or a state, `.set(_:toText:)` (a text variable written with the text as computed at the last frame), `.toggle(_:)`, `.increment(_:by:in:)`; `$binding.set(to:)`, `$binding.set(toText:)` and `$binding.toggle()` on a `RemoteBinding`, which write its variable or state | `HostAction`, `HostNamedAction`, value-change actions |

## Decisions

- **Points.** Every length is in points. The document is written in pixels at `displayScale`, which
  the header records as the density at generation. A computed length is scaled by an expression,
  so `progress * 328` stays live. AndroidX reads a `WidthIn`/`HeightIn` bound as dp unless the
  header declares pixels, so a document that writes one declares pixel density behavior.
- **Modifiers are methods, outermost first.** As in SwiftUI, `.padding(16).background(.blue)` paints
  the padding, and modifiers apply to your own views as to built-in ones. A modifier on a view
  whose body is several views applies to each, as SwiftUI's do. They are written as Compose writes
  a modifier chain, outermost first, before the view's `LayoutContent`.
- **The tree is static.** A view's type records its children's (`RemoteTupleView`,
  `RemoteConditionalContent`, `Optional`, `RemoteForEach`). The builder folds statements pairwise
  with `buildPartialBlock` rather than with a parameter pack, because a variadic generic type needs
  the Swift 5.9 runtime (iOS 17, macOS 14), above this package's floor. Repetition is
  `RemoteForEach`. Modifiers return concrete types (`RemoteModifiedContent`,
  `RemoteEnvironmentContent`), as SwiftUI's return `ModifiedContent`. The writer is `package`, so
  the public API is views and modifiers only, with no underscored types.
- **Swift names, not Compose ones.** `RemoteHStack` / `RemoteVStack` / `RemoteZStack` rather
  than Row / Column / Box, `RemoteSwitch` rather than `RemoteAllStatesLayout`, `RemoteButton` and
  `onTapGesture` rather than `clickable`, `hidden()` and `visible(if:)` rather than `GONE`. The
  wire names stay AndroidX's. `visibility(_:)` remains for a `RemoteVisibility` the host writes,
  and `flexWeight` has no SwiftUI equivalent, so it keeps its name.
- **Branches the player takes are state layouts.** A Swift `if` or `switch` in a builder runs while
  the document is written. A branch on a value the player holds is a `RemoteSwitch`: its
  closure runs once per state, so the compiler checks the `switch` is exhaustive, and every state's
  view is in the document. It writes AndroidX's `StateLayout`, which the CMP and native players
  both switch on its index.
- **A rounded background draws, it does not clip.** As in SwiftUI, `background(_:in:)` paints
  behind the content and content that overflows still shows. It is written as AndroidX's
  `drawWithContent`: a box whose modifiers are only the `DrawContentOperation` marker, drawing a
  `DrawRoundRect` over its size bound from `LayoutContent`, then `DrawContent`. Modifiers outside
  the background go on a box around it, so nothing moves or shrinks what the background covers.

  | Clipped (before) | Drawn behind (now) |
  | --- | --- |
  | ![](../../renders/swift-creation/background-before-cmp-jvm.png) | ![](../../renders/swift-creation/background-cmp-jvm.png) |
- **A `select` index is always 0 or 1.** Host Bools are normalised to 0 or 1 (`init(_:)`), so
  the index never reaches 2, where AndroidX's `select` throws (`DataListIds.java:147-149`). We
  write `TextLookup`, as `TextLookupInt` goes stale (`TextLookupInt.java:84-88`). `TextLookup`
  follows a changed branch text only while AndroidX's `FEATURE_ARRAY_LISTENERS` is on (default 1,
  `CoreDocument.java:126`, `:885-887` at be1fd5a015b8); our writer never writes that header feature.
- **Invalid states are type errors.** `flexWeight` returns stack content, not a view, so only a
  stack's builder accepts it. Actions write `RemoteVariable`s or `@RemoteState` storage, directly
  or through a `RemoteBinding`, so an expression or a constant cannot be a target. A literal colour
  (`RemoteColorValue`) is the only one with `opacity(_:)`.
  Visibility is an enum. What only encoding can check (two variables with one name and different
  defaults, a font weight outside 1...1000, a non-positive flex weight, an expression longer than a
  `FloatExpression` holds) throws `RemoteEncodingError`; nothing traps.
- **HIG defaults.** Text defaults to the `body` style in the `primary` colour, so it follows the
  reader's text size and appearance. A text style's size is an expression over the player's font
  size (`RemoteContextIds.idFontSize` over `idDensity` and AndroidX's base size of 14), so it scales
  with the reader's setting while the document plays; `.system(size:)` is fixed, as in SwiftUI.
  Text styling is environment, so `.font(.caption)` on a stack styles every text inside it. An
  adaptive colour is a `ColorTheme` with no colour group, so a player takes the fallback for its
  appearance.
- **Declarations come first.** Every value a view reads is declared between the header and the
  root, once per distinct value. Ids are therefore defined before any reader, and the body is only
  layout.
- **Operation shapes follow AndroidX's writer.** A layout is its operation, its modifiers,
  `LayoutContent` and two `ContainerEnd`s; a canvas adds `CanvasContent`, and binds its size to its
  `LayoutContent`, as AndroidX binds a component's size. `TextLayout` is used rather than
  `CoreText` because every player profile reads it.
- **`.secondary` is hierarchical.** As SwiftUI's, `.primary`, `.secondary`, `.tertiary` and
  `.quaternary` are the foreground a view is drawn under at 100%, 60%, 30% and 18% (Apple's
  label opacities), so secondary text under a red foreground is red at 60%, and under an
  accessory widget's white, white at 60%. `.foregroundStyle(.secondary)` resolves against the
  foreground it is set inside, so nesting compounds; a hierarchical colour used elsewhere (a
  background) takes the foreground in the environment. A literal or light/dark foreground is
  dimmed as the document is written; a variable one on the player, its channels read with
  `ColorAttribute` and rebuilt with the alpha scaled (`ColorExpression`'s ID-ARGB mode).

  ![Hierarchical styles](../../renders/swift-creation/hierarchical-cmp-jvm.png)

- **A scroll view is AndroidX's scroll modifier.** `RemoteScrollView` fills the space it is
  offered, as SwiftUI's does, and lays its children out along its axis as an unspaced stack. It
  writes what AndroidX's `verticalScroll` and `horizontalScroll` write: a clip, the scroll
  modifier, and the position as a touch expression that follows the drag and decelerates after a
  fling, so the player scrolls without the host. `initialOffset` starts it scrolled. The source
  is [`Scroll.swift.txt`](../../renders/swift-creation/Scroll.swift.txt); rendered by the CMP
  player, at the top and 200 points down, and a carousel at 0 and 110 points:

  | `RemoteScrollView` | `initialOffset: 200` |
  | --- | --- |
  | ![](../../renders/swift-creation/scroll-top-cmp-jvm.png) | ![](../../renders/swift-creation/scroll-offset-cmp-jvm.png) |

  ![Carousel](../../renders/swift-creation/carousel-cmp-jvm.png)
  ![Carousel scrolled](../../renders/swift-creation/carousel-offset-cmp-jvm.png)

- **A scroll position is read, not set.** `RemoteScrollPosition` is a scroll's identity, as
  SwiftUI's `ScrollPosition` is: its `offset`, `maximumOffset` and `contentLength` are the
  floats the player writes as it scrolls (in pixels, read in points), so a header can fade or a
  page indicator follow. A document cannot move a scroll: the players own the position once it
  starts. `pageCount` snaps to that many equal pages of the content, AndroidX's even notches,
  which is SwiftUI's paging when each page is as long as the scroll view.

  | Offset read back | Paged, starting on page 2 |
  | --- | --- |
  | ![](../../renders/swift-creation/scroll-position-cmp-jvm.png) | ![](../../renders/swift-creation/scroll-paging-cmp-jvm.png) |

  The native player fills `maximumOffset` and `contentLength` from its layout whenever the document
  reads them, as AndroidX's `ScrollModifierOperation.layout` does, except that a scroll below a
  sibling in a column still measures the column's whole height, so its `maximumOffset` is short. It
  does not snap pages yet, and its live views do not scroll on a drag or move the content by the
  offset.

- **An integer is also a float, so it is written as text.** The players keep each integer as a
  float too, so `"\(page + 1) of 4"` formats the integer's own id with `TextFromFloat`, and
  `RemoteFloat(count)` reads it in float arithmetic. A float read as an integer
  (`RemoteInt(truncating:)`) shares the float's id, so it is copied through an `IntegerExpression`
  first, whose output holds the truncated value. Before, Swift found no `RemoteInt` interpolation,
  typed the literal as a `String`, and the text showed the struct's description. Rendered by the
  CMP player from [`IntText.swift.txt`](../../renders/swift-creation/IntText.swift.txt), before and
  after:

  ![Before](../../renders/swift-creation/int-text-before-cmp-jvm.png)
  ![After](../../renders/swift-creation/int-text-cmp-jvm.png)

- **A float is also an integer.** As AndroidX's `setFloat` publishes, every float has an integer
  view, truncated toward zero, and an integer reader (an `IntegerExpression`, a `StateLayout`
  index) names the float's id to read it. `RemoteInt(.weekday)`, `RemoteInt(truncating:)` and the
  float comparisons are written that way; a float `<` and `>` are STEP (1 when the first operand is
  greater). The native player publishes the views in wire order, as the reference does.

- **Where conditions differ from AndroidX, on purpose.** Both follow the documented API. (1) A float
  `<=` or `>=` with NaN is false here, as IEEE 754 says. A NaN computed in the document
  (`0/0`) gives false on both players. A NaN from the host clock gives false on the native player,
  while AndroidX's core reads the NaN word as an operator (`AnimatedFloatExpression.java:357-358,
  385-389`, tracked separately). A NaN written into a named variable is refused by the native
  player (the write returns false, the old value stays). Against a finite constant it is STEP with
  the constant's `nextUp` (`nextDown` for `>=`), except a constant whose `nextUp` or `nextDown` is
  infinite (`greatestFiniteMagnitude`), which takes the general form; between two runtime values it
  is `!(a > b)` and neither operand NaN, each operand evaluated in both STEPs. The NaN check is
  skipped for an operand that cannot be NaN: an integer's float view, the canvas size, and every
  system value except the animation time and the continuous second, which take the host's clock as
  given and are checked. Past 32 words it is refused as before. A comparison with a NaN or infinite
  constant never writes that constant, as the format has no such literal: it is folded by IEEE 754,
  or written from `greatestFiniteMagnitude`. AndroidX's runtime lowering
  (`FloatRpnLowering.kt:629-631`) gives true, while its own constant fold (`RemoteFloat.kt:905`)
  gives false, so AndroidX disagrees with itself. (2) A host Bool is read as 0 or 1, which costs 2
  words inline (`SIGN ABS` after the variable), plus at most one `IntegerExpression` per variable
  where an id is needed (cached). AndroidX reads the raw Int, so for a host that writes 2 both `b`
  and `!b` are true there. The results of these conditions match AndroidX's except for the
  differences listed here; differences in the player's arithmetic are tracked separately.

- **A fold can leave a variable undeclared.** `x != x`, `x < x`, `a && !a` and `a || !a` fold to a
  constant, so a variable that no other reader needs is not in the document and a host write to it
  returns false. This matches AndroidX (`IntMathPeepholes.kt:369-381`, `RemoteBoolean.kt:598-640`
  at be1fd5a015b8).

- **Constants fold.** Arithmetic on two constants is evaluated in Swift and costs the document
  nothing; adjacent constant text in an interpolation becomes one string.
- **Local state belongs to the place a view is inserted.** As SwiftUI installs `@State`, the writer
  gives each `@RemoteState` new unnamed storage each time it writes the view, modifier, button style
  or enum view that holds it, found from the type's field metadata (not `Mirror`) by offset, so two
  insertions are independent and a `$isOn` passed to a child writes the owner's storage. State
  SwiftUI never installs (in an optional, tuple or plain struct field, read outside `body`) is its
  initial value, so expressions and layout over it fold as over a literal, and its binding's
  writes are dropped, as in SwiftUI. Storage starts from the initial value at load, folded to one
  constant as the player would compute it: other state reads its initial value, a host variable its
  default, and arithmetic and number text follow the player's `IntegerExpression` and
  `TEXT_FROM_FLOAT`. Storage read in another document throws
  `RemoteEncodingError.unsupportedContent` naming the declaration's `file:line`, so main's error
  cases stay as they are. Limits of what document operations express, each refused at install:
  an initial value that reads a time-varying value (the clock, a canvas's size, a scroll
  position) throws `unsupportedContent` naming the declaration's `file:line`, as no operation
  captures it once at load; initial text over 4000 UTF-8 bytes (AndroidX
  `Limits.MAX_STRING_SIZE`) throws the `lengthOutOfRange` a literal `RemoteText` of that length
  throws; state past AndroidX's 10000 state ids (`Limits.MAX_STATE_DATA`) throws
  `unsupportedContent` naming its `file:line`. Known limitations: SwiftUI resets a removed
  branch's state, but storage under a `RemoteSwitch` state keeps its value when the player leaves
  that state and comes back; and SwiftUI starts a child's state when the child first appears,
  but storage starts at load, so a child first shown after its seed changed starts from the
  seed's value at load, as no document operation captures a value at insertion.
- **Writing a computed text.** `.set(_:toText:)` writes `ValueStringChangeActionOperation`, as
  AndroidX's `MutableRemoteString.setValueAction`. The action copies the text as computed at the
  last frame (`AndroidRemoteContext.java:559-563`), so readers of the target follow the copy and
  not the source. AndroidX throws "Text too long" for a merge past 16384 UTF-16 units
  (`TextMerge.java:139-140`); the writer does not refuse such a text, for a setter or a
  `RemoteText`. The label is `toText:` because with `to:` an interpolation literal resolves to the
  `String` overload and writes a constant. `$binding.set(toText:)` and `$state.set(toText:)`
  write the same operation to a variable or a state. A computed text that reads a variable or state directly after an earlier action of
  the same tap wrote it throws `unsupportedContent`: AndroidX copies the text from before the tap. A bare text
  copy (`.set(status, toText: "\(text)")`) is allowed, because it copies the value just written. An
  action that reads or writes a key another tap modifier of the view writes also throws, because
  the players run a view's tap modifiers in a different order than AndroidX; this includes
  commutative cases (two modifiers adding to one count), refused as the check does not tell them
  apart. Write it in its own tap, or show the value with `RemoteText`. A number read through a
  nested expression sees the value from the last frame; a variable read directly sees the value
  just written, as on AndroidX. A sum the writer splits at the integer word limit into a nested
  part and a direct last term is read that way too: the nested part is from the last frame and
  the last term is the written value. A player that recomputes the source at the tap instead of
  copying the last frame's text is tracked separately.
- **One wire layer.** RcCreation writes `WireDocument` through `RcWireOperations`, the generated
  bindings. It also depends on `RcNumerics`, the players' number formatting and arithmetic, which
  a state's initial value folds with. The default SwiftPM trait `RemoteState` adds the C target
  `RcSwiftRuntime` for state lookup, including pointer authentication and enum value witnesses.
  SwiftPM builds that target with the consuming toolchain. The lookup uses Swift runtime metadata
  layouts, which are not a stable ABI across Linux toolchain versions. Modules that declare state
  need reflection metadata. Compiling them with `-disable-reflection-metadata` leaves their state
  uninstalled, so reads use the initial value and writes are dropped. Disabling the trait makes
  `@RemoteState` unavailable at compile time and removes `RcCreation`'s C dependency. The native
  player core still has its own decoder.

## Verification

- `RcCreationTests` (56 tests) opens every document with `NativeSwiftDocumentSession` and checks the
  decoded tree: sizes in pixels, spacing, padding, colours, weights, text, canvas commands, and a
  canvas's live size. It writes variables through the session and checks that the text, width,
  visibility and colours follow them, and that a tap runs its actions. It reads the operations
  back through the bindings to check modifier order, the single `CoreSemantics`, the `ColorTheme`,
  the text-style expression, and that each typed error is thrown.
- `RcWireOperationsTests` writes documents with RcCreation and reads them back through the bindings
  byte for byte, header included.
- The example above renders as shown in the CMP player.
- On Linux CI, `native-core-linux` runs these suites beside the core's, and `swift-format` lints
  the sources.

## Not yet

- Flow, setting a scroll's position from the document, `CoreText` styling (letter spacing, line
  height, font axes), animation specs, gradients and touch-down/up handlers.
- A rounded background with uneven corners still clips: the wire's `DrawRoundRect` takes one
  radius.
- `frame(maxWidth:)` with a finite cap: `RemoteMaxLength` is the offered space or a fraction of it.
- A SwiftUI `Color` bridge: resolving one needs an environment. `CGColor`, `CGPoint`, `CGSize`,
  `CGRect` and `CGFloat` convert where CoreGraphics exists.
