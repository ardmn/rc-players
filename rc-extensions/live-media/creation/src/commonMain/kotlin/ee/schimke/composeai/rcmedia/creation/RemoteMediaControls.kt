package ee.schimke.composeai.rcmedia.creation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionAction
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionFloat
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionInt
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionString
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaArgument
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaCommandAction
import ee.schimke.composeai.rcmedia.RcMediaCommandEnabled
import ee.schimke.composeai.rcmedia.RcMediaCustomCommandAction
import ee.schimke.composeai.rcmedia.RcMediaCustomCommandEnabled
import ee.schimke.composeai.rcmedia.RcMediaCustomState
import ee.schimke.composeai.rcmedia.RcMediaCustomType
import ee.schimke.composeai.rcmedia.RcMediaPlaybackState
import ee.schimke.composeai.rcmedia.RcMediaProperty
import ee.schimke.composeai.rcmedia.RcMediaRepeatMode
import ee.schimke.composeai.rcmedia.RcMediaValue

/**
 * What a button of the document's own needs: whether the player takes its command now, and the
 * action that gives it. Draw it as you like, and dim it by [isEnabled]. A click while it isn't
 * enabled does nothing, so there is no need to take [onClick] away.
 */
@ExperimentalRcLiveMedia
@Stable
public class RemoteMediaButton(
  public val isEnabled: RemoteBoolean,
  public val onClick: RemoteAction,
)

/**
 * The host's player of a [RemoteMedia], for controls the document draws itself: the state holders
 * of `media3-ui-compose` in one, in the document's own values. [rememberRemoteMediaControls] makes
 * one. What a document doesn't use isn't written into it.
 *
 * It is the one player, so what it is told holds for every document that shows the same source;
 * [rememberRemoteMedia]'s `play` is this document's alone. While that is false nothing here is
 * enabled, and in a player without the extension nothing ever is.
 */
@ExperimentalRcLiveMedia
@Stable
public class RemoteMediaControls internal constructor(private val media: RemoteMedia) {
  /** Plays or pauses, starts again what has ended, and tries again what has failed. */
  public val playPause: RemoteMediaButton = button(RcMediaCommand.PlayPause)

  /** [playPause] is to offer play, and not pause. */
  public val showPlay: RemoteBoolean = !boolean(RcMediaProperty.ShowPause)

  /** To the start, or to the item before when it is near its start. */
  public val previous: RemoteMediaButton = button(RcMediaCommand.SeekToPrevious)
  public val next: RemoteMediaButton = button(RcMediaCommand.SeekToNext)

  /** Back by [seekBackSeconds]. */
  public val seekBack: RemoteMediaButton = button(RcMediaCommand.SeekBack)
  public val seekBackSeconds: RemoteFloat = float(RcMediaProperty.SeekBackIncrement)

  /** Forward by [seekForwardSeconds]. */
  public val seekForward: RemoteMediaButton = button(RcMediaCommand.SeekForward)
  public val seekForwardSeconds: RemoteFloat = float(RcMediaProperty.SeekForwardIncrement)

  /** Mutes and unmutes: it is muted when [volume] is 0. */
  public val mute: RemoteMediaButton = button(RcMediaCommand.SetVolume)
  public val volume: RemoteFloat = float(RcMediaProperty.Volume)

  /** Turns [isShuffling] on and off. */
  public val shuffle: RemoteMediaButton = button(RcMediaCommand.SetShuffleMode)
  public val isShuffling: RemoteBoolean = boolean(RcMediaProperty.ShuffleModeEnabled)

  /** Repeats nothing, then the one item, then all of them. */
  public val repeat: RemoteMediaButton = button(RcMediaCommand.SetRepeatMode)

  /** An [RcMediaRepeatMode], as its number; [isRepeatMode] reads it. */
  public val repeatMode: RemoteInt = int(RcMediaProperty.RepeatMode)

  /** An [RcMediaPlaybackState], as its number; [isPlaybackState] reads it. */
  public val playbackState: RemoteInt = int(RcMediaProperty.PlaybackState)

  /** Where it is, a few times a second while it plays. */
  public val positionSeconds: RemoteFloat = float(RcMediaProperty.Position)

  /** How long it is, and -1 while that isn't known, as for a live stream. */
  public val durationSeconds: RemoteFloat = float(RcMediaProperty.Duration)
  public val bufferedPositionSeconds: RemoteFloat = float(RcMediaProperty.BufferedPosition)

  /** 1 is normal. */
  public val speed: RemoteFloat = float(RcMediaProperty.Speed)

  /** Of what is playing now; empty when the host has none. */
  public val title: RemoteString = string(RcMediaProperty.Title)
  public val artist: RemoteString = string(RcMediaProperty.Artist)

