# Input controls contract v1

## AndroidX `TextInputLayout`

The native AppKit host supports the version 7 `TextInputLayout` operation for plain single-line
fields. Pass `inputs: .init(editable: true)` when creating the view to allow editing. A click on
unhandled content opens one AppKit editor at the first `CoreText` bound to the field’s `DATA_TEXT`.
Without a matching label, or while that label is GONE, the editor fills the layout. Like an
`NSTextField`, an idle input is in the window’s key-view loop and VoiceOver reads it as a text field
with the text as its value. Tab, Shift-Tab, VoiceOver focus or press open the editor; as in
AndroidX, showing the window does not. Typing updates the document string and its other bindings.
Enter, losing focus, or clicking outside the input dismisses the editor and keeps its text, an input
method's composition included; a click in the input’s padding keeps the editor. As in AndroidX, the
innermost input under a click takes it before a clickable ancestor or an enclosing input does, and a
document click area under it runs too. As in AndroidX, the semantics' enabled flag does not stop an
input from editing. Tab and Shift-Tab move to the next and previous key view, also after a frame
rebuilds the inputs. An active editor keeps its focus and selection in an unrelated StateLayout
transition. Each keystroke writes the document string and installs the resolved frame through
ordinary reconciliation, against the same budgets as other updates. A refused edit, such as one past
the player’s string limit, puts the last admitted text back, undoes what the refused frame's actions
wrote, and reports the reason through `onError`.

Set `inputFlags` to the single-line flag. The keyboard type can be unspecified or plain text, and
the IME action can be none or default. Other non-default options, including hints, multiline
editing, and secure entry, fail decoding. As in AndroidX, the input's text itself is not checked:
a document whose text has several lines, is past the string limit, or is written by a text operation
plays, and only opening the editor on text it cannot hold reports the reason through `onError`. A
native host without editing support plays the box and its content without an editor. Edits belong to the active document session. The custom control
contract below provides a separate host draft API.

### UIKit hosts

Set `RemoteComposeNativePlayerView.allowsDocumentTextEditing` to enable a plain single-line field.
The property exists on every UIKit platform the package builds (iOS, Mac Catalyst, visionOS); the
editor is tested on iOS. UIKit presents a `UITextField` over the input's bound `CoreText`, or over
the input itself when none is bound or it is hidden, and keeps marked IME text in the field until
composition commits. After each admitted frame the open field shows the document's text, a host's
write included, unless the user's draft is still unanswered. Each committed edit is written to
the live session, as AndroidX `TextInputSession.setText`
does, and admitted against its whole frame, including any sizes bound to native layout. An editor
that draws its own text counts against the text budget. A refused edit restores the last accepted
value and reports the reason through `onError`, as does a tap on an input whose text the field
cannot hold. Every committed change is queued in order with the
player's other input; a newer draft replaces a queued draft of the same input. Drafts are the one
input exempt from the queue's capacity (`set*` calls and gestures are deferred when it is full), so
the queue holds at most one input beyond it. A field opens only after every earlier draft is
answered. Closing or hiding the field commits its composition first (moving to the background
discards it), and so does a component action or click area dispatched while the field is open,
so the action reads the composed text; a touch the field itself receives keeps composing. A tap
waiting for the editor still opens it when a frame rebuilds the tree. As on AppKit, a tap on an
input takes it before a clickable ancestor, and a document click area under it runs too. As in
AndroidX `TextInputLayout.onClick`, the input's semantics' enabled state does not stop it from
opening. VoiceOver reads an idle input as one element whose value is its text and whose label is
its semantics without that text. Activating it opens the editor. Activating a merged ancestor
offers the click to its content top-most first, as AndroidX `Component.onClick` does: an input
reached before any component with a tap opens; otherwise the element's activation runs as it does
without inputs. The open field announces the same label and stays reachable under merged
semantics, and VoiceOver moves to it as it opens and back to the input when it closes under the
cursor. With a hardware keyboard, an idle input takes focus as a `UITextField` does: Tab or
Shift-Tab onto it opens the editor, and Tab or Shift-Tab from the field moves on to its neighbours.
Turning editing off closes the field, and no draft is applied after that, queued ones included.
The text stays with the active document session. Other text input options are outside this UIKit
slice.

## Custom input controls

Inputs use `LAYOUT_CUSTOM` (93), typed custom properties and the existing `TEXT_RETURN` channel.
There is no new wire opcode. The portable producer declares API 1.2 and the AndroidX experimental
profile required by `LAYOUT_CUSTOM`; capture writers must check their operation profile and author an
open-app alternative when it excludes that operation. `rc-player-edit` rewrites documents; it is not an input-event API.
Opcode support alone cannot establish input capability: the custom config must have a registered
renderer, and the host must separately opt into editing. Registration does not grant service access.

