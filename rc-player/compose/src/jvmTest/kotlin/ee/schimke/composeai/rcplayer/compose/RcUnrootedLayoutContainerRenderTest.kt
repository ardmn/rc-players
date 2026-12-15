package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTouchCancelModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchUpModifier
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import org.jetbrains.skia.Bitmap

/**
 * Component and modifier containers with no `RootLayoutComponent` around them
 * (`interactivity_touch_down_up_cancel`, `text_style_and_layout_text`). AndroidX applies them in
 * its paint loop without measuring them: a component paints at its origin and zero size with no
 * clip of its own, so its canvas operations still draw, while event modifiers never run.
 */
class RcUnrootedLayoutContainerRenderTest {
  @Test
  fun unrootedComponentsAndModifiersDrawNothingAndTheCanvasStillDraws() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
        listOf(
          RcTouchDownModifier,
          RcValueFloatChangeAction(61, RcFloatWord.literal(21f)),
          end,
          RcTouchUpModifier,
          end,
          RcTouchCancelModifier,
          end,
          RcTextData(1, "unrooted"),
          RcTextLayout(
            componentId = 20,
            animationId = 0,
            textId = 1,
            color = -1,
            fontSize = RcFloatWord.literal(18f),
            fontStyle = 0,
            fontWeight = RcFloatWord.literal(400f),
            fontFamilyId = 0,
            textAlignAndFlags = 1,
            overflow = 0,
            maxLines = 1,
          ),
          end,
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(50f),
            RcFloatWord.literal(50f),
          ),
        ),
      )

    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(100, 100) }
      check(scene.render(0L).readPixels(bitmap))
      assertNotEquals(0, bitmap.getColor(10, 10))
      assertEquals(0, bitmap.getColor(80, 80))
    } finally {
      scene.close()
    }
  }

  /**
   * `LayoutComponent.paintingComponent` translates to the unmeasured origin and applies its
   * `CanvasOperations` and content in wire order, unclipped: a rootless canvas still draws.
   */
  @Test
  fun anUnrootedComponentStillDrawsItsCanvasOperations() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcCanvasLayout(5, -1),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(60f, 60f, 90f, 90f),
          end,
          end,
          // Content is inset by the component's padding.
          RcBoxLayout(6, -1, 1, 4),
          RcPaddingModifier(lit(50f), lit(0f), lit(0f), lit(0f)),
          RcLayoutContent(-1),
          rect(0f, 60f, 10f, 90f),
          end,
          end,
          // A clip clips to the zero-size bounds, hiding what follows it.
          RcBoxLayout(7, -1, 1, 4),
          RcClipRectModifier,
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(0f, 0f, 30f, 30f),
          end,
          end,
        ),
      )
    assertNotEquals(0, bitmap.getColor(75, 75))
    assertNotEquals(0, bitmap.getColor(55, 75))
    assertEquals(0, bitmap.getColor(5, 75))
    assertEquals(0, bitmap.getColor(10, 10))
  }

  /**
   * A zero-size clip suppresses pixels, not execution: AndroidX still applies the clipped
   * component's content, so a paint change inside it carries over to what is drawn after it.
   */
  @Test
  fun aClippedUnrootedComponentStillAppliesItsPaintChanges() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcBoxLayout(7, -1, 1, 4),
          RcClipRectModifier,
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(4, RED)),
          rect(0f, 0f, 30f, 30f),
          end,
          end,
          rect(50f, 50f, 90f, 90f),
        ),
      )
    assertEquals(0, bitmap.getColor(10, 10))
    assertEquals(RED, bitmap.getColor(70, 70))
  }

  /**
   * AndroidX saves and restores the canvas around a component's paint, so a transform its content
   * applies stays inside it.
   */
  @Test
  fun anUnrootedComponentsTransformDoesNotLeakIntoLaterDrawing() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcCanvasLayout(5, -1),
          RcLayoutContent(-1),
          RcTransform2(RcOpcodes.MATRIX_TRANSLATE, lit(50f), lit(50f)),
          end,
          end,
          rect(0f, 0f, 20f, 20f),
        ),
      )
    assertNotEquals(0, bitmap.getColor(10, 10))
    assertEquals(0, bitmap.getColor(60, 60))
  }

  /**
   * `LayoutComponent.inflate()` sizes a component from its own modifiers, and
   * `internalPaintingComponent` lays its decorators out to that size as it paints: a rootless 50 x
   * 50 canvas clips to 50 x 50, not to nothing.
   */
  @Test
  fun anUnrootedComponentClipsToItsModifierDefinedSize() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcCanvasLayout(5, -1),
          RcWidthModifier(RcDimensionType.EXACT, lit(50f)),
          RcHeightModifier(RcDimensionType.EXACT, lit(50f)),
          RcClipRectModifier,
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(10f, 10f, 90f, 90f),
          end,
          end,
        ),
      )
    assertNotEquals(0, bitmap.getColor(20, 20))
    assertEquals(0, bitmap.getColor(70, 70))
  }

  /** `ComponentModifiers.paint` applies an offset, which translates what the component draws. */
  @Test
  fun anUnrootedComponentAppliesItsOffset() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcCanvasLayout(5, -1),
          RcOffsetModifier(lit(50f), lit(0f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(0f, 0f, 20f, 20f),
          end,
          end,
          // The offset stays inside the component.
          rect(0f, 60f, 20f, 80f),
        ),
      )
    assertEquals(0, bitmap.getColor(10, 10))
    assertNotEquals(0, bitmap.getColor(60, 10))
    assertNotEquals(0, bitmap.getColor(10, 70))
  }

  /**
   * AndroidX attaches a `CanvasOperations` block to its component whether the block sits among the
   * component's own operations or inside its `LayoutComponentContent`, and paints it at the
   * component's full bounds: the padding insets only the content it draws through `DrawContent`.
   */
  @Test
  fun aCanvasBlockInsideTheContentWrapperDrawsAtTheComponentsBounds() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcBoxLayout(6, -1, 1, 4),
          RcPaddingModifier(lit(50f), lit(0f), lit(0f), lit(0f)),
          RcLayoutContent(-1),
          rect(0f, 60f, 10f, 90f),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(0f, 0f, 20f, 20f),
          RcNoArg(RcOpcodes.DRAW_CONTENT),
          end,
          end,
          end,
        ),
      )
    // The block draws un-inset ...
    assertNotEquals(0, bitmap.getColor(10, 10))
    assertEquals(0, bitmap.getColor(60, 10))
    // ... and the content draws, inset, where the block's `DrawContent` puts it.
    assertNotEquals(0, bitmap.getColor(55, 75))
    assertEquals(0, bitmap.getColor(5, 75))
  }

  /** A content draw the block never asks for with `DrawContent` stays undrawn. */
  @Test
  fun aCanvasBlockWithoutDrawContentLeavesTheContentUndrawn() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcBoxLayout(6, -1, 1, 4),
          RcLayoutContent(-1),
          rect(0f, 60f, 10f, 90f),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(0f, 0f, 20f, 20f),
          end,
          end,
          end,
        ),
      )
    assertNotEquals(0, bitmap.getColor(10, 10))
    assertEquals(0, bitmap.getColor(5, 75))
  }

  /**
   * `ImageLayout.paintingComponent` scales the bitmap into the component's modifier-defined size,
   * less its padding, rather than painting a `CanvasOperations` block.
   */
  @Test
  fun anUnrootedImageLayoutPaintsItsBitmapAtItsModifierDefinedSize() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcBitmapData(
            imageId = 10,
            width = 1,
            height = 1,
            type = RcBitmapData.TYPE_RAW8888,
            encoding = RcBitmapData.ENCODING_INLINE,
            data = byteArrayOf(0xff.toByte(), 0, 0, 0xff.toByte()),
          ),
          RcImageLayout(
            3,
            -1,
            bitmapId = 10,
            RcRootContentBehavior.SCALE_FILL_BOUNDS,
            alpha = lit(1f),
          ),
          RcPaddingModifier(lit(10f), lit(10f), lit(10f), lit(10f)),
          RcWidthModifier(RcDimensionType.EXACT, lit(40f)),
          RcHeightModifier(RcDimensionType.EXACT, lit(40f)),
          end,
        ),
      )
    // Padding 10 around a 40 x 40 image: the bitmap fills 10..50.
    assertEquals(RED, bitmap.getColor(30, 30))
    assertEquals(RED, bitmap.getColor(12, 48))
    assertEquals(0, bitmap.getColor(5, 5))
    assertEquals(0, bitmap.getColor(55, 55))
  }

  /** `Component.paint` returns before anything when visibility makes a component gone. */
  @Test
  fun aGoneUnrootedComponentPaintsNothing() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcIntegerConstant(42, 0),
          RcIntegerConstant(43, 1),
          RcCanvasLayout(5, -1),
          RcVisibilityModifier(42),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(0f, 0f, 20f, 20f),
          end,
          end,
          RcCanvasLayout(6, -1),
          RcVisibilityModifier(43),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(50f, 50f, 70f, 70f),
          end,
          end,
        ),
      )
    assertEquals(0, bitmap.getColor(10, 10))
    assertNotEquals(0, bitmap.getColor(60, 60))
  }

  /**
   * `inflate()` takes a horizontal or vertical `DimensionConstraints` minimum as the width or
   * height modifier's `widthIn` / `heightIn` minimum.
   */
  @Test
  fun dimensionConstraintsRaiseAnUnrootedComponentsSize() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcCanvasLayout(5, -1),
          RcWidthModifier(RcDimensionType.EXACT, lit(10f)),
          RcHeightModifier(RcDimensionType.EXACT, lit(10f)),
          RcDimensionConstraintsModifier(
            RcDimensionConstraintsModifier.HORIZONTAL,
            lit(50f),
            lit(100f),
          ),
          RcDimensionConstraintsModifier(
            RcDimensionConstraintsModifier.VERTICAL,
            lit(50f),
            lit(100f),
          ),
          RcClipRectModifier,
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(0f, 0f, 90f, 90f),
          end,
          end,
        ),
      )
    assertNotEquals(0, bitmap.getColor(40, 40))
    assertEquals(0, bitmap.getColor(60, 60))
    assertEquals(0, bitmap.getColor(40, 60))
  }

  /** The component's graphics layer translates and scales what it paints. */
  @Test
  fun anUnrootedComponentAppliesItsGraphicsLayer() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcCanvasLayout(5, -1),
          RcGraphicsLayerModifier(
            listOf(
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.TRANSLATION_X,
                lit(50f),
              ),
              RcGraphicsLayerAttribute.FloatValue(RcGraphicsLayerModifier.SCALE_X, lit(2f)),
            ),
          ),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          rect(0f, 0f, 20f, 20f),
          end,
          end,
          // The layer stays inside the component.
          rect(0f, 60f, 20f, 80f),
        ),
      )
    assertEquals(0, bitmap.getColor(10, 10))
    assertNotEquals(0, bitmap.getColor(60, 10))
    assertNotEquals(0, bitmap.getColor(85, 10))
    assertEquals(0, bitmap.getColor(95, 10))
    assertNotEquals(0, bitmap.getColor(10, 70))
  }

  /**
   * An unmeasured text paints its modifiers but no glyphs: AndroidX only takes up its string in a
   * measure pass.
   */
  @Test
  fun anUnrootedTextPaintsItsModifiersButNoGlyphs() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcTextData(1, "unrooted"),
          RcTextLayout(
            componentId = 20,
            animationId = 0,
            textId = 1,
            color = -1,
            fontSize = RcFloatWord.literal(18f),
            fontStyle = 0,
            fontWeight = RcFloatWord.literal(400f),
            fontFamilyId = 0,
            textAlignAndFlags = 1,
            overflow = 0,
            maxLines = 1,
          ),
          RcWidthModifier(RcDimensionType.EXACT, lit(30f)),
          RcHeightModifier(RcDimensionType.EXACT, lit(30f)),
          RcBackgroundModifier(
            flags = 0,
            colorId = 0,
            reserved1 = 0,
            reserved2 = 0,
            red = lit(1f),
            green = lit(0f),
            blue = lit(0f),
            alpha = lit(1f),
            shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
          ),
          end,
        ),
      )
    assertEquals(RED, bitmap.getColor(15, 15))
    assertEquals(0, bitmap.getColor(45, 15))
  }

  /**
   * The operations an unrooted component holds that are not modifiers are its content: a rootless
   * `CanvasContent` and a component's own draw operations still draw.
   */
  @Test
  fun anUnrootedComponentsOwnDrawOperationsStillDraw() {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val bitmap =
      render(
        listOf(
          RcCanvasContent(8),
          rect(0f, 0f, 20f, 20f),
          end,
          RcBoxLayout(6, -1, 1, 4),
          RcPaddingModifier(lit(50f), lit(0f), lit(0f), lit(0f)),
          rect(0f, 60f, 10f, 90f),
          end,
        ),
      )
    assertNotEquals(0, bitmap.getColor(10, 10))
    assertNotEquals(0, bitmap.getColor(55, 75))
    assertEquals(0, bitmap.getColor(5, 75))
  }

  private fun lit(value: Float) = RcFloatWord.literal(value)

  private fun rect(left: Float, top: Float, right: Float, bottom: Float) =
    RcDraw4(RcOpcodes.DRAW_RECT, lit(left), lit(top), lit(right), lit(bottom))

  private companion object {
    const val RED = 0xffff0000.toInt()
  }

  private fun render(operations: List<RcOperation>): Bitmap {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
        operations,
      )
    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        RcComposePlayer(document)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(100, 100) }
      check(scene.render(0L).readPixels(bitmap))
      return bitmap
    } finally {
      scene.close()
    }
  }
}
