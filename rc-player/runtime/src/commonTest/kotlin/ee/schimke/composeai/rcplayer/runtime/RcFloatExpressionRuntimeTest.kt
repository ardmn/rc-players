package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.math.abs
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * A spring-animated `FloatExpression` behaves as AndroidX's does: settled at its first target,
 * springing toward later ones, and convergent at any frame interval.
 *
 * The spring parameters are the ones `remote-m3`'s selection controls record (stiffness 1400,
 * critically damped, 0.001 stop threshold): their `progress` is `remoteSpring` over the `checked`
 * flag, and a split switch row drew unchecked and greyed because this runtime started the spring at
 * 0 and then integrated it to ±infinity.
 */
class RcFloatExpressionRuntimeTest {
  @Test
  fun aTweenRetargetsFromItsCurrentValue() {
    var target = 0f
    val tween =
      RcFloatExpressionRuntime(
        RcFloatExpression(
          ANIMATED_ID,
          listOf(RcFloatWord(SOURCE_REFERENCE)),
          listOf(RcFloatWord.literal(1f), RcFloatWord(4)),
        ),
        { null },
      )
    fun at(time: Float) = tween.evaluate(time) { target }
    assertEquals(0f, at(0f))
    target = 100f
    at(1f)
    val middle = at(1.5f)
    assertEquals(50f, middle, 0.01f)
    target = 0f
    assertEquals(middle, at(1.5f), 0.01f)
    assertEquals(25f, at(2f), 0.01f)
    assertEquals(0f, at(2.5f))
  }

  private var source = 1f

  private val runtime =
    RcFloatExpressionRuntime(
      RcFloatExpression(
        id = ANIMATED_ID,
        expression = listOf(RcFloatWord(SOURCE_REFERENCE)),
        animation = SPRING,
      ),
      arrays = { null },
    )

  private fun at(seconds: Float): Float =
    runtime.evaluate(seconds) { word -> if (word.bits == SOURCE_REFERENCE) source else word.value }

  @Test
  fun aSpringStartsSettledAtItsFirstTarget() {
    assertEquals(1f, at(0f))
    assertFalse(runtime.isAnimating(0f), "a spring at its first target has nothing to animate")
    assertEquals(1f, at(5f))
  }

  @Test
  fun aSpringConvergesAtCoarseFrameIntervals() {
    source = 0f
    at(0f)
    source = 1f
    // 100ms frames — a test clock's step, or a stalled device. Each step is ~3.7 radians of this
    // spring's natural frequency, past the midpoint integrator's stability limit unless it
    // over-samples.
    var time = 0f
    repeat(20) {
      time += 0.1f
      val value = at(time)
      assertTrue(value in -0.01f..1.01f, "the spring left [0, 1] at t=$time: $value")
    }
    assertEquals(1f, at(time))
    assertFalse(runtime.isAnimating(time))
  }

  @Test
  fun aRetargetAfterIdleSpringsFromNowRatherThanJumping() {
    at(0f)
    // Nothing evaluated the spring for ten seconds: it was settled, so no frames were requested.
    source = 0f
    val first = at(10f)
    assertTrue(abs(first - 1f) < 0.01f, "the idle gap was integrated as one step: $first")
    assertTrue(runtime.isAnimating(10f))
    val next = at(10.016f)
    assertTrue(next < first && next > 0f, "the spring did not start moving: $next")
  }

  @Test
  fun aSpringNaNAtStartupSettlesOnTheFirstFiniteTarget() {
    val spring = SpringFrames(target = Float.NaN, firstFrameSeconds = FRAME_SECONDS)
    repeat(STARTUP_NAN_FRAMES - 1) { spring.nextFrame() }

    assertTrue(spring.animatedValue.isNaN(), "${spring.animatedValue}")
    assertFalse(spring.requestsFrames, "a spring towards NaN asks for frames")
    spring.target = HALF_DONE
    spring.assertSettlesQuietlyAt(HALF_DONE)
  }

  @Test
  fun aSpringNaNMidMotionSettlesOnTheNextFiniteTarget() {
    assertRecoversFromNonFiniteTargetMidMotion(Float.NaN)
  }

