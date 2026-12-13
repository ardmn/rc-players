package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsiblePriorityModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFlowLayout
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutCompute
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

class RcLayoutRenderTest {
  @Test fun roundingKeepsTheWeightedMinimumInRows() = checkRoundedWeightedMinimum(horizontal = true)

  @Test
  fun roundingKeepsTheWeightedMinimumInColumns() = checkRoundedWeightedMinimum(horizontal = false)

  private fun checkRoundedWeightedMinimum(horizontal: Boolean) {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val rowWidth = if (horizontal) 10 else 20
    val rowHeight = if (horizontal) 20 else 10
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val blue = 0xff0000ff.toInt()
    fun weight(value: Float): RcOperation =
      if (horizontal) RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(value))
      else RcHeightModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(value))
    val minimum: RcOperation =
      if (horizontal) RcWidthInModifier(RcFloatWord.literal(5f), RcFloatWord.literal(-1f))
      else RcHeightInModifier(RcFloatWord.literal(5f), RcFloatWord.literal(-1f))
    val crossSize = if (horizontal) height(20f) else width(20f)
    val layout =
      if (horizontal) RcRowLayout(3, -1, 1, 4, RcFloatWord.literal(0f))
      else RcColumnLayout(3, -1, 1, 4, RcFloatWord.literal(0f))
    val document =
      RcDocument(
        RcHeader(
          RcVersion(1, 0, 0),
          legacyWidth = rowWidth,
          legacyHeight = rowHeight,
          modern = false,
        ),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          layout,
          width(rowWidth.toFloat()),
          height(rowHeight.toFloat()),
          RcLayoutContent(4),
          RcBoxLayout(5, -1, 1, 4),
          weight(2f),
          minimum,
          crossSize,
          solidBackground(1f, 0f, 0f),
          end,
          RcBoxLayout(6, -1, 1, 4),
          weight(1f),
          crossSize,
          solidBackground(0f, 1f, 0f),
          end,
          RcBoxLayout(7, -1, 1, 4),
          weight(1f),
          crossSize,
          solidBackground(0f, 0f, 1f),
          end,
          end,
          end,
          end,
          end,
        ),
      )
    val scene =
      ImageComposeScene(width = rowWidth, height = rowHeight, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(rowWidth, rowHeight) }
      check(scene.render().readPixels(bitmap))
      val colors =
        (0 until 10).map { main ->
          if (horizontal) bitmap.getColor(main, 10) else bitmap.getColor(10, main)
        }
      assertEquals(5, colors.count { it == red })
      assertEquals(
        listOf(2, 3),
        listOf(colors.count { it == green }, colors.count { it == blue }).sorted(),
      )
    } finally {
      scene.close()
    }
  }

  @Test
  fun rowKeepsItsFixedSpacingWhenTheConstrainedWeightIsGone() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 20, modern = false),
        listOf(
          RcIntegerConstant(42, 0),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcRowLayout(3, -1, 1, 2, RcFloatWord.literal(10f)),
          width(100f),
          height(20f),
          RcLayoutContent(4),
          RcBoxLayout(5, -1, 1, 4),
          width(60f),
          height(10f),
          solidBackground(0f, 1f, 0f),
          end,
          RcBoxLayout(6, -1, 1, 4),
          RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(1f)),
          RcWidthInModifier(RcFloatWord.literal(30f), RcFloatWord.literal(-1f)),
          RcVisibilityModifier(42),
          end,
          RcBoxLayout(7, -1, 1, 4),
          width(40f),
          height(10f),
          solidBackground(1f, 0f, 0f),
          end,
          end,
          end,
          end,
          end,
        ),
      )
    val scene =
      ImageComposeScene(width = 120, height = 20, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(120, 20) }
      check(scene.render().readPixels(bitmap))
      assertEquals((70 until 100).toList(), (0 until 120).filter { bitmap.getColor(it, 10) == red })
    } finally {
      scene.close()
    }
  }

  @Test
  fun fillMaxWidthPreservesItsFraction() {
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 40, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(0.5f)),
          height(20f),
          solidBackground(1f, 0f, 0f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 40, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(100, 40) }
      check(scene.render().readPixels(bitmap))

      assertEquals(red, bitmap.getColor(49, 10))
      assertEquals(0, bitmap.getColor(51, 10))
    } finally {
      scene.close()
    }
  }

  @Test
  fun rootStateOperationsFeedComponentModifiers() {
    val grey = 0xffb0b0b0.toInt()
    val blue = 0xff2196f3.toInt()
    val progressId = 46
    val colorId = 47
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 24, modern = false),
        listOf(
          RcRootLayout(1),
          RcColorConstant(44, grey),
          RcColorConstant(45, blue),
          ee.schimke.composeai.rcplayer.protocol.RcFloatExpression(
            progressId,
            listOf(RcFloatWord.literal(0f)),
            animation = listOf(RcFloatWord.literal(0.2f)),
          ),
          RcColorExpression(
            colorId,
            RcColorExpression.ID_ID_INTERPOLATE,
            44,
            45,
            RcFloatWord(0x7fc00000 or progressId).bits,
          ),
          RcBoxLayout(3, 30, 1, 4),
          width(40f),
          height(24f),
          RcBackgroundModifier(
            flags = RcBackgroundModifier.COLOR_REFERENCE_FLAG,
            colorId = colorId,
            reserved1 = 0,
            reserved2 = 0,
            red = RcFloatWord.literal(0f),
            green = RcFloatWord.literal(0f),
            blue = RcFloatWord.literal(0f),
            alpha = RcFloatWord.literal(0f),
            shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
          ),
          RcLayoutContent(4),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 40, height = 24, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(40, 24) }
      check(scene.render(0L).readPixels(bitmap))

      assertEquals(grey, bitmap.getColor(20, 12))
    } finally {
      scene.close()
    }
  }

  @Test
  fun weightedRowAddsSpacingAfterDistributingTheFullRemainingWidth() {
    val red = 0xffff0000.toInt()
    val child = { componentId: Int ->
      listOf<RcOperation>(
        RcBoxLayout(componentId, componentId * 10, 1, 4),
        RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(1f)),
        height(20f),
        solidBackground(red = 1f, green = 0f, blue = 0f),
        RcLayoutContent(componentId * 10 + 1),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      )
    }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 20, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcRowLayout(3, 30, 1, 4, RcFloatWord.literal(8f)),
          width(100f),
          height(20f),
          RcLayoutContent(4),
        ) +
          child(5) +
          child(6) +
          child(7) +
          child(8) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 100, height = 20, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(100, 20) }
      check(scene.render(0L).readPixels(bitmap))

      assertEquals(red, bitmap.getColor(24, 10), "each weight receives 25px")
      assertEquals(0, bitmap.getColor(25, 10), "the 8px visual gap follows the first weight")
      assertEquals(0, bitmap.getColor(95, 10), "the fourth child begins only after the third gap")
      assertEquals(red, bitmap.getColor(99, 10), "the overflowing fourth child remains clipped")
    } finally {
      scene.close()
    }
  }

  @Test
  fun paddingBeforeExactSizePositionsSubsequentPaint() {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 24, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcBoxLayout(3, 30, 1, 4),
          width(40f),
          height(24f),
          RcLayoutContent(4),
          RcBoxLayout(5, 50, 1, 4),
          RcPaddingModifier(
            RcFloatWord.literal(18f),
            RcFloatWord.literal(2f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
          ),
          width(16f),
          height(16f),
          solidBackground(red = 1f, green = 1f, blue = 1f),
          RcLayoutContent(6),
        ) + List(6) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 40, height = 24, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(40, 24) }
      check(scene.render(0L).readPixels(bitmap))

      assertEquals(0, bitmap.getColor(17, 10))
      assertEquals(0xffffffff.toInt(), bitmap.getColor(18, 2))
      assertEquals(0xffffffff.toInt(), bitmap.getColor(33, 17))
      assertEquals(0, bitmap.getColor(34, 10))
    } finally {
      scene.close()
    }
  }

  /**
   * A card with a margin before it (padding, then its solid `background`, then a
   * `background(brush)` drawn over it, then its content padding): the brush's canvas stream paints
   * over the solid background, as the reference paints `CanvasOperations` after every modifier, and
   * from the component's own origin, every padding undone.
   */
  @Test
  fun canvasDecorationAfterAnEndMarginPaintsOverTheBackground() {
    val bitmap = renderMarginCard(marginLeft = 0f, marginTop = 0f, marginRight = 20f)
    assertEquals(PURPLE, bitmap.getColor(5, 5), "the brush paints over the background")
    assertEquals(GRAY, bitmap.getColor(60, 30), "the background shows where the brush doesn't")
  }

  @Test
  fun canvasDecorationAfterALeadingMarginStartsAtTheComponentsOrigin() {
    // A left and top margin: the brush draws from the component's origin, not shifted into it.
    val bitmap = renderMarginCard(marginLeft = 20f, marginTop = 10f, marginRight = 0f)
    assertEquals(PURPLE, bitmap.getColor(30, 30), "the brush paints over the background")
    assertEquals(PURPLE, bitmap.getColor(35, 30), "the brush is 40 wide from the origin, not 20")
    assertEquals(GRAY, bitmap.getColor(45, 30), "the brush stops 40 from the origin")
  }

  private fun renderMarginCard(marginLeft: Float, marginTop: Float, marginRight: Float): Bitmap {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 60, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(100f),
          height(60f),
          RcPaddingModifier(
            RcFloatWord.literal(marginLeft),
            RcFloatWord.literal(marginTop),
            RcFloatWord.literal(marginRight),
            RcFloatWord.literal(0f),
          ),
          RcBackgroundModifier(
            flags = 0,
            colorId = 0,
            reserved1 = 0,
            reserved2 = 0,
            red = RcFloatWord.literal(0.5f),
            green = RcFloatWord.literal(0.5f),
            blue = RcFloatWord.literal(0.5f),
            alpha = RcFloatWord.literal(1f),
            shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
          ),
          RcNoArg(RcOpcodes.MODIFIER_DRAW_CONTENT),
          RcPaddingModifier(
            RcFloatWord.literal(10f),
            RcFloatWord.literal(10f),
            RcFloatWord.literal(10f),
            RcFloatWord.literal(10f),
          ),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, PURPLE)),
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(40f),
            RcFloatWord.literal(60f),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 60, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(100, 60) }
      check(scene.render().readPixels(bitmap))
      return bitmap
    } finally {
      scene.close()
    }
  }

  @Test
  fun canvasDecorationPaintsAtFullBoundsBeforeContentPadding() {
    val purple = 0xff3b3444.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 60, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(100f),
          height(60f),
          RcPaddingModifier(
            RcFloatWord.literal(20f),
            RcFloatWord.literal(10f),
            RcFloatWord.literal(20f),
            RcFloatWord.literal(10f),
          ),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, purple)),
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(100f),
            RcFloatWord.literal(60f),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 60, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(100, 60) }
      check(scene.render().readPixels(bitmap))

      assertEquals(purple, bitmap.getColor(5, 5), "decoration must not start at the padding inset")
      assertEquals(purple, bitmap.getColor(95, 55), "decoration must cover the full component")
    } finally {
      scene.close()
    }
  }

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun marqueeClipsAndScrollsOverflowingLayoutContent() =
    runSkikoComposeUiTest(size = Size(80f, 20f), density = Density(1f)) {
      val red = 0xffff0000.toInt()
      val blue = 0xff0000ff.toInt()
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 80, legacyHeight = 20, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            RcRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
            width(40f),
            height(20f),
            RcMarqueeModifier(
              iterations = 1,
              animationMode = 0,
              repeatDelayMillis = RcFloatWord.literal(0f),
              initialDelayMillis = RcFloatWord.literal(0f),
              spacing = RcFloatWord.literal(0f),
              velocity = RcFloatWord.literal(40f),
            ),
            RcLayoutContent(4),
          ) +
            canvas(5, 40f, red) +
            canvas(6, 40f, blue) +
            List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
        )
      mainClock.autoAdvance = false
      // Pinned like a real host: a bare player wraps to its 40 px row, and the probe at x = 60
      // needs
      // the 80 px window.
      setContent { RcComposePlayer(document, Modifier.fillMaxSize()) }
      mainClock.advanceTimeByFrame()

      val atRest = onRoot().captureToImage().toPixelMap()
      assertEquals(red, atRest[30, 10].toArgb())
      assertEquals(0, atRest[60, 10].toArgb(), "blue overflow must be clipped to the marquee width")

      // 40 dp/s with no initial delay: 750 ms on, the content has moved 30 px and blue shows at x =
      // 30.
      mainClock.advanceTimeBy(750)
      val scrolled = onRoot().captureToImage().toPixelMap()
      assertEquals(blue, scrolled[30, 10].toArgb(), "the marquee must scroll as the clock advances")
      assertEquals(0, scrolled[60, 10].toArgb(), "scrolled content stays clipped")
    }

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun verticalScrollRevealsOverflowingContent() =
    runSkikoComposeUiTest(
      size = androidx.compose.ui.geometry.Size(40f, 40f),
      density = Density(1f),
    ) {
      val reference: (Int) -> RcFloatWord = { RcFloatWord(0x7fc00000 or it) }
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            ee.schimke.composeai.rcplayer.protocol.RcColumnLayout(
              3,
              30,
              1,
              4,
              RcFloatWord.literal(0f),
            ),
            width(40f),
            height(40f),
            RcScrollModifier(
              RcScrollModifier.VERTICAL,
              reference(41),
              reference(42),
              reference(43),
            ),
            RcTouchExpression(
              id = 41,
              defaultValue = RcFloatWord.literal(0f),
              min = RcFloatWord.literal(0f),
              max = reference(42),
              velocityId = RcFloatWord.literal(Float.NaN),
              touchEffects = 0,
              expression = listOf(reference(14)),
              stopMode = RcTouchExpression.STOP_INSTANTLY,
              stopSpec = emptyList(),
              easingSpec = emptyList(),
            ),
            end,
            RcLayoutContent(4),
            RcCanvasLayout(5, 50),
            width(40f),
            height(40f),
            solidBackground(1f, 0f, 0f),
            end,
            RcCanvasLayout(6, 60),
            width(40f),
            height(40f),
            solidBackground(0f, 0f, 1f),
            end,
            end,
            end,
            end,
            end,
          ),
        )
      setContent { RcComposePlayer(document) }
      onRoot().performTouchInput { swipeUp(startY = 35f, endY = 5f, durationMillis = 100L) }

      assertEquals(0xff0000ff.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())
    }

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun nestedVerticalScrollWrapsContentAndDelegatesScrollToOuter() =
    runSkikoComposeUiTest(
      size = androidx.compose.ui.geometry.Size(40f, 40f),
      density = Density(1f),
    ) {
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            ee.schimke.composeai.rcplayer.protocol.RcColumnLayout(
              3,
              30,
              1,
              4,
              RcFloatWord.literal(0f),
            ),
            width(40f),
            height(40f),
            scrollModifier(RcScrollModifier.VERTICAL, 41),
            end,
            RcLayoutContent(4),
            ee.schimke.composeai.rcplayer.protocol.RcColumnLayout(
              5,
              50,
              1,
              4,
              RcFloatWord.literal(0f),
            ),
            width(40f),
            scrollModifier(RcScrollModifier.VERTICAL, 51),
            end,
            RcLayoutContent(6),
            RcCanvasLayout(7, 70),
            width(40f),
            height(40f),
            solidBackground(1f, 0f, 0f),
            end,
            RcCanvasLayout(8, 80),
            width(40f),
            height(40f),
            solidBackground(0f, 0f, 1f),
            end,
            end,
            end,
            end,
            end,
            end,
            end,
          ),
        )
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) { RcComposePlayer(document) }
      }
      assertEquals(0xffff0000.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())

      onRoot().performTouchInput { swipeUp(startY = 35f, endY = 5f, durationMillis = 100L) }

      val offsets =
        onAllNodes(SemanticsMatcher.keyIsDefined(RcScrollOffsetKey)).fetchSemanticsNodes().map {
          it.config[RcScrollOffsetKey].y
        }
      assertEquals(2, offsets.size)
      assertTrue(offsets[0] < 0f, "outer scroller must move, offsets=$offsets")
      assertEquals(
        0f,
        offsets[1],
        absoluteTolerance = 0f,
        message = "inner unbounded scroller must wrap with zero scroll",
      )
      assertEquals(0xff0000ff.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())
    }

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun nestedHorizontalScrollWrapsContentAndDelegatesScrollToOuter() =
    runSkikoComposeUiTest(
      size = androidx.compose.ui.geometry.Size(40f, 40f),
      density = Density(1f),
    ) {
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            RcRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
            width(40f),
            height(40f),
            scrollModifier(RcScrollModifier.HORIZONTAL, 41),
            end,
            RcLayoutContent(4),
            RcRowLayout(5, 50, 1, 4, RcFloatWord.literal(0f)),
            height(40f),
            scrollModifier(RcScrollModifier.HORIZONTAL, 51),
            end,
            RcLayoutContent(6),
            RcCanvasLayout(7, 70),
            width(40f),
            height(40f),
            solidBackground(1f, 0f, 0f),
            end,
            RcCanvasLayout(8, 80),
            width(40f),
            height(40f),
            solidBackground(0f, 0f, 1f),
            end,
            end,
            end,
            end,
            end,
            end,
            end,
          ),
        )
      setContent { RcComposePlayer(document) }
      assertEquals(0xffff0000.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())

      onRoot().performTouchInput { swipeLeft(startX = 35f, endX = 5f, durationMillis = 100L) }

      assertEquals(0xff0000ff.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())
    }

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun nestedBoundedVerticalScrollStillScrollsIndependently() =
    runSkikoComposeUiTest(
      size = androidx.compose.ui.geometry.Size(40f, 40f),
      density = Density(1f),
    ) {
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            ee.schimke.composeai.rcplayer.protocol.RcColumnLayout(
              3,
              30,
              1,
              4,
              RcFloatWord.literal(0f),
            ),
            width(40f),
            height(40f),
            scrollModifier(RcScrollModifier.VERTICAL, 41),
            end,
            RcLayoutContent(4),
            ee.schimke.composeai.rcplayer.protocol.RcColumnLayout(
              5,
              50,
              1,
              4,
              RcFloatWord.literal(0f),
            ),
            width(40f),
            height(40f),
            scrollModifier(RcScrollModifier.VERTICAL, 51),
            end,
            RcLayoutContent(6),
            RcCanvasLayout(7, 70),
            width(40f),
            height(40f),
            solidBackground(1f, 0f, 0f),
            end,
            RcCanvasLayout(8, 80),
            width(40f),
            height(40f),
            solidBackground(0f, 0f, 1f),
            end,
            end,
            end,
            end,
            RcCanvasLayout(9, 90),
            width(40f),
            height(40f),
            solidBackground(0f, 1f, 0f),
            end,
            end,
            end,
            end,
          ),
        )
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) { RcComposePlayer(document) }
      }
      assertEquals(0xffff0000.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())

      onRoot().performTouchInput { swipeUp(startY = 35f, endY = 5f, durationMillis = 100L) }

      val offsets =
        onAllNodes(SemanticsMatcher.keyIsDefined(RcScrollOffsetKey)).fetchSemanticsNodes().map {
          it.config[RcScrollOffsetKey].y
        }
      assertEquals(2, offsets.size)
      assertEquals(
        0f,
        offsets[0],
        absoluteTolerance = 0f,
        message = "outer scroller must wait while bounded inner scroller moves",
      )
      assertTrue(
        offsets[1] < 0f,
        "bounded inner scroller must scroll independently, offsets=$offsets",
      )
      assertEquals(0xff0000ff.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())
    }

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun verticalScrollInsideHostVerticalScrollWrapsWithoutCrashing() =
    runSkikoComposeUiTest(
      size = androidx.compose.ui.geometry.Size(40f, 40f),
      density = Density(1f),
    ) {
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            ee.schimke.composeai.rcplayer.protocol.RcColumnLayout(
              3,
              30,
              1,
              4,
              RcFloatWord.literal(0f),
            ),
            width(40f),
            scrollModifier(RcScrollModifier.VERTICAL, 41),
            end,
            RcLayoutContent(4),
            RcCanvasLayout(5, 50),
            width(40f),
            height(40f),
            solidBackground(1f, 0f, 0f),
            end,
            RcCanvasLayout(6, 60),
            width(40f),
            height(40f),
            solidBackground(0f, 0f, 1f),
            end,
            end,
            end,
            end,
            end,
          ),
        )
      setContent {
        Box(Modifier.size(40.dp).verticalScroll(rememberScrollState())) {
          RcComposePlayer(document)
        }
      }
      assertEquals(0xffff0000.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())

      onRoot().performTouchInput { swipeUp(startY = 35f, endY = 5f, durationMillis = 100L) }

      assertEquals(0xff0000ff.toInt(), onRoot().captureToImage().toPixelMap()[20, 20].toArgb())
    }

  private fun scrollModifier(direction: Int, baseId: Int) =
    RcScrollModifier(
      direction,
      RcFloatWord(0x7fc00000 or baseId),
      RcFloatWord(0x7fc00000 or (baseId + 1)),
      RcFloatWord(0x7fc00000 or (baseId + 2)),
    )

  @Test
  fun layoutComputePositionMovesRenderedComponent() {
    val blue = 0xff0000ff.toInt()
    val operations =
      listOf<RcOperation>(
        RcDynamicFloatList(42, RcFloatWord.literal(6f)),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcCanvasLayout(3, 30),
        width(20f),
        height(20f),
        RcLayoutCompute(RcLayoutCompute.POSITION, 42, animateChanges = false),
        RcUpdateDynamicFloatList(42, RcFloatWord.literal(0f), RcFloatWord.literal(30f)),
        RcUpdateDynamicFloatList(42, RcFloatWord.literal(1f), RcFloatWord.literal(25f)),
        RcNoArg(RcOpcodes.CONTAINER_END),
        solidBackground(red = 0f, green = 0f, blue = 1f),
      ) + List(3) { RcNoArg(RcOpcodes.CONTAINER_END) }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 80, legacyHeight = 80, modern = false),
        operations,
      )
    val scene =
      ImageComposeScene(width = 80, height = 80, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(80, 80) }
      check(image.readPixels(bitmap))
      val pixels =
        (0 until 80).flatMap { y ->
          (0 until 80).mapNotNull { x -> if (bitmap.getColor(x, y) == blue) x to y else null }
        }

      assertEquals(30, pixels.minOf { it.first })
      assertEquals(25, pixels.minOf { it.second })
      assertEquals(20 * 20, pixels.size)
    } finally {
      scene.close()
    }
  }

  @Test
  fun layoutComputeMeasureChangesRenderedComponentBounds() {
    val red = 0xffff0000.toInt()
    val operations =
      listOf<RcOperation>(
        RcDynamicFloatList(42, RcFloatWord.literal(6f)),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcCanvasLayout(3, 30),
        width(60f),
        height(50f),
        RcLayoutCompute(RcLayoutCompute.MEASURE, 42, animateChanges = false),
        RcUpdateDynamicFloatList(42, RcFloatWord.literal(2f), RcFloatWord.literal(24f)),
        RcUpdateDynamicFloatList(42, RcFloatWord.literal(3f), RcFloatWord.literal(18f)),
        RcNoArg(RcOpcodes.CONTAINER_END),
        solidBackground(red = 1f, green = 0f, blue = 0f),
      ) + List(3) { RcNoArg(RcOpcodes.CONTAINER_END) }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 80, legacyHeight = 80, modern = false),
        operations,
      )
    val scene =
      ImageComposeScene(width = 80, height = 80, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(80, 80) }
      check(image.readPixels(bitmap))
      val redPixels =
        (0 until 80).sumOf { y -> (0 until 80).count { x -> bitmap.getColor(x, y) == red } }

      assertEquals(24 * 18, redPixels)
    } finally {
      scene.close()
    }
  }

  /**
   * A host float array over a layout computation's bounds list replaces what the body returns. One
   * too short to hold a box, or a body that computes a position that is not finite, leaves the
   * component as measured — what the native Swift player does — instead of failing the layout pass
   * on `values[2]` or `roundToInt()`.
   */
  @Test
  fun aBoundsListTooShortOrNotFiniteLeavesTheComponentAsMeasured() {
    val red = 0xffff0000.toInt()
    fun document(type: Int = RcLayoutCompute.MEASURE, vararg body: RcOperation) =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 80, legacyHeight = 80, modern = false),
        listOf<RcOperation>(
          RcDynamicFloatList(42, RcFloatWord.literal(6f)),
          RcNamedVariable(42, RcNamedVariable.FLOAT_ARRAY_TYPE, "bounds"),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(60f),
          height(50f),
          RcLayoutCompute(type, 42, animateChanges = false),
        ) +
          body +
          listOf(
            RcNoArg(RcOpcodes.CONTAINER_END),
            solidBackground(red = 1f, green = 0f, blue = 0f),
          ) +
          List(3) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    fun redPixels(document: RcDocument, bounds: List<Float>?): Int {
      val namedValues = mutableStateMapOf<String, RcNamedValue>()
      if (bounds != null) namedValues["bounds"] = RcNamedValue.FloatArrayValue(bounds)
      val scene =
        ImageComposeScene(width = 80, height = 80, density = Density(1f)) {
          RcComposePlayer(document, namedValues = namedValues)
        }
      try {
        val image = scene.render()
        val bitmap = Bitmap().apply { allocN32Pixels(80, 80) }
        check(image.readPixels(bitmap))
        return (0 until 80).sumOf { y -> (0 until 80).count { x -> bitmap.getColor(x, y) == red } }
      } finally {
        scene.close()
      }
    }
    val plain = document()
    // A usable host list is applied (the control); a short one leaves the component as measured.
    assertEquals(24 * 18, redPixels(plain, listOf(0f, 0f, 24f, 18f, 80f, 80f)))
    assertEquals(60 * 50, redPixels(plain, listOf(1f)))
    assertEquals(60 * 50, redPixels(plain, listOf(0f, 0f, 24f)))
    // A body that computes a position that is not finite (a host array cannot hold one: it is
    // refused first, see `RcNamedValueOverrideTest`) leaves the component where it was, rather
    // than placing it at `Int.MAX_VALUE`, off screen.
    val infinite =
      document(
        RcLayoutCompute.POSITION,
        RcUpdateDynamicFloatList(
          42,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(Float.POSITIVE_INFINITY),
        ),
      )
    assertEquals(60 * 50, redPixels(infinite, null))
  }

  @Test
  fun rowAlignByFirstBaselineMovesTheSmallerTextComponentDown() {
    val green = 0xff00ff00.toInt()
    val red = 0xffff0000.toInt()
    val operations =
      listOf<RcOperation>(
        RcTextData(10, "A"),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
        width(80f),
        height(80f),
        RcLayoutContent(4),
        textLayout(5, 10, 10f),
        width(40f),
        height(20f),
        RcAlignByModifier(RcFloatWord(0x7fc00001), 0),
        solidBackground(red = 0f, green = 1f, blue = 0f),
        RcNoArg(RcOpcodes.CONTAINER_END),
        textLayout(6, 10, 30f),
        width(40f),
        height(50f),
        RcAlignByModifier(RcFloatWord(0x7fc00001), 0),
        solidBackground(red = 1f, green = 0f, blue = 0f),
        RcNoArg(RcOpcodes.CONTAINER_END),
      ) + List(4) { RcNoArg(RcOpcodes.CONTAINER_END) }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 80, legacyHeight = 80, modern = false),
        operations,
      )
    val scene =
      ImageComposeScene(width = 80, height = 80, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(80, 80) }
      check(image.readPixels(bitmap))
      fun topOf(color: Int): Int =
        (0 until 80).first { y -> (0 until 80).any { x -> bitmap.getColor(x, y) == color } }

      assertTrue(topOf(green) > topOf(red))
    } finally {
      scene.close()
    }
  }

  @Test
  fun collapsibleSelectionUsesAndroidXPriorityOrderAndFirstOverflowCutoff() {
    assertContentEquals(
      booleanArrayOf(false, true, true),
      selectCollapsibleChildren(
        mainSizes = listOf(40, 40, 20),
        priorities = listOf(1f, 3f, 2f),
        maximumMain = 70,
      ),
    )
    assertContentEquals(
      booleanArrayOf(true, false),
      selectCollapsibleChildren(
        mainSizes = listOf(60, 20),
        priorities = listOf(Float.MAX_VALUE, 100f),
        maximumMain = 70,
      ),
    )
  }

  @Test
  fun collapsibleRowRetainsRankedChildrenButPlacesThemInWireOrder() {
    assertCollapsiblePixels(horizontal = true)
  }

  @Test
  fun collapsibleColumnRetainsRankedChildrenButPlacesThemInWireOrder() {
    assertCollapsiblePixels(horizontal = false)
  }

  @Test
  fun wrappedCoreTextIsAsWideAsItsWidestLine() {
    // Compose lays wrapped text out across the whole available width and reports that width;
    // AndroidX's CoreText reports its widest line. The background shows which: two words that
    // wrap onto two lines must leave the right-hand side of the 100 px root unpainted.
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 60, modern = false),
        listOf(
          RcTextData(10, "WWWW WWWW"),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCoreText(
            textId = 10,
            properties =
              listOf(
                RcTextStyleProperty.IntValue(1, 3),
                RcTextStyleProperty.IntValue(2, 30),
                RcTextStyleProperty.IntValue(3, 0xff000000.toInt()),
                RcTextStyleProperty.FloatValue(5, RcFloatWord.literal(16f)),
              ),
          ),
          solidBackground(red = 1f, green = 0f, blue = 0f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 60, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 60) }
      check(image.readPixels(bitmap))
      val red = 0xffff0000.toInt()
      val rightmostRed =
        (0 until 100).last { x -> (0 until 60).any { bitmap.getColor(x, it) == red } }
      val lowestRed = (0 until 60).last { y -> (0 until 100).any { bitmap.getColor(it, y) == red } }

      assertTrue(lowestRed > 20, "the text did not wrap onto a second line")
      assertTrue(rightmostRed < 90, "the background spans ${rightmostRed + 1} px, the whole width")
    } finally {
      scene.close()
    }
  }

  @Test
  fun aFillWrittenWithAPlainNaNFillsItsParent() {
    // AndroidX writes FILL with the quiet NaN 0x7fc00000 when there is no fraction. Its payload is
    // 0, which `Utils.isVariable` rejects as a reference; reading it as slot 0 gave a fraction of 0
    // and a 0 x 0 box, so neither its background nor its click target existed.
    val plainNaN = RcFloatWord(0x7fc00000)
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 30, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcBoxLayout(3, 30, 1, 4),
          RcWidthModifier(RcDimensionType.FILL, plainNaN),
          RcHeightModifier(RcDimensionType.FILL, plainNaN),
          solidBackground(red = 1f, green = 0f, blue = 0f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 40, height = 30, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(40, 30) }
      check(image.readPixels(bitmap))

      assertEquals(0xffff0000.toInt(), bitmap.getColor(1, 1))
      assertEquals(0xffff0000.toInt(), bitmap.getColor(38, 28))
    } finally {
      scene.close()
    }
  }

  @Test
  fun aCollapsibleRowThatKeepsNothingIsGoneBackgroundAndAll() {
    // AndroidX marks the container itself GONE when none of its children fit
    // (`computeVisibleChildren`), so it paints nothing — its own background included — and takes
    // no space. Dropping only the children left a blue 60 x 100 slab behind.
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 100, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCollapsibleRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
          width(60f),
          height(100f),
          solidBackground(red = 0f, green = 0f, blue = 1f),
          RcLayoutContent(4),
        ) +
          collapsibleCanvas(
            5,
            100f,
            0xffff0000.toInt(),
            RcCollapsiblePriorityModifier.HORIZONTAL,
            1f,
          ) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 60, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(60, 100) }
      check(image.readPixels(bitmap))

      assertEquals(0, bitmap.getColor(5, 5))
      assertEquals(0, bitmap.getColor(55, 95))
    } finally {
      scene.close()
    }
  }

  @Test
  fun aVisibilityNamingTheLiteralVisibleIdShowsTheComponent() {
    // `Visibility.VISIBLE` written as the bare id 1, with no integer declared there: AndroidX reads
    // an unset id below 42 as its own value, so the component shows.
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
        listOf(RcRootLayout(1), RcLayoutContent(2)) +
          visibilityCanvas(5, 0xffff0000.toInt(), visibilityId = 1) +
          List(2) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 40, height = 40, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(40, 40) }
      check(scene.render().readPixels(bitmap))

      assertEquals(0xffff0000.toInt(), bitmap.getColor(5, 5))
    } finally {
      scene.close()
    }
  }

  @Test
  fun aCollapsibleRowWhoseChildrenAreAllGoneIsGoneToo() {
    // A GONE child measures nothing, so it always "fits" and is kept — but it shows nothing, so a
    // row that keeps only GONE children has nothing to show and must not paint its background.
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 100, modern = false),
        listOf(
          RcIntegerConstant(42, 0),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCollapsibleRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
          width(60f),
          height(100f),
          solidBackground(red = 0f, green = 0f, blue = 1f),
          RcLayoutContent(4),
        ) +
          visibilityCanvas(5, 0xffff0000.toInt(), visibilityId = 42) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 60, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(60, 100) }
      check(scene.render().readPixels(bitmap))

      assertEquals(0, bitmap.getColor(55, 95))
    } finally {
      scene.close()
    }
  }

  @Test
  fun collapsibleRowDropsAChildWiderThanItselfInsteadOfSqueezingIt() {
    // AndroidX's fit test measures each child with the main axis unbounded, so a 100px child is
    // 100px and does not fit a 60px row. Measuring within the row clamped it to 60 — exactly the
    // space available — so it always fit, and was drawn squeezed where AndroidX draws nothing.
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 100, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCollapsibleRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
          width(60f),
          height(100f),
          RcLayoutContent(4),
        ) +
          collapsibleCanvas(5, 100f, red, RcCollapsiblePriorityModifier.HORIZONTAL, 1f) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 60, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(60, 100) }
      check(image.readPixels(bitmap))

      assertEquals(0, bitmap.getColor(5, 5))
      assertEquals(0, bitmap.getColor(55, 95))
    } finally {
      scene.close()
    }
  }

  @Test
  fun collapsibleColumnDistributesWeightedChildrenProportionally() {
    checkCollapsibleWeights(size = 60, first = 1f, second = 2f, split = 20)
  }

  @Test
  fun collapsibleColumnKeepsFloatRoundingAtTheWeightBoundary() {
    checkCollapsibleWeights(size = 55, first = 3f, second = 8f, split = 15)
  }

  private fun checkCollapsibleWeights(size: Int, first: Float, second: Float, split: Int) {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 30, legacyHeight = size, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCollapsibleColumnLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
          width(30f),
          height(size.toFloat()),
          RcLayoutContent(4),
        ) +
          weightedCollapsibleBox(5, 30f, 1f, 0f, 0f, first) +
          weightedCollapsibleBox(6, 30f, 0f, 0f, 1f, second) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 30, height = size, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(30, size) }
      check(image.readPixels(bitmap))

      assertEquals(0xffff0000.toInt(), bitmap.getColor(5, split - 1))
      assertEquals(0xff0000ff.toInt(), bitmap.getColor(5, split))
    } finally {
      scene.close()
    }
  }

  @Test
  fun collapsibleColumnChargesSpacingBeforeDistributingWeights() {
    // The gaps between retained children come out of the space the weights divide. Charging only
    // the unweighted sizes made the shares fill the whole axis, and the last child was clipped by
    // exactly the total gap.
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 30, legacyHeight = 60, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCollapsibleColumnLayout(3, 30, 1, 4, RcFloatWord.literal(10f)),
          width(30f),
          height(60f),
          RcLayoutContent(4),
        ) +
          weightedCollapsibleBox(5, 30f, 1f, 0f, 0f, 1f) +
          weightedCollapsibleBox(6, 30f, 0f, 0f, 1f, 2f) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 30, height = 60, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(30, 60) }
      check(image.readPixels(bitmap))

      // 60px less the 10px gap is split 1:2 — 16 and 33 — so the red child ends at 16, the gap runs
      // to 26 and the blue child fills the rest. Charging only the unweighted sizes would put the
      // boundary at 20 and the gap at 20..30, which is what the two middle assertions separate.
      assertEquals(0xffff0000.toInt(), bitmap.getColor(5, 5))
      assertEquals(0, bitmap.getColor(5, 18))
      assertEquals(0xff0000ff.toInt(), bitmap.getColor(5, 27))
      assertEquals(0xff0000ff.toInt(), bitmap.getColor(5, 58))
    } finally {
      scene.close()
    }
  }

  @Test
  fun flowWrapsAndHonorsMaximumItemsAndLines() {
    val green = 0xff00ff00.toInt()
    val red = 0xffff0000.toInt()
    val blue = 0xff0000ff.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 70, legacyHeight = 50, modern = false),
        listOf<RcOperation>(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcFlowLayout(3, 30, 1, 4, RcFloatWord.literal(10f), 2, 1),
          width(70f),
          height(50f),
          RcLayoutContent(4),
        ) +
          canvas(5, 30f, green) +
          canvas(6, 30f, red) +
          canvas(7, 30f, blue) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 70, height = 50, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(70, 50) }
      check(image.readPixels(bitmap))

      assertEquals(green, bitmap.getColor(5, 5))
      assertEquals(red, bitmap.getColor(45, 5))
      assertEquals(0, bitmap.getColor(5, 35))
    } finally {
      scene.close()
    }
  }

  @Test
  fun legacyFlowSpacingRemainsInPhysicalPixelsAtHighDensity() {
    val green = 0xff00ff00.toInt()
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 40, modern = false),
        listOf<RcOperation>(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcFlowLayout(3, 30, 1, 4, RcFloatWord.literal(20f), Int.MAX_VALUE, Int.MAX_VALUE),
          width(100f),
          height(40f),
          RcLayoutContent(4),
        ) +
          canvas(5, 40f, green) +
          canvas(6, 40f, red) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 100, height = 40, density = Density(2f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(100, 40) }
      check(scene.render().readPixels(bitmap))

      assertEquals(green, bitmap.getColor(20, 20))
      assertEquals(0, bitmap.getColor(50, 20), "20px wire spacing must not become 20dp")
      assertEquals(red, bitmap.getColor(80, 20), "both children must remain on the first row")
    } finally {
      scene.close()
    }
  }

  @Test
  fun fractionalPixelPaddingDoesNotAccumulateIndependentEdgeRounding() {
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val blue = 0xff0000ff.toInt()
    val yellow = 0xffffff00.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 1, 0), legacyWidth = 819, legacyHeight = 247, modern = false),
        listOf<RcOperation>(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcFlowLayout(3, 30, 1, 4, RcFloatWord.literal(21f), Int.MAX_VALUE, Int.MAX_VALUE),
          width(819f),
          height(247f),
          RcLayoutContent(4),
        ) +
          paddedCanvas(5, red) +
          paddedCanvas(6, green) +
          paddedCanvas(7, blue) +
          paddedCanvas(8, yellow) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 819, height = 247, density = Density(2.625f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(819, 247) }
      check(scene.render().readPixels(bitmap))

      assertEquals(63, rcCombinedPaddingPixels(31.5f, 31.5f))
      assertEquals(yellow, bitmap.getColor(670, 50), "the fourth 189px card must not wrap")
    } finally {
      scene.close()
    }
  }

  @Test
  fun coreTextRendersInheritedSparseStyle() {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 40, modern = false),
        listOf(
          RcTextData(10, "III"),
          RcTextStyle(
            listOf(
              RcTextStyleProperty.IntValue(1, 100),
              RcTextStyleProperty.IntValue(3, 0xffff0000.toInt()),
              RcTextStyleProperty.FloatValue(5, RcFloatWord.literal(24f)),
            ),
          ),
          RcTextStyle(
            listOf(
              RcTextStyleProperty.IntValue(1, 101),
              RcTextStyleProperty.IntValue(24, 100),
              RcTextStyleProperty.IntValue(9, RcTextLayout.ALIGN_CENTER),
              RcTextStyleProperty.IntValue(6, 1),
            ),
          ),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCoreText(
            textId = 10,
            properties =
              listOf(
                RcTextStyleProperty.IntValue(1, 3),
                RcTextStyleProperty.IntValue(2, 30),
                RcTextStyleProperty.IntValue(24, 101),
              ),
          ),
          width(100f),
          height(40f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 40, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 40) }
      check(image.readPixels(bitmap))
      val painted = buildList {
        for (y in 0 until 40) {
          for (x in 0 until 100) {
            val color = bitmap.getColor(x, y)
            if (color ushr 24 != 0) add(x to color)
          }
        }
      }

      assertTrue(painted.size > 30)
      assertTrue(painted.minOf { it.first } > 25)
      assertTrue(painted.maxOf { it.first } < 75)
      assertTrue(
        painted.any { (_, color) ->
          val red = color ushr 16 and 0xff
          val green = color ushr 8 and 0xff
          red > green
        },
      )
    } finally {
      scene.close()
    }
  }

  @Test
  fun textLayoutMeasuresAndCentersAndroidxText() {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 40, modern = false),
        listOf(
          RcTextData(10, "III"),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcTextLayout(
            componentId = 3,
            animationId = 30,
            textId = 10,
            color = 0xffff0000.toInt(),
            fontSize = RcFloatWord.literal(24f),
            fontStyle = 0,
            fontWeight = RcFloatWord.literal(400f),
            fontFamilyId = -1,
            textAlignAndFlags = RcTextLayout.ALIGN_CENTER,
            overflow = RcTextLayout.OVERFLOW_CLIP,
            maxLines = 1,
          ),
          width(100f),
          height(40f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 40, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 40) }
      check(image.readPixels(bitmap))
      val paintedX = buildList {
        for (y in 0 until 40) {
          for (x in 0 until 100) {
            if (bitmap.getColor(x, y) ushr 24 != 0) add(x)
          }
        }
      }

      assertTrue(paintedX.size > 20)
      assertTrue(paintedX.min() > 25)
      assertTrue(paintedX.max() < 75)
    } finally {
      scene.close()
    }
  }

  @Test
  fun boxEndBottomPlacesCanvasAtAndroidxCoordinates() {
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcBoxLayout(3, 30, horizontalPositioning = 3, verticalPositioning = 5),
          width(100f),
          height(100f),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          width(20f),
          height(20f),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, red)),
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(20f),
            RcFloatWord.literal(20f),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 120, height = 120, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(120, 120) }
      check(image.readPixels(bitmap))

      assertEquals(0, bitmap.getColor(10, 10))
      assertEquals(red, bitmap.getColor(90, 90))
    } finally {
      scene.close()
    }
  }

  @Test
  fun aFitBoxChildsOwnVisibilityModifierDoesNotHideIt() {
    // `fitbox_child_visibility`: the modifier's id names a *text* slot ("visible"), which resolves
    // to no integer, and the fallback for an unresolvable id is GONE. A FitBox owns its children's
    // visibility — it is what marks a branch GONE when nothing fits — so the modifier is ignored
    // there, as AndroidX's own inspector does.
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
        listOf<RcOperation>(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcFitBoxLayout(3, 30, horizontalPositioning = 2, verticalPositioning = 2),
          width(120f),
          height(120f),
          RcLayoutContent(4),
          RcTextData(42, "visible"),
          RcBoxLayout(5, 50, 2, 2),
          width(80f),
          height(80f),
          solidBackground(1f, 0f, 0f),
          RcVisibilityModifier(42),
        ) + List(5) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 120, height = 120, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(120, 120) }
      check(scene.render().readPixels(bitmap))

      assertEquals(red, bitmap.getColor(25, 25), "the FitBox child is visible")
      assertEquals(0, bitmap.getColor(5, 5), "and the FitBox paints nothing around it")
    } finally {
      scene.close()
    }
  }

  @Test
  fun aStateLayoutSizesToItsBranchWithoutItsOwnPadding() {
    // `state_layout_padding_container`: the reference reports the container at the active child's
    // 80x80 with the child at (0, 0) — neither the `fillMaxSize` nor the `padding: 20` reaches its
    // geometry, so the child starts at the origin rather than inset by the padding.
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 200, legacyHeight = 200, modern = false),
        listOf<RcOperation>(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcStateLayout(3, 30, 0, 0, 0),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          solidBackground(0.11764706f, 0.16078432f, 0.23137255f),
          RcPaddingModifier(
            RcFloatWord.literal(20f),
            RcFloatWord.literal(20f),
            RcFloatWord.literal(20f),
            RcFloatWord.literal(20f),
          ),
          RcLayoutContent(4),
          RcBoxLayout(5, 50, 2, 2),
          width(80f),
          height(80f),
          solidBackground(1f, 0f, 0f),
        ) + List(5) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 200, height = 200, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(200, 200) }
      check(scene.render().readPixels(bitmap))

      assertEquals(red, bitmap.getColor(5, 5), "the branch starts at the container's origin")
      assertEquals(0, bitmap.getColor(150, 150), "the container is its branch's size, not the fill")
    } finally {
      scene.close()
    }
  }

  @Test
  fun fitBoxProbesAlternativesAtTheSizeTheyWillBeRendered() {
    // A visibility-decorated alternative must probe at the size it will be *rendered* at. Resolving
    // its modifier during the probe measures it as 0x0, so it always "fits", is selected, and then
    // renders at full size — displacing the alternative that actually fits.
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
        listOf<RcOperation>(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcFitBoxLayout(3, 30, horizontalPositioning = 2, verticalPositioning = 2),
          width(120f),
          height(120f),
          RcLayoutContent(4),
          RcTextData(42, "visible"),
          // The oversized alternative, carrying the visibility modifier the probe must see through.
          RcCanvasLayout(5, 50),
          width(200f),
          height(200f),
          solidBackground(1f, 0f, 0f),
          RcVisibilityModifier(42),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, red)),
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(200f),
            RcFloatWord.literal(200f),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ) +
          canvas(componentId = 6, size = 20f, color = green) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = 120, height = 120, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(120, 120) }
      check(scene.render().readPixels(bitmap))

      assertEquals(green, bitmap.getColor(60, 60), "the alternative that fits was not chosen")
      assertEquals(0, bitmap.getColor(5, 5), "the oversized alternative was drawn anyway")
    } finally {
      scene.close()
    }
  }

  @Test
  fun fitBoxPaintsOnlyTheFirstChildWhoseIntrinsicSizeFits() {
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val operations =
      listOf<RcOperation>(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcFitBoxLayout(3, 30, horizontalPositioning = 2, verticalPositioning = 2),
        width(100f),
        height(100f),
        RcLayoutContent(4),
      ) +
        canvas(componentId = 5, size = 200f, color = red) +
        canvas(componentId = 6, size = 20f, color = green) +
        List(4) { RcNoArg(RcOpcodes.CONTAINER_END) }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
        operations,
      )
    val scene =
      ImageComposeScene(width = 120, height = 120, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(120, 120) }
      check(image.readPixels(bitmap))

      assertEquals(0, bitmap.getColor(5, 5))
      assertEquals(green, bitmap.getColor(50, 50))
    } finally {
      scene.close()
    }
  }

  @Test
  fun drawContentComposesComponentChildrenAtItsExactPaintPosition() {
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val blue = 0xff0000ff.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcBoxLayout(3, 30, horizontalPositioning = 2, verticalPositioning = 2),
          width(100f),
          height(100f),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, red)),
          rect(100f),
          RcNoArg(RcOpcodes.DRAW_CONTENT),
          RcPaintData(listOf(4, blue)),
          rect(10f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          width(20f),
          height(20f),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, green)),
          rect(20f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 120, height = 120, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(120, 120) }
      check(image.readPixels(bitmap))

      assertEquals(blue, bitmap.getColor(5, 5))
      assertEquals(red, bitmap.getColor(20, 20))
      assertEquals(green, bitmap.getColor(50, 50))
    } finally {
      scene.close()
    }
  }

  @Test
  fun canvasContentReceivesTheCanvasLayoutContentBounds() {
    val green = 0xff00ff00.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 120, legacyHeight = 120, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(100f),
          height(80f),
          RcLayoutContent(4),
          RcCanvasContent(5),
          RcPaintData(listOf(4, green)),
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(100f),
            RcFloatWord.literal(80f),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 120, height = 120, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(120, 120) }
      check(image.readPixels(bitmap))

      assertEquals(green, bitmap.getColor(99, 79))
      assertEquals(0, bitmap.getColor(101, 81))
    } finally {
      scene.close()
    }
  }

  @Test
  fun nestedComponentValuesDriveDirectLayoutContentDrawingAfterGeometrySettles() {
    val green = 0xff00ff00.toInt()
    val reference: (Int) -> RcFloatWord = { RcFloatWord(0x7fc00000 or it) }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 80, legacyHeight = 60, modern = false),
        listOf(
          RcRootLayout(-2),
          RcLayoutContent(-3),
          RcCanvasLayout(-4, 40),
          width(40f),
          height(30f),
          RcOffsetModifier(RcFloatWord.literal(7f), RcFloatWord.literal(9f)),
          RcLayoutContent(-6),
          RcComponentValue(RcComponentValue.WIDTH, componentId = -6, valueId = 42),
          RcComponentValue(RcComponentValue.HEIGHT, componentId = -6, valueId = 43),
          RcPaintData(listOf(4, green)),
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            reference(42),
            reference(43),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 80, height = 60, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      // The first layout publishes geometry; subsequent frames observe the stable dynamic floats.
      scene.render()
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(80, 60) }
      check(image.readPixels(bitmap))

      assertEquals(green, bitmap.getColor(7, 9))
      assertEquals(green, bitmap.getColor(46, 38))
      assertEquals(0, bitmap.getColor(47, 39))
    } finally {
      scene.close()
    }
  }

  @Test
  fun backgroundAndRoundedClipDecorateComponentContentInWireOrder() {
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(80f),
          height(80f),
          RcBackgroundModifier(
            flags = 0,
            colorId = 0,
            reserved1 = 0,
            reserved2 = 0,
            red = RcFloatWord.literal(1f),
            green = RcFloatWord.literal(0f),
            blue = RcFloatWord.literal(0f),
            alpha = RcFloatWord.literal(1f),
            shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
          ),
          RcRoundedClipRectModifier(
            RcFloatWord.literal(20f),
            RcFloatWord.literal(20f),
            RcFloatWord.literal(20f),
            RcFloatWord.literal(20f),
          ),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, green)),
          rect(80f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 100) }
      check(image.readPixels(bitmap))

      assertEquals(red, bitmap.getColor(0, 0))
      assertEquals(green, bitmap.getColor(40, 40))
    } finally {
      scene.close()
    }
  }

  @Test
  fun modernBorderPaintsInsideMeasuredComponentBounds() {
    val blue = 0xff0000ff.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(80f),
          height(80f),
          RcBorderModifier(
            flags = 0,
            colorId = 0,
            wireVersion = 1,
            reserved = 0,
            borderWidth = RcFloatWord.literal(4f),
            roundedCorner = RcFloatWord.literal(0f),
            red = RcFloatWord.literal(0f),
            green = RcFloatWord.literal(0f),
            blue = RcFloatWord.literal(1f),
            alpha = RcFloatWord.literal(1f),
            shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 100) }
      check(image.readPixels(bitmap))

      assertEquals(blue, bitmap.getColor(40, 1))
      assertEquals(0, bitmap.getColor(40, 40))
      assertEquals(0, bitmap.getColor(81, 40))
    } finally {
      scene.close()
    }
  }

  @Test
  fun offsetAndZIndexPlaceAndOrderOverlappingSiblings() {
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcBoxLayout(3, 30, horizontalPositioning = 1, verticalPositioning = 4),
          width(80f),
          height(80f),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          width(40f),
          height(40f),
          RcOffsetModifier(RcFloatWord.literal(20f), RcFloatWord.literal(20f)),
          RcZIndexModifier(RcFloatWord.literal(2f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, red)),
          rect(40f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcCanvasLayout(6, 60),
          width(40f),
          height(40f),
          RcZIndexModifier(RcFloatWord.literal(1f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, green)),
          rect(40f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 100) }
      check(image.readPixels(bitmap))

      assertEquals(green, bitmap.getColor(5, 5))
      assertEquals(red, bitmap.getColor(25, 25))
      assertEquals(red, bitmap.getColor(55, 55))
    } finally {
      scene.close()
    }
  }

  @Test
  fun aSiblingWithoutAVisibilityModifierTakesItsZIndexOnce() {
    // Green can change visibility, so it is wrapped and ordered by its wrapper; red cannot, so it
    // is ordered by its own node. Red's 6 is below green's 10 — unless red counts its 6 twice.
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
        listOf(
          RcIntegerConstant(42, 1),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcBoxLayout(3, 30, horizontalPositioning = 1, verticalPositioning = 4),
          width(40f),
          height(40f),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          width(40f),
          height(40f),
          RcVisibilityModifier(42),
          RcZIndexModifier(RcFloatWord.literal(10f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, green)),
          rect(40f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcCanvasLayout(6, 60),
          width(40f),
          height(40f),
          RcZIndexModifier(RcFloatWord.literal(6f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, red)),
          rect(40f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 40, height = 40, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(40, 40) }
      check(scene.render().readPixels(bitmap))

      assertEquals(green, bitmap.getColor(20, 20))
    } finally {
      scene.close()
    }
  }

  @Test
  fun dimensionRangesUseRemoteDpAtNonUnitDensity() {
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(80f),
          height(80f),
          RcWidthInModifier(RcFloatWord.literal(-1f), RcFloatWord.literal(40f)),
          RcDimensionConstraintsModifier(
            RcDimensionConstraintsModifier.VERTICAL,
            RcFloatWord.literal(-1f),
            RcFloatWord.literal(30f),
          ),
          RcBackgroundModifier(
            flags = 0,
            colorId = 0,
            reserved1 = 0,
            reserved2 = 0,
            red = RcFloatWord.literal(1f),
            green = RcFloatWord.literal(0f),
            blue = RcFloatWord.literal(0f),
            alpha = RcFloatWord.literal(1f),
            shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 200, height = 200, density = Density(2f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(200, 200) }
      check(image.readPixels(bitmap))

      assertEquals(red, bitmap.getColor(79, 59))
      assertEquals(0, bitmap.getColor(81, 59))
      assertEquals(0, bitmap.getColor(79, 61))
    } finally {
      scene.close()
    }
  }

  @Test
  fun invisibleReservesLayoutSpaceWhileGoneDoesNot() {
    val green = 0xff00ff00.toInt()
    val red = 0xffff0000.toInt()
    val yellow = 0xffffff00.toInt()
    val blue = 0xff0000ff.toInt()
    val operations =
      listOf<RcOperation>(
        RcIntegerConstant(10, 1),
        RcIntegerConstant(11, 2),
        RcIntegerConstant(12, 0),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
        width(100f),
        height(20f),
        RcLayoutContent(4),
      ) +
        visibilityCanvas(5, green, 10) +
        visibilityCanvas(6, red, 11) +
        visibilityCanvas(7, yellow, 12) +
        visibilityCanvas(8, blue, 10) +
        List(4) { RcNoArg(RcOpcodes.CONTAINER_END) }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 20, modern = false),
        operations,
      )
    val scene =
      ImageComposeScene(width = 100, height = 20, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 20) }
      check(image.readPixels(bitmap))

      assertEquals(green, bitmap.getColor(5, 5))
      assertEquals(0, bitmap.getColor(25, 5))
      assertEquals(blue, bitmap.getColor(45, 5))
      assertEquals(0, bitmap.getColor(65, 5))
    } finally {
      scene.close()
    }
  }

  @Test
  fun graphicsLayerTranslatesTheWholeMeasuredComponent() {
    val red = 0xffff0000.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(20f),
          height(20f),
          RcGraphicsLayerModifier(
            listOf(
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.TRANSLATION_X,
                RcFloatWord.literal(30f),
              ),
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.TRANSLATION_Y,
                RcFloatWord.literal(10f),
              ),
            ),
          ),
          RcBackgroundModifier(
            flags = 0,
            colorId = 0,
            reserved1 = 0,
            reserved2 = 0,
            red = RcFloatWord.literal(1f),
            green = RcFloatWord.literal(0f),
            blue = RcFloatWord.literal(0f),
            alpha = RcFloatWord.literal(1f),
            shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(100, 100) }
      check(image.readPixels(bitmap))

      assertEquals(0, bitmap.getColor(5, 5))
      assertEquals(red, bitmap.getColor(35, 15))
      assertEquals(0, bitmap.getColor(55, 15))
    } finally {
      scene.close()
    }
  }

  @Test
  fun graphicsLayerAlphaCompositesTheComponentsOwnBackground() {
    // `collapsible_column_child_graphicslayer` and its siblings: the layer's alpha has to reach
    // the fill the component paints for itself. A layer at its wire position lands after the
    // background's `drawBehind`, which has already painted to the parent canvas, so the alpha
    // never applied and every one of those golds drew its child fully opaque.
    val navy = 0xff1e293b.toInt()
    val expected = 0xff7ba5d6.toInt() // #93c5fd at 80% over #1e293b
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          width(40f),
          height(40f),
          solidBackground(red = 0.11764706f, green = 0.16078432f, blue = 0.23137255f),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          width(20f),
          height(20f),
          solidBackground(red = 0.5764706f, green = 0.77254903f, blue = 0.99215686f),
          RcGraphicsLayerModifier(
            listOf(
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.ALPHA,
                RcFloatWord.literal(0.8f),
              ),
            ),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 40, height = 40, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(40, 40) }
      check(scene.render().readPixels(bitmap))

      assertEquals(navy, bitmap.getColor(35, 35), "outside the layered child")
      assertEquals(expected, bitmap.getColor(10, 10), "the child's own fill at 80%")
    } finally {
      scene.close()
    }
  }

  /**
   * A root animating toward a window that has just grown stays at the window's origin, as AndroidX
   * draws it. Measured under the new window's fixed constraints, a root still at its old size would
   * otherwise be coerced up and centred in the difference.
   */
  @OptIn(ExperimentalTestApi::class, InternalComposeUiApi::class)
  @Test
  fun aRootAnimatingTowardAResizeStaysAtTheOrigin() =
    runSkikoComposeUiTest(size = Size(100f, 100f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
        )
      setContent {
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayer(document, Modifier.fillMaxSize())
        }
      }
      waitForIdle()
      scene.size = IntSize(300, 200)
      mainClock.advanceTimeByFrame()

      val root = onNode(SemanticsMatcher.keyIsDefined(RcComponentIdKey)).fetchSemanticsNode()
      assertEquals(Offset.Zero, root.positionInRoot, "the root starts at the window's top-left")
    }

  @Test
  fun graphicsLayerRotatesAboutAWrittenCentreOrigin() {
    val red = 0xffff0000.toInt()
    val document = centerPivotDocument()
    val scene =
      ImageComposeScene(width = 40, height = 30, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(40, 30) }
      check(scene.render().readPixels(bitmap))

      assertEquals(red, bitmap.getColor(5, 5))
      assertEquals(0, bitmap.getColor(25, 5))
    } finally {
      scene.close()
    }
  }

  /** Writes PR evidence when explicitly requested; ordinary test runs remain side-effect free. */
  @Test
  fun writeGraphicsPivotEvidence() {
    val directory = System.getenv("RC_LAYOUT_EVIDENCE_DIR")?.let(::File) ?: return
    directory.mkdirs()
    val scene =
      ImageComposeScene(width = 40, height = 30, density = Density(1f)) {
        RcComposePlayer(centerPivotDocument())
      }
    try {
      directory.resolve("graphics-pivot.png").writeBytes(scene.render().encodeToData()!!.bytes)
    } finally {
      scene.close()
    }
  }

  private fun centerPivotDocument() =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 30, modern = false),
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcCanvasLayout(3, 30),
        width(20f),
        height(10f),
        RcGraphicsLayerModifier(
          listOf(
            RcGraphicsLayerAttribute.FloatValue(
              RcGraphicsLayerModifier.ROTATION_Z,
              RcFloatWord.literal(180f),
            ),
            // The writer writes a centre origin explicitly; an absent one is the top-left.
            RcGraphicsLayerAttribute.FloatValue(
              RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X,
              RcFloatWord.literal(0.5f),
            ),
            RcGraphicsLayerAttribute.FloatValue(
              RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y,
              RcFloatWord.literal(0.5f),
            ),
          ),
        ),
        solidBackground(1f, 0f, 0f),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      ),
    )

  @Test
  fun imageLayoutScalesInlineBitmapIntoMeasuredBounds() {
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 30, modern = false),
        listOf(
          RcBitmapData(
            imageId = 10,
            width = 2,
            height = 1,
            type = RcBitmapData.TYPE_RAW8888,
            encoding = RcBitmapData.ENCODING_INLINE,
            data =
              byteArrayOf(0xff.toByte(), 0, 0, 0xff.toByte(), 0, 0xff.toByte(), 0, 0xff.toByte()),
          ),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcImageLayout(3, 30, bitmapId = 10, scaleType = 6, alpha = RcFloatWord.literal(1f)),
          width(40f),
          height(20f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 60, height = 30, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(60, 30) }
      check(image.readPixels(bitmap))

      assertEquals(red, bitmap.getColor(5, 10))
      assertEquals(green, bitmap.getColor(35, 10))
      assertEquals(0, bitmap.getColor(41, 10))
    } finally {
      scene.close()
    }
  }

  /**
   * Pins where each AndroidX `ImageScaling` type places a left-red / right-green bitmap inside a
   * 40×40 `ImageLayout`: the painted bounds and the column where red turns green. The expected
   * rects are AndroidX's `ImageScaling.adjustDrawToType` results, which the Compose `ContentScale`
   * mapping reproduces exactly for these even-sized cases.
   */
  @Test
  fun imageLayoutPlacesEachScaleType() {
    data class Placement(
      val left: Int,
      val top: Int,
      val right: Int,
      val bottom: Int,
      val split: Int,
    )
    // A 20×10 bitmap: smaller than the box, wider than tall.
    val small =
      mapOf(
        0 to Placement(10, 15, 30, 25, split = 20), // NONE: 1:1, centred
        1 to Placement(10, 15, 30, 25, split = 20), // INSIDE: fits already, so 1:1
        2 to Placement(0, 10, 40, 30, split = 20), // FILL_WIDTH: 40×20
        3 to Placement(0, 0, 40, 40, split = 20), // FILL_HEIGHT: 80×40, clipped
        4 to Placement(0, 10, 40, 30, split = 20), // FIT: 40×20
        5 to Placement(0, 0, 40, 40, split = 20), // CROP: 80×40, clipped
        6 to Placement(0, 0, 40, 40, split = 20), // FILL_BOUNDS: stretched
        7 to Placement(10, 15, 30, 25, split = 20), // FIXED_SCALE: no factor on the wire, so 1:1
      )
    // An 80×20 bitmap: wider than the box, which separates NONE / INSIDE / FILL_HEIGHT / CROP.
    val wide =
      mapOf(
        0 to Placement(0, 10, 40, 30, split = 20), // NONE: 80×20 centred, clipped
        1 to Placement(0, 15, 40, 25, split = 20), // INSIDE: shrinks to fit, 40×10
        2 to Placement(0, 15, 40, 25, split = 20), // FILL_WIDTH: 40×10
        3 to Placement(0, 0, 40, 40, split = 20), // FILL_HEIGHT: 160×40, clipped
        4 to Placement(0, 15, 40, 25, split = 20), // FIT: 40×10
        5 to Placement(0, 0, 40, 40, split = 20), // CROP: 160×40, clipped
        6 to Placement(0, 0, 40, 40, split = 20), // FILL_BOUNDS: stretched
        7 to Placement(0, 10, 40, 30, split = 20), // FIXED_SCALE: 1:1
      )
    for ((bitmapWidth, bitmapHeight, expected) in
      listOf(Triple(20, 10, small), Triple(80, 20, wide))) {
      for ((scaleType, placement) in expected) {
        val pixels = renderImageLayout(bitmapWidth, bitmapHeight, scaleType, alpha = 1f)
        val label = "${bitmapWidth}x$bitmapHeight scaleType=$scaleType"
        val painted = (0 until 40 * 40).filter { pixels[it] != 0 }
        assertEquals(placement.left, painted.minOf { it % 40 }, "$label left")
        assertEquals(placement.right, painted.maxOf { it % 40 } + 1, "$label right")
        assertEquals(placement.top, painted.minOf { it / 40 }, "$label top")
        assertEquals(placement.bottom, painted.maxOf { it / 40 } + 1, "$label bottom")
        // Sampled a few pixels either side of the split: upscaled draws filter bilinearly, so
        // the columns straddling it are a blend.
        val row = (placement.top + placement.bottom) / 2
        assertEquals(RED, pixels[row * 40 + placement.split - 3], "$label red before split")
        assertEquals(GREEN, pixels[row * 40 + placement.split + 2], "$label green after split")
      }
    }
  }

  @Test
  fun imageLayoutAppliesAlphaThroughThePainter() {
    val pixels = renderImageLayout(20, 10, scaleType = 6, alpha = 0.5f)
    val alpha = pixels[20 * 40 + 5] ushr 24
    assertTrue(alpha in 126..129, "alpha was $alpha")
  }

  private fun renderImageLayout(
    bitmapWidth: Int,
    bitmapHeight: Int,
    scaleType: Int,
    alpha: Float,
  ): IntArray {
    val data = ByteArray(bitmapWidth * bitmapHeight * 4)
    for (y in 0 until bitmapHeight) {
      for (x in 0 until bitmapWidth) {
        val i = (y * bitmapWidth + x) * 4
        if (x < bitmapWidth / 2) data[i] = 0xff.toByte() else data[i + 1] = 0xff.toByte()
        data[i + 3] = 0xff.toByte()
      }
    }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 40, legacyHeight = 40, modern = false),
        listOf(
          RcBitmapData(
            imageId = 10,
            width = bitmapWidth,
            height = bitmapHeight,
            type = RcBitmapData.TYPE_RAW8888,
            encoding = RcBitmapData.ENCODING_INLINE,
            data = data,
          ),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcImageLayout(3, 30, bitmapId = 10, scaleType, alpha = RcFloatWord.literal(alpha)),
          width(40f),
          height(40f),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )
    val scene =
      ImageComposeScene(width = 40, height = 40, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(40, 40) }
      check(scene.render().readPixels(bitmap))
      return IntArray(40 * 40) { bitmap.getColor(it % 40, it / 40) }
    } finally {
      scene.close()
    }
  }

  private fun canvas(componentId: Int, size: Float, color: Int): List<RcOperation> =
    listOf(
      RcCanvasLayout(componentId, componentId * 10),
      width(size),
      height(size),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, color)),
      RcDraw4(
        RcOpcodes.DRAW_RECT,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(size),
        RcFloatWord.literal(size),
      ),
      RcNoArg(RcOpcodes.CONTAINER_END),
      RcNoArg(RcOpcodes.CONTAINER_END),
    )

  private fun paddedCanvas(componentId: Int, color: Int): List<RcOperation> =
    listOf(
      RcCanvasLayout(componentId, componentId * 10),
      RcPaddingModifier(
        RcFloatWord.literal(31.5f),
        RcFloatWord.literal(31.5f),
        RcFloatWord.literal(31.5f),
        RcFloatWord.literal(31.5f),
      ),
      width(126f),
      height(126f),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, color)),
      RcDraw4(
        RcOpcodes.DRAW_RECT,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(126f),
        RcFloatWord.literal(126f),
      ),
      RcNoArg(RcOpcodes.CONTAINER_END),
      RcNoArg(RcOpcodes.CONTAINER_END),
    )

  private fun assertCollapsiblePixels(horizontal: Boolean) {
    val red = 0xffff0000.toInt()
    val green = 0xff00ff00.toInt()
    val blue = 0xff0000ff.toInt()
    val orientation =
      if (horizontal) RcCollapsiblePriorityModifier.HORIZONTAL
      else RcCollapsiblePriorityModifier.VERTICAL
    val layout: RcOperation =
      if (horizontal) {
        RcCollapsibleRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f))
      } else {
        RcCollapsibleColumnLayout(3, 30, 1, 4, RcFloatWord.literal(0f))
      }
    val width = if (horizontal) 70 else 40
    val height = if (horizontal) 40 else 70
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = width, legacyHeight = height, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          layout,
          width(width.toFloat()),
          height(height.toFloat()),
          RcLayoutContent(4),
        ) +
          collapsibleCanvas(5, 40f, red, orientation, 1f) +
          collapsibleCanvas(6, 40f, green, orientation, 3f) +
          collapsibleCanvas(7, 20f, blue, orientation, 2f) +
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val scene =
      ImageComposeScene(width = width, height = height, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val image = scene.render()
      val bitmap = Bitmap().apply { allocN32Pixels(width, height) }
      check(image.readPixels(bitmap))

      assertEquals(green, bitmap.getColor(5, 5))
      assertEquals(blue, bitmap.getColor(if (horizontal) 45 else 5, if (horizontal) 5 else 45))
      assertEquals(0, bitmap.getColor(if (horizontal) 65 else 5, if (horizontal) 5 else 65))
    } finally {
      scene.close()
    }
  }

  /** A collapsible child whose main-axis size is a weight rather than a fixed dimension. */
  private fun weightedCollapsibleBox(
    componentId: Int,
    crossSize: Float,
    red: Float,
    green: Float,
    blue: Float,
    weight: Float,
  ): List<RcOperation> =
    listOf(
      RcBoxLayout(componentId, componentId * 10, 1, 4),
      width(crossSize),
      RcHeightModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(weight)),
      RcCollapsiblePriorityModifier(
        RcCollapsiblePriorityModifier.VERTICAL,
        RcFloatWord.literal(weight),
      ),
      solidBackground(red = red, green = green, blue = blue),
      RcNoArg(RcOpcodes.CONTAINER_END),
    )

  private fun collapsibleCanvas(
    componentId: Int,
    size: Float,
    color: Int,
    orientation: Int,
    priority: Float,
  ): List<RcOperation> =
    listOf(
      RcCanvasLayout(componentId, componentId * 10),
      width(size),
      height(size),
      RcCollapsiblePriorityModifier(orientation, RcFloatWord.literal(priority)),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, color)),
      rect(size),
      RcNoArg(RcOpcodes.CONTAINER_END),
      RcNoArg(RcOpcodes.CONTAINER_END),
    )

  private fun visibilityCanvas(componentId: Int, color: Int, visibilityId: Int): List<RcOperation> =
    listOf(
      RcCanvasLayout(componentId, componentId * 10),
      width(20f),
      height(20f),
      RcVisibilityModifier(visibilityId),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      RcPaintData(listOf(4, color)),
      rect(20f),
      RcNoArg(RcOpcodes.CONTAINER_END),
      RcNoArg(RcOpcodes.CONTAINER_END),
    )

  private fun rect(size: Float) =
    RcDraw4(
      RcOpcodes.DRAW_RECT,
      RcFloatWord.literal(0f),
      RcFloatWord.literal(0f),
      RcFloatWord.literal(size),
      RcFloatWord.literal(size),
    )

  private fun textLayout(componentId: Int, textId: Int, fontSize: Float) =
    RcTextLayout(
      componentId = componentId,
      animationId = componentId * 10,
      textId = textId,
      color = 0xff000000.toInt(),
      fontSize = RcFloatWord.literal(fontSize),
      fontStyle = 0,
      fontWeight = RcFloatWord.literal(400f),
      fontFamilyId = -1,
      textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
      overflow = RcTextLayout.OVERFLOW_CLIP,
      maxLines = 1,
    )

  private fun solidBackground(red: Float, green: Float, blue: Float) =
    RcBackgroundModifier(
      flags = 0,
      colorId = 0,
      reserved1 = 0,
      reserved2 = 0,
      red = RcFloatWord.literal(red),
      green = RcFloatWord.literal(green),
      blue = RcFloatWord.literal(blue),
      alpha = RcFloatWord.literal(1f),
      shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
    )

  private companion object {
    const val PURPLE = 0xff3b3444.toInt()
    const val GRAY = 0xff808080.toInt()
    const val RED = 0xffff0000.toInt()
    const val GREEN = 0xff00ff00.toInt()
  }

  private fun width(value: Float) =
    RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(value))

  private fun height(value: Float) =
    RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(value))
}
