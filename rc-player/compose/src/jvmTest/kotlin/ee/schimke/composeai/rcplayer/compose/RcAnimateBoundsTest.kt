package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReusableContentHost
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * A component's bounds animation (`animateRcBounds`) through the transitions a document's oracles
 * don't cover: a component no longer laid out, detached and attached again or reused, a spec
 * change, a position change during a size move, and a host clock that never moves.
 */
class RcAnimateBoundsTest {
  @Test
  fun aMoveEndsOnTimeWhenTheComponentIsNoLongerLaidOut() {
    val box = AnimatedBox()
    box.renderFrame()
    box.width = MOVED_WIDTH
    box.renderFrame()

    box.layOut = false
    box.renderFramesFor(LINEAR_SPEC_MILLIS * 2)

    assertTrue(box.activity.isIdle, "the move is still running")
    box.close()
  }

  @Test
  fun aComponentAttachedAgainMidMoveShowsItsTargetAndIsIdle() {
    val box = AnimatedBox()
    box.renderFrame()
    box.width = MOVED_WIDTH
    box.renderFrame() // lays the change out
    box.renderFrame() // the move's first frame

    box.active = false
    box.renderFrame()
    box.active = true
    box.renderFrame()

    assertEquals(MOVED_WIDTH, box.laidOutWidth)
    assertTrue(box.activity.isIdle, "a move with no frames is still registered")
    box.close()
  }

  @Test
  fun aReusedComponentStartsAtItsNewSizeWithoutAMove() {
    val box = AnimatedBox()
    box.renderFrame()
    box.active = false
    box.renderFrame()

    box.width = MOVED_WIDTH
    box.active = true
    box.renderFrame()

    assertEquals(MOVED_WIDTH, box.laidOutWidth)
    assertTrue(box.activity.isIdle, "the reused component moves from its old size")
    box.close()
  }

  @Test
  fun aSpecChangeMidMoveKeepsTheCurveTheMoveStartedWith() {
    val box = AnimatedBox()
    box.renderFrame()
    box.width = MOVED_WIDTH
    box.renderFrame() // lays the change out
    box.renderFrame() // the move's first frame

    box.spec = linearSpec(SLOW_SPEC_MILLIS)
    box.renderFramesFor(LINEAR_SPEC_MILLIS)

    assertEquals(MOVED_WIDTH, box.laidOutWidth, "the move did not end on its own spec's time")
    box.close()
  }

  @Test
  fun theMoveAfterASpecChangeUsesTheNewSpec() {
    val box = AnimatedBox()
    box.renderFrame()
    box.width = MOVED_WIDTH
    // A whole move on the first spec: its layout frame, its first frame, then its duration.
    box.renderFramesFor(LINEAR_SPEC_MILLIS + FRAME_MILLIS * 2)
    box.spec = linearSpec(SLOW_SPEC_MILLIS)
    box.width = 0f
    box.renderFrame() // lays the change out
    box.renderFrame() // the move's first frame

    box.renderFramesFor(LINEAR_SPEC_MILLIS)

    // Linear over the slow spec: back from the moved width by its share of the time.
    val expected = MOVED_WIDTH * (1 - LINEAR_SPEC_MILLIS.toFloat() / SLOW_SPEC_MILLIS)
    assertEquals(expected, box.laidOutWidth, PLACEMENT_TOLERANCE_PX)
    box.close()
  }

  @Test
  fun aPositionChangeDuringASizeMoveEndsWithIt() {
    // AndroidX keeps one start for x, y, width and height.
    val box = AnimatedBox()
    box.renderFrame()
    box.width = MOVED_WIDTH
    box.renderFrame() // lays the change out
    box.renderFrame() // the move's first frame
    box.lead = MOVED_LEAD
    box.renderFrame()

    // The move started a frame before the lead changed.
    box.renderFramesFor(LINEAR_SPEC_MILLIS - FRAME_MILLIS)

    assertEquals(MOVED_WIDTH, box.laidOutWidth)
    assertEquals(MOVED_LEAD, box.laidOutX)
    box.close()
  }

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aFrozenHostClockHoldsAChangeAndLetsATestGoIdle() = frozenHostClockGoesIdle(deferred = false)

  @OptIn(ExperimentalTestApi::class)
  @Test
  fun aFrozenHostClockLetsADeferringPlayerGoIdle() = frozenHostClockGoesIdle(deferred = true)

