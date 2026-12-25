package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertTrue

/**
 * Shared set-up of the click-chain specs: one [BOX_SIDE] box per component carrying a chain of
 * click, multi-click and layout modifiers, played with touch input on Compose's test clock (event
 * time follows [SkikoComposeUiTest.mainClock]).
 */
@OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class, ExperimentalComposeUiApi::class)
abstract class RcClickChainTestBase {

  protected fun tapAt(
    press: Offset,
    chain: List<List<RcOperation>>,
    flatten: Boolean = false,
  ): List<RcPlayerEvent> = play(chain, flatten) { tap(press) }

  protected fun holdAt(press: Offset, chain: List<List<RcOperation>>): List<RcPlayerEvent> =
    play(chain) { hold(press) }

  protected fun doubleTapAt(press: Offset, chain: List<List<RcOperation>>): List<RcPlayerEvent> =
    play(chain) { doubleTap(press) }

  /**
   * Runs [gesture] on one box carrying [chain], waits out pending single taps, returns the events.
   * With [manualClock] the clock moves only when the gesture advances it.
   */
  protected fun play(
    chain: List<List<RcOperation>>,
    flatten: Boolean = false,
    manualClock: Boolean = false,
    gesture: SkikoComposeUiTest.() -> Unit,
  ): List<RcPlayerEvent> =
    playDocument(document(componentChains = listOf(chain)), flatten, manualClock, gesture)

  /** [play] on a whole [document]. */
  protected fun playDocument(
    document: RcDocument,
    flatten: Boolean = false,
    manualClock: Boolean = false,
    gesture: SkikoComposeUiTest.() -> Unit,
  ): List<RcPlayerEvent> {
    val events = mutableListOf<RcPlayerEvent>()
    runSkikoComposeUiTest(size = Size(SCENE, SCENE), density = Density(1f)) {
      mainClock.autoAdvance = !manualClock
      setContent {
        CompositionLocalProvider(
          LocalRcFlattenLayout provides flatten,
          LocalRcDeferLayoutAnimations provides flatten,
        ) {
          RcComposePlayer(document, onEvent = events::add)
        }
      }
      waitForIdle()
      gesture()
      mainClock.advanceTimeBy(SETTLE_MILLIS)
      waitForIdle()
    }
    return events
  }

  protected fun SkikoComposeUiTest.tap(press: Offset) {
    onRoot().performTouchInput {
      down(press)
      up()
    }
  }

  /** Two taps with no time between them. */
  protected fun SkikoComposeUiTest.doubleTap(press: Offset) {
    onRoot().performTouchInput {
      down(press)
      up()
      down(press)
      up()
    }
  }

  protected fun SkikoComposeUiTest.hold(press: Offset) {
    onRoot().performTouchInput { down(press) }
    mainClock.advanceTimeBy(HOLD_MILLIS)
    onRoot().performTouchInput { up() }
  }

  protected fun SkikoComposeUiTest.pressDown(press: Offset) {
    onRoot().performTouchInput { down(press) }
  }

  protected fun SkikoComposeUiTest.release() {
    onRoot().performTouchInput { up() }
  }

  /** The red-weighted mean pixel of the scene: the middle of a ripple drawn over black. */
  protected fun SkikoComposeUiTest.rippleCentre(): Offset {
    val pixels = onRoot().captureToImage().toPixelMap()
    var weight = 0f
    var sum = Offset.Zero
    for (x in 0 until pixels.width) for (y in 0 until pixels.height) {
      val red = pixels[x, y].red
      weight += red
      sum += Offset(x * red, y * red)
    }
    assertTrue(weight > 0f, "a ripple is drawn")
    return sum / weight
  }

  protected fun hostActions(vararg actionIds: Int): List<RcPlayerEvent> = actionIds.map {
    RcPlayerEvent.HostAction(it)
  }