  @Test
  fun aSpringInfiniteMidMotionSettlesOnTheNextFiniteTarget() {
    assertRecoversFromNonFiniteTargetMidMotion(Float.POSITIVE_INFINITY)
  }

  @Test
  fun aSpringNegativeInfiniteMidMotionSettlesOnTheNextFiniteTarget() {
    assertRecoversFromNonFiniteTargetMidMotion(Float.NEGATIVE_INFINITY)
  }

  @Test
  fun aSettledSpringNaNForTwoFramesSettlesOnTheNextFiniteTarget() {
    assertRecoversFromNonFiniteTargetsWhileSettled(Float.NaN)
  }

  @Test
  fun aSettledSpringInfiniteForTwoFramesSettlesOnTheNextFiniteTarget() {
    assertRecoversFromNonFiniteTargetsWhileSettled(Float.POSITIVE_INFINITY)
  }

  @Test
  fun aSpringInfiniteAtStartupSettlesOnTheFirstFiniteTarget() {
    val spring = SpringFrames(target = Float.POSITIVE_INFINITY, firstFrameSeconds = 0f)

    assertEquals(Float.POSITIVE_INFINITY, spring.animatedValue)
    assertFalse(spring.requestsFrames, "a spring at infinity asks for frames")
    spring.target = HALF_DONE
    spring.assertSettlesQuietlyAt(HALF_DONE)
  }

  @Test
  fun aSettledSpringInfiniteForOneFrameSpringsToTheNextFiniteTarget() {
    val spring = SpringFrames(target = 1f, firstFrameSeconds = FRAME_SECONDS)
    spring.target = Float.POSITIVE_INFINITY
    spring.nextFrame()
    assertEquals(1f, spring.animatedValue)

    spring.target = HALF_DONE
    spring.nextFrame()

    assertTrue(
      spring.animatedValue in HALF_DONE + MID_MOTION_MARGIN..<1f,
      "snapped to ${spring.animatedValue}",
    )
    spring.assertSettlesQuietlyAt(HALF_DONE)
  }

  @Test
  fun aSettledSpringTowardsNaNKeepsItsValueOnTheFirstFrameAndAsksForNoFrame() {
    val spring = SpringFrames(target = 1f, firstFrameSeconds = FRAME_SECONDS)

    spring.target = Float.NaN
    spring.nextFrame()

    assertEquals(1f, spring.animatedValue)
    assertFalse(spring.requestsFrames, "a spring towards NaN asks for frames")
  }

  private fun assertRecoversFromNonFiniteTargetMidMotion(nonFinite: Float) {
    val spring = SpringFrames(target = 0f, firstFrameSeconds = FRAME_SECONDS)
    spring.target = 1f
    repeat(FRAMES_TO_MID_MOTION) { spring.nextFrame() }
    assertTrue(
      spring.animatedValue in MID_MOTION_MARGIN..1f - MID_MOTION_MARGIN,
      "${spring.animatedValue}",
    )

    spring.target = nonFinite
    spring.nextFrame()

    assertTrue(spring.animatedValue.isNaN(), "towards $nonFinite: ${spring.animatedValue}")
    assertFalse(spring.requestsFrames, "a spring towards $nonFinite asks for frames")
    spring.target = 1f
    spring.assertSettlesQuietlyAt(1f)
  }

  private fun assertRecoversFromNonFiniteTargetsWhileSettled(nonFinite: Float) {
    val spring = SpringFrames(target = 1f, firstFrameSeconds = FRAME_SECONDS)
    assertEquals(1f, spring.animatedValue)

    spring.target = nonFinite
    repeat(2) { spring.nextFrame() }

    assertTrue(spring.animatedValue.isNaN(), "towards $nonFinite: ${spring.animatedValue}")
    assertFalse(spring.requestsFrames, "a spring towards $nonFinite asks for frames")
    spring.target = HALF_DONE
    spring.assertSettlesQuietlyAt(HALF_DONE)
  }

