package ee.schimke.composeai.rcmedia.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaPlaybackState
import ee.schimke.composeai.rcmedia.RcMediaRepeatMode
import kotlin.test.assertEquals
import kotlin.time.Duration.Companion.seconds

/** What a document's command becomes for the player. */
val RcMediaPlaybackTest by testSuite {
  val all =
    listOf(
      RcMediaCommand.PlayPause,
      RcMediaCommand.Prepare,
      RcMediaCommand.SeekToDefaultPosition,
      RcMediaCommand.SeekInCurrentMediaItem,
      RcMediaCommand.SeekBack,
      RcMediaCommand.SetSpeedAndPitch,
      RcMediaCommand.SetShuffleMode,
      RcMediaCommand.SetRepeatMode,
      RcMediaCommand.SetVolume,
    )
  val playing =
    RcMediaPlayback(
      RcMediaPlaybackState.Ready,
      playWhenReady = true,
      all.toSet(),
      duration = 60.seconds,
    )
  val paused = playing.copy(playWhenReady = false)
  val idle = playing.copy(playbackState = RcMediaPlaybackState.Idle)
  val ended = playing.copy(playbackState = RcMediaPlaybackState.Ended)
  val none = emptyList<Pair<RcMediaCommand, Float>>()

  class Case(
    val name: String,
    val playback: RcMediaPlayback,
    val command: RcMediaCommand,
    val value: Float?,
    vararg val sent: Pair<RcMediaCommand, Float>,
  )

  for (case in
    listOf(
      Case(
        "play/pause pauses what plays",
        playing,
        RcMediaCommand.PlayPause,
        null,
        RcMediaCommand.PlayPause to 0f,
      ),
      Case(
        "play/pause plays what is paused",
        paused,
        RcMediaCommand.PlayPause,
        null,
        RcMediaCommand.PlayPause to 1f,
      ),
      Case(
        "play/pause prepares an idle player first",
        idle,
        RcMediaCommand.PlayPause,
        null,
        RcMediaCommand.Prepare to 0f,
        RcMediaCommand.PlayPause to 1f,
      ),
      Case(
        "play/pause starts again what has ended",
        ended,
        RcMediaCommand.PlayPause,
        null,
        RcMediaCommand.SeekToDefaultPosition to 0f,
        RcMediaCommand.PlayPause to 1f,
      ),
      Case(
        "a value says to pause",
        ended,
        RcMediaCommand.PlayPause,
        0f,
        RcMediaCommand.PlayPause to 0f,
      ),
      Case(
        "a seek stays within the item",
        playing,
        RcMediaCommand.SeekInCurrentMediaItem,
        90f,
        RcMediaCommand.SeekInCurrentMediaItem to 60f,
      ),
      Case("a seek needs somewhere to go", playing, RcMediaCommand.SeekInCurrentMediaItem, null),
      Case(
        "a seek to no number is dropped",
        playing,
        RcMediaCommand.SeekInCurrentMediaItem,
        Float.NaN,
      ),
      Case(
        "shuffle is turned on",
        playing,
        RcMediaCommand.SetShuffleMode,
        null,
        RcMediaCommand.SetShuffleMode to 1f,
      ),
      Case(
        "repeat goes from all to off",
        playing.copy(repeatMode = RcMediaRepeatMode.All),
        RcMediaCommand.SetRepeatMode,
        null,
        RcMediaCommand.SetRepeatMode to 0f,
      ),
      Case("a repeat mode there is none of is dropped", playing, RcMediaCommand.SetRepeatMode, 7f),
      Case(
        "a volume is from 0 to 1",
        playing,
        RcMediaCommand.SetVolume,
        3f,
        RcMediaCommand.SetVolume to 1f,
      ),
      Case("a speed of 0 is dropped", playing, RcMediaCommand.SetSpeedAndPitch, 0f),
      Case(
        "the speed goes back to normal",
        playing,
        RcMediaCommand.SetSpeedAndPitch,
        null,
        RcMediaCommand.SetSpeedAndPitch to 1f,
      ),
      Case("what isn't available is dropped", playing, RcMediaCommand.SeekToNext, null),
      Case("a later version's command is dropped", playing, RcMediaCommand(999), null),
    )) {
    test(case.name) {
      assertEquals(
        none + case.sent,
        case.playback.requests(case.command, case.value, unmuted = 1f),
      )
    }
  }

  // Media3's shouldEnablePlayPauseButton.
  val prepareOnly = idle.copy(availableCommands = setOf(RcMediaCommand.Prepare))
  for ((playback, enabled) in
    mapOf(
      playing to true,
      prepareOnly to true,
      prepareOnly.copy(playbackState = RcMediaPlaybackState.Ready) to false,
      RcMediaPlayback.None to false,
    )) {
    test(
      "play/pause is ${if (enabled) "on" else "off"} for ${playback.playbackState} with ${playback.availableCommands.size} commands",
    ) {
      assertEquals(enabled, playback.isEnabled(RcMediaCommand.PlayPause))
    }
  }
}