| Config | Control |
| --- | --- |
| `rc:input/text:v1` | Plain text, single line or multiline |
| `rc:input/choice:v1` | A single value from the declared options |
| `rc:input/toggle:v1` | Boolean checkbox/switch; exactly `true` or `false` |
| `rc:input/number:v1` | Numeric text entry with decimal keyboard and optional bounds/step |
| `rc:input/range:v1` | Bounded slider, snapped to a declared finite step grid |

| Property | Wire type | Meaning |
| --- | --- | --- |
| 1 VALUE | STRING_PROP | Current document text |
| 2 VALUE_RETURN | TEXT_RETURN | Declared target text id, normally the same as VALUE |
| 3 KEY | STRING_PROP | Stable key within one card, independent of changing text/component ids |
| 4 LABEL | STRING_PROP | Accessible field label |
| 5 MULTILINE | INT_PROP | 0 single line; 1 multiline |
| 6 OPTIONS | STRING_PROP | Newline-separated unique nonempty choice values; no embedded newlines |
| 7 SUBMIT | STRING_PROP | Opaque host action descriptor; empty means no submit button |
| 8 MIN | STRING_PROP | Optional finite JSON-number string lower bound; empty/absent = none |
| 9 MAX | STRING_PROP | Optional finite JSON-number string upper bound; empty/absent = none |
| 10 STEP | STRING_PROP | Optional positive finite JSON-number string step; origin MIN or zero |
| 11 ENABLED | INT_PROP | Absent/1 = available subject to host policy; other values disable |
| 12 SUBMIT_LABEL | STRING_PROP | Optional action button caption; absent/empty = Send |
| 13 CHROME | INT_PROP | 0 default; 1 none; absent/unknown = default |

Dates/times, secrets/passwords, rich text, multi-select and arbitrary entity autocomplete
are outside this version. Exact money/large-integer arithmetic is also outside the numeric contract;
use text plus domain validation for those values. A choice entity supplies actual options; it must not be presented as a
free-text field. Host/domain validation remains mandatory before dispatching actions.

## Normative semantics and compatibility

This document defines the cross-player wire contract. Kotlin creation APIs are public and shipped
in the existing Maven artifacts below; the Compose creation layer retains its experimental Kotlin
API opt-in. The wire identities and property meanings above are versioned independently of those
Kotlin signatures. An incompatible wire meaning requires a new config version. Players ignore
unknown optional properties; they must never guess the meaning of an unknown config/version.
Capability negotiation lists exact config strings, not just opcode 93. A host must verify every
required config for a form before enabling the whole flow, or offer an open/update-app alternative.

- KEY and LABEL must be nonblank. Keys must be unique within a form/document instance. Resource and
  component ids are document-local; keys are host draft identities, not action names or entity ids.
- VALUE is a string for **every** control; VALUE_RETURN must be a declared TEXT_RETURN property.
  Toggle events are exactly `true`/`false`. Choice events are literal declared options. Numeric/range
  values use finite IEEE-754 numbers with JSON-number spelling (no whitespace, NaN, infinity, leading
  plus, or leading zeros). Hosts explicitly convert validated values to domain types; strings are
  never evaluated as templates/code. No new float/integer return-channel interpretation is implied.
- Number fields may emit incomplete raw edits such as empty text or `-`; those are invalid values,
  retained for correction. Submit is blocked while an enabled current field is invalid. Editing,
  focus loss and validation do **not** dispatch a domain action. Only explicit submit does that.
- Numeric bounds are inclusive. A supplied STEP requires `(value - (MIN or 0)) / STEP` to be an integer
  within `1e-7 * max(1, abs(grid index))` to tolerate binary rounding. Number has no default step.
  Range requires MIN < MAX, STEP > 0, an aligned maximum, and 1–10,000 intervals. Range gestures,
  arrow keys and accessibility adjustment snap/clamp to that same grid. The authoring APIs reject
  invalid metadata/defaults; choice/number may start empty and require user completion.
- OPTIONS applies only to choice, MULTILINE only to text, numeric constraints only to number/range.
  Choice options must be unique, nonempty and newline-free; empty choice is an unselected draft.
  Current widgets never create editors. ENABLED cannot override host permission: disabled fields
  show their value/Unavailable, never edit, and are omitted from submit/validation. Host read-only
  policy overrides every field, including enabled fields.
- A successful input change writes its declared return channel **before** emitting `(key, value)`.
  Submit emits `(opaque action, immutable current enabled-field values)`, including untouched
  defaults and excluding removed fields. Values/changes alone do not authorize service access.
  Keyboard Next/Tab follows focus order; text Enter submits only when single-line with an action;
  multiline Enter inserts a newline. IME composition is preserved and never submits prematurely.

