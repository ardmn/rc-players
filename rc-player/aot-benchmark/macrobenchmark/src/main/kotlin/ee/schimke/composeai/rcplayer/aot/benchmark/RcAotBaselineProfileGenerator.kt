package ee.schimke.composeai.rcplayer.aot.benchmark

import androidx.benchmark.macro.junit4.BaselineProfileRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The app's baseline profile: every mode started and scrolled end to end, so the generated code of
 * both ahead-of-time modes is in it alongside the player's. Run by
 * `:rc-player-aot-benchmark-app:generateBaselineProfile`.
 */
@RunWith(AndroidJUnit4::class)
class RcAotBaselineProfileGenerator {
  @get:Rule val rule = BaselineProfileRule()

  @Test
  fun generate() =
    rule.collect(packageName = PACKAGE, includeInStartupProfile = true) {
      for (mode in MODES) {
        pressHome()
        startIn(mode)
        scrollThrough()
      }
    }
}
