@file:OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFlowLayout
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import org.jetbrains.skia.Bitmap

/**
 * A document that declares no `FEATURE_MEASURE_VERSION` is laid out with measure version 5,
 * `COMPOSITIONAL_MEASURE`, as AndroidX tip-of-tree does; one that declares 4 or lower keeps the
 * earlier measure.
 */
val RcCompositionalMeasureRenderTest by testSuite {
  test("modifiers apply in declaration order by default") {
    // Version 5: `width(60).widthIn(max = 30)` is Compose's chain, and the later bound is coerced
    // into the exact 60 before it. Version 4 applied the bound up front, which gives 30.
    val children =
      listOf(
        RcBoxLayout(5, 50, START, TOP),
        exactWidth(60f),
        RcWidthInModifier(RcFloatWord.literal(0f), RcFloatWord.literal(30f)),
        exactHeight(20f),
        background(RED),
        RcLayoutContent(51),
        END_CONTAINER,
        END_CONTAINER,
      )

    assertEquals(60, render(null, children).widthOf(RED))
    assertEquals(30, render(RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS, children).widthOf(RED))
  }

  test("undeclared document uses version5 with the default host setting") {
    assertEquals(
      60,
      render(null, orderSensitiveChildren, hostDefault = RcHeader.MEASURE_VERSION_DEFAULT)
        .widthOf(RED),
    )
  }

  test("undeclared document uses the host default") {
    assertEquals(
      30,
      render(
          null,
          orderSensitiveChildren,
          hostDefault = RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS,
        )
        .widthOf(RED),
    )
  }

  test("declared measure version overrides the host default") {
    assertEquals(
      60,
      render(
          RcHeader.MEASURE_VERSION_COMPOSITIONAL,
          orderSensitiveChildren,
          hostDefault = RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS,
        )
        .widthOf(RED),
    )
    assertEquals(
      30,
      render(
          RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS,
          orderSensitiveChildren,
          hostDefault = RcHeader.MEASURE_VERSION_COMPOSITIONAL,
        )
        .widthOf(RED),
    )
  }

  test("weights share what the spacing leaves") {
    val children =
      listOf(
        RcRowLayout(5, 50, START, TOP, RcFloatWord.literal(10f)),
        exactWidth(100f),
        exactHeight(20f),
        RcLayoutContent(51),
      ) + weighted(6, RED) + weighted(7, GREEN) + listOf(END_CONTAINER, END_CONTAINER)

    val pixels = render(null, children)
    assertEquals(0, pixels.leftOf(RED))
    assertEquals(45, pixels.widthOf(RED))
    assertEquals(55, pixels.leftOf(GREEN))
    assertEquals(45, pixels.widthOf(GREEN))
  }

  test("fill parent max height is a share of the scroll viewport") {
    val children =
      listOf(
        RcColumnLayout(5, 50, START, TOP, RcFloatWord.literal(0f)),
        exactWidth(40f),
        exactHeight(80f),
        RcScrollModifier(
          RcScrollModifier.VERTICAL,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
        ),
        END_CONTAINER,
        RcLayoutContent(51),
        RcBoxLayout(6, 60, START, TOP),
        exactWidth(20f),
        RcHeightModifier(RcDimensionType.FILL_PARENT_MAX_HEIGHT, RcFloatWord.literal(0.5f)),
        background(RED),
        RcLayoutContent(61),
        END_CONTAINER,
        END_CONTAINER,
        END_CONTAINER,
        END_CONTAINER,
      )

    assertEquals(40, render(null, children).heightOf(RED))
  }

  test("align by places the aligned group from the top and the rest by positioning") {
    // `alignedBefore - line` from the cross start for an anchored child, whatever the row's
    // vertical positioning; an unanchored one follows that positioning (CENTER here).
    val children =
      listOf(
        RcRowLayout(5, 50, START, CENTER, RcFloatWord.literal(0f)),
        exactWidth(60f),
        exactHeight(60f),
        RcLayoutContent(51),
      ) +
        anchored(6, RED, RcFloatWord.literal(5f)) +
        anchored(7, GREEN, RcFloatWord.literal(15f)) +
        anchored(8, BLUE, null) +
        listOf(END_CONTAINER, END_CONTAINER)

    val pixels = render(null, children)
    assertEquals(10, pixels.topOf(RED))
    assertEquals(0, pixels.topOf(GREEN))
    assertEquals(20, pixels.topOf(BLUE))
  }

  test("fractional anchors round their shared delta") {
    // 0.6 - 0.4 = 0.2 rounds to 0; rounding each anchor first would give 1.
    val children =
      listOf(
        RcRowLayout(5, 50, START, TOP, RcFloatWord.literal(0f)),
        exactWidth(60f),
        exactHeight(40f),
        RcLayoutContent(51),
      ) +
        anchored(6, RED, RcFloatWord.literal(0.4f)) +
        anchored(7, GREEN, RcFloatWord.literal(0.6f)) +
        listOf(END_CONTAINER, END_CONTAINER)

    val pixels = render(null, children)
    assertEquals(0, pixels.topOf(RED))
    assertEquals(0, pixels.topOf(GREEN))
  }

  test("fill parent max height follows a resized viewport") {
    // The child's own constraints do not change when the scroll viewport does (the scrolled axis
    // is unbounded), so it has to observe the viewport rather than keep its first measurement.
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcColumnLayout(5, 50, START, TOP, RcFloatWord.literal(0f)),
          exactWidth(40f),
          RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcScrollModifier(
            RcScrollModifier.VERTICAL,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
          ),
          END_CONTAINER,
          RcLayoutContent(51),
          RcBoxLayout(6, 60, START, TOP),
          exactWidth(20f),
          RcHeightModifier(RcDimensionType.FILL_PARENT_MAX_HEIGHT, RcFloatWord.literal(0.5f)),
          background(RED),
          RcLayoutContent(61),
          END_CONTAINER,
          END_CONTAINER,
          END_CONTAINER,
          END_CONTAINER,
          END_CONTAINER,
          END_CONTAINER,
        ),
      )
    runSkikoComposeUiTest(size = Size(SIZE.toFloat(), 80f), density = Density(1f)) {
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      fun redHeight(): Int {
        waitForIdle()
        val pixels = onRoot().captureToImage().toPixelMap()
        return (0 until pixels.height).count { y ->
          (0 until pixels.width).any { x -> pixels[x, y].toArgb() == RED }
        }
      }
      assertEquals(40, redHeight())
      scene.size = IntSize(SIZE, SIZE)
      mainClock.advanceTimeBy(2_000)
      assertEquals(50, redHeight())
    }
  }

  testSuite("intrinsic size around a fit box does not crash") {

    // A FitBox measures in a `SubcomposeLayout`, which throws when asked for intrinsics; an
    // INTRINSIC_MIN or INTRINSIC_MAX above it falls back to the size its content measures at.
    for (type in listOf(RcDimensionType.INTRINSIC_MIN, RcDimensionType.INTRINSIC_MAX)) {
      test("$type") {
        val children =
          listOf(
            RcBoxLayout(5, 50, START, TOP),
            RcWidthModifier(type, RcFloatWord.literal(0f)),
            RcHeightModifier(type, RcFloatWord.literal(0f)),
            RcLayoutContent(51),
            RcFitBoxLayout(6, 60, START, TOP),
            RcLayoutContent(61),
            RcBoxLayout(7, 70, START, TOP),
            exactWidth(30f),
            exactHeight(20f),
            background(RED),
            RcLayoutContent(71),
            END_CONTAINER,
            END_CONTAINER,
            END_CONTAINER,
            END_CONTAINER,
            END_CONTAINER,
            END_CONTAINER,
          )

        val pixels = render(null, children)
        assertEquals(30, pixels.widthOf(RED), "intrinsic type $type")
        assertEquals(20, pixels.heightOf(RED), "intrinsic type $type")
      }
    }
  }

  test("a flow skips gone children weighs its rows and drops what overflows") {
    // AndroidX `FlowLayout`: a GONE child is no item of a row, a weighted child takes what its row
    // leaves, and a child that would open a line past the height is GONE with everything after it.
    val children =
      listOf(
        RcFlowLayout(5, 50, START, TOP, RcFloatWord.literal(0f), 2, 99),
        exactWidth(100f),
        exactHeight(40f),
        RcLayoutContent(51),
      ) +
        box(6, MAGENTA, 30f, RcVisibilityModifier(GONE_ID)) +
        weighted(7, RED) +
        box(8, GREEN, 50f) +
        box(9, BLUE, 30f) +
        box(10, YELLOW, 30f) +
        box(11, CYAN, 30f) +
        listOf(END_CONTAINER, END_CONTAINER)

    val pixels = render(null, children, prelude = listOf(RcIntegerConstant(GONE_ID, 0)))
    assertFalse(pixels.has(MAGENTA))
    assertEquals(0, pixels.leftOf(RED))
    assertEquals(50, pixels.widthOf(RED))
    assertEquals(50, pixels.leftOf(GREEN))
    assertEquals(0, pixels.topOf(GREEN))
    assertEquals(0, pixels.leftOf(BLUE))
    assertEquals(20, pixels.topOf(BLUE))
    assertEquals(30, pixels.leftOf(YELLOW))
    assertFalse(pixels.has(CYAN))
  }

  test("an intrinsic column sizes its weighted children by their shares") {
    // `CompositionalLinearMeasure.computeLinearIntrinsic`, as Compose's `RowColumnMeasurePolicy`:
    // the weighted children need the largest `intrinsic / weight` times the total weight, so two
    // 20-high children weighted 1 and 2 make the column max(20 / 1, 20 / 2) * 3 = 60, not 40.
    val children =
      listOf(
        RcColumnLayout(5, 50, START, TOP, RcFloatWord.literal(0f)),
        RcHeightModifier(RcDimensionType.INTRINSIC_MIN, RcFloatWord.literal(0f)),
        RcLayoutContent(51),
      ) +
        weightedAround(6, RED, horizontal = false, weight = 1f, inner = 20f) +
        weightedAround(7, GREEN, horizontal = false, weight = 2f, inner = 20f) +
        listOf(END_CONTAINER, END_CONTAINER)

    val pixels = render(null, children)
    assertEquals(0, pixels.topOf(RED))
    assertEquals(20, pixels.heightOf(RED))
    assertEquals(20, pixels.topOf(GREEN))
    assertEquals(40, pixels.heightOf(GREEN))
  }

  test("an intrinsic row counts its gaps once around the weighted shares") {
    // max(40 / 2, 30 / 1) * 3 = 90 for the weights, and the 4 gap on top: 94 wide, split 60 / 30.
    val children =
      listOf(
        RcRowLayout(5, 50, START, TOP, RcFloatWord.literal(4f)),
        RcWidthModifier(RcDimensionType.INTRINSIC_MAX, RcFloatWord.literal(0f)),
        RcLayoutContent(51),
      ) +
        weightedAround(6, RED, horizontal = true, weight = 2f, inner = 40f) +
        weightedAround(7, GREEN, horizontal = true, weight = 1f, inner = 30f) +
        listOf(END_CONTAINER, END_CONTAINER)

    val pixels = render(null, children)
    assertEquals(0, pixels.leftOf(RED))
    assertEquals(60, pixels.widthOf(RED))
    assertEquals(64, pixels.leftOf(GREEN))
    assertEquals(30, pixels.widthOf(GREEN))
  }
}