The same conformance vectors in `Tests/RcNativePlayerCoreTests/Fixtures/input-controls-v1.tsv`
run against Kotlin, Swift and TypeScript validators. `input-controls.rc` is a portable expanded form
fixture. Player tests additionally verify value returns, submit snapshots, lifecycle, read-only and
unsupported-writer behavior. Applications must still validate their domain constraints and current
write permission at dispatch time.

## Public creation API

Use the protocol artifact from any Kotlin target, without Home Assistant or Compose dependencies:

```kotlin
implementation("ee.schimke.composeai:rc-player-protocol:2.16.0")

val fields = listOf(
  RcInputs.text("message", "Message", multiline = true),
  RcInputs.choice("room", "Room", listOf("Kitchen", "Living room"), "Kitchen"),
  RcInputs.toggle("urgent", "Urgent"),
  RcInputs.number("temperature", "Temperature", 21.5, minimum = 0.0, maximum = 30.0, step = 0.5),
  RcInputs.range("brightness", "Brightness", 50.0, submit = "example:apply").copy(submitLabel = "Apply"),
)
val bytes = RcDocumentCodec.encode(rcInputDocument(fields))
// Inside another document: reserve component/text ids, append the fragment, dimensions and end.
val component = rcInputComponent(fields[2], componentId = 800, textBaseId = 900)
// Validate raw host values before binding them to domain actions.
val valid = rcInputValueIsValid(RcInput.NUMBER, "22.5", minimum = 0.0, maximum = 30.0, step = 0.5)
```

`rcInputComponent` emits its text resources and LAYOUT_CUSTOM; callers allocate ten consecutive
text ids and append modifiers/dimensions/CONTAINER_END in their surrounding tree. `rcInputDocument`
allocates all ids, enforces unique keys, and supplies recommended form dimensions. `RcInputField`
can also be constructed directly; `requireValid()` exposes the same authoring checks. Factories
return immutable fields, so `.copy(enabled = false)` defines a disabled control.

For common Compose creation, add the **published** `ee.schimke.composeai:rc-creation-bridge:2.16.0`
artifact (Android, desktop/JVM, Wasm, iOS and macOS):

```kotlin
@OptIn(ExperimentalRcCreationApi::class)
@Composable @RemoteComposable
fun RemoteMessageForm() {
  val field = RcInputs.text("message", "Message", multiline = true, submit = "example:send")
  RemoteInput(field, field.value.rs, RemoteModifier.fillMaxWidth().height(136.rdp),
    fallback = { RemoteText("Open app to edit".rs) })
}
```

`RemoteInput` binds the supplied RemoteString as both VALUE and TEXT_RETURN. Creation is write-only:
callbacks live in `rcInputComponents`/the native or JS host, rather than executing inside capture.
`canCreateRcInputs()` checks writer operation support only (an empty common-writer operation set
means unrestricted); `RemoteInput` invokes its fallback when that set excludes LAYOUT_CUSTOM.
The common writer declares the experimental profile/API required by custom components when they
are emitted. The creation modules (`rc-creation-compose`, package
`ee.schimke.composeai.rccreation`) can sit beside upstream AndroidX creation in one app; apps that
author with upstream AndroidX alone can use the toolkit-independent protocol/fragment API and the
same property contract. The bridge and its transitive writer/creation artifacts participate in the
existing Maven publication/release set and ABI gates.

TypeScript authors use exported `InputField`/`InputKind`, `inputDocument(fields)` and
`inputValueIsValid(config, value, options, minimum, maximum, step)` from the player bundle. For
example `{kind:'toggle', key:'urgent', label:'Urgent', value:'false'}` or
`{kind:'range', key:'brightness', label:'Brightness', value:'50', minimum:0, maximum:100, step:1}`.
The JS builder validates metadata/defaults before writing the same stream as the Kotlin API.
Swift/native hosts expose `NativeSwiftInput` constants and `isValid` for the same contract.

The versions above are the expected **next release**, not artifacts already published from this PR.
Land and publish the player/creation APIs first, then update dependent applications. The paired HA
message schema continues to use the text/multiline/choice subset; the additional controls are common
creation/player capabilities, with no implicit new HA service/type conversion rules.

## Drafts and events

Edits first write the document's declared return channel, then notify the host. An undeclared or
wrongly typed return target makes a field read-only. The host retains one `RcInputDrafts` (Swift:
`NativeSwiftInputDrafts`; TS: `Map<string,string>`) per card across document replacements. Incoming
initial values refresh untouched fields; edits win until explicit reset. Drafts are in memory only.
Do not share a draft store across unrelated cards or accounts. Reset/remove it on config/account
changes. A submit carries a snapshot of the currently rendered form fields; removed fields are excluded even
while the host draft store retains dormant edits. Subsequent typing cannot mutate an in-flight payload.

