package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.ReusableContent
import androidx.compose.runtime.ReusableContentHost
import androidx.compose.runtime.getValue
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.roundToInt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.DurationUnit

/** A component's bounds animation (`animateRcBounds`) through the transitions no oracle covers. */
@OptIn(ExperimentalTestApi::class)
class RcAnimateBoundsTest {
  @Test
  fun aMoveEndsOnTimeWhenTheComponentIsNoLongerLaidOut() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.width = MOVED_WIDTH
      box.renderFrame()

      box.layOut = false
      box.renderFramesFor(RC_LINEAR_SPEC_MILLIS * 2)

      assertTrue(actual = box.activity.isIdle, message = "the move is still running")
    }

  @Test
  fun aComponentMovedToAnotherParentMidMoveShowsItsTargetAndIsIdle() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)

      box.inSecondParent = true
      box.renderFrame()

      assertEquals(expected = MOVED_WIDTH, actual = box.laidOutWidth)
      assertTrue(
        actual = box.activity.isIdle,
        message = "a move with no frames is still registered",
      )
    }

  @Test
  fun aReusedComponentStartsAtItsNewSizeWithoutAMove() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.active = false
      box.renderFrame()

      box.width = MOVED_WIDTH
      box.active = true
      box.renderFrame()

      assertEquals(expected = MOVED_WIDTH, actual = box.laidOutWidth)
      assertTrue(
        actual = box.activity.isIdle,
        message = "the reused component moves from its old size",
      )
    }

  @Test
  fun aComponentReusedForOtherContentMidMoveStopsTheMove() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)

      box.reuseKey += 1
      box.renderFrame()

      assertEquals(expected = MOVED_WIDTH, actual = box.laidOutWidth)
      assertTrue(actual = box.activity.isIdle, message = "the old content's move is still running")
    }

  @Test
  fun aSpecChangeMidMoveKeepsTheCurveTheMoveStartedWith() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)

      box.spec = linearRcAnimationSpec(motionMillis = SLOW_SPEC_MILLIS)
      box.renderFramesFor(RC_LINEAR_SPEC_MILLIS)

      assertEquals(
        expected = MOVED_WIDTH,
        actual = box.laidOutWidth,
        message = "the move did not end on its own spec's time",
      )
    }

  @Test
  fun theMoveAfterASpecChangeUsesTheNewSpec() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.width = MOVED_WIDTH
      // A whole move on the first spec: its layout frame, its first frame, then its duration.
      box.renderFramesFor(RC_LINEAR_SPEC_MILLIS + RC_SCENE_FRAME_MILLIS * 2)
      box.spec = linearRcAnimationSpec(motionMillis = SLOW_SPEC_MILLIS)
      box.startMove(toWidth = 0f)

      box.renderFramesFor(RC_LINEAR_SPEC_MILLIS)

      // Linear over the slow spec: back from the moved width by its share of the time.
      val expected = MOVED_WIDTH * (1 - RC_LINEAR_SPEC_MILLIS.toFloat() / SLOW_SPEC_MILLIS)
      assertEquals(
        expected = expected,
        actual = box.laidOutWidth,
        absoluteTolerance = PLACEMENT_TOLERANCE_PX,
      )
    }

  /**
   * AndroidX `AnimateMeasure.updateTarget`: on any target change every bound (x, y, width, height)
   * restarts from where it is, and the move keeps its start, so its progress p carries on.
   */
  @Test
  fun aPositionChangeDuringASizeMoveReBasesEveryBoundAndKeepsTheProgress() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)
      box.lead = MOVED_LEAD
      box.renderFrame() // one frame in: the lead's change re-bases the move
      val widthWhenReBased = lerp(start = 0f, stop = MOVED_WIDTH, fraction = progressAfterFrames(1))

      box.renderFrame()

      val progress = progressAfterFrames(2)
      assertEquals(
        expected = lerp(start = widthWhenReBased, stop = MOVED_WIDTH, fraction = progress),
        actual = box.laidOutWidth,
        absoluteTolerance = PLACEMENT_TOLERANCE_PX,
      )
      assertEquals(
        expected = lerp(start = 0f, stop = MOVED_LEAD, fraction = progress),
        actual = box.laidOutX,
        absoluteTolerance = PLACEMENT_TOLERANCE_PX,
      )
      box.renderFrame()
      assertEquals(expected = MOVED_WIDTH, actual = box.laidOutWidth)
      assertEquals(expected = MOVED_LEAD, actual = box.laidOutX)
    }

  /**
   * AndroidX `AnimateMeasure.updateTarget` restarts the whole measure's start time when the
   * visibility changes: the move goes on from where it is over the whole spec.
   */
  @Test
  fun aVisibilityChangeMidMoveRestartsTheMoveFromWhereItIs() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)
      box.visibility = RcAndroidxVisibility.INVISIBLE
      box.renderFrame() // one frame in: the change restarts the move
      val widthWhenRestarted =
        lerp(start = 0f, stop = MOVED_WIDTH, fraction = progressAfterFrames(1))
      box.renderFrame() // the restarted move's first frame

      box.renderFramesFor(RC_SCENE_FRAME_MILLIS * 2)

      assertEquals(
        expected =
          lerp(start = widthWhenRestarted, stop = MOVED_WIDTH, fraction = progressAfterFrames(2)),
        actual = box.laidOutWidth,
        absoluteTolerance = PLACEMENT_TOLERANCE_PX,
      )
    }

  /** On a host clock too, a visibility change restarts the move from where the clock had it. */
  @Test
  fun aVisibilityChangeMidMoveOnAHostClockRestartsTheMoveFromWhereItIs() {
    var clockSeconds by mutableFloatStateOf(RC_FROZEN_HOST_CLOCK_SECONDS)
    AnimatedBox(hostClock = { clockSeconds }).use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)
      clockSeconds += HALF_A_SPEC_SECONDS
      box.renderFrame()
      val widthWhenRestarted = box.laidOutWidth
      box.visibility = RcAndroidxVisibility.INVISIBLE
      box.renderFrame() // lays the change out
      box.renderFrame() // the restarted move's first frame, at its start

      clockSeconds += HALF_A_SPEC_SECONDS
      box.renderFrame()

      assertEquals(
        expected = MOVED_WIDTH / 2,
        actual = widthWhenRestarted,
        absoluteTolerance = PLACEMENT_TOLERANCE_PX,
        message = "half way when the visibility changes",
      )
      assertEquals(
        expected =
          lerp(
            start = widthWhenRestarted,
            stop = MOVED_WIDTH,
            fraction = HALF_A_SPEC_SECONDS / RC_LINEAR_SPEC_SECONDS,
          ),
        actual = box.laidOutWidth,
        absoluteTolerance = PLACEMENT_TOLERANCE_PX,
        message = "half way through the restarted move",
      )
    }
  }

  @Test
  fun aVisibilityChangeWithNoMoveRunningStartsNothing() =
    AnimatedBox().use { box ->
      box.renderFrame()

      box.visibility = RcAndroidxVisibility.INVISIBLE
      box.renderFrame()

      assertTrue(actual = box.activity.isIdle, message = "a move started")
    }

  /** A pass that measures the box but doesn't place it still lets the next change re-base it. */
  @Test
  fun aChangeAfterAPassThatMeasuredWithoutPlacingReBasesTheMove() =
    AnimatedBox().use { box ->
      box.renderFrame()
      box.placed = false
      box.width = MOVED_WIDTH
      box.renderFrame() // measures the change, places nothing
      box.renderFrame() // the move's first frame
      box.renderFrame() // one frame in

      box.width = 0f
      box.placed = true
      box.renderFrame() // two frames in: the change re-bases the move there
      val widthWhenReBased = lerp(start = 0f, stop = MOVED_WIDTH, fraction = progressAfterFrames(2))

      assertEquals(
        expected = lerp(start = widthWhenReBased, stop = 0f, fraction = progressAfterFrames(2)),
        actual = box.laidOutWidth,
        absoluteTolerance = PLACEMENT_TOLERANCE_PX,
      )
    }

  /**
   * AndroidX `AnimateMeasure.isDone` waits for the visibility time too, and a change before then
   * keeps the move's start: its motion is already at 1, so the box lands on the new width at once.
   */
  @Test
  fun aChangeAfterTheMotionButBeforeTheVisibilityTimeEndsLandsAtOnce() =
    AnimatedBox(
        linearRcAnimationSpec(
          motionMillis = SHORT_SPEC_MILLIS,
          visibilityMillis = RC_LINEAR_SPEC_MILLIS * 2,
        ),
      )
      .use { box ->
        box.renderFrame()
        box.startMove(toWidth = MOVED_WIDTH)
        box.renderFramesFor(SHORT_SPEC_MILLIS)

        box.width = 0f
        box.renderFrame()

        assertEquals(expected = 0f, actual = box.laidOutWidth)
        box.renderFramesFor(RC_LINEAR_SPEC_MILLIS * 2)
        assertTrue(actual = box.activity.isIdle, message = "the move outlived its visibility time")
      }

  /** AndroidX lands a move on the first frame whose motion progress reaches 1 (`isDone`). */
  @Test
  fun anOvershootingCurveLandsOnTheFirstFrameItReachesTheTarget() =
    AnimatedBox(
        linearRcAnimationSpec(
            motionMillis = SLOW_SPEC_MILLIS,
            visibilityMillis = RC_SCENE_FRAME_MILLIS,
          )
          .copy(motionEasingType = RcAndroidxEasing.CUBIC_OVERSHOOT),
      )
      .use { box ->
        box.renderFrame()
        box.width = MOVED_WIDTH
        box.renderFrame() // lays the change out

        val widths =
          List((SLOW_SPEC_MILLIS / RC_SCENE_FRAME_MILLIS).toInt()) {
            box.renderFrame()
            box.laidOutWidth
          }

        assertTrue(actual = widths.all { it <= MOVED_WIDTH }, message = "$widths")
        assertEquals(expected = MOVED_WIDTH, actual = widths.last())
      }

  /** AndroidX's `stateLayout_instantTransition_whenDurationIsZero`: a zero spec snaps. */
  @Test
  fun aZeroDurationSpecLandsAChangeOnItsLayout() =
    AnimatedBox(linearRcAnimationSpec(motionMillis = 0, visibilityMillis = 0)).use { box ->
      box.renderFrame()
      box.width = MOVED_WIDTH

      box.renderFrame()

      assertEquals(expected = MOVED_WIDTH, actual = box.laidOutWidth)
      box.renderFrame()
      assertTrue(actual = box.activity.isIdle, message = "a zero-length move is still running")
    }

  @Test
  fun aNegativeDurationScaleTimesAMoveAsTheDefaultScale() =
    negativeOrNaNDurationScaleTimesAMoveAsTheDefault(NEGATIVE_DURATION_SCALE)

  @Test
  fun aDurationScaleThatIsNotANumberTimesAMoveAsTheDefaultScale() =
    negativeOrNaNDurationScaleTimesAMoveAsTheDefault(Float.NaN)

  private fun negativeOrNaNDurationScaleTimesAMoveAsTheDefault(scaleFactor: Float) =
    AnimatedBox(context = motionDurationScale(scaleFactor)).use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)

      box.renderFramesFor(RC_LINEAR_SPEC_MILLIS)

      assertEquals(expected = MOVED_WIDTH, actual = box.laidOutWidth)
      assertTrue(actual = box.activity.isIdle, message = "the move is still running")
    }

  @Test
  fun aFrozenHostClockHoldsAChangeAndLetsATestGoIdle() =
    frozenHostClockHoldsAChange(deferred = false)

  @Test
  fun aFrozenHostClockHoldsAChangeInADeferringPlayer() =
    frozenHostClockHoldsAChange(deferred = true)

  /**
   * A host holds the document clock (a preview at one time) and changes a value: the change holds
   * at its origin as AndroidX holds it, the test goes idle, and moving the clock lands it.
   */
  private fun frozenHostClockHoldsAChange(deferred: Boolean) =
    runOracleComposeUiTest(oracle = FROZEN_CLOCK_WIDTH_ORACLE, testTimeout = IDLE_TEST_TIMEOUT) {
      val oracle = FROZEN_CLOCK_WIDTH_ORACLE
      val values = mutableStateMapOf<String, RcNamedValue>()
      val widths = HashMap<Int, Int>()
      var clockSeconds by mutableFloatStateOf(RC_FROZEN_HOST_CLOCK_SECONDS)
      setOracleContent(
        oracle = oracle,
        namedValues = values,
        clock = RcAnimationClock { clockSeconds },
        deferLayoutAnimations = deferred,
        widths = widths,
      )
      waitForIdle()

      values[oracle.hostValueName] = RcNamedValue.FloatValue(oracle.hostValueWrites.values.first())
      waitForIdle()
      val held = oracle.expectedBounds.last().widthsPx()
      assertEquals(expected = held, actual = widths.filterKeys { it in held })
      clockSeconds += CLOCK_PAST_A_MOVE_SECONDS
      waitForIdle()

      val landed = MOVING_CLOCK_WIDTH_ORACLE.firstWriteLanded()
      assertEquals(expected = landed, actual = widths.filterKeys { it in landed })
    }

  @Test
  fun aMovingHostClockMovesAChangeWhenInfiniteFramesAreRefused() =
    movingHostClockLandsAChange(deferred = false)

  @Test
  fun aMovingHostClockMovesAChangeInADeferringPlayerWhenInfiniteFramesAreRefused() =
    movingHostClockLandsAChange(deferred = true)

  /**
   * The host's clock is the test's own, which a Compose UI test moves on every frame; its
   * `autoAdvance` refuses infinite animations' frames, which a finite move must not need.
   */
  private fun movingHostClockLandsAChange(deferred: Boolean) =
    runOracleComposeUiTest(oracle = MOVING_CLOCK_WIDTH_ORACLE, testTimeout = IDLE_TEST_TIMEOUT) {
      val oracle = MOVING_CLOCK_WIDTH_ORACLE
      val values = mutableStateMapOf<String, RcNamedValue>()
      val widths = HashMap<Int, Int>()
      val testClock = RcAnimationClock {
        mainClock.currentTime.milliseconds.toDouble(DurationUnit.SECONDS).toFloat()
      }
      setOracleContent(
        oracle = oracle,
        namedValues = values,
        clock = testClock,
        deferLayoutAnimations = deferred,
        widths = widths,
      )
      waitForIdle()

      values[oracle.hostValueName] = RcNamedValue.FloatValue(oracle.hostValueWrites.values.first())
      waitForIdle()
      mainClock.advanceTimeBy(CLOCK_PAST_A_MOVE_SECONDS.toDouble().seconds.inWholeMilliseconds)
      waitForIdle()

      val landed = oracle.firstWriteLanded()
      assertEquals(expected = landed, actual = widths.filterKeys { it in landed })
    }

  @Test
  fun aHostClockOutsideSnapshotStateResumesAHeldMoveWhenItMoves() {
    var clockMillis = 0L
    AnimatedBox(hostClock = { clockMillis.milliseconds.toDouble(DurationUnit.SECONDS).toFloat() })
      .use { box ->
        box.renderFrame()
        box.width = MOVED_WIDTH
        box.renderFramesFor(RC_LINEAR_SPEC_MILLIS)

        repeat(times = (RC_LINEAR_SPEC_MILLIS / RC_SCENE_FRAME_MILLIS).toInt() + 1) {
          clockMillis += RC_SCENE_FRAME_MILLIS
          box.renderFrame()
        }

        assertEquals(expected = MOVED_WIDTH, actual = box.laidOutWidth)
        assertTrue(actual = box.activity.isIdle, message = "the move is still running")
      }
  }

  /**
   * Pins a player-defined rule, as AndroidX has no clock swap: a swap carries the elapsed time
   * over, and the frame that composes the swap moves nothing.
   */
  @Test
  fun aHostClockRemovedWhileFramesAreRefusedCarriesTheMoveOnFromWhereItWasHeld() =
    AnimatedBox(context = RefusedInfiniteAnimations, hostClock = { RC_FROZEN_HOST_CLOCK_SECONDS })
      .use { box ->
        box.renderFrame()
        box.width = MOVED_WIDTH
        box.renderFramesFor(SLOW_SPEC_MILLIS)

        box.hostClock = null
        // The frame that composes the removal and the first frame on frames move nothing.
        box.renderFramesFor(RC_SCENE_FRAME_MILLIS * 3)

        assertEquals(
          expected = lerp(start = 0f, stop = MOVED_WIDTH, fraction = progressAfterFrames(1)),
          actual = box.laidOutWidth,
          absoluteTolerance = PLACEMENT_TOLERANCE_PX,
        )
      }

  /** A player waiting while every animation is held hears another one start beside them. */
  @Test
  fun aWatcherOfAHeldActivityHearsAnotherAnimationStart() {
    val activity = RcLayoutAnimationActivity()
    var secondRunning = false
    activity.add { true }
    activity.add { secondRunning }
    RcLayoutAnimationHold(activity).set(held = true)
    val statesRead = mutableSetOf<Any>()
    val heldBefore = Snapshot.observe(readObserver = { statesRead += it }) { activity.isHeld }
    var statesChanged = emptySet<Any>()
    val applyObserver = Snapshot.registerApplyObserver { changed, _ -> statesChanged = changed }

    secondRunning = true
    activity.onAnimationStarted()
    Snapshot.sendApplyNotifications()
    applyObserver.dispose()

    assertTrue(actual = heldBefore, message = "the first animation is not held")
    assertTrue(
      actual = statesChanged.any { it in statesRead },
      message = "the watcher of isHeld is not told",
    )
    assertFalse(actual = activity.isHeld, message = "a running animation is counted as held")
  }

  /** A move a clock that is not a number never starts tells a watcher of isHeld nothing new. */
  @Test
  fun aMoveHeldByAClockThatIsNotANumberDoesNotWakeAWatcherOnEachFrame() =
    AnimatedBox(hostClock = { Float.NaN }).use { box ->
      box.renderFrame()
      box.startMove(toWidth = MOVED_WIDTH)
      val statesRead = mutableSetOf<Any>()
      val heldBefore = Snapshot.observe(readObserver = { statesRead += it }) { box.activity.isHeld }
      var framesThatWokeTheWatcher = 0
      val applyObserver = Snapshot.registerApplyObserver { changed, _ ->
        if (changed.any { it in statesRead }) framesThatWokeTheWatcher += 1
      }

      box.renderFramesFor(RC_SCENE_FRAME_MILLIS * 3)
      applyObserver.dispose()

      assertTrue(actual = heldBefore, message = "the move is not held")
      assertEquals(expected = 0, actual = framesThatWokeTheWatcher)
    }

  /** A box whose bounds animate in a lookahead scope, on an [RcLayoutAnimationScene]. */
  private class AnimatedBox(
    spec: RcAnimationSpec = linearRcAnimationSpec(),
    context: CoroutineContext = EmptyCoroutineContext,
    hostClock: RcAnimationClock? = null,
  ) : AutoCloseable {
    var width by mutableFloatStateOf(0f)
    var lead by mutableFloatStateOf(0f)
    var spec by mutableStateOf(spec)
    /** Whether the parent still measures and places the box. */
    var layOut by mutableStateOf(true)
    /** Whether the parent places the box it measured. */
    var placed by mutableStateOf(true)
    /** The box's visibility, as `androidXVisibility` reads it. */
    var visibility by mutableIntStateOf(RcAndroidxVisibility.VISIBLE)
    /** Whether the box's content is active, as a lazy list's reused slot is. */
    var active by mutableStateOf(true)
    /** The key of the content the box shows: a new one reuses the box for other content. */
    var reuseKey by mutableIntStateOf(0)
    /** Which of two parents holds the box: moving it detaches it and attaches it again. */
    var inSecondParent by mutableStateOf(false)
    var laidOutWidth = Float.NaN
    var laidOutX = Float.NaN

    private val scene =
      RcLayoutAnimationScene(
        sizePx = SCENE_SIZE_PX,
        hostClock = hostClock,
        coroutineContext = context,
      ) {
        LookaheadScope {
          val box = remember {
            movableContentOf {
              ReusableContentHost(active) {
                ReusableContent(reuseKey) {
                  Row {
                    Spacer(Modifier.width(lead.dp))
                    Box(
                      Modifier.animateRcBounds(
                          lookaheadScope = this@LookaheadScope,
                          spec = this@AnimatedBox.spec,
                          visibility = visibility,
                        )
                        .onPlaced {
                          laidOutWidth = it.size.width.toFloat()
                          laidOutX = it.positionInParent().x
                        }
                        .size(width = width.dp, height = BOX_HEIGHT.dp),
                    )
                  }
                }
              }
            }
          }
          Layout(
            content = {
              Box { if (!inSecondParent) box() }
              Box { if (inSecondParent) box() }
            },
          ) { measurables, constraints ->
            val placeables = if (layOut) measurables.map { it.measure(constraints) } else listOf()
            layout(width = constraints.maxWidth, height = constraints.maxHeight) {
              if (placed) placeables.forEach { it.place(x = 0, y = 0) }
            }
          }
        }
      }

    val activity: RcLayoutAnimationActivity
      get() = scene.activity

    var hostClock: RcAnimationClock?
      get() = scene.hostClock
      set(value) {
        scene.hostClock = value
      }

    fun renderFrame() {
      scene.renderFrame()
    }

    /**
     * Sets [width] to [toWidth], renders the frame that lays it out, then the move's first frame.
     */
    fun startMove(toWidth: Float) {
      width = toWidth
      renderFrame()
      renderFrame()
    }

    fun renderFramesFor(millis: Long) {
      scene.renderFramesFor(millis)
    }

    override fun close() = scene.close()
  }

  private companion object {
    /** A spec over two frames. */
    const val SHORT_SPEC_MILLIS = 200L
    /** A spec over ten frames: mid-way when [RC_LINEAR_SPEC_MILLIS] is up. */
    const val SLOW_SPEC_MILLIS = 1_000L
    const val MOVED_WIDTH = 100f
    const val HALF_A_SPEC_SECONDS = RC_LINEAR_SPEC_SECONDS / 2
    const val MOVED_LEAD = 40f
    const val BOX_HEIGHT = 10
    const val SCENE_SIZE_PX = 200
    const val PLACEMENT_TOLERANCE_PX = RC_ORACLE_PLACEMENT_TOLERANCE_PX
    /** Compose's `MotionDurationScale` must not be negative. */
    const val NEGATIVE_DURATION_SCALE = -1f

    /** A width change on a frozen clock: AndroidX holds it at its origin on every frame. */
    val FROZEN_CLOCK_WIDTH_ORACLE by lazy { RcSizeAnimationOracle.load("width-step0") }
    /** The same width change on a clock 100 ms a frame: AndroidX lands it in 300 ms. */
    val MOVING_CLOCK_WIDTH_ORACLE by lazy { RcSizeAnimationOracle.load("width-step100") }
    /** Past the default spec's 300 ms motion and visibility. */
    const val CLOCK_PAST_A_MOVE_SECONDS = 1f

    /** Long enough for a few hundred frames, short enough to fail a hang quickly. */
    val IDLE_TEST_TIMEOUT = 20.seconds

    /** A linear [RC_LINEAR_SPEC_MILLIS] move's progress after [frames] frames from its start. */
    fun progressAfterFrames(frames: Int): Float =
      frames * RC_SCENE_FRAME_MILLIS.toFloat() / RC_LINEAR_SPEC_MILLIS

    fun Map<Int, Rect>.widthsPx(): Map<Int, Int> = mapValues { it.value.width.roundToInt() }

    /** The widths AndroidX lands the first write on: the last frame before the second write. */
    fun RcSizeAnimationOracle.firstWriteLanded(): Map<Int, Int> =
      boundsOnFrame(hostValueWrites.keys.elementAt(1) - 1).widthsPx()
  }
}
