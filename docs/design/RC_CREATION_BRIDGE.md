# Creation in rc-players, and the host bridge

**Status: published, experimental.** This note records the design of the creation fork (`third_party/remote-creation-*`),
`rc-creation/` and `rc-player/embedded/`, what it was measured against, and what comes next. It
follows the measurements in yschimke/remote-m3-catalog#133.

## Decision

Remote content should be written once and run in two modes:

- **Document mode**: produce a self-contained `.rc` for another process.
- **Live mode**: feed an `RcComposePlayer` in the same process. Use cases are an editor canvas, a
  preview pane, or an app that renders its own remote UI.

The writer and the player both know which mode they are in, so they can bridge intelligently. Live
mode does not invent a second representation. **The document stays canonical in both modes.** What
changes is the route a host-owned value takes to the screen.

To make that a single change instead of a cross-repository dance, creation moves here, beside the
player. It is split in two: one fork, in modules that mirror AndroidX's, plus a layer of
rc-players' own.

| Module | Package | Contents |
| --- | --- | --- |
| `:rc-creation-writer` | `ee.schimke.composeai.rccreation.common` | **Fork.** `RemoteWriter` and the common byte writer. |
| `:rc-creation-expression` | `ee.schimke.composeai.rccreation.compose` (`state`, and the parts of `capture`, `layout` and `text` AndroidX keeps there) | **Fork.** AndroidX `remote-creation-expression`: remote state types, expressions, the creation state. |
| `:rc-creation-compose` | `ee.schimke.composeai.rccreation.compose` | **Fork.** AndroidX `remote-creation-compose`: `@RemoteComposable` creation, with marked local patches only ([PROVENANCE](../../third_party/remote-creation-compose/PROVENANCE.md)). |
| `:rc-creation-compose-ui` | `ee.schimke.composeai.rccreation.compose` | **Fork.** Its Compose UI side: conversions from `Color`, `TextStyle`, `ImageBitmap` and the rest, and captures of content that uses Compose UI. The other creation modules have no Compose UI. |
| `:rc-creation-foundation` | `ee.schimke.composeai.rccreation.foundation` | **Fork.** AndroidX Remote Compose `foundation`. |
| `:rc-creation-bridge` | `ee.schimke.composeai.rccreation.bridge` | **Layer.** rc-players' own creation API: the host bridge contract and explicit component ids. |
| `:rc-player-embedded` | `ee.schimke.composeai.rcplayer.embedded` | **Layer.** `RcLiveBridge` and `RcEmbeddedPlayer`; the only module that knows both creation and the player. |

### Why the fork is in rc-players' package

The fork is AndroidX's creation source, module for module, in the package
`ee.schimke.composeai.rccreation`: `androidx.compose.remote.creation.compose` became
`ee.schimke.composeai.rccreation.compose`, `androidx.compose.remote.foundation` became
`ee.schimke.composeai.rccreation.foundation`, and the writer is
`ee.schimke.composeai.rccreation.common`. It is published as `rc-creation-writer`,
`rc-creation-expression`, `rc-creation-compose` and `rc-creation-foundation`, declares none of
AndroidX's classes or Gradle capabilities, and can be in one app with AndroidX's own artifacts.
`:rc-creation-coexistence-check` holds it to that on every build: one source set compiled against
both libraries on Android and on the JVM, and a comparison of their class files.

This reverses the first decision, which kept one fork in AndroidX's own package so that the same
source compiled against the fork in a CMP host and against AndroidX on a device. Three things
changed since it was made.

- **AndroidX is multiplatform in that package now, for the JVM and Android**
  (`remote-creation-compose` since `1be9a9fed`, with the state types in `remote-creation-expression`
  since `91c532558`). While the fork shared the package, its classes collided with AndroidX's only
  on Android, where AndroidX published. With AndroidX on the JVM as well, a desktop tool or a server
  that had the fork and anything depending on AndroidX's artifacts would have loaded two sets of the
  same class names. The collision would have spread to the target the fork is used on most.
