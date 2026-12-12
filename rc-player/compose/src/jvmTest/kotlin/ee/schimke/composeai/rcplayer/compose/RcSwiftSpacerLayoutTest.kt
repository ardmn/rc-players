package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals

@OptIn(ExperimentalTestApi::class)
class RcSwiftSpacerLayoutTest {
  @Test fun aWeightedRowReservesTheSpacerMinimum() = checkSpacer(horizontal = true)

  @Test fun aWeightedColumnReservesTheSpacerMinimum() = checkSpacer(horizontal = false)

  @Test
  fun aWeightedRowCapsAnInfiniteWeightLikeComposeRow() =
    checkSpacer(horizontal = true, infiniteWeights = true)

  private fun checkSpacer(horizontal: Boolean, infiniteWeights: Boolean = false) {
    val width = if (horizontal) 100 else 20
    val height = if (horizontal) 20 else 100
    val name = "SwiftSpacer-${width}x${height}.rc"
    val bytes =
      checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/$name")).use { it.readBytes() }
    runSkikoComposeUiTest(size = Size(width.toFloat(), height.toFloat()), density = Density(1f)) {
      val document = RcDocumentCodec.decode(bytes)
      val source =
        if (!infiniteWeights) document
        else
          document.copy(
            operations =
              document.operations.map { op ->
                if (op is RcWidthModifier && op.type == RcDimensionType.WEIGHT) {
                  op.copy(value = RcFloatWord.literal(Float.POSITIVE_INFINITY))
                } else op
              },
          )
      setContent { RcComposePlayer(source) }

      val pixels = onRoot().captureToImage().toPixelMap()
      fun positions(match: (Color) -> Boolean): List<Int> =
        (0 until 100).filter { main ->
          match(if (horizontal) pixels[main, 10] else pixels[10, main])
        }

      assertEquals(
        (60 until 90).toList(),
        positions { it.green > 0.8f && it.red < 0.2f },
        "The weighted sibling starts after the spacer and ends at the fixed sibling",
      )
      assertEquals(
        (90 until 100).toList(),
        positions { it.red > 0.8f && it.green < 0.2f },
        "The fixed sibling's full extent remains visible",
      )
    }
  }
}
