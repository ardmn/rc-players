@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A click handler moves with the offsets written before it and not with those written after it, as
 * a Compose modifier chain would: `offset -> onClick` is pressed where the component is drawn,
 * `onClick -> offset` where it was laid out (`interactivity_click_before_and_after_offset`,
 * `interactivity_hit_testing_bounds`, Gerrit 4302372 patch set 9).
 *
 * This player used to put every press handler inside every offset of its component, so a click
 * written before an offset answered at the shifted box and missed the box it was declared on.
 */
val RcClickOffsetOrderTest by testSuite {
  testSuite("a click hit tests the frame of the offsets written before it") {
    for (multiClick in listOf(false, true)) for (case in Case.entries) {
      test("multiClick=$multiClick, $case") {
        val presses =
          listOf(
            UN_OFFSET to (!case.shifted && !case.paddedFirst),
            SHIFTED to (case.shifted && !case.paddedFirst),
            UN_OFFSET_CONTENT to !case.shifted,
            SHIFTED_CONTENT to case.shifted,
          )
        for ((press, fires) in presses) {
          runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
            val events = mutableListOf<RcPlayerEvent>()
            setContent { RcComposePlayer(document(case.chain(multiClick)), onEvent = events::add) }
            waitForIdle()
            onRoot().performTouchInput {
              down(press)
              up()
            }
            mainClock.advanceTimeBy(1_500)
            assertEquals(
              if (fires) listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(77)) else emptyList(),
              events,
              "$case multiClick=$multiClick press=$press",
            )
          }
        }
      }
    }
  }

  /**
   * `onClick -> offset(80, 0) -> clipRect` on a 60px box: drawn, and clipped, at 80..140 but
   * pressed where it was laid out, at 0..60. Handlers installed inside the clip and moved back by
   * the offset were cut down to the empty intersection of the two frames, so nothing answered.
   */
  testSuite("a clip written after the offset does not cut the un offset handler") {
    val shift = RcOffsetModifier(RcFloatWord.literal(80f), RcFloatWord.literal(0f))
    for (multiClick in listOf(false, true)) for (padded in listOf(false, true)) {
      test("multiClick=$multiClick, padded=$padded") {
        for ((press, fires) in listOf(Offset(30f, 30f) to true, Offset(110f, 30f) to false)) {
          runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
            val events = mutableListOf<RcPlayerEvent>()
            val chain = buildList {
              add(click(multiClick))
              add(listOf(shift))
              add(listOf(RcClipRectModifier))
              if (padded) add(listOf(padding()))
            }
            setContent { RcComposePlayer(document(chain, side = 60f), onEvent = events::add) }
            waitForIdle()
            onRoot().performTouchInput {
              down(press)
              up()
            }
            mainClock.advanceTimeBy(1_500)
            assertEquals(
              if (fires) listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(77)) else emptyList(),
              events,
              "multiClick=$multiClick padded=$padded press=$press",
            )
          }
        }
      }
    }
  }

  /**
   * `onClick -> offset -> ripple`: the handler is at the laid-out box and the ripple is drawn 40px
   * further on, so a press has to be moved back by the offset to start the wave under the finger.
   */
  testSuite("the ripple starts under the finger when the click precedes the offset") {
    for (multiClick in listOf(false, true)) {
      test("multiClick=$multiClick") {
        runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
          setContent {
            RcComposePlayer(
              document(listOf(click(multiClick), listOf(offset()), listOf(RcRippleModifier))),
            )
          }
          waitForIdle()
          mainClock.autoAdvance = false
          // In both the handler's 0..100 and the ripple's 40..140.
          val press = Offset(70f, 70f)
          onRoot().performTouchInput { down(press) }
          mainClock.advanceTimeBy(48)
          val pixels = onRoot().captureToImage().toPixelMap()
          var x = 0.0
          var y = 0.0
          var lit = 0.0
          for (py in 0 until pixels.height) for (px in 0 until pixels.width) {
            val light = pixels[px, py].red.toDouble()
            x += px * light
            y += py * light
            lit += light
          }
          assertTrue(lit > 0.0, "no ripple drawn (multiClick=$multiClick)")
          assertTrue(
            abs(x / lit - press.x) < 2.0 && abs(y / lit - press.y) < 2.0,
            "the ripple started at (${x / lit}, ${y / lit}), not under the press at $press " +
              "(multiClick=$multiClick)",
          )
          onRoot().performTouchInput { up() }
        }
      }
    }
  }
}

/**
 * The modifier chains tried, after the box's 100 x 100 size; [shifted] says whether the click
 * should answer at the box moved by (40, 40) rather than where it was laid out, and [paddedFirst]
 * whether the padding is written before it, and so is outside what it answers in.
 */
private enum class Case(
  val shifted: Boolean,
  val paddedFirst: Boolean,
  val chain: (Boolean) -> List<List<RcOperation>>,
) {
  CLICK_THEN_OFFSET(false, false, { listOf(click(it), listOf(offset())) }),
  OFFSET_THEN_CLICK(true, false, { listOf(listOf(offset()), click(it)) }),
  PADDING_CLICK_OFFSET(false, true, { listOf(listOf(padding()), click(it), listOf(offset())) }),
  CLICK_OFFSET_PADDING(false, false, { listOf(click(it), listOf(offset()), listOf(padding())) }),
  OFFSET_CLICK_PADDING(true, false, { listOf(listOf(offset()), click(it), listOf(padding())) }),
  PADDING_OFFSET_CLICK(true, true, { listOf(listOf(padding()), listOf(offset()), click(it)) }),
}

@OptIn(ExperimentalTestApi::class) private const val SCENE = 160f

/** In the laid-out box's padding, outside the shifted one. */
private val UN_OFFSET = Offset(10f, 10f)

/** In the shifted box's padding, outside the laid-out one. */
private val SHIFTED = Offset(130f, 130f)

/** Inside the laid-out box's padding, outside the shifted box. */
private val UN_OFFSET_CONTENT = Offset(30f, 30f)

/** Inside the shifted box's padding, outside the laid-out box. */
private val SHIFTED_CONTENT = Offset(110f, 110f)

@OptIn(ExperimentalTestApi::class) private val END = RcNoArg(RcOpcodes.CONTAINER_END)

private fun offset() = RcOffsetModifier(RcFloatWord.literal(40f), RcFloatWord.literal(40f))

private fun padding(): RcPaddingModifier {
  val inset = RcFloatWord.literal(20f)
  return RcPaddingModifier(inset, inset, inset, inset)
}

/** A click sending host action 77, as a plain click or a single-tap multi-click. */
private fun click(multiClick: Boolean): List<RcOperation> =
  listOf(
    if (multiClick) RcMultiClickModifier(RcMultiClickType.SINGLE) else RcClickModifier,
    RcHostAction(77),
    END,
  )

/** A [side]-square box at the origin of a 160px scene, with [modifiers] after its size. */
private fun document(modifiers: List<List<RcOperation>>, side: Float = 100f): RcDocument =
  RcDocument(
    RcHeader(
      RcVersion(1, 0, 0),
      legacyWidth = SCENE.toInt(),
      legacyHeight = SCENE.toInt(),
      modern = false,
    ),
    buildList {
      add(RcRootLayout(1))
      add(RcBoxLayout(2, 20, 1, 1))
      add(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(side)))
      add(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(side)))
      modifiers.forEach(::addAll)
      add(END)
      add(END)
    },
  )
