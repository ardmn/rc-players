package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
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

@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class)
class RcSwiftSpacerLayoutTest {
  @Test fun aWeightedRowReservesTheSpacerMinimum() = checkSpacer(horizontal = true)

  @Test fun aWeightedColumnReservesTheSpacerMinimum() = checkSpacer(horizontal = false)

  @Test
  fun aWeightedRowCapsAnInfiniteWeightLikeComposeRow() =
    checkSpacer(horizontal = true, infiniteWeights = true)

  @Test
  fun aSpacerMinimumIsAppliedOnceAtDensityTwo() {
    checkSpacer(horizontal = true, density = 2)
    checkSpacer(horizontal = false, density = 2)
  }

  private fun checkSpacer(horizontal: Boolean, infiniteWeights: Boolean = false, density: Int = 1) {
    for (flatten in listOf(false, true)) {
      renderSpacer(horizontal, infiniteWeights, density, flatten)
    }
  }

  private fun renderSpacer(
    horizontal: Boolean,
    infiniteWeights: Boolean,
    density: Int,
    flatten: Boolean,
  ) {
    val width = if (horizontal) 100 else 20
    val height = if (horizontal) 20 else 100
    val scaleSuffix = if (density == 1) "" else "@2x"
    val name = "SwiftSpacer-${width}x${height}$scaleSuffix.rc"
    val bytes =
      checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/$name")).use { it.readBytes() }
    runSkikoComposeUiTest(
      size = Size((width * density).toFloat(), (height * density).toFloat()),
      density = Density(density.toFloat()),
    ) {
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
      setContent {
        CompositionLocalProvider(
          LocalRcFlattenLayout provides flatten,
          LocalRcDeferLayoutAnimations provides flatten,
        ) {
          RcComposePlayer(source)
        }
      }

      val pixels = onRoot().captureToImage().toPixelMap()
      fun positions(match: (Color) -> Boolean): List<Int> =
        (0 until 100 * density).filter { main ->
          val cross = 10 * density
          match(if (horizontal) pixels[main, cross] else pixels[cross, main])
        }

      assertEquals(
        (60 * density until 90 * density).toList(),
        positions { it.green > 0.8f && it.red < 0.2f },
        "flatten=$flatten: the weighted sibling starts after the spacer and ends at the fixed sibling",
      )
      assertEquals(
        (90 * density until 100 * density).toList(),
        positions { it.red > 0.8f && it.green < 0.2f },
        "flatten=$flatten: the fixed sibling's full extent remains visible",
      )
    }
  }
}