  /**
   * A host holds the document clock (a preview at one time) and changes a value: the change holds
   * at its origin, as AndroidX holds it, and a test with `autoAdvance` still goes idle.
   */
  @OptIn(ExperimentalTestApi::class)
  private fun frozenHostClockGoesIdle(deferred: Boolean) =
    runSkikoComposeUiTest(
      size = Size(ORACLE.documentSizePx.toFloat(), ORACLE.documentSizePx.toFloat()),
      density = Density(1f),
      testTimeout = IDLE_TEST_TIMEOUT,
    ) {
      val oracle = ORACLE
      val values = mutableStateMapOf<String, RcNamedValue>()
      val widths = HashMap<Int, Int>()
      setContent {
        CompositionLocalProvider(
          LocalRcAnimationClock provides RcAnimationClock { FROZEN_CLOCK_SECONDS },
          LocalRcDeferLayoutAnimations provides deferred,
          LocalRcComponentCoordinates provides
            RcComponentCoordinatesListener { id, coordinates ->
              widths[id] = coordinates.size.width
            },
        ) {
          RcComposePlayer(
            oracle.documentBytes,
            Modifier.size(oracle.documentSizePx.dp),
            namedValues = values,
          )
        }
      }
      waitForIdle()
      val firstWrite = oracle.hostValueWrites.values.first()

      values[oracle.hostValueName] = RcNamedValue.FloatValue(firstWrite)
      waitForIdle()

      val held = oracle.expectedBounds.last().mapValues { it.value.width.toInt() }
      assertEquals(held, widths.filterKeys { it in held })
    }

  /** A box whose bounds animate in a lookahead scope, on frames [FRAME_MILLIS] apart. */
  private class AnimatedBox {
    var width by mutableFloatStateOf(0f)
    var lead by mutableFloatStateOf(0f)
    var spec by mutableStateOf(linearSpec(LINEAR_SPEC_MILLIS))
    /** Whether the parent still measures and places the box. */
    var layOut by mutableStateOf(true)
    /** Whether the box's content is active, as a lazy list's reused slot is. */
    var active by mutableStateOf(true)
    val activity = RcLayoutAnimationActivity()
    var laidOutWidth = Float.NaN
    var laidOutX = Float.NaN
    private var frameMillis = 0L

    private val scene =
      ImageComposeScene(width = SCENE_SIZE_PX, height = SCENE_SIZE_PX, density = Density(1f)) {
        CompositionLocalProvider(LocalRcLayoutAnimationActivity provides activity) {
          LookaheadScope {
            Layout(
              content = {
                ReusableContentHost(active) {
                  Row {
                    Spacer(Modifier.width(lead.dp))
                    Box(
                      Modifier.animateRcBounds(this@LookaheadScope, spec)
                        .onPlaced {
                          laidOutWidth = it.size.width.toFloat()
                          laidOutX = it.positionInParent().x
                        }
                        .size(width.dp, BOX_HEIGHT.dp),
                    )
                  }
                }
              },
            ) { measurables, constraints ->
              val placeables = if (layOut) measurables.map { it.measure(constraints) } else listOf()
              layout(constraints.maxWidth, constraints.maxHeight) {
                placeables.forEach { it.place(0, 0) }
              }
            }
          }
        }
      }

    fun renderFrame() {
      Snapshot.sendApplyNotifications()
      scene.render(frameMillis.milliseconds.inWholeNanoseconds)
      frameMillis += FRAME_MILLIS
    }

    fun renderFramesFor(millis: Long) = repeat((millis / FRAME_MILLIS).toInt()) { renderFrame() }

    fun close() = scene.close()
  }

  private companion object {
    const val FRAME_MILLIS = 100L
    /** A linear spec's duration, three frames long. */
    const val LINEAR_SPEC_MILLIS = 300L
    /** A spec over ten frames: mid-way when [LINEAR_SPEC_MILLIS] is up. */
    const val SLOW_SPEC_MILLIS = 1_000L
    const val MOVED_WIDTH = 100f
    const val MOVED_LEAD = 40f
    const val BOX_HEIGHT = 10
    const val SCENE_SIZE_PX = 200
    /** A width change on a frozen clock: AndroidX holds it at its origin on every frame. */
    val ORACLE by lazy { RcSizeAnimationOracle.load("width-step0") }
    const val FROZEN_CLOCK_SECONDS = 2.5f
    const val PLACEMENT_TOLERANCE_PX = RC_ORACLE_PLACEMENT_TOLERANCE_PX

    /** AndroidX remote-core `Easing.LINEAR`. */
    const val ANDROIDX_EASING_LINEAR = 4

    /** Long enough for a few hundred frames, short enough to fail a hang quickly. */
    val IDLE_TEST_TIMEOUT = 20.seconds

    fun linearSpec(durationMillis: Long): RcAnimationSpec =
      DefaultRcAnimationSpec.copy(
        motionDurationMillis = RcFloatWord.literal(durationMillis.toFloat()),
        motionEasingType = ANDROIDX_EASING_LINEAR,
      )
  }
}
