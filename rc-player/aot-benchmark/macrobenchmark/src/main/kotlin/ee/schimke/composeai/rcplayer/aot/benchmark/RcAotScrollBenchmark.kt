package ee.schimke.composeai.rcplayer.aot.benchmark

import androidx.benchmark.macro.FrameTimingMetric
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.Parameterized

/**
 * Frame durations while the list scrolls end to end and back, per mode: each row that scrolls in
 * composes, lays out and draws its document anew, so this is the steady cost of playing a document
 * rather than the one-off cost of loading it.
 */
@RunWith(Parameterized::class)
class RcAotScrollBenchmark(private val mode: String, private val compilation: String) {
  @get:Rule val rule = MacrobenchmarkRule()

  @Test
  fun scroll() =
    rule.measureRepeated(
      packageName = PACKAGE,
      metrics = listOf(FrameTimingMetric()),
      compilationMode = compilationMode(compilation),
      startupMode = StartupMode.WARM,
      iterations = 5,
      setupBlock = {
        pressHome()
        startIn(mode)
      },
    ) {
      scrollThrough()
    }

  companion object {
    @JvmStatic
    @Parameterized.Parameters(name = "{0}-{1}")
    fun parameters(): List<Array<String>> = MODES.flatMap { mode ->
      COMPILATIONS.map { arrayOf(mode, it) }
    }
  }
}