private class MeasuredPixels(
  val bitmap: Bitmap,
  val width: Int,
  val height: Int,
) {
  private fun points(color: Int) =
    (0 until height).flatMap { y ->
      (0 until width).filter { x -> bitmap.getColor(x, y) == color }.map { x -> x to y }
    }

  fun has(color: Int): Boolean = points(color).isNotEmpty()

  fun topOf(color: Int): Int = points(color).minOf { it.second }

  fun leftOf(color: Int): Int = points(color).minOf { it.first }

  fun widthOf(color: Int): Int =
    points(color).let { p -> p.maxOf { it.first } - p.minOf { it.first } + 1 }

  fun heightOf(color: Int): Int =
    points(color).let { p -> p.maxOf { it.second } - p.minOf { it.second } + 1 }
}

@OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class) private const val SIZE = 100

@OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class) private const val START = 1

@OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class) private const val CENTER = 2

@OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class) private const val TOP = 4

private const val RED = 0xffff0000.toInt()

private const val GREEN = 0xff00ff00.toInt()

private const val BLUE = 0xff0000ff.toInt()

private const val YELLOW = 0xffffff00.toInt()

private const val CYAN = 0xff00ffff.toInt()

private const val MAGENTA = 0xffff00ff.toInt()

@OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class) private const val GONE_ID = 200