- **"The same source compiles against both" held only at an alpha cut.** The fork tracks
  androidx-main, ahead of the releases, so that API changes are exercised here before they ship. In
  between, source written against the fork used names the released AndroidX did not have yet:
  `:rc-widget-creation` already needed an `expect`/`actual` (`RcCreationCompat`) to compile against
  the fork off Android and alpha23 on it. The promise the shared package was kept for was only
  intermittently true.
- **The capability conflict kept the fork off Android wherever AndroidX was present.** To stop
  duplicate classes at dex time, the fork declared AndroidX's Gradle capabilities on Android, so
  Gradle refused the pair. Any app with a launcher widget, Glance Wear or Wear `remote-material3`
  has AndroidX's creation on its classpath, so in exactly the apps that capture on a device, the
  CMP creation API and everything built on it (`rc-creation-bridge`, `rc-player-embedded`) could not
  be used at all. Every module in between needed a `capabilitiesResolution` rule that picked a
  side.

The owners' projects (Livery, Cadence, Home Assistant) take creation from here on every target, so
the move was made before they migrated, and they migrate once:
[`docs/MIGRATING_CREATION.md`](../MIGRATING_CREATION.md).

What it costs:

- **Component libraries written against AndroidX do not run on the CMP API.** Wear
  `remote-material3`, and any library compiled against `androidx.compose.remote.creation.compose`,
  takes AndroidX's `RemoteModifier`, `RemoteColor` and `@RemoteComposable`; those are different
  types from rc-players' of the same simple names. Such a library is used with AndroidX's creation
  on Android, or its source is built a second time against `rc-creation-compose` (a package rewrite,
  as far as the API it uses exists on both sides).
- **Code that must compose with AndroidX-only libraries needs an AndroidX binding.** The widget
  lane is the case in this repository: `:rc-widget-creation` is the CMP binding on every target, and
  `:rc-widget-creation-androidx` is the same helpers generated against AndroidX's API for
  `:rc-widget-launcher` and `:rc-widget-wear` ([RC_WIDGETS.md](RC_WIDGETS.md)). A library that wants
  to serve both does the same.
- **Exported code names one of the two.** `toRemoteComposeKotlin` writes rc-players' imports by
  default and AndroidX's on request (`RcKotlinOptions.creationApi`); the file is otherwise the
  same.
- **A refresh from androidx-main has one more mechanical step,** the package rewrite, which
  `diff-upstream.sh` applies to upstream's side before it compares, so the measured difference from
  AndroidX is what it was.

What did not change: the fork is still AndroidX's source with a short, marked list of differences,
laid out as upstream's modules and files, and still converging on it. Structural work goes in the
layer, `ee.schimke.composeai.rccreation.bridge`. When the layer needs something only the fork's
internals can give (a capture seam, an id reset, an applier hook), the fork gets a small marked
patch that is generic enough to offer upstream. AndroidX still has no iOS, macOS or Wasm target, so
the fork is still needed. [RC_CREATION_UPSTREAM.md](RC_CREATION_UPSTREAM.md) records what the
differences are, the plan and its state, and the feedback for AndroidX.

Creation does not depend on the player, and the player does not depend on creation.

Targets are the player's own: JVM, Android, iOS, macOS and Wasm. The creation modules without Compose
UI, this layer included, and the modules that read, edit and stream documents also build for native
Linux (x64 and arm64), where a server can create and edit documents without a JVM. The port's legacy JVM writer
(`vendor/remote-core`, about 340 Java files) and its AndroidX `remote-creation` Android integration
are not carried. Every target, Android included, captures through the common `RemoteWriter`.
`remote-material3` stays in remote-m3-catalog; it is that repository's component catalog, and it
would consume these modules.

## The contract: names

Each creation-side declaration already has a player-side input with the same name:

| Creation declares | Document mode | Live mode | Player input it reaches |
| --- | --- | --- | --- |
| `bridge.float/argb/text/boolean(name) { value }` | named variable, default = value read during composition | same named variable; later values go to the player directly | `namedValues: SnapshotStateMap` |
| `bridge.action(name) { handler }` | `hostAction(name)` | same, and `handler` runs | `onEvent` → `HostNamedAction` |
| `bridge.HostContent(name, modifier, fallback) { content }` | `fallback` (remote content) | a `LAYOUT_CUSTOM` slot drawing `content` (real Compose) | `customComponents` |

`HostContent`, and `color` for a Compose UI `Color`, are extensions in `rc-player-embedded`: a bridge
that draws Compose UI is an `RcUiHostBridge`, and any other writes the fallback.

`RcHostBridge` is the interface. `RcDocumentBridge` (the default for `LocalRcHostBridge`) is
document mode, and `RcLiveBridge` is live mode.

Every declaration is `@Composable` and lasts as long as its call is in the composition. In live mode
a declaration registers when it enters and is removed when it leaves, so content that stops declaring
a name (an editor deleting a node) leaves no reader, handler or host content behind.

The bridging is "intelligent" in one specific way. In live mode a bridged value is read **without
snapshot observation** inside the remote composition. A host-side change therefore never
recomposes the remote content or rebuilds the document. A `snapshotFlow` carries it into the
player's named values, so the player keeps scroll, animation and touch state. In document mode the
same call is an observed read, so a change recaptures, which is what a document needs.

Structure and data take different routes in live mode:

```
host state ──(bridged value)──────────────────────────────► player namedValues
          └─(read by remote content)─► recompose ─► render ─► RcDocument ─► player
```

`HostContent` is the one place where the two modes write different documents. It is deliberate and
local. It lets an editor put a real Compose stand-in exactly where an unsupported remote component
would go, inside an otherwise real document, instead of choosing between a fully real surface and a
fully faked one.

## Why the document stays canonical

