@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.assertTrue

/**
 * A collapsible layout that animates to a size where it keeps nothing settles.
 *
 * Its measure writes whether it kept anything, and the modifier outside it reads that to decide
 * whether to place it. While the bounds animate, the lookahead pass measures at the target size and
 * the approach pass at the size on the way there, and the two can disagree: here the lookahead
 * keeps nothing (a 60px child in 50px) while the approach, at 100px easing down, keeps the first
 * child. Written into one state, each pass invalidated the other, and the frame never finished:
 * `lean_depth3_collapsible_column` hung the conformance run once its clicks reached their trigger
 * cells.
 */
val RcCollapsibleAnimationTest by testSuite {
  test("a collapsible animating to nothing settles") {
    runSkikoComposeUiTest(size = Size(100f, 200f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val namedValues = mutableStateMapOf<String, RcNamedValue>()
      setContent { RcComposePlayer(document(), namedValues = namedValues) }
      repeat(3) { mainClock.advanceTimeByFrame() }
      waitForIdle()

      // A measure loop writes without end inside one frame: fail it rather than hang.
      var writes = 0
      val observer = Snapshot.registerGlobalWriteObserver {
        if (++writes > WRITE_LIMIT) throw IllegalStateException("the layout did not settle")
      }
      try {
        namedValues["USER:height"] = RcNamedValue.FloatValue(50f)
        repeat(40) {
          writes = 0
          mainClock.advanceTimeByFrame()
          waitForIdle()
        }
      } finally {
        observer.dispose()
      }
      assertTrue(writes <= WRITE_LIMIT)
    }
  }
}

@OptIn(ExperimentalTestApi::class) private const val HEIGHT = 42

@OptIn(ExperimentalTestApi::class) private const val WRITE_LIMIT = 100_000

/** A 50px-wide collapsible column, as tall as `USER:height` (100), holding two 60px boxes. */
private fun document(): RcDocument {
  val end = RcNoArg(RcOpcodes.CONTAINER_END)
  val operations = mutableListOf<RcOperation>()
  operations += RcFloatConstant(HEIGHT, RcFloatWord.literal(100f))
  operations += RcNamedVariable(HEIGHT, RcNamedVariable.FLOAT_TYPE, "USER:height")
  operations += RcRootLayout(1)
  operations += RcLayoutContent(2)
  operations += RcCollapsibleColumnLayout(3, -1, 1, 1, RcFloatWord.literal(0f))
  operations += RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(50f))
  operations += RcHeightModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00000 or HEIGHT))
  operations += RcLayoutContent(4)
  for (id in listOf(10, 20)) {
    operations += RcBoxLayout(id, -1, 1, 1)
    operations += RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(50f))
    operations += RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f))
    operations += end
  }
  operations += end
  operations += end
  operations += end
  operations += end
  return RcDocument(
    RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 200, modern = false),
    operations,
  )
}