  protected companion object {
    const val SCENE = 200f
    const val BOX_SIDE = 100f
    const val PADDING_INSET = 10f
    const val FRACTIONAL_INSET = 10.4f
    const val SETTLE_MILLIS = 1_500L
    const val HOLD_MILLIS = 1_000L

    const val COLUMN_ID = 2
    const val FIRST_BOX_ID = 3
    const val NO_ANIMATION = -1
    const val START = 1
    const val TOP = 1

    const val FIRST_HANDLER = 1
    const val SECOND_HANDLER = 2
    const val THIRD_HANDLER = 3
    const val FOURTH_HANDLER = 4

    /** Inside every padding written in these chains: the box centre. */
    val BOX_CENTER = Offset(BOX_SIDE / 2, BOX_SIDE / 2)

    /** Inside the first padding only: outside a click written after one padding. */
    val RING = Offset(PADDING_INSET / 2, PADDING_INSET / 2)

    /** Between the first and the second of two paddings: inside the first click only. */
    val MIDDLE_RING = Offset(PADDING_INSET * 1.5f, PADDING_INSET * 1.5f)

    /** Just right of the second padding's edge, 20 px in with 0.5 px to spare. */
    val JUST_PAST_TWO_PADDINGS = Offset(2 * PADDING_INSET + 0.5f, BOX_SIDE / 2)

    /** The centre of the second of two boxes stacked in a column. */
    val SECOND_BOX_CENTER = Offset(BOX_SIDE / 2, BOX_SIDE + BOX_SIDE / 2)

    val END = RcNoArg(RcOpcodes.CONTAINER_END)

    fun padding(inset: Float = PADDING_INSET): List<RcOperation> {
      val side = RcFloatWord.literal(inset)
      return listOf(RcPaddingModifier(side, side, side, side))
    }

    /** A click modifier whose actions send host actions [actionIds] in this order. */
    fun click(vararg actionIds: Int): List<RcOperation> =
      listOf(RcClickModifier) + actionIds.map { RcHostAction(it) } + END

    fun single(actionId: Int): List<RcOperation> = multiClick(RcMultiClickType.SINGLE, actionId)

    fun long(actionId: Int): List<RcOperation> = multiClick(RcMultiClickType.LONG, actionId)

    fun double(actionId: Int): List<RcOperation> = multiClick(RcMultiClickType.DOUBLE, actionId)

    /** A touch-down observer sending host action [actionId]. */
    fun touchDown(actionId: Int): List<RcOperation> =
      listOf(RcTouchDownModifier, RcHostAction(actionId), END)

    private fun multiClick(type: RcMultiClickType, actionId: Int): List<RcOperation> =
      listOf(RcMultiClickModifier(type), RcHostAction(actionId), END)

    /** One [BOX_SIDE] black box per entry of [componentChains], stacked, each with its chain. */
    fun document(
      componentChains: List<List<List<RcOperation>>>,
      data: List<RcOperation> = emptyList(),
      boxSide: Float = BOX_SIDE,
      sceneSide: Float = SCENE,
    ): RcDocument =
      documentOf(
        body =
          buildList {
            componentChains.forEachIndexed { index, chain ->
              add(RcBoxLayout(FIRST_BOX_ID + index, NO_ANIMATION, START, TOP))
              addAll(blackBox(boxSide))
              chain.forEach(::addAll)
              add(END)
            }
          },
        data = data,
        sceneSide = sceneSide,
      )

    /** A document whose column holds [body]; [data] (constants) comes before the layout. */
    fun documentOf(
      body: List<RcOperation>,
      data: List<RcOperation> = emptyList(),
      sceneSide: Float = SCENE,
    ): RcDocument =
      RcDocument(
        RcHeader(
          RcVersion(1, 0, 0),
          legacyWidth = sceneSide.toInt(),
          legacyHeight = sceneSide.toInt(),
          modern = false,
        ),
        data +
          listOf(
            RcRootLayout(1),
            RcColumnLayout(COLUMN_ID, NO_ANIMATION, START, TOP, RcFloatWord.literal(0f)),
          ) +
          body +
          listOf(END, END),
      )

    /** The size and background of a [BOX_SIDE] black box, to follow its layout operation. */
    fun blackBox(side: Float = BOX_SIDE): List<RcOperation> =
      listOf(
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(side)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(side)),
        RcBackgroundModifier(
          flags = 0,
          colorId = 0,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(0f),
          green = RcFloatWord.literal(0f),
          blue = RcFloatWord.literal(0f),
          alpha = RcFloatWord.literal(1f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
      )
  }
}
