package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A tap copies what a canvas the clock gate ([RcClockDrawGate]) skipped still shows: the canvas
 * beside it reads the clock, so frames go on, while its own last draw read none.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
class RcClockDrawGateActionTest {
  @Test
  fun aTapCopiesTheTextACanvasTheClockGateSkippedStillShows() =
    runSkikoComposeUiTest(size = Size(WIDTH * 2f, HEIGHT.toFloat()), density = Density(1f)) {
      mainClock.autoAdvance = false
      val events = mutableListOf<RcPlayerEvent>()
      setContent { RcComposePlayer(document(), Modifier.fillMaxSize(), onEvent = events::add) }
      repeat(FRAMES) {
        mainClock.advanceTimeByFrame()
        waitForIdle()
      }

      onNode(hasClickAction()).performTouchInput { click() }

      val sent = events.filterIsInstance<RcPlayerEvent.HostNamedAction>().single().value
      assertEquals("${COUNT + 1}", (sent as RcHostActionValue.TextValue).value)
    }

  private fun document(): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    return RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = WIDTH * 2, legacyHeight = HEIGHT, modern = false),
      listOf(
        RcTextData(ACTION_NAME_ID, "copy"),
        RcFloatConstant(COUNT_ID, RcFloatWord.literal(COUNT)),
        RcFloatExpression(
          TIME_ID,
          listOf(RcFloatWord(NAN_REFERENCE or RcSystemVariables.ANIMATION_TIME)),
          animation = null,
        ),
        RcRootLayout(1),
        RcLayoutContent(2),
        RcRowLayout(3, 0, 1, 4, RcFloatWord.literal(0f)),
        // Fades with the clock, so the player keeps framing; a layer moves no layout, so the
        // gate stays on (rcChangesLayoutOnItsOwn).
        RcCanvasLayout(4, 0),
        *size(),
        RcGraphicsLayerModifier(
          listOf(
            RcGraphicsLayerAttribute.FloatValue(
              RcGraphicsLayerModifier.ALPHA,
              RcFloatWord(NAN_REFERENCE or TIME_ID),
            ),
          ),
        ),
        RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        RcPaintData(listOf(4, RED)),
        rect(),
        end,
        end,
        // Draws its count + 1 and reads no clock: the gate skips it once it has drawn.
        RcCanvasLayout(5, 0),
        *size(),
        RcClickModifier,
        RcHostNamedAction(ACTION_NAME_ID, RcHostNamedActionValue.TextValue(TEXT_ID)),
        end,
        RcFloatExpression(
          COMPUTED_ID,
          listOf(
            RcFloatWord(NAN_REFERENCE or COUNT_ID),
            RcFloatWord.literal(1f),
            RcFloatExpressionEvaluator.operatorWord(
              RcFloatExpressionEvaluator.OFFSET + ADD_OPERATOR,
            ),
          ),
          animation = null,
        ),
        RcTextFromFloat(
          TEXT_ID,
          RcFloatWord(NAN_REFERENCE or COMPUTED_ID),
          digitsBefore = 255,
          digitsAfter = 2,
          flags = 517,
        ),
        RcPaintData(listOf(4, RED)),
        rect(),
        end,
        end,
        end,
        end,
      ),
    )
  }

  private fun size(): Array<RcOperation> =
    arrayOf(
      RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(WIDTH.toFloat())),
      RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(HEIGHT.toFloat())),
    )

  private fun rect() =
    RcDraw4(
      RcOpcodes.DRAW_RECT,
      RcFloatWord.literal(0f),
      RcFloatWord.literal(0f),
      RcFloatWord.literal(WIDTH.toFloat()),
      RcFloatWord.literal(HEIGHT.toFloat()),
    )

  private companion object {
    const val WIDTH = 20
    const val HEIGHT = 20
    const val RED = 0xffff0000.toInt()
    const val ACTION_NAME_ID = 40
    const val COUNT_ID = 41
    const val TIME_ID = 42
    const val COMPUTED_ID = 43
    const val TEXT_ID = 44
    const val COUNT = 3f
    const val FRAMES = 5

    /** A float word that reads the value at an id: a NaN whose payload is the id. */
    const val NAN_REFERENCE = 0x7fc00000

    /** AndroidX AnimatedFloatExpression ADD. */
    const val ADD_OPERATOR = 1
  }
}
