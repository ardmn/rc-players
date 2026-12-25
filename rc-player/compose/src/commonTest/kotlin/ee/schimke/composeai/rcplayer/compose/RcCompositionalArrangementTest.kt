package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

/** Measure version 5 main-axis placement: AndroidX `CompositionalLinearMeasure.placeLinear`. */
val RcCompositionalArrangementTest by testSuite {
  test("space arrangements measure without their spacing") {
    assertEquals(0.dp, compositionalSpacing(SPACE_BETWEEN, 8.dp))
    assertEquals(0.dp, compositionalSpacing(SPACE_EVENLY, 8.dp))
    assertEquals(0.dp, compositionalSpacing(SPACE_AROUND, 8.dp))
    assertEquals(8.dp, compositionalSpacing(START, 8.dp))
    assertEquals(0.dp, compositionalSpacing(START, (-4).dp))
  }

  test("start center and end keep the spacing") {
    val sizes = intArrayOf(10, 20)
    assertContentEquals(intArrayOf(0, 15), arrangeCompositional(100, sizes, START, 5, false))
    assertContentEquals(intArrayOf(33, 48), arrangeCompositional(100, sizes, CENTER, 5, false))
    assertContentEquals(intArrayOf(65, 80), arrangeCompositional(100, sizes, END, 5, false))
  }

  test("space between starts a lone child") {
    assertContentEquals(
      intArrayOf(0),
      arrangeCompositional(100, intArrayOf(10), SPACE_BETWEEN, 5, false),
    )
    assertContentEquals(
      intArrayOf(0, 45, 90),
      arrangeCompositional(100, intArrayOf(10, 10, 10), SPACE_BETWEEN, 5, false),
    )
  }

  test("space evenly and around distribute the free space") {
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

  test("space gaps never go negative") {
    assertContentEquals(
      intArrayOf(0, 60),
      arrangeCompositional(100, intArrayOf(60, 60), SPACE_BETWEEN, 0, false),
    )
  }

  test("reversed positions mirror from the end") {
    assertContentEquals(
      intArrayOf(90, 75),
      arrangeCompositional(100, intArrayOf(10, 10), START, 5, reverse = true),
    )
  }
}

private const val START = 1

private const val CENTER = 2

private const val END = 3

private const val SPACE_BETWEEN = 6

private const val SPACE_EVENLY = 7

private const val SPACE_AROUND = 8
