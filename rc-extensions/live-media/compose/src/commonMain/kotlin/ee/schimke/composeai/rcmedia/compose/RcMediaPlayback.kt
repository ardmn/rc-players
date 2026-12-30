package ee.schimke.composeai.rcmedia.compose

import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaPlaybackState
import ee.schimke.composeai.rcmedia.RcMediaRepeatMode
import ee.schimke.composeai.rcmedia.RcMediaStatus
import kotlin.time.Duration

/**
 * How the host's player is at one moment, for the controls a document draws. Each part is the
 * property of the same name of Media3's `Player`, which a host that has one copies over at each of
 * its events.
 *
 * @param availableCommands what a document may ask of the player now: leave out whatever it
 *   shouldn't, as the player's own `availableCommands` may hold more than a card is to have
 * @param position where it was when this was handed over. It is counted on from there while it
 *   plays, so there is no need to hand over another for that alone
 * @param duration null while it isn't known, as for a live stream
 * @param customCommands the names of the app's own commands a document may give now, such as those
 *   a Media3 session has as `SessionCommand`s
 * @param customState what the app tells a document of its own, by names the two agree on
 * @param hasFailed the player has a `playerError`
 */
@ExperimentalRcLiveMedia
public data class RcMediaPlayback(
  val playbackState: RcMediaPlaybackState,
  val playWhenReady: Boolean,
  val availableCommands: Set<RcMediaCommand>,
  val position: Duration = Duration.ZERO,
  val duration: Duration? = null,
  val bufferedPosition: Duration = Duration.ZERO,
  val seekBackIncrement: Duration = Duration.ZERO,
  val seekForwardIncrement: Duration = Duration.ZERO,
  val speed: Float = 1f,
  val volume: Float = 1f,
  val shuffleModeEnabled: Boolean = false,
  val repeatMode: RcMediaRepeatMode = RcMediaRepeatMode.Off,
  val title: String = "",
  val artist: String = "",
  val hasFailed: Boolean = false,
  val customCommands: Set<String> = emptySet(),
  val customState: Map<String, RcMediaCustomValue> = emptyMap(),
) {
  internal val isPlaying: Boolean
    get() = playWhenReady && playbackState == RcMediaPlaybackState.Ready

  /** As Media3's `Util.shouldShowPlayButton`. */
  internal val showPlay: Boolean
    get() =
      !playWhenReady ||
        playbackState == RcMediaPlaybackState.Idle ||
        playbackState == RcMediaPlaybackState.Ended

  internal val status: RcMediaStatus
    get() =
      when {
        hasFailed -> RcMediaStatus.Failed
        playbackState == RcMediaPlaybackState.Ended -> RcMediaStatus.Ended
        !playWhenReady || playbackState == RcMediaPlaybackState.Idle -> RcMediaStatus.Paused
        playbackState == RcMediaPlaybackState.Buffering -> RcMediaStatus.Connecting
        else -> RcMediaStatus.Playing
      }

  /** What play has to do before it, as Media3's `Util.handlePlayButtonAction` does. */
  private val beforePlay: RcMediaCommand?
    get() =
      when (playbackState) {
        RcMediaPlaybackState.Idle -> RcMediaCommand.Prepare
        RcMediaPlaybackState.Ended -> RcMediaCommand.SeekToDefaultPosition
        else -> null
      }?.takeIf { it in availableCommands }

  internal fun isEnabled(command: RcMediaCommand): Boolean =
    command in availableCommands || (command == RcMediaCommand.PlayPause && beforePlay != null)

  /**
   * What the player is to do for a document's [command]: nothing when it isn't available or its
   * [value], which is from outside, makes no sense. [unmuted] is the volume to unmute to.
   */
  internal fun requests(
    command: RcMediaCommand,
    value: Float?,
    unmuted: Float,
  ): List<Pair<RcMediaCommand, Float>> {
    if (!isEnabled(command) || value?.isFinite() == false) return emptyList()
    val sent =
      when (command) {
        RcMediaCommand.PlayPause -> {
          val play = value?.let { it != 0f } ?: showPlay
          val first = beforePlay?.takeIf { play }?.let { it to 0f }
          val playPause = (command to if (play) 1f else 0f).takeIf { command in availableCommands }
          return listOfNotNull(first, playPause)
        }
        RcMediaCommand.SeekInCurrentMediaItem ->
          value?.coerceIn(0f, duration?.seconds()?.coerceAtLeast(0f) ?: Float.MAX_VALUE)
        RcMediaCommand.SetShuffleMode ->
          if (value?.let { it != 0f } ?: !shuffleModeEnabled) 1f else 0f
        RcMediaCommand.SetRepeatMode ->
          (value?.toInt() ?: ((repeatMode.wireValue + 1) % RcMediaRepeatMode.entries.size))
            .takeIf { mode -> RcMediaRepeatMode.entries.any { it.wireValue == mode } }
            ?.toFloat()
        RcMediaCommand.SetVolume -> value?.coerceIn(0f, 1f) ?: if (volume == 0f) unmuted else 0f
        RcMediaCommand.SetSpeedAndPitch -> (value ?: 1f).takeIf { it > 0f }
        else -> 0f
      }
    return listOfNotNull(sent?.let { command to it })
  }

  internal companion object {
    /** No player: every button is off. */
    val None = RcMediaPlayback(RcMediaPlaybackState.Idle, playWhenReady = false, emptySet())

    /** That of a source whose provider only shows pictures, which can be paused and played. */
    fun of(status: RcMediaStatus): RcMediaPlayback =
      if (status == RcMediaStatus.None || status == RcMediaStatus.Unavailable) None
      else
        RcMediaPlayback(
          when (status) {
            RcMediaStatus.Connecting -> RcMediaPlaybackState.Buffering
            RcMediaStatus.Failed -> RcMediaPlaybackState.Idle
            RcMediaStatus.Ended -> RcMediaPlaybackState.Ended
            else -> RcMediaPlaybackState.Ready
          },
          playWhenReady = status != RcMediaStatus.Paused,
          availableCommands = setOf(RcMediaCommand.PlayPause),
          hasFailed = status == RcMediaStatus.Failed,
        )
  }
}

/** As a document has it. */
internal fun Duration.seconds(): Float = (inWholeMilliseconds / 1000.0).toFloat()
