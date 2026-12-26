package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.aroundAll
import kotlin.coroutines.CoroutineContext
import kotlin.native.concurrent.ObsoleteWorkersApi
import kotlin.native.concurrent.Worker
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Runnable
import kotlinx.coroutines.withContext
import platform.Foundation.NSThread

/**
 * Runs a suite's tests on the main thread, which UIKit needs: a `UIWindow` made on another one ends
 * the whole test process.
 *
 * TestBalloon runs tests on `Dispatchers.Default` and blocks the main thread until they are done,
 * so its queue stands still and a test sent to `Dispatchers.Main` never starts. The blocked thread
 * does run what its [Worker] is given.
 *
 * Call it where the suite is declared: suites are set up on the main thread, and that is how this
 * finds it.
 */
@OptIn(ObsoleteWorkersApi::class)
internal fun TestConfig.onMainThread(): TestConfig {
  check(NSThread.isMainThread) { "onMainThread() has to be called on the main thread" }
  val dispatcher = WorkerDispatcher(Worker.current)
  return aroundAll { tests -> withContext(dispatcher) { tests() } }
}

@OptIn(ObsoleteWorkersApi::class)
private class WorkerDispatcher(private val worker: Worker) : CoroutineDispatcher() {
  override fun dispatch(context: CoroutineContext, block: Runnable) {
    worker.executeAfter(0L) { block.run() }
  }
}
