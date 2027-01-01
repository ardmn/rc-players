# Design guides

Choose a task below. For published artifacts, dependencies and supported hosts, start with the
[repository README](../../README.md). For the creation API migration, see the
[migration guide](../MIGRATING_CREATION.md).

## Documents and live updates

| Task | Start here | Related guides |
| --- | --- | --- |
| Create a document and connect host actions | [Creation bridge](RC_CREATION_BRIDGE.md) | [Input controls](RC_INPUT_COMPONENTS.md), [composition](RC_COMPOSITION.md) |
| Use rc-players' particles, meshes and shaders from AndroidX's creation library | [One core, two bindings](RC_CREATION_BINDINGS.md) | [Moving between the libraries](../MIGRATING_CREATION.md) |
| Inspect or edit bytes | [Structural diff](RC_STRUCTURAL_DIFF.md) | [Version quirks](VERSION_QUIRKS.md), [schema generation](RC_CODEGEN.md) |
| Update an already displayed document | [Changesets and ID remapping](RC_CHANGESETS.md) | [Transitions between versions](RC_VERSION_TRANSITIONS.md) |
| Deliver updates over a connection | [Stream protocol and recovery](RC_STREAM.md) | [Chat example](RC_STREAM_CHAT.md), [recording and seeking](RC_STREAM_RECORDING.md) |
| Play a host's JSON, protobuf or XML (experiment) | [Structured data operations](RC_STRUCTURED_DATA.md) | [Creation bridge](RC_CREATION_BRIDGE.md) |
| Write times and numbers in the reader's language (experiment) | [Localised text](RC_LOCALISED_TEXT.md) | [Vendor operations](RC_OEM_EXTENSIONS.md) |
| Graph a host's readings as they come (experiment) | [Time series](RC_TIME_SERIES.md) | [A vendor's operations](RC_OEM_EXTENSIONS.md), [streams](RC_STREAM.md) |
| Host a widget | [Widgets](RC_WIDGETS.md) | [Older Android](WIDGET_COMPAT.md), [launcher creation APIs](LAUNCHER_EITHER_API.md), [Wear sessions](RC_WEAR_WIDGET_SESSIONS.md) |

## Players and hosts

- **Compose** — [player architecture and Wasm](RC_CMP_WASM_PLAYER.md),
  [browser embed API](RC_PLAYER_EMBED.md), [ahead-of-time compilation](RC_AOT_PLAYER.md),
  [3D extension](RC_3D_EXTENSION.md).
- **Text** — [font resolution](RC_PLAYER_TYPEFACES.md) and [text metrics](RC_TEXT_METRICS.md).
- **Swift hosts** — [using the Compose player](RC_PLAYER_SWIFT.md),
  [creating documents](RC_SWIFT_CREATION.md), [Apple components](RC_SWIFT_APPLE_UI.md).
- **Native Apple** — [UIKit architecture](RC_NATIVE_UIKIT_PLAYER.md),
  [distribution and compatibility](RC_NATIVE_UIKIT_DISTRIBUTION.md),
  [macOS app](RC_MACOS_PLAYER_APP.md), [Swift command-line renderer](RC_SWIFT_RENDER.md).
- **Rust** — [headless GPUI renderer](RC_GPUI_RENDER.md).

## Testing and performance

- For a failing specification check, [run the corpus and interpret the result](RC_CONFORMANCE.md).
  For a new implementation, [add a player](RC_CONFORMANCE_NEW_PLAYER.md).
  To gate on known failures or run it from another project, see [the suite](RC_CONFORMANCE_SUITE.md).
  For visual comparison on real catalog documents, use the [catalog corpus](RC_CATALOG_CORPUS_LANE.md).
- For cost between frames, use [idle benchmarks](RC_IDLE_BENCHMARKS.md).
  For time inside a frame, use [CMP profiling](RC_PLAYER_PROFILING.md) or
  [Apple benchmarks](APPLE_PLAYER_BENCHMARKS.md).

## Plans, reviews and upstream evidence

These documents record decisions and open questions at a point in time. Check the relevant
implementation and current test results before using a plan as a support claim.

| Area | Records |
| --- | --- |
| Player coverage | [Apple operation plan](RC_CMP_APPLE_OPERATION_PLAN.md), [additional conformance targets](RC_CONFORMANCE_PLATFORMS.md), [UIKit verification](RC_NATIVE_UIKIT_PLAYER_PLAN.md) |
| Upstream | [Creation fork](RC_CREATION_UPSTREAM.md), [embedded player review](RC_CMP_UPSTREAM_REVIEW_2026_10.md), [Skiko mesh proposal](SKIKO_MESH_PROPOSAL.md) |
| Findings | [Corpus disputes](RC_CONFORMANCE_PUSHBACK.md) and [machine-readable notes](conformance-pushback.json), [native Swift review](RC_NATIVE_UIKIT_SWIFT_REVIEW.md) |
