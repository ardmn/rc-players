package ee.schimke.composeai.rcplayer.aot.benchmark

import android.content.Intent
import androidx.benchmark.macro.MacrobenchmarkScope
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until

internal const val PACKAGE = "ee.schimke.composeai.rcplayer.aot.benchmark.app"

/** The ways the app plays its documents: the `mode` extra `BenchmarkActivity` reads. */
internal val MODES = listOf("runtime", "player", "compose")

/** Starts the app's list in [mode] and waits for its first frame. */
internal fun MacrobenchmarkScope.startIn(mode: String) {
  startActivityAndWait(
    Intent("android.intent.action.MAIN").apply {
      // Named, since Android 14 does not resolve this intent by its package alone.
      setClassName(PACKAGE, "$PACKAGE.BenchmarkActivity")
      addCategory("android.intent.category.LAUNCHER")
      putExtra("mode", mode)
    },
  )
}

internal fun MacrobenchmarkScope.documents(): UiObject2 =
  (device.wait(Until.findObject(By.res("documents")), 15_000) ?: error("document list not shown"))
    .also { it.setGestureMargin(device.displayWidth / 5) }

/** Flings the list to its end and back: every row composes and draws on the way. */
internal fun MacrobenchmarkScope.scrollThrough() {
  val list = documents()
  var flings = 0
  while (list.fling(Direction.DOWN) && flings++ < 50) device.waitForIdle()
  flings = 0
  while (list.fling(Direction.UP) && flings++ < 50) device.waitForIdle()
}