A separate live representation (handing the player a pre-linked tree, say) was considered and
rejected. Measured on a 37-op screen (remote-m3-catalog#133):

| Step | Time |
| --- | --- |
| decode | 10–30 µs |
| recompose + render in a live session | 0.3–0.55 ms |
| fresh capture | 0.7–3 ms |

Skipping the bytes saves 1–3%. The win is the live session (no fresh composition per edit) and the
bridge (no document at all for value edits). A typed writer emitting `RcOperation`s directly is
still worth doing, because it would retire the second encoder. It is a cleanup, not a speed-up.

## What the tests prove

`RcEmbeddedPlayerTest` (JVM, Skiko UI test) covers the bridge and the session's lifecycle, including:

- **`aBridgedValueReachesThePlayerWithoutANewDocument`**: a host colour change shows in the
  player's pixels, and exactly one document was ever produced.
- **`aStructuralEditProducesANewDocument`**: editing what the remote content reads produces a new
  document, equal to a fresh capture of the same content.
- **`liveAndDocumentModesWriteTheSameDocument`**: the live document equals
  `captureCommonRemoteDocument` with the default document bridge.
- **`aBridgedActionCallsItsHandler`**: a click in the player runs the Kotlin handler.
- **`hostContentIsRealComposeLaidOutByTheRemoteTree`**: Compose UI is drawn in a remote-laid-out
  slot and updates without a new document.
- **`aFailingDesignIsReportedAndRecoversOnTheNextEdit`**: a design that throws is reported once, the
  last good document stays up, and the next `key` recovers.
- **`contentCapturingAHostValueFollowsItsKey`**: content capturing a plain host value is recomposed
  when its `key` changes.

`RcEmbeddedPlayerRecompositionTest` covers every kind of recomposition the session follows, after
AndroidX's `CaptureRemoteDocumentRecompositionTest` for the streaming capture. Each new document is
compared with a fresh capture of the same content, and renders are counted by a `RemoteCanvas` draw
lambda, because comparing documents would hide a render that changed nothing:

| Recomposition | Expected |
| --- | --- |
| A state read in composition | a new document |
| A state an effect in the remote content writes | a new document per change |
| A flow collected in the remote content (no manual apply notification) | a new document |
| A state read only while rendering (a `RemoteCanvas` draw lambda) | a new document |
| A write nothing reads | no render |
| A recomposition that applies nothing | no render, no document |
| Writes applied in one snapshot | one document |
| Keyed children moved or removed | a document equal to a fresh capture |
| An edit beside `remember`ed state | the state survives (one composition, not a capture per edit) |
| The host recomposing for its own reasons, same content and key | nothing inside recomposes |

The fork, `rc-creation-bridge` and `rc-player-embedded` compile for JVM, Wasm and Android. The Apple
targets are declared but not built here, because they need a macOS host.

**In a real host.** remote-m3-catalog's Browser Preview runs on `RcEmbeddedPlayer` behind
`-PrcPlayersDir` (yschimke/remote-m3-catalog#133). Its existing UI suite passes as it does on the
capture path: 25 of 26, and the remaining one fails the same way on both, for a font absent from the
checkout. That covers every golden widget design in every host shape, icons, backgrounds, edits,
failures and clocks, and every published Remote Material 3 component recording. That run was made
while the fork was in AndroidX's package, when the published `remote-material3` binary linked
against it unchanged; since the move to `ee.schimke.composeai.rccreation` a component library is
built from source against `rc-creation-compose` instead.

## How the live session has to run

The UI builder integration settled four things the unit tests alone did not:

- **Off the host, on its own clock.** The first version composed the remote content as a child of
  the host composition. A design that throws would then take the host down. The second used its own
  `Recomposer` on the host's frame clock, which made a loop: every snapshot change (the player's own
  frame time included) had the remote recomposer ask the host for a frame, which advanced the
  player, which changed a snapshot again. The pane never idled. Now the session runs as the one-shot
  capture does: its own recomposer, single-threaded dispatcher and immediate frame clock, with
  results handed back to the host's dispatcher. Snapshot state is what crosses the boundary, and
  `RcLiveBridge` keeps its maps in snapshot state for that reason.
- **An explicit `key`.** A composable lambda keeps its identity across recompositions and updates
  its body in place. That update invalidates the scopes that invoked it only within its own
  composition, so it never reaches the remote one. The host passes what the content describes (an
  editor, its document) as `key`, and the remote content recomposes when that changes.
- **"Rendered" is "composed", not "changed".** An edit that changes no remote node applies nothing,
  so the applier never asks for a render. `onRendered` is a `SideEffect` at the top of the remote
  composition, so it fires once the latest content is composed whether or not a document changed.
  Hosts that report readiness per edit need exactly that.
- **A bridge per session, frozen on the way out.** A failed edit leaves the last good document up,
  and that document still plays through its session's bridge. Each session declares into its own
  bridge, and the player plays through the bridge of the session whose document is on screen. A
  session's bridge is frozen before the session is disposed, so its values, handlers and host
  content outlive it until a replacement session has rendered.
- **Key and content as one state.** The host updates a composable lambda's body in place, so the
  remote composition can run a new edit's content before it sees the new key. Key and content are
  handed over together, and a failure is pinned to the key the session composed.
- **Recompose like Compose UI, render only on change.** There is no throttle: the session follows
  every change as an ordinary composition would. It renders when an apply changed the tree, or when
  a state the last render read changed (a `RemoteCanvas` draw lambda runs at render time, so a state
  read only there applies nothing); upstream's streaming capture decides the same way. A
  recomposition that applies nothing renders nothing.
- **The recomposer runs before the content is set.** Content composed while the recomposer was not
  yet running was composed again as soon as it started, and rendered twice.
- **Dispose quietly.** Disposing the session clears the tree, which the applier reports as a change.
  The change hook is detached first, or a dead session would replace the last good document with an
  empty one.

## Explicit component ids and player geometry

`RemoteModifier.componentId(id)` (a fork patch) asks for a component id instead of a positional
one. `RcComponentIds` (`:rc-creation-bridge`) hands out stable ids per host key, and
`LocalRcComponentCoordinates` (`:rc-player-compose`) reports each laid-out component's
`LayoutCoordinates` by id. Together, a host can say where each of its own nodes was drawn.

`RcComponentIds` is deliberately not snapshot state: a widget's content and background are two
remote compositions composing concurrently in their own snapshots, and snapshot maps let both hand
out the same first id.

remote-m3-catalog's Visual Editor uses this (behind `-PrcPlayersDir`) to run its authoring surface
on the real recording, played, instead of Compose UI stand-ins: every authored node of the golden
designs gets bounds from the player, nested as the design nests them.

## Custom visibility animations

remote-core alpha22 lets a component's `AnimationSpec` name a float function to draw its enter or
exit with: the player binds the function's six parameters to progress, width, height, x, y and the
component's id, and runs it in place of drawing the component. The function can draw the component
directly (`DrawContent`) or render it into a component offscreen buffer (`BitmapData` with
`ENCODING_COMPONENT_OFFSCREEN_BUFFER`, filled by `DrawToBitmap` with `MODE_COMPONENT_ID`) and draw
that, through a shader for instance.

AndroidX authors these only below Compose: `RemoteComposeWriter.createFloatFunction`,
`createOffscreenBitmap` and `drawComponentToBitmap`, and the `RcScope.defineVisibilityAnimation`
DSL. `remote-creation-compose` can name a function (`RemoteEnterTransition.Custom(functionId)`,
library-group restricted) but has no way to define one. So the layers split the same way here:

- **The fork's writer** carries AndroidX's writer methods under their names:
  `RemoteWriter.createOffscreenBitmap(componentId = 0)`, `drawComponentToBitmap(componentId,
  bitmapId)` / `drawComponentToBitmap(bitmapId)`, `createFloatFunction(args)` /
  `endFloatFunction()`, and `callFloatFunction(id, args)`. Each writes AndroidX's bytes
  (`AndroidxVisibilityAnimationBytesTest` compares them with alpha22's own writer).
- **The fork's Compose layer** gains nothing: AndroidX has no Compose API for it to mirror.
- **This module** carries the convenience: `RemoteWriter.defineVisibilityAnimation { component,
  progress, width, height, x, y -> }`, as the DSL's, and `rcCustomEnterTransition(id)` /
  `rcCustomExitTransition(id)` for `animateEnterExit`, `sharedElement` or `animationSpec`.

A host defines its animations on the writer, then captures content into the same writer with
`captureCommonRemoteDocumentInto`; the content names them by the ids the definitions returned. A
`RemoteDocumentSession` renders each frame into a fresh writer: define the same animations first on
each, and they get the same ids each time.

Two things differ from a plain AndroidX writer:

- **The definition goes ahead of the root whole.** `defineVisibilityAnimation` writes it in a
  global section (`RemoteWriter.beginGlobal`), wherever it is called from: a function defined among
  a component's operations is not one a player keeps. A player evaluates a function body's
  expressions and data only when it runs the function, with its parameters bound, so they stay
  inside it, in order, as AndroidX writes them. Nothing the body declares is reused after it: the
  writer's dedup caches go back to what they held before.
- **A document that draws to a bitmap declares AndroidX's profile.** remote-core reads
  `DrawToBitmap` only under the AndroidX or widgets profile, and stops at it under any other
  ("Unknown operation encountered 190"). Upstream's writer refuses the operation under such a
  profile, and so does the fork's when it is made for a `Profile`; one made from a size alone
  (`RemoteDocumentWriter(width, height, …)`, which is how a host that defines its animations on
  the writer makes it) adds `PROFILE_ANDROIDX` to the header itself, as it adds the experimental
  profile for custom components. This also fixes `RemoteCanvas.drawToOffscreenBitmap`,
  whose documents AndroidX could not read before.

## Bugs found on the way

- **Custom component ids.** The port's `RemoteDocumentWriter.startCustom` wrote its content section
  with the custom layout's own component id. Upstream's `addContentStart` allocates a fresh one. The
  result was two components with one id, which the player rejects ("Duplicate layout component id").
  It is fixed here, and in remote-m3-catalog's `vendor/remote-write-core` (yschimke/remote-m3-catalog#133).
- **Component ids drift in a live composition.** `RemoteComposeNode` allocates render ids from a
  counter that was never reset, so every re-render renumbered every component.
  `RemoteDocumentSession` resets it per render. Ids are still positional, so an insertion renumbers
  later siblings. Anything keyed on ids across structural edits needs explicit ids; see below.

## Publishing and stability

All six modules publish with the player, under the same version and BOM.

- **The fork** (`rc-creation-writer`, `rc-creation-expression`, `rc-creation-compose`,
  `rc-creation-foundation`) is
  `explicitApi()` and ABI-dumped like the player. Its surface is AndroidX's, so it follows AndroidX's
  stability; the dumps make a refresh's changes reviewable rather than gating them.
- **The layer** (`rc-creation-bridge`, `rc-player-embedded`) is ABI-dumped and
  `@ExperimentalRcCreationApi`: callers opt in, and its shape may change between minor releases.
  The player's geometry hook (`LocalRcComponentCoordinates`) is `@ExperimentalRcPlayerApi` in
  `rc-player-compose` for the same reason.
- **Beside AndroidX.** The fork is in its own package and declares no capability of AndroidX's, so
  a consumer can resolve both. Before the move it shared AndroidX's class names and declared AndroidX's
  capabilities on Android so that Gradle would refuse the pair
  (yschimke/wear-m3-catalog#652 is the precedent for how badly a silent duplicate FQN fails);
  `verifyNoSharedClasses` in `:rc-creation-coexistence-check` now checks that there is nothing to
  refuse.
- **The old coordinates stop.** `third-party-remote-creation-writer` and
  `third-party-remote-creation-compose` are not published from this version on, with no relocation
  POM and no stub: their last release keeps working, in AndroidX's package, and
  [`docs/MIGRATING_CREATION.md`](../MIGRATING_CREATION.md) is the way forward.

## What comes next

1. **Bump this repository's AndroidX lane** to `alpha21`/`alpha13`; the fork is already on
   androidx-main `51b1c49d7` (see PROVENANCE).
2. **remote-m3-catalog takes creation from here.** It deletes `vendor/remote-write-core`,
   `remote-creation-compose`, `remote-foundation` and `remote-core`, and takes these artifacts from the
   BOM, so the writer and player become one version, not a pinned pair.
3. ~~**Player state across structural edits.**~~ Done: live mode plays an `RcLiveDocument`, and each
   edit reaches it as the changeset from the document before, as a stream's do
   ([RC_STREAM.md](RC_STREAM.md), "Keep the player's state"). What an action set, an animation under
   way and scroll survive an edit that leaves their declaration alone.
4. **The rest of the bridge.** Images (`bridge.image(name) { ImageBitmap }`): live mode hands the
   bitmap to the player without a PNG encode/decode, which, unlike text decode, is real cost. Also
   ints and float lists, and two-way values (the player's `HostNamedAction` value feeding host
   state).
5. **UI builder.** Behind `-PrcPlayersDir`, remote-m3-catalog's Browser Preview and Visual Editor
   surface both run on `RcEmbeddedPlayer` (yschimke/remote-m3-catalog#133). The editor surface still
   lacks text baselines, semantic actions, empty-slot placeholders and horizontal unrolling.
