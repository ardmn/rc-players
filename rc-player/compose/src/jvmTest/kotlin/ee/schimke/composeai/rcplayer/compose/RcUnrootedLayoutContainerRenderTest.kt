package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTouchCancelModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier
import ee.schimke.composeai.rcplayer.protocol.RcTouchUpModifier
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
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
