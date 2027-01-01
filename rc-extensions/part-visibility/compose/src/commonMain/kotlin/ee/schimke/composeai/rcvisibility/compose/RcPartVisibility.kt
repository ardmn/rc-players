package ee.schimke.composeai.rcvisibility.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.geometry.Rect
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import ee.schimke.composeai.rcplayer.compose.RcExtensionPlacement
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcvisibility.ExperimentalRcPartVisibility
import ee.schimke.composeai.rcvisibility.RcPartVisibilityExtension
import ee.schimke.composeai.rcvisibility.RcReportVisibility
import kotlin.math.min
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.TimeMark
import kotlin.time.TimeSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** A part a document names: which one, when there are several, is its [value]. */
@ExperimentalRcPartVisibility
public data class RcVisiblePart(val name: String, val value: String? = null)

/** What the app is told of a part. */
@ExperimentalRcPartVisibility
public sealed interface RcPartEvent {
  public val part: RcVisiblePart

  /** Enough of [part] has been on the screen for long enough, as the document asked. */
  public data class Seen(override val part: RcVisiblePart) : RcPartEvent

  /**
   * [part], which was [Seen], no longer is on the screen, or the app isn't. It was there for
   * [shown], counted from before it was [Seen]. When it comes back it is [Seen] again.
   */
  public data class Left(override val part: RcVisiblePart, val shown: Duration) : RcPartEvent
}

/**
 * The player's half of [RcPartVisibilityExtension]: tells [onEvent] which of the parts called one
 * of [names] were seen, and when they leave. Any other part is ignored, so a document can't report
 * what the app didn't ask for.
 *
 * Give each player its own, as [rememberRcPartVisibility] does. Two components that name the same
 * part, with the same terms, are one part: it is visible while either is. A new version of a
 * document that has the same part doesn't interrupt it.
 *
 * All of it, [onEvent] too, runs on the main thread, on which [scope] has to run what it launches.
 */
@ExperimentalRcPartVisibility
public class RcPartVisibility(
  private val scope: CoroutineScope,
  private val names: Set<String>,
  private val timeSource: TimeSource = TimeSource.Monotonic,
  private val onEvent: (RcPartEvent) -> Unit,
) : RcPlayerExtension {
  override val wire: RcWireExtension
    get() = RcPartVisibilityExtension

  /** Whether the app is on the screen: while it isn't, no part is. */
  public var isActive: Boolean = true
    set(value) {
      if (field == value) return
      field = value
      watches.values.toList().forEach { it.update() }
    }

  private val watches = LinkedHashMap<Terms, Watch>()
  private val events = ArrayDeque<RcPartEvent>()

  override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
    Session(state)

  private var closed = false

  /** Stops watching, for good, and tells of each part that was seen that it left. */
  public fun close() {
    closed = true
    watches.values.toList().forEach { it.end() }
    watches.clear()
    deliver()
  }

  /** Tells the app later, not in the layout pass a change is found in. */
  private fun tell(event: RcPartEvent) {
    events += event
    scope.launch { deliver() }
  }

  private fun deliver() {
    while (true) onEvent(events.removeFirstOrNull() ?: return)
  }

  /** A part, and what the document wants of it to count as seen. */
  private data class Terms(val part: RcVisiblePart, val share: Float, val after: Duration)

  /** One operation of one component on the screen. */
  private data class Place(val placement: RcExtensionPlacement, val index: Int)

  private inner class Session(private val state: RcPlayerState) : RcExtensionSession {
    /** What each place was last a place of. */
    private val watched = HashMap<Place, Watch>()

    override val tracksPlacement: Boolean
      get() = true

    override fun placed(placement: RcExtensionPlacement) {
      if (closed) return
      placement.operations.forEachIndexed { index, operation ->
        if (operation !is RcReportVisibility || operation.name !in names) return@forEachIndexed
        val value = operation.valueId?.let(state::currentText)
        val terms =
          Terms(
            RcVisiblePart(operation.name, value),
            operation.share,
            operation.afterMillis.milliseconds,
          )
        val place = Place(placement, index)
        val before = watched[place]
        val watch = watches.getOrPut(terms) { Watch(terms) }
        if (before !== watch) {
          before?.remove(place, returns = false)
          watched[place] = watch
        }
        watch.place(place, placement.shows(operation.share)) { placed(placement) }
      }
    }

    override fun removed(placement: RcExtensionPlacement) {
      placement.operations.indices.forEach { index ->
        val place = Place(placement, index)
        watched.remove(place)?.remove(place, returns = true)
      }
    }
  }

  /** What is known of one part. */
  private inner class Watch(private val terms: Terms) {
    /** Where the part is, each with how to look again at what it says there. */
    private val places = LinkedHashMap<Place, () -> Unit>()
    private val visible = HashSet<Place>()

    /** Since when it is visible, with [returning] allowed for; null while it isn't. */
    private var since: TimeMark? = null
    private var seen = false

    /** Waits for it to have been visible for long enough. */
    private var ripening: Job? = null

    /** Waits for it to come back in a new version of the document. */
    private var returning: Job? = null

    fun place(place: Place, shows: Boolean, look: () -> Unit) {
      places[place] = look
      if (shows) visible += place else visible -= place
      update()
    }

    /** With [returns], the next version of the document may have the part in this same frame. */
    fun remove(place: Place, returns: Boolean) {
      places -= place
      visible -= place
      val from = since
      if (!returns || from == null || visible.isNotEmpty()) return update()
      if (returning != null) return
      ripening?.cancel()
      ripening = null
      val shown = from.elapsedNow()
      returning = scope.launch {
        delay(RETURNS_WITHIN)
        end(shown)
      }
    }

    fun update() {
      if (!isActive || visible.isEmpty()) return end()
      returning?.cancel()
      returning = null
      val from = since ?: timeSource.markNow().also { since = it }
      if (seen || ripening != null) return
      // Started once it is known, as it can run at once, and looking again comes back here.
      val job =
        scope.launch(start = CoroutineStart.LAZY) {
          delay(terms.after - from.elapsedNow())
          // The text that says which one it is can have changed with nothing laid out again.
          places.values.toList().forEach { it() }
          if (since == null) return@launch
          ripening = null
          seen = true
          tell(RcPartEvent.Seen(terms.part))
        }
      ripening = job
      job.start()
    }

    fun end(shown: Duration? = since?.elapsedNow()) {
      ripening?.cancel()
      ripening = null
      returning?.cancel()
      returning = null
      since = null
      if (seen && shown != null) tell(RcPartEvent.Left(terms.part, shown))
      seen = false
      if (places.isEmpty()) watches.remove(terms)
    }
  }
}