  public fun isPlaybackState(state: RcMediaPlaybackState): RemoteBoolean =
    playbackState.isEqualTo(state.wireValue.ri)

  public fun isRepeatMode(mode: RcMediaRepeatMode): RemoteBoolean =
    repeatMode.isEqualTo(mode.wireValue.ri)

  /**
   * Whether the player takes [command] now. `remember` it in composition, as each call declares
   * another value.
   */
  public fun isEnabled(command: RcMediaCommand): RemoteBoolean =
    isOne(remoteExtensionInt { RcMediaCommandEnabled(it, id(media.status), command) })

  /**
   * Gives the player [command], with [value] as it is when the action runs. What a command does
   * without one is in [RcMediaCommandAction].
   */
  public fun command(command: RcMediaCommand, value: RemoteFloat? = null): RemoteAction =
    remoteExtensionAction {
      RcMediaCommandAction(id(media.status), command, value?.let { float(it) })
    }

  /** Goes to [seconds] from the start, as [RcMediaCommand.SeekInCurrentMediaItem] allows. */
  public fun seekTo(seconds: RemoteFloat): RemoteAction =
    command(RcMediaCommand.SeekInCurrentMediaItem, seconds)

  /**
   * A button for a command of the app's own, such as "like": the player's app says which it takes,
   * and gets the [arguments] by name as they are when it is clicked. Each is a [RemoteBoolean],
   * [RemoteInt], [RemoteFloat] or [RemoteString]. `remember` it in composition.
   */
  public fun customButton(
    action: String,
    arguments: Map<String, RemoteValue<*>> = emptyMap(),
  ): RemoteMediaButton {
    val typed = arguments.map { (key, value) -> Triple(key.rs, value.customType(), value) }
    return RemoteMediaButton(
      isOne(
        remoteExtensionInt { RcMediaCustomCommandEnabled(it, id(media.status), id(action.rs)) },
      ),
      remoteExtensionAction {
        RcMediaCustomCommandAction(
          id(media.status),
          id(action.rs),
          typed.map { (key, type, value) -> RcMediaArgument(id(key), type, id(value)) },
        )
      },
    )
  }

  /**
   * What the app says of its own by the name [key], such as whether this is liked: false while it
   * says nothing. `remember` it in composition, as each call declares another value; so for the
   * others.
   */
  public fun customBoolean(key: String): RemoteBoolean =
    isOne(
      remoteExtensionInt {
        RcMediaCustomState(it, id(media.status), id(key.rs), RcMediaCustomType.Boolean)
      },
    )

  /** As [customBoolean], for an integer: 0 while the app says nothing. */
  public fun customInt(key: String): RemoteInt = remoteExtensionInt {
    RcMediaCustomState(it, id(media.status), id(key.rs), RcMediaCustomType.Integer)
  }

  /** As [customBoolean], for a float: 0 while the app says nothing. */
  public fun customFloat(key: String): RemoteFloat = remoteExtensionFloat {
    RcMediaCustomState(it, id(media.status), id(key.rs), RcMediaCustomType.Float)
  }

  /** As [customBoolean], for text: empty while the app says nothing. */
  public fun customString(key: String): RemoteString = remoteExtensionString {
    RcMediaCustomState(it, id(media.status), id(key.rs), RcMediaCustomType.Text)
  }

  private fun button(command: RcMediaCommand) =
    RemoteMediaButton(isEnabled(command), command(command))

  // Compared, where the value alone would do with the extension: a player without it has no value
  // to select by, and would show neither side.
  private fun isOne(boolean: RemoteInt): RemoteBoolean = boolean.isEqualTo(1.ri)

  private fun boolean(property: RcMediaProperty) = isOne(int(property))

  private fun int(property: RcMediaProperty) = remoteExtensionInt {
    RcMediaValue(it, id(media.status), property)
  }

  private fun float(property: RcMediaProperty) = remoteExtensionFloat {
    RcMediaValue(it, id(media.status), property)
  }

  private fun string(property: RcMediaProperty) = remoteExtensionString {
    RcMediaValue(it, id(media.status), property)
  }
}

private fun RemoteValue<*>.customType(): RcMediaCustomType =
  when (this) {
    is RemoteBoolean -> RcMediaCustomType.Boolean
    is RemoteInt -> RcMediaCustomType.Integer
    is RemoteFloat -> RcMediaCustomType.Float
    is RemoteString -> RcMediaCustomType.Text
    else -> throw IllegalArgumentException("$this can't be an argument of a command")
  }

/** The player of [media], to draw controls of the document's own for. */
@ExperimentalRcLiveMedia
@Composable
public fun rememberRemoteMediaControls(media: RemoteMedia): RemoteMediaControls =
  remember(media) { RemoteMediaControls(media) }