Single-line Send/Enter submits, Next/Tab follows platform focus handling, and multiline Enter inserts
a newline. Browser IME composition suppresses Enter submission. CMP retains `TextFieldValue` and
native controls avoid replacing unchanged or marked text so ordinary live updates preserve focus,
selection and composition. Explicit Send remains available for multiline fields.

## Host coverage

| Player/host | Opt-in | Unsupported/read-only behavior |
| --- | --- | --- |
| CMP Android, desktop, Wasm, CMP Apple | `rcInputComponents(drafts, editable = true, …)` and `availableCustomComponents = registry.names` in the support report | Register with `editable = false` to show value + “Open in app to edit” |
| CMP UIKit controller / Swift overlay | Controller `configureInputs` before attachment | Built-in read-only input registry |
| CMP Wasm iframe | `editableInputs: true`, `onInput` on embed factory (or explicit `?editableInputs=1`) | Read-only registry by default; `window.rcPlayerInputCapabilities` reports configs and editing policy |
| Swift UIKit | `registry.registerInputs(drafts:editable:onChange:onSubmit:)` | Same registry with editing false |
| Swift AppKit | `NativeSwiftInputConfiguration` passed to `makeView` / `openNative` | Built-in read-only views |
| TS canvas browser | `player.configureInputs({editable:true,drafts,onChange,onSubmit})` | Read-only DOM renderers by default; `inputCapabilities()` reports configs and editing policy |
| Wear foreground app | Same CMP controls; authenticated phone action bridge in HA consumer | Demo/offline/session failure retains drafts and reports inability to send |
| Wear widgets / launcher widgets | No editing capability | Consumer authors a view/open-app alternative at widget capture time |

Canvas browser controls are positioned using the actual canvas transform and CSS/backing-store
ratio. Rectangular ancestor clips intersect their CSS hit regions, including transformed clips.
Arbitrary path clips, partially intersecting rounded clips and offscreen surfaces use a clipped
canvas “Open in app to edit” alternative instead of placing an unsafe DOM overlay. Nested document
instances namespace overlay identities/drafts; submit snapshots include untouched sibling defaults.
They are removed when absent from the current frame or when the player is destroyed. They
use native labels, selects, input/textarea, keyboard and focus behavior. Canvas-only screenshot APIs
repaint and export a deterministic control/value representation beneath those overlays; browser-native
focus rings, IME windows and open dropdown menus require a whole-page screenshot. Other custom hosts retain
their existing draw API; the extra resolved-property argument is optional.

The player never performs an HA service request. An authenticated consumer validates the configured
action and binds draft values as data, then uses its existing authenticated dispatcher. Read-only,
demo and widget policy must come from that host, not from document properties or opcode support.

## Release order

1. Land/release rc-players with the protocol constants/producer, runtime drafts, CMP renderers and
   ABI dumps, TS bundle, Swift sources/XCFramework and additive embed APIs together (expected 2.16.0).
2. Land the dependent homeassistant-remotecompose consumption change after those Maven/JS artifacts
   exist; its Kotlin and JS player versions are pinned together. For local development use the
   rc-players checkout as an included build. Its native source package consumes the additive input
   files separately; release-owned Package.swift URLs/checksums must remain generated by release CI.
3. Publish/package the HA frontend with the matching JS player. An older player reports an update
   requirement rather than receiving host-only editable controls.

Apple UIKit/AppKit compilation and device keyboard behavior require macOS/Apple hosts. Linux JVM
and browser results cannot establish those outcomes. See the paired HA PR for installation/action
and message-card evidence, and `renders/rc-input-message` for the player evidence.

The shipped macOS convenience window exposes the same explicit input callbacks through
`RcComposeInputWindow` / Swift `RemoteComposePlayerWindow.open(inputEditing:onInputChange:onInputSubmit:)`;
ordinary windows install the read-only registry. UIKit controller input configuration is applied
before attaching its view controller.

## Author-owned chrome

`RcInputs.text("message", "Message", multiline = true).copy(chrome = RcInputChrome.NONE)`
works with both `RemoteInput` and `rcInputComponent`; place that component inside your own Remote
Box with themed background, border, padding and visible label. In TypeScript use
`{key: 'message', label: 'Message', multiline: true, chrome: 'none'}` with `inputDocument`.
The control remains transparent and omits its generic border, padding and visible caption.
LABEL still supplies the accessible name. Authors must supply a visible label in their wrapper.
Intrinsic choice menus, toggle/slider indicators, keyboard focus feedback, selection, validation and
unsupported-host alternatives remain. Chrome changes do not replace an active editor or alter drafts.

The property is optional and additive within v1. Existing players ignore it and draw default chrome;
release the updated players before depending on a borderless themed appearance. It grants no write
permission and does not override the widget/demo/read-only policy. Canvas exports honor transparency.
See `renders/rc-input-chrome` and `scripts/rc-input-message/capture-chrome.mjs` for actual default/none
renders of the same message control inside author-owned chrome.
