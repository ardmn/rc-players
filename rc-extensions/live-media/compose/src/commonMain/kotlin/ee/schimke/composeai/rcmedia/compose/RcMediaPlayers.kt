package ee.schimke.composeai.rcmedia.compose

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.neverEqualPolicy
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaCommand
import ee.schimke.composeai.rcmedia.RcMediaStatus
import kotlin.time.ComparableTimeMark
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** What the host has to play. */
@ExperimentalRcLiveMedia
public fun interface RcMediaProvider {
  /**
   * Plays [source] until it is cancelled, handing each picture to [output], and how its player is
   * when it has one that a document's own controls may work.
   *
   * Returns at the media's end. Throws [RcMediaUnavailableException] when there is nothing to play
   * by that name, and anything else when it can't be reached or is lost.
   *
   * A document is from outside: play what it is allowed to name, and don't open an address because
   * a document has it.
   */
  public suspend fun play(source: String, output: RcMediaOutput)
}

/** Where an [RcMediaProvider] puts what it plays. It may be called on any thread. */
@ExperimentalRcLiveMedia
public interface RcMediaOutput {
  /** Shows [picture]. The same bitmap may be handed over again with something else in it. */
  public fun show(picture: ImageBitmap)

  /**
   * Says how the player is: call it once there is one and whenever something of it changes. From
   * then on a document's controls are the player's: [perform] gets what they ask for, one of the
   * [RcMediaPlayback.availableCommands] with its value, on the UI thread. Values are checked to be
   * ones the command takes, in seconds for a position, and are 0 for a command that takes none.
   *
   * [performCustom] gets those of the app's own that [RcMediaPlayback.customCommands] names, with
   * the arguments the document has. Those are from outside and aren't checked.
   *
   * A player that is paused, has ended or has failed goes on being the player, so
   * [RcMediaProvider.play] doesn't return for those: it says so here.
   *
   * A provider that never calls this still can be paused and played by a document, which cancels
   * [RcMediaProvider.play] and calls it again.
   */
  public fun update(
    playback: RcMediaPlayback,
    performCustom: (String, Map<String, RcMediaCustomValue>) -> Unit = { _, _ -> },
    perform: (RcMediaCommand, Float) -> Unit,
  )
}

/** There is nothing to play by the name a document has, so trying again won't help. */
@ExperimentalRcLiveMedia
public class RcMediaUnavailableException(message: String, cause: Throwable? = null) :
  Exception(message, cause)

/**
 * The media the host is playing, for every document it shows: keep one for all of them, and give it
 * to each [RcMediaExtension]. A source is played once however many documents show it, while any of
 * them does and for [linger] after, so that a card scrolled off and back, or replaced by its next
 * version, doesn't start the camera again.
 *
 * It is for the UI thread, which [scope] has to be on.
 *
 * @param linger how long a source plays on with nothing showing it
 * @param firstPictureTimeout how long a source has to show its first picture before it has failed
 * @param retry how long after it failed a source is tried again
 * @param positionInterval how often a document is told where a source that plays has got to
 */
