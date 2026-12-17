package ee.schimke.composeai.rcplayer.aot.benchmark

import androidx.benchmark.macro.BaselineProfileMode
import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.StartupTimingMetric
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.Parameterized

/**
 * Cold start to the first frame of documents (`timeToInitialDisplayMs`) and to `ReportDrawn`
 * (`timeToFullDisplayMs`), per mode, without AOT compilation of the app and with its baseline
 * profile. The runtime mode reads and decodes each document in that window; the player mode skips
 * the read; the compose mode skips the player as well.
 */
@RunWith(Parameterized::class)
class RcAotStartupBenchmark(private val mode: String, private val compilation: String) {
  @get:Rule val rule = MacrobenchmarkRule()

  @Test
  fun startup() =
    rule.measureRepeated(
      packageName = PACKAGE,
      metrics = listOf(StartupTimingMetric()),
      compilationMode = compilationMode(compilation),
      startupMode = StartupMode.COLD,
      iterations = 10,
    ) {
      pressHome()
      startIn(mode)
    }

  companion object {
    @JvmStatic
    @Parameterized.Parameters(name = "{0}-{1}")
    fun parameters(): List<Array<String>> = MODES.flatMap { mode ->
      COMPILATIONS.map { arrayOf(mode, it) }
    }
  }
}

/** `none`: interpreted and JIT only. `profile`: the app's baseline profile, when it has one. */
internal val COMPILATIONS = listOf("none", "profile")

internal fun compilationMode(name: String): CompilationMode =
  when (name) {
    "none" -> CompilationMode.None()
    else -> CompilationMode.Partial(BaselineProfileMode.UseIfAvailable)
  }
