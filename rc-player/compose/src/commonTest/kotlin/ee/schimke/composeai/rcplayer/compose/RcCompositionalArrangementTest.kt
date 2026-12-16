package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

/** Measure version 5 main-axis placement: AndroidX `CompositionalLinearMeasure.placeLinear`. */
class RcCompositionalArrangementTest {
  @Test
  fun spaceArrangementsMeasureWithoutTheirSpacing() {
    assertEquals(0.dp, compositionalSpacing(SPACE_BETWEEN, 8.dp))
    assertEquals(0.dp, compositionalSpacing(SPACE_EVENLY, 8.dp))
    assertEquals(0.dp, compositionalSpacing(SPACE_AROUND, 8.dp))
    assertEquals(8.dp, compositionalSpacing(START, 8.dp))
    assertEquals(0.dp, compositionalSpacing(START, (-4).dp))
  }

  @Test
  fun startCenterAndEndKeepTheSpacing() {
    val sizes = intArrayOf(10, 20)
    assertContentEquals(intArrayOf(0, 15), arrangeCompositional(100, sizes, START, 5, false))
    assertContentEquals(intArrayOf(33, 48), arrangeCompositional(100, sizes, CENTER, 5, false))
    assertContentEquals(intArrayOf(65, 80), arrangeCompositional(100, sizes, END, 5, false))
  }

  @Test
  fun spaceBetweenStartsALoneChild() {
    assertContentEquals(
      intArrayOf(0),
      arrangeCompositional(100, intArrayOf(10), SPACE_BETWEEN, 5, false),
    )
    assertContentEquals(
      intArrayOf(0, 45, 90),
      arrangeCompositional(100, intArrayOf(10, 10, 10), SPACE_BETWEEN, 5, false),
    )
  }

  @Test
  fun spaceEvenlyAndAroundDistributeTheFreeSpace() {
    val sizes = intArrayOf(10, 10)
    // 80 px free: evenly, three gaps of 26.67; around, a half gap of 20 at each end.
    assertContentEquals(
      intArrayOf(27, 63),
      arrangeCompositional(100, sizes, SPACE_EVENLY, 0, false),
    )
    assertContentEquals(
      intArrayOf(20, 70),
      arrangeCompositional(100, sizes, SPACE_AROUND, 0, false),
    )
  }

  @Test
  fun spaceGapsNeverGoNegative() {
    assertContentEquals(
      intArrayOf(0, 60),
      arrangeCompositional(100, intArrayOf(60, 60), SPACE_BETWEEN, 0, false),
    )
  }

  @Test
  fun reversedPositionsMirrorFromTheEnd() {
    assertContentEquals(
      intArrayOf(90, 75),
      arrangeCompositional(100, intArrayOf(10, 10), START, 5, reverse = true),
    )
  }

  private companion object {
    const val START = 1
    const val CENTER = 2
    const val END = 3
    const val SPACE_BETWEEN = 6
    const val SPACE_EVENLY = 7
    const val SPACE_AROUND = 8
  }
}
