package ee.schimke.composeai.rcmedia.compose

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.neverEqualPolicy
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaStatus
import kotlin.time.ComparableTimeMark
import kotlin.time.Duration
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
   * Plays [source], handing each picture to [onPicture], on any thread, until it is cancelled. The
   * same bitmap may be handed over again with something else in it.
   *
   * Returns at the media's end. Throws [RcMediaUnavailableException] when there is nothing to play
   * by that name, and anything else when it can't be reached or is lost.
   *
   * A document is from outside: play what it is allowed to name, and don't open an address because
   * a document has it.
   */
  public suspend fun play(source: String, onPicture: (ImageBitmap) -> Unit)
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
 */
@ExperimentalRcLiveMedia
public class RcMediaPlayers(
  private val scope: CoroutineScope,
  private val linger: Duration = 5.seconds,
  private val firstPictureTimeout: Duration = 20.seconds,
  private val retry: Duration = 30.seconds,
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
    var status by mutableStateOf(RcMediaStatus.Connecting)
      private set

    var picture by mutableStateOf<ImageBitmap?>(null, neverEqualPolicy())
      private set

    var ageSeconds by mutableIntStateOf(-1)
      private set

    private var followers = 0
    private var lastPicture: ComparableTimeMark? = null
    private var playing: Job? = null
    private var stopping: Job? = null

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
        // Whoever asks next starts from connecting, not from an old picture.
        sources.remove(name)
      }
    }

    fun again() {
      if (status == RcMediaStatus.Connecting || status == RcMediaStatus.Playing) return
      playing?.cancel()
      start()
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
        lastPicture?.let { ageSeconds = it.elapsedNow().inWholeSeconds.toInt() }
      }
    }

    private suspend fun playUntilOver() {
      while (true) {
        status = RcMediaStatus.Connecting
        try {
          playOnce()
          status = RcMediaStatus.Ended
          return
        } catch (_: RcMediaUnavailableException) {
          picture = null
          lastPicture = null
          ageSeconds = -1
          status = RcMediaStatus.Unavailable
          return
        } catch (_: Exception) {
          // Cancelled, unless the cancellation is one of the provider's own, such as a timeout.
          currentCoroutineContext().ensureActive()
          // The last picture of a camera that is lost would pass for what it sees now. Its age
          // counts on, for a document to say when the camera was last seen.
          picture = null
          status = RcMediaStatus.Failed
        }
        delay(retry)
      }
    }

    private suspend fun playOnce(): Unit = coroutineScope {
      // The latest picture alone: one that comes before the last was shown takes its place.
      val pictures = Channel<ImageBitmap>(Channel.CONFLATED)
      launch {
        val first = withTimeoutOrNull(firstPictureTimeout) { pictures.receiveCatching() }
        show((first ?: error("No picture from $name")).getOrNull() ?: return@launch)
        for (next in pictures) show(next)
      }
      provider.play(name) { pictures.trySend(it) }
      pictures.close()
    }

    private fun show(next: ImageBitmap) {
      picture = next
      lastPicture = timeSource.markNow()
      ageSeconds = 0
      status = RcMediaStatus.Playing
    }
  }
}
