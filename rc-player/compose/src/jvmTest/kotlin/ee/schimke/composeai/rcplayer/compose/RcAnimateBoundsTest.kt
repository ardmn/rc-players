package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.time.Duration.Companion.seconds

/**
 * A component's bounds animation (`animateRcBounds`) through the transitions a document's oracles
 * don't cover: a host clock that never moves.
 */
class RcAnimateBoundsTest {
  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aFrozenHostClockHoldsAChangeAndLetsATestGoIdle() = frozenHostClockGoesIdle(deferred = false)

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aFrozenHostClockLetsADeferringPlayerGoIdle() = frozenHostClockGoesIdle(deferred = true)

  /**
   * A host holds the document clock (a preview at one time) and changes a value: the change holds
   * at its origin, as AndroidX holds it, and a test with `autoAdvance` still goes idle.
   */
  @OptIn(ExperimentalTestApi::class)
  private fun frozenHostClockGoesIdle(deferred: Boolean) =
    runSkikoComposeUiTest(
      size = Size(ORACLE.documentSizePx.toFloat(), ORACLE.documentSizePx.toFloat()),
      density = Density(1f),
      testTimeout = IDLE_TEST_TIMEOUT,
    ) {
      val oracle = ORACLE
      val values = mutableStateMapOf<String, RcNamedValue>()
      val widths = HashMap<Int, Int>()
      setContent {
        CompositionLocalProvider(
          LocalRcAnimationClock provides RcAnimationClock { FROZEN_CLOCK_SECONDS },
          LocalRcDeferLayoutAnimations provides deferred,
          LocalRcComponentCoordinates provides
            RcComponentCoordinatesListener { id, coordinates ->
              widths[id] = coordinates.size.width
            },
        ) {
          RcComposePlayer(
            oracle.documentBytes,
            Modifier.size(oracle.documentSizePx.dp),
            namedValues = values,
          )
        }
      }
      waitForIdle()
      val firstWrite = oracle.hostValueWrites.values.first()

      values[oracle.hostValueName] = RcNamedValue.FloatValue(firstWrite)
      waitForIdle()

      val held = oracle.expectedBounds.last().mapValues { it.value.width.toInt() }
      assertEquals(held, widths.filterKeys { it in held })
    }

  private companion object {
    const val FROZEN_CLOCK_SECONDS = 2.5f

    /** A width change on a frozen clock: AndroidX holds it at its origin on every frame. */
    val ORACLE by lazy { RcSizeAnimationOracle.load("width-step0") }

    /** Long enough for a few hundred frames, short enough to fail a hang quickly. */
    val IDLE_TEST_TIMEOUT = 20.seconds
  }
}