/** More than the frame a new version takes to be laid out in, and too short to matter. */
private val RETURNS_WITHIN = 100.milliseconds

/**
 * Whether enough of the component is visible. A share of one that is larger than the window is a
 * share of what the window can hold, or a tall one could never be seen.
 */
private fun RcExtensionPlacement.shows(share: Float): Boolean {
  if (visible.isEmpty) return false
  val width = if (window.width > 0f) min(bounds.width, window.width) else bounds.width
  val height = if (window.height > 0f) min(bounds.height, window.height) else bounds.height
  // A pixel's rounding must not keep a whole component from being all visible.
  return visible.area >= share * width * height - 0.001f * width * height
}

private val Rect.area: Float
  get() = width * height

/**
 * The [RcPartVisibility] of the player it is given to, among its
 * [RcPlayerExtensions][ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions]. While the app is
 * not started, as in the background, no part is visible; when this leaves the composition, every
 * part that was seen has left.
 *
 * ```
 * val visibility = rememberRcPartVisibility(setOf("session")) { event -> … }
 * RcComposePlayer(bytes, remember(visibility) { RcPlayerExtensions(visibility) })
 * ```
 */
@ExperimentalRcPartVisibility
@Composable
public fun rememberRcPartVisibility(
  names: Set<String>,
  onEvent: (RcPartEvent) -> Unit,
): RcPartVisibility = rememberRcPartVisibility(names, TimeSource.Monotonic, onEvent)

/** As the public one, by the clock of a test. */
@Composable
internal fun rememberRcPartVisibility(
  names: Set<String>,
  timeSource: TimeSource,
  onEvent: (RcPartEvent) -> Unit,
): RcPartVisibility {
  val scope = rememberCoroutineScope()
  val latest by rememberUpdatedState(onEvent)
  val visibility =
    remember(names, scope, timeSource) {
      RcPartVisibility(scope, names, timeSource) { latest(it) }
    }
  val lifecycle = LocalLifecycleOwner.current.lifecycle
  DisposableEffect(visibility, lifecycle) {
    fun follow() {
      visibility.isActive = lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
    }
    follow()
    val observer = LifecycleEventObserver { _, _ -> follow() }
    lifecycle.addObserver(observer)
    onDispose { lifecycle.removeObserver(observer) }
  }
  DisposableEffect(visibility) { onDispose { visibility.close() } }
  return visibility
}