@ExperimentalRcLiveMedia
public class RcMediaPlayers(
  private val scope: CoroutineScope,
  private val linger: Duration = 5.seconds,
  private val firstPictureTimeout: Duration = 20.seconds,
  private val retry: Duration = 30.seconds,
  private val positionInterval: Duration = 250.milliseconds,
  private val timeSource: TimeSource.WithComparableMarks = TimeSource.Monotonic,
  private val provider: RcMediaProvider,
) {
  private val sources = mutableStateMapOf<String, Source>()

  /** How [source] is doing; null while nothing has asked for it. Compose observes it. */
  public fun status(source: String): RcMediaStatus? = sources[source]?.status

  /** [source]'s latest picture. Compose observes it. */
  internal fun picture(source: String): ImageBitmap? = sources[source]?.picture

  /** The whole seconds since [source]'s latest picture came, or -1. Compose observes it. */
  internal fun ageSeconds(source: String): Int = sources[source]?.ageSeconds ?: -1

  /** How [source]'s player is; null while nothing has asked for it. Compose observes it. */
  internal fun playback(source: String): RcMediaPlayback? = sources[source]?.playback

  /** Where [source] has got to. Compose observes it. */
  internal fun positionSeconds(source: String): Float = sources[source]?.positionSeconds ?: 0f

  /** Gives [source]'s player a document's [command], if it takes it now. */
  internal fun perform(source: String, command: RcMediaCommand, value: Float?) {
    sources[source]?.perform(command, value)
  }

  /** Gives [source]'s player a document's command of the app's own, if it takes it now. */
  internal fun performCustom(
    source: String,
    action: String,
    arguments: () -> Map<String, RcMediaCustomValue>,
  ) {
    sources[source]?.performCustom(action, arguments)
  }

  /** Plays [source] until what this returns is closed. */
  internal fun follow(source: String): Follower {
    val followed = sources.getOrPut(source) { Source(source) }
    followed.add()
    return Follower(followed)
  }

  internal class Follower(private val source: Source) {
    private var closed = false

    /** Plays the source again if it has ended or failed. */
    fun again() {
      if (!closed) source.again()
    }

    fun close() {
      if (closed) return
      closed = true
      source.remove()
    }
  }

  internal inner class Source(private val name: String) {
    /** How the provider is doing, whatever its player says. */
    private var connection by mutableStateOf(RcMediaStatus.Connecting)

    /** The provider's player, once it has said how it is. */
    private var player by mutableStateOf<Player?>(null)

    val status: RcMediaStatus
      get() = player?.playback?.status ?: connection

    val playback: RcMediaPlayback
      get() = player?.playback ?: RcMediaPlayback.of(connection)

    var positionSeconds by mutableFloatStateOf(0f)
      private set

    var picture by mutableStateOf<ImageBitmap?>(null, neverEqualPolicy())
      private set

    private var age by mutableIntStateOf(-1)
    val ageSeconds: Int
      get() = if (status == RcMediaStatus.Paused) -1 else age

    /** The last volume that wasn't 0, to unmute to. */
    private var unmuted = 1f

    private var followers = 0
    private var lastPicture: ComparableTimeMark? = null
    private var playing: Job? = null
    private var stopping: Job? = null
    private var counting: Job? = null

    fun add() {
      followers++
      stopping?.cancel()
      stopping = null
      if (playing == null) start()
    }

    fun remove() {
      if (--followers > 0) return
      stopping = scope.launch {
        delay(linger)
        playing?.cancel()
        leavePlayer()
        // Whoever asks next starts from connecting, not from an old picture.
        sources.remove(name)
      }
    }

    fun again() {
      if (status == RcMediaStatus.Connecting || status == RcMediaStatus.Playing) return
      perform(RcMediaCommand.PlayPause, 1f)
    }

    fun perform(command: RcMediaCommand, value: Float?) {
      val perform = player?.perform ?: { _, play -> if (play != 0f) restart() else pause() }
      for ((next, with) in playback.requests(command, value, unmuted)) perform(next, with)
    }

    fun performCustom(action: String, arguments: () -> Map<String, RcMediaCustomValue>) {
      val player = player?.takeIf { action in it.playback.customCommands } ?: return
      player.performCustom(action, arguments())
    }

    private fun restart() {
      if (connection == RcMediaStatus.Connecting || connection == RcMediaStatus.Playing) return
      playing?.cancel()
      start()
    }

    /** Stops a source that has no player of its own to pause. */
    private fun pause() {
      playing?.cancel()
      picture = picture?.kept()
      connection = RcMediaStatus.Paused
    }

    private fun start() {
      playing = scope.launch {
        val ages = launch { keepAge() }
        playUntilOver()
        // The last picture of a video that has ended still shows, and grows older.
        if (picture == null) ages.cancel()
      }
    }

    /** Counts only whole seconds, so a video that keeps coming is always at 0: nothing changes. */
    private suspend fun keepAge() {
      while (true) {
        delay(1.seconds)
        lastPicture?.let { age = it.elapsedNow().inWholeSeconds.toInt() }
      }
    }

    private suspend fun playUntilOver() {
      while (true) {
        connection = RcMediaStatus.Connecting
        try {
          playOnce()
          leavePlayer()
          connection = RcMediaStatus.Ended
          return
        } catch (_: RcMediaUnavailableException) {
          leavePlayer()
          picture = null
          lastPicture = null
          age = -1
          connection = RcMediaStatus.Unavailable
          return
        } catch (_: Exception) {
          // Cancelled, unless the cancellation is one of the provider's own, such as a timeout.
          currentCoroutineContext().ensureActive()
          leavePlayer()
          // The last picture of a camera that is lost would pass for what it sees now. Its age
          // counts on, for a document to say when the camera was last seen.
          picture = null
          connection = RcMediaStatus.Failed
        }
        delay(retry)
      }
    }

    private suspend fun playOnce(): Unit = coroutineScope {
      // The latest picture alone: one that comes before the last was shown takes its place.
      val pictures = Channel<ImageBitmap>(Channel.CONFLATED)
      val players = Channel<Player>(Channel.CONFLATED)
      val first = Job(coroutineContext[Job])
      launch {
        withTimeoutOrNull(firstPictureTimeout) { first.join() }
        // A player that is paused, or plays sound alone, has no picture to wait for.
        if (first.isActive && player == null) error("No picture from $name")
      }
      launch {
        for (next in pictures) {
          first.complete()
          show(next)
        }
        first.complete()
      }
      launch { for (next in players) update(next) }
      provider.play(
        name,
        object : RcMediaOutput {
          override fun show(picture: ImageBitmap) {
            pictures.trySend(picture)
          }

          override fun update(
            playback: RcMediaPlayback,
            performCustom: (String, Map<String, RcMediaCustomValue>) -> Unit,
            perform: (RcMediaCommand, Float) -> Unit,
          ) {
            players.trySend(Player(playback, performCustom, perform, timeSource.markNow()))
          }
        },
      )
      pictures.close()
      players.close()
    }

    private fun update(next: Player) {
      player = next
      if (next.playback.volume > 0f) unmuted = next.playback.volume
      // As for a source that is lost: the last picture would pass for what is on now.
      if (next.playback.hasFailed) picture = null
      positionSeconds = next.positionSeconds()
      counting?.cancel()
      counting =
        if (!next.playback.isPlaying) null
        else
          scope.launch {
            while (true) {
              delay(positionInterval)
              positionSeconds = next.positionSeconds()
            }
          }
    }

    private fun leavePlayer() {
      counting?.cancel()
      counting = null
      player = null
    }

    private fun show(next: ImageBitmap) {
      picture = next
      lastPicture = timeSource.markNow()
      age = 0
      connection = RcMediaStatus.Playing
    }
  }

  /** A provider's player as it was at [since]. */
  private class Player(
    val playback: RcMediaPlayback,
    val performCustom: (String, Map<String, RcMediaCustomValue>) -> Unit,
    val perform: (RcMediaCommand, Float) -> Unit,
    private val since: ComparableTimeMark,
  ) {
    fun positionSeconds(): Float {
      val played =
        if (playback.isPlaying) since.elapsedNow() * playback.speed.toDouble() else Duration.ZERO
      val position = playback.position + played
      return (playback.duration?.let { minOf(position, it) } ?: position).seconds()
    }
  }
}
