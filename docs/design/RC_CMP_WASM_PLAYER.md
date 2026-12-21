# Compose player architecture and Wasm host

The Kotlin Multiplatform player decodes a Remote Compose document and renders it with Compose
layout and drawing nodes. The Wasm host supplies the browser surface, fetches bytes and bridges
callbacks. See the [embed contract](RC_PLAYER_EMBED.md) for browser APIs and the
[module list](../../README.md#the-compose-multiplatform-player-stack-rc-player) for artifacts.

The [original implementation plan](https://github.com/yschimke/rc-players/blob/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53/docs/design/RC_CMP_WASM_PLAYER.md)
preserves the rollout order, historical measurements and initial release gates.

The compatibility hierarchy is strict:

- AndroidX `remote-core` and the Android Java player are the authoritative wire and behaviour spec.
  Conformance fixtures and expected operation behaviour come from them.
- `third_party/rc-embedded-player` (the vendored embedded player, Android under Robolectric) is a
  useful pixel comparison, but a mismatch is resolved against the AndroidX Java player rather than
  assuming the embedded result is correct. Its former desktop-JVM cut was removed on 2026-09-25.
- The [vendored TypeScript player](../../third_party/remote-compose-player/) provides an
  independent browser implementation. Use the same fixtures and embed contract to compare it
  with CMP before changing the default in a host.

The [Compose build](../../rc-player/compose/build.gradle.kts) defines platform targets. Browser
fetch and iframe messaging belong to the Wasm host. The [Swift host guide](RC_PLAYER_SWIFT.md)
describes the Apple framework and its UIKit entry point.

## Decision: use Compose graphics, with Skiko underneath

Skiko is a good implementation choice for this player, with one qualification: use it as the
backend supplied by Compose Multiplatform, not as the public architecture.

Compose Multiplatform's Wasm UI already renders through Skiko/Skia. The player should therefore
express layout with Compose primitives and drawing with `androidx.compose.ui.graphics` and
`DrawScope`. This gives the Wasm target paths, clipping, transforms, images, text, blending, input,
and frame scheduling without creating a second canvas integration. It also keeps most code in
`commonMain` and makes it testable on the desktop target.

Direct `org.jetbrains.skia`/`org.jetbrains.skiko` calls belong only in small internal backend seams
when a required capability is absent from the common Compose API. Current text-on-path rendering
uses Skia path measurement internally because Compose's common path measure cannot advance across
contours, but uses Compose text layout so bundled browser fonts work. Every such use needs a
fallback and a focused parity test. In particular, no Skia type belongs in the operation model or
public player API.

## Decision: prefer Compose UI features over re-implementing AndroidX, even where they diverge

Where Compose has a feature for what a document asks for, the player uses it, even when that
means small differences from AndroidX's hand-written version:

- **Text:** a `CoreText` or `TextLayout` is a `BasicText`, not canvas draw calls.
- **Shared elements:** a `StateLayout`'s shared elements are `SharedTransitionLayout` with
  `sharedBounds`.
- **Visibility:** a component's enter and exit are `AnimatedVisibility`, with the document's
  `AnimationSpec` mapped onto Compose's enter and exit transitions (`RcVisibilityTransition`).
- **Press feedback:** a `RippleModifier` is a `Modifier.indication` driven by the component's
  clickable through a shared `MutableInteractionSource`, so nothing ripples unless the document
  asks. The multi-click recogniser stays hand-rolled: `combinedClickable` enforces
  `doubleTapMinTimeMillis` and cannot long-press inside the double-tap window, which fails
  `interactivity_multi_click_types`.

This gets the player Compose's accessibility, text handling, lookahead and interruption for free,
and keeps it looking and behaving like the Compose UI around it. A divergence this causes is
recorded as a deliberate one, not a bug to chase. For example, a slide travels the component's own
size rather than its parent's. If it fails a conformance gold, it goes in
[`RC_CONFORMANCE_PUSHBACK.md`](RC_CONFORMANCE_PUSHBACK.md) with the reason. Hand-rolled behaviour
is for the cases Compose has no feature for, like a canvas draw stream.

## Module boundaries

| Layer | Owns |
| --- | --- |
| `rc-player-protocol` | Ordered operation model, wire codecs, validation and diagnostics |
| `rc-player-runtime` | Linking, expressions, state, time and actions |
| `rc-player-compose` | Layout, drawing, input and semantics |
| `rc-player-wasm` | Browser entry point, callbacks and distribution |

Keep host APIs out of the decoder. Use the [profiling guide](RC_PLAYER_PROFILING.md) for
instrumentation and [code generation](RC_CODEGEN.md) for schema changes.

## Operation model

The protocol represents operations as immutable data. See the
[wire model](../../rc-player/protocol/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/protocol/RcModel.kt)
for the actual types. Interpreters own state changes, measurement and drawing.

Parsing first preserves wire order. A separate linker turns container delimiters and referenced
blocks into trees, validates ids/references, and builds indexes. Keeping parsing and linking
separate makes malformed input attributable and allows exact codec round trips without coupling
the format to the runtime tree.

Runtime state is composition-aware but independent of the operation objects:

- `RcValueStore`: typed id spaces for float words, integers, colors, text, paths, images, lists,
  maps, and objects.
- `RcDependencyGraph`: records computed values and invalidates dependants without a continuous
  polling loop.
- `RcClock`: injected frame/document time; production uses `withFrameNanos`, tests use a manual
  clock.
- `RcHost`: image/font loading, named actions, sound, haptics, logging, and capability queries.
- `RcExecutionScope`: read-only access to resolved values for a single interpretation pass.

There is no universal `RemoteContext` superclass. Each interpreter receives only the capabilities
it needs.

## Wire serialization design

The `.rc` byte format remains the external contract. Do not put Kotlin serialization directly on
the binary path: RC has explicit big-endian fields, payload-dependent shapes, version gates, and
NaN-boxed ids whose payload bits must survive decoding. A generic object serializer would obscure
those rules and can canonicalise values that must round-trip bit-for-bit.

### Primitive layer

`RcWireReader` and `RcWireWriter` live in `commonMain` and operate on `ByteArray`:

- Bounds-checked big-endian `u8`, `u16`, `i32`, `i64`, `f32Bits`, `f64Bits`, byte block, and UTF-8
  operations.
- Every read accepts or establishes a field name so failures report byte offset, opcode, operation
  name, and field.
- Lengths and collection counts have configurable limits before allocating.
- `slice(length)` creates a bounded child reader for size-delimited payloads; the codec must consume
  the slice exactly.
- Float fields are first read as raw `Int` bits. `RcFloatWord` interprets literal, variable-id, and
  reserved NaN encodings while retaining the original bits. The same rule applies to long NaN ids.
- Decoding never silently catches truncation or malformed UTF-8.

### Codec layer

Each wire operation has one symmetric codec:

```kotlin
interface RcOpCodec<T : RcOp> {
  val spec: RcOpSpec
  fun decode(input: RcWireReader, version: RcVersion): T
  fun encode(output: RcWireWriter, version: RcVersion, value: T)
}

data class RcOpSpec(
  val opcode: UByte,
  val stableName: String,
  val category: RcOpCategory,
  val introducedIn: RcVersion,
  val framing: RcFraming,
)
```

Codecs are pure: no state registration, expression evaluation, tree nesting, or rendering during
decode. Closely related operations may share private field-codec helpers, but not mutable base
classes.

Keep a checked-in operation manifest as the single inventory of protocol opcodes and metadata. A
small Gradle generator produces the registry, support matrix, and exhaustive inventory test from
that manifest. Field layouts remain explicit Kotlin codecs because generated reflection-like
serialization would hide the protocol's exceptional cases. This gives one authoritative opcode
table without creating an unreviewable schema language for every field.

The generated registry has these guarantees:

- duplicate opcodes and stable names fail generation;
- every manifest entry is `Implemented`, `ParseOnly`, or `Unsupported(reason, issue)`;
- every implemented entry has exactly one codec and one interpreter disposition;
- the public support report is generated from the same data;
- version checks happen before a codec is selected.

For legacy unsized operations, an unknown opcode is fatal at its exact offset because its end cannot
be known safely. For a size-delimited operation, preserve an `UnknownSizedOp(opcode, payload)` and
continue. Never use the TypeScript player's current “warn and discard the rest” behaviour as normal
control flow. A header claiming a newer protocol produces a structured compatibility error or an
explicit best-effort result, selected by the caller.

### Debug serialization

Use `kotlinx.serialization` separately for a stable diagnostic JSON form of `RcDocument` and
`RcOp`. It is for fixture review, diffs, and failure messages, not document transport. Encode binary
blobs as a digest plus optional sidecar; encode `RcFloatWord` with both raw hex bits and its decoded
meaning. JSON round-trip tests are useful, but binary encode(decode(bytes)) is the compatibility
gate.

## Runtime and rendering pipeline

The player runs explicit stages:

1. **Decode** bytes to the immutable, ordered operation list.
2. **Validate and link** containers, component ids, references, patterns, and resource declarations.
3. **Load constants/resources** into typed stores. Image/font fetches are suspendable host work.
4. **Build computed graph** for expressions and attributes.
5. **Compose** the linked component tree with standard Compose layouts and modifiers.
6. **Draw** canvas operation lists through `DrawScope` in their original order.
7. **Dispatch input/actions** through `RcHost`, updating the value store transactionally.
8. **Advance time** only while a time/animation dependency is live.

This retains the useful idea of mapping RC layout to Compose layout, but it does not reproduce the
embedded player's reflective `CoreDocument` access, mutable operation application, or global
composition locals. Pass a stable `RcPlayerState` at the root and use narrow internal locals only
where the Compose tree makes parameter threading genuinely awkward.

For raw canvas documents, render a single `Canvas`. For component documents, map box/row/column/etc.
to Compose primitives and attach recorded draw lists with `drawBehind`/`drawWithContent`. Publish
measured component dimensions into a snapshot-aware store after layout, batching updates to avoid
recomposition loops.

## Operation coverage

Use the [Apple operation plan](RC_CMP_APPLE_OPERATION_PLAN.md) for the cross-platform fixture
strategy and [conformance guide](RC_CONFORMANCE.md) for behavioral checks. A successful decode
alone does not establish support for layout, interaction or rendering.

Check operation support against the exact AndroidX revision used for a fixture. For example,
opcode 57 (`DRAW_TEXT_ON_CIRCLE`) was unavailable in the old alpha16 audit. CMP now draws
the circle text. The older alignment gold still counts only the following path text. See
[the corpus dispute log, entry 22](RC_CONFORMANCE_PUSHBACK.md).

## Test strategy: operation by operation

Every operation gets a row in a generated conformance matrix and must pass the applicable layers:

| Layer | Required assertion |
| --- | --- |
| Codec unit | minimum/typical/boundary payloads decode to the expected immutable value |
| Binary round trip | `encode(decode(bytes))` is byte-identical, including NaN payload bits |
| Negative codec | truncation, invalid count/id/enum/version, and allocation limits fail at the exact field |
| Link/validate | ordering, nesting, references, and illegal placement are accepted/rejected explicitly |
| Runtime unit | state reads/writes, dependencies, time, and actions have deterministic effects |
| Render fixture | a document isolating the operation produces a reviewed image |
| Composition behaviour | recomposition, measurement, and input semantics are asserted where applicable |
| Wasm smoke | the same fixture runs in a real headless browser, with console errors treated as failures — [`scripts/wasm-smoke`](../../scripts/wasm-smoke/smoke.mjs), over the `wasmPlayerTestDist` bundle on the Linux CI lane |

Fixtures should be generated by a JVM-only AndroidX `remote-core` fixture builder where public writer
APIs exist, then committed as tiny `.rc` binaries plus reviewed diagnostic JSON and metadata. Expected
behaviour and reference pixels come from the AndroidX Java player. Hand-crafted byte fixtures cover
malformed input and exact bit patterns, but are checked against AndroidX reads before becoming
conformance inputs. Never generate expected bytes with the codec under test or derive field layouts
from the TypeScript player.

Use three comparison modes:

- Exact structural comparison for decoded operations, linked trees, state, and semantics.
- Exact pixels for deliberately controlled primitives with bundled fonts and fixed density.
- Perceptual/tolerance comparison for antialiasing, system-font, and backend-sensitive output. The
  tolerance is declared per fixture and may not grow automatically.

For each cluster, render its catalog through:

1. the existing Android/View or embedded reference lane as applicable;
2. the existing JVM embedded player;
3. the new CMP desktop target;
4. the new CMP Wasm target in Chromium, with periodic Firefox/Safari coverage.

Differences must be classified as protocol, interpreter, Compose/Skia backend, or accepted platform
parity. Store that classification next to the fixture rather than normalising a bad baseline.

Add fuzz/property testing for the wire reader and expression/path/pattern engines. Feed arbitrary
bytes with strict memory/depth/time limits; the invariant is a parsed result or a structured error,
never a hang, browser crash, or unbounded allocation.

## Delivery gates

Do not measure progress as “number of classes ported.” A cluster is complete only when:

- all of its manifest rows are implemented or explicitly capability-gated;
- codec and interpreter dispatch are exhaustive;
- common desktop tests and Wasm browser tests pass;
- its focused render catalog has reference comparisons;
- the public support matrix is regenerated and contains no unreviewed downgrade;
- bundle size and first-frame time stay within a recorded budget.

### Browser comparison

Test the same bytes and viewport on both players. Check render failures separately from pixel
drift. Check the [CI workflow](../../.github/workflows/ci.yml) for browser test coverage,
the [smoke tests](../../scripts/wasm-smoke/) for host behavior and the
[Wasm build](../../rc-player/wasm/build.gradle.kts) for distribution limits.

The [original replacement evidence](https://github.com/yschimke/rc-players/blob/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53/docs/design/RC_CMP_WASM_PLAYER.md#replacement-gate-evidence)
includes the measurements and tradeoffs behind those checks.