  /**
   * CL 4474215's `assertSettlesQuietly`: after a second of frames the value is within
   * [SETTLED_TOLERANCE] of [expected]; through a further second it asks for no frame and stays
   * within [QUIET_TOLERANCE].
   */
  private fun SpringFrames.assertSettlesQuietlyAt(expected: Float) {
    repeat(FRAMES_PER_SECOND) { nextFrame() }
    assertEquals(expected, animatedValue, SETTLED_TOLERANCE)
    repeat(FRAMES_PER_SECOND) {
      nextFrame()
      assertFalse(requestsFrames, "asked for a frame at t=$seconds")
      assertEquals(expected, animatedValue, QUIET_TOLERANCE)
    }
  }

  /**
   * The [SPRING] runtime over one host value, evaluated at [FRAME_SECONDS] steps from its first.
   */
  private class SpringFrames(var target: Float, firstFrameSeconds: Float) {
    private val runtime =
      RcFloatExpressionRuntime(
        RcFloatExpression(
          id = ANIMATED_ID,
          expression = listOf(RcFloatWord(SOURCE_REFERENCE)),
          animation = SPRING,
        ),
        arrays = { null },
      )
    var seconds = firstFrameSeconds
      private set

    var animatedValue = evaluate()
      private set

    /** Whether the player must draw another frame: what `hasActiveFloatAnimations` reads. */
    val requestsFrames: Boolean
      get() = runtime.isAnimating(seconds)

    fun nextFrame() {
      seconds += FRAME_SECONDS
      animatedValue = evaluate()
    }

    private fun evaluate(): Float = runtime.evaluate(seconds) { target }
  }

  /**
   * The non-finite cases are ports of the `floatExpressionSpring_*` tests of AndroidX CL 4474215
   * (b/591464230), `remote-core/src/test/.../SpringStopEngineTest.java`; the constants below are
   * that file's, and a target here is its `done / total`. Its `setInitialValue_onMovingSpring_*`
   * test has no port: [RcSpringAnimation.settleAt] already clears the velocity. The NaN-target
   * frame request follows AndroidX `FloatExpression.apply` (FloatExpression.java:236-245).
   */
  private companion object {
    /** The animated value's id in the captured document. */
    const val ANIMATED_ID = 59

    /** A NaN-boxed reference to id 58, the integer `checked` flag in the captured document. */
    const val SOURCE_REFERENCE: Int = 0xff80003a.toInt()

    /** The spring's stiffness: `remote-m3`'s selection controls and the CL's spring spec. */
    const val STIFFNESS = 1400f

    /** Critical damping for [STIFFNESS] at mass 1, as the CL derives it. */
    val CRITICAL_DAMPING = 2 * sqrt(STIFFNESS)

    /** How close the spring must stay to its rest value to stop, in the spring spec. */
    const val STOP_THRESHOLD = 0.001f

    /** AndroidX's five-word spring description: 0, stiffness, damping, threshold, boundary mode. */
    val SPRING =
      listOf(
        RcFloatWord.literal(0f),
        RcFloatWord.literal(STIFFNESS),
        RcFloatWord.literal(CRITICAL_DAMPING),
        RcFloatWord.literal(STOP_THRESHOLD),
        RcFloatWord(0),
      )

    /** One frame at about 60 fps. */
    const val FRAME_SECONDS = 0.016f

    /** Frames in about one second at [FRAME_SECONDS]. */
    const val FRAMES_PER_SECOND = 60

    /** How far a value must be from both ends of a move to count as mid-motion, not snapped. */
    const val MID_MOTION_MARGIN = 0.05f

    /** How close a value must be to its target after a second of frames. */
    const val SETTLED_TOLERANCE = 0.001f

    /** How close a value must stay to its target while no frames are requested. */
    const val QUIET_TOLERANCE = 0.0001f

    /** The CL's `done 1 / total 2`. */
    const val HALF_DONE = 0.5f

    /** The CL's frames towards 1 before a move counts as mid-motion. */
    const val FRAMES_TO_MID_MOTION = 5

    /** The CL's frames of `0 / 0` at startup. */
    const val STARTUP_NAN_FRAMES = 3
  }
}