private val END_CONTAINER = RcNoArg(RcOpcodes.CONTAINER_END)

/** `width(60).widthIn(max = 30)`: 60 under measure version 5, 30 under version 4. */
private val orderSensitiveChildren =
  listOf(
    RcBoxLayout(5, 50, START, TOP),
    exactWidth(60f),
    RcWidthInModifier(RcFloatWord.literal(0f), RcFloatWord.literal(30f)),
    exactHeight(20f),
    background(RED),
    RcLayoutContent(51),
    END_CONTAINER,
    END_CONTAINER,
  )

private fun render(
  measureVersion: Int?,
  children: List<RcOperation>,
  prelude: List<RcOperation> = emptyList(),
  hostDefault: Int? = null,
): MeasuredPixels {
  val properties =
    listOfNotNull(
      measureVersion?.let {
        RcHeaderProperty(RcHeader.FEATURE_MEASURE_VERSION, RcHeaderValue.IntValue(it))
      },
    )
  val document =
    RcDocument(
      RcHeader(
        RcVersion(1, 0, 0),
        properties,
        legacyWidth = SIZE,
        legacyHeight = SIZE,
        modern = false,
      ),
      prelude +
        listOf(RcRootLayout(1), RcLayoutContent(2), RcBoxLayout(3, 30, START, TOP)) +
        listOf(exactWidth(SIZE.toFloat()), exactHeight(SIZE.toFloat()), RcLayoutContent(4)) +
        children +
        List(4) { END_CONTAINER },
    )
  val scene =
    ImageComposeScene(width = SIZE, height = SIZE, density = Density(1f)) {
      if (hostDefault == null) RcComposePlayer(document)
      else
        CompositionLocalProvider(LocalRcDefaultMeasureVersion provides hostDefault) {
          RcComposePlayer(document)
        }
    }
  try {
    val bitmap = Bitmap().apply { allocN32Pixels(SIZE, SIZE) }
    check(scene.render().readPixels(bitmap))
    return MeasuredPixels(bitmap, SIZE, SIZE)
  } finally {
    scene.close()
  }
}

