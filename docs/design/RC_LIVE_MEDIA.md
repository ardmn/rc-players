# Live media: cameras and videos in a document

**Status: experimental, not published** (`@ExperimentalRcLiveMedia`).

A document can hold a picture, or name one the host replaces. A camera shown that way is a new
bitmap each time, set from outside, and an app that receives video has to choose between that and
drawing the card itself. This extension gives a document a place for a camera, a video or any other
moving picture of the host's. The document names it and draws over and around it; the app decodes it.

It is a [vendor's extension](RC_OEM_EXTENSIONS.md), and one sample shows all of it:
[`LiveMedia.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/LiveMedia.kt).

![The sample while it connects, playing, paused, and in a player without the extension](../../renders/live-media/doorbell.png)

*The sample while it connects, playing, paused by a tap, and in a player without the extension.*

## In a document

```kotlin
val play = remember { MutableRemoteBoolean(true) }
val camera = rememberRemoteMedia("camera.front_door".rs, play)

RemoteMediaPicture(camera, RemoteModifier.fillMaxSize()) { DoorStill() }
RemoteText(camera.isStatus(RcMediaStatus.Playing).select("Live".rs, "Connecting".rs))
RemoteText("Pause".rs, RemoteModifier.clickable(valueChangeAction(play, !play)))
```

- **The source is a name.** What it means is the host's to say: an entity's id, a talk's, a level
  meter's. It is text of the document's, so a host can set it like any other.
- **The still is ordinary content**, laid out under the video. It is seen until there is a picture,
  when the source is lost, and in a player that can't play it. No fallback of the extension's own is
  needed for that.
- **Playing is a boolean of the document's.** A pause button is an ordinary action on it, and the
  player keeps it as it keeps any state, also from one version of a stream to the next.
- **The status and the picture's age are integers**, to choose text by, or show and hide things. The
  age counts on when a source is lost, so a card can say when the camera was last seen.

`drawMedia` draws the picture in a canvas of the document's own, clipped or transformed as anything
in it is, at the paint's opacity.

## In an app

```kotlin
val players = RcMediaPlayers(scope) { source, onPicture -> /* decode, and hand over pictures */ }
RcComposePlayer(document, RcPlayerExtensions(RcMediaExtension(players)))
```

An app keeps one `RcMediaPlayers` for all the documents it shows. It plays a source once however many
of them show it, for five seconds after the last one goes, and tries a lost one again after thirty.
Pictures that come faster than they are shown are dropped.

A new picture redraws the canvas it is in. It doesn't compose or lay out the document, which happens
only when the status or the age, in whole seconds, changes and the document reads it.

**A document is from outside.** The provider decides what a name may play. It shouldn't open an
address because a document has it, and a camera the reader may not see should be refused with
`RcMediaUnavailableException`.

## The operations

Vendor `0x5953`, which the other experiments here share.

| Opcode | Operation | Fields |
| --- | --- | --- |
| `0x50` | `MediaSource` | declares the integer `mediaId`, its status; `sourceId`, a text; `playId`, a boolean |
| `0x51` | `MediaAge` | declares the integer `ageId`; `mediaId` |
| `0x52` | `DrawMedia` | `mediaId`; `scale`, AndroidX's `ImageScaling` |

| Status | | |
| --- | --- | --- |
| 0 | None | No source is named, or the player has no extension |
| 1 | Connecting | It is to play, and has no picture yet |
| 2 | Playing | |
| 3 | Paused | The document's boolean is false; its last picture stays |
| 4 | Failed | Lost, or no picture came in 20 seconds. The still shows, as an old picture would pass for what a camera sees now |
| 5 | Ended | Its last picture stays |
| 6 | Unavailable | The host has nothing by that name |

## What it doesn't do

- **Notice what is off screen.** A source plays from when it is first drawn until its document
  leaves composition. In a lazy list that is when its card scrolls away; in one long document it is
  not. The part visibility extension's placement hook is what this will use.
- **Give video a surface of its own.** Each picture is drawn on the canvas, as an `ImageBitmap`. A
  decoder that only renders to a surface, protected video included, needs a custom component.
- **Sound, seeking and length.** A document can't ask for any of them. Pausing stops the provider,
  which has to remember where a video was if it is to go on from there.
- **Keep a paused picture across versions.** A streamed document that changes more than five seconds
  after it was paused shows its still.
- **Other players.** Swift, Rust and TypeScript players show the still.
