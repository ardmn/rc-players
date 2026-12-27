package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.snapshots.Snapshot
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler

private const val MAX_FRAMES_TO_SETTLE = 100

/**
 * A recomposer that works only inside [settle], on the thread that calls it. Nothing runs in the
 * background, so a test has nothing to wait for: no delays and no timeouts.
 */
@OptIn(ExperimentalCoroutinesApi::class)
internal class ManualRecomposer : AutoCloseable {
  private val scheduler = TestCoroutineScheduler()
  private val clock = BroadcastFrameClock()
  private val scope = CoroutineScope(SupervisorJob() + StandardTestDispatcher(scheduler) + clock)
  private var frameTimeNanos = 0L

  val recomposer = Recomposer(scope.coroutineContext)
  private val recomposition = scope.async { recomposer.runRecomposeAndApplyChanges() }

  init {
    // The recomposer hears of state changes only once it runs.
    runReadyTasks()
  }

  /** Applies every state change made so far, or fails if the content never stops changing. */
  fun settle() {
    Snapshot.sendApplyNotifications()
    runReadyTasks()
    var frames = 0
    while (clock.hasAwaiters) {
      check(frames++ < MAX_FRAMES_TO_SETTLE) { "Still recomposing after $frames frames" }
      clock.sendFrame(++frameTimeNanos)
      runReadyTasks()
    }
    check(!recomposer.hasPendingWork) { "The recomposer has work but asks for no frame" }
  }

  private fun runReadyTasks() {
    scheduler.runCurrent()
    // Rethrows what failed in the recomposer, which would otherwise look like a missing change.
    if (recomposition.isCompleted) recomposition.getCompleted()
  }

  override fun close() {
    recomposer.cancel()
    scope.cancel()
    scheduler.runCurrent()
  }
}