private fun anchored(componentId: Int, color: Int, line: RcFloatWord?): List<RcOperation> =
  listOfNotNull(
    RcBoxLayout(componentId, componentId * 10, START, TOP),
    exactWidth(20f),
    exactHeight(20f),
    line?.let { RcAlignByModifier(it, 0) },
    background(color),
    RcLayoutContent(componentId * 10 + 1),
    END_CONTAINER,
    END_CONTAINER,
  )

private fun box(
  componentId: Int,
  color: Int,
  width: Float,
  vararg extra: RcOperation,
): List<RcOperation> =
  listOf(
    RcBoxLayout(componentId, componentId * 10, START, TOP),
    exactWidth(width),
    exactHeight(20f),
    *extra,
    background(color),
    RcLayoutContent(componentId * 10 + 1),
    END_CONTAINER,
    END_CONTAINER,
  )

private fun weighted(componentId: Int, color: Int): List<RcOperation> =
  listOf(
    RcBoxLayout(componentId, componentId * 10, START, TOP),
    RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(1f)),
    exactHeight(20f),
    background(color),
    RcLayoutContent(componentId * 10 + 1),
    END_CONTAINER,
    END_CONTAINER,
  )

/** A child weighted [weight] on its parent's axis, holding a box [inner] long on that axis. */
private fun weightedAround(
  componentId: Int,
  color: Int,
  horizontal: Boolean,
  weight: Float,
  inner: Float,
): List<RcOperation> =
  listOf(
    RcBoxLayout(componentId, componentId * 10, START, TOP),
    if (horizontal) RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(weight))
    else exactWidth(20f),
    if (horizontal) exactHeight(20f)
    else RcHeightModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(weight)),
    background(color),
    RcLayoutContent(componentId * 10 + 1),
    RcBoxLayout(componentId * 10 + 2, componentId * 10 + 3, START, TOP),
    if (horizontal) exactWidth(inner) else exactWidth(20f),
    if (horizontal) exactHeight(20f) else exactHeight(inner),
    RcLayoutContent(componentId * 10 + 4),
    END_CONTAINER,
    END_CONTAINER,
    END_CONTAINER,
    END_CONTAINER,
  )

private fun background(color: Int) =
  RcBackgroundModifier(
    flags = 0,
    colorId = 0,
    reserved1 = 0,
    reserved2 = 0,
    red = RcFloatWord.literal(((color shr 16) and 0xff) / 255f),
    green = RcFloatWord.literal(((color shr 8) and 0xff) / 255f),
    blue = RcFloatWord.literal((color and 0xff) / 255f),
    alpha = RcFloatWord.literal(1f),
    shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
  )

private fun exactWidth(value: Float) =
  RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(value))

private fun exactHeight(value: Float) =
  RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(value))
