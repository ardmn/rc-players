package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.size
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.box
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.column
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.describedAs
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.description
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.document
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.exactSize
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.fillMaxSize
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.literal
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.row
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * AndroidX's `DimensionConstraintsTest`, ported: a required width or height range overrides the
 * box's own size, and a `widthIn` or required range sizes a wrapping box to its minimum. Each test
 * names its source.
 */
@OptIn(ExperimentalTestApi::class)
class RcDimensionConstraintsTest {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/DimensionConstraintsTest.kt (testRequiredWidthIn).
  @Test
  fun testRequiredWidthIn() {
    val requiredWidthIn =
      RcDimensionConstraintsModifier(
        type = RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL,
        minimum = literal(RANGE_MINIMUM),
        maximum = literal(RANGE_MAXIMUM),
      )
    val document =
      describedBoxes(
        column(
          CONTAINER_ID,
          fillMaxSize,
          box(
            SMALL_BOX_ID,
            listOf(describedAs(SMALL_BOX_TEXT_ID)) +
              exactSize(SIZE_BELOW_RANGE, BOX_SIDE) +
              requiredWidthIn,
          ) +
            box(
              LARGE_BOX_ID,
              listOf(describedAs(LARGE_BOX_TEXT_ID)) +
                exactSize(SIZE_ABOVE_RANGE, BOX_SIDE) +
                requiredWidthIn,
            ),
        ),
      )

    val sizes = boxSizes(document)

    assertEquals(
      listOf(DpSize(RANGE_MINIMUM.dp, BOX_SIDE.dp), DpSize(RANGE_MAXIMUM.dp, BOX_SIDE.dp)),
      sizes,
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/DimensionConstraintsTest.kt (testRequiredHeightIn).
  @Test
  fun testRequiredHeightIn() {
    val requiredHeightIn =
      RcDimensionConstraintsModifier(
        type = RcDimensionConstraintsModifier.REQUIRED_VERTICAL,
        minimum = literal(RANGE_MINIMUM),
        maximum = literal(RANGE_MAXIMUM),
      )
    val document =
      describedBoxes(
        row(
          CONTAINER_ID,
          fillMaxSize,
          box(
            SMALL_BOX_ID,
            listOf(describedAs(SMALL_BOX_TEXT_ID)) +
              exactSize(BOX_SIDE, SIZE_BELOW_RANGE) +
              requiredHeightIn,
          ) +
            box(
              LARGE_BOX_ID,
              listOf(describedAs(LARGE_BOX_TEXT_ID)) +
                exactSize(BOX_SIDE, SIZE_ABOVE_RANGE) +
                requiredHeightIn,
            ),
        ),
      )

    val sizes = boxSizes(document)

    assertEquals(
      listOf(DpSize(BOX_SIDE.dp, RANGE_MINIMUM.dp), DpSize(BOX_SIDE.dp, RANGE_MAXIMUM.dp)),
      sizes,
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/DimensionConstraintsTest.kt (testWidthInAndRequiredHeightIn).
  @Test
  fun testWidthInAndRequiredHeightIn() {
    val widthIn =
      RcWidthInModifier(minimum = literal(WIDTH_IN_MINIMUM), maximum = literal(WIDTH_IN_MAXIMUM))
    val requiredHeightIn =
      RcDimensionConstraintsModifier(
        type = RcDimensionConstraintsModifier.REQUIRED_VERTICAL,
        minimum = literal(RANGE_MINIMUM),
        maximum = literal(RANGE_MAXIMUM),
      )
    val document =
      describedBoxes(
        box(
          CONTAINER_ID,
          fillMaxSize,
          box(SMALL_BOX_ID, listOf(describedAs(SMALL_BOX_TEXT_ID), widthIn, requiredHeightIn)),
        ),
      )

    val size = boxSizes(document, listOf(SMALL_BOX)).single()

    assertEquals(DpSize(WIDTH_IN_MINIMUM.dp, RANGE_MINIMUM.dp), size)
  }

  private fun describedBoxes(content: List<RcOperation>) =
    document(
      content,
      constants =
        listOf(
          description(SMALL_BOX_TEXT_ID, SMALL_BOX),
          description(LARGE_BOX_TEXT_ID, LARGE_BOX),
        ),
      side = PLAYER_SIDE,
    )

  /** The sizes of the boxes described as [descriptions], in the source's 1000 px player. */
  private fun boxSizes(
    document: RcDocument,
    descriptions: List<String> = listOf(SMALL_BOX, LARGE_BOX),
  ): List<DpSize> {
    var sizes: List<DpSize>? = null
    val side = PLAYER_SIDE.toFloat()
    runSkikoComposeUiTest(size = Size(side, side), density = Density(1f)) {
      setContent { RcComposePlayer(document, modifier = Modifier.size(side.dp)) }

      sizes = descriptions.map { boundsOf(it).size }
    }
    return requireNotNull(sizes)
  }

  private companion object {
    /** The source's `checkLayout(1000, 1000, …)`. */
    const val PLAYER_SIDE = 1000

    const val CONTAINER_ID = 10
    /** The source's `componentId(2)` and `componentId(3)`; 2 is our root's content here. */
    const val SMALL_BOX_ID = 20
    const val LARGE_BOX_ID = 30
    const val SMALL_BOX_TEXT_ID = 40
    const val LARGE_BOX_TEXT_ID = 41
    const val SMALL_BOX = "component 2"
    const val LARGE_BOX = "component 3"

    /** The source's `requiredWidthIn(400f, 500f)` / `requiredHeightIn(400f, 500f)`. */
    const val RANGE_MINIMUM = 400f
    const val RANGE_MAXIMUM = 500f

    /** The source's box sizes: its cross side, and its own size below and above the range. */
    const val BOX_SIDE = 100f
    const val SIZE_BELOW_RANGE = 100f
    const val SIZE_ABOVE_RANGE = 800f

    /** The source's `widthIn(200f, 300f)`. */
    const val WIDTH_IN_MINIMUM = 200f
    const val WIDTH_IN_MAXIMUM = 300f
  }
}
