# Which parts of a document were seen

**Status: experimental** (`@ExperimentalRcPartVisibility`), so its API can change in any release. The
code is in `rc-extensions/part-visibility/`.

A host sees a document as one thing. It hears of taps, and not of what was on the screen, so a feed
in one document couldn't say which of its items were read. With this
[extension](RC_OEM_EXTENSIONS.md) a document names its parts, and the player tells the app when one
has been seen and when it leaves.

[`PartVisibility.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/PartVisibility.kt)
is a whole example in one file.

```kotlin
// In the document
RemoteBox(RemoteModifier.reportVisibility("talk", talk.id.rs)) { … }

// In the app
val visibility = rememberRcPartVisibility(setOf("talk")) { event ->
  when (event) {
    is RcPartEvent.Seen -> markRead(event.part.value)
    is RcPartEvent.Left -> log(event.part, event.shown)
  }
}
RcComposePlayer(bytes, remember(visibility) { RcPlayerExtensions(visibility) })
```

## Adding it

Published from 5.0.0, and in `rc-players-bom`. A document's creator needs the first and the app that
plays it the second; both bring `rc-part-visibility`, the operation alone:

```kotlin
implementation("ee.schimke.composeai:rc-part-visibility-creation:<version>")
implementation("ee.schimke.composeai:rc-part-visibility-compose:<version>")
```

## What counts

- A part is **seen** once `share` of its area (half) has been visible for `after` (a second) without
  a break. The document chooses both, for each part.
- It has **left** when that is no longer so: it was scrolled or clipped away, made invisible, taken
  out of the document, or the app went to the background. `shown` is the time from when it became
  visible. A part that comes back is seen again, so an app that wants each one once keeps a set.
- A share of a part larger than the window is a share of what the window can hold. A part larger than
  a smaller scrolling area it is in has no such allowance: give it a lower share.
- A component with no size is never seen, so an end-of-list marker needs a height.
- Something drawn over a part doesn't hide it, nor does an alpha of 0.

A part is its name and value, not its component. Two components with both the same (and the same
share and time) are one part, visible while either is; and a part that a new version of the document
still has goes on without a break, wherever it is now. For that, a part that is removed is given a
tenth of a second to come back before it has left.

## The app decides

`rememberRcPartVisibility` takes the names the app wants to hear of, and ignores all others. A
document from somewhere else can't report what the app didn't agree to.

Give each player its own: one that two players share takes equal parts of theirs for one.

## The operation

`RcReportVisibility`, a modifier: vendor `0x5953` (that of structured data), number `0x40`; `0x41` to
`0x4F` are kept for this extension.
[`part-visibility.json`](../../rc-extensions/part-visibility/core/part-visibility.json) is its schema
for AndroidX's generator. A player without the extension skips it and plays the document as if it
weren't there. [An edit](RC_EXTENSION_LOWERING.md) takes it out, for a player that refuses it.

## What it doesn't do

- **Tell a stream's creator.** Only the app that plays the document hears of its parts. It can pass on
  what it likes.
- **Set a value in the document**, to start an animation when a part is seen, say.
- **Follow a value that changes with nothing laid out.** The text that says which part it is gets read
  when the component moves and when the part is about to be seen. One that changes after that is
  noticed the next time the component moves.
- **Other players.** Only the Compose player runs extensions.
