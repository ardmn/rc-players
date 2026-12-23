package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import kotlin.coroutines.cancellation.CancellationException

/**
 * Marks the click-depth API that `:rc-player-compose` builds on. It is published only because the
 * two modules ship apart; a host must not call it.
 */
@RequiresOptIn(
  message = "Internal to the player modules; it may change or go in any release.",
  level = RequiresOptIn.Level.ERROR,
)
@Retention(AnnotationRetention.BINARY)
@Target(AnnotationTarget.FUNCTION)
public annotation class InternalRcPlayerApi

/** AndroidX's `CoreDocument.MAX_CLICK_REENTRANCY_DEPTH` (CoreDocument.java:1872). */
public const val DEFAULT_MAXIMUM_CLICK_REENTRANCY_DEPTH: Int = 128

/** Returns [depth] when it is a valid click depth, which is not negative; otherwise throws. */
@InternalRcPlayerApi
public fun requireClickReentrancyDepth(depth: Int): Int {
  require(depth >= 0) { "The maximum click depth must not be negative, not $depth" }
  return depth
}

/**
 * Counts the clicks of one player state that run inside each other and refuses the one past the
 * maximum, as `CoreDocument.performClick` does (CoreDocument.java:1883-1906).
 */
internal class RcClickReentrancyGuard {
  /** How deep clicks may nest: a maximum of `m` lets `m + 1` run and refuses the next. */
  var maximumDepth: Int = DEFAULT_MAXIMUM_CLICK_REENTRANCY_DEPTH
    set(value) {
      field = requireClickReentrancyDepth(value)
    }

  /** How many clicks are running now, each inside the one that started it. */
  private var depth = 0

  /** Whether a failure report is running, so a failure caught inside it is not reported. */
  private var reportingFailure = false

  /**
   * Runs [report] unless a report is already running, so any failure caught while a report runs
   * goes unreported. A host exception from [report] is dropped, as AndroidX's `Log.e` would not
   * reach host code (CoreDocumentAccessibility.java:174).
   */
  fun reportUnlessReporting(report: () -> Unit) {
    if (reportingFailure) return
    reportingFailure = true
    try {
      report()
    } catch (cancellation: CancellationException) {
      throw cancellation
    } catch (hostFailure: Exception) {
      // Dropped: a host that throws from the report must not reach AndroidX's caller either.
    } finally {
      reportingFailure = false
    }
  }

  /** Sends [event] to [sink]; a host action is one counted level (RcDocLayout.java:484-504). */
  fun forward(event: RcPlayerEvent, sink: (RcPlayerEvent) -> Unit) {
    when (event) {
      is RcPlayerEvent.HostAction,
      is RcPlayerEvent.HostActionMetadata -> runCountedLevel { sink(event) }
      else -> sink(event)
    }
  }

  /**
   * Runs [click] one level deeper; throws a [RuntimeException] when that is past the maximum, with
   * AndroidX's text (CoreDocument.java:1883-1884).
   */
  fun runCountedLevel(click: () -> Unit) {
    if (depth > maximumDepth) throw RuntimeException(REFUSAL_MESSAGE)
    depth++
    try {
      click()
    } finally {
      depth--
    }
  }
}

private const val REFUSAL_MESSAGE = "Maximum click re-entrancy depth exceeded"

/** The failure text when the exception has neither a message nor a class name. */
private const val UNNAMED_FAILURE_MESSAGE = "Input failed"

/** Runs [area] as one counted level: `CoreDocument.performClick(area.id)` (:1883-1896). */
internal fun RcPlayerState.runCountedClickArea(area: RcClickArea) {
  clickGuard.runCountedLevel { notifyClickArea(area) }
}

/**
 * Sets how deep counted clicks may nest: `m` lets `m + 1` run and refuses the next; not negative.
 */
@InternalRcPlayerApi
public fun RcPlayerState.limitClickReentrancy(maximumDepth: Int) {
  clickGuard.maximumDepth = maximumDepth
}

/**
 * Runs [sound], [blocks] and [haptic] as one counted `CoreDocument.performClick`; the sound is
 * first, as in Compose's `AbstractClickableNode.performClick`. A click refused for its depth runs
 * none.
 */
@InternalRcPlayerApi
public fun RcPlayerState.performClick(
  blocks: List<RcClickActionBlock>,
  sound: () -> Unit = {},
  haptic: () -> Unit = {},
) {
  clickGuard.runCountedLevel {
    sound()
    blocks.forEach(::executeClick)
    haptic()
  }
}

/**
 * Runs [click]; a failure is reported as [RcPlayerEvent.PlaybackFailure] and answers false, at
 * every nesting level (CoreDocumentAccessibility.java:156-177), reported once per chain of reports.
 */
@InternalRcPlayerApi
public fun RcPlayerState.runAccessibilityClick(click: () -> Unit): Boolean {
  return try {
    click()
    true
  } catch (cancellation: CancellationException) {
    throw cancellation
  } catch (failure: Exception) {
    clickGuard.reportUnlessReporting {
      reportPlaybackFailure(
        failure.message ?: failure::class.simpleName ?: UNNAMED_FAILURE_MESSAGE,
        failure,
      )
    }
    false
  }
}
