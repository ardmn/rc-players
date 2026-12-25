package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertTrue

/**
 * A `StateLayout` whose index is written by a top-level `FloatExpression` over `ANIMATION_TIME`
 * switches on its own, as AndroidX does: AndroidX evaluates the expression every frame and mirrors
 * the float into the integer the layout reads (`updateFloat`).
 *
 * The fixture is refract's baked crossfade switch, `min(floor(animTime * 6), 1)`: branch 0 for the
 * first sixth of a second, then branch 1 for good. Stepped frame by frame — rather than jumped to a
 * late time — the player has to keep asking for frames while that expression reads the clock.
 */
val RcClockDrivenStateLayoutTest by testSuite {
  test("a clock driven index switches the state layout frame by frame") {
    val scene =
      ImageComposeScene(width = SIZE, height = SIZE, density = Density(1f)) {
        RcComposePlayer(RcPreparedDocument(document()), Modifier.size(SIZE.dp))
      }
    try {
      val reds = mutableListOf<Int>()
      val blues = mutableListOf<Int>()
      repeat(FRAMES) { frame ->
        scene.render(frame * FRAME_NANOS).use { image ->
          val pixel = image.toComposeImageBitmap().toPixelMap()[SIZE / 2, SIZE / 2]
          reds += (pixel.red * 255).toInt()
          blues += (pixel.blue * 255).toInt()
        }
      }
      assertTrue(reds.first() > 200 && blues.first() < 50, "starts on branch 0: ${reds.first()}")
      assertTrue(
        reds.last() < 50 && blues.last() > 200,
        "switches to branch 1 within ${FRAMES} frames; red per frame $reds",
      )
      // A transition, not a swap: some frame between shows both branches cross-fading.
      assertTrue(
        reds.indices.any { reds[it] in 30..225 && blues[it] in 30..225 },
        "cross-fades between branches; red $reds blue $blues",
      )
    } finally {
      scene.close()
    }
  }
}

private const val SIZE = 60

private const val INDEX = 20

private const val FRAMES = 120

private const val FRAME_NANOS = 16_666_667L

private const val RED = 0xffff0000.toInt()

private const val BLUE = 0xff0000ff.toInt()

// AndroidX `AnimatedFloatExpression` operator codes.
private const val MUL = 3

private const val MIN = 6

private const val FLOOR = 14

private val END = RcNoArg(RcOpcodes.CONTAINER_END)

private fun reference(id: Int) = RcFloatWord(0x7fc00000 or id)

private fun operator(code: Int) = RcFloatWord(0xff800000.toInt() or (0x310000 + code))

private fun document(): RcDocument {
  val operations =
    listOf<RcOperation>(
      RcFloatExpression(
        INDEX,
        listOf(
          reference(RcSystemVariables.ANIMATION_TIME),
          RcFloatWord.literal(6f),
          operator(MUL),
          operator(FLOOR),
          RcFloatWord.literal(1f),
          operator(MIN),
        ),
        animation = null,
      ),
      RcRootLayout(1),
      RcLayoutContent(2),
      RcStateLayout(
        componentId = 3,
        animationId = 30,
        horizontalPositioning = 1,
        verticalPositioning = 4,
        indexId = INDEX,
      ),
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE.toFloat())),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(SIZE.toFloat())),
      animationSpec(30),
      RcLayoutContent(4),
    ) +
      branch(componentId = 5, color = RED) +
      branch(componentId = 6, color = BLUE) +
      List(4) { END }
  return RcDocument(
    RcHeader(RcVersion(1, 0, 0), legacyWidth = SIZE, legacyHeight = SIZE, modern = false),
    operations,
  )
}

private fun branch(componentId: Int, color: Int): List<RcOperation> {
  val size = RcFloatWord.literal(SIZE.toFloat())
  return listOf(
    RcBoxLayout(componentId, 0, horizontalPositioning = 1, verticalPositioning = 4),
    RcWidthModifier(RcDimensionType.EXACT, size),
    RcHeightModifier(RcDimensionType.EXACT, size),
    animationSpec(0),
    RcLayoutContent(componentId * 100),
    RcCanvasLayout(componentId * 100 + 1, 0),
    RcWidthModifier(RcDimensionType.EXACT, size),
    RcHeightModifier(RcDimensionType.EXACT, size),
    RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
    RcPaintData(listOf(4, color)),
    RcDraw4(RcOpcodes.DRAW_RECT, RcFloatWord.literal(0f), RcFloatWord.literal(0f), size, size),
    END,
    END,
    END,
    END,
  )
}

private fun animationSpec(animationId: Int) =
  RcAnimationSpec(
    animationId = animationId,
    motionDurationMillis = RcFloatWord.literal(300f),
    motionEasingType = 4,
    visibilityDurationMillis = RcFloatWord.literal(300f),
    visibilityEasingType = 4,
    enterAnimation = RcLayoutAnimation.FadeIn,
    exitAnimation = RcLayoutAnimation.FadeOut,
  )
