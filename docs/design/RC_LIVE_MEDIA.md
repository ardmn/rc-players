# Live media: cameras and videos in a document

**Status: experimental** (`@ExperimentalRcLiveMedia`), so its API can change in any release.

A document can hold a picture, or name one the host replaces. A camera shown that way is a new
bitmap each time, set from outside, and an app that receives video has to choose between that and
drawing the card itself. This extension gives a document a place for a camera, a video or any other
moving picture of the host's. The document names it and draws over and around it; the app decodes it.

It is a [vendor's extension](RC_OEM_EXTENSIONS.md), and a sample shows it in
one file:
[`LiveMedia.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/LiveMedia.kt).

![The sample while it connects, playing, paused, and in a player without the extension](../../renders/live-media/doorbell.png)

*The sample while it connects, playing, paused by a tap, and in a player without the extension.*

## Adding it

Published from 5.0.0, and in `rc-players-bom`. A document's creator needs the first and the app that
plays it the second; both bring `rc-live-media`, the operations alone:

```kotlin
implementation("ee.schimke.composeai:rc-live-media-creation:<version>")
implementation("ee.schimke.composeai:rc-live-media-compose:<version>")
```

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
  needed for that. For an app that has no player with the extension but can set pictures itself, there
  is [an edit](RC_EXTENSION_LOWERING.md#live-media).
- **Playing is a boolean of the document's.** A pause button is an ordinary action on it, and the
  player keeps it as it keeps any state, also from one version of a stream to the next.
- **The status and the picture's age are integers**, to choose text by, or show and hide things. The
  age counts on when a source is lost, so a card can say when the camera was last seen.

`drawMedia` draws the picture in a canvas of the document's own, clipped or transformed as anything
in it is, at the paint's opacity.

## Controls of the document's own

A document can draw its own buttons and seek bar, over the player's commands. They are Media3's:
[`Player.Command`](https://developer.android.com/reference/androidx/media3/common/Player.Command),
number for number, and a button has what the button states of `media3-ui-compose` have, whether it is
enabled and what a click does.

```kotlin
val player = rememberRemoteMediaControls(video)

RemoteText(
  player.showPlay.select("Play".rs, "Pause".rs),
  RemoteModifier.clickable(player.playPause.onClick),
  color = player.playPause.isEnabled.select(Color.White.rc, dimmed),
)
RemoteText("Half way".rs, RemoteModifier.clickable(player.seekTo(player.durationSeconds / 2f.rf)))
```

![A card with a dimmed Previous button, other buttons and a seek bar](../../renders/live-media/controls.png)

*The [`MediaControls`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/MediaControls.kt)
sample, after its bar was dragged. The player has nothing before this video, so Previous is dimmed.*

- **Ready-made:** play/pause, previous, next, seek back, seek forward, mute, shuffle and repeat, each
  a `RemoteMediaButton`, with position, duration, buffered position, speed, volume, title and artist.
  What a document doesn't use isn't written into it.
- **Any command:** `isEnabled(command)` and `command(command, value)` give the two halves of a button
  for the rest, with a value the document works out: a speed, a volume, a position.
- **A command that isn't available does nothing,** whatever the document shows. The player checks when
  the action runs, so an author can't get this wrong and a document can't get round it. Values are
  checked too: a seek stays within the item, a volume within 0 and 1.
- **A play button does what Media3's does:** it prepares an idle player, starts again one that has
  ended, and tries again one that failed.
- **A camera has play/pause as well.** A provider that only shows pictures has no other command.
  Pausing it cancels the provider.

These work the host's one player, for every document that shows the source. The `play` boolean above is
the document's alone. While it is false, all the controls are off.

### An app's own commands and state

An app can have commands Media3 doesn't, such as "like", and things of its own to tell a card, such as
whether this is liked. Both go by names the card and the app agree on:

```kotlin
val like = remember { player.customButton("like", mapOf("from" to "card".rs)) }
val liked = remember { player.customBoolean("liked") }

RemoteText(
  liked.select("Liked".rs, "Like".rs),
  RemoteModifier.clickable(like.onClick),
  color = like.isEnabled.select(Color.White.rc, dimmed),
)
```

The button is one like the others: on while the app says it takes the command, and doing nothing while
it doesn't. Its arguments are booleans, integers, floats and texts, up to 32 of them, as they are when
it is clicked. State is read with `customBoolean`, `customInt`, `customFloat` and `customString`, which
are false, 0 or empty for what the app doesn't say. A document only reads the state: it changes when the
app hands over another.

## In an app

```kotlin
val players = RcMediaPlayers(scope) { source, output -> /* decode, and output.show(picture) */ }
RcComposePlayer(document, RcPlayerExtensions(RcMediaExtension(players)))
```

An app keeps one `RcMediaPlayers` for all the documents it shows. It plays a source once however many
of them show it, for five seconds after the last one goes, and tries a lost one again after thirty.
A source stops, after the same five seconds, when what draws it is scrolled or clipped away or made
invisible, also inside one long document. Pictures that come faster than they are shown are dropped.

A new picture redraws the canvas it is in. It doesn't compose or lay out the document, which happens
only when the status or the age, in whole seconds, changes and the document reads it.

For a document's controls the provider also hands over how its player is, at each change, and gets the
commands. With Media3:

```kotlin
/** Plays what [open] makes a Media3 player for, which it releases when nothing shows it any more. */
class Media3Provider(private val open: (source: String) -> Player?) : RcMediaProvider {
  override suspend fun play(source: String, output: RcMediaOutput) {
    val player = open(source) ?: throw RcMediaUnavailableException("No $source")
    // Its pictures go to output.show(), from an ImageReader's surface say.
    fun update() = output.update(player.playback()) { command, value -> player.perform(command, value) }
    player.addListener(
      object : Player.Listener {
        override fun onEvents(player: Player, events: Player.Events) = update()
      }
    )
    try {
      update()
      awaitCancellation()
    } finally {
      player.release()
    }
  }
}

private fun Player.playback() =
  RcMediaPlayback(
    RcMediaPlaybackState.entries.first { it.wireValue == playbackState },
    playWhenReady,
    // All that a card may use. A command the player has beyond these isn't passed on.
    listOf(PlayPause, Prepare, SeekToDefaultPosition, SeekInCurrentMediaItem, SeekToPrevious)
      .plus(listOf(SeekToNext, SeekBack, SeekForward, SetSpeedAndPitch, SetVolume))
      .filterTo(mutableSetOf()) { isCommandAvailable(it.wireValue) },
    position = currentPosition.milliseconds,
    duration = duration.takeIf { it != C.TIME_UNSET }?.milliseconds,
    bufferedPosition = bufferedPosition.milliseconds,
    seekBackIncrement = seekBackIncrement.milliseconds,
    seekForwardIncrement = seekForwardIncrement.milliseconds,
    speed = playbackParameters.speed,
    volume = volume,
    title = mediaMetadata.title?.toString().orEmpty(),
    artist = mediaMetadata.artist?.toString().orEmpty(),
    hasFailed = playerError != null,
  )

private fun Player.perform(command: RcMediaCommand, value: Float) {
  when (command) {
    PlayPause -> playWhenReady = value != 0f
    Prepare -> prepare()
    SeekToDefaultPosition -> seekToDefaultPosition()
    SeekInCurrentMediaItem -> seekTo((value * 1000).toLong())
    SeekToPrevious -> seekToPrevious()
    SeekToNext -> seekToNext()
    SeekBack -> seekBack()
    SeekForward -> seekForward()
    SetSpeedAndPitch -> setPlaybackSpeed(value)
    SetVolume -> volume = value
  }
}
```

An app's own commands and state are two more parts of `RcMediaPlayback`. Media3 has them on a session:
its `SessionCommand`s and its extras. From a `MediaController`, whose listener also hears both change:

```kotlin
output.update(
  controller.playback().copy(
    // By name, so that a card gets only what is meant for it.
    customCommands =
      setOf("like").filterTo(mutableSetOf()) {
        controller.isSessionCommandAvailable(SessionCommand(it, Bundle.EMPTY))
      },
    customState =
      mapOf("liked" to RcMediaCustomValue.Boolean(controller.sessionExtras.getBoolean("liked"))),
  ),
  performCustom = { action, arguments ->
    val extras = Bundle()
    for ((key, value) in arguments) {
      when (value) {
        is RcMediaCustomValue.Boolean -> extras.putBoolean(key, value.value)
        is RcMediaCustomValue.Integer -> extras.putInt(key, value.value)
        is RcMediaCustomValue.Float -> extras.putFloat(key, value.value)
        is RcMediaCustomValue.Text -> extras.putString(key, value.value)
      }
    }
    controller.sendCustomCommand(SessionCommand(action, Bundle.EMPTY), extras)
  },
) { command, value -> controller.perform(command, value) }
```

What the arguments hold is from the document, so check them as you would any input.

`availableCommands` is what the app allows, so leave out what a card shouldn't do. Between changes the
position is counted on from the last one, and a document that shows it hears four times a second.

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
| `0x53` | `MediaCommandEnabled` | declares the boolean `enabledId`; `mediaId`; `command`, Media3's number |
| `0x54` | `MediaCommandAction` | an action: `mediaId`; `command`; `hasValue`; `value`, a float |
| `0x55` | `MediaValue` | declares `valueId`; `mediaId`; `property`, an `RcMediaProperty` |
| `0x56` | `MediaCustomCommandEnabled` | declares the boolean `enabledId`; `mediaId`; `actionId`, a text |
| `0x57` | `MediaCustomCommandAction` | an action: `mediaId`; `actionId`; a count of arguments, and for each `keyId`, a text, `type` and `valueId` |
| `0x58` | `MediaCustomState` | declares `valueId`; `mediaId`; `keyId`, a text; `type` |

A `type` is 0 for a boolean, 1 for an integer, 2 for a float and 3 for a text.

A command or property number the player doesn't know is never available, or stays empty: the document
still opens.

| Status | | |
| --- | --- | --- |
| 0 | None | No source is named, or the player has no extension |
| 1 | Connecting | It is to play, and has no picture yet |
| 2 | Playing | |
| 3 | Paused | The document's boolean is false, or the player is paused; its last picture stays |
| 4 | Failed | Lost, or no picture came in 20 seconds. The still shows, as an old picture would pass for what a camera sees now |
| 5 | Ended | Its last picture stays |
| 6 | Unavailable | The host has nothing by that name |

## What it doesn't do

- **Notice the app in the background**, or something drawn over it. The app's provider has to stop
  then.
- **Play on out of sight.** A player that has sound stops with its picture, and its controls are then
  off. An app that plays on keeps the player itself, and hands the same one over again.
- **Give video a surface of its own.** Each picture is drawn on the canvas, as an `ImageBitmap`. A
  decoder that only renders to a surface, protected video included, needs a custom component.
- **Playlists, tracks and captions.** A document can go to the next item, but can't list them, pick a
  track or add an item.
- **Remember a paused camera** that nothing has shown for five seconds: it plays when it is shown
  again. A video's place is the app's player's to keep.
- **Keep a paused picture across versions.** A streamed document that changes more than five seconds
  after it was paused shows its still.
- **Other players.** Swift, Rust and TypeScript players show the still.
