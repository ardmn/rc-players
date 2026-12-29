package ee.schimke.composeai.rcmedia.edit

import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaProperty

/**
 * What the app sets and handles of the camera or video [source] in a document that
 * [RcLiveMediaLowering] wrote. The names of values are those a player takes from an app, without
 * the `USER:` that they have in the document.
 */
@ExperimentalRcLiveMedia
public class RcLoweredMediaNames(source: String) {
  private val media = "media/$source"

  /** The latest picture of it: an image. */
  public val picture: String = "$media/picture"

  /** The number of an `RcMediaStatus`: an integer. */
  public val status: String = "$media/status"

  /** The seconds since the latest picture came, or -1: an integer. */
  public val age: String = "$media/age"

  /** A property of its player, of the type that says, where a boolean is the integer 0 or 1. */
  public fun value(property: RcMediaProperty): String =
    "$media/${PROPERTIES[property] ?: property.wireValue}"

  /** Whether its player takes [command] now: the integer 0 or 1. */
  public fun isEnabled(command: RcMediaCommand): String = "${action(command)}/enabled"

  /** The named action for [command], with a float where the command has a value. */
  public fun action(command: RcMediaCommand): String =
    "$media/do/${COMMANDS[command] ?: command.wireValue}"

  /** What the app says of its own by the name [key]. */
  public fun customState(key: String): String = "$media/custom/$key"

  /** Whether the app's own command [action] is taken now: the integer 0 or 1. */
  public fun isCustomEnabled(action: String): String = "${customAction(action)}/enabled"

  /** The named action for the app's own command [action], which comes after its arguments. */
  public fun customAction(action: String): String = "$media/do/custom/$action"

  /** The named action that has the argument [key] of the command [action] as its value. */
  public fun customArgument(action: String, key: String): String = "${customAction(action)}/$key"

  private companion object {
    val PROPERTIES =
      mapOf(
        RcMediaProperty.PlaybackState to "playbackState",
        RcMediaProperty.ShowPause to "showPause",
        RcMediaProperty.Position to "position",
        RcMediaProperty.Duration to "duration",
        RcMediaProperty.BufferedPosition to "bufferedPosition",
        RcMediaProperty.SeekBackIncrement to "seekBackIncrement",
        RcMediaProperty.SeekForwardIncrement to "seekForwardIncrement",
        RcMediaProperty.Speed to "speed",
        RcMediaProperty.Volume to "volume",
        RcMediaProperty.ShuffleModeEnabled to "shuffleModeEnabled",
        RcMediaProperty.RepeatMode to "repeatMode",
        RcMediaProperty.Title to "title",
        RcMediaProperty.Artist to "artist",
      )
    val COMMANDS =
      mapOf(
        RcMediaCommand.PlayPause to "playPause",
        RcMediaCommand.Prepare to "prepare",
        RcMediaCommand.Stop to "stop",
        RcMediaCommand.SeekToDefaultPosition to "seekToDefaultPosition",
        RcMediaCommand.SeekInCurrentMediaItem to "seekTo",
        RcMediaCommand.SeekToPreviousMediaItem to "seekToPreviousItem",
        RcMediaCommand.SeekToPrevious to "seekToPrevious",
        RcMediaCommand.SeekToNextMediaItem to "seekToNextItem",
        RcMediaCommand.SeekToNext to "seekToNext",
        RcMediaCommand.SeekBack to "seekBack",
        RcMediaCommand.SeekForward to "seekForward",
        RcMediaCommand.SetSpeedAndPitch to "setSpeed",
        RcMediaCommand.SetShuffleMode to "setShuffle",
        RcMediaCommand.SetRepeatMode to "setRepeat",
        RcMediaCommand.SetVolume to "setVolume",
      )
  }
}
