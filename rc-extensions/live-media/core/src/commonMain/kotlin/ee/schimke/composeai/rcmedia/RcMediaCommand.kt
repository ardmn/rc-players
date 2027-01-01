package ee.schimke.composeai.rcmedia

import kotlin.jvm.JvmInline

/**
 * Something a document can ask of the host's player: a Media3 `Player.Command`, number for number,
 * so a host that has a Media3 player passes on what `isCommandAvailable` says of it.
 *
 * These are the ones that make sense of a card. Those that set what is played, its surface or its
 * tracks, or release the player, are the host's own business. A number that isn't here is kept as
 * it is read, and is never available.
 */
@ExperimentalRcLiveMedia
@JvmInline
public value class RcMediaCommand(public val wireValue: Int) {
  public companion object {
    /** Plays where its value isn't 0, and pauses where it is. */
    public val PlayPause: RcMediaCommand = RcMediaCommand(1)
    public val Prepare: RcMediaCommand = RcMediaCommand(2)
    public val Stop: RcMediaCommand = RcMediaCommand(3)
    /** To where the item starts by default: the live edge of a live stream. */
    public val SeekToDefaultPosition: RcMediaCommand = RcMediaCommand(4)
    /** To its value, in seconds. */
    public val SeekInCurrentMediaItem: RcMediaCommand = RcMediaCommand(5)
    public val SeekToPreviousMediaItem: RcMediaCommand = RcMediaCommand(6)
    /** To the start of the item, or to the one before when it is near its start. */
    public val SeekToPrevious: RcMediaCommand = RcMediaCommand(7)
    public val SeekToNextMediaItem: RcMediaCommand = RcMediaCommand(8)
    /** To the next item, or the live edge of the last one. */
    public val SeekToNext: RcMediaCommand = RcMediaCommand(9)
    /** Back by the player's own increment. */
    public val SeekBack: RcMediaCommand = RcMediaCommand(11)
    /** Forward by the player's own increment. */
    public val SeekForward: RcMediaCommand = RcMediaCommand(12)
    /** Its value is the speed, where 1 is normal. */
    public val SetSpeedAndPitch: RcMediaCommand = RcMediaCommand(13)
    /** Its value is 1 to shuffle and 0 not to. */
    public val SetShuffleMode: RcMediaCommand = RcMediaCommand(14)
    /** Its value is the number of an [RcMediaRepeatMode]. */
    public val SetRepeatMode: RcMediaCommand = RcMediaCommand(15)
    /** Its value is the player's volume, from 0 to 1. */
    public val SetVolume: RcMediaCommand = RcMediaCommand(24)
  }
}

/** How a player is doing: Media3's `Player.State`, number for number. */
@ExperimentalRcLiveMedia
public enum class RcMediaPlaybackState(public val wireValue: Int) {
  /** It holds nothing to play yet, or it failed or was stopped. */
  Idle(1),
  Buffering(2),
  Ready(3),
  Ended(4),
}

/** Media3's `Player.RepeatMode`, number for number. */
@ExperimentalRcLiveMedia
public enum class RcMediaRepeatMode(public val wireValue: Int) {
  Off(0),
  One(1),
  All(2),
}

/** Something a document can read of the host's player, and what it declares to hold it. */
@ExperimentalRcLiveMedia
@JvmInline
public value class RcMediaProperty(public val wireValue: Int) {
  public companion object {
    /** An integer, the number of an [RcMediaPlaybackState]. */
    public val PlaybackState: RcMediaProperty = RcMediaProperty(1)
    /**
     * A boolean: a play/pause button is to offer pause, not play. It is this way round for a player
     * without the extension, where all of these are 0.
     */
    public val ShowPause: RcMediaProperty = RcMediaProperty(2)
    /** A float, in seconds, as are the four after it. */
    public val Position: RcMediaProperty = RcMediaProperty(3)
    /** -1 while it isn't known, as for a live stream. */
    public val Duration: RcMediaProperty = RcMediaProperty(4)
    public val BufferedPosition: RcMediaProperty = RcMediaProperty(5)
    public val SeekBackIncrement: RcMediaProperty = RcMediaProperty(6)
    public val SeekForwardIncrement: RcMediaProperty = RcMediaProperty(7)
    /** A float. */
    public val Speed: RcMediaProperty = RcMediaProperty(8)
    /** A float, from 0 to 1. */
    public val Volume: RcMediaProperty = RcMediaProperty(9)
    /** A boolean. */
    public val ShuffleModeEnabled: RcMediaProperty = RcMediaProperty(10)
    /** An integer, the number of an [RcMediaRepeatMode]. */
    public val RepeatMode: RcMediaProperty = RcMediaProperty(11)
    /** A text, of what is playing now, as is the one after it. */
    public val Title: RcMediaProperty = RcMediaProperty(12)
    public val Artist: RcMediaProperty = RcMediaProperty(13)
  }
}
